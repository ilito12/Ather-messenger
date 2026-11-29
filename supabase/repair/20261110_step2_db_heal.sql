-- ============================================================================
--  Ather Messenger — Step 2: database heal (admin, billing, linking)
--
--  Written against the LIVE cloud schema as inspected on 2026-11-10:
--    * moderation_log stores target_user as text and target_id as uuid;
--      actor_id and moderator_id both exist and are kept in sync;
--    * promocodes still has legacy type/value next to kind/discount_percent/
--      bonus_days/applicable_plans;
--    * two subscription ledgers exist: subscriptions (legacy) and
--      user_subscriptions (v3);
--    * premium_plans has RLS enabled but no SELECT policy at all;
--    * admin_metrics / run_sentinel / admin_force_logout were missing.
--
--  Idempotent: safe to run multiple times.
-- ============================================================================

begin;

create extension if not exists pgcrypto;

-- ═══════════════════════════════════════════════════════════════════════════
--  1. Role helpers (used by RLS policies)
-- ═══════════════════════════════════════════════════════════════════════════
create or replace function public.has_role(p_roles text[])
returns boolean
language sql
stable
security definer
set search_path = public, auth, pg_temp
as $$
  select exists (
    select 1
      from public.user_roles
     where user_id = auth.uid()
       and role = any (p_roles)
  );
$$;

create or replace function public.is_root()
returns boolean
language sql
stable
security definer
set search_path = public, auth, pg_temp
as $$
  select public.has_role(array['root']::text[]);
$$;

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public, auth, pg_temp
as $$
  select public.has_role(
    array[
      'root', 'admin_1', 'admin_2', 'admin_3', 'admin_4', 'admin_5',
      'moderator'
    ]::text[]
  );
$$;

revoke all on function public.has_role(text[]) from public;
revoke all on function public.is_root() from public;
revoke all on function public.is_admin() from public;
grant execute on function public.has_role(text[]) to authenticated, service_role;
grant execute on function public.is_root() to authenticated, service_role;
grant execute on function public.is_admin() to authenticated, service_role;

-- True for service_role (PostgREST / Edge Functions) and for the SQL Editor
-- (session_user = postgres). Needed because auth.uid() is NULL for BOTH anon
-- and service_role, so "auth.uid() is not null" is not a trust check.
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
grant execute on function public.is_service_context()
  to authenticated, service_role;

-- ═══════════════════════════════════════════════════════════════════════════
--  2. user_roles: one row per user (maybeSingle contract)
-- ═══════════════════════════════════════════════════════════════════════════
update public.user_roles set role = 'user' where role is null or trim(role) = '';
update public.user_roles set is_premium = false where is_premium is null;
update public.user_roles set is_banned = false where is_banned is null;
update public.user_roles set created_at = now() where created_at is null;
update public.user_roles set updated_at = now() where updated_at is null;

with ranked as (
  select
    ctid,
    row_number() over (
      partition by user_id
      order by updated_at desc nulls last, created_at desc nulls last, ctid desc
    ) as rn
  from public.user_roles
)
delete from public.user_roles ur
using ranked r
where ur.ctid = r.ctid
  and r.rn > 1;

create unique index if not exists user_roles_user_id_uq
  on public.user_roles (user_id);

create index if not exists user_roles_role_idx
  on public.user_roles (role);

create index if not exists user_roles_premium_until_idx
  on public.user_roles (premium_until)
  where is_premium = true;

-- ═══════════════════════════════════════════════════════════════════════════
--  3. moderation_log: keep both legacy and current column pairs in sync
-- ═══════════════════════════════════════════════════════════════════════════
alter table public.moderation_log add column if not exists actor_id uuid;
alter table public.moderation_log add column if not exists target_id uuid;
alter table public.moderation_log add column if not exists target_user text;
alter table public.moderation_log add column if not exists moderator_id uuid;
alter table public.moderation_log alter column details set default '{}'::jsonb;
alter table public.moderation_log alter column created_at set default now();

update public.moderation_log set details = '{}'::jsonb where details is null;
update public.moderation_log set created_at = now() where created_at is null;

update public.moderation_log
   set actor_id = moderator_id
 where actor_id is null
   and moderator_id is not null;

update public.moderation_log
   set moderator_id = actor_id
 where moderator_id is null
   and actor_id is not null;

update public.moderation_log
   set target_id = target_user::uuid
 where target_id is null
   and target_user ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';

update public.moderation_log
   set target_user = target_id::text
 where target_user is null
   and target_id is not null;

create or replace function public.sync_moderation_log_aliases()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.target_id is null and new.target_user is not null then
    begin
      new.target_id := new.target_user::uuid;
    exception when invalid_text_representation then
      new.target_id := null;
    end;
  end if;

  if new.target_user is null and new.target_id is not null then
    new.target_user := new.target_id::text;
  end if;

  if new.actor_id is null then
    new.actor_id := new.moderator_id;
  end if;

  if new.moderator_id is null then
    new.moderator_id := new.actor_id;
  end if;

  return new;
end;
$$;

drop trigger if exists trg_moderation_log_aliases on public.moderation_log;
create trigger trg_moderation_log_aliases
  before insert or update on public.moderation_log
  for each row execute function public.sync_moderation_log_aliases();

