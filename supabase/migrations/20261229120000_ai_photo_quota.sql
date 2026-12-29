-- Daily per-user limit for meal photo recognition (each photo costs money).
-- The table is reachable only through the function below.

create table if not exists public.ai_photo_usage (
  user_id uuid not null references auth.users (id) on delete cascade,
  day date not null default ((now() at time zone 'utc')::date),
  used integer not null default 0,
  primary key (user_id, day)
);

alter table public.ai_photo_usage enable row level security;
revoke all on public.ai_photo_usage from anon, authenticated;

-- Counts one photo for the caller. Returns false once today's limit is reached.
create or replace function public.consume_ai_photo_quota()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  daily_limit constant integer := 30;
  uid uuid := auth.uid();
begin
  if uid is null then
    return false;
  end if;

  insert into public.ai_photo_usage as u (user_id, used)
  values (uid, 1)
  on conflict (user_id, day) do update
    set used = u.used + 1
    where u.used < daily_limit;

  return found;
end;
$$;

revoke all on function public.consume_ai_photo_quota() from public, anon;
grant execute on function public.consume_ai_photo_quota() to authenticated;
