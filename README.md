# Memory – Online Multiplayer

A Svelte 5 memory card game with local two-player, single-player vs. AI, and
server-authoritative online multiplayer backed by Supabase.

## Features

- **Single player** against a difficulty-scaled computer opponent
- **Local multiplayer** (two players on one device)
- **Online multiplayer** with:
  - private room codes
  - quick-match queue
  - anonymous sign-in (no accounts)
  - hidden decks and move validation on the server — clients cannot peek or send fake moves
  - real-time synchronisation through private Realtime channels

## Local development

```bash
npm install
cp .env.example .env.local   # then fill in your Supabase values
npm run dev
```

`npm run check` runs svelte-check and TypeScript. `npm run build` creates the
static site in `dist/`.

The Supabase URL and publishable key are public values and are included as
defaults in `src/lib/supabase.ts`, so online mode works in local and production
builds out of the box. To point the app at a different project, override them
with `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY` in `.env.local`.

## Supabase setup

The connected project is `https://ynklipfrocyfarxlbmzk.supabase.co`.

1. Apply the SQL files in [`supabase/migrations/`](supabase/migrations/) in
   filename order (or with `supabase db push` if you have the CLI installed).
2. In **Authentication → Providers**, enable **Anonymous Sign-Ins**.
3. In **Project Settings → API**, copy the **Project URL** and **publishable
   key** into `.env.local` as `VITE_SUPABASE_URL` and
   `VITE_SUPABASE_PUBLISHABLE_KEY`.
4. In **Realtime**, turn **off** "Allow public access" so the private-channel
   RLS policies are enforced.
5. For production traffic, enable CAPTCHA / Turnstile for anonymous sign-ins to
   limit abuse.

### How the backend works

- `public.game_rooms`, `game_seats`, `game_cards`, `game_moves` and
  `matchmaking_queue` store game state. Every table has RLS enabled.
- Card faces are in `public.game_card_secrets`, which has RLS enabled and **no
  policies or client grants**. Only `SECURITY DEFINER` RPCs can read it.
- Clients call `game_create_room`, `game_join_room`, `game_join_queue`,
  `game_flip_card`, `game_get_state`, `game_leave_queue` and `game_leave_room`.
  Each RPC resolves the caller with `auth.uid()` and validates the turn, card
  state and match result.
- `game_get_state` returns `emoji: null` for hidden cards, so the deck is never
  exposed before a server-authorised reveal.
- Realtime broadcasts on `room:<room_id>` (`card_flipped`, `match`, `mismatch`,
  `game_started`, `player_left`) and `user:<user_id>` (`match_found`). RLS
  policies on `realtime.messages` restrict subscriptions to room members and
  the matching user. Clients call `realtime.setAuth()` before subscribing.
- Broadcast events trigger a fresh `game_get_state` read. On a mismatch the
  server hides both cards immediately; the event carries both faces so the
  client can briefly animate them before hiding.
- `game_get_my_session` lets a reloaded page reconnect to its current queue
  entry or active room. The server remains the only source of truth; no game
  state is restored from `localStorage`.

### Unrelated tables

The project also contains `public.rabbits` and `public.rabbitholes` with RLS
disabled. They are not used by this game. If they are not intentional test
tables, enable RLS and add explicit policies for them.

## Deployment to GitHub Pages

The workflow deploys on pushes to `main`. Set **Settings → Pages → Source** to
**GitHub Actions**. The public Supabase URL and publishable key are compiled
into the bundle from `src/lib/supabase.ts`, so no repository secrets are
required. If you want to override them in CI, add these repository secrets:

- `VITE_SUPABASE_URL`
- `VITE_SUPABASE_PUBLISHABLE_KEY`

They are compiled into the static bundle at build time. The Vite base path is
derived from the repository name during the Actions build, so `npm run dev`
still works locally.

## IDE

[VS Code](https://code.visualstudio.com/) +
[Svelte extension](https://marketplace.visualstudio.com/items?itemName=svelte.svelte-vscode).