create index if not exists moderation_log_created_idx
  on public.moderation_log (created_at desc);

create index if not exists moderation_log_target_idx
  on public.moderation_log (target_id, created_at desc);

create index if not exists moderation_log_moderator_idx
  on public.moderation_log (moderator_id, created_at desc);

-- ═══════════════════════════════════════════════════════════════════════════
--  4. premium_plans: data + missing SELECT policies
-- ═══════════════════════════════════════════════════════════════════════════
insert into public.premium_plans
  (id, name, description, price_rub, duration_days, kind, badge, features,
   is_active, sort_order)
values
  ('school', 'Школьный',
   'Для школьников и студентов: все основные функции Premium.',
   49, 30, 'school', 'УЧЁБА', '{}'::jsonb, true, 1),
  ('monthly', 'Месяц',
   'Premium на 30 дней.',
   149, 30, 'month', null, '{}'::jsonb, true, 2),
  ('yearly', 'Год',
   'Premium на год.',
   999, 365, 'year', 'ВЫГОДНО', '{}'::jsonb, true, 3),
  ('family', 'Семья',
   'Premium для семьи на 30 дней.',
   199, 30, 'family', 'СЕМЬЯ', '{}'::jsonb, true, 4)
on conflict (id) do update
  set price_rub     = excluded.price_rub,
      duration_days = excluded.duration_days,
      kind          = excluded.kind,
      badge         = excluded.badge,
      is_active     = true,
      sort_order    = excluded.sort_order,
      updated_at    = now();

alter table public.premium_plans enable row level security;

drop policy if exists premium_plans_select_active on public.premium_plans;
create policy premium_plans_select_active
  on public.premium_plans
  for select
  to anon, authenticated
  using (is_active = true);

drop policy if exists premium_plans_select_admin on public.premium_plans;
create policy premium_plans_select_admin
  on public.premium_plans
  for select
  to authenticated
  using (public.is_admin());

-- ═══════════════════════════════════════════════════════════════════════════
--  5. payments: columns required by create-payment / donatex-webhook
-- ═══════════════════════════════════════════════════════════════════════════
alter table public.payments add column if not exists currency text default 'RUB';
alter table public.payments add column if not exists raw_webhook jsonb default '{}'::jsonb;

update public.payments set currency = 'RUB' where currency is null;
update public.payments set raw_webhook = '{}'::jsonb where raw_webhook is null;
update public.payments
   set provider = 'donatex'
 where provider is null or trim(provider) = '';

update public.payments
   set status = case lower(trim(status))
                  when 'paid' then 'success'
                  when 'completed' then 'success'
                  when 'cancelled' then 'canceled'
                  when 'created' then 'pending'
                  when 'processing' then 'pending'
                  else lower(trim(status))
                end
 where status is not null;

update public.payments
   set status = 'pending'
 where status is null
    or status not in (
      'pending', 'success', 'failed', 'amount_mismatch',
      'canceled', 'cancelled', 'refunded', 'expired',
      'paid', 'completed', 'processing', 'created'
    );

do $$
declare
  c record;
begin
  for c in
    select conname
      from pg_constraint
     where conrelid = 'public.payments'::regclass
       and contype = 'c'
       and pg_get_constraintdef(oid) ilike '%status%'
  loop
    execute format('alter table public.payments drop constraint %I', c.conname);
  end loop;
end $$;

alter table public.payments
  add constraint payments_status_check
  check (
    status in (
      'pending', 'success', 'failed', 'amount_mismatch',
      'canceled', 'cancelled', 'refunded', 'expired',
      'paid', 'completed', 'processing', 'created'
    )
  );

create index if not exists payments_status_created_idx
  on public.payments (status, created_at desc);

do $$
begin
  begin
    create unique index if not exists payments_provider_transaction_uq
      on public.payments (provider_transaction_id)
      where provider_transaction_id is not null;
  exception when unique_violation then
    raise notice 'payments_provider_transaction_uq skipped: duplicates exist';
  end;
end $$;

alter table public.payments enable row level security;

drop policy if exists payments_select_own on public.payments;
drop policy if exists payments_select_own_or_admin on public.payments;
create policy payments_select_own_or_admin
  on public.payments
  for select
  to authenticated
  using (user_id = auth.uid() or public.is_admin());

drop policy if exists payments_no_write on public.payments;
create policy payments_no_write
  on public.payments
  for all
  to authenticated
  using (false)
  with check (false);

-- ═══════════════════════════════════════════════════════════════════════════
--  6. promocodes: normalize legacy type/value, keep modern fields
-- ═══════════════════════════════════════════════════════════════════════════
update public.promocodes set kind = lower(trim(kind)) where kind is not null;
update public.promocodes set discount_percent = 0 where discount_percent is null;
update public.promocodes set bonus_days = 0 where bonus_days is null;
update public.promocodes set used_count = 0 where used_count is null;
update public.promocodes set is_active = true where is_active is null;

update public.promocodes
   set kind = case
                when type = 'premium_days' then 'free_days'
                when type = 'discount_percent' then 'discount'
                else 'discount'
              end
 where kind is null
    or kind not in ('discount', 'free_days', 'bonus');

