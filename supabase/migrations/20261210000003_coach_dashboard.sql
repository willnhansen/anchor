-- Coach dashboard (#20) and the "last seen" heartbeat (#17).
--
-- heartbeat(): the app calls this when it syncs. The server sets last_seen_at
-- itself (a client can't backdate or postdate it through this call), and the time
-- zone is only stored if Postgres recognises it, so the lapse job can always use it.
--
-- coached_clients(): one row per active link where the caller is the coach. A
-- lapse alert needs to know when the client last checked in, even when the client
-- hides their progress, so this returns just that date (never the habits) when
-- alerts are on. With both progress and alerts off, the coach sees only the name.

create function public.heartbeat(tz text default null)
returns void
language sql
volatile
security invoker
set search_path = ''
as $$
  update public.profiles
     set last_seen_at = now(),
         time_zone = coalesce(
           (select name from pg_catalog.pg_timezone_names where name = tz limit 1),
           time_zone)
   where id = (select auth.uid());
$$;

create function public.coached_clients()
returns table (
  link_id               uuid,
  client_id             uuid,
  display_name          text,
  time_zone             text,
  can_view_progress     boolean,
  receives_lapse_alerts boolean,
  lapse_threshold_days  int,
  activated_at          timestamptz,
  last_seen_at          timestamptz,
  last_check_in         date
)
language sql
stable
-- Definer so an alerts-only coach can get the last check-in date without RLS
-- letting them read the check-ins themselves. The where clause is the access check.
security definer
set search_path = ''
as $$
  select
    l.id,
    l.client_id,
    p.display_name,
    p.time_zone,
    l.can_view_progress,
    l.receives_lapse_alerts,
    l.lapse_threshold_days,
    l.activated_at,
    case when l.can_view_progress or l.receives_lapse_alerts then p.last_seen_at end,
    case when l.can_view_progress or l.receives_lapse_alerts then (
      select max(c.day) from public.checkins c
       where c.user_id = l.client_id and c.completed
    ) end
  from public.coach_links l
  join public.profiles p on p.id = l.client_id
  where l.coach_id = (select auth.uid())
    and l.status = 'active'
  order by p.display_name nulls last, l.activated_at;
$$;

revoke all on function public.heartbeat(text) from public, anon;
revoke all on function public.coached_clients() from public, anon;
grant execute on function public.heartbeat(text) to authenticated;
grant execute on function public.coached_clients() to authenticated;
