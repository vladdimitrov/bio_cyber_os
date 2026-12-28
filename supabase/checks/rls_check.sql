-- Row Level Security audit. Read-only: changes nothing.
-- Run in Supabase -> SQL Editor. One row per table/view in `public`.
--
-- DANGER  = anyone with the public key may be able to reach the data
-- REVIEW  = a policy exists; read its condition in `policies`
--           (personal tables should compare auth.uid() with user_id / id)
-- BLOCKED = RLS on but no policies, so the app gets no rows

with rel as (
  select c.oid, c.relname, c.relkind, c.relrowsecurity, c.reloptions
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind in ('r', 'p', 'v', 'm')
),
pol as (
  select tablename,
         count(*) as n,
         bool_or(
           permissive = 'PERMISSIVE'
           and (coalesce(qual, '') = 'true' or coalesce(with_check, '') = 'true')
         ) as always_true,
         string_agg(
           format('%s [%s] to %s using (%s) check (%s)',
                  policyname, cmd, array_to_string(roles, ','),
                  coalesce(qual, '-'), coalesce(with_check, '-')),
           E'\n' order by policyname) as policies
  from pg_policies
  where schemaname = 'public'
  group by tablename
)
select
  case
    when not (has_table_privilege('anon', rel.oid, 'select,insert,update,delete')
           or has_table_privilege('authenticated', rel.oid, 'select,insert,update,delete'))
      then 'OK: no API access'
    when rel.relkind = 'm' then 'DANGER: materialized view, RLS cannot apply'
    when rel.relkind = 'v'
         and not coalesce(rel.reloptions && array['security_invoker=true', 'security_invoker=on'], false)
      then 'DANGER: view bypasses RLS (no security_invoker)'
    when rel.relkind = 'v' then 'REVIEW: view'
    when not rel.relrowsecurity then 'DANGER: RLS is off'
    when pol.n is null then 'BLOCKED: no policies'
    when pol.always_true then 'DANGER for personal data: a policy is always true'
    else 'REVIEW'
  end as status,
  rel.relname as table_name,
  rel.relrowsecurity as rls_enabled,
  coalesce(pol.n, 0) as policy_count,
  pol.policies
from rel
left join pol on pol.tablename = rel.relname
order by status, table_name;