-- Legacy rows written as kind=free_days + type=discount_percent actually mean
-- a percentage discount. Convert them instead of granting zero bonus days.
update public.promocodes
   set kind = 'discount',
       discount_percent = least(greatest(round(value)::integer, 0), 100)
 where kind = 'free_days'
   and coalesce(bonus_days, 0) = 0
   and type = 'discount_percent'
   and value is not null;

update public.promocodes
   set discount_percent = least(greatest(round(value)::integer, 0), 100)
 where kind = 'discount'
   and coalesce(discount_percent, 0) = 0
   and type = 'discount_percent'
   and value is not null;

update public.promocodes
   set bonus_days = greatest(round(value)::integer, 0)
 where kind = 'free_days'
   and coalesce(bonus_days, 0) = 0
   and type = 'premium_days'
   and value is not null;

update public.promocodes
   set discount_percent = least(greatest(discount_percent, 0), 100);

update public.promocodes
   set bonus_days = greatest(bonus_days, 0);

do $$
begin
  if exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'promocodes'
       and column_name = 'type'
  ) then
    execute 'alter table public.promocodes alter column type drop not null';
  end if;

  if exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'promocodes'
       and column_name = 'value'
  ) then
    execute 'alter table public.promocodes alter column value drop not null';
  end if;
end $$;

do $$
begin
  begin
    create unique index if not exists promocodes_code_upper_uq
      on public.promocodes (upper(code));
  exception when unique_violation then
    raise notice 'promocodes_code_upper_uq skipped: duplicates exist';
  end;
end $$;

alter table public.promocodes enable row level security;

drop policy if exists promo_read_active on public.promocodes;
drop policy if exists promocodes_select_admin on public.promocodes;
create policy promocodes_select_admin
  on public.promocodes
  for select
  to authenticated
  using (public.is_admin());

-- ═══════════════════════════════════════════════════════════════════════════
--  7. promocode_uses: payment link + single unique index
-- ═══════════════════════════════════════════════════════════════════════════
alter table public.promocode_uses add column if not exists payment_id uuid;

drop index if exists public.uq_promocode_uses_promo_user;

create index if not exists promocode_uses_user_idx
  on public.promocode_uses (user_id, used_at desc);

alter table public.promocode_uses enable row level security;

drop policy if exists promocode_uses_select_own on public.promocode_uses;
drop policy if exists promocode_uses_select_own_or_admin on public.promocode_uses;
create policy promocode_uses_select_own_or_admin
  on public.promocode_uses
  for select
  to authenticated
  using (user_id = auth.uid() or public.is_admin());

drop policy if exists promo_uses_no_write on public.promocode_uses;
create policy promo_uses_no_write
  on public.promocode_uses
  for all
  to authenticated
  using (false)
  with check (false);

-- ═══════════════════════════════════════════════════════════════════════════
--  8. link_tokens: Telegram account linking
-- ═══════════════════════════════════════════════════════════════════════════
create index if not exists link_tokens_expires_idx
  on public.link_tokens (expires_at);

alter table public.link_tokens enable row level security;

drop policy if exists link_tokens_select_own on public.link_tokens;
create policy link_tokens_select_own
  on public.link_tokens
  for select
  to authenticated
  using (user_id = auth.uid());

drop policy if exists link_tokens_insert_own on public.link_tokens;
create policy link_tokens_insert_own
  on public.link_tokens
  for insert
  to authenticated
  with check (user_id = auth.uid());

drop policy if exists link_tokens_delete_own on public.link_tokens;
create policy link_tokens_delete_own
  on public.link_tokens
  for delete
  to authenticated
  using (user_id = auth.uid());

-- ═══════════════════════════════════════════════════════════════════════════
--  9. profiles: telegram link uniqueness + premium mirror
-- ═══════════════════════════════════════════════════════════════════════════
do $$
begin
  begin
    create unique index if not exists profiles_telegram_id_uq
      on public.profiles (telegram_id)
      where telegram_id is not null;
  exception when unique_violation then
    raise notice 'profiles_telegram_id_uq skipped: duplicates exist';
  end;
end $$;

update public.profiles p
   set is_premium =
         coalesce(r.is_premium, false)
         and (r.premium_until is null or r.premium_until > now()),
       premium_until = r.premium_until
  from public.user_roles r
 where p.id = r.user_id
   and (
     p.is_premium is distinct from (
       coalesce(r.is_premium, false)
       and (r.premium_until is null or r.premium_until > now())
     )
     or p.premium_until is distinct from r.premium_until
   );

-- ═══════════════════════════════════════════════════════════════════════════
-- 10. user_subscriptions + legacy subscriptions: admin read, no client write
-- ═══════════════════════════════════════════════════════════════════════════
alter table public.user_subscriptions enable row level security;

drop policy if exists user_subscriptions_select_own on public.user_subscriptions;
drop policy if exists user_subscriptions_select_own_or_admin on public.user_subscriptions;
create policy user_subscriptions_select_own_or_admin
  on public.user_subscriptions
  for select
  to authenticated
  using (user_id = auth.uid() or public.is_admin());

