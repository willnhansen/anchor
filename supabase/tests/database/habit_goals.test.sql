-- Constraints on habits.weekly_target and personal_values.why. Run with: supabase test db
begin;
select * from no_plan();

insert into auth.users (id, email, aud, role) values
  ('a0000000-0000-0000-0000-000000000001', 'alice@example.com', 'authenticated', 'authenticated');
insert into public.personal_values (id, user_id, label, why) values
  ('a1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', 'Health',
   'So I can keep up with my kids');

select lives_ok($$insert into public.habits (id, user_id, name, weekly_target)
  values ('a2000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', 'Gym', 3)$$,
  '3 times a week is allowed');
select lives_ok($$insert into public.habits (id, user_id, name)
  values ('a2000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000001', 'Read')$$,
  'no target (fixed weekdays) is allowed');
select throws_ok($$insert into public.habits (user_id, name, weekly_target)
  values ('a0000000-0000-0000-0000-000000000001', 'Zero', 0)$$, '23514', null, 'a target of 0 is rejected');
select throws_ok($$insert into public.habits (user_id, name, weekly_target)
  values ('a0000000-0000-0000-0000-000000000001', 'Seven', 7)$$, '23514', null,
  'a target of 7 is rejected (that is daily)');
select throws_ok($$update public.personal_values set why = repeat('x', 141)
  where id = 'a1000000-0000-0000-0000-000000000001'$$, '23514', null, 'why is at most 140 characters');
select is((select why from public.personal_values where id = 'a1000000-0000-0000-0000-000000000001'),
  'So I can keep up with my kids', 'why is stored');

select * from finish();
rollback;
