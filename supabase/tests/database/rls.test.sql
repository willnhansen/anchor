-- Row-Level Security and data-integrity tests. Run with: supabase test db
--
-- Cast:
--   alice  client; coaches: carol (active, can view), dave (pending), eve (revoked)
--   bob    client; coach: carol (active, can NOT view progress)
--   carol  coach
--   dave   invited, never accepted (coach_id still null)
--   eve    coach whose link alice revoked
begin;
select * from no_plan();

-- ---------------------------------------------------------------------------
-- Helpers: switch the current request to a signed-in user / anon / postgres.
-- ---------------------------------------------------------------------------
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

grant execute on all functions in schema tests to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Fixtures (as postgres, bypassing RLS).
-- ---------------------------------------------------------------------------
insert into auth.users (id, email, raw_user_meta_data, aud, role) values
  ('a0000000-0000-0000-0000-000000000001', 'alice@example.com', '{"full_name":"Alice"}', 'authenticated', 'authenticated'),
  ('b0000000-0000-0000-0000-000000000002', 'bob@example.com',   '{"full_name":"Bob"}',   'authenticated', 'authenticated'),
  ('c0000000-0000-0000-0000-000000000003', 'carol@example.com', '{"name":"Carol"}',      'authenticated', 'authenticated'),
  ('d0000000-0000-0000-0000-000000000004', 'dave@example.com',  '{}',                    'authenticated', 'authenticated'),
  ('e0000000-0000-0000-0000-000000000005', 'eve@example.com',   '{}',                    'authenticated', 'authenticated');

insert into public.personal_values (id, user_id, label) values
  ('a1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', 'Health'),
  ('b1000000-0000-0000-0000-000000000002', 'b0000000-0000-0000-0000-000000000002', 'Learning');

insert into public.habits (id, user_id, value_id, name) values
  ('a2000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', 'a1000000-0000-0000-0000-000000000001', 'Run'),
  ('b2000000-0000-0000-0000-000000000002', 'b0000000-0000-0000-0000-000000000002', 'b1000000-0000-0000-0000-000000000002', 'Read');

insert into public.checkins (id, habit_id, user_id, day, completed, updated_at) values
  ('a3000000-0000-0000-0000-000000000001', 'a2000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', '2026-12-09', true, '2026-12-09 20:00+00'),
  ('b3000000-0000-0000-0000-000000000002', 'b2000000-0000-0000-0000-000000000002', 'b0000000-0000-0000-0000-000000000002', '2026-12-09', true, '2026-12-09 20:00+00');

insert into public.coach_links
  (id, client_id, coach_id, coach_name, coach_email, invite_code, status, can_view_progress, activated_at, revoked_at) values
  ('ac000000-0000-0000-0000-00000000000c', 'a0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000003',
     'Carol', 'carol@example.com', 'AAAA-CCCC', 'active', true, now(), null),
  ('bc000000-0000-0000-0000-00000000000c', 'b0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-000000000003',
     'Carol', 'carol@example.com', 'BBBB-CCCC', 'active', false, now(), null),
  ('ad000000-0000-0000-0000-00000000000d', 'a0000000-0000-0000-0000-000000000001', null,
     'Dave', 'dave@example.com', 'AAAA-DDDD', 'pending', true, null, null),
  ('ae000000-0000-0000-0000-00000000000e', 'a0000000-0000-0000-0000-000000000001', 'e0000000-0000-0000-0000-000000000005',
     'Eve', 'eve@example.com', 'AAAA-EEEE', 'revoked', true, now() - interval '2 days', now() - interval '1 day');

-- ---------------------------------------------------------------------------
-- Schema-wide guarantees
-- ---------------------------------------------------------------------------
select is(
  (select count(*)::int from pg_tables where schemaname = 'public' and not rowsecurity),
  0, 'every table in public has RLS enabled');

select is(
  (select array_agg(display_name order by display_name) from public.profiles
    where id in ('a0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-000000000002',
                 'c0000000-0000-0000-0000-000000000003', 'd0000000-0000-0000-0000-000000000004',
                 'e0000000-0000-0000-0000-000000000005')),
  array['Alice', 'Bob', 'Carol', null, null]::text[], 'sign-up trigger creates a profile per user, name from metadata');

select ok(
  not exists (select 1 from information_schema.routines
              where routine_schema = 'public' and routine_name in ('can_view_progress_of', 'is_linked_with')),
  'RLS helpers are not exposed as RPCs in public');

-- ---------------------------------------------------------------------------
-- anon: no access to anything
-- ---------------------------------------------------------------------------
select tests.as_anon();
select throws_ok('select * from public.profiles',        '42501', null, 'anon cannot read profiles');
select throws_ok('select * from public.personal_values', '42501', null, 'anon cannot read values');
select throws_ok('select * from public.habits',          '42501', null, 'anon cannot read habits');
select throws_ok('select * from public.checkins',        '42501', null, 'anon cannot read check-ins');
select throws_ok('select * from public.coach_links',     '42501', null, 'anon cannot read coach links');
reset role;