alter table public.subscriptions enable row level security;

do $$
declare
  r record;
begin
  for r in
    select policyname
      from pg_policies
     where schemaname = 'public'
       and tablename = 'subscriptions'
  loop
    execute format('drop policy if exists %I on public.subscriptions', r.policyname);
  end loop;
end $$;

create policy subscriptions_select_own_or_admin
  on public.subscriptions
  for select
  to authenticated
  using (user_id = auth.uid() or public.is_admin());

-- ═══════════════════════════════════════════════════════════════════════════
-- 11. moderation_log + content_reports: admin-only reads
-- ═══════════════════════════════════════════════════════════════════════════
alter table public.moderation_log enable row level security;

do $$
declare
  r record;
begin
  for r in
    select policyname
      from pg_policies
     where schemaname = 'public'
       and tablename = 'moderation_log'
  loop
    execute format('drop policy if exists %I on public.moderation_log', r.policyname);
  end loop;
end $$;

create policy moderation_log_select_admins
  on public.moderation_log
  for select
  to authenticated
  using (public.is_admin());

create policy moderation_log_insert_admins
  on public.moderation_log
  for insert
  to authenticated
  with check (public.is_admin());

drop policy if exists content_reports_select_admin on public.content_reports;
create policy content_reports_select_admin
  on public.content_reports
  for select
  to authenticated
  using (public.is_admin());

-- ═══════════════════════════════════════════════════════════════════════════
-- 12. RPC: validate_promocode
-- ═══════════════════════════════════════════════════════════════════════════
create or replace function public.validate_promocode(p_code text, p_plan_id text)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_uid   uuid := auth.uid();
  v_plan  public.premium_plans%rowtype;
  v_promo public.promocodes%rowtype;
  v_code  text := upper(trim(coalesce(p_code, '')));
  v_kind  text;
  v_pct   integer := 0;
  v_bonus integer := 0;
  v_final integer := 0;
  v_days  integer := 0;
begin
  if v_code = '' then
    return jsonb_build_object('valid', false, 'error', 'Введите промокод');
  end if;

  select *
    into v_plan
    from public.premium_plans
   where id = p_plan_id
     and is_active = true;

  if not found then
    return jsonb_build_object('valid', false, 'error', 'Тариф не найден');
  end if;

  select *
    into v_promo
    from public.promocodes
   where upper(code) = v_code
   limit 1;

  if not found then
    return jsonb_build_object('valid', false, 'error', 'Промокод не найден');
  end if;

  if v_promo.is_active is not true then
    return jsonb_build_object('valid', false, 'error', 'Промокод отключён');
  end if;

  if v_promo.valid_until is not null and v_promo.valid_until < now() then
    return jsonb_build_object('valid', false, 'error', 'Срок действия промокода истёк');
  end if;

  if v_promo.max_uses is not null
     and coalesce(v_promo.used_count, 0) >= v_promo.max_uses then
    return jsonb_build_object('valid', false, 'error', 'Лимит использований исчерпан');
  end if;

  if v_promo.applicable_plans is not null
     and not (p_plan_id = any (v_promo.applicable_plans)) then
    return jsonb_build_object('valid', false, 'error', 'Промокод не действует для этого тарифа');
  end if;

  if v_uid is not null and exists (
    select 1
      from public.promocode_uses
     where promocode_id = v_promo.id
       and user_id = v_uid
  ) then
    return jsonb_build_object('valid', false, 'error', 'Вы уже использовали этот промокод');
  end if;

  v_kind := lower(coalesce(nullif(trim(v_promo.kind), ''), 'discount'));

  if v_kind = 'free_days' then
    v_days := greatest(coalesce(v_promo.bonus_days, 0), 0);
    if v_days = 0 then
      v_days := greatest(coalesce(v_plan.duration_days, 30), 1);
    end if;
    v_final := 0;
    v_bonus := v_days;
  elsif v_kind = 'bonus' then
    v_final := greatest(coalesce(v_plan.price_rub, 0), 0);
    v_bonus := greatest(coalesce(v_promo.bonus_days, 0), 0);
  else
    v_kind := 'discount';
    v_pct := least(greatest(coalesce(v_promo.discount_percent, 0), 0), 100);
    v_final := round(
      greatest(coalesce(v_plan.price_rub, 0), 0) * (100 - v_pct) / 100.0
    )::integer;
    v_bonus := 0;
  end if;

  return jsonb_build_object(
    'valid', true,
    'promo_id', v_promo.id,
    'code', v_promo.code,
    'kind', v_kind,
    'discount_percent', v_pct,
    'bonus_days', v_bonus,
    'plan_id', v_plan.id,
    'plan_name', v_plan.name,
    'original_price', v_plan.price_rub,
    'final_price', greatest(v_final, 0),
    'currency', 'RUB'
  );
end;
$$;

revoke all on function public.validate_promocode(text, text) from public, anon;
grant execute on function public.validate_promocode(text, text)
  to authenticated, service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 13. RPC: preview_promo (legacy alias used by older builds)
-- ═══════════════════════════════════════════════════════════════════════════
create or replace function public.preview_promo(p_code text, p_plan_id text)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_check jsonb;
  v_days  integer;
