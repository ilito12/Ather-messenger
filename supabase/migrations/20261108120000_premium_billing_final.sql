-- ============================================================================
--  Ather Messenger v3.0.1 — PREMIUM / DONATEX / PROMO (Block 1)
--
--  Final billing schema + RPC:
--    premium_plans, payments, promocodes, promocode_uses, user_subscriptions
--    validate_promocode(), redeem_free_promo(), get_user_limits()
--    consume_promocode(), grant_premium(), finalize_payment()
--    expire_premium_subscriptions(), sync_premium_profiles()
--
--  Security:
--    * clients can only SELECT their own payments/subscriptions;
--    * money-granting RPCs are executable by service_role only;
--    * promocodes are visible to admins only;
--    * profiles.is_premium is synchronized by a trigger from user_roles.
--
--  Idempotent. Apply with: supabase db push
-- ============================================================================

begin;

create extension if not exists pgcrypto;

-- ═══════════════════════════════════════════════════════════════════════════
--  1. premium_plans
-- ═══════════════════════════════════════════════════════════════════════════
create table if not exists public.premium_plans (
  id            text primary key,
  name          text not null,
  description   text,
  price_rub     integer not null default 0 check (price_rub >= 0),
  duration_days integer not null default 30 check (duration_days > 0),
  features      jsonb not null default '{}'::jsonb,
  is_active     boolean not null default true,
  sort_order    integer not null default 0,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

alter table public.premium_plans add column if not exists description text;
alter table public.premium_plans add column if not exists kind text;
alter table public.premium_plans add column if not exists badge text;
alter table public.premium_plans add column if not exists features jsonb default '{}'::jsonb;
alter table public.premium_plans add column if not exists is_active boolean default true;
alter table public.premium_plans add column if not exists sort_order integer default 0;
alter table public.premium_plans add column if not exists created_at timestamptz default now();
alter table public.premium_plans add column if not exists updated_at timestamptz default now();

update public.premium_plans
   set kind = case id
                when 'school'  then 'school'
                when 'monthly' then 'month'
                when 'yearly'  then 'year'
                when 'family'  then 'family'
                else coalesce(nullif(kind, ''), 'month')
              end
 where kind is null or kind = '';

insert into public.premium_plans
  (id, name, description, price_rub, duration_days, kind, badge, features, is_active, sort_order)
values
  (
    'school', 'Школьный', 'Для школьников и студентов: все основные функции Premium.', 49, 30,
    'school', 'УЧЁБА',
    jsonb_build_object(
      'max_file_mb', 2048, 'max_folders', 999, 'max_pins', 20,
      'can_import_stickers', 999, 'can_translate', true, 'can_voice_input', true,
      'can_custom_fonts', true, 'can_video_bg', true, 'cloud_storage_mb', 10240,
      'max_feed_video_sec', 600
    ),
    true, 1
  ),
  (
    'monthly', 'Месяц', 'Premium на 30 дней. Продлевается автоматически только после оплаты.', 149, 30,
    'month', null,
    jsonb_build_object(
      'max_file_mb', 2048, 'max_folders', 999, 'max_pins', 20,
      'can_import_stickers', 999, 'can_translate', true, 'can_voice_input', true,
      'can_custom_fonts', true, 'can_video_bg', true, 'cloud_storage_mb', 10240,
      'max_feed_video_sec', 600
    ),
    true, 2
  ),
  (
    'yearly', 'Год', 'Premium на год. Выгоднее месячной подписки на 44%.', 999, 365,
    'year', 'ВЫГОДНО',
    jsonb_build_object(
      'max_file_mb', 2048, 'max_folders', 999, 'max_pins', 20,
      'can_import_stickers', 999, 'can_translate', true, 'can_voice_input', true,
      'can_custom_fonts', true, 'can_video_bg', true, 'cloud_storage_mb', 10240,
      'max_feed_video_sec', 600
    ),
    true, 3
  ),
  (
    'family', 'Семья', 'Premium для семьи на 30 дней.', 199, 30,
    'family', 'СЕМЬЯ',
    jsonb_build_object(
      'max_file_mb', 2048, 'max_folders', 999, 'max_pins', 20,
      'can_import_stickers', 999, 'can_translate', true, 'can_voice_input', true,
      'can_custom_fonts', true, 'can_video_bg', true, 'cloud_storage_mb', 10240,
      'max_feed_video_sec', 600, 'max_family_members', 5
    ),
    true, 4
  )
on conflict (id) do update
  set name        = excluded.name,
      description = excluded.description,
      kind        = excluded.kind,
      badge       = excluded.badge,
      sort_order  = excluded.sort_order,
      features    = case
                      when public.premium_plans.features is null
                        or public.premium_plans.features = '{}'::jsonb
                      then excluded.features
                      else public.premium_plans.features
                    end,
      updated_at  = now();

-- ═══════════════════════════════════════════════════════════════════════════
--  2. payments
-- ═══════════════════════════════════════════════════════════════════════════
create table if not exists public.payments (
  id                      uuid primary key default gen_random_uuid(),
  user_id                 uuid not null references auth.users(id) on delete cascade,
  plan_id                 text not null,
  amount_rub              integer not null default 0,
  currency                text not null default 'RUB',
  status                  text not null default 'pending',
  provider                text not null default 'donatex',
  provider_payment_id     text,
  provider_transaction_id text,
  promo_code              text,
  promo_id                uuid,
  paid_at                 timestamptz,
  raw_webhook             jsonb,
  created_at              timestamptz not null default now(),
  updated_at              timestamptz not null default now()
);

alter table public.payments add column if not exists currency text default 'RUB';
alter table public.payments add column if not exists provider text default 'donatex';
alter table public.payments add column if not exists provider_payment_id text;
alter table public.payments add column if not exists provider_transaction_id text;
alter table public.payments add column if not exists promo_code text;
alter table public.payments add column if not exists promo_id uuid;
alter table public.payments add column if not exists paid_at timestamptz;
alter table public.payments add column if not exists raw_webhook jsonb;
alter table public.payments add column if not exists updated_at timestamptz default now();

create index if not exists payments_user_created_idx
  on public.payments (user_id, created_at desc);
create index if not exists payments_status_created_idx
  on public.payments (status, created_at desc);
create index if not exists payments_plan_idx
  on public.payments (plan_id);
create unique index if not exists payments_provider_payment_uq
  on public.payments (provider_payment_id)
  where provider_payment_id is not null;
create unique index if not exists payments_provider_transaction_uq
  on public.payments (provider_transaction_id)
  where provider_transaction_id is not null;

-- ═══════════════════════════════════════════════════════════════════════════
--  3. promocodes + promocode_uses
-- ═══════════════════════════════════════════════════════════════════════════
create table if not exists public.promocodes (
  id               uuid primary key default gen_random_uuid(),
  code             text not null,
  kind             text not null default 'discount',
  discount_percent integer not null default 0,
  bonus_days       integer not null default 0,
  max_uses         integer,
  used_count       integer not null default 0,
  is_active        boolean not null default true,
  valid_from       timestamptz not null default now(),
  valid_until      timestamptz,
  created_by       uuid references auth.users(id) on delete set null,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);

alter table public.promocodes add column if not exists kind text default 'discount';
alter table public.promocodes add column if not exists discount_percent integer default 0;
alter table public.promocodes add column if not exists bonus_days integer default 0;
alter table public.promocodes add column if not exists max_uses integer;
alter table public.promocodes add column if not exists used_count integer default 0;
alter table public.promocodes add column if not exists is_active boolean default true;
alter table public.promocodes add column if not exists valid_from timestamptz default now();
alter table public.promocodes add column if not exists valid_until timestamptz;
alter table public.promocodes add column if not exists created_by uuid;
alter table public.promocodes add column if not exists created_at timestamptz default now();
alter table public.promocodes add column if not exists updated_at timestamptz default now();

-- Legacy columns (type/value) may still be NOT NULL on old installations.
do $$
begin
  if exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'promocodes' and column_name = 'type'
  ) then
    execute 'alter table public.promocodes alter column type drop not null';
    execute $q$
      update public.promocodes
         set kind = case
                      when type = 'premium_days' then 'free_days'
                      when type = 'promo_rub' then 'discount'
                      else coalesce(nullif(kind, ''), 'discount')
                    end
       where type = 'premium_days'
          or kind is null
          or kind = ''
    $q$;
  end if;

  if exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'promocodes' and column_name = 'value'
  ) then
    execute 'alter table public.promocodes alter column value drop not null';
  end if;
