-- Quick match created rooms with two players but left them in "waiting"
-- status. Activate the room in the same transaction as the match.

create or replace function public.game_join_queue(p_difficulty text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := (select auth.uid());
  v_other uuid;
  v_room uuid;
  v_code text;
  v_pairs integer;
  v_cols integer;
begin
  if v_user is null then
    raise exception 'Not authenticated';
  end if;

  select p_pairs, p_cols into v_pairs, v_cols from game_private.difficulty_config(p_difficulty);
  if v_pairs is null then
    raise exception 'Invalid difficulty';
  end if;

  perform game_private.ensure_player(v_user);
  perform pg_advisory_xact_lock(726514);

  delete from public.matchmaking_queue where created_at < now() - interval '5 minutes';

  select q.player_id into v_other
  from public.matchmaking_queue q
  where q.difficulty = p_difficulty and q.player_id <> v_user
  order by q.created_at
  limit 1
  for update skip locked;

  if v_other is null then
    insert into public.matchmaking_queue (player_id, difficulty)
    values (v_user, p_difficulty)
    on conflict (player_id) do update
      set difficulty = excluded.difficulty, created_at = now();
    return jsonb_build_object('status', 'waiting', 'difficulty', p_difficulty);
  end if;

  delete from public.matchmaking_queue where player_id in (v_user, v_other);

  v_room := game_private.create_room(v_other, v_user, p_difficulty, v_pairs, v_cols);
  select code into v_code from public.game_rooms where id = v_room;

  update public.game_rooms
  set status = 'active',
      current_turn = case when random() < 0.5 then v_other else v_user end,
      started_at = now()
  where id = v_room;

  perform game_private.log_move(v_room, v_user, 'join', jsonb_build_object('matched', true));

  perform game_private.emit(v_room, 'game_started', jsonb_build_object('matched', true));
  perform game_private.emit_to_user(v_other, 'match_found', jsonb_build_object('room_id', v_room, 'code', v_code));
  perform game_private.emit_to_user(v_user, 'match_found', jsonb_build_object('room_id', v_room, 'code', v_code));

  return jsonb_build_object('status', 'matched', 'room_id', v_room, 'code', v_code);
end;
$$;

revoke all on function public.game_join_queue(text) from public, anon;
grant execute on function public.game_join_queue(text) to authenticated;