begin
  v_check := public.validate_promocode(p_code, p_plan_id);

  if coalesce((v_check->>'valid')::boolean, false) is not true then
    raise exception '%', coalesce(v_check->>'error', 'promo_invalid');
  end if;

  v_days := coalesce(nullif((v_check->>'bonus_days')::integer, 0), 0);
  if v_days = 0 then
    select duration_days
      into v_days
      from public.premium_plans
     where id = p_plan_id;
  end if;

  return v_check || jsonb_build_object(
    'new_price', (v_check->>'final_price')::integer,
    'new_days', greatest(coalesce(v_days, 0), 0)
  );
end;
$$;

revoke all on function public.preview_promo(text, text) from public, anon;
grant execute on function public.preview_promo(text, text)
  to authenticated, service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 14. RPC: consume_promocode (service_role only)
-- ═══════════════════════════════════════════════════════════════════════════
drop function if exists public.consume_promocode(text, uuid);
drop function if exists public.consume_promocode(text, uuid, uuid);

create function public.consume_promocode(
  p_code text,
  p_user_id uuid,
  p_payment_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_promo public.promocodes%rowtype;
  v_code  text := upper(trim(coalesce(p_code, '')));
  v_new   integer;
begin
  if p_user_id is null then
    return jsonb_build_object('ok', false, 'error', 'user_required');
  end if;

  select *
    into v_promo
    from public.promocodes
   where upper(code) = v_code
   for update;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'promo_not_found');
  end if;

  if v_promo.is_active is not true then
    return jsonb_build_object('ok', false, 'error', 'promo_inactive');
  end if;

  if v_promo.valid_until is not null and v_promo.valid_until < now() then
    return jsonb_build_object('ok', false, 'error', 'promo_expired');
  end if;

  if v_promo.max_uses is not null
     and coalesce(v_promo.used_count, 0) >= v_promo.max_uses then
    return jsonb_build_object('ok', false, 'error', 'promo_exhausted');
  end if;

  if exists (
    select 1
      from public.promocode_uses
     where promocode_id = v_promo.id
       and user_id = p_user_id
  ) then
    return jsonb_build_object('ok', false, 'error', 'promo_already_used');
  end if;

  begin
    insert into public.promocode_uses (promocode_id, user_id, payment_id)
    values (v_promo.id, p_user_id, p_payment_id);
  exception when unique_violation then
    return jsonb_build_object('ok', false, 'error', 'promo_already_used');
  end;

  v_new := coalesce(v_promo.used_count, 0) + 1;

  update public.promocodes
     set used_count = v_new,
         is_active = case
                       when v_promo.max_uses is not null
                            and v_new >= v_promo.max_uses
                       then false
                       else v_promo.is_active
                     end,
         updated_at = now()
   where id = v_promo.id;

  return jsonb_build_object(
    'ok', true,
    'promo_id', v_promo.id,
    'kind', v_promo.kind,
    'bonus_days', case
                    when lower(coalesce(v_promo.kind, '')) in ('bonus', 'free_days')
                    then greatest(coalesce(v_promo.bonus_days, 0), 0)
                    else 0
                  end,
    'used_count', v_new
  );
end;
$$;

revoke all on function public.consume_promocode(text, uuid, uuid) from public, anon;
grant execute on function public.consume_promocode(text, uuid, uuid)
  to service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 15. RPC: grant_premium (service_role only)
-- ═══════════════════════════════════════════════════════════════════════════
drop function if exists public.grant_premium(uuid, text);
drop function if exists public.grant_premium(uuid, text, uuid);
drop function if exists public.grant_premium(uuid, text, uuid, text);
drop function if exists public.grant_premium(uuid, text, uuid, text, integer);
drop function if exists public.grant_premium(uuid, text, uuid, text, integer, integer);

