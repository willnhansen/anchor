-- Per-habit coach visibility.
--
-- habits.shared_with_coach: when false, a coach who can view progress sees neither the habit
-- nor its check-ins. The owner always sees everything. coached_clients().last_check_in still
-- counts hidden habits, since a lapse alert is about any activity, and it returns only a date.

alter table public.habits
  add column shared_with_coach boolean not null default true;

drop policy "habits: coach read" on public.habits;
create policy "habits: coach read"
  on public.habits for select to authenticated
  using (shared_with_coach and private.can_view_progress_of(user_id));

drop policy "checkins: coach read" on public.checkins;
create policy "checkins: coach read"
  on public.checkins for select to authenticated
  using (
    private.can_view_progress_of(user_id)
    and exists (
      select 1 from public.habits h
       where h.id = checkins.habit_id and h.shared_with_coach
    )
  );
