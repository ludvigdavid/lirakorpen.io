-- Lirafotboll (called Lirakorpen until 2026-12-26; the bucket and @lirakorpen.invalid keep the old name because accounts and files use it): database for the static app on GitHub Pages.
-- Run the whole file once in Supabase > SQL Editor. Running it again is safe.
-- All tables start with lk_ so they never collide with other apps in the same project.
-- Booking rules (spots, waitlist, late cancels, bans) run here, in the database,
-- so nobody can get around them by editing the page.

-- ---------- tables ----------
create table if not exists public.lk_players (
  id uuid primary key default auth.uid() references auth.users (id) on delete cascade,
  name text not null check (length(name) between 1 and 60),
  email text,
  level int check (level between 1 and 5),
  position text not null default 'any',
  swish text not null default '',
  role text check (role in ('admin')),
  ban jsonb,
  joined timestamptz not null default now()
);

create table if not exists public.lk_groups (
  id text primary key,
  code text not null unique,
  priority_hours int not null default 48 check (priority_hours between 0 and 336),
  data jsonb not null default '{}',
  created_by uuid not null default auth.uid() references public.lk_players (id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.lk_group_members (
  group_id text not null references public.lk_groups (id) on delete cascade,
  user_id uuid not null references public.lk_players (id) on delete cascade,
  role text not null default 'member' check (role in ('member', 'admin')),
  primary key (group_id, user_id)
);

create table if not exists public.lk_games (
  id text primary key,
  code text not null unique,
  organiser uuid not null default auth.uid() references public.lk_players (id) on delete cascade,
  status text not null default 'open' check (status in ('open', 'cancelled')),
  starts timestamptz not null,
  duration int not null default 60 check (duration between 15 and 300),
  capacity int not null check (capacity between 2 and 40),
  gk_slots int not null default 0 check (gk_slots between 0 and 4),
  price int not null default 0 check (price between 0 and 5000),
  free_cancel int not null default 24 check (free_cancel between 0 and 168),
  refund text not null default 'replaced' check (refund in ('full', 'replaced', 'none')),
  group_id text references public.lk_groups (id) on delete set null,
  min_players int not null default 0,
  recorded boolean not null default false,
  data jsonb not null default '{}',
  created_at timestamptz not null default now()
);

-- Added in 1.2: guest accounts (Supabase anonymous sign-in).
alter table public.lk_players add column if not exists guest boolean not null default false;

-- Added in 1.1: an admin's check of the organiser's booking confirmation.
alter table public.lk_games add column if not exists proof_verified boolean not null default false;

-- Added in 1.59: when a game starts. A request without a decided day has a made-up date in starts, so it never starts, closes or drops out of the lists by itself.
create or replace function public.lk_starts(g public.lk_games) returns timestamptz language sql immutable set search_path = public as $$
  select case when coalesce((g.data ->> 'dateTbd')::boolean, false) then 'infinity'::timestamptz else g.starts end
$$;

-- Added in 1.6: Swish numbers live in their own tables, which no player can read directly.
-- lk_contacts() and lk_game_swish() below hand them out only to the people who may see them.
create table if not exists public.lk_contact (
  id uuid primary key references public.lk_players (id) on delete cascade,
  swish text not null default '' check (length(swish) <= 20)
);
-- Added in 1.7: pitches and halls on the Planer tab. Everyone signed in reads them, only admins change them.
create table if not exists public.lk_venues (
  id text primary key,
  area text not null default 'Göteborg',
  data jsonb not null default '{}',
  created_at timestamptz not null default now()
);
-- First run only: Göteborg's bookable pitches. Admins add, edit and remove entries in the app afterwards.
insert into public.lk_venues (id, area, data)
select v.id, v.area, v.data::jsonb from (values
  ('gbg-heden', 'Göteborg', '{"name": "Heden", "place": "Centrum", "kind": "turf", "sizes": "11-manna (3 st), 7-manna (2 st)", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-valhalla', 'Göteborg', '{"name": "Valhalla IP", "place": "Johanneberg", "kind": "turf", "sizes": "11-manna, uppvärmd", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-guldheden', 'Göteborg', '{"name": "Guldheden Södra", "place": "Guldheden", "kind": "turf", "sizes": "11-manna, 5-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-gronavallen', 'Göteborg', '{"name": "Gröna Vallen", "place": "Majorna", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-dalen', 'Göteborg', '{"name": "Dalens bollplan", "place": "Slottsskogen", "kind": "turf", "sizes": "7-manna, utan gummigranulat", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-karljohan', 'Göteborg', '{"name": "Karl Johanstorgets bollplan", "place": "Majorna", "kind": "turf", "sizes": "", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-harlanda', 'Göteborg', '{"name": "Härlanda Park", "place": "Kålltorp", "kind": "turf", "sizes": "11-manna (2 st)", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-overas', 'Göteborg', '{"name": "Överåsvallen", "place": "Lunden", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-kviberg', 'Göteborg', '{"name": "Kvibergs Park", "place": "Kviberg", "kind": "turf", "sizes": "11-manna (3 st), 7-manna (3 st)", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-gamlestad', 'Göteborg', '{"name": "Gamlestadsvallen", "place": "Gamlestaden", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-bergsjo', 'Göteborg', '{"name": "Bergsjövallen", "place": "Bergsjön", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-kortedala', 'Göteborg', '{"name": "Kortedalavallen", "place": "Kortedala", "kind": "turf", "sizes": "7-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-lemming', 'Göteborg', '{"name": "Lemmingvallen", "place": "Utby", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-blasebo', 'Göteborg', '{"name": "Bläsebovallen", "place": "Hjällbo", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-gunnared', 'Göteborg', '{"name": "Gunnaredsplan", "place": "Angered", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-lovgarde', 'Göteborg', '{"name": "Lövgärdesplan", "place": "Lövgärdet", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-bergum', 'Göteborg', '{"name": "Bergumsvallen", "place": "Olofstorp", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-backa', 'Göteborg', '{"name": "Backavallen", "place": "Backa", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-generator', 'Göteborg', '{"name": "Generatorsplan", "place": "Backaplan", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-farjenas', 'Göteborg', '{"name": "Färjenäsplan", "place": "Eriksberg", "kind": "turf", "sizes": "9-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-krokang', 'Göteborg', '{"name": "Krokängsplan", "place": "Eriksberg", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-nwarena', 'Göteborg', '{"name": "Nordic Wellness Arena", "place": "Lundby", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-lillhag', 'Göteborg', '{"name": "Lillhagsplan", "place": "Skogome", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-klareberg', 'Göteborg', '{"name": "Klarebergsvallen", "place": "Kärra", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-salofjord', 'Göteborg', '{"name": "Sälöfjordsvallen", "place": "Kyrkbyn", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-torslanda', 'Göteborg', '{"name": "Torslandavallen", "place": "Torslanda", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-tuve', 'Göteborg', '{"name": "Tuvevallen", "place": "Tuve", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-apelsin', 'Göteborg', '{"name": "Apelsinplan", "place": "Tynnered", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-flatas', 'Göteborg', '{"name": "Flatåsplan", "place": "Västra Frölunda", "kind": "turf", "sizes": "7-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-ruddalen', 'Göteborg', '{"name": "Ruddalen", "place": "Frölunda", "kind": "turf", "sizes": "11-manna (2 st)", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-kobben', 'Göteborg', '{"name": "Kobbens IP", "place": "Sisjön", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-pavelund', 'Göteborg', '{"name": "Påvelundsplan", "place": "Påvelund", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-akered', 'Göteborg', '{"name": "Åkeredsvallen", "place": "Åkered", "kind": "turf", "sizes": "11-manna, 9-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-valen', 'Göteborg', '{"name": "Välen", "place": "Västra Frölunda", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-donso', 'Göteborg', '{"name": "Donsövallen", "place": "Donsö", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'),
  ('gbg-serneke', 'Göteborg', '{"name": "Prioritet Serneke Arena, fotbollshall", "place": "Kviberg, Krutvägen 2–4", "kind": "indoor", "sizes": "", "book": "mailto:Bokning@prioritetsernekearena.se", "info": "https://www.prioritetsernekearena.se/boka-hall/fotbollshall/", "note": "Bokas via e-post eller 031-395 11 00."}')) as v (id, area, data)
where not exists (select 1 from public.lk_venues);

create table if not exists public.lk_game_secret (
  game_id text primary key,
  swish text not null default '' check (length(swish) <= 20)
);

create table if not exists public.lk_bookings (
  id text primary key default substr(md5(random()::text || clock_timestamp()::text), 1, 10),
  game_id text not null references public.lk_games (id) on delete cascade,
  user_id uuid not null references public.lk_players (id) on delete cascade,
  guest text check (guest is null or length(guest) between 1 and 40),
  role text not null default 'field' check (role in ('field', 'gk')),
  status text not null check (status in ('confirmed', 'waitlisted', 'cancelled', 'removed')),
  pay text not null default 'unpaid' check (pay in ('unpaid', 'paid', 'refunded', 'waived')),
  owes boolean not null default false,
  data jsonb not null default '{}',
  at timestamptz not null default clock_timestamp()
);
create unique index if not exists lk_bookings_one_self on public.lk_bookings (game_id, user_id)
  where guest is null and status in ('confirmed', 'waitlisted');
create index if not exists lk_bookings_game on public.lk_bookings (game_id);
-- Added in 1.15: 'pending' = asked to join a group; a group admin lets them in or says no.
alter table public.lk_group_members drop constraint if exists lk_group_members_role_check;
alter table public.lk_group_members add constraint lk_group_members_role_check check (role in ('member', 'admin', 'pending'));
-- Added in 1.15: 'declined' = a group member said "Kan inte" to a game. It holds no spot.
alter table public.lk_bookings drop constraint if exists lk_bookings_status_check;
alter table public.lk_bookings add constraint lk_bookings_status_check check (status in ('confirmed', 'waitlisted', 'cancelled', 'removed', 'declined'));

-- Added in 1.17: reports about players. Only admins (and the reporter) can read them.
create table if not exists public.lk_reports (
  id text primary key,
  reporter uuid not null default auth.uid() references public.lk_players (id) on delete cascade,
  reported uuid not null references public.lk_players (id) on delete cascade,
  reason text not null check (length(reason) between 1 and 1000),
  game_id text references public.lk_games (id) on delete set null,
  handled boolean not null default false,
  at timestamptz not null default now()
);

-- Added in 1.15: date polls in groups. data = {title, options: [start times], gameId}.
create table if not exists public.lk_polls (
  id text primary key,
  group_id text not null references public.lk_groups (id) on delete cascade,
  created_by uuid not null default auth.uid() references public.lk_players (id) on delete cascade,
  data jsonb not null default '{}',
  closed boolean not null default false,
  at timestamptz not null default now()
);
create table if not exists public.lk_poll_votes (
  poll_id text not null references public.lk_polls (id) on delete cascade,
  user_id uuid not null default auth.uid() references public.lk_players (id) on delete cascade,
  opt int not null check (opt between 0 and 9),
  answer text not null check (answer in ('yes', 'maybe', 'no')),
  primary key (poll_id, user_id, opt)
);

create table if not exists public.lk_messages (
  id text primary key default substr(md5(random()::text || clock_timestamp()::text), 1, 10),
  game_id text references public.lk_games (id) on delete cascade,
  group_id text references public.lk_groups (id) on delete cascade,
  user_id uuid not null default auth.uid() references public.lk_players (id) on delete cascade,
  body text not null check (length(body) between 1 and 1000),
  pin boolean not null default false,
  at timestamptz not null default now(),
  check ((game_id is null) <> (group_id is null))
);

create table if not exists public.lk_notifs (
  id text primary key default substr(md5(random()::text || clock_timestamp()::text), 1, 10),
  user_id uuid not null references public.lk_players (id) on delete cascade,
  text text not null check (length(text) <= 300),
  link text,
  at timestamptz not null default now(),
  read boolean not null default false
);
create index if not exists lk_notifs_user on public.lk_notifs (user_id, at desc);

create table if not exists public.lk_ratings (
  by_user uuid not null default auth.uid() references public.lk_players (id) on delete cascade,
  to_user uuid not null references public.lk_players (id) on delete cascade,
  game_id text not null references public.lk_games (id) on delete cascade,
  value int not null check (value between 1 and 5),
  primary key (by_user, to_user, game_id),
  check (by_user <> to_user)
);

create table if not exists public.lk_audit (
  id text primary key default substr(md5(random()::text || clock_timestamp()::text), 1, 10),
  by_user uuid default auth.uid() references public.lk_players (id) on delete set null,
  text text not null,
  at timestamptz not null default now()
);

-- ---------- helpers ----------
create or replace function public.lk_is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from lk_players where id = auth.uid() and role = 'admin')
$$;

create or replace function public.lk_is_guest() returns boolean
language sql stable as $$ select coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) $$;

create or replace function public.lk_is_banned(u uuid default auth.uid()) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from lk_players where id = u and ban is not null
    and ((ban ->> 'until') is null or (ban ->> 'until')::bigint > (extract(epoch from now()) * 1000)::bigint))
$$;

create or replace function public.lk_group_admin(g text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from lk_group_members where group_id = g and user_id = auth.uid() and role = 'admin')
$$;

create or replace function public.lk_organises(g text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from lk_games where id = g and organiser = auth.uid())
$$;

create or replace function public.lk_notify(u uuid, t text, l text) returns void
language sql security definer set search_path = public as $$
  insert into lk_notifs (user_id, text, link) select u, left(t, 300), l where u is not null
$$;

-- The first player to sign in becomes admin. Only admins can change role or ban.
create or replace function public.lk_players_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    lock table lk_players in share row exclusive mode;
    new.id := auth.uid();
    new.email := (select email from auth.users where id = auth.uid());
    new.guest := lk_is_guest();
    new.role := case when not new.guest and not exists (select 1 from lk_players where not guest) then 'admin' end;
    new.ban := null;
    new.joined := now();
  else
    new.id := old.id;
    new.email := old.email;
    new.joined := old.joined;
    -- A guest who links Google becomes a normal player; nobody can make themself a guest or not by hand.
    new.guest := case when old.id = auth.uid() then lk_is_guest() else old.guest end;
    if new.id = auth.uid() and old.guest and not new.guest then new.email := (select email from auth.users where id = auth.uid()); end if;
    if new.guest then new.role := null; end if;
    if not lk_is_admin() then new.role := old.role; new.ban := old.ban; end if;
  end if;
  return new;
end $$;
drop trigger if exists lk_players_guard on public.lk_players;
create trigger lk_players_guard before insert or update on public.lk_players
  for each row execute function public.lk_players_guard();

-- Organisers may edit payment and results on bookings, but spots only move through the functions below.
create or replace function public.lk_bookings_guard() returns trigger
language plpgsql as $$
begin
  if current_user in ('authenticated', 'anon') and (
    new.game_id is distinct from old.game_id or new.user_id is distinct from old.user_id or new.guest is distinct from old.guest
    or new.role is distinct from old.role or new.status is distinct from old.status or new.at is distinct from old.at or new.owes is distinct from old.owes) then
    raise exception 'Platser ändras bara via anmälan och avbokning.';
  end if;
  return new;
end $$;
drop trigger if exists lk_bookings_guard on public.lk_bookings;
create trigger lk_bookings_guard before update on public.lk_bookings
  for each row execute function public.lk_bookings_guard();

-- Organisers can't change status or capacity directly either (cancel and capacity have functions).
create or replace function public.lk_games_guard() returns trigger
language plpgsql as $$
begin
  if current_user in ('authenticated', 'anon') and (new.status is distinct from old.status or new.capacity is distinct from old.capacity
    or new.gk_slots is distinct from old.gk_slots or new.organiser is distinct from old.organiser) then
    raise exception 'Använd knapparna för platser och inställning.';
  end if;
  if new.proof_verified and not old.proof_verified and not public.lk_is_admin() then
    raise exception 'Bara administratörer kan verifiera bokningsbekräftelser.';
  end if;
  return new;
end $$;
drop trigger if exists lk_games_guard on public.lk_games;
create trigger lk_games_guard before update on public.lk_games
  for each row execute function public.lk_games_guard();

-- A Swish number written to lk_players.swish or into a game's data is moved to the private tables.
create or replace function public.lk_players_swish() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(new.swish, '') <> '' then
    insert into lk_contact (id, swish) values (new.id, left(new.swish, 20)) on conflict (id) do update set swish = excluded.swish;
    new.swish := '';
  end if;
  return new;
end $$;
drop trigger if exists lk_players_swish on public.lk_players;
create trigger lk_players_swish before insert or update on public.lk_players
  for each row execute function public.lk_players_swish();

create or replace function public.lk_games_swish() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.data ? 'swish' then
    insert into lk_game_secret (game_id, swish) values (new.id, left(coalesce(new.data ->> 'swish', ''), 20))
      on conflict (game_id) do update set swish = excluded.swish;
    new.data := new.data - 'swish';
  end if;
  return new;
end $$;
drop trigger if exists lk_games_swish on public.lk_games;
create trigger lk_games_swish before insert or update on public.lk_games
  for each row execute function public.lk_games_swish();

-- Move numbers saved before 1.6 (the triggers above do the moving).
update public.lk_players set swish = swish where swish <> '';
update public.lk_games set data = data where data ? 'swish';

-- 1.10: no reserved goalkeeper spots any more.
update public.lk_games set gk_slots = 0 where gk_slots <> 0;

-- 1.14: web push. A browser's subscription is stored here; the lk-push Edge Function sends to it.
create table if not exists public.lk_push_subs (
  endpoint text primary key,
  user_id uuid not null references public.lk_players (id) on delete cascade,
  p256dh text not null,
  auth text not null,
  created_at timestamptz not null default now()
);
alter table public.lk_notifs add column if not exists pushed boolean not null default false;
-- The contact form writes here too: kind 'question' or 'bug' has no reported player.
alter table public.lk_reports add column if not exists kind text not null default 'report';
alter table public.lk_reports alter column reported drop not null;
do $$ begin
  alter table public.lk_reports add constraint lk_reports_kind_check check (kind in ('report', 'question', 'bug') and (kind <> 'report' or reported is not null));
exception when duplicate_object then null; end $$;

-- ---------- row level security ----------
alter table public.lk_players enable row level security;
alter table public.lk_groups enable row level security;
alter table public.lk_group_members enable row level security;
alter table public.lk_games enable row level security;
alter table public.lk_bookings enable row level security;
alter table public.lk_messages enable row level security;
alter table public.lk_notifs enable row level security;
alter table public.lk_ratings enable row level security;
alter table public.lk_audit enable row level security;
alter table public.lk_venues enable row level security;
alter table public.lk_push_subs enable row level security;
alter table public.lk_polls enable row level security;
alter table public.lk_reports enable row level security;
alter table public.lk_poll_votes enable row level security;
revoke all on public.lk_push_subs from anon, authenticated;
alter table public.lk_contact enable row level security;
alter table public.lk_game_secret enable row level security;
revoke all on public.lk_contact, public.lk_game_secret from anon, authenticated;

do $$ declare t text; p record; begin
  foreach t in array array['lk_players','lk_groups','lk_group_members','lk_games','lk_bookings','lk_messages','lk_notifs','lk_ratings','lk_audit','lk_venues','lk_polls','lk_poll_votes','lk_reports'] loop
    for p in select policyname from pg_policies where schemaname = 'public' and tablename = t loop
      execute format('drop policy %I on public.%I', p.policyname, t);
    end loop;
  end loop;
end $$;

-- 1.42 (Ludvig): other players see only first name + first letter of the surname ("Anders M").
create or replace function public.lk_short_name(n text) returns text language sql immutable as $$
  select case when coalesce(array_length(p, 1), 0) > 1 then p[1] || ' ' || upper(left(p[array_length(p, 1)], 1)) else btrim(n) end
  from (select regexp_split_to_array(btrim(n), '\s+') p) x
$$;
alter table public.lk_players add column if not exists short_name text generated always as (public.lk_short_name(name)) stored;

-- Nothing is readable without signing in.
revoke all on public.lk_players, public.lk_groups, public.lk_group_members, public.lk_games, public.lk_bookings,
  public.lk_messages, public.lk_notifs, public.lk_ratings, public.lk_audit, public.lk_venues, public.lk_polls, public.lk_poll_votes, public.lk_reports from anon;

-- E-mail addresses are hidden from other players: only admins see them, through lk_emails().
revoke select on public.lk_players from authenticated;
-- Full names only through lk_full_names() (yourself, and everyone for admins).
grant select (id, short_name, level, position, swish, role, ban, joined, guest) on public.lk_players to authenticated;
create policy lk_players_read on public.lk_players for select to authenticated using (true);
create policy lk_players_insert on public.lk_players for insert to authenticated with check (id = auth.uid());
create policy lk_players_update on public.lk_players for update to authenticated using (id = auth.uid() or public.lk_is_admin());
create policy lk_players_delete on public.lk_players for delete to authenticated using (id = auth.uid() or public.lk_is_admin());

create policy lk_groups_read on public.lk_groups for select to authenticated using (true);
create policy lk_groups_insert on public.lk_groups for insert to authenticated with check (created_by = auth.uid() and not public.lk_is_banned() and not public.lk_is_guest());
create policy lk_groups_update on public.lk_groups for update to authenticated using (public.lk_group_admin(id) or public.lk_is_admin());
create policy lk_groups_delete on public.lk_groups for delete to authenticated using (public.lk_group_admin(id) or public.lk_is_admin());

create policy lk_members_read on public.lk_group_members for select to authenticated using (true);
create policy lk_members_insert on public.lk_group_members for insert to authenticated with check (
  public.lk_is_admin() or public.lk_group_admin(group_id)
  or (user_id = auth.uid() and not public.lk_is_banned() and (role = 'pending'
      or exists (select 1 from public.lk_groups g where g.id = group_id and g.created_by = auth.uid()))));
-- Group admins manage members (several admins allowed), but only a site admin can touch the group's creator.
create policy lk_members_update on public.lk_group_members for update to authenticated using (public.lk_is_admin()
  or (public.lk_group_admin(group_id) and user_id <> (select created_by from public.lk_groups where id = group_id)));