create function public.grant_premium(
  p_user_id uuid,
  p_plan_id text,
  p_payment_id uuid default null,
  p_source text default 'payment',
  p_bonus_days integer default 0,
  p_days_override integer default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_plan   public.premium_plans%rowtype;
  v_until  timestamptz;
  v_base   timestamptz;
  v_days   integer;
  v_source text;
  v_sub_id uuid;
begin
  if p_user_id is null then
    raise exception 'user_id_required';
  end if;

  select *
    into v_plan
    from public.premium_plans
   where id = p_plan_id;

  if not found then
    raise exception 'plan_not_found';
  end if;

  v_days := greatest(
    coalesce(nullif(p_days_override, 0), v_plan.duration_days)
      + greatest(coalesce(p_bonus_days, 0), 0),
    1
  );

  select premium_until
    into v_until
    from public.user_roles
   where user_id = p_user_id
   for update;

  v_base := greatest(now(), coalesce(v_until, now()));
  v_until := v_base + make_interval(days => v_days);

  v_source := case
                when p_source in ('payment', 'promo', 'admin', 'family', 'manual')
                then p_source
                else 'admin'
              end;

  insert into public.user_roles
    (user_id, is_premium, premium_until, created_at, updated_at)
  values
    (p_user_id, true, v_until, now(), now())
  on conflict (user_id) do update
    set is_premium    = true,
        premium_until = excluded.premium_until,
        updated_at    = now();

  insert into public.user_subscriptions
    (user_id, plan_id, starts_at, ends_at, source, payment_id)
  values
    (p_user_id, p_plan_id, now(), v_until, v_source, p_payment_id)
  returning id into v_sub_id;

  return jsonb_build_object(
    'ok', true,
    'user_id', p_user_id,
    'plan_id', p_plan_id,
    'plan_name', v_plan.name,
    'days', v_days,
    'premium_until', v_until,
    'subscription_id', v_sub_id
  );
end;
$$;

revoke all on function public.grant_premium(uuid, text, uuid, text, integer, integer)
  from public, anon;
grant execute on function public.grant_premium(uuid, text, uuid, text, integer, integer)
  to service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 16. RPC: redeem_free_promo (client; 0 ₽ / free_days only)
-- ═══════════════════════════════════════════════════════════════════════════
create or replace function public.redeem_free_promo(p_code text, p_plan_id text)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_uid        uuid := auth.uid();
  v_check      jsonb;
  v_promo      public.promocodes%rowtype;
  v_payment_id uuid;
  v_consume    jsonb;
  v_grant      jsonb;
  v_days       integer;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'not_authenticated');
  end if;

  v_check := public.validate_promocode(p_code, p_plan_id);

  if coalesce((v_check->>'valid')::boolean, false) is not true then
    return jsonb_build_object(
      'ok', false,
      'error', coalesce(v_check->>'error', 'Промокод не подходит')
    );
  end if;

  if coalesce((v_check->>'final_price')::integer, 1) <> 0 then
    return jsonb_build_object(
      'ok', false,
      'error', 'Промокод не даёт бесплатный доступ'
    );
  end if;

  select *
    into v_promo
    from public.promocodes
   where id = (v_check->>'promo_id')::uuid
   for update;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'Промокод не найден');
  end if;

  insert into public.payments
    (
      user_id, plan_id, amount_rub, currency, status, provider,
      provider_payment_id, promo_code, promo_id
    )
  values
    (
      v_uid, p_plan_id, 0, 'RUB', 'success', 'promo',
      'promo:' || gen_random_uuid()::text, v_promo.code, v_promo.id
    )
  returning id into v_payment_id;

  v_consume := public.consume_promocode(v_promo.code, v_uid, v_payment_id);

  if coalesce((v_consume->>'ok')::boolean, false) is not true then
    raise exception '%', coalesce(v_consume->>'error', 'promo_consume_failed');
  end if;

  v_days := coalesce((v_check->>'bonus_days')::integer, 0);

  v_grant := public.grant_premium(
    v_uid,
    p_plan_id,
    v_payment_id,
    'promo',
    0,
    case when v_days > 0 then v_days else null end
  );

  return jsonb_build_object(
    'ok', true,
    'payment_id', v_payment_id,
    'promo_id', v_promo.id,
    'code', v_promo.code,
    'amount_rub', 0,
    'premium_until', v_grant->>'premium_until',
    'days', (v_grant->>'days')::integer
  );
end;
$$;

revoke all on function public.redeem_free_promo(text, text) from public, anon;
grant execute on function public.redeem_free_promo(text, text)
  to authenticated, service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 17. RPC: finalize_payment (webhook, service_role only)
-- ═══════════════════════════════════════════════════════════════════════════
drop function if exists public.finalize_payment(uuid);
drop function if exists public.finalize_payment(uuid, text);
drop function if exists public.finalize_payment(uuid, text, numeric);
drop function if exists public.finalize_payment(uuid, text, numeric, jsonb);

