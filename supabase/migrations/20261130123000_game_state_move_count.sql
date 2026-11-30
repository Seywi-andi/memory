-- Expose an accurate turn count to clients. game_rooms.move_count also counts
-- bookkeeping events (create/join/finish), so derive moves from real turns.

create or replace function public.game_get_state(p_room_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := (select auth.uid());
  v_room public.game_rooms%rowtype;
  v_cards jsonb;
  v_seats jsonb;
begin
  select * into v_room
  from public.game_rooms
  where id = p_room_id and (host_id = v_user or guest_id = v_user);

  if not found then
    raise exception 'Not a member of this room';
  end if;

  select jsonb_agg(
           jsonb_build_object(
             'id', c.id,
             'position', c.position,
             'state', c.state,
             'matched_by', c.matched_by,
             'emoji', case when c.state in ('revealed', 'matched') then s.emoji else null end
           )
           order by c.position
         )
  into v_cards
  from public.game_cards c
  left join public.game_card_secrets s on s.card_id = c.id
  where c.room_id = p_room_id;

  select jsonb_agg(
           jsonb_build_object('player_id', st.player_id, 'seat_no', st.seat_no, 'pairs', st.pairs)
           order by st.seat_no
         )
  into v_seats
  from public.game_seats st
  where st.room_id = p_room_id;

  return jsonb_build_object(
    'room_id', p_room_id,
    'code', v_room.code,
    'status', v_room.status,
    'difficulty', v_room.difficulty,
    'pair_count', v_room.pair_count,
    'cols', v_room.cols,
    'current_turn', v_room.current_turn,
    'pending_position', v_room.pending_position,
    'winner_id', v_room.winner_id,
    'viewer_id', v_user,
    'seats', coalesce(v_seats, '[]'::jsonb),
    'cards', coalesce(v_cards, '[]'::jsonb),
    'version', v_room.move_count,
    'moves', (
      select count(*) from public.game_moves m
      where m.room_id = p_room_id and m.kind in ('match', 'mismatch')
    )
  );
end;
$$;

revoke all on function public.game_get_state(uuid) from public, anon;
grant execute on function public.game_get_state(uuid) to authenticated;