end $$;

update public.promocodes set kind = 'discount' where kind is null or kind = '';
update public.promocodes set discount_percent = 0 where discount_percent is null;
update public.promocodes set bonus_days = 0 where bonus_days is null;
update public.promocodes set used_count = 0 where used_count is null;
update public.promocodes set is_active = false where is_active is null;
update public.promocodes set valid_from = created_at where valid_from is null;

create unique index if not exists promocodes_code_upper_uq
  on public.promocodes (upper(code));
create index if not exists promocodes_active_idx
  on public.promocodes (is_active, valid_until);

create table if not exists public.promocode_uses (
  id           uuid primary key default gen_random_uuid(),
  promocode_id uuid not null references public.promocodes(id) on delete cascade,
  user_id      uuid not null references auth.users(id) on delete cascade,
  payment_id   uuid references public.payments(id) on delete set null,
  used_at      timestamptz not null default now()
);

alter table public.promocode_uses add column if not exists payment_id uuid;
alter table public.promocode_uses add column if not exists used_at timestamptz default now();

create unique index if not exists promocode_uses_promo_user_uq
  on public.promocode_uses (promocode_id, user_id);
create index if not exists promocode_uses_user_idx
  on public.promocode_uses (user_id, used_at desc);

-- ═══════════════════════════════════════════════════════════════════════════
--  4. user_subscriptions (history ledger)
-- ═══════════════════════════════════════════════════════════════════════════
create table if not exists public.user_subscriptions (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references auth.users(id) on delete cascade,
  plan_id    text not null,
  starts_at  timestamptz not null default now(),
  ends_at    timestamptz not null,
  source     text not null default 'payment',
  payment_id uuid references public.payments(id) on delete set null,
  created_at timestamptz not null default now()
);

