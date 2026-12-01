<script lang="ts">
  import { onMount } from 'svelte';
  import { isOnlineAvailable, supabase } from './lib/supabase';
  import {
    OnlineGame,
    type GameEvent,
    type OnlineState,
  } from './lib/onlineGame';

  type Card = {
    id: number;
    name: string;
    flipped: boolean;
    matched: boolean;
  };

  type GameMode = 'menu' | 'single' | 'multi' | 'online';
  type Theme = 'dark' | 'light';
  type Difficulty = 'easy' | 'medium' | 'hard' | 'expert';
  type MenuStep = 'mode' | 'difficulty' | 'online';
  type OnlineStep = 'choose' | 'waiting' | 'game';
  type CardStyle = 'classic' | 'dots' | 'waves' | 'stripes' | 'grid' | 'swirl';
  type EmojiStyle = 'classic' | 'bubble' | 'neon' | 'soft';

  const cardStyleOrder: CardStyle[] = ['classic', 'dots', 'waves', 'stripes', 'grid', 'swirl'];
  const cardStyleLabels: Record<CardStyle, string> = {
    classic: 'Klassisch',
    dots: 'Punkte',
    waves: 'Wellen',
    stripes: 'Streifen',
    grid: 'Gitter',
    swirl: 'Spirale',
  };
  const cardStyleIcons: Record<CardStyle, string> = {
    classic: '🎴',
    dots: '🔵',
    waves: '🌊',
    stripes: '📏',
    grid: '▦',
    swirl: '🌀',
  };
  const emojiStyleOrder: EmojiStyle[] = ['classic', 'bubble', 'neon', 'soft'];
  const emojiStyleLabels: Record<EmojiStyle, string> = {
    classic: 'Klassisch',
    bubble: 'Blase',
    neon: 'Neon',
    soft: 'Sanft',
  };
  const emojiStyleIcons: Record<EmojiStyle, string> = {
    classic: '✨',
    bubble: '🫧',
    neon: '💡',
    soft: '☁️',
  };

  const baseEmojis = [
    '🍎', '🍌', '🍕', '🚀', '🐱', '🎸', '⚽', '📚',
    '🌈', '🐙', '🔥', '🎯', '💎', '🦋', '🍀', '🌊',
    '⚡', '🍩', '👑', '🎲', '🌸', '🧩', '🎈', '🍍',
  ];

  const difficultyConfig: Record<Difficulty, {
    pairs: number; cols: number; label: string; icon: string; desc: string;
    aiForget: number; aiMistake: number; aiMisremember: number;
  }> = {
    easy:   { pairs: 8,  cols: 4, label: 'Leicht',   icon: '🌱', desc: '8 Paare',  aiForget: 0.5,  aiMistake: 0.4,  aiMisremember: 0.25 },
    medium: { pairs: 12, cols: 6, label: 'Mittel',   icon: '⚡', desc: '12 Paare', aiForget: 0.4,  aiMistake: 0.34, aiMisremember: 0.22 },
    hard:   { pairs: 18, cols: 6, label: 'Schwer',   icon: '🔥', desc: '18 Paare', aiForget: 0.3,  aiMistake: 0.25, aiMisremember: 0.17 },
    expert: { pairs: 24, cols: 8, label: 'Experte', icon: '💀', desc: '24 Paare', aiForget: 0.22, aiMistake: 0.16, aiMisremember: 0.12 },
  };

  function cardPairKey(firstId: number, secondId: number): string {
    return firstId < secondId ? `${firstId}:${secondId}` : `${secondId}:${firstId}`;
  }

  function createCards(pairCount: number = 12): Card[] {
    const selected = baseEmojis.slice(0, pairCount);
    const duplicated = [...selected, ...selected];
    return duplicated
      .map((name, index) => ({ id: index, name, flipped: false, matched: false }))
      .sort(() => Math.random() - 0.5);
  }

  const STORAGE_KEY = 'memory-game-state';
  const THEME_KEY = 'memory-game-theme';
  const CARDSTYLE_KEY = 'memory-game-cardstyle';
  const EMOJISTYLE_KEY = 'memory-game-emojistyle';

  type SavedState = {
    gameMode: GameMode;
    difficulty: Difficulty;
    cards: Card[];
    currentPlayer: number;
    scores: Record<number, number>;
    gameOver: boolean;
    winner: string;
    moves: number;
    aiMemory: [number, string][];
    aiFailedPairs?: string[];
  };

  function loadState(): SavedState | null {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (!raw) return null;
      const parsed = JSON.parse(raw) as SavedState;
      if (!parsed.gameMode || parsed.gameMode === 'online' || !Array.isArray(parsed.cards)) return null;
      return parsed;
    } catch {
      return null;
    }
  }

  function saveState() {
    if (gameMode === 'menu' || gameMode === 'online' || gameOver) return;
    const state: SavedState = {
      gameMode,
      difficulty,
      cards: cards.map((c) => ({ ...c, flipped: false })),
      currentPlayer,
      scores: { ...scores },
      gameOver,
      winner,
      moves,
      aiMemory: Array.from(aiMemory.entries()),
      aiFailedPairs: Array.from(aiFailedPairs),
    };
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify(state));
    } catch {
      // ignore
    }
  }

  function clearState() {
    try {
      localStorage.removeItem(STORAGE_KEY);
    } catch {
      // ignore
    }
  }

  function loadTheme(): Theme {
    try {
      const t = localStorage.getItem(THEME_KEY);
      if (t === 'light' || t === 'dark') return t;
    } catch {
      // ignore
    }
    return 'dark';
  }

  function loadCardStyle(): CardStyle {
    try {
      const s = localStorage.getItem(CARDSTYLE_KEY) as CardStyle | null;
      if (s && cardStyleOrder.includes(s)) return s;
    } catch {
      // ignore
    }
    return 'classic';
  }

  function loadEmojiStyle(): EmojiStyle {
    try {
      const s = localStorage.getItem(EMOJISTYLE_KEY) as EmojiStyle | null;
      if (s && emojiStyleOrder.includes(s)) return s;
    } catch {
      // ignore
    }
    return 'classic';
  }

  const saved = loadState();

  let gameMode = $state<GameMode>(saved?.gameMode ?? 'menu');
  let difficulty = $state<Difficulty>(saved?.difficulty ?? 'medium');
  let menuStep = $state<MenuStep>('mode');
  let pendingMode = $state<GameMode>('menu');
  let cards = $state<Card[]>(saved?.cards ?? createCards(difficultyConfig[saved?.difficulty ?? 'medium'].pairs));
  let selectedCards = $state<Card[]>([]);
  let isChecking = $state(false);

  let currentPlayer = $state(saved?.currentPlayer ?? 1);
  let scores = $state<Record<number, number>>(saved?.scores ?? { 1: 0, 2: 0 });
  let gameOver = $state(saved?.gameOver ?? false);
  let winner = $state<string>(saved?.winner ?? '');
  let moves = $state(saved?.moves ?? 0);

  let theme = $state<Theme>(loadTheme());
  let cardStyle = $state<CardStyle>(loadCardStyle());
  let emojiStyle = $state<EmojiStyle>(loadEmojiStyle());

  // Online multiplayer state. The authoritative snapshot lives on the server;
  // these values only mirror it for rendering.
  let onlineStep = $state<OnlineStep>('choose');
  let onlineChoice = $state<'create' | 'join' | 'queue' | null>(null);
  let onlineJoinCode = $state('');
  let onlineRoomCode = $state('');
  let onlineError = $state('');
  let onlineState = $state<OnlineState | null>(null);
  let onlineMoves = $state(0);
  let onlineBusy = $state(false);
  let activeMismatch = $state<{ positions: number[]; emojis: string[] } | null>(null);
  let mismatchToken = 0;

  function toggleTheme() {
    theme = theme === 'dark' ? 'light' : 'dark';
    try {
      localStorage.setItem(THEME_KEY, theme);
    } catch {
      // ignore
    }
  }

  function toggleCardStyle() {
    const idx = cardStyleOrder.indexOf(cardStyle);
    cardStyle = cardStyleOrder[(idx + 1) % cardStyleOrder.length];
    try {
      localStorage.setItem(CARDSTYLE_KEY, cardStyle);
    } catch {
      // ignore
    }
  }

  function toggleEmojiStyle() {
    const idx = emojiStyleOrder.indexOf(emojiStyle);
    emojiStyle = emojiStyleOrder[(idx + 1) % emojiStyleOrder.length];
    try {
      localStorage.setItem(EMOJISTYLE_KEY, emojiStyle);
    } catch {
      // ignore
    }
  }

  // Computer memory: map of card id -> emoji name for cards it has seen
  let aiMemory = $state<Map<number, string>>(
    saved ? new Map(saved.aiMemory) : new Map()
  );
  let aiFailedPairs = $state<Set<string>>(new Set(saved?.aiFailedPairs ?? []));

  let player1Label = $derived(gameMode === 'single' ? 'Du' : 'Spieler 1');
  let player2Label = $derived(gameMode === 'single' ? 'Computer' : 'Spieler 2');

  let aiForgetChance = $derived(difficultyConfig[difficulty].aiForget);
  let aiMisrememberChance = $derived(difficultyConfig[difficulty].aiMisremember);
  let aiMistakeChance = $derived(difficultyConfig[difficulty].aiMistake);

  function startGame(mode: GameMode) {
    gameMode = mode;
    menuStep = 'mode';
    restartGame();
  }

  function selectMode(mode: GameMode) {
    pendingMode = mode;
    menuStep = 'difficulty';
  }

  function startWithDifficulty(d: Difficulty) {
    difficulty = d;
    startGame(pendingMode);
  }

  function flipCard(card: Card) {
    if (isOnline) {
      void flipOnlineCard(card);
      return;
    }
    if (isChecking || card.flipped || card.matched) return;

    card.flipped = true;
    selectedCards = [...selectedCards, card];

    // Computer learns every card that gets flipped, but sometimes forgets or misremembers
    if (gameMode === 'single') {
      const roll = Math.random();
      if (roll < aiForgetChance) {
        aiMemory.delete(card.id);
      } else if (roll < aiForgetChance + aiMisrememberChance) {
        const alternatives = Array.from(new Set(cards.map((c) => c.name)))
          .filter((name) => name !== card.name);
        const wrongName = alternatives[Math.floor(Math.random() * alternatives.length)];
        aiMemory.set(card.id, wrongName ?? card.name);
      } else {
        aiMemory.set(card.id, card.name);
      }
      aiMemory = new Map(aiMemory);
    }

    if (selectedCards.length === 2) {
      isChecking = true;
      moves++;

      if (selectedCards[0].name === selectedCards[1].name) {
        selectedCards.forEach((c) => (c.matched = true));
        scores[currentPlayer]++;
        selectedCards = [];
        isChecking = false;

        if (cards.every((c) => c.matched)) {
          gameOver = true;
          winner =
            scores[1] > scores[2]
              ? player1Label
              : scores[1] < scores[2]
                ? player2Label
                : 'Unentschieden';
        } else if (gameMode === 'single' && currentPlayer === 2) {
          // Computer matched — goes again
          setTimeout(() => computerTurn(), 500);
        }
      } else {
        if (gameMode === 'single') {
          aiFailedPairs = new Set([
            ...aiFailedPairs,
            cardPairKey(selectedCards[0].id, selectedCards[1].id),
          ]);
        }
        setTimeout(() => {
          selectedCards.forEach((c) => (c.flipped = false));
          selectedCards = [];
          currentPlayer = currentPlayer === 1 ? 2 : 1;
          isChecking = false;

          if (gameMode === 'single' && currentPlayer === 2 && !gameOver) {
            setTimeout(() => computerTurn(), 500);
          }
        }, 800);
      }
    }
  }

  function computerTurn() {
    if (gameOver || currentPlayer !== 2) return;

    const unmatched = cards.filter((c) => !c.matched && !c.flipped);
    if (unmatched.length < 2) return;

    // Occasionally lose a random remembered card between turns
    if (aiMemory.size > 0 && Math.random() < aiForgetChance) {
      const keys = Array.from(aiMemory.keys());
      aiMemory.delete(keys[Math.floor(Math.random() * keys.length)]);
      aiMemory = new Map(aiMemory);
    }

    // Group all known unmatched cards by emoji
    const knownByEmoji = new Map<string, Card[]>();
    for (const c of unmatched) {
      const emoji = aiMemory.get(c.id);
      if (!emoji) continue;
      if (!knownByEmoji.has(emoji)) knownByEmoji.set(emoji, []);
      knownByEmoji.get(emoji)!.push(c);
    }

    // Find a remembered pair that has not already been proven wrong.
    let knownPair: [Card, Card] | null = null;
    for (const group of knownByEmoji.values()) {
      for (let first = 0; first < group.length && !knownPair; first++) {
        for (let second = first + 1; second < group.length; second++) {
          if (!aiFailedPairs.has(cardPairKey(group[first].id, group[second].id))) {
            knownPair = [group[first], group[second]];
            break;
          }
        }
      }
    }

    // Sometimes the AI ignores a known pair and plays randomly (makes a mistake)
    let deliberatelyMissedPair = false;
    if (knownPair && Math.random() < aiMistakeChance) {
      knownPair = null;
      deliberatelyMissedPair = true;
    }

    if (knownPair) {
      flipCard(knownPair[0]);
      setTimeout(() => flipCard(knownPair![1]), 450);
      return;
    }

    // No known pair (or chose to ignore one) — flip an unknown card first
    const unknownCards = unmatched.filter((c) => !aiMemory.has(c.id));
    const firstCard = unknownCards.length > 0
      ? unknownCards[Math.floor(Math.random() * unknownCards.length)]
      : unmatched[Math.floor(Math.random() * unmatched.length)];

    flipCard(firstCard);

    // After learning the first card, check if we now know its match
    const firstEmoji = aiMemory.get(firstCard.id);
    const remaining = cards.filter((c) => !c.matched && !c.flipped && c.id !== firstCard.id);
    if (remaining.length === 0) return;
    const knownMatch = firstEmoji
      ? remaining.find((c) => aiMemory.get(c.id) === firstEmoji)
      : undefined;
    const availableSecondCards = remaining.filter(
      (c) => !aiFailedPairs.has(cardPairKey(firstCard.id, c.id))
    );
    const secondOptions = availableSecondCards.length > 0 ? availableSecondCards : remaining;
    const useKnownMatch =
      knownMatch && !deliberatelyMissedPair && Math.random() >= aiMistakeChance;
    const mistakeOptions = knownMatch
      ? secondOptions.filter((c) => c.id !== knownMatch.id)
      : secondOptions;
    const randomOptions = mistakeOptions.length > 0 ? mistakeOptions : secondOptions;
    const secondCard = useKnownMatch
      ? knownMatch
      : randomOptions[Math.floor(Math.random() * randomOptions.length)];

    setTimeout(() => flipCard(secondCard), 450);
  }

  function resetLocalBoard() {
    cards = createCards(difficultyConfig[difficulty].pairs);
    selectedCards = [];
    currentPlayer = 1;
    scores = { 1: 0, 2: 0 };
    isChecking = false;
    gameOver = false;
    winner = '';
    moves = 0;
    aiMemory = new Map();
    aiFailedPairs = new Set();
    clearState();
  }

  function restartGame() {
    if (isOnline) {
      backToMenu();
      return;
    }
    resetLocalBoard();
  }

  function backToMenu() {
    if (isOnline || onlineStep === 'waiting') void leaveOnlineFlow();
    gameMode = 'menu';
    menuStep = 'mode';
    onlineStep = 'choose';
    onlineChoice = null;
    onlineError = '';
    resetLocalBoard();
  }

  // ── Online multiplayer ────────────────────────────────────────────────────
  const onlineGame = new OnlineGame(supabase, {
    onState: (state) => {
      onlineState = state;
      onlineRoomCode = state.code;
      applyOnlineState(state);
      if (state.status === 'active' && (gameMode !== 'online' || onlineStep !== 'game')) {
        gameMode = 'online';
        menuStep = 'online';
        onlineStep = 'game';
        clearState();
      }
    },
    onEvent: (event) => {
      handleOnlineEvent(event);
    },
    onMatchFound: (roomId) => {
      void onlineGame.enterMatchedRoom(roomId).catch((error: unknown) => {
        onlineError = errorMessage(error instanceof Error ? error.message : String(error));
      });
    },
    onError: (message) => {
      onlineError = errorMessage(message);
    },
  });

  function applyOnlineState(state: OnlineState) {
    difficulty = state.difficulty;
    onlineMoves = state.moves;
    gameOver = state.status === 'finished';

    const overlay = activeMismatch;
    cards = state.cards.map((c) => {
      const overlayIndex = overlay?.positions.indexOf(c.position) ?? -1;
      return {
        id: c.position,
        name: overlayIndex >= 0
          ? (overlay!.emojis[overlayIndex] ?? c.emoji ?? '')
          : (c.emoji ?? ''),
        flipped: c.state === 'revealed' || overlayIndex >= 0,
        matched: c.state === 'matched',
      };
    });
  }

  function handleOnlineEvent(event: GameEvent) {
    if (event.type !== 'mismatch' && activeMismatch) {
      activeMismatch = null;
    }

    if (event.type === 'mismatch') {
      activeMismatch = {
        positions: event.data.positions,
        emojis: event.data.emojis,
      };
      const token = ++mismatchToken;
      setTimeout(() => {
        if (token === mismatchToken) {
          activeMismatch = null;
          if (onlineState) applyOnlineState(onlineState);
        }
      }, 900);
    } else if (onlineState) {
      applyOnlineState(onlineState);
    }
  }

  function errorMessage(message: string): string {
    const translations: Record<string, string> = {
      'Not authenticated': 'Bitte melde dich zuerst an.',
      'Invalid difficulty': 'Ungültige Schwierigkeit.',
      'Room not found or already full': 'Raum nicht gefunden oder bereits voll.',
      'You cannot join your own room': 'Du kannst deinem eigenen Raum nicht beitreten.',
      'Not a member of this room': 'Du bist nicht Mitglied dieses Raums.',
      'Game is not active': 'Das Spiel ist noch nicht aktiv.',
      'Not your turn': 'Du bist nicht dran.',
      'Invalid card position': 'Ungültige Karte.',
      'Card is already visible': 'Diese Karte ist bereits aufgedeckt.',
      'Pending card belongs to another player': 'Es wartet noch eine Karte des Gegners.',
      'Cards are being shown': 'Die Karten werden noch kurz angezeigt.',
      'Anonymous sign-ins are disabled': 'Anonyme Anmeldungen sind im Supabase-Dashboard deaktiviert. Bitte unter Authentication → Providers → Anonymous Sign-Ins aktivieren.',
      'Anonyme Anmeldung fehlgeschlagen': 'Anonyme Anmeldung fehlgeschlagen.',
      'Keine Sitzung verfügbar': 'Keine Sitzung verfügbar.',
      'Realtime-Verbindung fehlgeschlagen': 'Realtime-Verbindung fehlgeschlagen.',
      'Zeitüberschreitung bei der Realtime-Verbindung': 'Zeitüberschreitung bei der Realtime-Verbindung.',
    };
    return translations[message] ?? message;
  }

  function openOnlineMenu() {
    menuStep = 'online';
    onlineStep = 'choose';
    onlineError = '';
  }

  async function startOnlineCreate() {
    if (onlineBusy) return;
    onlineBusy = true;
    onlineError = '';
    onlineChoice = 'create';
    try {
      await onlineGame.createRoom(difficulty);
      onlineStep = 'waiting';
    } catch (e) {
      onlineError = errorMessage(e instanceof Error ? e.message : String(e));
      onlineChoice = null;
    } finally {
      onlineBusy = false;
    }
  }

  async function startOnlineJoin() {
    if (onlineBusy || onlineJoinCode.trim().length !== 6) return;
    onlineBusy = true;
    onlineError = '';
    onlineChoice = 'join';
    try {
      const state = await onlineGame.joinRoom(onlineJoinCode);
      if (state) enterOnlineGame(state);
    } catch (e) {
      onlineError = errorMessage(e instanceof Error ? e.message : String(e));
      onlineChoice = null;
    } finally {
      onlineBusy = false;
    }
  }

  async function startOnlineQueue() {
    if (onlineBusy) return;
    onlineBusy = true;
    onlineError = '';
    onlineChoice = 'queue';
    try {
      const result = await onlineGame.joinQueue(difficulty);
      if (result.status === 'matched' && result.state) {
        enterOnlineGame(result.state);
      } else {
        onlineStep = 'waiting';
      }
    } catch (e) {
      onlineError = errorMessage(e instanceof Error ? e.message : String(e));
      onlineChoice = null;
    } finally {
      onlineBusy = false;
    }
  }

  function enterOnlineGame(state: OnlineState) {
    gameMode = 'online';
    onlineStep = 'game';
    onlineState = state;
    applyOnlineState(state);
    clearState();
  }

  async function leaveOnlineFlow() {
    mismatchToken++;
    activeMismatch = null;
    await Promise.allSettled([onlineGame.leaveQueue(), onlineGame.leaveRoom()]);
    onlineState = null;
    onlineRoomCode = '';
  }

  // Restore an anonymous user's authoritative server session after a reload.
  onMount(() => {
    if (!isOnlineAvailable) return;
    void (async () => {
      try {
        const session = await onlineGame.restoreSession();
        if (!session) return;
        if (session.status === 'room') {
          menuStep = 'online';
          onlineRoomCode = session.code;
          onlineStep = session.roomStatus === 'active' ? 'game' : 'waiting';
          onlineChoice = 'create';
        } else if (session.status === 'queued') {
          menuStep = 'online';
          onlineStep = 'waiting';
          onlineChoice = 'queue';
          onlineRoomCode = '';
        }
      } catch (e) {
        onlineError = errorMessage(e instanceof Error ? e.message : String(e));
      }
    })();
  });

  async function copyRoomCode() {
    try {
      await navigator.clipboard.writeText(onlineRoomCode);
    } catch {
      // clipboard may be unavailable — the code stays visible on screen
    }
  }

  async function flipOnlineCard(card: Card) {
    if (!onlineIsMyTurn || card.flipped || card.matched || isChecking) return;
    isChecking = true;
    try {
      await onlineGame.flip(card.id);
    } finally {
      isChecking = false;
    }
  }

  let matchedCount = $derived(Math.floor(cards.filter((c) => c.matched).length / 2));
  let totalPairs = $derived(difficultyConfig[difficulty].pairs);
  let gridCols = $derived(difficultyConfig[difficulty].cols);
  let difficultyLabel = $derived(difficultyConfig[difficulty].label);
  let isComputerTurn = $derived(gameMode === 'single' && currentPlayer === 2 && !gameOver && !isChecking);

  // View-specific values that work for both local and online games.
  let isOnline = $derived(gameMode === 'online');
  let onlineViewerSeatNo = $derived(
    onlineState?.seats.find((s) => s.player_id === onlineState!.viewer_id)?.seat_no ?? 1
  );
  let onlineCurrentSeatNo = $derived(
    onlineState?.seats.find((s) => s.player_id === onlineState!.current_turn)?.seat_no ?? 1
  );
  let onlineIsMyTurn = $derived(
    !!onlineState &&
      onlineState.status === 'active' &&
      onlineState.current_turn === onlineState.viewer_id &&
      !onlineState.mismatch_until &&
      !activeMismatch
  );
  let seat1Label = $derived(isOnline ? (onlineViewerSeatNo === 1 ? 'Du' : 'Gegner') : player1Label);
  let seat2Label = $derived(isOnline ? (onlineViewerSeatNo === 2 ? 'Du' : 'Gegner') : player2Label);
  let seat1Score = $derived(isOnline ? (onlineState?.seats.find((s) => s.seat_no === 1)?.pairs ?? 0) : scores[1]);
  let seat2Score = $derived(isOnline ? (onlineState?.seats.find((s) => s.seat_no === 2)?.pairs ?? 0) : scores[2]);
  let activeSeat = $derived(isOnline ? onlineCurrentSeatNo : currentPlayer);
  let displayMoves = $derived(isOnline ? onlineMoves : moves);
  let displayWinner = $derived(
    !isOnline
      ? winner
      : onlineState?.winner_id
        ? (onlineState.winner_id === onlineState.viewer_id ? 'Du' : 'Gegner')
        : ''
  );

  const confettiEmojis = ['🎉', '🎊', '✨', '⭐', '🌟', '💫', '🏆', '🥳'];
  const confettiColors = ['#6ee7b7', '#34d399', '#60a5fa', '#2563eb', '#fbbf24', '#f59e0b', '#f472b6', '#e879f9'];

  type Confetti = { id: number; x: number; delay: number; duration: number; rotate: number; size: number; color: string; emoji: string | null; };

  let confettiPieces = $state<Confetti[]>([]);

  function launchConfetti() {
    const pieces: Confetti[] = [];
    for (let i = 0; i < 80; i++) {
      const useEmoji = Math.random() > 0.5;
      pieces.push({
        id: i,
        x: Math.random() * 100,
        delay: Math.random() * 0.5,
        duration: 2 + Math.random() * 2,
        rotate: Math.random() * 720 - 360,
        size: 8 + Math.random() * 12,
        color: confettiColors[Math.floor(Math.random() * confettiColors.length)],
        emoji: useEmoji ? confettiEmojis[Math.floor(Math.random() * confettiEmojis.length)] : null,
      });
    }
    confettiPieces = pieces;
  }

  $effect(() => {
    if (gameOver) {
      launchConfetti();
      clearState();
    } else {
      confettiPieces = [];
    }
  });

  // Persist game state to localStorage whenever it changes
  $effect(() => {
    saveState();
  });

  // If we restored a single-player game and it's the computer's turn, resume
  $effect(() => {
    if (
      gameMode === 'single' &&
      currentPlayer === 2 &&
      !gameOver &&
      !isChecking &&
      selectedCards.length === 0
    ) {
      const timer = setTimeout(() => computerTurn(), 600);
      return () => clearTimeout(timer);
    }
  });

  $effect(() => {
    if (menuStep !== 'online' || onlineStep !== 'waiting') return;

    let active = true;
    let timer: ReturnType<typeof setTimeout>;
    const checkSession = async () => {
      try {
        await onlineGame.restoreSession();
      } catch (error) {
        onlineError = errorMessage(error instanceof Error ? error.message : String(error));
      }
      if (active) timer = setTimeout(() => void checkSession(), 2000);
    };

    timer = setTimeout(() => void checkSession(), 2000);
    return () => {
      active = false;
      clearTimeout(timer);
    };
  });

  $effect(() => {
    if (menuStep !== 'online' || onlineStep !== 'game' || onlineState?.status !== 'active') return;

    let active = true;
    let timer: ReturnType<typeof setTimeout>;
    const refreshGame = async () => {
      try {
        await onlineGame.refresh();
      } catch (error) {
        onlineError = errorMessage(error instanceof Error ? error.message : String(error));
      }
      if (active) timer = setTimeout(() => void refreshGame(), 1000);
    };

    timer = setTimeout(() => void refreshGame(), 1000);
    return () => {
      active = false;
      clearTimeout(timer);
    };
  });

  $effect(() => {
    return () => {
      void onlineGame.destroy();
    };
  });
