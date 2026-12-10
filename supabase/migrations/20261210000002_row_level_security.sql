-- Row-Level Security for every table in public.
--
-- Rules:
--   * A user reads and writes only their own values, habits and check-ins.
--   * A coach reads (never writes) a client's values, habits and check-ins only
--     while their link is active AND can_view_progress is on.
--   * Linked users can see each other's profile (name), nothing more.
--   * coach_links rows are created/activated only by Edge Functions (service role).
--     A client may rename the coach, tune permissions, or revoke; a coach may revoke.
--   * anon gets nothing.

-- Helpers live in a schema PostgREST doesn't expose, so they aren't callable as RPCs.
create schema if not exists private;
grant usage on schema private to authenticated;

-- security definer so the policy check doesn't depend on (or recurse through)
-- the caller's own coach_links visibility.
create function private.can_view_progress_of(client uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.coach_links l
    where l.client_id = client
      and l.coach_id = (select auth.uid())
      and l.status = 'active'
      and l.can_view_progress
  );
$$;

create function private.is_linked_with(other uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.coach_links l
    where l.status = 'active'
      and (
        (l.client_id = (select auth.uid()) and l.coach_id = other)
        or (l.coach_id = (select auth.uid()) and l.client_id = other)
      )
  );
$$;

revoke all on function private.can_view_progress_of(uuid) from public;
revoke all on function private.is_linked_with(uuid) from public;
grant execute on function private.can_view_progress_of(uuid) to authenticated;
grant execute on function private.is_linked_with(uuid) to authenticated;

-- Trigger function: not exposed as RPC.
revoke all on function public.handle_new_user() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Enable RLS and drop anon's default grants.
-- ---------------------------------------------------------------------------
alter table public.profiles        enable row level security;
alter table public.personal_values enable row level security;
alter table public.habits          enable row level security;
alter table public.checkins        enable row level security;
alter table public.coach_links     enable row level security;

revoke all on public.profiles, public.personal_values, public.habits, public.checkins, public.coach_links
  from anon;

-- Profiles are created by the sign-up trigger and removed with the auth user.
revoke insert, delete on public.profiles from authenticated;
-- Links are created by the invite-coach Edge Function and kept for history.
revoke insert, delete on public.coach_links from authenticated;

-- ---------------------------------------------------------------------------
-- profiles
-- ---------------------------------------------------------------------------
create policy "profiles: read own or linked"
  on public.profiles for select to authenticated
  using (id = (select auth.uid()) or private.is_linked_with(id));

create policy "profiles: update own"
  on public.profiles for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- personal_values, habits, checkins: owner has full access, coach can read.
-- ---------------------------------------------------------------------------
create policy "personal_values: owner all"
  on public.personal_values for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy "personal_values: coach read"
  on public.personal_values for select to authenticated
  using (private.can_view_progress_of(user_id));

create policy "habits: owner all"
  on public.habits for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy "habits: coach read"
  on public.habits for select to authenticated
  using (private.can_view_progress_of(user_id));

create policy "checkins: owner all"
  on public.checkins for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy "checkins: coach read"
  on public.checkins for select to authenticated
  using (private.can_view_progress_of(user_id));

-- ---------------------------------------------------------------------------
-- coach_links
-- ---------------------------------------------------------------------------
create policy "coach_links: client or coach read"
  on public.coach_links for select to authenticated
  using (client_id = (select auth.uid()) or coach_id = (select auth.uid()));

create policy "coach_links: client or coach update"
  on public.coach_links for update to authenticated
  using (client_id = (select auth.uid()) or coach_id = (select auth.uid()))
  with check (client_id = (select auth.uid()) or coach_id = (select auth.uid()));

-- RLS can't limit columns, so a trigger limits what a signed-in user may change.
-- The service role (Edge Functions) is not restricted.
create function public.guard_coach_link_update()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  is_client boolean := old.client_id = (select auth.uid());
  allowed text[];
begin
  if current_user <> 'authenticated' then
    return new;
  end if;

  if is_client then
    allowed := array['coach_name', 'can_view_progress', 'receives_lapse_alerts', 'lapse_threshold_days', 'status', 'revoked_at'];
  else
    allowed := array['status', 'revoked_at'];
  end if;

  if (to_jsonb(new) - allowed) is distinct from (to_jsonb(old) - allowed) then
    raise exception 'coach_links: you can only change %', array_to_string(allowed, ', ')
      using errcode = '42501';
  end if;

  if new.status is distinct from old.status then
    if old.status = 'revoked' or new.status <> 'revoked' then
      raise exception 'coach_links: a link can only be revoked here (% -> %)', old.status, new.status
        using errcode = '42501';
    end if;
    new.revoked_at := now();
  elsif new.revoked_at is distinct from old.revoked_at then
    raise exception 'coach_links: revoked_at is set by revoking' using errcode = '42501';
  end if;

  return new;
end;
$$;

create trigger coach_links_guard before update on public.coach_links
  for each row execute function public.guard_coach_link_update();
