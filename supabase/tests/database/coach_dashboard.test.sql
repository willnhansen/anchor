-- heartbeat() and coached_clients(). Run with: supabase test db
--
-- Cast:
--   alice  client of carol: progress shared, alerts on
--   bob    client of carol: progress hidden, alerts on (alerts only)
--   fay    client of carol: progress hidden, alerts off
--   gus    client of dave (not carol)
--   carol  coach of alice, bob, fay; also has a revoked link from gus
--   dave   coach of gus
begin;
select * from no_plan();

create schema tests;
grant usage on schema tests to anon, authenticated;

create function tests.as_user(uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  select set_config('role', 'authenticated', true);
$$;

create function tests.as_anon() returns void language sql as $$
  select set_config('request.jwt.claims', '{"role":"anon"}', true);
  select set_config('role', 'anon', true);
$$;

create function tests.as_postgres() returns void language sql as $$
  select set_config('request.jwt.claims', '', true);
  select set_config('role', 'postgres', true);
$$;

grant execute on all functions in schema tests to anon, authenticated;

insert into auth.users (id, email, raw_user_meta_data, aud, role) values
  ('a0000000-0000-0000-0000-000000000001', 'alice@example.com', '{"full_name":"Alice"}', 'authenticated', 'authenticated'),
  ('b0000000-0000-0000-0000-000000000002', 'bob@example.com',   '{"full_name":"Bob"}',   'authenticated', 'authenticated'),
  ('c0000000-0000-0000-0000-000000000003', 'carol@example.com', '{"full_name":"Carol"}', 'authenticated', 'authenticated'),
  ('d0000000-0000-0000-0000-000000000004', 'dave@example.com',  '{"full_name":"Dave"}',  'authenticated', 'authenticated'),
  ('f0000000-0000-0000-0000-000000000006', 'fay@example.com',   '{"full_name":"Fay"}',   'authenticated', 'authenticated'),
  ('90000000-0000-0000-0000-000000000007', 'gus@example.com',   '{"full_name":"Gus"}',   'authenticated', 'authenticated');

update public.profiles set last_seen_at = '2026-12-08 12:00+00', time_zone = 'America/Los_Angeles';

insert into public.habits (id, user_id, name) values
  ('a2000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', 'Run'),
  ('b2000000-0000-0000-0000-000000000002', 'b0000000-0000-0000-0000-000000000002', 'Read'),
  ('f2000000-0000-0000-0000-000000000006', 'f0000000-0000-0000-0000-000000000006', 'Sleep'),
  ('92000000-0000-0000-0000-000000000007', '90000000-0000-0000-0000-000000000007', 'Walk');

insert into public.checkins (id, habit_id, user_id, day, completed, updated_at) values
  -- alice: last completed day is the 7th; the 9th was un-ticked and must not count.
  ('a3000000-0000-0000-0000-000000000001', 'a2000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', '2026-12-06', true,  now()),
  ('a3000000-0000-0000-0000-000000000002', 'a2000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', '2026-12-07', true,  now()),
  ('a3000000-0000-0000-0000-000000000003', 'a2000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', '2026-12-09', false, now()),
  ('b3000000-0000-0000-0000-000000000002', 'b2000000-0000-0000-0000-000000000002', 'b0000000-0000-0000-0000-000000000002', '2026-12-05', true,  now()),
  ('f3000000-0000-0000-0000-000000000006', 'f2000000-0000-0000-0000-000000000006', 'f0000000-0000-0000-0000-000000000006', '2026-12-09', true,  now()),
  ('93000000-0000-0000-0000-000000000007', '92000000-0000-0000-0000-000000000007', '90000000-0000-0000-0000-000000000007', '2026-12-09', true,  now());

insert into public.coach_links
  (id, client_id, coach_id, coach_name, coach_email, invite_code, status,
   can_view_progress, receives_lapse_alerts, lapse_threshold_days, activated_at, revoked_at) values
  ('ac000000-0000-0000-0000-00000000000c', 'a0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000003',
     'Carol', 'carol@example.com', 'AAAA-CCCC', 'active', true,  true,  2, now(), null),
  ('bc000000-0000-0000-0000-00000000000c', 'b0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-000000000003',
     'Carol', 'carol@example.com', 'BBBB-CCCC', 'active', false, true,  3, now(), null),
  ('fc000000-0000-0000-0000-00000000000c', 'f0000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-000000000003',
     'Carol', 'carol@example.com', 'FFFF-CCCC', 'active', false, false, 3, now(), null),
  ('9d000000-0000-0000-0000-00000000000d', '90000000-0000-0000-0000-000000000007', 'd0000000-0000-0000-0000-000000000004',
     'Dave', 'dave@example.com', 'GGGG-DDDD', 'active', true,  true,  3, now(), null),
  ('9c000000-0000-0000-0000-00000000000c', '90000000-0000-0000-0000-000000000007', 'c0000000-0000-0000-0000-000000000003',
     'Carol', 'carol@example.com', 'GGGG-CCCC', 'revoked', true, true, 3, now() - interval '2 days', now() - interval '1 day');

-- ---------------------------------------------------------------------------
-- anon can call neither
-- ---------------------------------------------------------------------------
select tests.as_anon();
select throws_ok('select public.heartbeat(''UTC'')',      '42501', null, 'anon cannot call heartbeat');
select throws_ok('select * from public.coached_clients()', '42501', null, 'anon cannot call coached_clients');

-- ---------------------------------------------------------------------------
-- heartbeat
-- ---------------------------------------------------------------------------
select tests.as_user('a0000000-0000-0000-0000-000000000001');
select public.heartbeat('Europe/Berlin');
select tests.as_postgres();
select ok((select last_seen_at > now() - interval '1 minute' from public.profiles
            where id = 'a0000000-0000-0000-0000-000000000001'),
  'heartbeat stamps last_seen_at with the server clock');
select is((select time_zone from public.profiles where id = 'a0000000-0000-0000-0000-000000000001'),
  'Europe/Berlin', 'heartbeat stores a valid time zone');
select is((select last_seen_at from public.profiles where id = 'b0000000-0000-0000-0000-000000000002'),
  '2026-12-08 12:00+00'::timestamptz, 'heartbeat only touches the caller''s own profile');

select tests.as_user('a0000000-0000-0000-0000-000000000001');
select public.heartbeat('Mars/Olympus_Mons');
select public.heartbeat(null);
select tests.as_postgres();
select is((select time_zone from public.profiles where id = 'a0000000-0000-0000-0000-000000000001'),
  'Europe/Berlin', 'an unknown or missing time zone keeps the old one');

-- ---------------------------------------------------------------------------
-- coached_clients: carol's view
-- ---------------------------------------------------------------------------
select tests.as_user('c0000000-0000-0000-0000-000000000003');

select is(
  (select array_agg(display_name order by display_name) from public.coached_clients()),
  array['Alice', 'Bob', 'Fay'], 'carol sees her active clients, not the revoked link or dave''s client');

select is((select last_check_in from public.coached_clients() where display_name = 'Alice'),
  '2026-12-07'::date, 'last check-in is the latest completed day (un-ticked days don''t count)');
select is((select lapse_threshold_days from public.coached_clients() where display_name = 'Alice'),
  2, 'threshold comes from the link');
select is((select time_zone from public.coached_clients() where display_name = 'Alice'),
  'Europe/Berlin', 'client''s time zone is returned so the coach can work out their "today"');

select is((select last_check_in from public.coached_clients() where display_name = 'Bob'),
  '2026-12-05'::date, 'alerts-only client: coach still gets the last check-in date');
select is((select count(*)::int from public.habits where user_id = 'b0000000-0000-0000-0000-000000000002'),
  0, 'alerts-only client: but still can''t read the habits');

select ok((select last_check_in is null and last_seen_at is null
             from public.coached_clients() where display_name = 'Fay'),
  'progress and alerts both off: no activity data at all');

select tests.as_user('d0000000-0000-0000-0000-000000000004');
select is((select array_agg(display_name) from public.coached_clients()),
  array['Gus'], 'dave sees only his own client');

select tests.as_user('a0000000-0000-0000-0000-000000000001');
select is((select count(*)::int from public.coached_clients()),
  0, 'a client sees no rows (they coach nobody)');

-- Revoking takes effect immediately.
select tests.as_user('a0000000-0000-0000-0000-000000000001');
update public.coach_links set status = 'revoked' where id = 'ac000000-0000-0000-0000-00000000000c';
select tests.as_user('c0000000-0000-0000-0000-000000000003');
select is(
  (select array_agg(display_name order by display_name) from public.coached_clients()),
  array['Bob', 'Fay'], 'after alice revokes, she drops off carol''s list');

select * from finish();
rollback;