alter table public.user_subscriptions add column if not exists starts_at timestamptz default now();
alter table public.user_subscriptions add column if not exists ends_at timestamptz;
alter table public.user_subscriptions add column if not exists source text default 'payment';
alter table public.user_subscriptions add column if not exists payment_id uuid;
alter table public.user_subscriptions add column if not exists created_at timestamptz default now();

create index if not exists user_subscriptions_user_idx
  on public.user_subscriptions (user_id, ends_at desc);
create index if not exists user_subscriptions_ends_idx
  on public.user_subscriptions (ends_at desc);

-- ═══════════════════════════════════════════════════════════════════════════
--  5. updated_at helper
-- ═══════════════════════════════════════════════════════════════════════════
create or replace function public.ather_touch_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists trg_premium_plans_touch on public.premium_plans;
create trigger trg_premium_plans_touch
  before update on public.premium_plans
  for each row execute function public.ather_touch_updated_at();

drop trigger if exists trg_payments_touch on public.payments;
create trigger trg_payments_touch
  before update on public.payments
  for each row execute function public.ather_touch_updated_at();

drop trigger if exists trg_promocodes_touch on public.promocodes;
create trigger trg_promocodes_touch
  before update on public.promocodes
  for each row execute function public.ather_touch_updated_at();

-- ═══════════════════════════════════════════════════════════════════════════
--  6. profiles.is_premium synchronization
-- ═══════════════════════════════════════════════════════════════════════════
alter table if exists public.profiles
  add column if not exists is_premium boolean not null default false;

create or replace function public.sync_profile_premium()
returns trigger
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
begin
  if tg_op = 'DELETE' then
    update public.profiles set is_premium = false where id = old.user_id;
    return old;
  end if;

  update public.profiles
     set is_premium = (new.premium_until is not null and new.premium_until > now())
                      or (new.premium_until is null and coalesce(new.is_premium, false))
   where id = new.user_id;

  return new;
end;
$$;

drop trigger if exists trg_user_roles_sync_premium on public.user_roles;
create trigger trg_user_roles_sync_premium
  after insert or update of is_premium, premium_until or delete on public.user_roles
  for each row execute function public.sync_profile_premium();

