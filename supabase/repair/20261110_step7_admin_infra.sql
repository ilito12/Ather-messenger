-- ═══════════════════════════════════════════════════════════════════════════
--  Step 7: admin dashboard infrastructure
--    * admin_jobs            — jobs requested from the app (backup, ...)
--    * bot_heartbeat         — liveness / resources of the home-server bot
--    * admin_activity_series — N-day message/user activity for fl_chart
--    * request_admin_job     — app entrypoint (admin only)
--    * claim_admin_jobs      — atomic claim used by the bot (service role)
-- ═══════════════════════════════════════════════════════════════════════════

create table if not exists public.admin_jobs (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('backup', 'vacuum', 'smoke')),
  payload jsonb not null default '{}'::jsonb,
  status text not null default 'pending'
    check (status in ('pending', 'running', 'done', 'error')),
  requested_by uuid references auth.users (id) on delete set null,
  result jsonb,
  error text,
  created_at timestamptz not null default now(),
  started_at timestamptz,
  finished_at timestamptz
);

create index if not exists admin_jobs_pending_idx
  on public.admin_jobs (created_at)
  where status = 'pending';

create index if not exists admin_jobs_created_idx
  on public.admin_jobs (created_at desc);

alter table public.admin_jobs enable row level security;

drop policy if exists "admins read admin_jobs" on public.admin_jobs;
create policy "admins read admin_jobs" on public.admin_jobs
  for select to authenticated
  using (public.is_admin());

-- No insert/update policy: jobs are created through request_admin_job() and
-- mutated by the bot (service role) only.

create table if not exists public.bot_heartbeat (
  id smallint primary key default 1 check (id = 1),
  host text,
  version text,
  cpu_percent numeric(5, 2),
  ram_percent numeric(5, 2),
  ram_used_mb bigint,
  ram_total_mb bigint,
  disk_percent numeric(5, 2),
  disk_used_gb numeric(10, 2),
  disk_total_gb numeric(10, 2),
  uptime_seconds bigint,
  last_seen timestamptz not null default now()
);

alter table public.bot_heartbeat enable row level security;

drop policy if exists "admins read bot_heartbeat" on public.bot_heartbeat;
create policy "admins read bot_heartbeat" on public.bot_heartbeat
  for select to authenticated
  using (public.is_admin());

insert into public.bot_heartbeat (id, host, version)
values (1, 'unknown', 'pending')
on conflict (id) do nothing;

-- ─────────────────────────────────────────────────────────────────────────────
--  Activity series: one row per day for the last p_days days.
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function public.admin_activity_series(p_days int default 7)
returns table (day date, messages bigint, users bigint)
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_days int := greatest(1, least(coalesce(p_days, 7), 90));
begin
  if auth.uid() is not null and not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  return query
    with span as (
      select generate_series(
        current_date - (v_days - 1),
        current_date,
        interval '1 day'
      )::date as day
    )
    select
      s.day,
      coalesce(m.cnt, 0)::bigint as messages,
      coalesce(u.cnt, 0)::bigint as users
    from span s
    left join (
      select created_at::date as day, count(*) as cnt
      from public.messages
      where created_at >= current_date - (v_days - 1)
      group by 1
    ) m on m.day = s.day
    left join (
      select created_at::date as day, count(*) as cnt
      from public.profiles
      where created_at >= current_date - (v_days - 1)
      group by 1
    ) u on u.day = s.day
    order by s.day;
end;
$$;

revoke all on function public.admin_activity_series(int) from public;
grant execute on function public.admin_activity_series(int)
  to authenticated, service_role;

-- ─────────────────────────────────────────────────────────────────────────────
--  Job creation: admins only, kind whitelist.
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function public.request_admin_job(
  p_kind text,
  p_payload jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_id uuid;
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if coalesce(p_kind, '') not in ('backup', 'vacuum', 'smoke') then
    raise exception 'unsupported_job' using errcode = '22023';
  end if;

  insert into public.admin_jobs (kind, payload, requested_by)
  values (p_kind, coalesce(p_payload, '{}'::jsonb), auth.uid())
  returning id into v_id;

  return jsonb_build_object('ok', true, 'job_id', v_id);
end;
$$;

revoke all on function public.request_admin_job(text, jsonb) from public;
grant execute on function public.request_admin_job(text, jsonb)
  to authenticated, service_role;

-- ─────────────────────────────────────────────────────────────────────────────
--  Atomic claim for the bot. SKIP LOCKED keeps multiple workers safe.
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function public.claim_admin_jobs(p_limit int default 3)
returns setof public.admin_jobs
language sql
security definer
set search_path = public, pg_temp
as $$
  update public.admin_jobs j
     set status = 'running',
         started_at = now()
   where j.id in (
     select id
       from public.admin_jobs
      where status = 'pending'
      order by created_at
      for update skip locked
      limit greatest(1, least(coalesce(p_limit, 3), 10))
   )
  returning j.*;
$$;

revoke all on function public.claim_admin_jobs(int) from public, anon, authenticated;
grant execute on function public.claim_admin_jobs(int) to service_role;

notify pgrst, 'reload schema';
