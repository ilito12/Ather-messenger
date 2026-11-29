-- ═══════════════════════════════════════════════════════════════════════════
--  Ather Messenger — Step 2b: RPC hardening (run in Supabase SQL Editor)
--
--  Why: after 20261110_step2_db_heal.sql the guards were written as
--       "if auth.uid() is not null and not is_admin()", which lets ANON
--       (auth.uid() is null) call admin_metrics, admin_dashboard_stats,
--       admin_activity_series, run_sentinel, admin_force_logout and
--       activate_premium. That is a data leak and, for force_logout /
--       activate_premium, a privilege escalation.
--
--  Fix: allow only (a) real admins (JWT) or (b) service_role / SQL Editor.
--  Idempotent. Safe to run multiple times.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

-- ── 1. Helper: are we in a trusted server context? ────────────────────────
-- service_role  -> PostgREST/Edge Functions with the secret key
-- session_user  -> 'postgres' when run from the SQL Editor
create or replace function public.is_service_context()
returns boolean
language sql
stable
as $$
  select
    coalesce(
      nullif(current_setting('request.jwt.claim.role', true), ''),
      nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role'
    ) = 'service_role'
    or session_user in ('postgres', 'supabase_admin');
$$;

revoke all on function public.is_service_context() from public;
grant execute on function public.is_service_context() to authenticated, service_role;

-- ── 2. admin_metrics ──────────────────────────────────────────────────────
create or replace function public.admin_metrics()
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_users_total     bigint := 0;
  v_users_today     bigint := 0;
  v_chats_total     bigint := 0;
  v_messages_total  bigint := 0;
  v_premium_total   bigint := 0;
  v_users_banned    bigint := 0;
  v_sessions_active bigint := 0;
  v_reports_pending bigint := 0;
  v_flags           jsonb  := '[]'::jsonb;