create policy lk_members_delete on public.lk_group_members for delete to authenticated using (user_id = auth.uid() or public.lk_is_admin()
  or (public.lk_group_admin(group_id) and user_id <> (select created_by from public.lk_groups where id = group_id)));

-- 1.13: a members-only group game is visible only to the group, its organiser and admins.
create or replace function public.lk_can_see_game(g public.lk_games) returns boolean
language sql stable security definer set search_path = public as $$
  select not coalesce((g.data ->> 'membersOnly')::boolean, false) or g.group_id is null or g.organiser = auth.uid() or lk_is_admin()
    or exists (select 1 from lk_group_members m where m.group_id = g.group_id and m.user_id = auth.uid() and m.role <> 'pending')
$$;
create policy lk_games_read on public.lk_games for select to authenticated using (public.lk_can_see_game(lk_games));
create policy lk_games_insert on public.lk_games for insert to authenticated with check (
  organiser = auth.uid() and status = 'open' and not public.lk_is_banned() and not public.lk_is_guest() and (group_id is null or public.lk_group_admin(group_id)));
create policy lk_games_update on public.lk_games for update to authenticated using (organiser = auth.uid() or public.lk_is_admin());
create policy lk_games_delete on public.lk_games for delete to authenticated using (public.lk_is_admin());

-- 1.39: who is playing is visible only to the game's players, its organiser, the group's members and admins.
-- Everyone else gets the numbers only, through lk_booking_counts().
create or replace function public.lk_sees_players(p_game text) returns boolean
language sql stable security definer set search_path = public as $$
  select lk_is_admin() or exists (select 1 from lk_games g where g.id = p_game and (g.organiser = auth.uid()
      or (g.group_id is not null and exists (select 1 from lk_group_members m where m.group_id = g.group_id and m.user_id = auth.uid() and m.role <> 'pending'))))
    or exists (select 1 from lk_bookings b where b.game_id = p_game and b.user_id = auth.uid() and b.status in ('confirmed', 'waitlisted'))
$$;
create policy lk_bookings_read on public.lk_bookings for select to authenticated using (user_id = auth.uid() or public.lk_sees_players(game_id));
-- Only the organiser adding themself to a brand new game; everyone else joins through lk_join().
create policy lk_bookings_insert on public.lk_bookings for insert to authenticated with check (
  user_id = auth.uid() and guest is null and status = 'confirmed' and public.lk_organises(game_id));
create policy lk_bookings_update on public.lk_bookings for update to authenticated using (public.lk_organises(game_id) or public.lk_is_admin());

create policy lk_messages_read on public.lk_messages for select to authenticated using (game_id is null or public.lk_sees_players(game_id));
create policy lk_messages_insert on public.lk_messages for insert to authenticated with check (
  user_id = auth.uid() and not public.lk_is_banned() and (not pin or public.lk_organises(game_id) or public.lk_is_admin()));
create policy lk_messages_delete on public.lk_messages for delete to authenticated using (user_id = auth.uid() or public.lk_is_admin());

create policy lk_notifs_read on public.lk_notifs for select to authenticated using (user_id = auth.uid());
create policy lk_notifs_insert on public.lk_notifs for insert to authenticated with check (not public.lk_is_banned() or user_id = auth.uid());
create policy lk_notifs_update on public.lk_notifs for update to authenticated using (user_id = auth.uid());
create policy lk_notifs_delete on public.lk_notifs for delete to authenticated using (user_id = auth.uid());

create policy lk_ratings_read on public.lk_ratings for select to authenticated using (true);
-- 1.16.1: players no longer rate each other, so nobody can add ratings.
create policy lk_ratings_write on public.lk_ratings for insert to authenticated with check (false);
create policy lk_ratings_update on public.lk_ratings for update to authenticated using (by_user = auth.uid());
create policy lk_ratings_delete on public.lk_ratings for delete to authenticated using (by_user = auth.uid());

create policy lk_venues_read on public.lk_venues for select to authenticated using (true);
create policy lk_venues_insert on public.lk_venues for insert to authenticated with check (public.lk_is_admin());
create policy lk_venues_update on public.lk_venues for update to authenticated using (public.lk_is_admin());
create policy lk_venues_delete on public.lk_venues for delete to authenticated using (public.lk_is_admin());

-- 1.15: group members start date polls and vote; the poll's creator and group admins close or remove it.
create or replace function public.lk_in_group(g text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from lk_group_members where group_id = g and user_id = auth.uid() and role <> 'pending')
$$;
create policy lk_polls_read on public.lk_polls for select to authenticated using (true);
create policy lk_polls_insert on public.lk_polls for insert to authenticated with check (
  created_by = auth.uid() and not public.lk_is_banned() and public.lk_in_group(group_id));
create policy lk_polls_update on public.lk_polls for update to authenticated using (
  created_by = auth.uid() or public.lk_group_admin(group_id) or public.lk_is_admin());
create policy lk_polls_delete on public.lk_polls for delete to authenticated using (
  created_by = auth.uid() or public.lk_group_admin(group_id) or public.lk_is_admin());
create policy lk_votes_read on public.lk_poll_votes for select to authenticated using (true);
create policy lk_votes_insert on public.lk_poll_votes for insert to authenticated with check (
  user_id = auth.uid() and public.lk_in_group((select group_id from public.lk_polls where id = poll_id)));
create policy lk_votes_update on public.lk_poll_votes for update to authenticated using (user_id = auth.uid());
create policy lk_votes_delete on public.lk_poll_votes for delete to authenticated using (user_id = auth.uid());

create policy lk_reports_read on public.lk_reports for select to authenticated using (reporter = auth.uid() or public.lk_is_admin());
create policy lk_reports_insert on public.lk_reports for insert to authenticated with check (
  reporter = auth.uid() and reported is distinct from auth.uid() and handled = false and not public.lk_is_banned());
create policy lk_reports_update on public.lk_reports for update to authenticated using (public.lk_is_admin());
create policy lk_reports_delete on public.lk_reports for delete to authenticated using (public.lk_is_admin());

create policy lk_audit_read on public.lk_audit for select to authenticated using (public.lk_is_admin());
create policy lk_audit_insert on public.lk_audit for insert to authenticated with check (public.lk_is_admin() and by_user = auth.uid());

-- ---------- booking rules ----------
create or replace function public.lk_promote(p_game text) returns void
language plpgsql security definer set search_path = public as $$
declare g lk_games; r text; cap int; nxt lk_bookings;
begin
  select * into g from lk_games where id = p_game;
  -- 1.10: goalkeeper is only a role; everyone shares the same spots.
  loop
    exit when (select count(*) from lk_bookings where game_id = p_game and status = 'confirmed') >= g.capacity;
    select * into nxt from lk_bookings where game_id = p_game and status = 'waitlisted' order by at limit 1;
    exit when not found;
    update lk_bookings set status = 'confirmed' where id = nxt.id;
    perform lk_notify(nxt.user_id, 'Du flyttades upp från väntelistan till ' || (g.data ->> 'title') || coalesce(' (' || nxt.guest || ')', ''), '#g-' || g.code);
  end loop;
end $$;

create or replace function public.lk_join(p_game text, p_guest text default null, p_role text default 'field') returns text
language plpgsql security definer set search_path = public as $$
declare g lk_games; me lk_players; n_self int; n_guests int; cap int; st text; opens timestamptz; grp lk_groups;
begin
  select * into me from lk_players where id = auth.uid();
  if not found then raise exception 'Logga in först.'; end if;
  if lk_is_banned() then raise exception 'Ditt konto är avstängt.'; end if;
  select * into g from lk_games where id = p_game for update;
  if not found then raise exception 'Matchen finns inte.'; end if;
  if g.status <> 'open' then raise exception 'Matchen är inställd.'; end if;
  if lk_starts(g) <= now() then raise exception 'Matchen har redan börjat.'; end if;
  if p_role not in ('field', 'gk') then raise exception 'Okänd roll.'; end if;
  if not lk_can_see_game(g) then raise exception 'Matchen är bara för gruppens medlemmar.'; end if;
  -- 1.31: group members no longer get a head start; a game open to all is open to all at once.
  select count(*) filter (where guest is null), count(*) filter (where guest is not null) into n_self, n_guests
    from lk_bookings where game_id = p_game and user_id = me.id and status in ('confirmed', 'waitlisted');
  if p_guest is not null then
    p_guest := left(trim(p_guest), 40);
    if p_guest = '' then raise exception 'Skriv kompisens namn.'; end if;
    if n_self = 0 then raise exception 'Anmäl dig själv innan du tar med en kompis.'; end if;
    if n_guests >= 3 then raise exception 'Du kan ta med högst tre kompisar.'; end if;
  elsif n_self > 0 then raise exception 'Du är redan anmäld.';
  end if;
  st := case when (select count(*) from lk_bookings where game_id = p_game and status = 'confirmed') < g.capacity then 'confirmed' else 'waitlisted' end;
  -- 1.15: joining means accepting the game's current terms (plan, time, price).
  insert into lk_bookings (game_id, user_id, guest, role, status, pay, data)
    values (p_game, me.id, p_guest, p_role, st, 'unpaid', jsonb_build_object('ok', coalesce((g.data ->> 'terms')::int, 0))); -- 1.9.1: goalkeepers pay like everyone else
  if g.organiser <> me.id then
    perform lk_notify(g.organiser, lk_short_name(coalesce(p_guest, me.name)) || case when coalesce(g.data ->> 'stage', '') = 'planning' then ' är intresserad av ' when st = 'confirmed' then ' anmälde sig till ' else ' ställde sig på väntelistan till ' end || (g.data ->> 'title'), '#g-' || g.code);
  end if;
  return st;
end $$;

create or replace function public.lk_leave(p_booking text) returns void
language plpgsql security definer set search_path = public as $$
declare b lk_bookings; g lk_games; late boolean; refilled boolean;
begin
  select * into b from lk_bookings where id = p_booking;
  if not found or b.user_id <> auth.uid() then raise exception 'Det är inte din anmälan.'; end if;
  select * into g from lk_games where id = b.game_id for update;
  if b.status = 'waitlisted' then update lk_bookings set status = 'cancelled' where id = b.id; return; end if;
  if b.status <> 'confirmed' then return; end if;
  if b.guest is null then
    update lk_bookings set status = 'cancelled' where game_id = g.id and user_id = b.user_id and guest is not null and status in ('confirmed', 'waitlisted');
  end if;
  -- 1.15: the late-cancel rule starts once the pitch is booked (proof uploaded) and only for players who accepted the terms.
  -- 1.37.4: a game set up less than 24 hours before kick-off (free_cancel 0) is free to leave until the pitch is booked.
  late := g.status = 'open' and (case when g.free_cancel = 0 then g.data ? 'proof' else now() > lk_starts(g) - make_interval(hours => g.free_cancel)
    and (not (g.data ? 'stage') or g.data ? 'proof') end) and coalesce((b.data ->> 'ok')::int, 0) >= coalesce((g.data ->> 'terms')::int, 0);
  update lk_bookings set status = 'cancelled' where id = b.id;
  perform lk_promote(g.id);
  refilled := (select count(*) from lk_bookings where game_id = g.id and status = 'confirmed') >= g.capacity;
  update lk_bookings set owes = (late and g.price > 0 and b.pay <> 'waived' and (g.refund = 'none' or not refilled)) where id = b.id;
  if g.organiser <> auth.uid() then
    perform lk_notify(g.organiser, lk_short_name(coalesce(b.guest, (select name from lk_players where id = b.user_id))) || ' avbokade ' || (g.data ->> 'title') || case when late then ' (sent)' else '' end, '#g-' || g.code);
  end if;
end $$;

create or replace function public.lk_remove(p_booking text) returns void
language plpgsql security definer set search_path = public as $$
declare b lk_bookings; g lk_games;
begin
  select * into b from lk_bookings where id = p_booking;
  if not found then raise exception 'Anmälan finns inte.'; end if;
  select * into g from lk_games where id = b.game_id for update;
  if g.organiser <> auth.uid() and not lk_is_admin() then raise exception 'Bara arrangören kan ta bort spelare.'; end if;
  update lk_bookings set status = 'removed' where id = b.id;
  perform lk_notify(b.user_id, 'Arrangören tog bort ' || coalesce(b.guest, 'dig') || ' från ' || (g.data ->> 'title'), '#g-' || g.code);
  perform lk_promote(g.id);
end $$;

create or replace function public.lk_set_capacity(p_game text, p_cap int) returns void
language plpgsql security definer set search_path = public as $$
declare g lk_games;
begin
  select * into g from lk_games where id = p_game for update;
  if not found or (g.organiser <> auth.uid() and not lk_is_admin()) then raise exception 'Bara arrangören kan ändra platser.'; end if;
  if p_cap < 2 or p_cap > 40 then raise exception 'Mellan 2 och 40 platser.'; end if;
  if p_cap < (select count(*) from lk_bookings where game_id = p_game and status = 'confirmed') then
    raise exception 'Det är fler anmälda än så.';
  end if;
  update lk_games set capacity = p_cap where id = p_game;
  perform lk_promote(p_game);
end $$;