create or replace function public.sync_premium_profiles()
returns integer
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_count integer := 0;
begin
  update public.profiles p
     set is_premium = (r.premium_until is not null and r.premium_until > now())
                      or (r.premium_until is null and coalesce(r.is_premium, false))
    from public.user_roles r
   where p.id = r.user_id
     and p.is_premium is distinct from (
       (r.premium_until is not null and r.premium_until > now())
       or (r.premium_until is null and coalesce(r.is_premium, false))
     );

  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

-- Backfill existing statuses once.
select public.sync_premium_profiles();

create index if not exists user_roles_premium_until_idx
  on public.user_roles (premium_until)
  where is_premium = true;

-- ═══════════════════════════════════════════════════════════════════════════
--  7. RPC: validate_promocode
-- ═══════════════════════════════════════════════════════════════════════════
drop function if exists public.validate_promocode(text, text);

create function public.validate_promocode(p_code text, p_plan_id text)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_uid        uuid := auth.uid();
  v_plan       public.premium_plans%rowtype;
  v_promo      public.promocodes%rowtype;
  v_discount   integer := 0;
  v_final      integer := 0;
  v_bonus      integer := 0;
  v_code       text := upper(trim(coalesce(p_code, '')));
begin
  if v_uid is null then
    return jsonb_build_object('valid', false, 'error', 'Требуется авторизация');
  end if;

  if v_code = '' then
    return jsonb_build_object('valid', false, 'error', 'Введите промокод');
  end if;

  select * into v_plan
    from public.premium_plans
   where id = p_plan_id and is_active = true;

  if not found then
    return jsonb_build_object('valid', false, 'error', 'Тариф не найден');
  end if;

  select * into v_promo
    from public.promocodes
   where upper(code) = v_code;

  if not found then
    return jsonb_build_object('valid', false, 'error', 'Промокод не найден');
  end if;

  if v_promo.is_active is not true then
    return jsonb_build_object('valid', false, 'error', 'Промокод отключён');
  end if;

  if v_promo.valid_from is not null and v_promo.valid_from > now() then
    return jsonb_build_object('valid', false, 'error', 'Промокод ещё не активен');
  end if;

  if v_promo.valid_until is not null and v_promo.valid_until < now() then
    return jsonb_build_object('valid', false, 'error', 'Срок действия промокода истёк');
  end if;

  if v_promo.max_uses is not null and v_promo.used_count >= v_promo.max_uses then
    return jsonb_build_object('valid', false, 'error', 'Лимит использований исчерпан');
  end if;

  if exists (
    select 1 from public.promocode_uses
     where promocode_id = v_promo.id and user_id = v_uid
  ) then
    return jsonb_build_object('valid', false, 'error', 'Вы уже использовали этот промокод');
  end if;

  case v_promo.kind
    when 'free_days' then
      v_final := 0;
      v_bonus := greatest(coalesce(v_promo.bonus_days, 0), 0);
    when 'bonus' then
      v_final := greatest(coalesce(v_plan.price_rub, 0), 0);
      v_bonus := greatest(coalesce(v_promo.bonus_days, 0), 0);
    else
      v_discount := least(greatest(coalesce(v_promo.discount_percent, 0), 0), 100);
      v_final := round(greatest(coalesce(v_plan.price_rub, 0), 0) * (100 - v_discount) / 100.0)::integer;
      v_bonus := 0;
  end case;

  return jsonb_build_object(
    'valid', true,
    'promo_id', v_promo.id,
    'code', v_promo.code,
    'kind', v_promo.kind,
    'discount_percent', v_discount,
    'bonus_days', v_bonus,
    'plan_id', v_plan.id,
    'plan_name', v_plan.name,
    'original_price', v_plan.price_rub,
    'final_price', greatest(v_final, 0),
    'currency', 'RUB'
  );
end;
$$;

revoke all on function public.validate_promocode(text, text) from public;
grant execute on function public.validate_promocode(text, text) to authenticated, service_role;

-- ═══════════════════════════════════════════════════════════════════════════
--  8. RPC: consume_promocode (internal, service_role / security definer)
-- ═══════════════════════════════════════════════════════════════════════════
drop function if exists public.consume_promocode(text, uuid, uuid);

