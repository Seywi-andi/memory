-- Follow-up hardening for the game backend.

-- Supabase's default privileges grant EXECUTE to anon on new functions in public.
-- Game RPCs require a real (anonymous) Supabase Auth session, so anon must not
-- be able to call them even though auth.uid() would make them harmless.
revoke all on function public.game_create_room(text) from anon;
revoke all on function public.game_join_room(text) from anon;
revoke all on function public.game_join_queue(text) from anon;
revoke all on function public.game_leave_queue() from anon;
revoke all on function public.game_leave_room(uuid) from anon;
revoke all on function public.game_get_state(uuid) from anon;
revoke all on function public.game_flip_card(uuid, integer) from anon;

-- Cover foreign keys used by membership checks and game queries.
create index game_cards_matched_by_idx on public.game_cards (matched_by);
create index game_moves_player_id_idx on public.game_moves (player_id);
create index game_rooms_current_turn_idx on public.game_rooms (current_turn);
create index game_rooms_guest_id_idx on public.game_rooms (guest_id);
create index game_rooms_host_id_idx on public.game_rooms (host_id);
create index game_rooms_pending_player_id_idx on public.game_rooms (pending_player_id);
create index game_rooms_winner_id_idx on public.game_rooms (winner_id);
create index game_seats_player_id_idx on public.game_seats (player_id);
create index matchmaking_queue_difficulty_created_idx
  on public.matchmaking_queue (difficulty, created_at);
