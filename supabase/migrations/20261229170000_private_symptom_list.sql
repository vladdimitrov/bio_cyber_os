-- Make the symptom list personal. Until now every name a user typed was
-- visible to all signed-in users.
--
-- Rows with user_id null are the shared starter list. A name that somebody
-- has used in a check-in becomes a personal row of each user who used it and
-- leaves the shared list. Check-ins themselves are not changed.

begin;

alter table public.symptom_dictionary
  add column if not exists user_id uuid default auth.uid()
    references auth.users (id) on delete cascade;

-- `add column` with a default fills existing rows; in the SQL editor
-- auth.uid() is null, so they stay shared.

-- Names were unique across all users. Drop that rule, whatever its name is.
do $$
declare r record;
begin
  if exists (
    select 1
    from pg_index i
    join pg_attribute a on a.attrelid = i.indrelid and a.attnum = any (i.indkey)
    where i.indrelid = 'public.symptom_dictionary'::regclass
      and i.indisprimary and a.attname = 'name'
  ) then
    raise exception 'symptom_dictionary uses name as primary key; nothing was changed';
  end if;

  for r in
    select c.relname as index_name, k.conname as constraint_name
    from pg_index i
    join pg_class c on c.oid = i.indexrelid
    left join pg_constraint k on k.conindid = i.indexrelid and k.contype = 'u'
    where i.indrelid = 'public.symptom_dictionary'::regclass
      and i.indisunique and not i.indisprimary
      and c.relname <> 'symptom_dictionary_owner_name_key'
  loop
    if r.constraint_name is not null then
      execute format('alter table public.symptom_dictionary drop constraint %I',
                     r.constraint_name);
    else
      execute format('drop index public.%I', r.index_name);
    end if;
  end loop;
end $$;

create unique index if not exists symptom_dictionary_owner_name_key
  on public.symptom_dictionary (user_id, name) nulls not distinct;

insert into public.symptom_dictionary (name, user_id)
select distinct d.name, l.user_id
from public.symptom_logs l
join auth.users u on u.id = l.user_id
join public.symptom_dictionary d on d.name = l.symptom_type and d.user_id is null
on conflict do nothing;

delete from public.symptom_dictionary shared
where shared.user_id is null
  and exists (
    select 1 from public.symptom_dictionary own
    where own.name = shared.name and own.user_id is not null
  );

drop policy if exists "Allow authenticated users to insert symptoms" on public.symptom_dictionary;
drop policy if exists "Allow authenticated users to read symptoms" on public.symptom_dictionary;
drop policy if exists "symptom_dictionary_select_auth" on public.symptom_dictionary;

drop policy if exists "symptom_dictionary_select_visible" on public.symptom_dictionary;
create policy "symptom_dictionary_select_visible" on public.symptom_dictionary
  for select to authenticated using (user_id = auth.uid() or user_id is null);
drop policy if exists "symptom_dictionary_insert_own" on public.symptom_dictionary;
create policy "symptom_dictionary_insert_own" on public.symptom_dictionary
  for insert to authenticated with check (user_id = auth.uid());

commit;

select p.policyname, p.cmd,
       (select count(*) from public.symptom_dictionary where user_id is null) as shared_names,
       (select count(*) from public.symptom_dictionary where user_id is not null) as personal_names
from pg_policies p
where p.schemaname = 'public' and p.tablename = 'symptom_dictionary'
order by p.policyname;
