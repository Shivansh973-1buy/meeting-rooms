-- =====================================================================
--  Meeting Rooms: database setup for Supabase
--  Run this ONCE in Supabase: SQL Editor -> New query -> paste -> Run.
--  It is safe to run again (it updates functions and policies in place).
--
--  Before running, change the two values marked  >>> CHANGE <<<  below:
--    1. your company email domain (who may sign in)
--    2. the email address of the first admin (you)
-- =====================================================================

-- >>> CHANGE <<<  company email domain, without the @
create or replace function public.allowed_domain() returns text
language sql immutable as $$ select '1buy.ai' $$;

-- Office time zone: "today" and "past" are judged in this zone.
create or replace function public.office_tz() returns text
language sql immutable as $$ select 'Asia/Kolkata' $$;

create extension if not exists btree_gist;

create or replace function public.email_allowed(e text) returns boolean
language sql immutable as $$
  select lower(coalesce(e, '')) like '%@' || public.allowed_domain()
$$;

-- ---------------------------------------------------------------------
--  People (one row per signed-in colleague; created automatically)
-- ---------------------------------------------------------------------
create table if not exists public.profiles (
  id         uuid primary key references auth.users (id) on delete cascade,
  email      text not null unique,
  name       text not null default '' check (char_length(name) <= 60),
  created_at timestamptz not null default now()
);

-- Every new sign-in account: refuse other domains, then create the profile.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not public.email_allowed(new.email) then
    raise exception 'DOMAIN_NOT_ALLOWED: only @% addresses can use Meeting Rooms', public.allowed_domain();
  end if;
  insert into public.profiles (id, email, name)
  values (new.id, lower(new.email),
          initcap(trim(regexp_replace(split_part(new.email, '@', 1), '[._-]+', ' ', 'g'))))
  on conflict (id) do nothing;
  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------
--  Admins (page admins can change or cancel anyone's booking)
-- ---------------------------------------------------------------------
create table if not exists public.admins (
  email    text primary key check (email = lower(email)),
  added_at timestamptz not null default now()
);

create or replace function public.my_email() returns text
language sql stable as $$ select lower(coalesce(auth.jwt() ->> 'email', '')) $$;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.admins where email = public.my_email())
$$;

create or replace function public.is_member() returns boolean
language sql stable as $$ select public.email_allowed(public.my_email()) $$;

-- ---------------------------------------------------------------------
--  Room settings (one row): opening hours and per-room limits
-- ---------------------------------------------------------------------
create table if not exists public.settings (
  id         int primary key default 1 check (id = 1),
  day_start  int not null default 540  check (day_start between 0 and 1440),  -- minutes after midnight (540 = 9:00 AM)
  day_end    int not null default 1080 check (day_end between 0 and 1440),    -- 1080 = 6:00 PM
  rooms      jsonb not null default '{
    "pitch":      {"kind": "group", "capacity": 8,  "maxMins": 240},
    "conference": {"kind": "group", "capacity": 14, "maxMins": 240},
    "rainmaker":  {"kind": "group", "capacity": 6,  "maxMins": 240},
    "connect":    {"kind": "solo",  "capacity": 2,  "maxMins": 60},
    "dial":       {"kind": "solo",  "capacity": 2,  "maxMins": 60}
  }'::jsonb,
  updated_at timestamptz not null default now(),
  constraint open_at_least_an_hour check (day_end - day_start >= 60)
);
insert into public.settings (id) values (1) on conflict (id) do nothing;

-- ---------------------------------------------------------------------
--  Bookings
-- ---------------------------------------------------------------------
create table if not exists public.bookings (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  room       text not null check (room in ('pitch', 'conference', 'rainmaker', 'connect', 'dial')),
  date       date not null,
  start_min  int  not null check (start_min >= 0 and start_min < 1440),
  end_min    int  not null check (end_min > start_min and end_min <= 1440),
  title      text not null default 'Meeting' check (char_length(title) between 1 and 80),
  team       text not null default '' check (char_length(team) <= 40),
  notes      text not null default '' check (char_length(notes) <= 500),
  people     int  not null default 1 check (people between 1 and 99),
  series     uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  -- The database itself refuses two bookings of the same room that overlap in time.
  constraint no_double_booking exclude using gist (
    room with =, date with =, int4range(start_min, end_min) with &&
  )
);
create index if not exists bookings_date_idx on public.bookings (date);
create index if not exists bookings_user_idx on public.bookings (user_id);

-- Backstop checks, in case anyone bypasses the app: hours, length, size, dates.
create or replace function public.check_booking() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  s        public.settings;
  r        jsonb;
  today    date := (now() at time zone public.office_tz())::date;
  last_day date := (date_trunc('month', (now() at time zone public.office_tz())) + interval '6 months' - interval '1 day')::date;
  is_new   boolean := (tg_op = 'INSERT');
