import type { RealtimeChannel, SupabaseClient } from '@supabase/supabase-js'

export type OnlineDifficulty = 'easy' | 'medium' | 'hard' | 'expert'

export type OnlineCard = {
  id: string
  position: number
  state: 'hidden' | 'revealed' | 'matched'
  matched_by: string | null
  /** Null while hidden — the server never sends hidden card faces. */
  emoji: string | null
}

export type OnlineSeat = {
  player_id: string
  seat_no: 1 | 2
  pairs: number
}

export type OnlineState = {
  room_id: string
  code: string
  status: 'waiting' | 'active' | 'finished'
  difficulty: OnlineDifficulty
  pair_count: number
  cols: number
  current_turn: string
  pending_position: number | null
  mismatch_until: string | null
  winner_id: string | null
  viewer_id: string
  seats: OnlineSeat[]
  cards: OnlineCard[]
  version: number
  moves: number
}

export type OnlineSession =
  | { status: 'menu' }
  | { status: 'queued'; difficulty: OnlineDifficulty }
  | {
      status: 'room'
      roomId: string
      code: string
      roomStatus: 'waiting' | 'active'
    }

export type GameEvent =
  | { type: 'game_started'; data: { started_by?: string; matched?: boolean } }
  | { type: 'card_flipped'; data: { position: number; emoji: string; player_id: string } }
  | {
      type: 'match'
      data: {
        positions: number[]
        emoji: string
        player_id: string
        finished: boolean
        winner_id: string | null
      }
    }
  | {
      type: 'mismatch'
      data: {
        positions: number[]
        emojis: string[]
        player_id: string
        next_turn: string
      }
    }
  | { type: 'player_left'; data: { player_id: string; winner_id: string | null } }

type Callbacks = {
  onState: (state: OnlineState) => void
  onEvent: (event: GameEvent) => void
  onMatchFound: (roomId: string, code: string) => void
  onError: (message: string) => void
}

const GAME_EVENTS = [
  'game_started',
  'card_flipped',
  'match',
  'mismatch',
  'player_left',
] as const

function eventData(payload: unknown): Record<string, unknown> {
  if (payload && typeof payload === 'object') {
    const candidate = payload as { data?: unknown }
    if (candidate.data && typeof candidate.data === 'object') {
      return candidate.data as Record<string, unknown>
    }
    return payload as Record<string, unknown>
  }
  return {}
}

/**
 * Thin client around the server-authoritative Supabase RPCs.
 *
 * Every mutation goes through a Postgres function that validates the caller
 * with auth.uid(). Clients never see hidden card faces and never decide
 * matches or turns themselves. Realtime broadcasts trigger a fresh state read
 * so all players converge on the same authoritative snapshot.
 */
export class OnlineGame {
  private client: SupabaseClient
  private cb: Callbacks
  private userChannel: RealtimeChannel | null = null
  private roomChannel: RealtimeChannel | null = null
  private roomId: string | null = null
  private roomGeneration = 0
  private refreshSequence = 0
  private appliedRefreshSequence = 0
  private latestState: OnlineState | null = null
  private readyPromise: Promise<string> | null = null

  userId: string | null = null

  constructor(client: SupabaseClient, cb: Callbacks) {
    this.client = client
    this.cb = cb

    // Private channels authorize with the access token, so keep realtime in
    // sync whenever the auth session is created or refreshed.
    this.client.auth.onAuthStateChange((_event, session) => {
      if (session?.access_token) {
        void this.client.realtime.setAuth(session.access_token).catch(() => {})
      }
    })
  }

  /** Sign in anonymously and subscribe to this user's matchmaking channel. */
  ready(): Promise<string> {
    if (!this.readyPromise) {
      this.readyPromise = this.doReady().catch((error: unknown) => {
        this.readyPromise = null
        throw error
      })
    }
    return this.readyPromise
  }

  private async doReady(): Promise<string> {
    const { data: current } = await this.client.auth.getSession()
    if (!current.session) {
      const { error } = await this.client.auth.signInAnonymously()
      if (error) throw new Error(error.message || 'Anonyme Anmeldung fehlgeschlagen')
    }

    const { data: sessionData } = await this.client.auth.getSession()
    const session = sessionData.session
    if (!session) throw new Error('Keine Sitzung verfügbar')

    this.userId = session.user.id
    await this.client.realtime.setAuth(session.access_token)

    if (!this.userChannel) {
      const channel = this.client.channel(`user:${this.userId}`, {
        config: { private: true },
      })
      channel.on('broadcast', { event: 'match_found' }, ({ payload }) => {
        const data = eventData(payload)
        if (typeof data.room_id === 'string') {
          this.cb.onMatchFound(data.room_id, String(data.code ?? ''))
        }
      })
      await this.subscribe(channel)
      this.userChannel = channel
    }

    return this.userId
  }

  private subscribe(channel: RealtimeChannel): Promise<void> {
    return new Promise((resolve, reject) => {
      let settled = false
      const timer = setTimeout(() => {
        if (!settled) {
          settled = true
          reject(new Error('Zeitüberschreitung bei der Realtime-Verbindung'))
        }
      }, 10000)

      channel.subscribe((status) => {
        if (settled) return
        if (status === 'SUBSCRIBED') {
          settled = true
          clearTimeout(timer)
          resolve()
        } else if (status === 'CHANNEL_ERROR' || status === 'TIMED_OUT') {
          settled = true
          clearTimeout(timer)
          reject(new Error('Realtime-Verbindung fehlgeschlagen'))
        }
      })
    })
  }