create function public.consume_promocode(
  p_code       text,
  p_user_id    uuid,
  p_payment_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_promo public.promocodes%rowtype;
  v_new_used integer;
  v_code text := upper(trim(coalesce(p_code, '')));
begin
  select * into v_promo
    from public.promocodes
   where upper(code) = v_code
   for update;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'promo_not_found');
  end if;

  if v_promo.is_active is not true then
    return jsonb_build_object('ok', false, 'error', 'promo_inactive');
  end if;

  if v_promo.valid_from is not null and v_promo.valid_from > now() then
    return jsonb_build_object('ok', false, 'error', 'promo_not_started');
  end if;

  if v_promo.valid_until is not null and v_promo.valid_until < now() then
    return jsonb_build_object('ok', false, 'error', 'promo_expired');
  end if;

  if v_promo.max_uses is not null and v_promo.used_count >= v_promo.max_uses then
    return jsonb_build_object('ok', false, 'error', 'promo_exhausted');
  end if;

  if exists (
    select 1 from public.promocode_uses
     where promocode_id = v_promo.id and user_id = p_user_id
  ) then
    return jsonb_build_object('ok', false, 'error', 'promo_already_used');
  end if;

  begin
    insert into public.promocode_uses (promocode_id, user_id, payment_id)
    values (v_promo.id, p_user_id, p_payment_id);
  exception when unique_violation then
    return jsonb_build_object('ok', false, 'error', 'promo_already_used');
  end;

  v_new_used := coalesce(v_promo.used_count, 0) + 1;

  update public.promocodes
     set used_count = v_new_used,
         is_active = case
                       when v_promo.max_uses is not null and v_new_used >= v_promo.max_uses
                       then false
                       else v_promo.is_active
                     end
   where id = v_promo.id;

  return jsonb_build_object(
    'ok', true,
    'promo_id', v_promo.id,
    'kind', v_promo.kind,
    'bonus_days', case
                    when v_promo.kind in ('bonus', 'free_days')
                    then greatest(coalesce(v_promo.bonus_days, 0), 0)
                    else 0
                  end,
    'used_count', v_new_used
  );
end;
$$;

revoke all on function public.consume_promocode(text, uuid, uuid) from public;
grant execute on function public.consume_promocode(text, uuid, uuid) to service_role;

-- ═══════════════════════════════════════════════════════════════════════════
--  9. RPC: grant_premium (internal, service_role only)
-- ═══════════════════════════════════════════════════════════════════════════
drop function if exists public.grant_premium(uuid, text, uuid, text, integer, integer);