</script>

<div class="app" data-card-style={cardStyle} data-emoji-style={emojiStyle} class:theme-dark={theme === 'dark'} class:theme-light={theme === 'light'}>
  <div class="toggle-group">
    <button
      class="theme-toggle"
      class:theme-toggle-light={theme === 'light'}
      class:theme-toggle-dark={theme === 'dark'}
      onclick={toggleTheme}
      aria-label={theme === 'dark' ? 'Helles Design einschalten' : 'Dunkles Design einschalten'}
      title={theme === 'dark' ? 'Helles Design einschalten' : 'Dunkles Design einschalten'}
    >
      <span class="theme-icon" class:show-sun={theme === 'dark'}>
        <span class="icon-sun">☀️</span>
        <span class="icon-moon">🌙</span>
      </span>
    </button>
    <button class="style-toggle" class:style-toggle-changed={cardStyle !== 'classic'} onclick={toggleCardStyle} aria-label="Kartendesign umschalten" title="Kartendesign: {cardStyleLabels[cardStyle]}">
      <span class="style-toggle-inner">{cardStyleIcons[cardStyle]}</span>
      <span class="style-toggle-label">{cardStyleLabels[cardStyle]}</span>
    </button>
    <button class="style-toggle" class:style-toggle-changed={emojiStyle !== 'classic'} onclick={toggleEmojiStyle} aria-label="Emoji-Stil umschalten" title="Emoji-Stil: {emojiStyleLabels[emojiStyle]}">
      <span class="style-toggle-inner">{emojiStyleIcons[emojiStyle]}</span>
      <span class="style-toggle-label">{emojiStyleLabels[emojiStyle]}</span>
    </button>
  </div>

  <div class="bg-orb orb-1"></div>
  <div class="bg-orb orb-2"></div>

