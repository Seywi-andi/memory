alter table public.game_rooms
  add column if not exists mismatch_until timestamptz;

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
             'state', case
               when c.state = 'revealed'
                 and v_room.mismatch_until is not null
                 and v_room.mismatch_until <= now()
                 then 'hidden'
               else c.state
             end,
             'matched_by', c.matched_by,
             'emoji', case
               when c.state in ('revealed', 'matched')
                 and not (
                   c.state = 'revealed'
                   and v_room.mismatch_until is not null
                   and v_room.mismatch_until <= now()
                 )
                 then s.emoji
               else null
             end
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
    'mismatch_until', case
      when v_room.mismatch_until > now() then v_room.mismatch_until
      else null
    end,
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

create or replace function public.game_flip_card(p_room_id uuid, p_position integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := (select auth.uid());
  v_room public.game_rooms%rowtype;
  v_card public.game_cards%rowtype;
  v_emoji text;
  v_first_emoji text;
  v_first_position integer;
  v_other uuid;
  v_finished boolean := false;
begin
  if v_user is null then
    raise exception 'Not authenticated';
  end if;

  select * into v_room from public.game_rooms where id = p_room_id for update;
  if not found or (v_room.host_id <> v_user and v_room.guest_id <> v_user) then
    raise exception 'Not a member of this room';
  end if;
  if v_room.status <> 'active' then
    raise exception 'Game is not active';
  end if;
  if v_room.current_turn is distinct from v_user then
    raise exception 'Not your turn';
  end if;
  if v_room.mismatch_until > now() then
    raise exception 'Cards are being shown';
  end if;

  if v_room.mismatch_until is not null then
    update public.game_cards
    set state = 'hidden'
    where room_id = p_room_id and state = 'revealed';

    update public.game_rooms
    set mismatch_until = null
    where id = p_room_id;
  end if;

  select * into v_card
  from public.game_cards
  where room_id = p_room_id and position = p_position
  for update;
  if not found then
    raise exception 'Invalid card position';
  end if;
  if v_card.state <> 'hidden' then
    raise exception 'Card is already visible';
  end if;

  select emoji into v_emoji from public.game_card_secrets where card_id = v_card.id;

  if v_room.pending_position is null then
    update public.game_cards set state = 'revealed' where id = v_card.id;
    update public.game_rooms
    set pending_position = p_position, pending_player_id = v_user
    where id = p_room_id;

    perform game_private.log_move(
      p_room_id, v_user, 'flip', jsonb_build_object('position', p_position)
    );
    perform game_private.emit(
      p_room_id, 'card_flipped',
      jsonb_build_object('position', p_position, 'emoji', v_emoji, 'player_id', v_user)
    );

    return jsonb_build_object('result', 'first', 'position', p_position, 'emoji', v_emoji);
  end if;

  if v_room.pending_player_id is distinct from v_user then
    raise exception 'Pending card belongs to another player';
  end if;

  v_first_position := v_room.pending_position;
  select s.emoji into v_first_emoji
  from public.game_cards c
  join public.game_card_secrets s on s.card_id = c.id
  where c.room_id = p_room_id and c.position = v_first_position;

  v_other := case when v_room.host_id = v_user then v_room.guest_id else v_room.host_id end;

  if v_first_emoji = v_emoji then
    update public.game_cards
    set state = 'matched', matched_by = v_user
    where room_id = p_room_id and position in (v_first_position, p_position);

    update public.game_seats
    set pairs = pairs + 1
    where room_id = p_room_id and player_id = v_user;

    update public.game_rooms
    set pending_position = null, pending_player_id = null
    where id = p_room_id;

    perform game_private.log_move(
      p_room_id, v_user, 'match',
      jsonb_build_object('positions', jsonb_build_array(v_first_position, p_position), 'emoji', v_emoji)
    );

    select not exists (select 1 from public.game_cards where room_id = p_room_id and state <> 'matched')
    into v_finished;

    if v_finished then
      update public.game_rooms
      set status = 'finished', winner_id = v_user, finished_at = now()
      where id = p_room_id;

      update public.game_players
      set games_played = games_played + 1, games_won = games_won + 1
      where id = v_user;
      if v_other is not null then
        update public.game_players
        set games_played = games_played + 1
        where id = v_other;
      end if;

      perform game_private.log_move(
        p_room_id, v_user, 'finish', jsonb_build_object('winner_id', v_user)
      );
    end if;

    perform game_private.emit(
      p_room_id, 'match',
      jsonb_build_object(
        'positions', jsonb_build_array(v_first_position, p_position),
        'emoji', v_emoji,
        'player_id', v_user,
        'finished', v_finished,
        'winner_id', case when v_finished then v_user else null end
      )
    );

    return jsonb_build_object(
      'result', 'match',
      'positions', jsonb_build_array(v_first_position, p_position),
      'emoji', v_emoji,
      'player_id', v_user,
      'finished', v_finished
    );
  end if;

  update public.game_cards
  set state = 'revealed'
  where room_id = p_room_id and position in (v_first_position, p_position);

  update public.game_rooms
  set pending_position = null,
      pending_player_id = null,
      current_turn = v_other,
      mismatch_until = now() + interval '2 seconds'
  where id = p_room_id;

  perform game_private.log_move(
    p_room_id, v_user, 'mismatch',
    jsonb_build_object('positions', jsonb_build_array(v_first_position, p_position))
  );
  perform game_private.emit(
    p_room_id, 'mismatch',
    jsonb_build_object(
      'positions', jsonb_build_array(v_first_position, p_position),
      'emojis', jsonb_build_array(v_first_emoji, v_emoji),
      'player_id', v_user,
      'next_turn', v_other
    )
  );

  return jsonb_build_object(
    'result', 'mismatch',
    'positions', jsonb_build_array(v_first_position, p_position),
    'emojis', jsonb_build_array(v_first_emoji, v_emoji),
    'player_id', v_user,
    'next_turn', v_other
  );
end;
$$;

revoke all on function public.game_get_state(uuid) from public, anon;
grant execute on function public.game_get_state(uuid) to authenticated;
revoke all on function public.game_flip_card(uuid, integer) from public, anon;
grant execute on function public.game_flip_card(uuid, integer) to authenticated;