create or replace function public.lk_cancel_game(p_game text, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare g lk_games; b record;
begin
  select * into g from lk_games where id = p_game for update;
  if not found or (g.organiser <> auth.uid() and not lk_is_admin()) then raise exception 'Bara arrangören kan ställa in matchen.'; end if;
  if g.status = 'cancelled' then return; end if;
  update lk_games set status = 'cancelled', data = data || jsonb_build_object('cancelledAt', now()) where id = p_game;
  update lk_bookings set owes = false where game_id = p_game;
  for b in select distinct user_id from lk_bookings where game_id = p_game and status in ('confirmed', 'waitlisted') and user_id <> auth.uid() loop
    perform lk_notify(b.user_id, (g.data ->> 'title') || ' ' || to_char(g.starts at time zone 'Europe/Stockholm', 'DD/MM HH24:MI') || ' är inställd' || coalesce(': ' || p_reason, ''), '#g-' || g.code);
  end loop;
  if g.organiser <> auth.uid() then
    perform lk_notify(g.organiser, (g.data ->> 'title') || ' ställdes in av admin', '#g-' || g.code);
  end if;
end $$;

-- Cancels games that are inside the cancel window with fewer players than the organiser's minimum.
create or replace function public.lk_auto_cancel() returns void
language plpgsql security definer set search_path = public as $$
declare g lk_games; b record;
begin
  -- 1.15: players who never accepted changed terms lose their spot at the cancel deadline.
  for b in select bk.id, bk.user_id, bk.guest, bk.game_id, gm.code, gm.data ->> 'title' as title from lk_bookings bk join lk_games gm on gm.id = bk.game_id
      where gm.status = 'open' and gm.starts > now() and now() > lk_starts(gm) - make_interval(hours => gm.free_cancel)
        and bk.status in ('confirmed', 'waitlisted') and bk.user_id <> gm.organiser
        and coalesce((bk.data ->> 'ok')::int, 0) < coalesce((gm.data ->> 'terms')::int, 0) loop
    update lk_bookings set status = 'removed', owes = false where id = b.id;
    if b.guest is null then perform lk_notify(b.user_id, 'Du godkände inte de nya villkoren för ' || b.title || ', så platsen gick vidare', '#g-' || b.code); end if;
    perform lk_promote(b.game_id);
  end loop;
  for g in select * from lk_games where status = 'open' and min_players > 0 and starts > now() and coalesce(data ->> 'stage', '') <> 'planning'
      and now() > starts - make_interval(hours => free_cancel)
      and (select count(*) from lk_bookings where game_id = lk_games.id and status = 'confirmed') < min_players for update skip locked loop
    update lk_games set status = 'cancelled', data = data || jsonb_build_object('cancelledAt', now()) where id = g.id;
    update lk_bookings set owes = false where game_id = g.id;
    for b in select distinct user_id from lk_bookings where game_id = g.id and status in ('confirmed', 'waitlisted') loop
      perform lk_notify(b.user_id, (g.data ->> 'title') || ' är inställd: för få anmälda', '#g-' || g.code);
    end loop;
  end loop;
end $$;

-- 1.15: one tap on "Godkänn" accepts the game's current terms for you and your friends.
create or replace function public.lk_accept(p_game text) returns void
language plpgsql security definer set search_path = public as $$
declare g lk_games;
begin
  select * into g from lk_games where id = p_game;
  if not found then raise exception 'Matchen finns inte.'; end if;
  update lk_bookings set data = data || jsonb_build_object('ok', coalesce((g.data ->> 'terms')::int, 0))
    where game_id = p_game and user_id = auth.uid() and status in ('confirmed', 'waitlisted');
end $$;

-- 1.15: "Kan inte": leaves the game (free when the terms are new to you) and shows you under Kan inte.
create or replace function public.lk_decline(p_game text) returns void
language plpgsql security definer set search_path = public as $$
declare g lk_games; b lk_bookings;
begin
  if auth.uid() is null then raise exception 'Logga in först.'; end if;
  select * into g from lk_games where id = p_game;
  if not found or not lk_can_see_game(g) then raise exception 'Matchen finns inte.'; end if;
  if g.status <> 'open' then raise exception 'Matchen är inställd.'; end if;
  select * into b from lk_bookings where game_id = p_game and user_id = auth.uid() and guest is null and status in ('confirmed', 'waitlisted');
  if found then perform lk_leave(b.id); end if;
  delete from lk_bookings where game_id = p_game and user_id = auth.uid() and status = 'declined';
  insert into lk_bookings (game_id, user_id, status, pay) values (p_game, auth.uid(), 'declined', 'unpaid');
end $$;

-- ---------- admin ----------
create or replace function public.lk_ban(p_user uuid, p_days int, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare p lk_players; b record; n int := 0; until_ms bigint; txt text;
begin
  if not lk_is_admin() then raise exception 'Bara administratörer kan stänga av.'; end if;
  if p_user = auth.uid() then raise exception 'Du kan inte stänga av dig själv.'; end if;
  select * into p from lk_players where id = p_user;
  if not found then raise exception 'Spelaren finns inte.'; end if;
  until_ms := case when coalesce(p_days, 0) > 0 then (extract(epoch from now() + make_interval(days => p_days)) * 1000)::bigint end;
  update lk_players set ban = jsonb_build_object('until', until_ms, 'reason', nullif(trim(p_reason), ''), 'by', auth.uid(), 'at', (extract(epoch from now()) * 1000)::bigint) where id = p_user;
  for b in select bk.id, bk.game_id, bk.guest, g.organiser, g.code, g.data ->> 'title' as title from lk_bookings bk join lk_games g on g.id = bk.game_id
      where bk.user_id = p_user and bk.status in ('confirmed', 'waitlisted') and g.status = 'open' and lk_starts(g) > now() loop
    update lk_bookings set status = 'removed' where id = b.id;
    n := n + 1;
    if b.guest is null then perform lk_notify(b.organiser, p.short_name || ' är avstängd och togs bort från ' || b.title, '#g-' || b.code); end if;
    perform lk_promote(b.game_id);
  end loop;
  txt := case when until_ms is null then 'tills vidare' else 'till ' || to_char((now() + make_interval(days => p_days)) at time zone 'Europe/Stockholm', 'DD/MM') end;
  perform lk_notify(p_user, 'Ditt konto är avstängt ' || txt || '.' || coalesce(' Anledning: ' || nullif(trim(p_reason), ''), ''), '#');
  insert into lk_audit (text) values ('Stängde av ' || p.name || ' ' || txt || coalesce(' (' || nullif(trim(p_reason), '') || ')', '')
    || case when n > 0 then ', togs bort från ' || n || case when n = 1 then ' bokning' else ' bokningar' end else '' end);
end $$;

create or replace function public.lk_unban(p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
declare nm text;
begin
  if not lk_is_admin() then raise exception 'Bara administratörer kan häva avstängningar.'; end if;
  update lk_players set ban = null where id = p_user returning name into nm;
  perform lk_notify(p_user, 'Din avstängning är hävd. Välkommen tillbaka!', '#');
  insert into lk_audit (text) values ('Hävde avstängningen för ' || nm);
end $$;

create or replace function public.lk_emails() returns table (id uuid, email text)
language sql stable security definer set search_path = public as $$
  select id, email from lk_players where id = auth.uid() or lk_is_admin()
$$;

-- Contact details. E-mail: your own, everyone's for admins, and organisers' for every signed-in player.
-- Swish: your own, everyone's for admins, and an organiser's for players signed in with Google
-- (not guests) who have signed up for one of that organiser's games.
create or replace function public.lk_contacts() returns table (id uuid, email text, swish text)
language sql stable security definer set search_path = public as $$
  select p.id,
    case when p.id = auth.uid() or lk_is_admin() or exists (select 1 from lk_games g where g.organiser = p.id) then p.email end,
    case when p.id = auth.uid() or lk_is_admin() or (not lk_is_guest() and exists (
      select 1 from lk_games g join lk_bookings b on b.game_id = g.id where g.organiser = p.id and b.user_id = auth.uid())) then c.swish end
  from lk_players p left join lk_contact c on c.id = p.id
  where auth.uid() is not null
$$;

-- A game's Swish number: for its organiser, admins, and players signed in with Google who signed up for it.
create or replace function public.lk_game_swish() returns table (game_id text, swish text)
language sql stable security definer set search_path = public as $$
  select s.game_id, s.swish from lk_game_secret s join lk_games g on g.id = s.game_id
  where g.organiser = auth.uid() or lk_is_admin()
    or (not lk_is_guest() and exists (select 1 from lk_bookings b where b.game_id = g.id and b.user_id = auth.uid()))
$$;

create or replace function public.lk_set_swish(p_swish text) returns void
language sql security definer set search_path = public as $$
  insert into lk_contact (id, swish) select auth.uid(), left(coalesce(p_swish, ''), 20) where auth.uid() is not null
    on conflict (id) do update set swish = excluded.swish
$$;

-- Save or drop this browser's push subscription (an endpoint moves to whoever turns push on last).
create or replace function public.lk_save_push(p_endpoint text, p_p256dh text, p_auth text) returns void
language sql security definer set search_path = public as $$
  insert into lk_push_subs (endpoint, user_id, p256dh, auth) select left(p_endpoint, 1000), auth.uid(), left(p_p256dh, 200), left(p_auth, 100)
    where auth.uid() is not null and p_endpoint like 'https://%'
  on conflict (endpoint) do update set user_id = excluded.user_id, p256dh = excluded.p256dh, auth = excluded.auth
$$;
create or replace function public.lk_drop_push(p_endpoint text) returns void
language sql security definer set search_path = public as $$
  delete from lk_push_subs where endpoint = p_endpoint and user_id = auth.uid()
$$;

-- Every new notification is also sent as a push, through the lk-push Edge Function, to players who turned push on.
-- Uses pg_net (built into Supabase). If it is missing, notifications still work in the app.
do $$ begin create extension if not exists pg_net; exception when others then raise notice 'pg_net is not available: %', sqlerrm; end $$;
create or replace function public.lk_notif_push() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_net') and exists (select 1 from lk_push_subs where user_id = new.user_id) then
    execute 'select net.http_post(url := $1, body := $2, headers := $3)'
      using 'https://ewpphazmmvgoazbuzzho.supabase.co/functions/v1/lk-push', jsonb_build_object('id', new.id), '{"Content-Type": "application/json"}'::jsonb;
  end if;
  return new;
exception when others then
  return new; -- a failed push must never stop the notification itself
end $$;
drop trigger if exists lk_notifs_push on public.lk_notifs;
create trigger lk_notifs_push after insert on public.lk_notifs for each row execute function public.lk_notif_push();

-- 1.72 (Ludvig): push to the iPhone app too. A phone is stored as 'apns:<device token>' in the same table.
create or replace function public.lk_save_apns(p_token text) returns void
language sql security definer set search_path = public as $$
  insert into lk_push_subs (endpoint, user_id, p256dh, auth) select 'apns:' || lower(p_token), auth.uid(), '', ''
    where auth.uid() is not null and p_token ~* '^[0-9a-f]{64,200}$'
  on conflict (endpoint) do update set user_id = excluded.user_id
$$;
revoke execute on function public.lk_save_apns(text) from public, anon;
grant execute on function public.lk_save_apns(text) to authenticated;
-- Reminders 24 and 2 hours before a game. The iPhone app sets its own on the phone, so these are only for browsers with push on.
alter table public.lk_push_subs add column if not exists remind24 boolean not null default true;
alter table public.lk_push_subs add column if not exists remind2 boolean not null default true;
create or replace function public.lk_push_prefs(p_endpoint text, p_24 boolean, p_2 boolean) returns void
language sql security definer set search_path = public as $$
  update lk_push_subs set remind24 = coalesce(p_24, true), remind2 = coalesce(p_2, true) where endpoint = p_endpoint and user_id = auth.uid()
$$;
revoke execute on function public.lk_push_prefs(text, boolean, boolean) from public, anon;
grant execute on function public.lk_push_prefs(text, boolean, boolean) to authenticated;
create table if not exists public.lk_reminded (booking_id text not null, starts timestamptz not null, hours int not null, primary key (booking_id, starts, hours));
alter table public.lk_reminded enable row level security;
revoke all on public.lk_reminded from anon, authenticated;
create or replace function public.lk_remind() returns void
language plpgsql security definer set search_path = public as $$
declare r record;
begin
  delete from lk_reminded where starts < now() - interval '1 day';
  for r in select b.id, b.user_id, g.starts, g.code, g.data ->> 'title' as title, h.hours
      from lk_games g join lk_bookings b on b.game_id = g.id cross join (values (24), (2)) h(hours)
      where g.status = 'open' and coalesce(g.data ->> 'stage', '') <> 'planning' and not coalesce((g.data ->> 'dateTbd')::boolean, false)
        and b.status = 'confirmed' and b.guest is null
        and g.starts <= now() + make_interval(hours => h.hours) and g.starts > now() + make_interval(hours => h.hours) - interval '20 minutes'
        and exists (select 1 from lk_push_subs s where s.user_id = b.user_id and s.endpoint like 'https://%' and case when h.hours = 24 then s.remind24 else s.remind2 end) loop
    insert into lk_reminded (booking_id, starts, hours) values (r.id, r.starts, r.hours) on conflict do nothing;
    if found then
      perform lk_notify(r.user_id, 'Påminnelse: ' || r.title || case when r.hours = 24
        then ' börjar i morgon ' || to_char(r.starts at time zone 'Europe/Stockholm', 'HH24:MI') else ' börjar om två timmar' end, '#g-' || r.code);
    end if;
  end loop;
end $$;
revoke execute on function public.lk_remind() from public, anon, authenticated;
-- Every five minutes: cancel games with too few players in time (before, this waited for somebody to open the app) and send reminders.
do $$ begin
  create extension if not exists pg_cron with schema pg_catalog;
  perform cron.schedule('lk-tick', '*/5 * * * *', 'select public.lk_auto_cancel(); select public.lk_remind();');
exception when others then raise notice 'pg_cron is not available: %', sqlerrm; end $$;

revoke execute on function public.lk_promote(text), public.lk_notify(uuid, text, text) from public, anon, authenticated;
grant execute on function public.lk_join(text, text, text), public.lk_leave(text), public.lk_remove(text), public.lk_set_capacity(text, int),
  public.lk_cancel_game(text, text), public.lk_auto_cancel(), public.lk_ban(uuid, int, text), public.lk_unban(uuid), public.lk_emails(),
  public.lk_contacts(), public.lk_game_swish(), public.lk_set_swish(text), public.lk_save_push(text, text, text), public.lk_drop_push(text),
  public.lk_accept(text), public.lk_decline(text), public.lk_in_group(text),
  public.lk_is_admin(), public.lk_is_banned(uuid), public.lk_is_guest(), public.lk_group_admin(text), public.lk_organises(text) to authenticated;

-- ---------- remove a user (site admin) ----------
-- Deletes the login and, through the cascades, the player and everything they own.
-- Groups they created pass to another group admin or member first; players in their upcoming games are told.
create or replace function public.lk_delete_user(p_user uuid) returns void
language plpgsql security definer set search_path = public, auth as $$
declare p lk_players; gr record; heir uuid; b record;
begin
  -- A site admin removes someone else, or a player deletes their own account (Settings > Konto).
  if p_user is distinct from auth.uid() and not lk_is_admin() then raise exception 'Bara administratörer kan ta bort användare.'; end if;
  select * into p from lk_players where id = p_user;
  if not found then raise exception 'Spelaren finns inte.'; end if;
  if p.role = 'admin' then raise exception 'Administratörer kan inte tas bort.'; end if;
  for gr in select id from lk_groups where created_by = p_user loop
    select user_id into heir from lk_group_members where group_id = gr.id and user_id <> p_user and role <> 'pending'
      order by (role = 'admin') desc, user_id limit 1;
    if heir is not null then
      update lk_groups set created_by = heir where id = gr.id;
      update lk_group_members set role = 'admin' where group_id = gr.id and user_id = heir;
    end if;
  end loop;
  for b in select distinct bk.user_id, g.code, g.data ->> 'title' as title from lk_bookings bk join lk_games g on g.id = bk.game_id
      where g.organiser = p_user and g.status = 'open' and lk_starts(g) > now() and bk.user_id <> p_user and bk.status in ('confirmed', 'waitlisted') loop
    perform lk_notify(b.user_id, b.title || ' är inställd: arrangören finns inte längre', '#');
  end loop;
  insert into lk_audit (text) values (case when p_user = auth.uid() then 'Raderade sitt eget konto: ' else 'Tog bort användaren ' end || p.name || coalesce(' (' || p.email || ')', ''));
  delete from auth.users where id = p_user;
  delete from lk_players where id = p_user;
end $$;
revoke execute on function public.lk_delete_user(uuid) from public, anon;
grant execute on function public.lk_delete_user(uuid) to authenticated;

-- ---------- public view for visitors who aren't signed in ----------
-- Games that aren't members-only (from two weeks back), spot counts without names, organiser names,
-- groups with a member count, and the pitch list. Nothing else is readable without signing in.
-- Signed-out visitors only get a teaser: that games and groups exist, never where, who or the share codes.
-- 1.60.8 (Ludvig): the game's name is part of the teaser.
create or replace function public.lk_public() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'games', coalesce((select jsonb_agg(jsonb_build_object(
        -- 1.82 (Ludvig): not even in the data. The iPhone app 1.58.1 needs a date to work; with tbd it shows a question mark instead of a day.
        'day', to_char(now() at time zone 'Europe/Stockholm', 'YYYY-MM-DD'), 'tbd', true,
        'title', nullif(btrim(g.data ->> 'title'), ''),
        'inout', coalesce(g.data ->> 'inout', case when g.data ->> 'surface' = 'indoor' then 'indoor' else 'outdoor' end),
        'level', g.data ->> 'level',
        'planning', g.data ->> 'stage' = 'planning',
        'capacity', g.capacity, 'min', g.min_players, 'nomax', coalesce((g.data ->> 'noMax')::boolean, false),
        'signed', (select count(*) from lk_bookings b where b.game_id = g.id and b.status = 'confirmed'))
      order by lk_starts(g), g.starts)
      from lk_games g
      where g.status = 'open' and lk_starts(g) > now() and coalesce(g.data ->> 'visibility', 'public') = 'public'
        and not coalesce((g.data ->> 'membersOnly')::boolean, false)
        and not exists (select 1 from lk_bookings b where b.game_id = g.id and b.user_id = auth.uid() and b.status in ('confirmed', 'waitlisted'))), '[]'),
    'groups', coalesce((select jsonb_agg(jsonb_build_object(
        'members', (select count(*) from lk_group_members m where m.group_id = gr.id and m.role <> 'pending'),
        'upcoming', (select count(*) from lk_games g where g.group_id = gr.id and g.status = 'open' and lk_starts(g) > now())) order by gr.created_at)
      from lk_groups gr where not exists (select 1 from lk_group_members m where m.group_id = gr.id and m.user_id = auth.uid())), '[]'),
    'venues', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'area', v.area, 'data', v.data) order by v.created_at) from lk_venues v), '[]'));
$$;
revoke execute on function public.lk_public() from public;
grant execute on function public.lk_public() to anon, authenticated;
-- Someone who has a game's or group's own link (shared in a forum or chat) sees all about that one.
create or replace function public.lk_public_item(p_code text) returns jsonb
language sql stable security definer set search_path = public as $$
  with gs as (
    -- 1.75.1 (Ludvig): the link shows all about the game, also one that is only for a group's members. Joining still takes a member (lk_join).
    -- 1.75.4 (Ludvig): a group's link also brings all its coming games.
    select * from lk_games g where g.code = p_code
      or (g.group_id in (select id from lk_groups where code = p_code) and g.status = 'open' and lk_starts(g) > now())
  )
  select jsonb_build_object(
    'games', coalesce((select jsonb_agg(to_jsonb(gs) - 'created_at'
      -- Only that there is a booking confirmation, not its file.
      || case when gs.data ? 'proof' then jsonb_build_object('data', gs.data || jsonb_build_object('proof', jsonb_build_object('at', gs.data -> 'proof' -> 'at'))) else '{}' end) from gs), '[]'),
    'bookings', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'game_id', b.game_id, 'user_id', b.user_id, 'role', b.role, 'status', b.status, 'guest', b.guest is not null, 'at', b.at, 'ok', b.data -> 'ok') order by b.at)
      from lk_bookings b join gs on gs.id = b.game_id where b.status in ('confirmed', 'waitlisted')), '[]'),
    'players', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.short_name)) from lk_players p where p.id in (select organiser from gs)
      -- 1.75.5 (Ludvig): the link also shows who is playing and who is in the group, by short name ("Anders M"). A brought friend is only "Gäst".
      or p.id in (select b.user_id from lk_bookings b join gs on gs.id = b.game_id where b.status in ('confirmed', 'waitlisted'))
      or p.id in (select m.user_id from lk_group_members m join lk_groups gr on gr.id = m.group_id where gr.code = p_code and m.role <> 'pending')), '[]'),
    'groups', coalesce((select jsonb_agg(jsonb_build_object('id', gr.id,
      -- 1.82.1 (Ludvig: a link gives everything about that game or group, but nothing outside it): from a game's link only the group's name.
      'code', case when gr.code = p_code then gr.code end, 'priority_hours', gr.priority_hours,
      'data', case when gr.code = p_code then gr.data else jsonb_build_object('name', gr.data -> 'name', 'abbr', gr.data -> 'abbr') end,
      'upcoming', (select count(*) from lk_games g where gr.code = p_code and g.group_id = gr.id and g.status = 'open' and lk_starts(g) > now()
        and coalesce(g.data ->> 'visibility', 'public') = 'public' and not coalesce((g.data ->> 'membersOnly')::boolean, false)),
      'people', case when gr.code = p_code then (select jsonb_agg(jsonb_build_object('user', m.user_id,
        -- 1.80 (Ludvig): the owner is shown, but not who runs the whole app.
        'role', case when p.role = 'admin' and m.user_id is distinct from gr.created_by then 'member' else m.role end))
        from lk_group_members m join lk_players p on p.id = m.user_id where m.group_id = gr.id and m.role <> 'pending') end,
      'owner', case when gr.code = p_code then gr.created_by end,
      'members', (select count(*) from lk_group_members m where gr.code = p_code and m.group_id = gr.id and m.role <> 'pending'))) from lk_groups gr where gr.code = p_code or gr.id in (select group_id from gs)), '[]'));
$$;
revoke execute on function public.lk_public_item(text) from public;
grant execute on function public.lk_public_item(text) to anon, authenticated;

-- ---------- conversations: support (player <-> admins) and direct messages ----------
-- thread = 'support:<player id>' or 'dm:<smaller id>:<larger id>'.
create table if not exists public.lk_dms (
  id text primary key default substr(md5(random()::text || clock_timestamp()::text), 1, 12),
  thread text not null check (thread ~ '^(support:[0-9a-f-]{36}|dm:[0-9a-f-]{36}:[0-9a-f-]{36})$'),
  sender uuid not null default auth.uid() references public.lk_players (id) on delete cascade,
  body text not null check (length(body) between 1 and 1000),
  at timestamptz not null default now()
);
create index if not exists lk_dms_thread on public.lk_dms (thread, at);
create index if not exists lk_dms_sender on public.lk_dms (sender, at desc);
create table if not exists public.lk_dm_reads (
  thread text not null, user_id uuid not null default auth.uid() references public.lk_players (id) on delete cascade,
  at timestamptz not null default now(), primary key (thread, user_id)
);
-- Admin side of a support conversation: when it was last marked as handled.
create table if not exists public.lk_dm_state (thread text primary key, handled_at timestamptz);
create table if not exists public.lk_blocks (
  user_id uuid not null default auth.uid() references public.lk_players (id) on delete cascade,
  blocked uuid not null references public.lk_players (id) on delete cascade,
  primary key (user_id, blocked)
);
-- A short note with a request to join a group, readable only by the group's admins and the one asking.
alter table public.lk_group_members drop column if exists note;
create table if not exists public.lk_join_notes (
  group_id text not null, user_id uuid not null default auth.uid(),
  note text not null check (length(note) between 1 and 300),
  primary key (group_id, user_id),
  foreign key (group_id, user_id) references public.lk_group_members (group_id, user_id) on delete cascade
);

create or replace function public.lk_thread_mine(t text) returns boolean
language sql stable security definer set search_path = public as $$
  select case when t like 'support:%' then substr(t, 9)::uuid = auth.uid() or lk_is_admin()
              when t like 'dm:%' then auth.uid()::text in (split_part(t, ':', 2), split_part(t, ':', 3))
              else false end
$$;
create or replace function public.lk_shares_group(other uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from lk_group_members a join lk_group_members b on a.group_id = b.group_id
    where a.user_id = auth.uid() and b.user_id = other and a.role <> 'pending' and b.role <> 'pending')
$$;
-- Who may write in a thread: support = the player or an admin; direct = the two players, if they share a group and the other hasn't blocked you.
-- 1.76 (Ludvig): besides players in the same group you can write to whoever organises an open coming game or a game you signed up for, and answer whoever wrote to you.
create or replace function public.lk_may_dm(p_other uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select lk_shares_group(p_other)
    or exists (select 1 from lk_games g where g.organiser = p_other and g.status = 'open' and lk_starts(g) > now())
    or exists (select 1 from lk_games g join lk_bookings b on b.game_id = g.id where g.organiser = p_other and b.user_id = auth.uid())
    -- 1.81 (Ludvig): and the owner of a group, also before you are in it.
    or exists (select 1 from lk_groups where created_by = p_other)
    or exists (select 1 from lk_dms d where d.sender = p_other and d.thread = 'dm:' || least(p_other::text, auth.uid()::text) || ':' || greatest(p_other::text, auth.uid()::text))
$$;
revoke execute on function public.lk_may_dm(uuid) from public, anon;
grant execute on function public.lk_may_dm(uuid) to authenticated;
create or replace function public.lk_can_post(t text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare other uuid;
begin
  if lk_is_banned() or not lk_thread_mine(t) then return false; end if;
  if t like 'support:%' then return true; end if;
  other := case when split_part(t, ':', 2) = auth.uid()::text then split_part(t, ':', 3) else split_part(t, ':', 2) end;
  if exists (select 1 from lk_blocks where user_id = other and blocked = auth.uid()) then return false; end if;
  if exists (select 1 from lk_blocks where user_id = auth.uid() and blocked = other) then return false; end if;
  return lk_is_admin() or lk_is_guest() is false and lk_may_dm(other);
end $$;

alter table public.lk_dms enable row level security;
alter table public.lk_dm_reads enable row level security;
alter table public.lk_dm_state enable row level security;
alter table public.lk_blocks enable row level security;
alter table public.lk_join_notes enable row level security;
revoke all on public.lk_join_notes from anon;
grant select, insert, delete on public.lk_join_notes to authenticated;
drop policy if exists lk_join_notes_read on public.lk_join_notes;
drop policy if exists lk_join_notes_insert on public.lk_join_notes;
drop policy if exists lk_join_notes_delete on public.lk_join_notes;
create policy lk_join_notes_read on public.lk_join_notes for select to authenticated using (user_id = auth.uid() or public.lk_group_admin(group_id) or public.lk_is_admin());
create policy lk_join_notes_insert on public.lk_join_notes for insert to authenticated with check (
  user_id = auth.uid() and exists (select 1 from public.lk_group_members m where m.group_id = lk_join_notes.group_id and m.user_id = auth.uid() and m.role = 'pending'));
create policy lk_join_notes_delete on public.lk_join_notes for delete to authenticated using (user_id = auth.uid() or public.lk_group_admin(group_id) or public.lk_is_admin());
revoke all on public.lk_dms, public.lk_dm_reads, public.lk_dm_state, public.lk_blocks from anon;
grant select, insert, delete on public.lk_dms to authenticated;
grant select, insert, update on public.lk_dm_reads to authenticated;
grant select, insert, update, delete on public.lk_dm_state, public.lk_blocks to authenticated;
drop policy if exists lk_dms_read on public.lk_dms;
drop policy if exists lk_dms_insert on public.lk_dms;
drop policy if exists lk_dms_delete on public.lk_dms;
create policy lk_dms_read on public.lk_dms for select to authenticated using (public.lk_thread_mine(thread));
create policy lk_dms_insert on public.lk_dms for insert to authenticated with check (sender = auth.uid() and public.lk_can_post(thread));
create policy lk_dms_delete on public.lk_dms for delete to authenticated using (public.lk_is_admin());
drop policy if exists lk_dm_reads_all on public.lk_dm_reads;
create policy lk_dm_reads_all on public.lk_dm_reads for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid() and public.lk_thread_mine(thread));
drop policy if exists lk_dm_state_all on public.lk_dm_state;
create policy lk_dm_state_all on public.lk_dm_state for all to authenticated using (public.lk_is_admin()) with check (public.lk_is_admin());
drop policy if exists lk_blocks_all on public.lk_blocks;
create policy lk_blocks_all on public.lk_blocks for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid() and blocked <> auth.uid());

-- New message: notify the other side (support messages go to every admin).
create or replace function public.lk_dm_notify() returns trigger
language plpgsql security definer set search_path = public as $$
declare nm text; a uuid; other uuid;
begin
  select short_name into nm from lk_players where id = new.sender;
  if new.thread like 'support:%' then
    other := substr(new.thread, 9)::uuid;
    if new.sender = other then
      for a in select id from lk_players where role = 'admin' and id <> new.sender loop
        perform lk_notify(a, 'Nytt meddelande till Lirafotboll från ' || nm, '#dm-' || new.thread);
      end loop;
      delete from lk_dm_state where thread = new.thread;
    else
      perform lk_notify(other, 'Lirafotboll har svarat på ditt meddelande', '#dm-' || new.thread);
      insert into lk_dm_state (thread, handled_at) values (new.thread, now()) on conflict (thread) do update set handled_at = now();
    end if;
  else
    other := case when split_part(new.thread, ':', 2) = new.sender::text then split_part(new.thread, ':', 3) else split_part(new.thread, ':', 2) end;
    -- One notification per conversation until it is read.
    if not exists (select 1 from lk_notifs where user_id = other and link = '#dm-' || new.thread and not read) then
      perform lk_notify(other, 'Nytt meddelande från ' || nm, '#dm-' || new.thread);
    end if;
  end if;
  return new;
end $$;
drop trigger if exists lk_dm_notify on public.lk_dms;
create trigger lk_dm_notify after insert on public.lk_dms for each row execute function public.lk_dm_notify();

-- At most five open join requests per player.
create or replace function public.lk_join_request() returns trigger
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if new.role <> 'pending' or lk_is_admin() then return new; end if;
  select count(*) into n from lk_group_members where user_id = new.user_id and role = 'pending';
  if n >= 5 then raise exception 'Du har redan flera förfrågningar som väntar på svar.'; end if;
  return new;