begin
  select * into s from public.settings where id = 1;
  r := coalesce(s.rooms -> new.room, '{}'::jsonb);

  if not is_new and new.user_id <> old.user_id then
    raise exception 'OWNER_LOCKED: a booking stays with the person who made it';
  end if;
  if new.end_min - new.start_min < 5 then
    raise exception 'TOO_SHORT: bookings need to be at least 5 minutes long';
  end if;
  if (is_new or new.date <> old.date or new.start_min <> old.start_min) and new.date < today then
    raise exception 'PAST_DATE: pick today or a later date';
  end if;
  if (is_new or new.date <> old.date) and new.date > last_day then
    raise exception 'TOO_FAR_AHEAD: rooms can be booked up to %', last_day;
  end if;
  if (is_new or new.start_min <> old.start_min or new.date <> old.date) and new.start_min < s.day_start then
    raise exception 'OUTSIDE_HOURS: rooms open at % minutes', s.day_start;
  end if;
  if (is_new or new.end_min > old.end_min or new.date <> old.date) and new.end_min > s.day_end then
    raise exception 'OUTSIDE_HOURS: rooms close at % minutes', s.day_end;
  end if;
  if (is_new or (new.end_min - new.start_min) > (old.end_min - old.start_min) or new.room <> old.room)
     and (new.end_min - new.start_min) > coalesce((r ->> 'maxMins')::int, 1440) then
    raise exception 'TOO_LONG: this room can be booked for up to % minutes', (r ->> 'maxMins');
  end if;
  if (is_new or new.people > old.people or new.room <> old.room)
     and new.people > coalesce((r ->> 'capacity')::int, 99) then
    raise exception 'TOO_MANY_PEOPLE: this room fits up to % people', (r ->> 'capacity');
  end if;

  new.updated_at := now();
  return new;
end $$;

drop trigger if exists bookings_check on public.bookings;
create trigger bookings_check
  before insert or update on public.bookings
  for each row execute function public.check_booking();

-- ---------------------------------------------------------------------
--  Table access for the app (needed when the project was created with
--  "Grant API access to new tables automatically" switched off).
--  What each person may actually see or change is decided by the
--  row-level security policies below.
-- ---------------------------------------------------------------------
grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on public.bookings to authenticated;
grant select, update on public.settings to authenticated;
grant select, insert, delete on public.admins to authenticated;
grant select on public.profiles to authenticated;
grant execute on function public.allowed_domain(), public.office_tz(), public.email_allowed(text),
  public.my_email(), public.is_admin(), public.is_member() to authenticated;

-- ---------------------------------------------------------------------
--  Who may do what (row-level security)
-- ---------------------------------------------------------------------
alter table public.profiles enable row level security;
alter table public.admins   enable row level security;
alter table public.settings enable row level security;
alter table public.bookings enable row level security;

-- People: colleagues see each other's names; you can only rename yourself.
drop policy if exists "members read profiles" on public.profiles;
create policy "members read profiles" on public.profiles for select to authenticated using (public.is_member());
drop policy if exists "rename yourself" on public.profiles;
create policy "rename yourself" on public.profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());
revoke update on public.profiles from authenticated;
grant update (name) on public.profiles to authenticated;

-- Admins: everyone can see who the admins are; only admins add or remove admins (never themselves).
drop policy if exists "members read admins" on public.admins;
create policy "members read admins" on public.admins for select to authenticated using (public.is_member());
drop policy if exists "admins add admins" on public.admins;
create policy "admins add admins" on public.admins for insert to authenticated with check (public.is_admin() and public.email_allowed(email));
drop policy if exists "admins remove admins" on public.admins;
create policy "admins remove admins" on public.admins for delete to authenticated using (public.is_admin() and email <> public.my_email());

-- Settings: everyone reads; only admins change.
drop policy if exists "members read settings" on public.settings;
create policy "members read settings" on public.settings for select to authenticated using (public.is_member());
drop policy if exists "admins change settings" on public.settings;
create policy "admins change settings" on public.settings for update to authenticated using (public.is_admin()) with check (public.is_admin());

-- Bookings: everyone sees all bookings; you create your own; only the booker or an admin changes or cancels.
drop policy if exists "members read bookings" on public.bookings;
create policy "members read bookings" on public.bookings for select to authenticated using (public.is_member());
drop policy if exists "members book for themselves" on public.bookings;
create policy "members book for themselves" on public.bookings for insert to authenticated with check (public.is_member() and user_id = auth.uid());
drop policy if exists "booker or admin changes" on public.bookings;
create policy "booker or admin changes" on public.bookings for update to authenticated using (user_id = auth.uid() or public.is_admin()) with check (user_id = auth.uid() or public.is_admin());
drop policy if exists "booker or admin cancels" on public.bookings;
create policy "booker or admin cancels" on public.bookings for delete to authenticated using (user_id = auth.uid() or public.is_admin());

-- ---------------------------------------------------------------------
--  Live updates: every open app hears about changes straight away
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['bookings', 'settings', 'admins', 'profiles'] loop
    begin
      execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object or undefined_object then null;
    end;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- >>> CHANGE <<<  the first admin (you). Add more admins later from the app's Admin page.
-- ---------------------------------------------------------------------
insert into public.admins (email) values (lower('your.name@1buy.ai')) on conflict (email) do nothing;