create function public.finalize_payment(
  p_payment_id uuid,
  p_transaction_id text default null,
  p_amount numeric default null,
  p_raw jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_payment     public.payments%rowtype;
  v_promo       jsonb;
  v_bonus       integer := 0;
  v_grant       jsonb;
  v_username    text;
  v_full_name   text;
  v_existing_tx uuid;
begin
  select *
    into v_payment
    from public.payments
   where id = p_payment_id
   for update;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'payment_not_found');
  end if;

  if v_payment.status = 'success' then
    return jsonb_build_object(
      'ok', true,
      'already_processed', true,
      'payment_id', v_payment.id,
      'user_id', v_payment.user_id,
      'plan_id', v_payment.plan_id,
      'amount_rub', v_payment.amount_rub
    );
  end if;

  if coalesce(v_payment.status, 'pending') not in ('pending', 'created', 'processing', 'paid') then
    return jsonb_build_object(
      'ok', false,
      'error', 'invalid_payment_status',
      'status', v_payment.status
    );
  end if;

  if p_amount is not null
     and coalesce(v_payment.amount_rub, 0) > 0
     and (p_amount + 0.99) < v_payment.amount_rub then
    update public.payments
       set status = 'amount_mismatch',
           raw_webhook = coalesce(p_raw, '{}'::jsonb),
           updated_at = now()
     where id = v_payment.id;

    return jsonb_build_object(
      'ok', false,
      'error', 'amount_mismatch',
      'expected', v_payment.amount_rub,
      'received', p_amount
    );
  end if;

  if p_transaction_id is not null and trim(p_transaction_id) <> '' then
    select id
      into v_existing_tx
      from public.payments
     where provider_transaction_id = trim(p_transaction_id)
       and id <> v_payment.id
     limit 1;

    if v_existing_tx is not null then
      return jsonb_build_object('ok', false, 'error', 'transaction_reused');
    end if;
  end if;

  update public.payments
     set status = 'success',
         paid_at = now(),
         provider_transaction_id =
           nullif(trim(coalesce(p_transaction_id, '')), ''),
         raw_webhook = coalesce(p_raw, '{}'::jsonb),
         currency = coalesce(currency, 'RUB'),
         provider = coalesce(provider, 'donatex'),
         updated_at = now()
   where id = v_payment.id;

  if v_payment.promo_code is not null
     and trim(v_payment.promo_code) <> '' then
    v_promo := public.consume_promocode(
      v_payment.promo_code,
      v_payment.user_id,
      v_payment.id
    );

    if coalesce((v_promo->>'ok')::boolean, false) is true then
      v_bonus := coalesce((v_promo->>'bonus_days')::integer, 0);
    end if;
  end if;

  v_grant := public.grant_premium(
    v_payment.user_id,
    v_payment.plan_id,
    v_payment.id,
    'payment',
    v_bonus,
    null
  );

  select username, full_name
    into v_username, v_full_name
    from public.profiles
   where id = v_payment.user_id;

  return jsonb_build_object(
    'ok', true,
    'already_processed', false,
    'payment_id', v_payment.id,
    'user_id', v_payment.user_id,
    'username', v_username,
    'full_name', v_full_name,
    'plan_id', v_payment.plan_id,
    'plan_name', v_grant->>'plan_name',
    'amount_rub', v_payment.amount_rub,
    'promo_code', v_payment.promo_code,
    'bonus_days', v_bonus,
    'days', (v_grant->>'days')::integer,
    'premium_until', v_grant->>'premium_until'
  );
end;
$$;

revoke all on function public.finalize_payment(uuid, text, numeric, jsonb)
  from public, anon;
grant execute on function public.finalize_payment(uuid, text, numeric, jsonb)
  to service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 18. RPC: apply_payment_success (legacy 1-arg + new 4-arg)
