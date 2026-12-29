-- Mood and sleep as real columns, so they can be charted and compared.
-- Adds columns only; existing check-ins and their notes stay as they are.

alter table public.symptom_logs
  add column if not exists mood smallint
    check (mood between 1 and 4),
  add column if not exists sleep_hours numeric(4, 2)
    check (sleep_hours >= 0 and sleep_hours <= 24);
