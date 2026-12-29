-- 1. A daily limit for all users together, next to the limit per user.
-- 2. A mark for library foods whose nutrition values are an AI estimate.
--
-- To change a limit, edit the two numbers below and run this file again.
-- Days are counted in UTC.

begin;

create table if not exists public.ai_photo_total (
  day date primary key default ((now() at time zone 'utc')::date),
  used integer not null default 0
);

alter table public.ai_photo_total enable row level security;
revoke all on public.ai_photo_total from anon, authenticated;

-- Counts one photo for the caller.
-- Returns 'ok', 'daily_limit' (this user) or 'total_limit' (everybody).
create or replace function public.consume_ai_photo()
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  user_limit constant integer := 30;
  total_limit constant integer := 100;
  uid uuid := auth.uid();
begin
  if uid is null then
    return 'daily_limit';
  end if;

  insert into public.ai_photo_usage as u (user_id, used)
  values (uid, 1)
  on conflict (user_id, day) do update
    set used = u.used + 1
    where u.used < user_limit;
  if not found then
    return 'daily_limit';
  end if;

  insert into public.ai_photo_total as t (used)
  values (1)
  on conflict (day) do update
    set used = t.used + 1
    where t.used < total_limit;
  if not found then
    -- Nothing was sent, so give the photo back to the user.
    update public.ai_photo_usage as u
      set used = u.used - 1
      where u.user_id = uid and u.day = (now() at time zone 'utc')::date;
    return 'total_limit';
  end if;

  return 'ok';
end;
$$;

revoke all on function public.consume_ai_photo() from public, anon;
grant execute on function public.consume_ai_photo() to authenticated;

-- The first version of analyze-meal calls this one. It now follows both limits.
create or replace function public.consume_ai_photo_quota()
returns boolean
language sql
security definer
set search_path = ''
as $$ select public.consume_ai_photo() = 'ok' $$;

revoke all on function public.consume_ai_photo_quota() from public, anon;
grant execute on function public.consume_ai_photo_quota() to authenticated;

alter table public.ingredients
  add column if not exists is_estimated boolean not null default false;

commit;