{#if gameMode === 'menu'}
  <div class="menu-container">
    <header class="menu-header">
      <h1 class="title">Memory</h1>
      <p class="subtitle">Finde alle Paare</p>
    </header>

    {#if menuStep === 'mode'}
      <div class="menu-cards">
        <button class="menu-card single" onclick={() => selectMode('single')}>
          <div class="menu-icon">🤖</div>
          <h2 class="menu-title">Einzelspieler</h2>
          <p class="menu-desc">Spiele gegen den Computer</p>
        </button>

        <button class="menu-card multi" onclick={() => selectMode('multi')}>
          <div class="menu-icon">👥</div>
          <h2 class="menu-title">Mehrspieler</h2>
          <p class="menu-desc">Spieler 1 gegen Spieler 2</p>
        </button>

        <button class="menu-card online" onclick={openOnlineMenu} disabled={!isOnlineAvailable}>
          <div class="menu-icon">🌐</div>
          <h2 class="menu-title">Online</h2>
          <p class="menu-desc">{isOnlineAvailable ? 'Gegen Gegner weltweit' : 'Nicht konfiguriert'}</p>
        </button>
      </div>
    {:else if menuStep === 'online'}
      <div class="difficulty-section">
        <div class="difficulty-top">
          <button class="back-btn" onclick={() => menuStep = 'mode'} aria-label="Zurück">
            <span class="back-arrow">←</span> Zurück
          </button>
        </div>
        <header class="difficulty-header">
          <h2 class="difficulty-heading">Online spielen</h2>
          <p class="difficulty-sub">Schwierigkeit wählen und Gegner finden</p>
        </header>

        {#if onlineStep === 'waiting'}
          <div class="online-waiting">
            <div class="waiting-spinner"></div>
            <p class="waiting-title">
              {onlineChoice === 'queue' ? 'Suche Gegner...' : 'Warte auf Gegner...'}
            </p>
            {#if onlineRoomCode}
              <p class="waiting-code">Raumcode</p>
              <div class="online-code-row">
                <strong class="online-code">{onlineRoomCode}</strong>
                <button class="copy-code" onclick={copyRoomCode}>Kopieren</button>
              </div>
              <p class="waiting-hint">Teile diesen Code mit deinem Gegner.</p>
            {/if}
            <button class="menu-btn" onclick={backToMenu}>Abbrechen</button>
          </div>
        {:else}
          <div class="difficulty-cards online-difficulty">
            {#each Object.entries(difficultyConfig) as [key, cfg] (key)}
              <button
                class="difficulty-card {key}"
                class:selected={difficulty === key}
                onclick={() => difficulty = key as Difficulty}
              >
                <div class="difficulty-card-glow {key}"></div>
                <div class="difficulty-icon">{cfg.icon}</div>
                <h3 class="difficulty-title">{cfg.label}</h3>
                <p class="difficulty-desc">{cfg.desc}</p>
                <div class="difficulty-bar">
                  <span class="difficulty-bar-fill {key}"></span>
                </div>
              </button>
            {/each}
          </div>

          <div class="online-actions">
            <button class="restart-btn" onclick={startOnlineCreate} disabled={onlineBusy}>
              Raum erstellen
            </button>
            <button class="restart-btn quick" onclick={startOnlineQueue} disabled={onlineBusy}>
              Schnellspiel
            </button>
            <div class="online-join">
              <input
                bind:value={onlineJoinCode}
                oninput={() => onlineJoinCode = onlineJoinCode.toUpperCase()}
                placeholder="Raumcode"
                maxlength="6"
                aria-label="Raumcode"
              />
              <button
                class="menu-btn"
                onclick={startOnlineJoin}
                disabled={onlineBusy || onlineJoinCode.trim().length !== 6}
              >
                Beitreten
              </button>
            </div>
          </div>
        {/if}

        {#if onlineError}
          <p class="online-error">{onlineError}</p>
        {/if}
      </div>
    {:else}
      <div class="difficulty-section">
        <div class="difficulty-top">
          <button class="back-btn" onclick={() => menuStep = 'mode'} aria-label="Zurück">
            <span class="back-arrow">←</span> Zurück
          </button>
        </div>
        <header class="difficulty-header">
          <h2 class="difficulty-heading">Schwierigkeit wählen</h2>
          <p class="difficulty-sub">Wie viele Paare traust du dir zu?</p>
        </header>
        <div class="difficulty-cards">
          {#each Object.entries(difficultyConfig) as [key, cfg] (key)}
            <button class="difficulty-card {key}" onclick={() => startWithDifficulty(key as Difficulty)}>
              <div class="difficulty-card-glow {key}"></div>
              <div class="difficulty-icon">{cfg.icon}</div>
              <h3 class="difficulty-title">{cfg.label}</h3>
              <p class="difficulty-desc">{cfg.desc}</p>
              <div class="difficulty-bar">
                <span class="difficulty-bar-fill {key}"></span>
              </div>
            </button>
          {/each}
        </div>
      </div>
    {/if}
  </div>
{:else}
  <div class="game-container" class:game-over-active={gameOver}>
    {#if gameOver}
      <div class="confetti-layer">
        {#each confettiPieces as piece (piece.id)}
          <div
            class="confetti"
            style="
              left: {piece.x}%;
              animation-delay: {piece.delay}s;
              animation-duration: {piece.duration}s;
              --rotate: {piece.rotate}deg;
              --size: {piece.size}px;
              --color: {piece.color};
            "
          >
            {#if piece.emoji}
              <span class="confetti-emoji">{piece.emoji}</span>
            {:else}
              <span class="confetti-shape"></span>
            {/if}
          </div>
        {/each}
      </div>

      <div class="winner-overlay" onclick={restartGame} onkeydown={(e) => e.key === 'Enter' && restartGame()} role="button" tabindex="0">
        <div class="winner-card">
          <div class="winner-trophy">{displayWinner === 'Unentschieden' ? '🤝' : '🏆'}</div>
          <h2 class="winner-title">{displayWinner === 'Unentschieden' ? 'Unentschieden!' : displayWinner}</h2>
          <p class="winner-subtitle">{displayWinner === 'Unentschieden' ? 'Beide gleich stark!' : 'gewinnt das Spiel!'}</p>
          <div class="winner-scores">
            <div class="winner-score-item">
              <span class="winner-score-num">{seat1Score}</span>
              <span class="winner-score-label">{seat1Label}</span>
            </div>
            <div class="winner-score-divider"></div>
            <div class="winner-score-item">
              <span class="winner-score-num">{seat2Score}</span>
              <span class="winner-score-label">{seat2Label}</span>
            </div>
          </div>
          <p class="winner-moves">{displayMoves} Züge gesamt</p>
          <div class="winner-buttons">
            <button class="winner-restart" onclick={restartGame}>
              {isOnline ? 'Zum Menü' : 'Nochmal spielen'}
            </button>
            {#if !isOnline}
              <button class="winner-menu" onclick={backToMenu}>Zum Menü</button>
            {/if}
          </div>
        </div>
      </div>
    {/if}

    <header class="game-header">
      <h1 class="title">Memory</h1>
      <p class="subtitle">{isOnline ? 'Online' : gameMode === 'single' ? 'Einzelspieler' : 'Mehrspieler'} · {difficultyLabel}</p>
    </header>

    <div class="play-area">
      <aside class="sidebar">
        <div class="scoreboard">
          <div class="player" class:active={activeSeat === 1 && !gameOver}>
            <div class="player-avatar p1">{gameMode === 'single' ? '👤' : '1'}</div>
            <div class="player-info">
              <span class="player-label">{seat1Label}</span>
              <span class="player-score">{seat1Score}</span>
            </div>
          </div>
          <div class="player" class:active={activeSeat === 2 && !gameOver}>
            <div class="player-avatar p2">{gameMode === 'single' ? '🤖' : '2'}</div>
            <div class="player-info">
              <span class="player-label">{seat2Label}</span>
              <span class="player-score">{seat2Score}</span>
            </div>
          </div>
        </div>

        <div class="stats">
          <div class="stat">
            <span class="stat-value">{displayMoves}</span>
            <span class="stat-label">Züge</span>
          </div>
          <div class="stat">
            <span class="stat-value">{matchedCount}/{totalPairs}</span>
            <span class="stat-label">Paare</span>
          </div>
        </div>

        <div class="status-box">
          {#if gameOver}
            <span class="game-over">
              {displayWinner === 'Unentschieden' ? 'Unentschieden!' : displayWinner + ' gewinnt!'}
            </span>
          {:else if isOnline && onlineState?.mismatch_until}
            <span class="turn-text">Die Karten werden kurz angezeigt...</span>
          {:else if isComputerTurn}
            <span class="turn-text">
              <span class="turn-dot p2"></span>
              Computer denkt nach...
            </span>
          {:else}
            <span class="turn-text">
              <span class="turn-dot p{activeSeat}"></span>
              {activeSeat === 1 ? seat1Label : seat2Label} ist dran
            </span>
          {/if}
        </div>

        {#if !isOnline}
          <button class="restart-btn" onclick={restartGame}>
            <span>Neues Spiel</span>
          </button>
        {/if}
        <button class="menu-btn" onclick={backToMenu}>
          <span>{isOnline ? 'Spiel verlassen' : 'Zum Menü'}</span>
        </button>
      </aside>

      <div class="grid {difficulty}">
        {#each cards as card (card.id)}
          <button
            class="card"
            class:flipped={card.flipped}
            class:matched={card.matched}
            onclick={() => flipCard(card)}
            disabled={card.matched || isChecking || (gameMode === 'single' && currentPlayer === 2) || (isOnline && !onlineIsMyTurn)}
            aria-label={card.flipped || card.matched ? card.name : 'Verdeckte Karte'}
          >
            <div class="card-inner">
              <div class="card-back">
                <div class="card-back-pattern"></div>
                <div class="card-back-overlay"></div>
              </div>
              <div class="card-front">
                <span class="emoji">{card.name}</span>
              </div>
            </div>
          </button>
        {/each}
      </div>
    </div>
  </div>
{/if}
</div>

<style>
  /* ── Theme Variables ── */
  .theme-dark {
    --bg-top: #1a1c2e;
    --bg-bottom: #0f1019;
    --text-primary: #f0f1f8;
    --text-secondary: #c2c5e0;
    --text-muted: #8b90b0;
    --text-dim: #6b7090;
    --surface: rgba(255, 255, 255, 0.04);
    --surface-2: rgba(255, 255, 255, 0.03);
    --surface-hover: rgba(255, 255, 255, 0.08);
    --border: rgba(255, 255, 255, 0.07);
    --border-soft: rgba(255, 255, 255, 0.05);
    --border-hover: rgba(255, 255, 255, 0.14);
    --card-back-bg: linear-gradient(145deg, #252840, #1a1c2e);
    --card-back-border: rgba(255, 255, 255, 0.08);
    --card-front-bg: linear-gradient(145deg, #2a2d48, #1e2138);
    --menu-card-bg: linear-gradient(145deg, #1e2138, #161828);
    --overlay-bg: rgba(15, 16, 25, 0.82);
    --winner-card-bg: linear-gradient(145deg, #1e2138, #161828);
    --winner-border: rgba(110, 231, 183, 0.25);
    --winner-shadow: 0 0 60px rgba(110, 231, 183, 0.15), 0 20px 60px rgba(0, 0, 0, 0.5);
    --title-gradient: linear-gradient(135deg, #6ee7b7 0%, #38bdf8 50%, #818cf8 100%);
    --toggle-bg: rgba(255, 255, 255, 0.06);
    --toggle-border: rgba(255, 255, 255, 0.1);
    --pattern-stroke: rgba(110, 231, 183, 0.25);
    --pattern-green: rgba(110, 231, 183, 0.12);
    --pattern-blue: rgba(96, 165, 250, 0.12);
    --card-front-border: rgba(110, 231, 183, 0.3);
    --card-hover-border: rgba(110, 231, 183, 0.35);
    --card-glow: rgba(110, 231, 183, 0.12);
    --orb-1: rgba(110, 231, 183, 0.08);
    --orb-2: rgba(96, 165, 250, 0.07);
    --shadow-card: 0 4px 24px rgba(0, 0, 0, 0.25);
    --divider: rgba(255, 255, 255, 0.1);
  }

  .theme-light {
    --bg-top: #eef0f7;
    --bg-bottom: #dce0ec;
    --text-primary: #1a1c2e;
    --text-secondary: #3a3d52;
    --text-muted: #6b7090;
    --text-dim: #9499b0;
    --surface: rgba(255, 255, 255, 0.65);
    --surface-2: rgba(255, 255, 255, 0.5);
    --surface-hover: rgba(255, 255, 255, 0.85);
    --border: rgba(0, 0, 0, 0.08);
    --border-soft: rgba(0, 0, 0, 0.06);
    --border-hover: rgba(0, 0, 0, 0.16);
    --card-back-bg: linear-gradient(145deg, #ffffff, #e6e9f2);
    --card-back-border: rgba(0, 0, 0, 0.1);
    --card-front-bg: linear-gradient(145deg, #ffffff, #eef1f8);
    --menu-card-bg: linear-gradient(145deg, #ffffff, #eef1f8);
    --overlay-bg: rgba(200, 206, 222, 0.82);
    --winner-card-bg: linear-gradient(145deg, #ffffff, #eef1f8);
    --winner-border: rgba(52, 211, 153, 0.3);
    --winner-shadow: 0 0 60px rgba(52, 211, 153, 0.12), 0 20px 60px rgba(0, 0, 0, 0.12);
    --title-gradient: linear-gradient(135deg, #059669 0%, #2563eb 50%, #4f46e5 100%);
    --toggle-bg: rgba(255, 255, 255, 0.7);
    --toggle-border: rgba(0, 0, 0, 0.1);
    --pattern-stroke: rgba(52, 211, 153, 0.35);
    --pattern-green: rgba(52, 211, 153, 0.12);
    --pattern-blue: rgba(96, 165, 250, 0.12);
    --card-front-border: rgba(52, 211, 153, 0.4);
    --card-hover-border: rgba(52, 211, 153, 0.45);
    --card-glow: rgba(52, 211, 153, 0.1);
    --orb-1: rgba(52, 211, 153, 0.1);
    --orb-2: rgba(96, 165, 250, 0.09);
    --shadow-card: 0 4px 24px rgba(0, 0, 0, 0.08);
    --divider: rgba(0, 0, 0, 0.1);
  }

  /* ── App Shell ── */
  .app {
    position: relative;
    min-height: 100svh;
    background: radial-gradient(ellipse at top, var(--bg-top) 0%, var(--bg-bottom) 100%);
    transition: background 0.4s ease;
  }

  .bg-orb {
    position: fixed;
    border-radius: 50%;
    filter: blur(80px);
    pointer-events: none;
    z-index: 0;
    animation: orbFloat 20s ease-in-out infinite;
  }

  .orb-1 {
    width: 400px;
    height: 400px;
    top: -100px;
    left: -100px;
    background: var(--orb-1);
  }

  .orb-2 {
    width: 350px;
    height: 350px;
    bottom: -100px;
    right: -80px;
    background: var(--orb-2);
    animation-delay: -10s;
  }

  @keyframes orbFloat {
    0%, 100% { transform: translate(0, 0); }
    50% { transform: translate(40px, 30px); }
  }

  /* ── Toggle Group ── */
  .toggle-group {
    position: fixed;
    top: 18px;
    right: 18px;
    z-index: 300;
    display: flex;
    flex-direction: column;
    gap: 8px;
    align-items: flex-end;
  }

  .style-toggle {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    height: 44px;
    padding: 0 14px 0 12px;
    border-radius: 22px;
    border: 1.5px solid var(--toggle-border);
    background: var(--toggle-bg);
    backdrop-filter: blur(12px);
    -webkit-backdrop-filter: blur(12px);
    cursor: pointer;
    transition: all 0.3s cubic-bezier(0.4, 0, 0.2, 1);
    font-family: inherit;
  }

  .style-toggle:hover {
    transform: scale(1.05);
    border-color: rgba(96, 165, 250, 0.4);
    box-shadow: 0 4px 16px rgba(96, 165, 250, 0.12);
  }

  .style-toggle.style-toggle-changed {
    background: linear-gradient(135deg, rgba(52, 211, 153, 0.24), rgba(96, 165, 250, 0.2));
    border-color: rgba(52, 211, 153, 0.7);
    box-shadow: 0 3px 12px var(--card-glow);
  }

  .style-toggle.style-toggle-changed:hover {
    border-color: rgba(52, 211, 153, 0.85);
  }

  .style-toggle-inner {
    font-size: 1.1rem;
    line-height: 1;
    transition: transform 0.35s cubic-bezier(0.34, 1.56, 0.64, 1);
  }

  .style-toggle:hover .style-toggle-inner {
    transform: rotate(15deg) scale(1.1);
  }

  .style-toggle-label {
    font-size: 0.78rem;
    font-weight: 600;
    color: var(--text-secondary);
    letter-spacing: 0.3px;
    white-space: nowrap;
  }

  /* ── Theme Toggle ── */
  .theme-toggle {
    width: 44px;
    height: 44px;
    border-radius: 50%;
    border: 1.5px solid var(--toggle-border);
    background: var(--toggle-bg);
    backdrop-filter: blur(12px);
    -webkit-backdrop-filter: blur(12px);
    cursor: pointer;
    display: flex;
    align-items: center;
    justify-content: center;
    transition: all 0.3s cubic-bezier(0.4, 0, 0.2, 1);
  }

  .theme-toggle.theme-toggle-dark {
    background: linear-gradient(145deg, rgba(30, 34, 58, 0.96), rgba(15, 16, 25, 0.96));
    border-color: rgba(110, 231, 183, 0.32);
    box-shadow: 0 3px 14px rgba(0, 0, 0, 0.2);
  }

  .theme-toggle.theme-toggle-light {
    background: linear-gradient(145deg, #ffffff, #dce8f8);
    border-color: rgba(37, 99, 235, 0.3);
    box-shadow: 0 3px 14px rgba(37, 99, 235, 0.16);
  }

  .theme-toggle:hover {
    transform: scale(1.1);
    border-color: rgba(110, 231, 183, 0.4);
    box-shadow: 0 4px 16px var(--card-glow);
  }

  .theme-icon {
    position: relative;
    width: 24px;
    height: 24px;
    display: flex;
    align-items: center;
    justify-content: center;
    font-size: 1.3rem;
    line-height: 1;
  }

  .icon-sun, .icon-moon {
    position: absolute;
    transition: opacity 0.3s ease, transform 0.3s ease;
  }

  .theme-icon.show-sun .icon-sun {
    opacity: 1;
    transform: rotate(0deg) scale(1);
  }
  .theme-icon.show-sun .icon-moon {
    opacity: 0;
    transform: rotate(180deg) scale(0);
  }

  .theme-icon:not(.show-sun) .icon-sun {
    opacity: 0;
    transform: rotate(-180deg) scale(0);
  }
  .theme-icon:not(.show-sun) .icon-moon {
    opacity: 1;
    transform: rotate(0deg) scale(1);
  }

  /* ── Shared Typography ── */
  .title {
    font-size: 2.2rem;
    font-weight: 800;
    margin: 0;
    letter-spacing: -1px;
    text-transform: uppercase;
    background: var(--title-gradient);
    -webkit-background-clip: text;
    background-clip: text;
    -webkit-text-fill-color: transparent;
    color: var(--text-primary);
  }

  .subtitle {
    font-size: 0.85rem;
    color: var(--text-dim);
    margin: 2px 0 0;
    letter-spacing: 1px;
    text-transform: uppercase;
  }

  /* ── Menu Screen ── */
  .menu-container {
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    gap: 40px;
    min-height: 100svh;
    box-sizing: border-box;
    padding: 24px;
    position: relative;
    z-index: 1;
  }

  .menu-header {
    text-align: center;
  }

  .menu-header .title {
    font-size: 3.2rem;
  }

  .menu-cards {
    display: flex;
    gap: 24px;
    flex-wrap: wrap;
    justify-content: center;
  }

  .menu-card {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 10px;
    width: 250px;
    padding: 40px 28px;
    border-radius: 22px;
    background: var(--menu-card-bg);
    border: 1.5px solid var(--border);
    cursor: pointer;
    transition: all 0.35s cubic-bezier(0.4, 0, 0.2, 1);
    color: var(--text-secondary);
    box-shadow: var(--shadow-card);
  }

  .menu-card:hover {
    transform: translateY(-8px);
    box-shadow: 0 16px 48px rgba(0, 0, 0, 0.2);
  }

  .menu-card.single:hover {
    border-color: rgba(96, 165, 250, 0.4);
    box-shadow: 0 16px 48px rgba(96, 165, 250, 0.15);
  }

  .menu-card.multi:hover {
    border-color: rgba(110, 231, 183, 0.4);
    box-shadow: 0 16px 48px rgba(110, 231, 183, 0.15);
  }

  .menu-card.online:hover {
    border-color: rgba(129, 140, 248, 0.45);
    box-shadow: 0 16px 48px rgba(129, 140, 248, 0.16);
  }

  .menu-card:disabled {
    cursor: not-allowed;
    opacity: 0.5;
    transform: none;
  }

  .menu-icon {
    font-size: 3.2rem;
    line-height: 1;
    margin-bottom: 6px;
    filter: drop-shadow(0 4px 12px rgba(0, 0, 0, 0.2));
    transition: transform 0.35s cubic-bezier(0.34, 1.56, 0.64, 1);
  }

  .menu-card:hover .menu-icon {
    transform: scale(1.15) translateY(-4px);
  }

  .menu-title {
    font-size: 1.35rem;
    font-weight: 700;
    margin: 0;
    color: var(--text-primary);
  }

  .menu-desc {
    font-size: 0.88rem;
    color: var(--text-muted);
    margin: 0;
    text-align: center;
  }

  /* ── Difficulty Selection ── */
  .difficulty-section {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 0;
    width: 100%;
    max-width: 720px;
    animation: fadeIn 0.35s ease;
  }

  .difficulty-top {
    width: 100%;
    display: flex;
    justify-content: flex-start;
  }

  .back-btn {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    padding: 8px 18px;
    font-size: 0.85rem;
    font-weight: 600;
    color: var(--text-muted);
    background: var(--surface);
    border: 1.5px solid var(--border);
    border-radius: 10px;
    cursor: pointer;
    transition: all 0.2s ease;
  }

  .back-arrow {
    font-size: 1rem;
    line-height: 1;
  }

  .back-btn:hover {
    color: var(--text-primary);
    background: var(--surface-hover);
    border-color: var(--border-hover);
    transform: translateX(-3px);
  }

  .difficulty-header {
    text-align: center;
    margin: 28px 0 36px;
  }

  .difficulty-heading {
    font-size: 1.6rem;
    font-weight: 800;
    margin: 0;
    color: var(--text-primary);
    letter-spacing: -0.5px;
  }

  .difficulty-sub {
    font-size: 0.88rem;
    color: var(--text-muted);
    margin: 6px 0 0;
    letter-spacing: 0.3px;
  }

  .difficulty-cards {
    display: grid;
    grid-template-columns: repeat(4, 1fr);
    gap: 16px;
    width: 100%;
  }

  .difficulty-card {
    position: relative;
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 10px;
    padding: 32px 16px 24px;
    border-radius: 18px;
    background: var(--menu-card-bg);
    border: 2px solid var(--border);
    cursor: pointer;
    transition: all 0.35s cubic-bezier(0.4, 0, 0.2, 1);
    color: var(--text-secondary);
    box-shadow: var(--shadow-card);
    overflow: hidden;
  }

  .difficulty-card-glow {
    position: absolute;
    top: -40%;
    left: 50%;
    transform: translateX(-50%);
    width: 120%;
    height: 80%;
    border-radius: 50%;
    filter: blur(30px);
    opacity: 0;
    transition: opacity 0.35s ease;
    pointer-events: none;
  }

  .difficulty-card-glow.easy   { background: rgba(52, 211, 153, 0.25); }
  .difficulty-card-glow.medium { background: rgba(251, 191, 36, 0.25); }
  .difficulty-card-glow.hard   { background: rgba(249, 115, 22, 0.25); }
  .difficulty-card-glow.expert { background: rgba(248, 113, 113, 0.25); }

  .difficulty-card:hover .difficulty-card-glow {
    opacity: 1;
  }

  .difficulty-card:hover {
    transform: translateY(-8px);
    box-shadow: 0 16px 48px rgba(0, 0, 0, 0.25);
  }

  .difficulty-card.easy:hover   { border-color: rgba(52, 211, 153, 0.5); }
  .difficulty-card.medium:hover { border-color: rgba(251, 191, 36, 0.5); }
  .difficulty-card.hard:hover   { border-color: rgba(249, 115, 22, 0.5); }
  .difficulty-card.expert:hover { border-color: rgba(248, 113, 113, 0.5); }

  .difficulty-icon {
    font-size: 2.6rem;
    line-height: 1;
    filter: drop-shadow(0 4px 8px rgba(0, 0, 0, 0.2));
    transition: transform 0.35s cubic-bezier(0.34, 1.56, 0.64, 1);
    position: relative;
    z-index: 1;
  }

  .difficulty-card:hover .difficulty-icon {
    transform: scale(1.2) translateY(-3px);
  }

  .difficulty-title {
    font-size: 1.15rem;
    font-weight: 700;
    margin: 0;
    color: var(--text-primary);
    position: relative;
    z-index: 1;
  }

  .difficulty-desc {
    font-size: 0.78rem;
    color: var(--text-muted);
    margin: 0;
    position: relative;
    z-index: 1;
  }

  .difficulty-bar {
    width: 60%;
    height: 4px;
    border-radius: 2px;
    background: var(--border);
    margin-top: 4px;
    overflow: hidden;
    position: relative;
    z-index: 1;
  }

  .difficulty-bar-fill {
    display: block;
    height: 100%;
    border-radius: 2px;
    transition: width 0.3s ease;
  }

  .difficulty-bar-fill.easy   { width: 25%; background: linear-gradient(90deg, #34d399, #6ee7b7); }
  .difficulty-bar-fill.medium { width: 50%; background: linear-gradient(90deg, #fbbf24, #f59e0b); }
  .difficulty-bar-fill.hard   { width: 75%; background: linear-gradient(90deg, #f97316, #ea580c); }
  .difficulty-bar-fill.expert { width: 100%; background: linear-gradient(90deg, #f87171, #ef4444); }

  @media (max-width: 600px) {
    .difficulty-cards {
      grid-template-columns: repeat(2, 1fr);
    }
  }

  /* ── Online Multiplayer ── */
  .difficulty-card.selected {
    border-color: #6ee7b7;
    box-shadow: 0 0 0 2px rgba(110, 231, 183, 0.28), var(--shadow-card);
  }

  .online-actions {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    justify-content: center;
    gap: 14px;
    margin-top: 28px;
  }

  .online-actions .restart-btn {
    min-width: 150px;
  }

  .restart-btn.quick {
    color: var(--text-primary);
    background: var(--surface-hover);
    border: 1.5px solid var(--border-hover);
  }

  .restart-btn.quick:hover {
    transform: translateY(-2px);
    box-shadow: 0 6px 20px rgba(0, 0, 0, 0.15);
  }

  .restart-btn:disabled,
  .menu-btn:disabled,
  .copy-code:disabled {
    cursor: not-allowed;
    opacity: 0.5;
    transform: none;
  }

  .online-join {
    display: flex;
    align-items: center;
    gap: 10px;
  }

  .online-join input {
    width: 150px;
    padding: 12px 16px;
    font-size: 0.95rem;
    font-weight: 700;
    letter-spacing: 3px;
    text-align: center;
    text-transform: uppercase;
    color: var(--text-primary);
    background: var(--surface);
    border: 1.5px solid var(--border);
    border-radius: 12px;
    outline: none;
  }

  .online-join input:focus {
    border-color: #6ee7b7;
  }

  .online-error {
    max-width: 520px;
    margin: 22px 0 0;
    padding: 10px 16px;
    border-radius: 10px;
    color: #fca5a5;
    background: rgba(239, 68, 68, 0.1);
    border: 1px solid rgba(239, 68, 68, 0.25);
    font-size: 0.88rem;
    text-align: center;
  }

  .online-waiting {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 14px;
    padding: 36px 20px;
    text-align: center;
  }

  .waiting-spinner {
    width: 46px;
    height: 46px;
    border-radius: 50%;
    border: 4px solid var(--border);
    border-top-color: #6ee7b7;
    animation: spin 0.9s linear infinite;
  }

  @keyframes spin {
    to { transform: rotate(360deg); }
  }

  .waiting-title {
    margin: 0;
    font-size: 1.15rem;
    font-weight: 700;
    color: var(--text-primary);
  }

  .waiting-code {
    margin: 6px 0 0;
    font-size: 0.8rem;
    text-transform: uppercase;
    letter-spacing: 1px;
    color: var(--text-muted);
  }

  .online-code-row {
    display: flex;
    align-items: center;
    gap: 14px;
  }

  .online-code {
    font-size: 2rem;
    font-weight: 800;
    letter-spacing: 8px;
    color: #6ee7b7;
  }

  .copy-code {
    padding: 6px 12px;
    font-size: 0.8rem;
    color: var(--text-secondary);
    background: var(--surface);
    border: 1.5px solid var(--border);
    border-radius: 8px;
    cursor: pointer;
  }

  .copy-code:hover {
    background: var(--surface-hover);
  }

  .waiting-hint {
    margin: 0 0 6px;
    font-size: 0.85rem;
    color: var(--text-muted);
  }

  /* ── Game Container ── */
  .game-container {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 20px;
    padding: 28px 20px;
    min-height: 100svh;
    box-sizing: border-box;
    position: relative;
    z-index: 1;
    overflow: hidden;
  }

  .game-container.game-over-active {
    overflow: hidden;
  }

  .game-header {
    text-align: center;
  }

  .play-area {
    display: flex;
    align-items: center;
    gap: 28px;
  }

  /* ── Sidebar ── */
  .sidebar {
    display: flex;
    flex-direction: column;
    gap: 14px;
    width: 200px;
    flex-shrink: 0;
  }

  .scoreboard {
    display: flex;
    flex-direction: column;
    gap: 10px;
  }

  .player {
    display: flex;
    align-items: center;
    gap: 14px;
    padding: 14px 16px;
    border-radius: 14px;
    background: var(--surface);
    border: 1.5px solid var(--border);
    transition: all 0.3s cubic-bezier(0.4, 0, 0.2, 1);
    backdrop-filter: blur(8px);
    -webkit-backdrop-filter: blur(8px);
  }

  .player.active {
    background: var(--surface-hover);
    border-color: rgba(110, 231, 183, 0.4);
    box-shadow: 0 0 24px rgba(110, 231, 183, 0.12);
  }

  .player-avatar {
    width: 38px;
    height: 38px;
    border-radius: 10px;
    display: flex;
    align-items: center;
    justify-content: center;
    font-size: 1.1rem;
    font-weight: 800;
    color: #fff;
    flex-shrink: 0;
    transition: all 0.3s ease;
  }

  .player-avatar.p1 {
    background: linear-gradient(135deg, #34d399, #059669);
  }

  .player-avatar.p2 {
    background: linear-gradient(135deg, #60a5fa, #2563eb);
  }

  .player.active .player-avatar {
    transform: scale(1.1);
    box-shadow: 0 0 12px rgba(255, 255, 255, 0.2);
  }

  .player-info {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }

  .player-label {
    font-size: 0.78rem;
    color: var(--text-muted);
    letter-spacing: 0.5px;
  }

  .player-score {
    font-size: 1.6rem;
    font-weight: 800;
    color: var(--text-primary);
    line-height: 1;
  }

  /* ── Stats ── */
  .stats {
    display: flex;
    gap: 10px;
  }

  .stat {
    flex: 1;
    display: flex;
    flex-direction: column;
    align-items: center;
    padding: 12px 8px;
    border-radius: 12px;
    background: var(--surface-2);
    border: 1px solid var(--border-soft);
  }

  .stat-value {
    font-size: 1.3rem;
    font-weight: 700;
    color: var(--text-primary);
    line-height: 1;
  }

  .stat-label {
    font-size: 0.72rem;
    color: var(--text-dim);
    margin-top: 4px;
    letter-spacing: 0.5px;
    text-transform: uppercase;
  }

  /* ── Status ── */
  .status-box {
    padding: 14px 16px;
    border-radius: 12px;
    background: var(--surface-2);
    border: 1px solid var(--border-soft);
    text-align: center;
    min-height: 50px;
    display: flex;
    align-items: center;
    justify-content: center;
  }

  .turn-text {
    display: flex;
    align-items: center;
    gap: 8px;
    font-size: 0.9rem;
    color: var(--text-secondary);
  }

  .turn-dot {
    width: 10px;
    height: 10px;
    border-radius: 50%;
    animation: pulse 1.5s ease-in-out infinite;
  }

  .turn-dot.p1 {
    background: #34d399;
    box-shadow: 0 0 8px rgba(52, 211, 153, 0.5);
  }

  .turn-dot.p2 {
    background: #60a5fa;
    box-shadow: 0 0 8px rgba(96, 165, 250, 0.5);
  }

  @keyframes pulse {
    0%, 100% { opacity: 1; transform: scale(1); }
    50% { opacity: 0.5; transform: scale(0.8); }
  }

  .game-over {
    font-size: 1.05rem;
    font-weight: 700;
    background: linear-gradient(135deg, #fbbf24, #f59e0b);
    -webkit-background-clip: text;
    background-clip: text;
    -webkit-text-fill-color: transparent;
  }

  /* ── Buttons ── */
  .restart-btn {
    padding: 14px 24px;
    font-size: 0.95rem;
    font-weight: 700;
    color: #0f1019;
    background: linear-gradient(135deg, #6ee7b7, #34d399);
    border: none;
    border-radius: 12px;
    cursor: pointer;
    transition: all 0.2s ease;
    letter-spacing: 0.5px;
  }

  .restart-btn:hover {
    transform: translateY(-2px);
    box-shadow: 0 6px 20px rgba(110, 231, 183, 0.35);
  }

  .restart-btn:active {
    transform: translateY(0);
  }

  .menu-btn {
    padding: 12px 24px;
    font-size: 0.88rem;
    font-weight: 600;
    color: var(--text-secondary);
    background: var(--surface);
    border: 1.5px solid var(--border);
    border-radius: 12px;
    cursor: pointer;
    transition: all 0.2s ease;
    letter-spacing: 0.5px;
  }

  .menu-btn:hover {
    background: var(--surface-hover);
    border-color: var(--border-hover);
  }

  /* ── Card Grid ── */
  .grid {
    display: grid;
    --card-size: 82px;
    --gap: 10px;
    grid-template-columns: repeat(var(--cols, 6), var(--card-size));
    gap: var(--gap);
  }

  .grid.easy   { --cols: 4; }
  .grid.medium { --cols: 6; }
  .grid.hard   { --cols: 6; --card-size: 68px; }
  .grid.expert { --cols: 8; --card-size: 58px; }

  .card {
    width: var(--card-size);
    height: var(--card-size);
    cursor: pointer;
    border: none;
    border-radius: 14px;
    padding: 0;
    background: transparent;
    perspective: 800px;
  }

  .card:disabled {
    cursor: default;
  }

  .card-inner {
    position: relative;
    width: 100%;
    height: 100%;
    transform-style: preserve-3d;
    transition: transform 0.5s cubic-bezier(0.4, 0, 0.2, 1);
  }

  .card.flipped .card-inner,
  .card.matched .card-inner {
    transform: rotateY(180deg);
  }

  .card-back,
  .card-front {
    position: absolute;
    inset: 0;
    border-radius: 14px;
    display: flex;
    align-items: center;
    justify-content: center;
    backface-visibility: hidden;
    -webkit-backface-visibility: hidden;
  }

  .card-back {
    background: var(--card-back-bg);
    border: 1.5px solid var(--card-back-border);
    transition: all 0.2s ease;
    box-shadow: 0 2px 8px rgba(0, 0, 0, 0.1);
  }

  .card-back-pattern {
    width: calc(var(--card-size) * 0.34);
    height: calc(var(--card-size) * 0.34);
    border-radius: 8px;
    border: 2px solid var(--pattern-stroke);
    background:
      linear-gradient(45deg, transparent 46%, var(--pattern-green) 47%, var(--pattern-green) 53%, transparent 54%),
      linear-gradient(-45deg, transparent 46%, var(--pattern-blue) 47%, var(--pattern-blue) 53%, transparent 54%);
    transition: all 0.2s ease;
  }

  .card-back-overlay {
    position: absolute;
    inset: 0;
    border-radius: 14px;
    opacity: 0;
    pointer-events: none;
    transition: opacity 0.3s ease;
    overflow: hidden;
  }

  /* ── Card Style: Dots ── */
  .app[data-card-style='dots'] .card-back-pattern { display: none; }
  .app[data-card-style='dots'] .card-back-overlay {
    opacity: 1;
    background-image: radial-gradient(circle, var(--pattern-green) 25%, transparent 26%);
    background-size: calc(var(--card-size) * 0.24) calc(var(--card-size) * 0.24);
    background-position: center;
  }

  /* ── Card Style: Waves ── */
  .app[data-card-style='waves'] .card-back-pattern { display: none; }
  .app[data-card-style='waves'] .card-back-overlay {
    opacity: 1;
    background-image:
      repeating-linear-gradient(
        0deg,
        transparent 0,
        transparent calc(var(--card-size) * 0.13),
        var(--pattern-green) calc(var(--card-size) * 0.13),
        var(--pattern-green) calc(var(--card-size) * 0.15),
        transparent calc(var(--card-size) * 0.15),
        transparent calc(var(--card-size) * 0.26)
      );
  }

  /* ── Card Style: Stripes ── */
  .app[data-card-style='stripes'] .card-back-pattern { display: none; }
  .app[data-card-style='stripes'] .card-back-overlay {
    opacity: 1;
    background-image: repeating-linear-gradient(
      45deg,
      transparent 0,
      transparent 5px,
      var(--pattern-green) 5px,
      var(--pattern-green) 7px,
      transparent 7px,
      transparent 13px,
      var(--pattern-blue) 13px,
      var(--pattern-blue) 15px
    );
  }

  /* ── Card Style: Grid ── */
  .app[data-card-style='grid'] .card-back-pattern { display: none; }
  .app[data-card-style='grid'] .card-back-overlay {
    opacity: 1;
    background-image:
      linear-gradient(var(--pattern-green) 1px, transparent 1px),
      linear-gradient(90deg, var(--pattern-green) 1px, transparent 1px),
      linear-gradient(var(--pattern-blue) 1px, transparent 1px),
      linear-gradient(90deg, var(--pattern-blue) 1px, transparent 1px);
    background-size:
      calc(var(--card-size) * 0.28) calc(var(--card-size) * 0.28),
      calc(var(--card-size) * 0.28) calc(var(--card-size) * 0.28),
      calc(var(--card-size) * 0.14) calc(var(--card-size) * 0.14),
      calc(var(--card-size) * 0.14) calc(var(--card-size) * 0.14);
    background-position: center;
  }

  /* ── Card Style: Swirl ── */
  .app[data-card-style='swirl'] .card-back-pattern { display: none; }
  .app[data-card-style='swirl'] .card-back-overlay {
    opacity: 1;
    background-image:
      radial-gradient(circle at 50% 50%, var(--pattern-green) 0%, transparent 8%),
      conic-gradient(
        from 0deg,
        var(--pattern-green) 0deg,
        transparent 60deg,
        var(--pattern-blue) 120deg,
        transparent 180deg,
        var(--pattern-green) 240deg,
        transparent 300deg,
        var(--pattern-blue) 360deg
      );
    background-size:
      calc(var(--card-size) * 0.2) calc(var(--card-size) * 0.2),
      100% 100%;
    background-position: center;
  }

  .card:not(:disabled):hover .card-back {
    border-color: var(--card-hover-border);
    box-shadow: 0 6px 20px var(--card-glow);
    transform: translateY(-2px);
  }

  .card:not(:disabled):hover .card-back-pattern {
    border-color: rgba(110, 231, 183, 0.5);
    transform: scale(1.12);
  }

  .card:not(:disabled):hover .card-back-overlay {
    filter: brightness(1.3);
  }

  .card-front {
    background: var(--card-front-bg);
    border: 1.5px solid var(--card-front-border);
    transform: rotateY(180deg);
  }

  .emoji {
    font-size: calc(var(--card-size) * 0.52);
    line-height: 1;
    filter: drop-shadow(0 2px 4px rgba(0, 0, 0, 0.2));
    transition: transform 0.3s ease, filter 0.3s ease;
  }

  .app[data-emoji-style='bubble'] .emoji {
    display: flex;
    align-items: center;
    justify-content: center;
    width: calc(var(--card-size) * 0.62);
    height: calc(var(--card-size) * 0.62);
    border-radius: 50%;
    background: rgba(255, 255, 255, 0.2);
    box-shadow: inset 0 1px 8px rgba(255, 255, 255, 0.3), 0 4px 12px rgba(0, 0, 0, 0.16);
    transform: scale(0.92);
  }

  .app[data-emoji-style='neon'] .emoji {
    filter: drop-shadow(0 0 4px rgba(110, 231, 183, 0.9)) drop-shadow(0 0 12px rgba(96, 165, 250, 0.7));
    transform: scale(1.05);
  }

  .app[data-emoji-style='soft'] .emoji {
    filter: grayscale(0.15) saturate(0.8) drop-shadow(0 5px 5px rgba(0, 0, 0, 0.18));
    transform: scale(0.95);
  }

  .card:not(:disabled):hover .emoji {
    transform: scale(1.08);
  }

  .card.matched .card-front {
    border-color: rgba(110, 231, 183, 0.6);
    box-shadow: 0 0 20px rgba(110, 231, 183, 0.25);
    animation: matchPop 0.4s ease;
  }

  @keyframes matchPop {
    0% { transform: rotateY(180deg) scale(1); }
    50% { transform: rotateY(180deg) scale(1.12); }
    100% { transform: rotateY(180deg) scale(1); }
  }

  .card.matched {
    opacity: 0;
    transition: opacity 0.6s ease 0.4s, transform 0.6s ease 0.4s;
    transform: scale(0.85);
    pointer-events: none;
  }

  /* ── Confetti ── */
  .confetti-layer {
    position: fixed;
    inset: 0;
    pointer-events: none;
    z-index: 100;
    overflow: hidden;
  }

  .confetti {
    position: absolute;
    top: -40px;
    width: var(--size);
    height: var(--size);
    animation: confettiFall linear forwards;
  }

  .confetti-emoji {
    font-size: calc(var(--size) * 1.6);
    line-height: 1;
    display: block;
    animation: confettiSpin linear forwards;
    animation-duration: inherit;
  }

  .confetti-shape {
    display: block;
    width: var(--size);
    height: var(--size);
    background: var(--color);
    border-radius: 3px;
    animation: confettiSpin linear forwards;
    animation-duration: inherit;
  }

  @keyframes confettiFall {
    0% {
      transform: translateY(0) rotate(var(--rotate));
      opacity: 1;
    }
    90% {
      opacity: 1;
    }
    100% {
      transform: translateY(110vh) rotate(var(--rotate));
      opacity: 0;
    }
  }

  @keyframes confettiSpin {
    0% { transform: rotate(0deg) scale(1); }
    50% { transform: rotate(360deg) scale(1.1); }
    100% { transform: rotate(720deg) scale(0.9); }
  }

  /* ── Winner Overlay ── */
  .winner-overlay {
    position: fixed;
    inset: 0;
    background: var(--overlay-bg);
    backdrop-filter: blur(8px);
    -webkit-backdrop-filter: blur(8px);
    display: flex;
    align-items: center;
    justify-content: center;
    z-index: 200;
    cursor: pointer;
    animation: fadeIn 0.4s ease;
  }

  @keyframes fadeIn {
    from { opacity: 0; }
    to { opacity: 1; }
  }

  .winner-card {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 8px;
    padding: 44px 52px;
    border-radius: 24px;
    background: var(--winner-card-bg);
    border: 1.5px solid var(--winner-border);
    box-shadow: var(--winner-shadow);
    animation: winnerPop 0.5s cubic-bezier(0.34, 1.56, 0.64, 1);
  }

  @keyframes winnerPop {
    0% { transform: scale(0.5) translateY(20px); opacity: 0; }
    100% { transform: scale(1) translateY(0); opacity: 1; }
  }

  .winner-trophy {
    font-size: 4rem;
    line-height: 1;
    animation: trophyBounce 1.5s ease-in-out infinite;
    filter: drop-shadow(0 4px 12px rgba(251, 191, 36, 0.4));
  }

  @keyframes trophyBounce {
    0%, 100% { transform: translateY(0); }
    50% { transform: translateY(-10px); }
  }

  .winner-title {
    font-size: 1.85rem;
    font-weight: 800;
    margin: 8px 0 0;
    color: var(--text-primary);
    letter-spacing: -0.5px;
  }

  .winner-subtitle {
    font-size: 1rem;
    color: var(--text-muted);
    margin: 0;
  }

  .winner-scores {
    display: flex;
    align-items: center;
    gap: 24px;
    margin: 20px 0 8px;
  }

  .winner-score-item {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 4px;
  }

  .winner-score-num {
    font-size: 2rem;
    font-weight: 800;
    line-height: 1;
  }

  .winner-score-item:first-child .winner-score-num {
    color: #34d399;
  }

  .winner-score-item:last-child .winner-score-num {
    color: #60a5fa;
  }

  .winner-score-label {
    font-size: 0.75rem;
    color: var(--text-dim);
    letter-spacing: 0.5px;
    text-transform: uppercase;
  }

  .winner-score-divider {
    width: 1px;
    height: 36px;
    background: var(--divider);
  }

  .winner-moves {
    font-size: 0.85rem;
    color: var(--text-dim);
    margin: 0 0 16px;
  }

  .winner-buttons {
    display: flex;
    flex-direction: column;
    gap: 10px;
    align-items: stretch;
  }

  .winner-restart {
    padding: 14px 32px;
    font-size: 1rem;
    font-weight: 700;
    color: #0f1019;
    background: linear-gradient(135deg, #6ee7b7, #34d399);
    border: none;
    border-radius: 12px;
    cursor: pointer;
    transition: all 0.2s ease;
    letter-spacing: 0.5px;
  }

  .winner-restart:hover {
    transform: translateY(-2px);
    box-shadow: 0 6px 20px rgba(110, 231, 183, 0.35);
  }

  .winner-menu {
    padding: 10px 32px;
    font-size: 0.88rem;
    font-weight: 600;
    color: var(--text-secondary);
    background: var(--surface);
    border: 1.5px solid var(--border);
    border-radius: 12px;
    cursor: pointer;
    transition: all 0.2s ease;
    letter-spacing: 0.5px;
  }

  .winner-menu:hover {
    background: var(--surface-hover);
    border-color: var(--border-hover);
  }

  /* ── Responsive ── */
  @media (max-width: 760px) {
    .play-area {
      flex-direction: column-reverse;
      align-items: center;
      gap: 16px;
    }

    .sidebar {
      width: 100%;
      max-width: 380px;
      flex-direction: row;
      flex-wrap: wrap;
      align-items: center;
      justify-content: center;
    }

    .scoreboard {
      flex-direction: row;
      flex: 1 1 100%;
    }

    .player {
      flex: 1;
    }

    .stats {
      flex: 1 1 100%;
    }

    .status-box {
      flex: 1 1 100%;
    }

    .restart-btn {
      flex: 1 1 45%;
    }

    .menu-btn {
      flex: 1 1 45%;
    }

    .grid {
      --card-size: 52px;
      --gap: 7px;
    }

    .grid.hard { --card-size: 46px; }
    .grid.expert { --card-size: 40px; }

    .title {
      font-size: 1.8rem;
    }

    .menu-header .title {
      font-size: 2.4rem;
    }

    .menu-card {
      width: 100%;
      max-width: 300px;
    }

    .bg-orb {
      display: none;
    }
  }

  @media (max-width: 380px) {
    .grid {
      --card-size: 40px;
      --gap: 5px;
    }

    .grid.hard { --card-size: 36px; }
    .grid.expert { --card-size: 32px; }
  }
</style>
