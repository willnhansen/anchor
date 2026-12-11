-- "N times a week" habits and a "why it matters" line per value.
--
-- habits.weekly_target: null = fixed weekdays (scheduled_weekdays); 1–6 = that many days a week,
-- any days (7 would just be daily). personal_values.why: a short reason, shown with the value.
-- Both are covered by the existing row-level policies (owner all, coach read).

alter table public.habits
  add column weekly_target smallint check (weekly_target between 1 and 6);

alter table public.personal_values
  add column why text check (char_length(why) <= 140);