begin
  if not (public.is_service_context() or public.is_admin()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select count(*) into v_users_total from public.profiles;
  select count(*) into v_users_today
    from public.profiles
   where created_at >= now() - interval '1 day';
  select count(*) into v_sessions_active
    from public.profiles
   where last_seen >= now() - interval '10 minutes';
  select count(*) into v_chats_total from public.chats;
  select count(*) into v_messages_total from public.messages;
  select count(*) into v_premium_total
    from public.user_roles
   where coalesce(is_premium, false) = true;
  select count(*) into v_users_banned
    from public.user_roles
   where coalesce(is_banned, false) = true;
  select count(*) into v_reports_pending
    from public.content_reports
   where status = 'pending';

  select coalesce(
           jsonb_agg(
             jsonb_build_object(
               'key', key,
               'enabled', coalesce(enabled, false),
               'description', coalesce(description, ''),
               'rollout', coalesce(rollout, 100)
             ) order by key
           ),
           '[]'::jsonb
         )
    into v_flags
    from public.feature_flags;

  return jsonb_build_object(
    'users_total', v_users_total,
    'users_today', v_users_today,
    'chats_total', v_chats_total,
    'messages_total', v_messages_total,
    'premium_total', v_premium_total,
    'users_banned', v_users_banned,
    'sessions_active', v_sessions_active,
    'reports_pending', v_reports_pending,
    'feature_flags', v_flags,
    'flags', v_flags,
    'generated_at', now()
  );
end;
$$;

revoke all on function public.admin_metrics() from public, anon;
grant execute on function public.admin_metrics() to authenticated, service_role;

-- ── 3. admin_dashboard_stats ──────────────────────────────────────────────
create or replace function public.admin_dashboard_stats()
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
begin
  if not (public.is_service_context() or public.is_admin()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  return public.admin_metrics();
end;
$$;

revoke all on function public.admin_dashboard_stats() from public, anon;
grant execute on function public.admin_dashboard_stats() to authenticated, service_role;

-- ── 4. run_sentinel ───────────────────────────────────────────────────────
create or replace function public.run_sentinel()
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_expired bigint := 0;
begin
  if not (
    public.is_service_context()
    or public.has_role(array['root', 'admin_1']::text[])
  ) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  delete from public.messages
   where expires_at is not null
     and expires_at < now();

  get diagnostics v_expired = row_count;

  return jsonb_build_object(
    'expired_messages_deleted', v_expired,
    'ran_at', now()
  );
end;
$$;

revoke all on function public.run_sentinel() from public, anon;
grant execute on function public.run_sentinel() to authenticated, service_role;

-- ── 5. admin_force_logout ─────────────────────────────────────────────────
create or replace function public.admin_force_logout(p_user_id uuid)
returns integer
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_count integer := 0;
begin
  if not (public.is_service_context() or public.is_root()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if to_regclass('auth.sessions') is not null then
    delete from auth.sessions where user_id = p_user_id;
    get diagnostics v_count = row_count;
  end if;

  return v_count;
end;
$$;

revoke all on function public.admin_force_logout(uuid) from public, anon;
grant execute on function public.admin_force_logout(uuid)
  to authenticated, service_role;

-- ── 6. activate_premium (manual admin grant) ──────────────────────────────
create or replace function public.activate_premium(
  p_user_id uuid,
  p_plan_id text,
  p_payment_method text default 'manual',
  p_payment_ref text default null
)
returns timestamptz
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_days    integer;
  v_ends    timestamptz;
  v_current timestamptz;
begin
  if not (public.is_service_context() or public.is_admin()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select duration_days
    into v_days
    from public.premium_plans
   where id = p_plan_id;

  if v_days is null then
    raise exception 'plan not found: %', p_plan_id;
  end if;

  select premium_until
    into v_current
    from public.user_roles
   where user_id = p_user_id
   for update;

  v_ends := greatest(now(), coalesce(v_current, now()))
    + make_interval(days => v_days);

  insert into public.user_roles
    (user_id, is_premium, premium_until, created_at, updated_at)
  values
    (p_user_id, true, v_ends, now(), now())
  on conflict (user_id) do update
    set is_premium    = true,
        premium_until = excluded.premium_until,
        updated_at    = now();

  insert into public.user_subscriptions
    (user_id, plan_id, starts_at, ends_at, source, payment_id)
  values
    (p_user_id, p_plan_id, now(), v_ends, 'admin', null);

  return v_ends;
end;
$$;

revoke all on function public.activate_premium(uuid, text, text, text)
  from public, anon;
grant execute on function public.activate_premium(uuid, text, text, text)
  to authenticated, service_role;

-- ── 7. Remove anon EXECUTE from promo / analytics / payment RPCs ──────────
do $$
declare
  r record;
begin
  for r in
    select * from (values
      ('public.admin_activity_series(integer)',              'authenticated, service_role'),
      ('public.validate_promocode(text,text)',               'authenticated, service_role'),
      ('public.preview_promo(text,text)',                    'authenticated, service_role'),
      ('public.redeem_free_promo(text,text)',                'authenticated, service_role'),
      ('public.consume_promocode(text,uuid,uuid)',           'service_role'),
      ('public.grant_premium(uuid,text,uuid,text,integer,integer)', 'service_role'),
      ('public.finalize_payment(uuid,text,numeric,jsonb)',   'service_role'),
      ('public.apply_payment_success(uuid)',                 'service_role'),
      ('public.apply_payment_success(uuid,text,numeric,jsonb)', 'service_role'),
      ('public.claim_admin_jobs(integer)',                   'service_role')
    ) as t(fn, roles)
  loop
    begin
      execute format('revoke all on function %s from public, anon', r.fn);
      execute format('grant execute on function %s to %s', r.fn, r.roles);
    exception when undefined_function then
      raise notice 'skip missing function: %', r.fn;
    end;
  end loop;
end $$;

commit;

notify pgrst, 'reload schema';

-- ═══════════════════════════════════════════════════════════════════════════
--  Verification (run after commit):
--    select public.admin_metrics();            -- works in SQL Editor
--    select public.run_sentinel();             -- works in SQL Editor
--    select id, name, price_rub, is_active
--      from public.premium_plans order by sort_order;
--    select proname, proacl
--      from pg_proc
--     where pronamespace = 'public'::regnamespace
--       and proname in ('admin_metrics','admin_dashboard_stats','run_sentinel',
--                       'admin_force_logout','activate_premium',
--                       'validate_promocode','admin_activity_series')
--     order by proname;
-- ═══════════════════════════════════════════════════════════════════════════
