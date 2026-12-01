-- Let a reloaded client rediscover its server-side game/queue state.

create or replace function public.game_get_my_session()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := (select auth.uid());
  v_room uuid;
  v_code text;
  v_status text;
  v_difficulty text;
begin
  if v_user is null then
    raise exception 'Not authenticated';
  end if;

  delete from public.matchmaking_queue
  where created_at < now() - interval '5 minutes';

  select id, code, status into v_room, v_code, v_status
  from public.game_rooms
  where (host_id = v_user or guest_id = v_user)
    and status in ('waiting', 'active')
  order by case status when 'active' then 0 else 1 end, created_at desc
  limit 1;

  if v_room is not null then
    return jsonb_build_object(
      'status', 'room',
      'room_id', v_room,
      'code', v_code,
      'room_status', v_status
    );
  end if;

  select difficulty into v_difficulty
  from public.matchmaking_queue
  where player_id = v_user;

  if v_difficulty is not null then
    return jsonb_build_object('status', 'queued', 'difficulty', v_difficulty);
  end if;

  return jsonb_build_object('status', 'menu');
end;
$$;

revoke all on function public.game_get_my_session() from public, anon;
grant execute on function public.game_get_my_session() to authenticated;