-- ---------------------------------------------------------------------------
-- bob (a client): sees only his own rows, cannot touch alice's
-- ---------------------------------------------------------------------------
select tests.as_user('b0000000-0000-0000-0000-000000000002');

select is((select count(*)::int from public.habits),   1, 'bob sees his own habit');
select is((select count(*)::int from public.checkins), 1, 'bob sees his own check-in');

-- The metric from the spec: zero cross-user reads.
select is((select count(*)::int from public.personal_values where user_id <> auth.uid()), 0, 'bob reads no one else''s values');
select is((select count(*)::int from public.habits          where user_id <> auth.uid()), 0, 'bob reads no one else''s habits');
select is((select count(*)::int from public.checkins        where user_id <> auth.uid()), 0, 'bob reads no one else''s check-ins');
select is((select count(*)::int from public.coach_links where client_id <> auth.uid() and coach_id is distinct from auth.uid()),
          0, 'bob reads no one else''s coach links');
select set_eq('select id from public.profiles',
  $$ values ('b0000000-0000-0000-0000-000000000002'::uuid), ('c0000000-0000-0000-0000-000000000003') $$,
  'bob sees only his own profile and his active coach''s');

select throws_ok(
  $$ insert into public.personal_values (user_id, label) values ('a0000000-0000-0000-0000-000000000001', 'Planted') $$,
  '42501', null, 'bob cannot insert a value as alice');
select throws_ok(
  $$ insert into public.checkins (habit_id, user_id, day) values ('a2000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', '2026-12-10') $$,
  '42501', null, 'bob cannot insert a check-in as alice');
select throws_ok(
  $$ insert into public.checkins (habit_id, day) values ('a2000000-0000-0000-0000-000000000001', '2026-12-10') $$,
  '23503', null, 'bob cannot check off alice''s habit under his own id');
select throws_ok(
  $$ insert into public.habits (name, value_id) values ('Sneaky', 'a1000000-0000-0000-0000-000000000001') $$,
  '23503', null, 'bob cannot attach his habit to alice''s value');
select throws_ok(
  $$ update public.habits set user_id = 'a0000000-0000-0000-0000-000000000001' where id = 'b2000000-0000-0000-0000-000000000002' $$,
  '42501', null, 'bob cannot hand his habit to alice');

select is_empty($$ update public.habits   set name = 'pwned'    where id = 'a2000000-0000-0000-0000-000000000001' returning id $$, 'bob cannot rename alice''s habit');
select is_empty($$ update public.checkins set completed = false where id = 'a3000000-0000-0000-0000-000000000001' returning id $$, 'bob cannot un-check alice''s day');
select is_empty($$ delete from public.habits   where id = 'a2000000-0000-0000-0000-000000000001' returning id $$, 'bob cannot delete alice''s habit');
select is_empty($$ delete from public.personal_values where id = 'a1000000-0000-0000-0000-000000000001' returning id $$, 'bob cannot delete alice''s value');
select is_empty($$ update public.profiles set display_name = 'pwned' where id = 'a0000000-0000-0000-0000-000000000001' returning id $$, 'bob cannot edit alice''s profile');
select is_empty($$ update public.coach_links set coach_name = 'pwned' where id = 'ac000000-0000-0000-0000-00000000000c' returning id $$, 'bob cannot edit alice''s coach link');

select throws_ok(
  $$ insert into public.coach_links (client_id, coach_name, coach_email, invite_code) values (auth.uid(), 'Me', 'me@example.com', 'ZZZZ-ZZZZ') $$,
  '42501', null, 'clients cannot create links directly (Edge Function only)');
select throws_ok(
  $$ delete from public.coach_links where id = 'bc000000-0000-0000-0000-00000000000c' $$,
  '42501', null, 'clients cannot delete links (revoke instead)');
reset role;

-- ---------------------------------------------------------------------------
-- carol (coach): reads alice (can view), not bob (view off); never writes
-- ---------------------------------------------------------------------------
select tests.as_user('c0000000-0000-0000-0000-000000000003');

select is((select count(*)::int from public.habits          where user_id = 'a0000000-0000-0000-0000-000000000001'), 1, 'carol reads alice''s habits');
select is((select count(*)::int from public.personal_values where user_id = 'a0000000-0000-0000-0000-000000000001'), 1, 'carol reads alice''s values');
select is((select count(*)::int from public.checkins        where user_id = 'a0000000-0000-0000-0000-000000000001'), 1, 'carol reads alice''s check-ins');
select is((select count(*)::int from public.habits   where user_id = 'b0000000-0000-0000-0000-000000000002'), 0, 'carol cannot read bob''s habits (view permission off)');
select is((select count(*)::int from public.checkins where user_id = 'b0000000-0000-0000-0000-000000000002'), 0, 'carol cannot read bob''s check-ins (view permission off)');

select throws_ok(
  $$ insert into public.checkins (habit_id, user_id, day) values ('a2000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', '2026-12-10') $$,
  '42501', null, 'carol cannot check off a habit for alice');