end $$;
drop trigger if exists lk_join_request on public.lk_group_members;
create trigger lk_join_request before insert on public.lk_group_members for each row execute function public.lk_join_request();

-- Earlier contact-form messages (questions and bug reports) move into support conversations.
insert into public.lk_dms (id, thread, sender, body, at)
  select 'r' || r.id, 'support:' || r.reporter, r.reporter, left((case r.kind when 'bug' then 'Något funkar inte: ' else '' end) || r.reason, 1000), r.at
  from public.lk_reports r where r.kind in ('question', 'bug') on conflict (id) do nothing;
insert into public.lk_dm_state (thread, handled_at)
  select distinct 'support:' || reporter, now() from public.lk_reports where kind in ('question', 'bug') and handled on conflict do nothing;
delete from public.lk_reports where kind in ('question', 'bug');

do $$ declare t text; begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['lk_dms', 'lk_reports'] loop
      if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;

-- ---------- spam protection ----------
-- Limits on how fast one person can post, create and sign up. Site admins are exempt.
alter table public.lk_notifs add column if not exists by_user uuid default auth.uid();
create index if not exists lk_notifs_by on public.lk_notifs (by_user, at desc);
create index if not exists lk_messages_user_at on public.lk_messages (user_id, at desc);

create or replace function public.lk_rate_limit() returns trigger
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); n int;
begin
  if me is null or lk_is_admin() then return new; end if;
  if tg_table_name in ('lk_messages', 'lk_dms') then
    new.at := now(); -- the time a message was sent is set here, so it can't be backdated around the limit
    select count(*) into n from (select at from lk_messages where user_id = me and at > now() - interval '1 minute' union all select at from lk_dms where sender = me and at > now() - interval '1 minute') x;
    if n >= 8 then raise exception 'Du skickar för många meddelanden. Vänta en minut och försök igen.'; end if;
    select count(*) into n from (select at from lk_messages where user_id = me and at > now() - interval '1 hour' union all select at from lk_dms where sender = me and at > now() - interval '1 hour') x;
    if n >= 120 then raise exception 'Du har skickat väldigt många meddelanden. Vänta en stund och försök igen.'; end if;
  elsif tg_table_name = 'lk_games' then
    select count(*) into n from lk_games where organiser = me and created_at > now() - interval '1 day';
    if n >= 12 then raise exception 'Du har skapat många matcher i dag. Försök igen i morgon.'; end if;
  elsif tg_table_name = 'lk_groups' then
    select count(*) into n from lk_groups where created_by = me and created_at > now() - interval '1 day';
    if n >= 3 then raise exception 'Du kan skapa högst tre grupper per dag.'; end if;
  elsif tg_table_name = 'lk_polls' then
    select count(*) into n from lk_polls where created_by = me and at > now() - interval '1 day';
    if n >= 10 then raise exception 'Du har startat många omröstningar i dag. Försök igen i morgon.'; end if;
  elsif tg_table_name = 'lk_reports' then
    select count(*) into n from lk_reports where reporter = me and at > now() - interval '1 day';
    if n >= 10 then raise exception 'Du har skickat många meddelanden till admin i dag. Försök igen i morgon.'; end if;
  elsif tg_table_name = 'lk_bookings' then
    if new.user_id = me then
      select count(*) into n from lk_bookings where user_id = me and at > now() - interval '1 hour';
      if n >= 30 then raise exception 'Du har anmält dig väldigt många gånger den senaste timmen. Vänta en stund.'; end if;
    end if;
  elsif tg_table_name = 'lk_notifs' then
    -- Notifications written by the app itself (inside database functions) are not limited.
    if current_user = 'authenticated' then
      select count(*) into n from lk_notifs where by_user = me and at > now() - interval '10 minutes';
      if n >= 150 then raise exception 'För många aviseringar på kort tid. Vänta en stund.'; end if;
    end if;
  end if;
  return new;
end $$;
do $$ declare t text; begin
  foreach t in array array['lk_messages','lk_dms','lk_games','lk_groups','lk_polls','lk_reports','lk_bookings','lk_notifs'] loop
    execute format('drop trigger if exists lk_rate on public.%I', t);
    execute format('create trigger lk_rate before insert on public.%I for each row execute function public.lk_rate_limit()', t);
  end loop;
end $$;

