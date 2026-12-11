-- A habit hidden from coaches: the coach can't read it or its check-ins; the owner still can.
-- Run with: supabase test db
begin;
select * from no_plan();

create schema tests;
grant usage on schema tests to authenticated;
create function tests.as_user(uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  select set_config('role', 'authenticated', true);
$$;
grant execute on all functions in schema tests to authenticated;

insert into auth.users (id, email, aud, role) values
  ('a0000000-0000-0000-0000-000000000001', 'alice@example.com', 'authenticated', 'authenticated'),
  ('c0000000-0000-0000-0000-000000000003', 'carol@example.com', 'authenticated', 'authenticated');

insert into public.habits (id, user_id, name, shared_with_coach) values
  ('a2000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', 'Run', true),
  ('a2000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000001', 'Therapy homework', false);

insert into public.checkins (habit_id, user_id, day) values
  ('a2000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', '2026-12-09'),
  ('a2000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000001', '2026-12-09');

insert into public.coach_links
  (client_id, coach_id, coach_name, coach_email, invite_code, status, can_view_progress, activated_at) values
  ('a0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000003',
   'Carol', 'carol@example.com', 'AAAA-CCCC', 'active', true, now());

select is((select shared_with_coach from public.habits where id = 'a2000000-0000-0000-0000-000000000001'), true, 'habits are shared by default');

select tests.as_user('c0000000-0000-0000-0000-000000000003');
select is((select array_agg(name order by name) from public.habits where user_id = 'a0000000-0000-0000-0000-000000000001'), array['Run'],
  'the coach sees only the shared habit');
select is((select count(*)::int from public.checkins where user_id = 'a0000000-0000-0000-0000-000000000001'), 1, 'the coach sees only the shared habit''s check-ins');
select is((select count(*)::int from public.checkins where habit_id = 'a2000000-0000-0000-0000-000000000002'), 0,
  'no check-ins of the hidden habit leak');
select is((select last_check_in from public.coached_clients() where client_id = 'a0000000-0000-0000-0000-000000000001'), '2026-12-09'::date,
  'the lapse date still counts all activity');

select tests.as_user('a0000000-0000-0000-0000-000000000001');
select is((select count(*)::int from public.habits where user_id = 'a0000000-0000-0000-0000-000000000001'), 2, 'the owner sees both habits');
select is((select count(*)::int from public.checkins where user_id = 'a0000000-0000-0000-0000-000000000001'), 2, 'the owner sees both habits'' check-ins');
select lives_ok($$update public.habits set shared_with_coach = true where id = 'a2000000-0000-0000-0000-000000000002'$$,
  'the owner can share it again');

select tests.as_user('c0000000-0000-0000-0000-000000000003');
select is((select count(*)::int from public.habits where user_id = 'a0000000-0000-0000-0000-000000000001'), 2, 'once shared, the coach sees it');

select * from finish();
rollback;