select is_empty($$ update public.checkins set completed = false where id = 'a3000000-0000-0000-0000-000000000001' returning id $$, 'carol cannot edit alice''s check-in');
select is_empty($$ update public.habits set name = 'Coach says' where id = 'a2000000-0000-0000-0000-000000000001' returning id $$, 'carol cannot edit alice''s habit');
select is_empty($$ delete from public.habits where id = 'a2000000-0000-0000-0000-000000000001' returning id $$, 'carol cannot delete alice''s habit');

select throws_ok(
  $$ update public.coach_links set can_view_progress = true where id = 'bc000000-0000-0000-0000-00000000000c' $$,
  '42501', null, 'carol cannot grant herself view permission');
select throws_ok(
  $$ update public.coach_links set lapse_threshold_days = 1 where id = 'ac000000-0000-0000-0000-00000000000c' $$,
  '42501', null, 'carol cannot change alice''s alert threshold');
reset role;

-- ---------------------------------------------------------------------------
-- dave (pending, never accepted) and eve (revoked): see nothing of alice
-- ---------------------------------------------------------------------------
select tests.as_user('d0000000-0000-0000-0000-000000000004');
select is((select count(*)::int from public.habits),      0, 'pending coach sees no habits');
select is((select count(*)::int from public.coach_links), 0, 'pending invitee cannot see the invite row (or its code)');
reset role;

select tests.as_user('e0000000-0000-0000-0000-000000000005');
select is((select count(*)::int from public.habits),   0, 'revoked coach sees no habits');
select is((select count(*)::int from public.checkins), 0, 'revoked coach sees no check-ins');
select set_eq('select id from public.profiles', $$ values ('e0000000-0000-0000-0000-000000000005'::uuid) $$,
  'revoked coach no longer sees alice''s profile');
reset role;

-- ---------------------------------------------------------------------------
-- alice (client): manages her links within the rules
-- ---------------------------------------------------------------------------
select tests.as_user('a0000000-0000-0000-0000-000000000001');

select throws_ok(
  $$ update public.coach_links set status = 'active' where id = 'ad000000-0000-0000-0000-00000000000d' $$,
  '42501', null, 'alice cannot activate a pending link herself');
select throws_ok(
  $$ update public.coach_links set coach_id = 'b0000000-0000-0000-0000-000000000002' where id = 'ac000000-0000-0000-0000-00000000000c' $$,
  '42501', null, 'alice cannot repoint a link at another user');
select throws_ok(
  $$ update public.coach_links set status = 'active' where id = 'ae000000-0000-0000-0000-00000000000e' $$,
  '42501', null, 'a revoked link stays revoked');
select lives_ok(
  $$ update public.coach_links set lapse_threshold_days = 5, receives_lapse_alerts = false where id = 'ac000000-0000-0000-0000-00000000000c' $$,
  'alice can tune carol''s alert settings');
select lives_ok(
  $$ update public.coach_links set status = 'revoked' where id = 'ac000000-0000-0000-0000-00000000000c' $$,
  'alice can revoke carol');
select isnt((select revoked_at from public.coach_links where id = 'ac000000-0000-0000-0000-00000000000c'), null,
  'revoking stamps revoked_at');
reset role;

select tests.as_user('c0000000-0000-0000-0000-000000000003');
select is((select count(*)::int from public.habits where user_id = 'a0000000-0000-0000-0000-000000000001'), 0,
  'carol loses access the moment alice revokes');
reset role;

-- ---------------------------------------------------------------------------
-- Sync semantics (as alice)
-- ---------------------------------------------------------------------------
select tests.as_user('a0000000-0000-0000-0000-000000000001');

update public.checkins set completed = false, updated_at = '2026-12-09 19:00+00'
  where id = 'a3000000-0000-0000-0000-000000000001';
select is((select completed from public.checkins where id = 'a3000000-0000-0000-0000-000000000001'), true,
  'a stale offline edit (older updated_at) does not overwrite a newer one');

insert into public.checkins (habit_id, day, completed, updated_at)
  values ('a2000000-0000-0000-0000-000000000001', '2026-12-09', false, '2026-12-09 21:00+00')
  on conflict (habit_id, day) do update set completed = excluded.completed, updated_at = excluded.updated_at;
select is((select completed from public.checkins where id = 'a3000000-0000-0000-0000-000000000001'), false,
  'a newer edit upserted on (habit_id, day) wins');

select throws_ok(
  $$ insert into public.habits (name, scheduled_weekdays) values ('Bad days', '{0,8}') $$,
  '23514', null, 'weekdays outside 1–7 are rejected');

delete from public.personal_values where id = 'a1000000-0000-0000-0000-000000000001';
select is((select value_id from public.habits where id = 'a2000000-0000-0000-0000-000000000001'), null,
  'deleting a value keeps its habits, un-linked');
select is((select user_id from public.habits where id = 'a2000000-0000-0000-0000-000000000001'),
  'a0000000-0000-0000-0000-000000000001'::uuid, '…and keeps the habit''s owner');
reset role;

select * from finish();
rollback;