  private async unsubscribeRoom(): Promise<void> {
    this.roomGeneration += 1
    this.refreshSequence = 0
    this.appliedRefreshSequence = 0
    this.latestState = null
    const channel = this.roomChannel
    this.roomChannel = null
    this.roomId = null
    if (channel) await this.client.removeChannel(channel)
  }

  private async subscribeRoom(roomId: string): Promise<void> {
    if (this.roomId === roomId && this.roomChannel) return
    await this.unsubscribeRoom()

    const channel = this.client.channel(`room:${roomId}`, {
      config: { private: true },
    })
    for (const event of GAME_EVENTS) {
      channel.on('broadcast', { event }, ({ payload }) => {
        const data = eventData(payload)
        void this.refresh().then(() => {
          this.cb.onEvent({ type: event, data } as GameEvent)
        })
      })
    }
    try {
      await this.subscribe(channel)
    } catch (error) {
      await this.client.removeChannel(channel)
      throw error
    }
    this.roomChannel = channel
    this.roomId = roomId
  }

  /** Read the authoritative snapshot and publish it to the UI. */
  async refresh(): Promise<OnlineState | null> {
    const roomId = this.roomId
    if (!roomId) return null
    const roomGeneration = this.roomGeneration
    const requestSequence = ++this.refreshSequence
    const { data, error } = await this.client.rpc('game_get_state', {
      p_room_id: roomId,
    })
    if (roomGeneration !== this.roomGeneration || roomId !== this.roomId) return null
    if (error) {
      this.cb.onError(error.message)
      return null
    }
    const state = data as unknown as OnlineState
    if (
      requestSequence < this.appliedRefreshSequence ||
      (this.latestState && state.version < this.latestState.version)
    ) {
      return this.latestState
    }

    this.appliedRefreshSequence = requestSequence
    this.latestState = state
    this.cb.onState(state)
    return state
  }

  async createRoom(difficulty: OnlineDifficulty): Promise<OnlineState | null> {
    await this.ready()
    const { data, error } = await this.client.rpc('game_create_room', {
      p_difficulty: difficulty,
    })
    if (error) throw new Error(error.message)
    const roomId = (data as { room_id: string }).room_id
    await this.subscribeRoom(roomId)
    return this.refresh()
  }

  async joinRoom(code: string): Promise<OnlineState | null> {
    await this.ready()
    const { data, error } = await this.client.rpc('game_join_room', {
      p_code: code.trim().toUpperCase(),
    })
    if (error) throw new Error(error.message)
    const roomId = (data as { room_id: string }).room_id
    await this.subscribeRoom(roomId)
    return this.refresh()
  }

  async joinQueue(
    difficulty: OnlineDifficulty,
  ): Promise<{ status: 'waiting' | 'matched'; state: OnlineState | null }> {
    await this.ready()
    const { data, error } = await this.client.rpc('game_join_queue', {
      p_difficulty: difficulty,
    })
    if (error) throw new Error(error.message)
    const result = data as { status: string; room_id?: string }
    if (result.status === 'matched' && result.room_id) {
      await this.subscribeRoom(result.room_id)
      return { status: 'matched', state: await this.refresh() }
    }
    return { status: 'waiting', state: null }
  }

  /** Enter a room announced by a match_found event on the user channel. */
  async enterMatchedRoom(roomId: string): Promise<OnlineState | null> {
    await this.ready()
    await this.subscribeRoom(roomId)
    return this.refresh()
  }

  /**
   * Reconnect after a page reload. The server is the only source of truth for
   * an active room or a queue entry, so nothing is trusted from localStorage.
   */
  async restoreSession(): Promise<OnlineSession | null> {
    const { data: current } = await this.client.auth.getSession()
    if (!current.session) return { status: 'menu' }

    await this.ready()
    const { data, error } = await this.client.rpc('game_get_my_session')
    if (error) {
      this.cb.onError(error.message)
      return null
    }
    const result = data as {
      status: string
      room_id?: string
      code?: string
      room_status?: string
      difficulty?: OnlineDifficulty
    }

    if (result.status === 'room' && result.room_id) {
      await this.subscribeRoom(result.room_id)
      await this.refresh()
      return {
        status: 'room',
        roomId: result.room_id,
        code: String(result.code ?? ''),
        roomStatus: result.room_status === 'active' ? 'active' : 'waiting',
      }
    }
    if (result.status === 'queued' && result.difficulty) {
      return { status: 'queued', difficulty: result.difficulty }
    }
    return { status: 'menu' }
  }

  async flip(position: number): Promise<void> {
    if (!this.roomId) return
    const { error } = await this.client.rpc('game_flip_card', {
      p_room_id: this.roomId,
      p_position: position,
    })
    if (error) {
      this.cb.onError(error.message)
      return
    }
    await this.refresh()
  }

  async leaveQueue(): Promise<void> {
    const { error } = await this.client.rpc('game_leave_queue')
    if (error) this.cb.onError(error.message)
  }

  async leaveRoom(): Promise<void> {
    if (this.roomId) {
      const { error } = await this.client.rpc('game_leave_room', {
        p_room_id: this.roomId,
      })
      if (error) this.cb.onError(error.message)
    }
    await this.unsubscribeRoom()
  }

  async destroy(): Promise<void> {
    await this.unsubscribeRoom()
    if (this.userChannel) {
      await this.client.removeChannel(this.userChannel)
      this.userChannel = null
    }
  }
}
