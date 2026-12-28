-- Kickoff: football game booking.
-- Tables: profiles, games, bookings, messages.
-- All booking changes go through security-definer functions, so the rules
-- (capacity, waitlist, late cancellation) are enforced in one place and two
-- players can never take the last spot at the same time.


-- ---------------------------------------------------------------------------
-- Profiles
-- ---------------------------------------------------------------------------
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null default 'Player',
  avatar_url text,
  swish_number text,
  level smallint check (level between 1 and 5),
  position text check (position in ('any', 'goalkeeper', 'defender', 'midfielder', 'forward')),
  created_at timestamptz not null default now()
);

create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, display_name, avatar_url)
  values (
    new.id,
    coalesce(
      nullif(new.raw_user_meta_data ->> 'full_name', ''),
      nullif(new.raw_user_meta_data ->> 'name', ''),
      split_part(coalesce(new.email, 'Player'), '@', 1)
    ),
    new.raw_user_meta_data ->> 'avatar_url'
  );
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------------
-- Games
-- ---------------------------------------------------------------------------
create table public.games (
  id uuid primary key default gen_random_uuid(),
  -- Short, unguessable code used in share links: /g/<code>
  code text not null unique default lower(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8)),
  organiser_id uuid not null references public.profiles (id) on delete cascade,
  title text not null check (char_length(title) between 1 and 80),
  venue text not null check (char_length(venue) between 1 and 120),
  address text,
  starts_at timestamptz not null,
  duration_min integer not null default 60 check (duration_min between 15 and 300),
  format text not null default '7v7' check (format in ('5v5', '7v7', '9v9', '11v11', 'other')),
  surface text not null default 'turf' check (surface in ('turf', 'grass', 'indoor', 'gravel', 'other')),
  level text not null default 'mixed' check (level in ('beginner', 'casual', 'mixed', 'competitive')),
  capacity integer not null check (capacity between 2 and 40),
  pitch_cost_sek integer not null default 0 check (pitch_cost_sek >= 0),
  price_sek integer not null default 0 check (price_sek >= 0),
  swish_number text,
  free_cancel_hours integer not null default 24 check (free_cancel_hours between 0 and 168),
  notes text check (char_length(notes) <= 2000),
  visibility text not null default 'unlisted' check (visibility in ('public', 'unlisted')),
  status text not null default 'open' check (status in ('open', 'cancelled')),
  created_at timestamptz not null default now()
);

create index games_starts_at_idx on public.games (starts_at);
create index games_organiser_idx on public.games (organiser_id);