-- Who a player may send a notification to: themselves, site admins, and people they share a game or a group with.
create or replace function public.lk_can_notify(to_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select to_user = auth.uid() or lk_is_admin()
    or exists (select 1 from lk_players where id = to_user and role = 'admin')
    or exists (select 1 from lk_games g where
         (g.organiser = auth.uid() or exists (select 1 from lk_bookings b where b.game_id = g.id and b.user_id = auth.uid()))
         and (g.organiser = to_user or exists (select 1 from lk_bookings b where b.game_id = g.id and b.user_id = to_user)))
    or exists (select 1 from lk_group_members a join lk_group_members b on a.group_id = b.group_id where a.user_id = auth.uid() and b.user_id = to_user)
$$;
drop policy if exists lk_notifs_insert on public.lk_notifs;
create policy lk_notifs_insert on public.lk_notifs for insert to authenticated with check (
  by_user = auth.uid() and (user_id = auth.uid() or (not public.lk_is_banned() and public.lk_can_notify(user_id))));

-- Chat messages only from people in the game (organiser or signed up) or members of the group.
drop policy if exists lk_messages_insert on public.lk_messages;
create policy lk_messages_insert on public.lk_messages for insert to authenticated with check (
  user_id = auth.uid() and not public.lk_is_banned() and (not pin or public.lk_organises(game_id) or public.lk_is_admin())
  and (public.lk_is_admin()
    or (game_id is not null and (public.lk_organises(game_id) or exists (select 1 from public.lk_bookings b where b.game_id = lk_messages.game_id and b.user_id = auth.uid() and b.status in ('confirmed', 'waitlisted', 'declined'))))
    or (group_id is not null and public.lk_in_group(group_id))));

-- ---------- schema version ----------
-- The page compares this with the version it expects and tells admins to rerun this file when it is behind.
-- Events such as "X gick med i gruppen" are shown as events, not as a chat message from whoever let the player in.
alter table public.lk_messages add column if not exists sys boolean not null default false;
alter table public.lk_messages drop constraint if exists lk_messages_sys_check;
-- (the check itself is set further down, in 1.34, so re-running this file never trips on newer event lines)
update public.lk_messages set sys = true where not sys and group_id is not null and body like '% gick med i gruppen';
-- App-wide switches set by the site admin, readable by everyone (signed-out visitors too): 'support', 'maintenance' and 'banner'.
create table if not exists public.lk_config (key text primary key, value jsonb not null, at timestamptz not null default now());
alter table public.lk_config enable row level security;
grant select on public.lk_config to anon, authenticated;
grant insert, update, delete on public.lk_config to authenticated;
drop policy if exists lk_config_read on public.lk_config;
create policy lk_config_read on public.lk_config for select to anon, authenticated using (true);
drop policy if exists lk_config_write on public.lk_config;
create policy lk_config_write on public.lk_config for all to authenticated using (public.lk_is_admin()) with check (public.lk_is_admin());
-- 1.60: the example games and groups are gone.
delete from public.lk_config where key = 'mock';
-- 1.31 (Ludvig): no member head start. The column stays for old clients but is always 0.
alter table public.lk_groups alter column priority_hours set default 0;
update public.lk_groups set priority_hours = 0 where priority_hours <> 0;
-- 1.33 (Ludvig): every group member may plan a game in the group, not only its admins.
drop policy if exists lk_games_insert on public.lk_games;
create policy lk_games_insert on public.lk_games for insert to authenticated with check (
  organiser = auth.uid() and status = 'open' and not public.lk_is_banned() and not public.lk_is_guest()
  and (group_id is null or exists (select 1 from public.lk_group_members m where m.group_id = lk_games.group_id and m.user_id = auth.uid() and m.role <> 'pending')));
-- A group whose creator is gone, or that lost its last admin, gets a creator and admin again: the creator if still a member, else the longest-standing member.
do $$ declare gr record; heir uuid; begin
  for gr in select g.id, g.created_by from public.lk_groups g
      where not exists (select 1 from public.lk_group_members m where m.group_id = g.id and m.user_id = g.created_by and m.role <> 'pending')
         or not exists (select 1 from public.lk_group_members m where m.group_id = g.id and m.role = 'admin') loop
    select m.user_id into heir from public.lk_group_members m where m.group_id = gr.id and m.role <> 'pending'
      order by (m.user_id = gr.created_by) desc, (m.role = 'admin') desc, m.user_id limit 1;
    if heir is not null then
      update public.lk_groups set created_by = heir where id = gr.id and created_by is distinct from heir
        and not exists (select 1 from public.lk_group_members m where m.group_id = gr.id and m.user_id = lk_groups.created_by and m.role <> 'pending');
      update public.lk_group_members set role = 'admin' where group_id = gr.id and user_id = (select created_by from public.lk_groups where id = gr.id) and role <> 'pending';
    end if;
  end loop;
end $$;
-- 1.34: event lines in a group chat (poll started, game created/confirmed/booked/cancelled). Only these shapes may be events.
alter table public.lk_messages drop constraint if exists lk_messages_sys_check;
alter table public.lk_messages add constraint lk_messages_sys_check check (not sys or (group_id is not null and char_length(body) <= 300 and body ~ '^.{1,80} (gick med i gruppen|startade en omröstning: .+|skapade matchen .+|bekräftade matchen .+|bokade planen för .+|ställde in matchen .+)$'));
-- 1.34.5 (Ludvig): indoor halls in the Göteborg area. Added once by id; admins edit or remove them in the app.
insert into public.lk_venues (id, area, data) values
  ('gbg-lundbystrand', 'Göteborg', '{"name": "Lundbystrandshallen", "place": "Lundby", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": "Inomhusfotboll"}'::jsonb),
  ('gbg-lundbyskolan', 'Göteborg', '{"name": "Lundbyskolans sporthallar", "place": "Lundby", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": "Två fullstora hallar, öppnade 2024"}'::jsonb),
  ('gbg-valhallahall', 'Göteborg', '{"name": "Valhalla sporthallar", "place": "Johanneberg", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'::jsonb),
  ('gbg-angeredarena', 'Göteborg', '{"name": "Angered Arena, idrottshallar", "place": "Angered", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'::jsonb),
  ('gbg-lillekarr', 'Göteborg', '{"name": "Lillekärrshallen", "place": "Lillekärr", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'::jsonb),
  ('gbg-karrahall', 'Göteborg', '{"name": "Kärra sporthall", "place": "Hisings Kärra", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'::jsonb),
  ('gbg-askimhall', 'Göteborg', '{"name": "Askims sporthall", "place": "Askim", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": "Vid Askims simhall"}'::jsonb),
  ('gbg-ranneberg', 'Göteborg', '{"name": "Rannebergens sporthall", "place": "Rannebergen", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'::jsonb),
  ('gbg-landala', 'Göteborg', '{"name": "Landala sporthall", "place": "Landala", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'::jsonb),
  ('gbg-katrinelund', 'Göteborg', '{"name": "Katrinelundsgymnasiets sporthall", "place": "Katrinelund", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'::jsonb),
  ('gbg-berghalla', 'Göteborg', '{"name": "Berghalla sporthall", "place": "Västra Frölunda", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'::jsonb),
  ('gbg-gshallen', 'Göteborg', '{"name": "GS-hallen", "place": "Gamlestaden", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'::jsonb),
  ('gbg-lundenhallen', 'Göteborg', '{"name": "Lundenhallen", "place": "Lunden", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'::jsonb),
  ('gbg-gamlestadshallen', 'Göteborg', '{"name": "Gamlestadshallen", "place": "Gamlestaden", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'::jsonb),
  ('mol-aktiviteten', 'Mölndal', '{"name": "Aktiviteten A och B", "place": "Mölndal, Frejagatan 1", "kind": "indoor", "sizes": "Fullstor (A)", "book": "https://molndal.rbok.se/", "info": "", "note": ""}'::jsonb),
  ('mol-almas', 'Mölndal', '{"name": "Almåshallen A och B", "place": "Lindome, Sagbrovägen", "kind": "indoor", "sizes": "Fullstor (A)", "book": "https://molndal.rbok.se/", "info": "", "note": ""}'::jsonb),
  ('mol-eken', 'Mölndal', '{"name": "Ekenhallen", "place": "Kållered, Ekenleden 11", "kind": "indoor", "sizes": "Fullstor", "book": "https://molndal.rbok.se/", "info": "", "note": ""}'::jsonb),
  ('mol-skanhalla', 'Mölndal', '{"name": "Skånhälla sporthall", "place": "Lindome, Spårhagavägen 14", "kind": "indoor", "sizes": "Fullstor", "book": "https://molndal.rbok.se/", "info": "", "note": ""}'::jsonb),
  ('mol-stretered', 'Mölndal', '{"name": "Streteredsskolans sporthall", "place": "Kållered, Ekgårdsvägen 6", "kind": "indoor", "sizes": "Fullstor", "book": "https://molndal.rbok.se/", "info": "", "note": ""}'::jsonb),
  ('kba-kbasporthall', 'Kungsbacka', '{"name": "Kungsbacka sporthall A och B", "place": "Kungsbacka", "kind": "indoor", "sizes": "Idrottshall 20 × 40 m", "book": "https://rbok.kungsbacka.se/", "info": "", "note": ""}'::jsonb),
  ('kba-forsglantan', 'Kungsbacka', '{"name": "Forsgläntans idrottshall", "place": "Kungsbacka", "kind": "indoor", "sizes": "Idrottshall 20 × 40 m", "book": "https://rbok.kungsbacka.se/", "info": "", "note": ""}'::jsonb),
  ('kba-kolla', 'Kungsbacka', '{"name": "Kolla idrottshall", "place": "Kungsbacka", "kind": "indoor", "sizes": "Idrottshall 20 × 40 m", "book": "https://rbok.kungsbacka.se/", "info": "", "note": ""}'::jsonb),
  ('kba-lindalv', 'Kungsbacka', '{"name": "Lindälvshallen", "place": "Kungsbacka", "kind": "indoor", "sizes": "Idrottshall 20 × 40 m", "book": "https://rbok.kungsbacka.se/", "info": "", "note": ""}'::jsonb),
  ('kba-tingberg', 'Kungsbacka', '{"name": "Tingbergshallen", "place": "Kungsbacka", "kind": "indoor", "sizes": "Idrottshall 20 × 40 m", "book": "https://rbok.kungsbacka.se/", "info": "", "note": ""}'::jsonb),
  ('kba-varla', 'Kungsbacka', '{"name": "Varlaskolans idrottshall", "place": "Kungsbacka", "kind": "indoor", "sizes": "Idrottshall 20 × 40 m", "book": "https://rbok.kungsbacka.se/", "info": "", "note": ""}'::jsonb),
  ('kba-skarby', 'Kungsbacka', '{"name": "Skårbyskolans idrottshall", "place": "Kungsbacka", "kind": "indoor", "sizes": "Idrottshall 20 × 40 m", "book": "https://rbok.kungsbacka.se/", "info": "", "note": ""}'::jsonb),
  ('kba-alvsaker', 'Kungsbacka', '{"name": "Älvsåkershallen", "place": "Älvsåker", "kind": "indoor", "sizes": "Idrottshall 20 × 40 m", "book": "https://rbok.kungsbacka.se/", "info": "", "note": ""}'::jsonb),
  ('kba-kapare', 'Kungsbacka', '{"name": "Kaparehallen", "place": "Onsala", "kind": "indoor", "sizes": "Idrottshall 20 × 40 m", "book": "https://rbok.kungsbacka.se/", "info": "", "note": ""}'::jsonb),
  ('kba-presse', 'Kungsbacka', '{"name": "Presse idrottshall", "place": "Onsala", "kind": "indoor", "sizes": "Idrottshall 20 × 40 m", "book": "https://rbok.kungsbacka.se/", "info": "", "note": ""}'::jsonb),
  ('kba-rydet', 'Kungsbacka', '{"name": "Rydets idrottshall", "place": "Onsala", "kind": "indoor", "sizes": "Idrottshall 20 × 40 m", "book": "https://rbok.kungsbacka.se/", "info": "", "note": ""}'::jsonb),
  ('kba-saro', 'Kungsbacka', '{"name": "Särö idrottshall A och B", "place": "Särö", "kind": "indoor", "sizes": "Idrottshall 20 × 40 m", "book": "https://rbok.kungsbacka.se/", "info": "", "note": ""}'::jsonb),
  ('kba-vallda', 'Kungsbacka', '{"name": "Vallda idrottshall", "place": "Vallda", "kind": "indoor", "sizes": "Idrottshall 20 × 40 m", "book": "https://rbok.kungsbacka.se/", "info": "", "note": ""}'::jsonb),
  ('kba-kullavik', 'Kungsbacka', '{"name": "Kullaviks idrottshall", "place": "Kullavik", "kind": "indoor", "sizes": "Idrottshall 20 × 40 m", "book": "https://rbok.kungsbacka.se/", "info": "", "note": ""}'::jsonb),
  ('kba-fjaras', 'Kungsbacka', '{"name": "Fjärås idrottshall", "place": "Fjärås", "kind": "indoor", "sizes": "Idrottshall 20 × 40 m", "book": "https://rbok.kungsbacka.se/", "info": "", "note": ""}'::jsonb),
  ('kba-asa', 'Kungsbacka', '{"name": "Åsa idrottshall", "place": "Åsa", "kind": "indoor", "sizes": "Idrottshall 20 × 40 m", "book": "https://rbok.kungsbacka.se/", "info": "", "note": ""}'::jsonb),
  ('kba-frillesas', 'Kungsbacka', '{"name": "Frillesås idrottshall", "place": "Frillesås", "kind": "indoor", "sizes": "Idrottshall 20 × 40 m", "book": "https://rbok.kungsbacka.se/", "info": "", "note": ""}'::jsonb),
  ('par-arena', 'Partille', '{"name": "Partille Arena", "place": "Gamla Kronvägen 2", "kind": "indoor", "sizes": "", "book": "https://www.partillearena.se/", "info": "", "note": "Bokas via arenan"}'::jsonb),
  ('ler-flodanova', 'Lerum', '{"name": "Floda Nova, hall A och B", "place": "Floda", "kind": "indoor", "sizes": "", "book": "https://lerum.rbok.se/", "info": "", "note": ""}'::jsonb)
on conflict (id) do nothing;
-- 1.35 (Ludvig): a group is either open (anyone joins straight away) or by request (admins let people in). lk_groups.data.open = true means open.
create or replace function public.lk_open_group(g text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from lk_groups where id = g and coalesce((data ->> 'open')::boolean, false))
$$;
revoke execute on function public.lk_open_group(text) from public, anon;
grant execute on function public.lk_open_group(text) to authenticated;
drop policy if exists lk_members_insert on public.lk_group_members;
create policy lk_members_insert on public.lk_group_members for insert to authenticated with check (
  public.lk_is_admin() or public.lk_group_admin(group_id)
  or (user_id = auth.uid() and not public.lk_is_banned() and (role = 'pending'
      or exists (select 1 from public.lk_groups g where g.id = group_id and g.created_by = auth.uid())
      or (role = 'member' and public.lk_open_group(group_id)))));
-- 1.36.2 (Ludvig): the organiser can move a game into a group afterwards, but only into a group they belong to.
create or replace function public.lk_game_group_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.group_id is distinct from old.group_id and new.group_id is not null and not lk_is_admin()
     and not exists (select 1 from lk_group_members m where m.group_id = new.group_id and m.user_id = auth.uid() and m.role <> 'pending') then
    raise exception 'Du kan bara flytta matchen till en grupp du är med i.';
  end if;
  return new;
end $$;
drop trigger if exists lk_game_group_guard on public.lk_games;
create trigger lk_game_group_guard before update on public.lk_games for each row execute function public.lk_game_group_guard();
-- 1.37.1 (Ludvig): more Göteborg halls, school halls included (Frölundaskolan was missing). Added once by id.
insert into public.lk_venues (id, area, data) values
  ('gbg-frolundaskolan', 'Göteborg', '{"name": "Frölundaskolans idrottshall", "place": "Västra Frölunda", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": "Skolhall, bokas kvällar och helger"}'::jsonb),
  ('gbg-onnered', 'Göteborg', '{"name": "Önneredsskolans idrottshall", "place": "Önnered", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": "Skolhall"}'::jsonb),
  ('gbg-vattnedal', 'Göteborg', '{"name": "Vättnedalsskolans idrottshall", "place": "Tynnered", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": "Skolhall"}'::jsonb),
  ('gbg-hovas', 'Göteborg', '{"name": "Hovåsskolans idrottshall", "place": "Hovås", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": "Skolhall"}'::jsonb),
  ('gbg-pavelund', 'Göteborg', '{"name": "Påvelundsskolans idrottshall", "place": "Västra Frölunda", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": "Skolhall"}'::jsonb),
  ('gbg-fiskeback', 'Göteborg', '{"name": "Fiskebäcksskolans idrottshall", "place": "Fiskebäck", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": "Skolhall"}'::jsonb),
  ('gbg-nygard', 'Göteborg', '{"name": "Nygårdsskolans idrottshall", "place": "Västra Frölunda", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": "Skolhall"}'::jsonb),
  ('gbg-bjorlanda', 'Göteborg', '{"name": "Björlanda idrottshall", "place": "Björlanda", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'::jsonb),
  ('gbg-sandeklev', 'Göteborg', '{"name": "Sandeklevshallen", "place": "Hammarkullen", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'::jsonb),
  ('gbg-lindas', 'Göteborg', '{"name": "Lindåshallen", "place": "Västra Frölunda", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'::jsonb),
  ('gbg-rosendal', 'Göteborg', '{"name": "Rosendalshallarna", "place": "Gamlestaden", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'::jsonb),
  ('gbg-kvibergspark', 'Göteborg', '{"name": "Kvibergs Parks sporthall", "place": "Kviberg", "kind": "indoor", "sizes": "Sporthall", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "", "note": ""}'::jsonb)
on conflict (id) do nothing;
-- 1.71 (Ludvig): Stockholm, part 1. Names, addresses and surfaces come from the city's own pages (foreningsservice.stockholm, December 2026).
-- Added only once as a whole, so that a pitch an admin removes stays removed. Positions are looked up in the app (Hitta positioner).
insert into public.lk_venues (id, area, data)
select v.id, v.area, v.data::jsonb from (values
  ('sth1-abrahamsbergs-bollplan', 'Stockholm', '{"name": "Abrahamsbergs bollplan", "place": "Bromma, Grundläggarvägen 22", "kind": "gravel", "sizes": "7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/abrahamsbergs-bollplan", "note": ""}'),
  ('sth1-akalla-gards-bollplan', 'Stockholm', '{"name": "Akalla gårds bollplan", "place": "Järva, Imatragatan 230", "kind": "grass", "sizes": "11-manna eller 7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/akalla-gards-bollplan", "note": ""}'),
  ('sth1-aspuddens-idrottsplats', 'Stockholm', '{"name": "Aspuddens idrottsplats", "place": "Hägersten-Älvsjö, Hövdingagatan 20", "kind": "turf", "sizes": "11-manna, 7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/aspuddens-idrottsplats", "note": ""}'),
  ('sth1-axelsbergs-bollplan', 'Stockholm', '{"name": "Axelsbergs bollplan", "place": "Hägersten-Älvsjö, Hägerstens Allé 55", "kind": "turf", "sizes": "7-manna eller 5-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/axelsbergs-bollplan", "note": ""}'),
  ('sth1-bagarmossens-bollplan', 'Stockholm', '{"name": "Bagarmossens bollplan", "place": "Skarpnäck, Emågatan 15", "kind": "turf", "sizes": "11-manna, 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/bagarmossens-bollplan", "note": ""}'),
  ('sth1-bergholms-bollplan', 'Stockholm', '{"name": "Bergholms bollplan", "place": "Skarpnäck, Laxåvägen", "kind": "gravel", "sizes": "11-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/bergholms-bollplan", "note": ""}'),
  ('sth1-bellevue-bollplan', 'Stockholm', '{"name": "Bellevue bollplan", "place": "Norra innerstaden, Brunnsviksvägen 10", "kind": "turf", "sizes": "7-manna eller 5-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/bellevue-bollplan", "note": ""}'),
  ('sth1-blackebergs-bollplan', 'Stockholm', '{"name": "Blackebergs bollplan", "place": "Hässelby-Vällingby, Björnsonsgatan 166", "kind": "turf", "sizes": "11-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/blackebergs-bollplan", "note": ""}'),
  ('sth1-bredangs-bollplan', 'Stockholm', '{"name": "Bredängs bollplan", "place": "Skärholmen, Ålgrytevägen 155", "kind": "turf", "sizes": "11-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/bredangs-bollplan", "note": ""}'),
  ('sth1-bromstens-idrottsplats', 'Stockholm', '{"name": "Bromstens idrottsplats", "place": "Järva, Midgränd 1", "kind": "turf", "sizes": "11-, 9-, 7- och 5-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/bromstens-idrottsplats", "note": "Har också en gräsplan, 11-manna"}'),
  ('sth1-backahagens-bollplan', 'Stockholm', '{"name": "Bäckahagens bollplan", "place": "Enskede-Årsta-Vantör, Skebokvarnsvägen 53", "kind": "turf", "sizes": "7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/backahagens-bollplan", "note": ""}'),
  ('sth1-baverdalens-bollplan', 'Stockholm', '{"name": "Bäverdalens bollplan", "place": "Enskede-Årsta-Vantör, Bäverbäcksgränd 88", "kind": "turf", "sizes": "7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/baverdalens-bollplan", "note": ""}'),
  ('sth1-dalhagens-bollplan', 'Stockholm', '{"name": "Dalhagens bollplan", "place": "Järva, Husby, Stavangergatan", "kind": "gravel", "sizes": "7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/dalhagens-bollplan", "note": ""}'),
  ('sth1-dromdungens-bollplan', 'Stockholm', '{"name": "Drömdungens bollplan", "place": "Bromma, Nyängsvägen 27", "kind": "gravel", "sizes": "7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/dromdungens-bollplan", "note": ""}'),
  ('sth1-ekhagens-bollplan', 'Stockholm', '{"name": "Ekhagens bollplan", "place": "Norra innerstaden, Åminnevägen 23", "kind": "turf", "sizes": "7-manna eller 5-manna (3 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/ekhagens-bollplan", "note": ""}'),
  ('sth1-elinsborgs-bollplan', 'Stockholm', '{"name": "Elinsborgs bollplan", "place": "Järva, Tensta, Åvingegränd 29", "kind": "turf", "sizes": "", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/elinsborgs-bollplan", "note": ""}'),
  ('sth1-enskede-idrottsplats', 'Stockholm', '{"name": "Enskede idrottsplats", "place": "Enskede-Årsta-Vantör, Enskedevägen 115", "kind": "turf", "sizes": "11-manna (2 st), 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/enskede-idrottsplats", "note": "Har också en gräsplan, 11-manna"}'),
  ('sth1-eriksdals-bollplan', 'Stockholm', '{"name": "Eriksdals bollplan", "place": "Södermalm, Ringvägen 70", "kind": "turf", "sizes": "9-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/eriksdals-bollplan", "note": ""}'),
  ('sth1-farsta-idrottsplats', 'Stockholm', '{"name": "Farsta idrottsplats", "place": "Farsta, Farstaängsvägen 3", "kind": "turf", "sizes": "11-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/farsta-idrottsplats", "note": ""}'),
  ('sth1-fruangens-bollplan', 'Stockholm', '{"name": "Fruängens bollplan", "place": "Hägersten-Älvsjö, Vantörsvägen 228", "kind": "turf", "sizes": "7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/fruangens-bollplan", "note": ""}'),
  ('sth1-glantans-idrottsplats', 'Stockholm', '{"name": "Gläntans idrottsplats", "place": "Järva, Solhem, Kälvestavägen 72", "kind": "grass", "sizes": "11-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/glantans-idrottsplats", "note": ""}'),
  ('sth1-granby-bollplan', 'Stockholm', '{"name": "Granby bollplan", "place": "Järva, Granbyvägen", "kind": "grass", "sizes": "7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/granby-bollplan", "note": ""}'),
  ('sth1-grimsta-bollplan', 'Stockholm', '{"name": "Grimsta bollplan", "place": "Hässelby-Vällingby, Kanngjutargränd 38", "kind": "turf", "sizes": "5-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/grimsta-bollplan", "note": ""}'),
  ('sth1-grimsta-idrottsplats', 'Stockholm', '{"name": "Grimsta idrottsplats", "place": "Hässelby-Vällingby, Gulddragargränd 100", "kind": "turf", "sizes": "11-manna (2 st), 7-manna i tält", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/grimsta-idrottsplats", "note": "Tältet kan bokas via staden tisdag till torsdag 20.30–23"}'),
  ('sth1-grondals-bollplan', 'Stockholm', '{"name": "Gröndals bollplan", "place": "Hägersten-Älvsjö, Gröndalsvägen 89", "kind": "turf", "sizes": "9-manna eller 7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/grondals-bollplan", "note": ""}'),
  ('sth1-gubbangens-bollplan', 'Stockholm', '{"name": "Gubbängens bollplan", "place": "Farsta, Gubbängsvägen", "kind": "turf", "sizes": "11-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/gubbangens-bollplan", "note": ""}'),
  ('sth1-gubbangens-idrottsplats', 'Stockholm', '{"name": "Gubbängens idrottsplats", "place": "Farsta", "kind": "turf", "sizes": "11-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/gubbangens-idrottsplats", "note": ""}'),
  ('sth1-gubbangens-sportfalt', 'Stockholm', '{"name": "Gubbängens sportfält", "place": "Farsta, Örbyleden 10", "kind": "grass", "sizes": "7-manna (4 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/gubbangens-sportfalt", "note": ""}'),
  ('sth1-gardets-sportfalt', 'Stockholm', '{"name": "Gärdets sportfält", "place": "Norra innerstaden, Sandhamnsgatan 80", "kind": "grass", "sizes": "9-manna, 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/gardets-sportfalt", "note": ""}'),
  ('sth1-hagsatra-idrottsplats', 'Stockholm', '{"name": "Hagsätra idrottsplats", "place": "Enskede-Årsta-Vantör, Hovstagränd 1", "kind": "turf", "sizes": "11-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/hagsatra-idrottsplats", "note": ""}'),
  ('sth1-hammarby-idrottsplats', 'Stockholm', '{"name": "Hammarby idrottsplats (Kanalplan)", "place": "Södermalm, Södermannagatan 61", "kind": "turf", "sizes": "11-manna eller 7-manna (2 st), uppvärmd", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/hammarby-idrottsplats", "note": ""}'),
  ('sth1-hammarbyhojdens-idrottsplats', 'Stockholm', '{"name": "Hammarbyhöjdens idrottsplats", "place": "Skarpnäck, Finn Malmgrens väg 45", "kind": "turf", "sizes": "11-manna eller 5-manna (4 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/hammarbyhojdens-idrottsplats", "note": ""}'),
  ('sth1-herrangens-bollplan', 'Stockholm', '{"name": "Herrängens bollplan", "place": "Hägersten-Älvsjö, Segeltorpsvägen 37", "kind": "gravel", "sizes": "7-manna eller 5-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/herrangens-bollplan", "note": ""}'),
  ('sth1-hjorthagens-idrottsplats', 'Stockholm', '{"name": "Hjorthagens idrottsplats", "place": "Norra innerstaden, Jägmästargatan 26", "kind": "turf", "sizes": "11-manna, 7-manna, 5-manna, uppvärmd", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/hjorthagens-idrottsplats", "note": ""}'),
  ('sth1-hjulsta-bollplan', 'Stockholm', '{"name": "Hjulsta bollplan", "place": "Järva, Hjulstastråket 31", "kind": "turf", "sizes": "11-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/hjulsta-bollplan", "note": ""}'),
  ('sth1-hagerstensasens-bollplan', 'Stockholm', '{"name": "Hägerstensåsens bollplan", "place": "Hägersten-Älvsjö, Personnevägen 75", "kind": "turf", "sizes": "11-manna, 7-manna, 5-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/hagerstensasens-bollplan", "note": ""}'),
  ('sth1-hasselby-gards-bollplan', 'Stockholm', '{"name": "Hässelby gårds bollplan", "place": "Hässelby-Vällingby, Loviselundsvägen 40", "kind": "turf", "sizes": "11-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/hasselby-gards-bollplan", "note": ""}'),
  ('sth1-hasselby-idrottsplats', 'Stockholm', '{"name": "Hässelby idrottsplats", "place": "Hässelby-Vällingby, Loviselundsvägen 100", "kind": "turf", "sizes": "9-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/hasselby-idrottsplats", "note": ""}'),
  ('sth1-hasselby-villastads-bollplan', 'Stockholm', '{"name": "Hässelby Villastads bollplan", "place": "Hässelby-Vällingby, Sandviksvägen 159", "kind": "turf", "sizes": "7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/hasselby-villastads-bollplan", "note": ""}'),
  ('sth1-hasselangens-bollplan', 'Stockholm', '{"name": "Hässelängens bollplan", "place": "Hässelby-Vällingby, Beata Sparres gränd", "kind": "turf", "sizes": "7-manna, 5-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/hasselangens-bollplan", "note": ""}'),
  ('sth1-hogdalens-bollplan', 'Stockholm', '{"name": "Högdalens bollplan", "place": "Enskede-Årsta-Vantör, Sjösabrinken 20", "kind": "turf", "sizes": "11-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/hogdalens-bollplan", "note": ""}'),
  ('sth1-johannes-bollplan', 'Stockholm', '{"name": "Johannes bollplan", "place": "Norra innerstaden, Cederdalsgatan 7", "kind": "turf", "sizes": "7-manna eller 5-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/johannes-bollplan", "note": ""}'),
  ('sth1-knutby-bollplan', 'Stockholm', '{"name": "Knutby bollplan", "place": "Järva, Rinkebysvängen 46", "kind": "turf", "sizes": "11-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/knutby-bollplan", "note": ""}'),
  ('sth1-kristinebergs-idrottsplats', 'Stockholm', '{"name": "Kristinebergs idrottsplats", "place": "Kungsholmen, Nordenflychtsvägen 46", "kind": "turf", "sizes": "11-manna, 7-manna, uppvärmd", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/kristinebergs-idrottsplats", "note": ""}'),
  ('sth1-kungsholmens-gymnasiums-bollplan', 'Stockholm', '{"name": "Kungsholmens gymnasiums bollplan", "place": "Kungsholmen, Hantverkargatan 67", "kind": "turf", "sizes": "5-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/kungsholmens-gymnasiums-bollplan", "note": ""}'),
  ('sth1-kvarnbacka-bollplan', 'Stockholm', '{"name": "Kvarnbacka bollplan", "place": "Järva, Jyllandsgatan 3", "kind": "turf", "sizes": "11-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/kvarnbacka-bollplan", "note": ""}'),
  ('sth1-kalvesta-bollplan', 'Stockholm', '{"name": "Kälvesta bollplan", "place": "Hässelby-Vällingby, Bergslagsvägen", "kind": "turf", "sizes": "11-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/kalvesta-bollplan", "note": ""}'),
  ('sth1-kampetorps-bollplan', 'Stockholm', '{"name": "Kämpetorps bollplan", "place": "Hägersten-Älvsjö, Medaljonggatan 3", "kind": "turf", "sizes": "11-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/kampetorps-bollplan", "note": ""}'),
  ('sth1-karrtorps-idrottsplats', 'Stockholm', '{"name": "Kärrtorps idrottsplats", "place": "Skarpnäck, Kärrtorpsvägen 5", "kind": "turf", "sizes": "11-, 9- eller 7-manna (3 planer)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/karrtorps-idrottsplats", "note": ""}'),
  ('sth1-lisebergs-bollplan', 'Stockholm', '{"name": "Lisebergs bollplan", "place": "Hägersten-Älvsjö, Götalandsvägen 150", "kind": "turf", "sizes": "11-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/lisebergs-bollplan", "note": ""}'),
  ('sth1-langholmens-bollplan', 'Stockholm', '{"name": "Långholmens bollplan", "place": "Södermalm, Alstaviksvägen", "kind": "turf", "sizes": "9-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/langholmens-bollplan", "note": ""}'),
  ('sth1-maltesholmsskolans-bollplan', 'Stockholm', '{"name": "Maltesholmsskolans bollplan", "place": "Hässelby-Vällingby, Persikogatan 44", "kind": "turf", "sizes": "7-manna eller 5-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/maltesholmsskolans-bollplan", "note": ""}'),
  ('sth1-mellangardens-bollplan', 'Stockholm', '{"name": "Mellangårdens bollplan", "place": "Järva, Spånga, Norrgårdsvägen 15", "kind": "gravel", "sizes": "7-manna eller 5-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/mellangardens-bollplan", "note": ""}'),
  ('sth1-malarhojdens-idrottsplats', 'Stockholm', '{"name": "Mälarhöjdens idrottsplats", "place": "Hägersten-Älvsjö, Lotta Svärds Gränd 2", "kind": "turf", "sizes": "11-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/malarhojdens-idrottsplats", "note": ""}'),
  ('sth1-nockebyhovs-bollplan', 'Stockholm', '{"name": "Nockebyhovs bollplan", "place": "Bromma, Tyska bottens väg 68", "kind": "turf", "sizes": "7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/nockebyhovs-bollplan", "note": ""}'),
  ('sth1-nya-elementars-bollplan', 'Stockholm', '{"name": "Nya Elementars bollplan", "place": "Bromma, Bergslagsvägen 80", "kind": "gravel", "sizes": "5-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/nya-elementars-bollplan", "note": ""}'),
  ('sth1-nytorps-bollplan', 'Stockholm', '{"name": "Nytorps bollplan", "place": "Skarpnäck, Paternostervägen 54", "kind": "gravel", "sizes": "11-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/nytorps-bollplan", "note": ""}'),
  ('sth1-nalsta-bollplan', 'Stockholm', '{"name": "Nälsta bollplan", "place": "Hässelby-Vällingby, Täbylundsvägen 3", "kind": "turf", "sizes": "11-, 9-, 7- eller 5-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/nalsta-bollplan", "note": ""}'),
  ('sth1-olovslunds-bollplan', 'Stockholm', '{"name": "Olovslunds bollplan", "place": "Bromma, Gustav III:s väg 51", "kind": "turf", "sizes": "9-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/olovslunds-bollplan", "note": ""}'),
  ('sth1-ormkarrs-bollplan', 'Stockholm', '{"name": "Ormkärrs bollplan", "place": "Enskede-Årsta-Vantör, Fjugestagränd 20", "kind": "gravel", "sizes": "7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/ormkarrs-bollplan", "note": ""}'),
  ('sth1-rinkeby-bollplan', 'Stockholm', '{"name": "Rinkeby bollplan", "place": "Järva, Rinkeby, Rinkebystråket 53", "kind": "turf", "sizes": "7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/rinkeby-bollplan", "note": ""}'),
  ('sth1-ragsveds-bollplan', 'Stockholm', '{"name": "Rågsveds bollplan", "place": "Enskede-Årsta-Vantör, Kumlagatan 19", "kind": "turf", "sizes": "7-manna eller 5-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/ragsveds-bollplan", "note": ""}'),
  ('sth1-skarpnacks-sportfalt', 'Stockholm', '{"name": "Skarpnäcks sportfält", "place": "Skarpnäck, Horisontvägen 15", "kind": "turf", "sizes": "11-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/skarpnacks-sportfalt", "note": "Har också fyra gräsplaner, 11-manna"}'),
  ('sth1-skondals-bollplan', 'Stockholm', '{"name": "Sköndals bollplan", "place": "Farsta, Smörbrödsvägen", "kind": "turf", "sizes": "7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/skondals-bollplan", "note": ""}'),
  ('sth1-spanga-fotbollshall', 'Stockholm', '{"name": "Spånga fotbollshall", "place": "Järva, Spånga, Solhems hagväg 4", "kind": "indoor", "sizes": "7-manna, konstgräs", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/spanga-fotbollshall", "note": ""}'),
  ('sth1-spanga-idrottsplats', 'Stockholm', '{"name": "Spånga idrottsplats", "place": "Järva, Spånga, Solhems hagväg 4", "kind": "turf", "sizes": "11-manna, 7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/spanga-idrottsplats", "note": "Har också en gräsplan, 11-manna"}'),
  ('sth1-stadshagens-idrottsplats', 'Stockholm', '{"name": "Stadshagens idrottsplats", "place": "Kungsholmen, Stadshagens idrottsväg 1", "kind": "turf", "sizes": "11-manna (2 st), 7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/stadshagens-idrottsplats", "note": ""}'),
  ('sth1-stora-essinge-idrottsplats', 'Stockholm', '{"name": "Stora Essinge idrottsplats", "place": "Kungsholmen, Essingestråket 1", "kind": "turf", "sizes": "11-manna eller 7-manna (2 st), 5-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/stora-essinge-idrottsplats", "note": ""}'),
  ('sth1-stora-mossens-idrottsplats', 'Stockholm', '{"name": "Stora Mossens idrottsplats", "place": "Bromma, Mosskroken 13", "kind": "turf", "sizes": "11-manna, 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/stora-mossens-idrottsplats", "note": ""}'),
  ('sth1-satra-idrottsplats', 'Stockholm', '{"name": "Sätra idrottsplats", "place": "Skärholmen, Björksätravägen 2", "kind": "grass", "sizes": "11-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/satra-idrottsplats", "note": ""}'),
  ('sth1-tantolundens-bollplan', 'Stockholm', '{"name": "Tantolundens bollplan", "place": "Södermalm, Zinkens väg 20", "kind": "turf", "sizes": "11-manna eller 7-manna (2 st), 5-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/tantolundens-bollplan", "note": ""}'),
  ('sth1-varbergs-idrottsplats', 'Stockholm', '{"name": "Vårbergs idrottsplats", "place": "Skärholmen, Vårbergsvägen 55", "kind": "turf", "sizes": "11-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/varbergs-idrottsplats", "note": ""}'),
  ('sth1-vastberga-idrottsplats', 'Stockholm', '{"name": "Västberga idrottsplats", "place": "Hägersten-Älvsjö, Klensmedsvägen 24", "kind": "turf", "sizes": "11-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/vastberga-idrottsplats", "note": ""}'),
  ('sth1-zinkensdamms-idrottsplats', 'Stockholm', '{"name": "Zinkensdamms idrottsplats", "place": "Södermalm, Ringvägen 16", "kind": "turf", "sizes": "11-manna, 7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/zinkensdamms-idrottsplats", "note": ""}'),
  ('sth1-arsta-idrottsplats', 'Stockholm', '{"name": "Årsta idrottsplats", "place": "Enskede-Årsta-Vantör, Orrfjärdsgränd", "kind": "turf", "sizes": "", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/arsta-idrottsplats", "note": ""}'),
  ('sth1-alvsjo-idrottsplats', 'Stockholm', '{"name": "Älvsjö idrottsplats", "place": "Hägersten-Älvsjö, Älvsjö idrottsväg", "kind": "turf", "sizes": "11-manna och tre mindre planer", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/alvsjo-idrottsplats", "note": ""}'),
  ('sth1-angby-idrottsplats', 'Stockholm', '{"name": "Ängby idrottsplats", "place": "Bromma, Vultejusvägen 14", "kind": "turf", "sizes": "11-manna, 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/angby-idrottsplats", "note": ""}'),
  ('sth1-ostermalms-idrottsplats', 'Stockholm', '{"name": "Östermalms idrottsplats", "place": "Norra innerstaden, Södra Fiskartorpsvägen 2", "kind": "turf", "sizes": "11-manna, 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/ostermalms-idrottsplats", "note": ""}'),
  ('sth1-kvickenstorps-bollplan', 'Stockholm', '{"name": "Kvickenstorps bollplan", "place": "Farsta, Färnebogatan 75", "kind": "turf", "sizes": "11-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/kvickenstorps-bollplan", "note": ""}'),
  ('sth1-langbro-bollplan', 'Stockholm', '{"name": "Långbro bollplan", "place": "Hägersten-Älvsjö, Vantörsvägen", "kind": "turf", "sizes": "7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/langbro-bollplan", "note": ""}'),
  ('sth1-sandakra-bollplan', 'Stockholm', '{"name": "Sandåkra bollplan", "place": "Farsta, Sandåkravägen 23", "kind": "turf", "sizes": "11-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/sandakra-bollplan", "note": ""}'),
  ('sth1-sjostadens-bollplan', 'Stockholm', '{"name": "Sjöstadens bollplan", "place": "Södermalm, Sickla Kanalgata 75", "kind": "gravel", "sizes": "7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/sjostadens-bollplan", "note": ""}'),
  ('sth1-sjoangens-bollplan', 'Stockholm', '{"name": "Sjöängens bollplan", "place": "Hägersten-Älvsjö, Gripsholmsvägen 29", "kind": "turf", "sizes": "11-, 9- eller 7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/sjoangens-bollplan", "note": ""}'),
  ('sth1-skarpnacks-bollplan', 'Stockholm', '{"name": "Skarpnäcks bollplan", "place": "Skarpnäck, Kärrtorpsvägen 91", "kind": "gravel", "sizes": "11-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/skarpnacks-bollplan", "note": ""}'),
  ('sth1-sofiaskolans-bollplan', 'Stockholm', '{"name": "Sofiaskolans bollplan", "place": "Södermalm, Skånegatan 117", "kind": "turf", "sizes": "7-manna eller 5-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/sofiaskolans-bollplan", "note": ""}'),
  ('sth1-solhems-bollplan', 'Stockholm', '{"name": "Solhems bollplan", "place": "Järva, Spånga, Gribbyvägen 101", "kind": "turf", "sizes": "11-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/solhems-bollplan", "note": ""}'),
  ('sth1-stenhagens-bollplan', 'Stockholm', '{"name": "Stenhagens bollplan", "place": "Järva, Porkalagatan 6", "kind": "gravel", "sizes": "7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/stenhagens-bollplan", "note": ""}')
) as v(id, area, data) where not exists (select 1 from public.lk_venues where id like 'sth1-%');
-- 1.71 (Ludvig): Stockholm, part 2. Names, addresses and surfaces come from the city's own pages (foreningsservice.stockholm, December 2026).
-- Added only once as a whole, so that a pitch an admin removes stays removed. Positions are looked up in the app (Hitta positioner).
insert into public.lk_venues (id, area, data)
select v.id, v.area, v.data::jsonb from (values
  ('sth2-solberga-bollplan', 'Stockholm', '{"name": "Solberga bollplan", "place": "Hägersten-Älvsjö, Lerkrogsvägen 30", "kind": "turf", "sizes": "11-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/solberga-bollplan", "note": ""}'),
  ('sth2-stureby-bollplan', 'Stockholm', '{"name": "Stureby bollplan", "place": "Enskede-Årsta-Vantör, Tussmötevägen 241", "kind": "grass", "sizes": "11-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/stureby-bollplan", "note": ""}'),
  ('sth2-stureby-skolas-bollplan', 'Stockholm', '{"name": "Stureby skolas bollplan", "place": "Enskede-Årsta-Vantör, Tystbergavägen 41", "kind": "turf", "sizes": "11-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/stureby-skolas-bollplan", "note": ""}'),
  ('sth2-satra-bollplan', 'Stockholm', '{"name": "Sätra bollplan", "place": "Skärholmen, Björksätravägen 73", "kind": "turf", "sizes": "11-manna eller 7-manna (2 st), 7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/satra-bollplan", "note": "Har också en grusplan, 7-manna"}'),
  ('sth2-smedshagens-bollplan', 'Stockholm', '{"name": "Smedshagens bollplan", "place": "Hässelby-Vällingby, Smedshagsvägen 1", "kind": "turf", "sizes": "7-manna eller 5-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/smedshagens-bollplan", "note": ""}'),
  ('sth2-sundby-bollplan', 'Stockholm', '{"name": "Sundby bollplan", "place": "Bromma, Mjölvägen 80", "kind": "gravel", "sizes": "5-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/sundby-bollplan", "note": ""}'),
  ('sth2-sodra-angby-bollplan', 'Stockholm', '{"name": "Södra Ängby bollplan", "place": "Bromma, Blackebergsvägen", "kind": "turf", "sizes": "11-manna, 7-manna (2 st) eller 5-manna (3 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/sodra-angby-bollplan", "note": ""}'),
  ('sth2-tatorps-bollplan', 'Stockholm', '{"name": "Tätorps bollplan", "place": "Skarpnäck, Pilvingegatan", "kind": "gravel", "sizes": "7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/tatorps-bollplan", "note": ""}'),
  ('sth2-vallingby-bollplan', 'Stockholm', '{"name": "Vällingby bollplan", "place": "Hässelby-Vällingby, Offerdalsgatan 7", "kind": "turf", "sizes": "11-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/vallingby-bollplan", "note": ""}'),
  ('sth2-vastboda-bollplan', 'Stockholm', '{"name": "Västboda bollplan", "place": "Farsta, Värmlandsvägen 9", "kind": "turf", "sizes": "7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/vastboda-bollplan", "note": ""}'),
  ('sth2-akeshovs-bollplan', 'Stockholm', '{"name": "Åkeshovs bollplan", "place": "Bromma, Åkeshovsvägen 43", "kind": "turf", "sizes": "11-manna, 9-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/akeshovs-bollplan", "note": "Har också en grusplan, 7-manna"}'),
  ('sth2-arsta-gards-bollplan', 'Stockholm', '{"name": "Årsta gårds bollplan", "place": "Enskede-Årsta-Vantör, Svärdlångsvägen 22", "kind": "turf", "sizes": "9-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/arsta-gards-bollplan", "note": ""}'),
  ('sth2-arvinge-bollplan', 'Stockholm', '{"name": "Ärvinge bollplan", "place": "Järva, Kista, Själlandsgatan 154", "kind": "turf", "sizes": "11-manna eller 7-manna (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/arvinge-bollplan", "note": ""}'),
  ('sth2-orby-bollplan', 'Stockholm', '{"name": "Örby bollplan", "place": "Enskede-Årsta-Vantör, Vingåkersvägen 19", "kind": "turf", "sizes": "7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/orby-bollplan", "note": ""}'),
  ('sth2-ostra-reals-bollplan', 'Stockholm', '{"name": "Östra Reals bollplan", "place": "Norra innerstaden, Karlavägen 79", "kind": "turf", "sizes": "7-manna", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/ostra-reals-bollplan", "note": ""}'),
  ('sth2-eriksdalshallen', 'Stockholm', '{"name": "Eriksdalshallen", "place": "Södermalm, Ringvägen 70", "kind": "indoor", "sizes": "20 × 40 m, 16 × 36 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/eriksdalshallen", "note": ""}'),
  ('sth2-bandhagshallen', 'Stockholm', '{"name": "Bandhagshallen", "place": "Enskede-Årsta-Vantör, Trollesundsvägen 47", "kind": "indoor", "sizes": "16 × 34 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/bandhagshallen", "note": ""}'),
  ('sth2-beckomberga-idrottshall', 'Stockholm', '{"name": "Beckomberga idrottshall", "place": "Bromma, Söderberga allé 80", "kind": "indoor", "sizes": "17 × 36 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/beckomberga-idrottshall", "note": ""}'),
  ('sth2-blackebergshallen', 'Stockholm', '{"name": "Blackebergshallen", "place": "Bromma, Wergelandsgatan 16", "kind": "indoor", "sizes": "16 × 34 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/blackebergshallen", "note": ""}'),
  ('sth2-bredangshallen', 'Stockholm', '{"name": "Bredängshallen", "place": "Skärholmen, Concordiavägen 21", "kind": "indoor", "sizes": "19 × 37 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/bredangshallen", "note": ""}'),
  ('sth2-brannkyrkahallen', 'Stockholm', '{"name": "Brännkyrkahallen", "place": "Hägersten-Älvsjö, Tellusborgsvägen 10", "kind": "indoor", "sizes": "20 × 38 m, 18 × 34 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/brannkyrkahallen", "note": ""}'),
  ('sth2-engelbrektshallen', 'Stockholm', '{"name": "Engelbrektshallen", "place": "Norra innerstaden, Danderydsgatan 25", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/engelbrektshallen", "note": ""}'),
  ('sth2-enskedehallen', 'Stockholm', '{"name": "Enskedehallen", "place": "Enskede-Årsta-Vantör, Simlångsvägen 50", "kind": "indoor", "sizes": "18 × 38 m, 16 × 38 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/enskedehallen", "note": ""}'),
  ('sth2-farsta-idrottshall', 'Stockholm', '{"name": "Farsta idrottshall", "place": "Farsta, Farstaängsvägen 3", "kind": "indoor", "sizes": "20 × 40 m, 16 × 36 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/farsta-idrottshall", "note": ""}'),
  ('sth2-forsgrenska-idrottshall', 'Stockholm', '{"name": "Forsgrénska idrottshall", "place": "Södermalm, Medborgarplatsen 2", "kind": "indoor", "sizes": "14 × 33 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/forsgrenska-idrottshall", "note": ""}'),
  ('sth2-grimstahallen', 'Stockholm', '{"name": "Grimstahallen", "place": "Bromma, Kanngjutargränd 22", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/grimstahallen", "note": ""}'),
  ('sth2-gardeshallen', 'Stockholm', '{"name": "Gärdeshallen", "place": "Norra innerstaden, Valhallavägen 181", "kind": "indoor", "sizes": "18 × 36 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/gardeshallen", "note": ""}'),
  ('sth2-hagsatrahallen', 'Stockholm', '{"name": "Hagsätrahallen", "place": "Enskede-Årsta-Vantör, Glanshammarsgatan 11", "kind": "indoor", "sizes": "16 × 34 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/hagsatrahallen", "note": ""}'),
  ('sth2-gubbangshallen', 'Stockholm', '{"name": "Gubbängshallen", "place": "Farsta, Lingvägen 131", "kind": "indoor", "sizes": "20 × 34 m, 13 × 25 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/gubbangshallen", "note": ""}'),
  ('sth2-hjorthagshallen', 'Stockholm', '{"name": "Hjorthagshallen", "place": "Norra innerstaden, Gasverksvägen 12", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/hjorthagshallen", "note": ""}'),
  ('sth2-husbyhallen', 'Stockholm', '{"name": "Husbyhallen", "place": "Järva, Husby, Edvard Griegsgången 15", "kind": "indoor", "sizes": "17 × 34 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/husbyhallen", "note": ""}'),
  ('sth2-hasselbyhallen', 'Stockholm', '{"name": "Hässelbyhallen", "place": "Hässelby-Vällingby, Köpingsvägen 22", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/hasselbyhallen", "note": ""}'),
  ('sth2-hogdalens-idrottshall', 'Stockholm', '{"name": "Högdalens idrottshall", "place": "Enskede-Årsta-Vantör", "kind": "indoor", "sizes": "19 × 39 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/hogdalens-idrottshall", "note": ""}'),
  ('sth2-kanalhallen', 'Stockholm', '{"name": "Kanalhallen", "place": "Södermalm, Skansbrogatan 5", "kind": "indoor", "sizes": "18 × 36 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/kanalhallen", "note": ""}'),
  ('sth2-konradsbergshallen', 'Stockholm', '{"name": "Konradsbergshallen", "place": "Kungsholmen, Konradsbergsgatan 2", "kind": "indoor", "sizes": "17 × 36 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/konradsbergshallen", "note": ""}'),
  ('sth2-kampetorpshallarna', 'Stockholm', '{"name": "Kämpetorpshallarna", "place": "Hägersten-Älvsjö, Medaljonggatan 3", "kind": "indoor", "sizes": "20 × 40 m (2 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/kampetorpshallarna", "note": ""}'),
  ('sth2-karrtorpshallen', 'Stockholm', '{"name": "Kärrtorpshallen", "place": "Skarpnäck, Karlsövägen 9", "kind": "indoor", "sizes": "16 × 34 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/karrtorpshallen", "note": ""}'),
  ('sth2-liljeholmshallarna', 'Stockholm', '{"name": "Liljeholmshallarna", "place": "Hägersten-Älvsjö, Mejerivägen 4", "kind": "indoor", "sizes": "18 × 37 m (3 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/liljeholmshallarna", "note": ""}'),
  ('sth2-riddersvikshallen', 'Stockholm', '{"name": "Riddersvikshallen", "place": "Hässelby-Vällingby, Sandviksvägen 159", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/riddersvikshallen", "note": ""}'),
  ('sth2-rinkebyhallen', 'Stockholm', '{"name": "Rinkebyhallen", "place": "Järva, Rinkeby, Rinkebystråket 53", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/rinkebyhallen", "note": ""}'),
  ('sth2-rodabergshallen', 'Stockholm', '{"name": "Rödabergshallen", "place": "Norra innerstaden, Upplandsgatan 100", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/rodabergshallen", "note": ""}'),
  ('sth2-st-erikshallen', 'Stockholm', '{"name": "S:t Erikshallen", "place": "Kungsholmen, Polhemsgatan 35", "kind": "indoor", "sizes": "16 × 34 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/st-erikshallen", "note": ""}'),
  ('sth2-sjostadshallen', 'Stockholm', '{"name": "Sjöstadshallen", "place": "Södermalm, Skeppsmäklargatan 1", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/sjostadshallen", "note": ""}'),
  ('sth2-skanstullshallen', 'Stockholm', '{"name": "Skanstullshallen", "place": "Södermalm, Bohusgatan 28", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/skanstullshallen", "note": ""}'),
  ('sth2-skarholmens-idrottshall', 'Stockholm', '{"name": "Skärholmens idrottshall", "place": "Skärholmen, Bodholmsgången 10", "kind": "indoor", "sizes": "20 × 40 m, 14 × 40 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/skarholmens-idrottshall", "note": ""}'),
  ('sth2-skondalshallen', 'Stockholm', '{"name": "Sköndalshallen", "place": "Farsta, Perstorpsvägen 75", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/skondalshallen", "note": ""}'),
  ('sth2-smedshagshallen', 'Stockholm', '{"name": "Smedshagshallen", "place": "Hässelby-Vällingby, Smedshagsvägen 1", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/smedshagshallen", "note": ""}'),
  ('sth2-spangahallen', 'Stockholm', '{"name": "Spångahallen", "place": "Järva, Spånga, Solhemsvägen 48", "kind": "indoor", "sizes": "16 × 34 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/spangahallen", "note": ""}'),
  ('sth2-telefonplanshallen', 'Stockholm', '{"name": "Telefonplanshallen", "place": "Hägersten-Älvsjö, Klensmedsvägen 8", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/telefonplanshallen", "note": ""}'),
  ('sth2-tellusborgshallen', 'Stockholm', '{"name": "Tellusborgshallen", "place": "Hägersten-Älvsjö, Herbariegränd 15", "kind": "indoor", "sizes": "20 × 40 m (3 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/tellusborgshallen", "note": ""}'),
  ('sth2-tensta-idrottshall', 'Stockholm', '{"name": "Tensta idrottshall", "place": "Järva, Tensta, Hagstråket 9", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/tensta-idrottshall", "note": ""}'),
  ('sth2-thorildshallen', 'Stockholm', '{"name": "Thorildshallen", "place": "Kungsholmen, Geijersvägen 9", "kind": "indoor", "sizes": "16 × 34 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/thorildshallen", "note": ""}'),
  ('sth2-vastertorps-idrottshall', 'Stockholm', '{"name": "Västertorps idrottshall", "place": "Hägersten-Älvsjö, Personnevägen 90", "kind": "indoor", "sizes": "20 × 40 m, 16 × 36 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/vastertorps-idrottshall", "note": ""}'),
  ('sth2-akeshovs-idrottshall', 'Stockholm', '{"name": "Åkeshovs idrottshall", "place": "Bromma, Bergslagsvägen 60", "kind": "indoor", "sizes": "20 × 34 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/akeshovs-idrottshall", "note": ""}'),
  ('sth2-ulvsunda-idrottscentrum', 'Stockholm', '{"name": "Ulvsunda idrottscentrum", "place": "Bromma, Bryggerivägen 12", "kind": "indoor", "sizes": "31 × 44 m, 20 × 40 m (3 st)", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/ulvsunda-idrottscentrum", "note": ""}'),
  ('sth2-vinstahallen', 'Stockholm', '{"name": "Vinstahallen", "place": "Hässelby-Vällingby, Lyckselevägen 43", "kind": "indoor", "sizes": "33 × 43 m, 24 × 43 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/vinstahallen", "note": ""}'),
  ('sth2-vintervikshallen', 'Stockholm', '{"name": "Vintervikshallen", "place": "Hägersten-Älvsjö, Vinterviksvägen 10", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/vintervikshallen", "note": ""}'),
  ('sth2-arvingehallen', 'Stockholm', '{"name": "Ärvingehallen", "place": "Järva, Kista, Köpenhamnsgatan 15", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://idrottsportalen.stockholm.se/", "info": "https://foreningsservice.stockholm/hitta-idrottsanlaggningar-som-bokas/idrottsanlaggning/arvingehallen", "note": ""}')
) as v(id, area, data) where not exists (select 1 from public.lk_venues where id like 'sth2-%');
-- 1.74 (Ludvig): Malmö. Which places can be booked, their surfaces and sizes come from the city's own lists (fritidsnämnden: football report 2023, booking and prices 2025).
-- Halls smaller than 20 x 40 m and those only for clubs are left out. Added only once as a whole, so that a pitch an admin removes stays removed.
insert into public.lk_venues (id, area, data)
select v.id, v.area, v.data::jsonb from (values
  ('mal1-bulltofta-ip', 'Malmö', '{"name": "Bulltofta IP", "place": "Kirseberg", "kind": "gravel", "sizes": "11-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-bulltofta-motion', 'Malmö', '{"name": "Bulltofta motion", "place": "Husie, Cederströmsgatan 6", "kind": "grass", "sizes": "11-manna (4 st)", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-bunkeflo-ip', 'Malmö', '{"name": "Bunkeflo IP", "place": "Limhamn-Bunkeflo, Ängsdalsvägen", "kind": "turf", "sizes": "11-manna eller 7-manna, 5-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": "Har också gräsplaner"}'),
  ('mal1-backagardens-ip', 'Malmö', '{"name": "Bäckagårdens IP", "place": "Husie, Klågerupsvägen", "kind": "turf", "sizes": "11-manna (2 st)", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-dalhems-ip', 'Malmö', '{"name": "Dalhems IP", "place": "Kirseberg, Gevaldigergatan", "kind": "turf", "sizes": "11-manna, 7-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": "Har också gräs och grus"}'),
  ('mal1-ellenborgs-ip', 'Malmö', '{"name": "Ellenborgs IP", "place": "Husie, Västra Skrävlingevägen", "kind": "grass", "sizes": "11-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-gullviksborgs-ip', 'Malmö', '{"name": "Gullviksborgs IP", "place": "Fosie, Holmviksgatan", "kind": "grass", "sizes": "11-manna, 7-manna (2 st)", "book": "https://malmo.se/bokalokal", "info": "", "note": "Har också grus"}'),
  ('mal1-heleneholms-ip', 'Malmö', '{"name": "Heleneholms IP", "place": "Fosie, Ystadvägen", "kind": "turf", "sizes": "11-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": "Har också gräs och grus"}'),
  ('mal1-husiegards-ip', 'Malmö', '{"name": "Husiegårds IP", "place": "Husie, Husie kyrkoväg", "kind": "turf", "sizes": "11-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": "Har också gräs och grus"}'),
  ('mal1-hyllie-ip', 'Malmö', '{"name": "Hyllie IP", "place": "Hyllie, Hyllie gårds väg", "kind": "turf", "sizes": "11-manna (2 st), 5-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": "Har också gräs"}'),
  ('mal1-hasthagens-ip', 'Malmö', '{"name": "Hästhagens IP", "place": "Västra Innerstaden, Carl Gustafs väg", "kind": "grass", "sizes": "11-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-kirsebergs-ip', 'Malmö', '{"name": "Kirsebergs IP", "place": "Kirseberg, Johanneslustgatan", "kind": "turf", "sizes": "11-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-klagshamns-ip', 'Malmö', '{"name": "Klagshamns IP", "place": "Limhamn-Bunkeflo, Klagshamn", "kind": "grass", "sizes": "11-manna, 7-manna (6 st)", "book": "https://malmo.se/bokalokal", "info": "", "note": "", "lat": 55.521298, "lng": 12.929339, "geo": "auto"}'),
  ('mal1-kroksbacks-ip', 'Malmö', '{"name": "Kroksbäcks IP", "place": "Hyllie, Norrbäcksgatan", "kind": "turf", "sizes": "11-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": "Har också gräs"}'),
  ('mal1-kulladals-ip', 'Malmö', '{"name": "Kulladals IP", "place": "Hyllie, Klemensgatan", "kind": "turf", "sizes": "11-manna, 7-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": "Har också gräs"}'),
  ('mal1-limhamns-ip', 'Malmö', '{"name": "Limhamns IP", "place": "Limhamn-Bunkeflo, Limhamn", "kind": "turf", "sizes": "11-manna (2 st), 5-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": "", "lat": 55.575954, "lng": 12.934442, "geo": "auto"}'),
  ('mal1-limhamnsfaltet', 'Malmö', '{"name": "Limhamnsfältet", "place": "Västra Innerstaden", "kind": "grass", "sizes": "11-manna (2 st)", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-lindeborgs-ip', 'Malmö', '{"name": "Lindeborgs IP", "place": "Hyllie, Lindeborgsgatan", "kind": "turf", "sizes": "11-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": "Har också gräs"}'),
  ('mal1-lindangens-ip', 'Malmö', '{"name": "Lindängens IP", "place": "Fosie, Tenorgatan 2A", "kind": "turf", "sizes": "11-manna (2 st), 7-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": "Har också gräs och grus"}'),
  ('mal1-malmo-ip', 'Malmö', '{"name": "Malmö IP", "place": "Västra Innerstaden, Pildammsvägen", "kind": "turf", "sizes": "11-manna, 7-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-malmo-stadion', 'Malmö', '{"name": "Malmö stadion, konstgräsplanerna", "place": "Hyllie, Eric Perssons väg", "kind": "turf", "sizes": "11-manna (2 st)", "book": "https://malmo.se/bokalokal", "info": "", "note": "Har också gräs"}'),
  ('mal1-mariedals-ip', 'Malmö', '{"name": "Mariedals IP", "place": "Malmö centrum, Mariedalsvägen", "kind": "turf", "sizes": "11-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": "Har också gräs"}'),
  ('mal1-mellanhedens-ip', 'Malmö', '{"name": "Mellanhedens IP", "place": "Västra Innerstaden", "kind": "turf", "sizes": "11-manna eller 7-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-oxie-ip', 'Malmö', '{"name": "Oxie IP", "place": "Oxie", "kind": "grass", "sizes": "11-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": "", "lat": 55.532466, "lng": 13.092763, "geo": "auto"}'),
  ('mal1-oxievangs-ip', 'Malmö', '{"name": "Oxievångs IP", "place": "Oxie", "kind": "turf", "sizes": "11-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": "Har också gräs och grus", "lat": 55.533015, "lng": 13.092184, "geo": "auto"}'),
  ('mal1-pilbacks-ip', 'Malmö', '{"name": "Pilbäcks IP", "place": "Limhamn-Bunkeflo, Tygelsjö", "kind": "turf", "sizes": "11-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-rosengards-ip', 'Malmö', '{"name": "Rosengårds IP", "place": "Rosengård, Frölichs väg", "kind": "turf", "sizes": "11-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": "Har också gräs"}'),
  ('mal1-rosengards-norra-ip', 'Malmö', '{"name": "Rosengårds Norra IP", "place": "Rosengård, Thomsons väg", "kind": "turf", "sizes": "11-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": "Har också gräs"}'),
  ('mal1-sorgenfri-ip', 'Malmö', '{"name": "Sorgenfri IP", "place": "Södra Innerstaden, Båstadsgatan", "kind": "turf", "sizes": "11-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-kombihallen', 'Malmö', '{"name": "Kombihallen", "place": "Hyllie, Eric Perssons väg 31", "kind": "indoor", "sizes": "7-manna", "book": "https://malmo.se/bokalokal", "info": "", "note": "Fotbollshall"}'),
  ('mal1-baltiska-hallen', 'Malmö', '{"name": "Baltiska hallen", "place": "Hyllie, Eric Perssons väg 8a", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": "Klisterhall för handboll"}'),
  ('mal1-baltiska-traningshallen', 'Malmö', '{"name": "Baltiska träningshallen", "place": "Hyllie, Eric Perssons väg 8a", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": "Klisterhall för handboll"}'),
  ('mal1-backagards-sporthall', 'Malmö', '{"name": "Bäckagårdsskolans sporthall", "place": "Husie, Klågerupsvägen 342", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-glasbrukshallen', 'Malmö', '{"name": "Glasbrukshallen", "place": "Limhamn-Bunkeflo, Magasinsgatan", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": "", "lat": 55.591127, "lng": 12.935692, "geo": "auto"}'),
  ('mal1-gottorpshallen', 'Malmö', '{"name": "Gottorpshallen", "place": "Limhamn-Bunkeflo, Glansbaggegatan 14", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-heleneholms-sporthall', 'Malmö', '{"name": "Heleneholms sporthall", "place": "Fosie, Ystadvägen 25", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-herrgardens-sporthall', 'Malmö', '{"name": "Herrgårdens sporthall", "place": "Rosengård, Frölichs väg", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-hyllie-sporthall', 'Malmö', '{"name": "Hyllie sporthall", "place": "Hyllie", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-hyllievangshallen', 'Malmö', '{"name": "Hyllievångshallen", "place": "Hyllie, Ymers gata 4", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-hasthagens-sporthall', 'Malmö', '{"name": "Hästhagens sporthall", "place": "Västra Innerstaden, Carl Gustafs väg 2", "kind": "indoor", "sizes": "20 × 40 m (2 st)", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-kirsebergs-sporthall', 'Malmö', '{"name": "Kirsebergs sporthall", "place": "Kirseberg, Östra Fäladsgatan 60", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-klagshamns-sporthall', 'Malmö', '{"name": "Klagshamns sporthall", "place": "Limhamn-Bunkeflo, Kamratvägen 1", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-kulladals-sporthall', 'Malmö', '{"name": "Kulladals sporthall", "place": "Hyllie, Klemensgatan 14", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-latinskolans-sporthall', 'Malmö', '{"name": "Latinskolans sporthall", "place": "Malmö centrum, Amiralsgatan 2", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-limhamns-sporthall', 'Malmö', '{"name": "Limhamns sporthall", "place": "Limhamn-Bunkeflo, Grönalundsgatan 6", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-lindeborgs-sporthall', 'Malmö', '{"name": "Lindeborgs sporthall", "place": "Hyllie, Lindeborg", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": "", "lat": 55.561599, "lng": 12.989565, "geo": "auto"}'),
  ('mal1-lindangens-sporthall', 'Malmö', '{"name": "Lindängens sporthall", "place": "Fosie, Munkhättegatan 151", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": "Klisterhall för handboll"}'),
  ('mal1-oxievangs-sporthall', 'Malmö', '{"name": "Oxievångs sporthall", "place": "Oxie, Keramikvägen 122", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-pilbackshallen', 'Malmö', '{"name": "Pilbäckshallen", "place": "Limhamn-Bunkeflo, Tygelsjö", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": "", "lat": 55.520519, "lng": 12.994863, "geo": "auto"}'),
  ('mal1-rosengards-sporthall', 'Malmö', '{"name": "Rosengårds sporthall", "place": "Rosengård, von Rosens väg 42", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-ronnens-sporthall', 'Malmö', '{"name": "Rönnens sporthall", "place": "Malmö centrum, Rönnbladsgatan 1B", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-stadions-sporthall', 'Malmö', '{"name": "Stadions sporthall", "place": "Hyllie, Eric Perssons väg 1", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-stapelbaddshallen', 'Malmö', '{"name": "Stapelbäddshallen", "place": "Malmö centrum, Stapelbäddsgatan", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": "Klisterhall för handboll"}'),
  ('mal1-sundsbrohallen', 'Malmö', '{"name": "Sundsbrohallen", "place": "Limhamn-Bunkeflo, Klagshamnsvägen 58", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-toftanas-sporthall', 'Malmö', '{"name": "Toftanäs sporthall", "place": "Husie, Lönnebergagatan 59", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-videdals-sporthall', 'Malmö', '{"name": "Videdals sporthall", "place": "Husie, Videdalsvägen 13", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}'),
  ('mal1-vintrie-sporthall', 'Malmö', '{"name": "Vintrie sporthall", "place": "Hyllie, Vintrie", "kind": "indoor", "sizes": "20 × 40 m", "book": "https://malmo.se/bokalokal", "info": "", "note": ""}')
) as v(id, area, data) where not exists (select 1 from public.lk_venues where id like 'mal1-%');
-- 1.73 (Ludvig: some pitches weren't found on the map): street addresses for those, from the city's, the schools' and the halls' own pages.
-- Berghalla lies in Bergsjön and Nygårdsskolan in Billdal, not in Västra Frölunda. Only touches a pitch whose place is still the old text, so an admin's change stays.
update public.lk_venues v set data = v.data || jsonb_build_object('place', n.now)
  || case when n.lat is not null and not (v.data ? 'lat') then jsonb_build_object('lat', n.lat, 'lng', n.lng, 'geo', 'auto') else '{}'::jsonb end
from (values
  ('gbg-berghalla', 'Västra Frölunda', 'Bergsjön, Bergsjödalen 59', null::numeric, null::numeric),
  ('gbg-karljohan', 'Majorna', 'Majorna, Karl Johanstorget', null, null),
  ('gbg-katrinelund', 'Katrinelund', 'Katrinelund, Skånegatan 14', null, null),
  ('gbg-lillhag', 'Skogome', 'Skogome, Lillhagsparken', null, null),
  ('gbg-lundbyskolan', 'Lundby', 'Lundby, Munkedalsgatan 30', null, null),
  ('gbg-nygard', 'Västra Frölunda', 'Billdal, Äsebackevägen 2', 57.59102, 11.94622),
  ('gbg-rosendal', 'Gamlestaden', 'Gamlestaden, Studiegången 2', null, null),
  ('gbg-serneke', 'Kviberg, Krutvägen 2–4', 'Kviberg, Krutvägen 2', 57.738318, 12.035002),
  ('gbg-vattnedal', 'Tynnered', 'Tynnered, Smaragdgatan 28', null, null),
  ('kba-fjaras', 'Fjärås', 'Fjärås, Rossaredsvägen 626', null, null),
  ('kba-frillesas', 'Frillesås', 'Frillesås, Frillesås Skolväg 10', null, null),
  ('kba-skarby', 'Kungsbacka', 'Kungsbacka, Haramossevägen 5', null, null),
  ('ler-flodanova', 'Floda', 'Floda, Älgvägen 31', null, null),
  ('mol-eken', 'Kållered, Ekenleden 11', 'Kållered, Ekenleden 11', 57.606659, 12.042076),
  ('sth1-granby-bollplan', 'Järva, Granbyvägen', 'Järva, Husby, Granbyvägen', null, null),
  ('sth1-johannes-bollplan', 'Norra innerstaden, Cederdalsgatan 7', 'Norra innerstaden, Cedersdalsgatan 7', null, null),
  ('sth2-hogdalens-idrottshall', 'Enskede-Årsta-Vantör', 'Enskede-Årsta-Vantör, Rangstaplan 2', null, null)
) as n(id, was, now, lat, lng) where v.id = n.id and v.data ->> 'place' = n.was;
-- 1.83.1 (Ludvig: pitches are missing in Göteborg): the ones on the city's own list that we lacked (goteborg.se, Hitta bollplaner, December 2026),
-- plus Sannaplan and Hagenplan. Added once. A pitch an admin has already put in by hand keeps its place and what was written, and gets the rest.
do $$
declare r record; own text;
begin
  if exists (select 1 from public.lk_venues where id like 'gbg2-%') then return; end if;
  for r in select * from (values
    ('gbg2-majvallen', 'majvall', 'Ekedalsgatan', '{"name": "Majvallen", "place": "Majorna, Ekedalsgatan 20", "kind": "turf", "sizes": "11-manna, 5-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "https://goteborg.se/wps/portal/start/uppleva-och-gora/idrott-motion-och-friluftsliv/idrottsanlaggningar-och-hallar/bollplaner/hitta-bollplaner?id=2294", "note": "Stängd för omläggning. Den stora planen väntas öppna våren 2027.", "lat": 57.689548, "lng": 11.936104, "geo": "auto"}'::jsonb),
    ('gbg2-mossen', 'mossen', 'Ljungbackegatan', '{"name": "Mossens IP", "place": "Johanneberg, Ljungbackegatan 1", "kind": "grass", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "https://goteborg.se/wps/portal/start/uppleva-och-gora/idrott-motion-och-friluftsliv/idrottsanlaggningar-och-hallar/bollplaner/hitta-bollplaner?id=2295", "note": "Gräset öppnar 1 maj.", "lat": 57.684483, "lng": 11.979765, "geo": "auto"}'::jsonb),
    ('gbg2-anas', 'ånäs', 'Stockholmsgatan', '{"name": "Ånäsfältet", "place": "Bagaregården, Stockholmsgatan 35", "kind": "gravel", "sizes": "11-manna, 7-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "https://goteborg.se/wps/portal/start/uppleva-och-gora/idrott-motion-och-friluftsliv/idrottsanlaggningar-och-hallar/bollplaner/hitta-bollplaner?id=6117", "note": "11-manna på grus, 7-manna på gräs. Gräset öppnar 1 maj."}'::jsonb),
    ('gbg2-hovas', 'hovåsvall', 'Bockhamnsvägen', '{"name": "Hovåsvallen", "place": "Hovås, Bockhamnsvägen 14", "kind": "grass", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "https://goteborg.se/wps/portal/start/uppleva-och-gora/idrott-motion-och-friluftsliv/idrottsanlaggningar-och-hallar/bollplaner/hitta-bollplaner?id=2486", "note": ""}'::jsonb),
    ('gbg2-sik', 'sik', 'Olof Asklunds', '{"name": "Sikvallen", "place": "Högsbo, Olof Asklunds gata 20", "kind": "grass", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "https://goteborg.se/wps/portal/start/uppleva-och-gora/idrott-motion-och-friluftsliv/idrottsanlaggningar-och-hallar/bollplaner/hitta-bollplaner?id=2509", "note": "Gräset öppnar 1 maj."}'::jsonb),
    ('gbg2-vrango', 'vrångö', 'Vrångö', '{"name": "Vrångö bollplan", "place": "Vrångö, vid Vrångöskolan", "kind": "turf", "sizes": "", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "https://goteborg.se/wps/portal/start/uppleva-och-gora/idrott-motion-och-friluftsliv/idrottsanlaggningar-och-hallar/bollplaner/hitta-bollplaner?id=7462", "note": "Mindre plan för spontanidrott."}'::jsonb),
    ('gbg2-blidvader', 'blidväder', 'Blidvädersgatan', '{"name": "Blidvädersplan", "place": "Biskopsgården, Blidvädersgatan 66", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "https://goteborg.se/wps/portal/start/uppleva-och-gora/idrott-motion-och-friluftsliv/idrottsanlaggningar-och-hallar/bollplaner/hitta-bollplaner?id=6599", "note": "", "lat": 57.709064, "lng": 11.887131, "geo": "auto"}'::jsonb),
    ('gbg2-fjarding', 'fjärding', 'Lantmätaregatan', '{"name": "Fjärdingsplan", "place": "Bjurslätt, Lantmätaregatan 21", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "https://goteborg.se/wps/portal/start/uppleva-och-gora/idrott-motion-och-friluftsliv/idrottsanlaggningar-och-hallar/bollplaner/hitta-bollplaner?id=2301", "note": "", "lat": 57.723518, "lng": 11.942429, "geo": "auto"}'::jsonb),
    ('gbg2-hovgard', 'hovgård', 'Gamla Lillebyvägen', '{"name": "Hovgårdsvallen", "place": "Björlanda, Gamla Lillebyvägen", "kind": "grass", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "https://goteborg.se/wps/portal/start/uppleva-och-gora/idrott-motion-och-friluftsliv/idrottsanlaggningar-och-hallar/bollplaner/hitta-bollplaner?id=2304", "note": ""}'::jsonb),
    ('gbg2-lansman', 'länsmansgård', 'Temperaturgatan', '{"name": "Länsmansgårdens IP", "place": "Länsmansgården, Temperaturgatan 74", "kind": "turf", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "https://goteborg.se/wps/portal/start/uppleva-och-gora/idrott-motion-och-friluftsliv/idrottsanlaggningar-och-hallar/bollplaner/hitta-bollplaner?id=2351", "note": "Har även en rugbyplan på gräs.", "lat": 57.733348, "lng": 11.885585, "geo": "auto"}'::jsonb),
    ('gbg2-rodbo', 'rödbo', 'Rödbo', '{"name": "Rödbovallen", "place": "Rödbo", "kind": "grass", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "https://goteborg.se/wps/portal/start/uppleva-och-gora/idrott-motion-och-friluftsliv/idrottsanlaggningar-och-hallar/bollplaner/hitta-bollplaner?id=2462", "note": ""}'::jsonb),
    ('gbg2-slattadamm', 'slätta', 'Karl Staaffsgatan', '{"name": "Slätta Damm IP", "place": "Slätta Damm, Karl Staaffsgatan 11", "kind": "grass", "sizes": "11-manna, 7-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "https://goteborg.se/wps/portal/start/uppleva-och-gora/idrott-motion-och-friluftsliv/idrottsanlaggningar-och-hallar/bollplaner/hitta-bollplaner?id=2464", "note": "", "lat": 57.729835, "lng": 11.927381, "geo": "auto"}'::jsonb),
    ('gbg2-save', 'säve', 'Tåfjällsvägen', '{"name": "Säve bollplan", "place": "Säve, Tåfjällsvägen 15", "kind": "grass", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "https://goteborg.se/wps/portal/start/uppleva-och-gora/idrott-motion-och-friluftsliv/idrottsanlaggningar-och-hallar/bollplaner/hitta-bollplaner?id=2467", "note": ""}'::jsonb),
    ('gbg2-angered', 'angeredsvall', 'Högaffelsgatan', '{"name": "Angeredsvallen", "place": "Angered, Högaffelsgatan 9", "kind": "grass", "sizes": "11-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "https://goteborg.se/wps/portal/start/uppleva-och-gora/idrott-motion-och-friluftsliv/idrottsanlaggningar-och-hallar/bollplaner/hitta-bollplaner?id=2515", "note": "Stängd tills vidare på grund av ett bygge."}'::jsonb),
    ('gbg2-gardsten', 'gårdsten', 'Gårdsten', '{"name": "Gårdstensplan", "place": "Gårdsten", "kind": "turf", "sizes": "7-manna", "book": "https://bokningochbidrag.goteborg.se/gbg_login/login.html", "info": "https://goteborg.se/wps/portal/start/uppleva-och-gora/idrott-motion-och-friluftsliv/idrottsanlaggningar-och-hallar/bollplaner/hitta-bollplaner?id=7264", "note": ""}'::jsonb),
    ('gbg2-sanna', 'sannaplan', 'Sannaplan', '{"name": "Sannaplan", "place": "Kungsladugård, Sannaplan", "kind": "turf", "sizes": "7-manna, 5-manna", "book": "", "info": "https://sandarnabk.sportadmin.se/", "note": "Bokas via Sandarna BK."}'::jsonb),
    ('gbg2-hagen', 'hagenplan', 'Hagens Prästväg', '{"name": "Hagenplan", "place": "Hagen, Hagens Prästväg 4", "kind": "", "sizes": "", "book": "", "info": "", "note": "", "lat": 57.675438, "lng": 11.882338, "geo": "auto"}'::jsonb)
  ) as v(id, core, street, data) loop
    select v.id into own from public.lk_venues v
      where v.id !~ '^(gbg|kba|mol|par|ler|sth\d|mal\d)-' and v.area not in ('Stockholm', 'Malmö')
        and (v.data ->> 'name' ilike '%' || r.core || '%' or (v.data ->> 'name' ilike 'fotbollsplan%' and (v.data ->> 'place' ilike '%' || r.street || '%'
          or (r.data ? 'lat' and v.data ? 'lat' and abs((v.data ->> 'lat')::numeric - (r.data ->> 'lat')::numeric) < 0.0025 and abs((v.data ->> 'lng')::numeric - (r.data ->> 'lng')::numeric) < 0.0045))))
      order by v.created_at limit 1;
    if own is null then insert into public.lk_venues (id, area, data) values (r.id, 'Göteborg', r.data);
    else
      update public.lk_venues v set area = 'Göteborg', data = r.data || (select coalesce(jsonb_object_agg(e.key, e.value), '{}') from jsonb_each(v.data) e
        where e.value not in ('""', 'null') and not (e.key = 'name' and e.value #>> '{}' ilike 'fotbollsplan%')) where v.id = own;
    end if;
  end loop;
end $$;
-- 1.82 (Ludvig: sensitive information is hidden by default, also in the database). Who gets which rows:
--   signed out: only lk_public() (no day, place, price or people) and what they have a link to (lk_public_item).
--   guest sign-in: the same, plus the games and groups they are in, and the people there.
--   signed in: public games and the list of groups. Games by link only when they are in it, in the group, or through the link itself.
--   group members: the group's chat, members and games. Organisers and admins as before.
create or replace function public.lk_reads_game(g public.lk_games) returns boolean
language sql stable security definer set search_path = public as $$
  select lk_can_see_game(g) and (g.organiser = auth.uid() or lk_is_admin()
    or (not lk_is_guest() and coalesce(g.data ->> 'visibility', 'public') = 'public')
    or exists (select 1 from lk_bookings b where b.game_id = g.id and b.user_id = auth.uid())
    or (g.group_id is not null and exists (select 1 from lk_group_members m where m.group_id = g.group_id and m.user_id = auth.uid() and m.role <> 'pending')))
$$;
create or replace function public.lk_guest_sees_group(p_group text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from lk_group_members where group_id = p_group and user_id = auth.uid())
$$;
-- The people a guest has something to do with: same game (or its organiser), same group, or a conversation.
create or replace function public.lk_guest_knows(p uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select p = auth.uid()
    or exists (select 1 from lk_bookings b join lk_games g on g.id = b.game_id where b.user_id = auth.uid() and (g.organiser = p
      or exists (select 1 from lk_bookings o where o.game_id = b.game_id and o.user_id = p and b.status in ('confirmed', 'waitlisted'))))
    or exists (select 1 from lk_group_members a join lk_group_members b on b.group_id = a.group_id where a.user_id = auth.uid() and a.role <> 'pending' and b.user_id = p and b.role <> 'pending')
    or exists (select 1 from lk_dms d where d.sender = p and lk_thread_mine(d.thread) and not lk_is_admin())
$$;
revoke execute on function public.lk_reads_game(public.lk_games), public.lk_guest_sees_group(text), public.lk_guest_knows(uuid) from public, anon;
grant execute on function public.lk_reads_game(public.lk_games), public.lk_guest_sees_group(text), public.lk_guest_knows(uuid) to authenticated;
drop policy if exists lk_games_read on public.lk_games;
create policy lk_games_read on public.lk_games for select to authenticated using (public.lk_reads_game(lk_games));
drop policy if exists lk_groups_read on public.lk_groups;
create policy lk_groups_read on public.lk_groups for select to authenticated using (not public.lk_is_guest() or public.lk_guest_sees_group(id));
drop policy if exists lk_players_read on public.lk_players;
create policy lk_players_read on public.lk_players for select to authenticated using (not public.lk_is_guest() or id = auth.uid() or public.lk_guest_knows(id));
drop policy if exists lk_ratings_read on public.lk_ratings;
create policy lk_ratings_read on public.lk_ratings for select to authenticated using (not public.lk_is_guest() or auth.uid() in (by_user, to_user));
drop policy if exists lk_messages_read on public.lk_messages;
create policy lk_messages_read on public.lk_messages for select to authenticated using (
  case when game_id is not null then public.lk_sees_players(game_id) when group_id is not null then public.lk_in_group(group_id) or public.lk_is_admin() else public.lk_is_admin() end);
-- A guest doesn't know who runs the app, so the database tells the admins about a guest's report (lk_dm_notify already does for messages).
create or replace function public.lk_guest_report() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if lk_is_guest() then perform lk_notify(p.id, 'Ny rapport från en gäst', '#admin') from lk_players p where p.role = 'admin'; end if;
  return new;
end $$;
drop trigger if exists lk_guest_report on public.lk_reports;
create trigger lk_guest_report after insert on public.lk_reports for each row execute function public.lk_guest_report();
-- 1.39: sign-ups without names, for games whose players you may not see.
create or replace function public.lk_booking_counts() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'game_id', b.game_id, 'role', b.role, 'status', b.status,
      'guest', b.guest is not null, 'at', b.at, 'ok', b.data -> 'ok')), '[]')
  from lk_bookings b join lk_games g on g.id = b.game_id
  where auth.uid() is not null and b.status in ('confirmed', 'waitlisted') and b.user_id <> auth.uid()
    and lk_reads_game(g) and not lk_sees_players(b.game_id)
$$;

-- 1.39: profile statistics, counted over every game (players can no longer read every booking).
-- No-shows and late cancellations only for the player, admins, and organisers the player has signed up with.
create or replace function public.lk_player_stats() returns jsonb
language sql stable security definer set search_path = public as $$
  with done as (
    select b.user_id u, b.id, (b.data ->> 'attended')::boolean att, coalesce((b.data ->> 'goals')::int, 0) goals,
      coalesce((b.data ->> 'assists')::int, 0) assists, g.data gd, g.data ->> 'venue' venue
    from lk_bookings b join lk_games g on g.id = b.game_id
    where b.guest is null and b.status = 'confirmed' and g.recorded and g.starts + make_interval(mins => g.duration) < now()
  ), res as (
    select u, case when not coalesce(att, false) or gd -> 'result' is null or gd -> 'teams' is null then null
      when gd -> 'teams' -> 'light' ? id then sign((gd -> 'result' ->> 'light')::numeric - (gd -> 'result' ->> 'dark')::numeric)
      when gd -> 'teams' -> 'dark' ? id then sign((gd -> 'result' ->> 'dark')::numeric - (gd -> 'result' ->> 'light')::numeric) end r
    from done
  ), fav as (
    select distinct on (u) u, venue from done where venue is not null group by u, venue order by u, count(*) desc, venue
  ), peek as (
    select p.id u, p.id = auth.uid() or lk_is_admin() or exists (select 1 from lk_bookings b join lk_games g on g.id = b.game_id
      where b.user_id = p.id and g.organiser = auth.uid()) ok from lk_players p
  )
  select coalesce(jsonb_object_agg(p.id, jsonb_build_object(
    'played', (select count(*) from done where u = p.id and att),
    'noShows', case when k.ok then (select count(*) from done where u = p.id and att = false) else 0 end,
    'late', case when k.ok then (select count(*) from lk_bookings b where b.user_id = p.id and b.guest is null and b.owes) else 0 end,
    'goals', (select coalesce(sum(goals), 0) from done where u = p.id),
    'assists', (select coalesce(sum(assists), 0) from done where u = p.id),
    'w', (select count(*) from res where u = p.id and r > 0),
    'd', (select count(*) from res where u = p.id and r = 0),
    'l', (select count(*) from res where u = p.id and r < 0),
    'fav', (select venue from fav where u = p.id),
    'upcoming', (select count(*) from lk_bookings b join lk_games g on g.id = b.game_id where b.user_id = p.id and b.guest is null
      and b.status = 'confirmed' and g.status <> 'cancelled' and lk_starts(g) + make_interval(mins => g.duration) >= now()))), '{}')
  from lk_players p join peek k on k.u = p.id
  where auth.uid() is not null and (not lk_is_guest() or lk_guest_knows(p.id))
$$;
revoke execute on function public.lk_sees_players(text), public.lk_booking_counts(), public.lk_player_stats() from public, anon;
grant execute on function public.lk_sees_players(text), public.lk_booking_counts(), public.lk_player_stats() to authenticated;

-- 1.39: organisers' e-mail addresses are no longer handed out. Only your own, and everyone's for admins.
create or replace function public.lk_contacts() returns table (id uuid, email text, swish text)
language sql stable security definer set search_path = public as $$
  select p.id,
    case when p.id = auth.uid() or lk_is_admin() then p.email end,
    case when p.id = auth.uid() or lk_is_admin() or (not lk_is_guest() and exists (
      select 1 from lk_games g join lk_bookings b on b.game_id = g.id where g.organiser = p.id and b.user_id = auth.uid())) then c.swish end
  from lk_players p left join lk_contact c on c.id = p.id
  where auth.uid() is not null
$$;

-- 1.40 (Ludvig): once the pitch is booked, players mark their own payment (and their friends') as paid or not.
-- The organiser sees it in the player list and can change it there; refunded or waived payments stay with the organiser.
create or replace function public.lk_self_pay(p_booking text) returns text
language plpgsql security definer set search_path = public as $$
declare b lk_bookings; g lk_games; nm text; np text;
begin
  if auth.uid() is null then raise exception 'Logga in först.'; end if;
  select * into b from lk_bookings where id = p_booking for update;
  if not found or b.user_id <> auth.uid() then raise exception 'Anmälan finns inte.'; end if;
  select * into g from lk_games where id = b.game_id;
  if g.status = 'cancelled' then raise exception 'Matchen är inställd.'; end if;
  if g.price = 0 and coalesce((g.data ->> 'pitchCost')::int, 0) = 0 then raise exception 'Matchen är gratis.'; end if;
  if g.data ? 'stage' and not g.data ? 'proof' then raise exception 'Du betalar när planen är bokad.'; end if;
  if g.organiser = auth.uid() and b.guest is null then raise exception 'Din del är redan betald.'; end if;
  if not (b.status = 'confirmed' or (b.status = 'cancelled' and b.owes)) then raise exception 'Du har inget att betala här.'; end if;
  if b.pay not in ('unpaid', 'paid') then raise exception 'Arrangören har redan hanterat betalningen.'; end if;
  np := case when b.pay = 'paid' then 'unpaid' else 'paid' end;
  update lk_bookings set pay = np where id = b.id;
  if np = 'paid' then
    select short_name into nm from lk_players where id = auth.uid();
    perform lk_notify(g.organiser, coalesce(lk_short_name(b.guest) || ' (' || nm || 's kompis)', nm) || ' har markerat sig som betald för ' || coalesce(g.data ->> 'title', 'matchen'), '#g-' || g.code);
  end if;
  return np;
end $$;
revoke execute on function public.lk_self_pay(text) from public, anon;
grant execute on function public.lk_self_pay(text) to authenticated;

create or replace function public.lk_full_names() returns table (id uuid, name text)
language sql stable security definer set search_path = public as $$
  select id, name from lk_players where id = auth.uid() or lk_is_admin()
$$;
revoke execute on function public.lk_full_names() from public, anon;
grant execute on function public.lk_full_names() to authenticated;

-- Texts already stored with a full name get the short one (runs each time, a no-op once done).
do $$ declare p record; begin
  for p in select name, short_name from public.lk_players where name <> short_name loop
    update public.lk_notifs set text = replace(text, p.name, p.short_name) where position(p.name in text) > 0;
    update public.lk_messages set body = replace(body, p.name, p.short_name) where sys and position(p.name in body) > 0;
  end loop;
end $$;

-- 1.43 (Ludvig): a site admin can make any member a group's owner. The old owner stays as a group admin.
create or replace function public.lk_set_owner(p_group text, p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
declare gr lk_groups;
begin
  if not lk_is_admin() then raise exception 'Bara administratörer kan göra det.'; end if;
  select * into gr from lk_groups where id = p_group for update;
  if not found then raise exception 'Gruppen finns inte.'; end if;
  if not exists (select 1 from lk_group_members where group_id = p_group and user_id = p_user and role <> 'pending') then
    raise exception 'Den nya ägaren måste vara medlem i gruppen.'; end if;
  if gr.created_by = p_user then return; end if;
  update lk_groups set created_by = p_user where id = p_group;
  update lk_group_members set role = 'admin' where group_id = p_group and user_id in (p_user, gr.created_by) and role <> 'pending';
  perform lk_notify(p_user, 'Du är nu ägare av gruppen ' || coalesce(gr.data ->> 'name', ''), '#grp-' || gr.code);
end $$;
revoke execute on function public.lk_set_owner(text, uuid) from public, anon;
grant execute on function public.lk_set_owner(text, uuid) to authenticated;

-- The owner can only change through lk_set_owner, an account removal or the owner leaving (heir rules above).
create or replace function public.lk_groups_owner_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.created_by is distinct from old.created_by and auth.uid() is not null and not lk_is_admin() and old.created_by <> auth.uid() then
    new.created_by := old.created_by;
  end if;
  return new;
end $$;
drop trigger if exists lk_groups_owner_guard on public.lk_groups;
create trigger lk_groups_owner_guard before update on public.lk_groups for each row execute function public.lk_groups_owner_guard();

-- 1.47 (Ludvig): in groups you join by request, only members (and site admins) see who the members are.
-- Others see the number through lk_member_counts(). Your own row (also a pending request) is always visible.
create or replace function public.lk_sees_members(g text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.lk_is_admin()
    or (not lk_is_guest() and exists (select 1 from lk_groups where id = g and coalesce((data ->> 'open')::boolean, false)))
    or exists (select 1 from lk_group_members where group_id = g and user_id = auth.uid() and role <> 'pending')
$$;
drop policy if exists lk_members_read on public.lk_group_members;
create policy lk_members_read on public.lk_group_members for select to authenticated using (user_id = auth.uid() or public.lk_sees_members(group_id));
-- Polls and votes name members too.
drop policy if exists lk_polls_read on public.lk_polls;
create policy lk_polls_read on public.lk_polls for select to authenticated using (public.lk_sees_members(group_id));
drop policy if exists lk_votes_read on public.lk_poll_votes;
create policy lk_votes_read on public.lk_poll_votes for select to authenticated using (user_id = auth.uid()
  or exists (select 1 from lk_polls p where p.id = poll_id and public.lk_sees_members(p.group_id)));
-- Whoever asks to join can no longer see the group's admins, so the database tells them.
create or replace function public.lk_join_request_notify() returns trigger
language plpgsql security definer set search_path = public as $$
declare gr lk_groups; who text;
begin
  if new.role <> 'pending' then return new; end if;
  select * into gr from lk_groups where id = new.group_id;
  select lk_short_name(name) into who from lk_players where id = new.user_id;
  perform lk_notify(m.user_id, coalesce(who, 'Någon') || ' vill gå med i ' || coalesce(gr.data ->> 'name', 'gruppen'), '#grp-' || gr.code)
    from lk_group_members m where m.group_id = new.group_id and m.role = 'admin';
  return new;
end $$;
drop trigger if exists lk_join_request_notify on public.lk_group_members;
create trigger lk_join_request_notify after insert on public.lk_group_members for each row execute function public.lk_join_request_notify();
-- 1.81 (Ludvig): a group's invite link lets people straight in for 24 hours, also when others have to ask. The key in the link is not readable
-- from the group itself (its code is), only made here for members. Removing someone or saying no ends the group's links.
create table if not exists public.lk_group_invites (
  key text primary key, group_id text not null references public.lk_groups (id) on delete cascade,
  made_by uuid references public.lk_players (id) on delete cascade, at timestamptz not null default now());
alter table public.lk_group_invites enable row level security;
revoke all on public.lk_group_invites from anon, authenticated;
create or replace function public.lk_group_invite(p_group text) returns text
language plpgsql security definer set search_path = public as $$
declare k text;
begin
  if auth.uid() is null or lk_is_banned() or not (lk_is_admin()
      or exists (select 1 from lk_group_members where group_id = p_group and user_id = auth.uid() and role <> 'pending')) then
    raise exception 'Bara gruppens medlemmar kan bjuda in.';
  end if;
  delete from lk_group_invites where at < now() - interval '24 hours';
  select key into k from lk_group_invites where group_id = p_group and made_by = auth.uid() and at > now() - interval '5 minutes' order by at desc limit 1;
  if k is null then
    k := substr(replace(gen_random_uuid()::text, '-', ''), 1, 12) || substr(replace(gen_random_uuid()::text, '-', ''), 1, 6);
    insert into lk_group_invites (key, group_id, made_by) values (k, p_group, auth.uid());
  end if;
  return k;
end $$;
-- Until when a key lets people in, or null.
create or replace function public.lk_invite_till(p_code text, p_key text) returns timestamptz
language sql stable security definer set search_path = public as $$
  select i.at + interval '24 hours' from lk_group_invites i join lk_groups g on g.id = i.group_id
    where i.key = p_key and g.code = p_code and i.at > now() - interval '24 hours'
$$;
create or replace function public.lk_join_invite(p_code text, p_key text) returns void
language plpgsql security definer set search_path = public as $$
declare gr lk_groups; who text;
begin
  if auth.uid() is null then raise exception 'Logga in för att gå med.'; end if;
  if lk_is_banned() then raise exception 'Ditt konto är avstängt.'; end if;
  if lk_invite_till(p_code, p_key) is null then raise exception 'Länken gäller inte längre. Be om att gå med i stället.'; end if;
  select * into gr from lk_groups where code = p_code;
  if exists (select 1 from lk_group_members where group_id = gr.id and user_id = auth.uid() and role <> 'pending') then return; end if;
  insert into lk_group_members (group_id, user_id, role) values (gr.id, auth.uid(), 'member')
    on conflict (group_id, user_id) do update set role = 'member' where lk_group_members.role = 'pending';
  select short_name into who from lk_players where id = auth.uid();
  insert into lk_messages (id, group_id, user_id, body, sys) values (replace(gen_random_uuid()::text, '-', ''), gr.id, auth.uid(), coalesce(who, 'En ny spelare') || ' gick med i gruppen', true);
  perform lk_notify(m.user_id, coalesce(who, 'Någon') || ' gick med i ' || coalesce(gr.data ->> 'name', 'gruppen'), '#grp-' || gr.code)
    from lk_group_members m where m.group_id = gr.id and m.role = 'admin' and m.user_id <> auth.uid();
end $$;
create or replace function public.lk_invites_end() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and auth.uid() <> old.user_id then delete from lk_group_invites where group_id = old.group_id; end if;
  return old;
end $$;
drop trigger if exists lk_invites_end on public.lk_group_members;
create trigger lk_invites_end after delete on public.lk_group_members for each row execute function public.lk_invites_end();
revoke execute on function public.lk_group_invite(text), public.lk_join_invite(text, text) from public, anon;
grant execute on function public.lk_group_invite(text), public.lk_join_invite(text, text) to authenticated;
revoke execute on function public.lk_invite_till(text, text) from public;
grant execute on function public.lk_invite_till(text, text) to anon, authenticated;
create or replace function public.lk_member_counts() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_object_agg(group_id, n), '{}') from (
    select group_id, count(*) n from lk_group_members where role <> 'pending' and auth.uid() is not null group by group_id) x
$$;
revoke execute on function public.lk_sees_members(text), public.lk_member_counts() from public, anon;
grant execute on function public.lk_sees_members(text), public.lk_member_counts() to authenticated;

-- 1.50 (beta): username accounts need "Confirm email" off, which covers the whole Supabase project (shared with other apps).
-- So password sign-ups are only allowed for Lirafotboll usernames; nobody can claim a real e-mail address with a password.
-- Usernames live at the reserved .invalid domain, which nobody can register, so reset mails can never reach anyone.
create or replace function public.lk_password_signup_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(new.encrypted_password, '') <> '' and coalesce(new.is_anonymous, false) = false
     and lower(coalesce(new.email, '')) not like '%@lirakorpen.invalid' then
    raise exception 'Konto med lösenord går bara att skapa med användarnamn.';
  end if;
  return new;
end $$;
drop trigger if exists lk_password_signup_guard on auth.users;
create trigger lk_password_signup_guard before insert on auth.users for each row execute function public.lk_password_signup_guard();

-- 1.56: abusive words are stopped where players write to each other or name things (App Store guideline 1.2 asks for a filter
-- besides reports and blocking). Only grave slurs and threats, whole words, so ordinary football swearing gets through.
-- Messages to the admins and reports are left alone, so people can quote what someone wrote.
create or replace function public.lk_text_ok(t text) returns boolean
language sql immutable set search_path = public as $$
  select coalesce(t, '') !~* ('(^|[^[:alnum:]åäöÅÄÖ])('
    || 'neger|negern|negrer|negrerna|negerjävel|svartskalle|svartskallar|svartskallen|blattejävel|blattejävlar|bögjävel|bögjävlar|judejävel|judejävlar|muslimjävel|muslimjävlar'
    || '|hora|horor|horan|horunge|horungar|horjävel|fitta|fittor|fittjävel|kuksugare|cp-unge|cpunge|mongojävel|våldta dig|våldta er'
    || '|nigger|niggers|nigga|niggas|faggot|faggots|kike|kikes|wetback|tranny|cunt|cunts|whore|whores|rape you'
    || '|ta livet av dig|jag ska döda dig|jag ska mörda dig|ska döda er|kill yourself|kys|heil hitler|sieg heil'
    || ')($|[^[:alnum:]åäöÅÄÖ])')
$$;
create or replace function public.lk_text_guard() returns trigger
language plpgsql set search_path = public as $$
declare n jsonb := to_jsonb(new); o jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) else '{}'::jsonb end; k text; v text;
begin
  if tg_table_name = 'lk_dms' and (n->>'thread') like 'support:%' then return new; end if;
  if tg_table_name = 'lk_messages' and coalesce((n->>'sys')::boolean, false) then return new; end if;
  foreach k in array array['name', 'body'] loop
    v := n->>k; if v is distinct from (o->>k) and not lk_text_ok(v) then raise exception 'Texten innehåller ord som inte är tillåtna i Lirakorpen.'; end if;
  end loop;
  foreach k in array array['name', 'desc', 'title', 'notes', 'abbr', 'venue', 'area'] loop
    v := n->'data'->>k; if v is distinct from (o->'data'->>k) and not lk_text_ok(v) then raise exception 'Texten innehåller ord som inte är tillåtna i Lirakorpen.'; end if;
  end loop;
  return new;
end $$;
do $$ declare t text; begin
  foreach t in array array['lk_messages','lk_dms','lk_games','lk_groups','lk_polls','lk_players'] loop
    execute format('drop trigger if exists lk_text on public.%I', t);
    execute format('create trigger lk_text before insert or update on public.%I for each row execute function public.lk_text_guard()', t);
  end loop;
end $$;

create or replace function public.lk_schema_version() returns int language sql immutable as $$ select 34 $$;
grant execute on function public.lk_schema_version() to authenticated, anon;

-- ---------- live updates ----------
do $$ declare t text; begin
  -- lk_players is left out: live messages carry whole rows, e-mail included. Player changes arrive with the next refresh.
  if exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'lk_players') then
    alter publication supabase_realtime drop table public.lk_players;
  end if;
  foreach t in array array['lk_groups','lk_group_members','lk_games','lk_bookings','lk_messages','lk_notifs','lk_ratings','lk_venues','lk_polls','lk_poll_votes'] loop
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

-- ---------- booking confirmations (files) ----------
-- Private bucket: those in the game can view, only the game's organiser (or an admin) can upload.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('lirakorpen', 'lirakorpen', false, 5242880, array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/gif', 'application/pdf'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists lk_proof_read on storage.objects;
drop policy if exists lk_proof_insert on storage.objects;
drop policy if exists lk_proof_delete on storage.objects;
-- 1.75.6 (Ludvig): the booking confirmation is only for those in the game, its organiser and admins. Files are named proofs/<game id>/<file>.
create or replace function public.lk_sees_proof(p_name text) returns boolean
language sql stable security definer set search_path = public as $$
  select lk_is_admin()
    or exists (select 1 from lk_games g where g.id = split_part(p_name, '/', 2) and g.organiser = auth.uid())
    or exists (select 1 from lk_bookings b where b.game_id = split_part(p_name, '/', 2) and b.user_id = auth.uid() and b.guest is null and b.status = 'confirmed')
$$;
revoke execute on function public.lk_sees_proof(text) from public, anon;
grant execute on function public.lk_sees_proof(text) to authenticated;
create policy lk_proof_read on storage.objects for select to authenticated using (bucket_id = 'lirakorpen' and (owner = auth.uid() or public.lk_sees_proof(name)));
create policy lk_proof_insert on storage.objects for insert to authenticated with check (
  bucket_id = 'lirakorpen' and (storage.foldername(name))[1] = 'proofs'
  and (public.lk_organises((storage.foldername(name))[2]) or public.lk_is_admin()));
create policy lk_proof_delete on storage.objects for delete to authenticated using (
  bucket_id = 'lirakorpen' and (owner = auth.uid() or public.lk_is_admin()));

-- 1.84.0: the app is now called Lirafotboll. The word filter's message keeps the old name until the iPhone app 1.58.1 is replaced
-- (it only knows the English text for that one); the page shows the new name.
update public.lk_notifs set text = replace(text, 'Lirakorpen', 'Lirafotboll') where text like '%Lirakorpen%';
update public.lk_venues set data = jsonb_set(data, '{note}', '"Inomhusfotboll"') where id = 'gbg-lundbystrand' and data->>'note' = 'Används av Korpen för inomhusfotboll';
