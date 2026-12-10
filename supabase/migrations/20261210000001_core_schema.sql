-- Core tables for Anchor. Mirrors the SwiftData models in App/Models/Models.swift.
-- Tasks are deliberately absent: they live on-device and in EventKit only.
--
-- Row ids are client-generated UUIDs (the SwiftData `id`), so offline rows can be
-- upserted without a round trip. Days are `date` (the app's DayKey, user-local).

-- ---------------------------------------------------------------------------
-- profiles: one row per auth user, created by trigger on sign-up.
-- ---------------------------------------------------------------------------
create table public.profiles (
  id            uuid primary key references auth.users (id) on delete cascade,
  display_name  text check (char_length(display_name) <= 60),
  -- IANA zone, so the lapse job can work out "today" for this user.
  time_zone     text not null default 'UTC',
  -- App heartbeat; lets the lapse job notice uninstalls (no activity at all).
  last_seen_at  timestamptz,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

create function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, display_name)
  values (
    new.id,
    left(coalesce(new.raw_user_meta_data ->> 'full_name', new.raw_user_meta_data ->> 'name'), 60)
  );
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------------
-- personal_values: the 3–5 values a user's habits serve.
-- (Named personal_values because VALUES is an SQL keyword.)
-- ---------------------------------------------------------------------------
create table public.personal_values (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  label        text not null check (char_length(btrim(label)) between 1 and 40),
  symbol       text not null default 'star.fill' check (char_length(symbol) <= 64),
  color_index  smallint not null default 0 check (color_index between 0 and 31),
  sort_order   integer not null default 0,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  -- Target for the composite foreign key on habits (value must belong to the same user).
  unique (id, user_id)
);

create index personal_values_user_idx on public.personal_values (user_id);

-- ---------------------------------------------------------------------------
-- habits: recurring habits, stored as a weekday set (1 = Sunday … 7 = Saturday).
-- ---------------------------------------------------------------------------
create table public.habits (
  id                  uuid primary key default gen_random_uuid(),
  user_id             uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  value_id            uuid,
  name                text not null check (char_length(btrim(name)) between 1 and 80),
  scheduled_weekdays  smallint[] not null default '{1,2,3,4,5,6,7}'
                        check (scheduled_weekdays <@ '{1,2,3,4,5,6,7}'::smallint[]),
  start_day           date not null default current_date,
  sort_order          integer not null default 0,
  is_archived         boolean not null default false,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  unique (id, user_id),
  -- Deleting a value un-links its habits but keeps them (and keeps user_id).
  foreign key (value_id, user_id)
    references public.personal_values (id, user_id)
    on delete set null (value_id)
);

create index habits_user_idx on public.habits (user_id);
create index habits_value_idx on public.habits (value_id);

-- ---------------------------------------------------------------------------
-- checkins: one habit on one day. Toggled, never deleted by the app, so offline
-- un-checks sync too. user_id is denormalised for RLS and the lapse job; the
-- composite foreign key keeps it equal to the habit's owner.
-- ---------------------------------------------------------------------------
create table public.checkins (
  id          uuid primary key default gen_random_uuid(),
  habit_id    uuid not null,
  user_id     uuid not null default auth.uid(),
  day         date not null,
  completed   boolean not null default true,
  -- Set by the client at edit time; used for last-write-wins on sync.
  updated_at  timestamptz not null default now(),
  created_at  timestamptz not null default now(),
  unique (habit_id, day),
  foreign key (habit_id, user_id)
    references public.habits (id, user_id)
    on delete cascade
);

create index checkins_user_day_idx on public.checkins (user_id, day desc);

-- ---------------------------------------------------------------------------
-- coach_links: a user (client) invites a coach. Rows are created and activated
-- only by Edge Functions (service role); clients can tune permissions or revoke.
-- ---------------------------------------------------------------------------
create table public.coach_links (
  id                     uuid primary key default gen_random_uuid(),
  client_id              uuid not null references public.profiles (id) on delete cascade,
  coach_id               uuid references public.profiles (id) on delete cascade,
  coach_name             text not null check (char_length(btrim(coach_name)) between 1 and 60),
  coach_email            text not null check (coach_email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  invite_code            text not null unique check (invite_code ~ '^[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}$'),
  status                 text not null default 'pending' check (status in ('pending', 'active', 'revoked')),
  can_view_progress      boolean not null default true,
  receives_lapse_alerts  boolean not null default true,
  lapse_threshold_days   smallint not null default 3 check (lapse_threshold_days between 1 and 30),
  created_at             timestamptz not null default now(),
  activated_at           timestamptz,
  revoked_at             timestamptz,
  check (coach_id is null or coach_id <> client_id),
  check (status <> 'active' or (coach_id is not null and activated_at is not null)),
  check (status <> 'revoked' or revoked_at is not null)
);

create index coach_links_client_idx on public.coach_links (client_id);
create index coach_links_coach_idx on public.coach_links (coach_id) where coach_id is not null;
-- A coach has at most one live link per client.
create unique index coach_links_one_live_per_pair
  on public.coach_links (client_id, coach_id)
  where status in ('pending', 'active') and coach_id is not null;

-- ---------------------------------------------------------------------------
-- Timestamps and last-write-wins.
-- ---------------------------------------------------------------------------

-- Server-managed updated_at (profiles).
create function public.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create trigger profiles_touch before update on public.profiles
  for each row execute function public.touch_updated_at();

-- Client-managed updated_at (synced rows): an update carrying an older
-- updated_at than the stored row is a stale offline edit and is skipped.
create function public.keep_newer_row()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.updated_at < old.updated_at then
    return null;
  end if;
  return new;
end;
$$;

create trigger personal_values_lww before update on public.personal_values
  for each row execute function public.keep_newer_row();
create trigger habits_lww before update on public.habits
  for each row execute function public.keep_newer_row();
create trigger checkins_lww before update on public.checkins
  for each row execute function public.keep_newer_row();