-- ---------------------------------------------------------------------------
-- Bookings
-- One row per spot. A guest ("bring a friend") is a row booked by a user
-- with guest_name set.
-- ---------------------------------------------------------------------------
create table public.bookings (
  id uuid primary key default gen_random_uuid(),
  game_id uuid not null references public.games (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  guest_name text check (char_length(guest_name) between 1 and 60),
  status text not null check (status in ('confirmed', 'waitlisted', 'cancelled', 'removed')),
  payment_status text not null default 'unpaid' check (payment_status in ('unpaid', 'paid', 'refunded', 'waived')),
  -- Cancelled inside the free-cancel window and nobody took the spot: still owes.
  owes_late_fee boolean not null default false,
  created_at timestamptz not null default now(),
  cancelled_at timestamptz
);

-- A player can hold only one active booking for themselves per game.
create unique index bookings_one_self_per_game
  on public.bookings (game_id, user_id)
  where guest_name is null and status in ('confirmed', 'waitlisted');

create index bookings_game_idx on public.bookings (game_id, status, created_at);
create index bookings_user_idx on public.bookings (user_id);

-- ---------------------------------------------------------------------------
-- Chat
-- ---------------------------------------------------------------------------
create table public.messages (
  id bigint generated always as identity primary key,
  game_id uuid not null references public.games (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  body text not null check (char_length(body) between 1 and 1000),
  created_at timestamptz not null default now()
);

create index messages_game_idx on public.messages (game_id, created_at);

-- ---------------------------------------------------------------------------
-- Booking rules
-- ---------------------------------------------------------------------------

-- Move the first waitlisted booking up when a confirmed spot frees.
-- Returns the promoted booking id, or null.
create function public._promote_from_waitlist(p_game_id uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_capacity integer;
  v_confirmed integer;
  v_next uuid;
begin
  select capacity into v_capacity from games where id = p_game_id;
  select count(*) into v_confirmed from bookings where game_id = p_game_id and status = 'confirmed';
  if v_confirmed >= v_capacity then
    return null;
  end if;

  select id into v_next from bookings
  where game_id = p_game_id and status = 'waitlisted'
  order by created_at, id
  limit 1;

  if v_next is not null then
    update bookings set status = 'confirmed' where id = v_next;
  end if;
  return v_next;
end;
$$;

-- Join a game, for yourself or (with p_guest_name) for a guest.
-- Gets a confirmed spot if there is room, else a waitlist place.
create function public.join_game(p_game_id uuid, p_guest_name text default null)
returns public.bookings
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_game games;
  v_confirmed integer;
  v_booking bookings;
begin
  if v_uid is null then
    raise exception 'not_signed_in';
  end if;

  -- Lock the game row so concurrent joins are serialised.
  select * into v_game from games where id = p_game_id for update;
  if not found then
    raise exception 'game_not_found';
  end if;
  if v_game.status <> 'open' then
    raise exception 'game_cancelled';
  end if;
  if v_game.starts_at <= now() then
    raise exception 'game_started';
  end if;

  p_guest_name := nullif(trim(p_guest_name), '');

  if p_guest_name is not null then
    -- Guests ride on the host's booking: the host must be in the game.
    if not exists (
      select 1 from bookings
      where game_id = p_game_id and user_id = v_uid and guest_name is null
        and status in ('confirmed', 'waitlisted')
    ) then
      raise exception 'join_before_guest';
    end if;
    if (select count(*) from bookings
        where game_id = p_game_id and user_id = v_uid and guest_name is not null
          and status in ('confirmed', 'waitlisted')) >= 3 then
      raise exception 'too_many_guests';
    end if;
  elsif exists (
    select 1 from bookings
    where game_id = p_game_id and user_id = v_uid and guest_name is null
      and status in ('confirmed', 'waitlisted')
  ) then
    raise exception 'already_joined';
  end if;

  select count(*) into v_confirmed from bookings where game_id = p_game_id and status = 'confirmed';

  insert into bookings (game_id, user_id, guest_name, status)
  values (
    p_game_id, v_uid, p_guest_name,
    case when v_confirmed < v_game.capacity then 'confirmed' else 'waitlisted' end
  )
  returning * into v_booking;

  return v_booking;
end;
$$;

-- Leave a game (your own booking or a guest you brought).
-- Late cancellation: inside the free-cancel window the player still owes
-- their share unless someone from the waitlist takes the spot.
create function public.leave_game(p_booking_id uuid)
returns public.bookings
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_booking bookings;
  v_game games;
  v_late boolean;
  v_promoted uuid;
begin
  select * into v_booking from bookings where id = p_booking_id;
  if not found or v_booking.user_id is distinct from v_uid then
    raise exception 'booking_not_found';
  end if;
  if v_booking.status not in ('confirmed', 'waitlisted') then
    raise exception 'booking_not_active';
  end if;

  select * into v_game from games where id = v_booking.game_id for update;

  if v_booking.status = 'waitlisted' then
    update bookings set status = 'cancelled', cancelled_at = now()
    where id = p_booking_id returning * into v_booking;
    return v_booking;
  end if;

  -- Your guests go when you go.
  if v_booking.guest_name is null then
    update bookings set status = 'cancelled', cancelled_at = now()
    where game_id = v_booking.game_id and user_id = v_uid
      and guest_name is not null and status = 'waitlisted';
    update bookings set status = 'cancelled', cancelled_at = now()
    where game_id = v_booking.game_id and user_id = v_uid
      and guest_name is not null and status = 'confirmed';
  end if;

  v_late := v_game.status = 'open'
    and now() > v_game.starts_at - make_interval(hours => v_game.free_cancel_hours);

  update bookings set status = 'cancelled', cancelled_at = now()
  where id = p_booking_id;

  -- Fill every freed spot from the waitlist.
  loop
    v_promoted := _promote_from_waitlist(v_booking.game_id);
    exit when v_promoted is null;
  end loop;

  -- Owes a fee only if late and the game is not full again.
  update bookings set owes_late_fee = v_late and v_game.price_sek > 0 and
    (select count(*) from bookings where game_id = v_booking.game_id and status = 'confirmed') < v_game.capacity
  where id = p_booking_id
  returning * into v_booking;

  return v_booking;
end;
$$;

-- Organiser: set payment status for a booking.
create function public.set_payment_status(p_booking_id uuid, p_status text)
returns public.bookings
language plpgsql security definer set search_path = public as $$
declare
  v_booking bookings;
begin
  if p_status not in ('unpaid', 'paid', 'refunded', 'waived') then
    raise exception 'bad_status';
  end if;
  update bookings b set payment_status = p_status
  from games g
  where b.id = p_booking_id and g.id = b.game_id and g.organiser_id = auth.uid()
  returning b.* into v_booking;
  if v_booking.id is null then
    raise exception 'not_organiser';
  end if;
  return v_booking;
end;
$$;

-- Organiser: remove a player (spot goes to the waitlist, no fee).
create function public.remove_player(p_booking_id uuid)
returns public.bookings
language plpgsql security definer set search_path = public as $$
declare
  v_booking bookings;
  v_promoted uuid;
begin
  select b.* into v_booking from bookings b join games g on g.id = b.game_id
  where b.id = p_booking_id and g.organiser_id = auth.uid()
  for update of g;
  if v_booking.id is null then
    raise exception 'not_organiser';
  end if;
  if v_booking.status not in ('confirmed', 'waitlisted') then
    raise exception 'booking_not_active';
  end if;

  update bookings set status = 'removed', cancelled_at = now() where id = p_booking_id;
  loop
    v_promoted := _promote_from_waitlist(v_booking.game_id);
    exit when v_promoted is null;
  end loop;

  select * into v_booking from bookings where id = p_booking_id;
  return v_booking;
end;
$$;

-- Organiser: cancel the whole game. Paid players are then shown as owed a refund.
create function public.cancel_game(p_game_id uuid)
returns public.games
language plpgsql security definer set search_path = public as $$
declare
  v_game games;
begin
  update games set status = 'cancelled'
  where id = p_game_id and organiser_id = auth.uid()
  returning * into v_game;
  if v_game.id is null then
    raise exception 'not_organiser';
  end if;
  update bookings set owes_late_fee = false where game_id = p_game_id;
  return v_game;
end;
$$;

-- Organiser: change capacity. Raising it pulls players off the waitlist;
-- it cannot go below the number of confirmed players.
create function public.set_capacity(p_game_id uuid, p_capacity integer)
returns public.games
language plpgsql security definer set search_path = public as $$
declare
  v_game games;
  v_promoted uuid;
begin
  select * into v_game from games where id = p_game_id and organiser_id = auth.uid() for update;
  if v_game.id is null then
    raise exception 'not_organiser';
  end if;
  if p_capacity < (select count(*) from bookings where game_id = p_game_id and status = 'confirmed') then
    raise exception 'capacity_below_confirmed';
  end if;
  update games set capacity = p_capacity where id = p_game_id returning * into v_game;
  loop
    v_promoted := _promote_from_waitlist(p_game_id);
    exit when v_promoted is null;
  end loop;
  return v_game;
end;
$$;

revoke execute on function public._promote_from_waitlist(uuid) from public;

-- ---------------------------------------------------------------------------
-- Row level security
-- Games are shared by link, so game, roster and names are readable by anyone
-- with the link. Payment details are not secret in a pickup game, but only
-- the organiser and the player can change anything, and only via functions.
-- ---------------------------------------------------------------------------
alter table public.profiles enable row level security;
alter table public.games enable row level security;
alter table public.bookings enable row level security;
alter table public.messages enable row level security;

create policy "profiles are readable" on public.profiles for select using (true);
create policy "update own profile" on public.profiles for update
  using (id = auth.uid()) with check (id = auth.uid());

create policy "games are readable" on public.games for select using (true);
create policy "create own games" on public.games for insert
  with check (organiser_id = auth.uid());
create policy "organiser edits game" on public.games for update
  using (organiser_id = auth.uid()) with check (organiser_id = auth.uid());

create policy "bookings are readable" on public.bookings for select using (true);

-- Chat is for the people in the game: organiser plus anyone booked or waitlisted.
create function public.is_game_member(p_game_id uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from games where id = p_game_id and organiser_id = auth.uid())
      or exists (select 1 from bookings where game_id = p_game_id and user_id = auth.uid()
                 and status in ('confirmed', 'waitlisted'));
$$;

create policy "members read chat" on public.messages for select
  using (public.is_game_member(game_id));
create policy "members write chat" on public.messages for insert
  with check (user_id = auth.uid() and public.is_game_member(game_id));
create policy "delete own message" on public.messages for delete
  using (user_id = auth.uid());

-- Organisers' Swish numbers stay off the public profile unless they choose to
-- put one on a game.
revoke select on public.profiles from anon, authenticated;
grant select (id, display_name, avatar_url, level, position, created_at) on public.profiles to anon, authenticated;

create function public.my_swish_number() returns text
language sql stable security definer set search_path = public as $$
  select swish_number from profiles where id = auth.uid();
$$;

-- Live chat
alter publication supabase_realtime add table public.messages;