create function public.grant_premium(
  p_user_id        uuid,
  p_plan_id        text,
  p_payment_id     uuid default null,
  p_source         text default 'payment',
  p_bonus_days     integer default 0,
  p_days_override  integer default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_plan       public.premium_plans%rowtype;
  v_until      timestamptz;
  v_base       timestamptz;
  v_days       integer;
  v_start      timestamptz;
  v_sub_id     uuid;
  v_source     text;
begin
  if p_user_id is null then
    raise exception 'user_id_required';
  end if;

  select * into v_plan
    from public.premium_plans
   where id = p_plan_id;

  if not found then
    raise exception 'plan_not_found';
  end if;

  v_days := greatest(
    coalesce(nullif(p_days_override, 0), v_plan.duration_days) + greatest(coalesce(p_bonus_days, 0), 0),
    1
  );

  select premium_until into v_until
    from public.user_roles
   where user_id = p_user_id
   for update;

  v_base := greatest(now(), coalesce(v_until, now()));
  v_start := now();
  v_until := v_base + make_interval(days => v_days);

  v_source := case
                when p_source in ('payment', 'promo', 'admin', 'family') then p_source
                else 'admin'
              end;

  insert into public.user_roles (user_id, is_premium, premium_until, created_at, updated_at)
  values (p_user_id, true, v_until, now(), now())
  on conflict (user_id) do update
    set is_premium    = true,
        premium_until = excluded.premium_until,
        updated_at    = now();

  insert into public.user_subscriptions
    (user_id, plan_id, starts_at, ends_at, source, payment_id)
  values
    (p_user_id, p_plan_id, v_start, v_until, v_source, p_payment_id)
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

revoke all on function public.grant_premium(uuid, text, uuid, text, integer, integer) from public;
grant execute on function public.grant_premium(uuid, text, uuid, text, integer, integer) to service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 10. RPC: redeem_free_promo (client, 0 ₽ / free_days)
-- ═══════════════════════════════════════════════════════════════════════════
drop function if exists public.redeem_free_promo(text, text);

create function public.redeem_free_promo(p_code text, p_plan_id text)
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
    raise exception 'not_authenticated';
  end if;

  v_check := public.validate_promocode(p_code, p_plan_id);

  if coalesce((v_check->>'valid')::boolean, false) is not true then
    raise exception '%', coalesce(v_check->>'error', 'promo_invalid');
  end if;

  if coalesce((v_check->>'final_price')::integer, 1) <> 0 then
    raise exception 'promo_is_not_free';
  end if;

  select * into v_promo
    from public.promocodes
   where id = (v_check->>'promo_id')::uuid
   for update;

  if not found then
    raise exception 'promo_not_found';
  end if;

  insert into public.payments
    (user_id, plan_id, amount_rub, currency, status, provider, provider_payment_id, promo_code, promo_id)
  values
    (v_uid, p_plan_id, 0, 'RUB', 'success', 'promo', 'promo:' || gen_random_uuid()::text,
     v_promo.code, v_promo.id)
  returning id into v_payment_id;

  v_consume := public.consume_promocode(v_promo.code, v_uid, v_payment_id);

  if coalesce((v_consume->>'ok')::boolean, false) is not true then
    raise exception '%', coalesce(v_consume->>'error', 'promo_consume_failed');
  end if;

  if v_promo.kind = 'free_days' then
    v_days := greatest(coalesce(v_promo.bonus_days, 0), 0);
    v_grant := public.grant_premium(v_uid, p_plan_id, v_payment_id, 'promo', 0, v_days);
  else
    v_grant := public.grant_premium(v_uid, p_plan_id, v_payment_id, 'promo', 0, null);
  end if;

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

revoke all on function public.redeem_free_promo(text, text) from public;
grant execute on function public.redeem_free_promo(text, text) to authenticated, service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 11. RPC: finalize_payment (webhook, service_role only)
-- ═══════════════════════════════════════════════════════════════════════════
drop function if exists public.finalize_payment(uuid, text, numeric, jsonb);

create function public.finalize_payment(
  p_payment_id     uuid,
  p_transaction_id text default null,
  p_amount         numeric default null,
  p_raw            jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_payment      public.payments%rowtype;
  v_promo        jsonb;
  v_bonus        integer := 0;
  v_grant        jsonb;
  v_username     text;
  v_full_name    text;
  v_existing_tx  uuid;
begin
  select * into v_payment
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

  if v_payment.status <> 'pending' then
    return jsonb_build_object(
      'ok', false,
      'error', 'invalid_payment_status',
      'status', v_payment.status
    );
  end if;

  if p_amount is not null and (p_amount + 0.99) < v_payment.amount_rub then
    update public.payments
       set status = 'amount_mismatch',
           raw_webhook = coalesce(p_raw, '{}'::jsonb)
     where id = v_payment.id;

    return jsonb_build_object(
      'ok', false,
      'error', 'amount_mismatch',
      'expected', v_payment.amount_rub,
      'received', p_amount
    );
  end if;

  if p_transaction_id is not null and trim(p_transaction_id) <> '' then
    select id into v_existing_tx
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
         provider_transaction_id = nullif(trim(coalesce(p_transaction_id, '')), ''),
         raw_webhook = coalesce(p_raw, '{}'::jsonb)
   where id = v_payment.id;

  if v_payment.promo_code is not null and trim(v_payment.promo_code) <> '' then
    v_promo := public.consume_promocode(v_payment.promo_code, v_payment.user_id, v_payment.id);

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

revoke all on function public.finalize_payment(uuid, text, numeric, jsonb) from public;
grant execute on function public.finalize_payment(uuid, text, numeric, jsonb) to service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 12. RPC: get_user_limits (client)
-- ═══════════════════════════════════════════════════════════════════════════
drop function if exists public.get_user_limits(uuid);

create function public.get_user_limits(p_user_id uuid default null)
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
  -- Never trust a client-supplied user id: limits are always for the JWT owner.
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

  v_is_premium := (v_until is not null and v_until > now())
                  or (v_until is null and coalesce(v_is_premium, false));

  if v_is_premium is not true then
    v_is_premium := false;
  end if;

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
grant execute on function public.get_user_limits(uuid) to authenticated, service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 13. RPC: expire_premium_subscriptions (pg_cron / service_role)
-- ═══════════════════════════════════════════════════════════════════════════
drop function if exists public.expire_premium_subscriptions();

create function public.expire_premium_subscriptions()
returns integer
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_count integer := 0;
begin
  update public.user_roles
     set is_premium = false,
         updated_at = now()
   where is_premium = true
     and premium_until is not null
     and premium_until <= now();

  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

revoke all on function public.expire_premium_subscriptions() from public;
grant execute on function public.expire_premium_subscriptions() to service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 14. RLS + grants
-- ═══════════════════════════════════════════════════════════════════════════
alter table public.premium_plans        enable row level security;
alter table public.payments             enable row level security;
alter table public.promocodes           enable row level security;
alter table public.promocode_uses       enable row level security;
alter table public.user_subscriptions   enable row level security;

-- premium_plans: active plans are public; admins see disabled ones too.
drop policy if exists premium_plans_select_active on public.premium_plans;
drop policy if exists premium_plans_select_admin on public.premium_plans;
create policy premium_plans_select_active
  on public.premium_plans
  for select
  to anon, authenticated
  using (is_active = true);
create policy premium_plans_select_admin
  on public.premium_plans
  for select
  to authenticated
  using (public.is_admin());

-- payments: own rows only (admins may inspect).
drop policy if exists payments_select_own_or_admin on public.payments;
create policy payments_select_own_or_admin
  on public.payments
  for select
  to authenticated
  using (user_id = auth.uid() or public.is_admin());

-- promocodes: admins only. Clients receive validation via RPC.
drop policy if exists promocodes_select_admin on public.promocodes;
create policy promocodes_select_admin
  on public.promocodes
  for select
  to authenticated
  using (public.is_admin());

-- promocode_uses: own usage history + admins.
drop policy if exists promocode_uses_select_own_or_admin on public.promocode_uses;
create policy promocode_uses_select_own_or_admin
  on public.promocode_uses
  for select
  to authenticated
  using (user_id = auth.uid() or public.is_admin());

-- user_subscriptions: own ledger + admins.
drop policy if exists user_subscriptions_select_own on public.user_subscriptions;
drop policy if exists user_subscriptions_select_own_or_admin on public.user_subscriptions;
create policy user_subscriptions_select_own_or_admin
  on public.user_subscriptions
  for select
  to authenticated
  using (user_id = auth.uid() or public.is_admin());

-- Read grants. Write access is intentionally absent for clients.
grant select on public.premium_plans      to anon, authenticated;
grant select on public.payments           to authenticated;
grant select on public.promocodes         to authenticated;
grant select on public.promocode_uses     to authenticated;
grant select on public.user_subscriptions to authenticated;

revoke insert, update, delete on public.premium_plans      from anon, authenticated;
revoke insert, update, delete on public.payments           from anon, authenticated;
revoke insert, update, delete on public.promocodes         from anon, authenticated;
revoke insert, update, delete on public.promocode_uses     from anon, authenticated;
revoke insert, update, delete on public.user_subscriptions from anon, authenticated;

grant all on public.premium_plans      to service_role;
grant all on public.payments           to service_role;
grant all on public.promocodes         to service_role;
grant all on public.promocode_uses     to service_role;
grant all on public.user_subscriptions to service_role;

revoke all on function public.ather_touch_updated_at() from public;
revoke all on function public.sync_profile_premium() from public;
revoke all on function public.sync_premium_profiles() from public;
grant execute on function public.sync_premium_profiles() to service_role;

commit;

-- Ask PostgREST to refresh its schema cache (no-op on plain Postgres).
notify pgrst, 'reload schema';