-- ═══════════════════════════════════════════════════════════════════════════
create or replace function public.apply_payment_success(p_payment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
begin
  return public.finalize_payment(p_payment_id, null, null, '{}'::jsonb);
end;
$$;

revoke all on function public.apply_payment_success(uuid) from public, anon;
grant execute on function public.apply_payment_success(uuid)
  to service_role;

drop function if exists public.apply_payment_success(uuid, text, numeric, jsonb);

create function public.apply_payment_success(
  p_payment_id uuid,
  p_transaction_id text,
  p_amount numeric,
  p_raw jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
begin
  return public.finalize_payment(
    p_payment_id, p_transaction_id, p_amount, coalesce(p_raw, '{}'::jsonb)
  );
end;
$$;

revoke all on function public.apply_payment_success(uuid, text, numeric, jsonb)
  from public, anon;
grant execute on function public.apply_payment_success(uuid, text, numeric, jsonb)
  to service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 19. RPC: get_user_limits (client; JWT owner only)
-- ═══════════════════════════════════════════════════════════════════════════
create or replace function public.get_user_limits(p_user_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_uid        uuid := auth.uid();
  v_is_premium boolean := false;
  v_until      timestamptz;
  v_plan_id    text;
  v_features   jsonb := '{}'::jsonb;
  v_limits     jsonb;
begin
  if v_uid is null then
    return jsonb_build_object(
      'is_premium', false,
      'max_file_mb', 20,
      'max_folders', 3,
      'max_pins', 3,
      'can_import_stickers', 0,
      'can_translate', false,
      'can_voice_input', false,
      'can_custom_fonts', false,
      'can_video_bg', false,
      'cloud_storage_mb', 100,
      'max_feed_video_sec', 0
    );
  end if;

  select coalesce(r.is_premium, false), r.premium_until
    into v_is_premium, v_until
    from public.user_roles r
   where r.user_id = v_uid;

  if not found then
    v_is_premium := false;
  end if;

  v_is_premium :=
    (v_until is not null and v_until > now())
    or (v_until is null and coalesce(v_is_premium, false));

  if v_is_premium then
    select s.plan_id, p.features
      into v_plan_id, v_features
      from public.user_subscriptions s
      join public.premium_plans p on p.id = s.plan_id
     where s.user_id = v_uid
       and s.ends_at > now()
     order by s.ends_at desc
     limit 1;
  end if;

  v_limits := jsonb_build_object(
    'is_premium', v_is_premium,
    'premium_until', v_until,
    'plan_id', v_plan_id,
    'max_file_mb', 20,
    'max_folders', 3,
    'max_pins', 3,
    'can_import_stickers', 0,
    'can_translate', false,
    'can_voice_input', false,
    'can_custom_fonts', false,
    'can_video_bg', false,
    'cloud_storage_mb', 100,
    'max_feed_video_sec', 0
  );

  if v_is_premium then
    v_limits := v_limits || jsonb_build_object(
      'max_file_mb', 2048,
      'max_folders', 999,
      'max_pins', 20,
      'can_import_stickers', 999,
      'can_translate', true,
      'can_voice_input', true,
      'can_custom_fonts', true,
      'can_video_bg', true,
      'cloud_storage_mb', 10240,
      'max_feed_video_sec', 600
    ) || coalesce(v_features, '{}'::jsonb);
  end if;

  return v_limits;
end;
$$;

revoke all on function public.get_user_limits(uuid) from public;
grant execute on function public.get_user_limits(uuid)
  to authenticated, service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 20. RPC: admin_metrics (admin panel)
-- ═══════════════════════════════════════════════════════════════════════════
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
grant execute on function public.admin_metrics()
  to authenticated, service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 21. RPC: run_sentinel (root / admin_1)
-- ═══════════════════════════════════════════════════════════════════════════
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
grant execute on function public.run_sentinel()
  to authenticated, service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 22. RPC: admin_force_logout (root)
-- ═══════════════════════════════════════════════════════════════════════════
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

-- ═══════════════════════════════════════════════════════════════════════════
-- 23. RPC: admin_dashboard_stats (used by admin_dashboard_screen.dart)
-- ═══════════════════════════════════════════════════════════════════════════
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
grant execute on function public.admin_dashboard_stats()
  to authenticated, service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 24. RPC: activate_premium (manual admin grant, legacy signature)
-- ═══════════════════════════════════════════════════════════════════════════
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

revoke all on function public.activate_premium(uuid, text, text, text) from public, anon;
grant execute on function public.activate_premium(uuid, text, text, text)
  to authenticated, service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 25. Table grants: clients read, server writes
-- ═══════════════════════════════════════════════════════════════════════════
grant select on public.user_roles         to authenticated;
grant select on public.moderation_log     to authenticated;
grant insert on public.moderation_log     to authenticated;
grant select on public.premium_plans      to anon, authenticated;
grant select on public.payments           to authenticated;
grant select on public.promocodes         to authenticated;
grant select on public.promocode_uses     to authenticated;
grant select on public.user_subscriptions to authenticated;
grant select on public.subscriptions      to authenticated;
grant select, insert, delete on public.link_tokens to authenticated;

grant select, insert, update on public.profiles to authenticated;
grant select on public.feature_flags to anon, authenticated;
grant insert, update, delete on public.feature_flags to authenticated;

grant all on public.user_roles         to service_role;
grant all on public.moderation_log     to service_role;
grant all on public.premium_plans      to service_role;
grant all on public.payments           to service_role;
grant all on public.promocodes         to service_role;
grant all on public.promocode_uses     to service_role;
grant all on public.user_subscriptions to service_role;
grant all on public.subscriptions      to service_role;
grant all on public.link_tokens        to service_role;
grant all on public.profiles           to service_role;
grant all on public.feature_flags      to service_role;

revoke all on public.moderation_log     from anon;
revoke all on public.user_roles         from anon;
revoke all on public.payments           from anon;
revoke all on public.promocodes         from anon;
revoke all on public.promocode_uses     from anon;
revoke all on public.user_subscriptions from anon;
revoke all on public.subscriptions      from anon;
revoke all on public.link_tokens        from anon;
revoke all on public.profiles           from anon;

revoke insert, update, delete, truncate on public.payments           from authenticated;
revoke insert, update, delete, truncate on public.promocodes         from authenticated;
revoke insert, update, delete, truncate on public.promocode_uses     from authenticated;
revoke insert, update, delete, truncate on public.user_subscriptions from authenticated;
revoke insert, update, delete, truncate on public.subscriptions      from authenticated;
revoke insert, update, delete, truncate on public.premium_plans      from authenticated;
revoke update, delete, truncate on public.moderation_log             from authenticated;
revoke insert, update, delete, truncate on public.feature_flags      from anon;

-- ═══════════════════════════════════════════════════════════════════════════
-- 26. Final consistency pass
-- ═══════════════════════════════════════════════════════════════════════════
update public.profiles p
   set is_premium =
         coalesce(r.is_premium, false)
         and (r.premium_until is null or r.premium_until > now()),
       premium_until = r.premium_until
  from public.user_roles r
 where p.id = r.user_id;

commit;

notify pgrst, 'reload schema';

-- ============================================================================
--  Verification (run manually):
--    select proname, pg_get_function_identity_arguments(oid) as args
--      from pg_proc
--     where pronamespace = 'public'::regnamespace
--       and proname in (
--         'validate_promocode','redeem_free_promo','preview_promo',
--         'grant_premium','consume_promocode','finalize_payment',
--         'apply_payment_success','get_user_limits','admin_metrics',
--         'run_sentinel','admin_force_logout','admin_dashboard_stats',
--         'activate_premium'
--       )
--     order by proname, args;
--
--    select id, name, price_rub, duration_days, is_active
--      from public.premium_plans order by sort_order;
--
--    select tablename, policyname, cmd
--      from pg_policies
--     where schemaname = 'public'
--       and tablename in ('premium_plans','payments','promocodes',
--                         'moderation_log','link_tokens','user_subscriptions')
--     order by tablename, policyname;
-- ============================================================================
