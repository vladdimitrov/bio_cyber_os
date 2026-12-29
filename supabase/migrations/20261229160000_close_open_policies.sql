-- Close Row Level Security policies that let any signed-in user reach other
-- people's data, and let users edit and delete their own check-ins.
--
-- Policies are combined with OR, so one policy with `true` cancels the
-- owner-only policies next to it. No rows are changed or deleted.

begin;

-- Food, supplement and medicine diary: any user could read and delete it.
drop policy if exists "Allow public select on logs" on public.daily_logs;
drop policy if exists "Allow public insert on logs" on public.daily_logs;
drop policy if exists "Allow public delete on logs" on public.daily_logs;

-- Personal targets: any user could read and overwrite them.
drop policy if exists "Allow public access to targets" on public.user_targets;
drop policy if exists "Allow public select" on public.user_targets;
drop policy if exists "Allow public insert" on public.user_targets;
drop policy if exists "Allow public update" on public.user_targets;
drop policy if exists "Allow public update to targets" on public.user_targets;

-- Libraries: own rows plus shared rows (user_id is null) stay readable.
drop policy if exists "Users can delete their own ingredients" on public.ingredients;
drop policy if exists "Users can insert ingredients" on public.ingredients;
drop policy if exists "Public Select Supps" on public.supplements;

-- Tables the app no longer uses.
drop policy if exists "Public Insert Supp Logs" on public.supplement_logs;
drop policy if exists "Allow public insert to food_items" on public.food_items;
drop policy if exists "Foods are viewable by everyone" on public.food_items;
-- Its ALL rule also allowed deleting and taking over shared rows.
drop policy if exists "food_items_all_policy" on public.food_items;
drop policy if exists "food_items_select_shared" on public.food_items;
create policy "food_items_select_shared" on public.food_items
  for select to authenticated using (user_id is null);

-- Check-ins had no update or delete policy, so the app's edit and delete
-- changed nothing in the database.
drop policy if exists "symptom_logs_update_own" on public.symptom_logs;
create policy "symptom_logs_update_own" on public.symptom_logs
  for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists "symptom_logs_delete_own" on public.symptom_logs;
create policy "symptom_logs_delete_own" on public.symptom_logs
  for delete to authenticated using (user_id = auth.uid());

commit;

-- Shows the policies that are still always true. Expected: only diet_tags and
-- symptom_dictionary, which hold shared lists.
select tablename, policyname, cmd
from pg_policies
where schemaname = 'public' and (qual = 'true' or with_check = 'true')
order by tablename, policyname;
