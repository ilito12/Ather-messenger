-- ============================================================================
--  Ather Messenger — Step 1 healing script
--
--  Fixes:
--    * moderation_log.actor_id (legacy) + moderator_id synchronization;
--    * user_roles unique key for PostgREST maybeSingle();
--    * premium_plans / payments / promocodes / promocode_uses columns
--      required by create-payment and donatex-webhook;
--    * RPC: validate_promocode, redeem_free_promo, get_user_limits,
--      consume_promocode, grant_premium, finalize_payment,
--      apply_payment_success, expire_premium_subscriptions;
--    * RLS for user_roles, profiles, moderation_log and billing tables.
--
--  Safe to run repeatedly. Can be pasted into Supabase SQL Editor or applied
--  as a migration.
-- ============================================================================

begin;

create extension if not exists pgcrypto;

-- ═══════════════════════════════════════════════════════════════════════════
--  1. user_roles
-- ═══════════════════════════════════════════════════════════════════════════
create table if not exists public.user_roles (
  user_id       uuid primary key references auth.users(id) on delete cascade,
  role          text not null default 'user',
  is_premium    boolean not null default false,
  premium_until timestamptz,
  is_banned     boolean not null default false,
  ban_until     timestamptz,
  ban_reason    text,
  banned_by     uuid,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

alter table public.user_roles add column if not exists role text;
alter table public.user_roles add column if not exists is_premium boolean;
alter table public.user_roles add column if not exists premium_until timestamptz;
alter table public.user_roles add column if not exists is_banned boolean;
alter table public.user_roles add column if not exists ban_until timestamptz;
alter table public.user_roles add column if not exists ban_reason text;
alter table public.user_roles add column if not exists banned_by uuid;
alter table public.user_roles add column if not exists created_at timestamptz;
alter table public.user_roles add column if not exists updated_at timestamptz;

alter table public.user_roles alter column role set default 'user';
alter table public.user_roles alter column is_premium set default false;
alter table public.user_roles alter column is_banned set default false;
alter table public.user_roles alter column created_at set default now();
alter table public.user_roles alter column updated_at set default now();

update public.user_roles set role = 'user' where role is null;
update public.user_roles set is_premium = false where is_premium is null;
update public.user_roles set is_banned = false where is_banned is null;
update public.user_roles set created_at = now() where created_at is null;
update public.user_roles set updated_at = now() where updated_at is null;

-- A null user_id cannot be used by PostgREST and is not a valid role row.
delete from public.user_roles where user_id is null;

-- Keep the newest row per user before creating the unique index.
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
--  2. role helpers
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

-- ═══════════════════════════════════════════════════════════════════════════
--  3. moderation_log
-- ═══════════════════════════════════════════════════════════════════════════
create table if not exists public.moderation_log (
  id            bigserial primary key,
  action        text not null,
  target_user   uuid,
  moderator_id  uuid,
  chat_id       uuid,
  message_id    uuid,
  details       jsonb not null default '{}'::jsonb,
  created_at    timestamptz not null default now()
);

alter table public.moderation_log add column if not exists action text;
alter table public.moderation_log add column if not exists target_user uuid;
alter table public.moderation_log add column if not exists moderator_id uuid;
alter table public.moderation_log add column if not exists actor_id uuid;
alter table public.moderation_log add column if not exists chat_id uuid;
alter table public.moderation_log add column if not exists message_id uuid;
alter table public.moderation_log add column if not exists details jsonb;
alter table public.moderation_log add column if not exists created_at timestamptz;

alter table public.moderation_log alter column details set default '{}'::jsonb;
alter table public.moderation_log alter column created_at set default now();

update public.moderation_log set details = '{}'::jsonb where details is null;
update public.moderation_log set created_at = now() where created_at is null;

-- Legacy deployments wrote actor_id; current code writes moderator_id.
update public.moderation_log
   set actor_id = moderator_id
 where actor_id is null
   and moderator_id is not null;

update public.moderation_log
   set moderator_id = actor_id
 where moderator_id is null
   and actor_id is not null;

create or replace function public.sync_moderation_log_actor()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'UPDATE' then
    if new.moderator_id is distinct from old.moderator_id then
      new.actor_id := new.moderator_id;
    elsif new.actor_id is distinct from old.actor_id then
      new.moderator_id := new.actor_id;
    end if;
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

drop trigger if exists trg_moderation_log_actor on public.moderation_log;
create trigger trg_moderation_log_actor
  before insert or update on public.moderation_log
  for each row execute function public.sync_moderation_log_actor();

create index if not exists moderation_log_created_idx
  on public.moderation_log (created_at desc);

create index if not exists moderation_log_target_idx
  on public.moderation_log (target_user, created_at desc);

create index if not exists moderation_log_moderator_idx
  on public.moderation_log (moderator_id, created_at desc);

create index if not exists moderation_log_actor_idx
  on public.moderation_log (actor_id, created_at desc);

-- ═══════════════════════════════════════════════════════════════════════════
--  4. premium_plans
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
alter table public.premium_plans add column if not exists features jsonb;
alter table public.premium_plans add column if not exists is_active boolean;
alter table public.premium_plans add column if not exists sort_order integer;
alter table public.premium_plans add column if not exists created_at timestamptz;
alter table public.premium_plans add column if not exists updated_at timestamptz;

-- Legacy columns that exist in the current cloud schema.
alter table public.premium_plans add column if not exists tier text;
alter table public.premium_plans add column if not exists max_members integer default 1;
alter table public.premium_plans add column if not exists feature jsonb default '{}'::jsonb;

alter table public.premium_plans alter column features set default '{}'::jsonb;
alter table public.premium_plans alter column is_active set default true;
alter table public.premium_plans alter column sort_order set default 0;
alter table public.premium_plans alter column created_at set default now();
alter table public.premium_plans alter column updated_at set default now();

update public.premium_plans set features = '{}'::jsonb where features is null;
update public.premium_plans set is_active = true where is_active is null;
update public.premium_plans set sort_order = 0 where sort_order is null;
update public.premium_plans set created_at = now() where created_at is null;
update public.premium_plans set updated_at = now() where updated_at is null;
update public.premium_plans set kind = 'month' where kind is null or kind = '';
update public.premium_plans
   set tier = case kind
                when 'school' then 'school'
                when 'year'   then 'year'
                when 'family' then 'family'
                else 'standard'
              end
 where tier is null or tier = '';
update public.premium_plans set max_members = 1 where max_members is null;
update public.premium_plans set feature = '{}'::jsonb where feature is null;

with ranked as (
  select
    ctid,
    row_number() over (
      partition by id
      order by updated_at desc nulls last, created_at desc nulls last, ctid desc
    ) as rn
  from public.premium_plans
)
delete from public.premium_plans p
using ranked r
where p.ctid = r.ctid
  and r.rn > 1;

create unique index if not exists premium_plans_id_uq
  on public.premium_plans (id);

-- The current cloud row for "school" has price 0. Payments require a real
-- amount, so the four public tariffs are normalized here.
insert into public.premium_plans
  (
    id, name, description, price_rub, duration_days, kind, badge, tier,
    max_members, features, feature, is_active, sort_order
  )
values
  (
    'school', 'Школьный',
    'Для школьников и студентов: все основные функции Premium.',
    49, 30, 'school', 'УЧЁБА', 'school', 1,
    jsonb_build_object(
      'max_file_mb', 2048, 'max_folders', 999, 'max_pins', 20,
      'can_import_stickers', 999, 'can_translate', true,
      'can_voice_input', true, 'can_custom_fonts', true,
      'can_video_bg', true, 'cloud_storage_mb', 10240,
      'max_feed_video_sec', 600
    ),
    '{}'::jsonb, true, 1
  ),
  (
    'monthly', 'Месяц',
    'Premium на 30 дней. Продлевается только после новой оплаты.',
    149, 30, 'month', null, 'standard', 1,
    jsonb_build_object(
      'max_file_mb', 2048, 'max_folders', 999, 'max_pins', 20,
      'can_import_stickers', 999, 'can_translate', true,
      'can_voice_input', true, 'can_custom_fonts', true,
      'can_video_bg', true, 'cloud_storage_mb', 10240,
      'max_feed_video_sec', 600
    ),
    '{}'::jsonb, true, 2
  ),
  (
    'yearly', 'Год',
    'Premium на год. Выгоднее месячной подписки на 44%.',
    999, 365, 'year', 'ВЫГОДНО', 'year', 1,
    jsonb_build_object(
      'max_file_mb', 2048, 'max_folders', 999, 'max_pins', 20,
      'can_import_stickers', 999, 'can_translate', true,
      'can_voice_input', true, 'can_custom_fonts', true,
      'can_video_bg', true, 'cloud_storage_mb', 10240,
      'max_feed_video_sec', 600
    ),
    '{}'::jsonb, true, 3
  ),
  (
    'family', 'Семья',
    'Premium для семьи на 30 дней.',
    199, 30, 'family', 'СЕМЬЯ', 'family', 4,
    jsonb_build_object(
      'max_file_mb', 2048, 'max_folders', 999, 'max_pins', 20,
      'can_import_stickers', 999, 'can_translate', true,
      'can_voice_input', true, 'can_custom_fonts', true,
      'can_video_bg', true, 'cloud_storage_mb', 10240,
      'max_feed_video_sec', 600, 'max_family_members', 5
    ),
    '{}'::jsonb, true, 4
  )
on conflict (id) do update
  set name          = excluded.name,
      description   = excluded.description,
      price_rub     = excluded.price_rub,
      duration_days = excluded.duration_days,
      kind          = excluded.kind,
      badge         = excluded.badge,
      tier          = excluded.tier,
      max_members   = excluded.max_members,
      features      = coalesce(premium_plans.features, '{}'::jsonb) || excluded.features,
      feature       = excluded.feature,
      is_active     = excluded.is_active,
      sort_order    = excluded.sort_order,
      updated_at    = now();

-- ═══════════════════════════════════════════════════════════════════════════
--  5. payments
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

alter table public.payments add column if not exists currency text;
alter table public.payments add column if not exists provider text;
alter table public.payments add column if not exists provider_payment_id text;
alter table public.payments add column if not exists provider_transaction_id text;
alter table public.payments add column if not exists promo_code text;
alter table public.payments add column if not exists promo_id uuid;
alter table public.payments add column if not exists paid_at timestamptz;
alter table public.payments add column if not exists raw_webhook jsonb;
alter table public.payments add column if not exists updated_at timestamptz;

alter table public.payments alter column currency set default 'RUB';
alter table public.payments alter column provider set default 'donatex';
alter table public.payments alter column status set default 'pending';
alter table public.payments alter column raw_webhook set default '{}'::jsonb;
alter table public.payments alter column created_at set default now();
alter table public.payments alter column updated_at set default now();

update public.payments set currency = 'RUB' where currency is null;
update public.payments set provider = 'donatex' where provider is null;
update public.payments
   set status = lower(trim(status))
 where status is not null
   and status <> lower(trim(status));
update public.payments set status = 'pending' where status is null or trim(status) = '';
update public.payments set created_at = now() where created_at is null;
update public.payments set updated_at = now() where updated_at is null;

-- Webhook writes "amount_mismatch"; old installations may have a stricter
-- status check. Replace it with the complete lifecycle.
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

create index if not exists payments_user_created_idx
  on public.payments (user_id, created_at desc);

create index if not exists payments_status_created_idx
  on public.payments (status, created_at desc);

create index if not exists payments_plan_idx
  on public.payments (plan_id);

-- Do not fail the whole healing script if historical duplicate provider ids
-- exist. finalize_payment still checks transaction reuse at runtime.
do $$
begin
  begin
    create unique index if not exists payments_provider_payment_uq
      on public.payments (provider_payment_id)
      where provider_payment_id is not null;
  exception when unique_violation then
    raise notice 'payments_provider_payment_uq skipped: duplicate provider_payment_id';
  end;

  begin
    create unique index if not exists payments_provider_transaction_uq
      on public.payments (provider_transaction_id)
      where provider_transaction_id is not null;
  exception when unique_violation then
    raise notice 'payments_provider_transaction_uq skipped: duplicate provider_transaction_id';
  end;
end $$;

-- ═══════════════════════════════════════════════════════════════════════════
--  6. promocodes + promocode_uses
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

alter table public.promocodes add column if not exists kind text;
alter table public.promocodes add column if not exists discount_percent integer;
alter table public.promocodes add column if not exists bonus_days integer;
alter table public.promocodes add column if not exists max_uses integer;
alter table public.promocodes add column if not exists used_count integer;
alter table public.promocodes add column if not exists is_active boolean;
alter table public.promocodes add column if not exists valid_from timestamptz;
alter table public.promocodes add column if not exists valid_until timestamptz;
alter table public.promocodes add column if not exists created_by uuid;
alter table public.promocodes add column if not exists created_at timestamptz;
alter table public.promocodes add column if not exists updated_at timestamptz;

alter table public.promocodes alter column kind set default 'discount';
alter table public.promocodes alter column discount_percent set default 0;
alter table public.promocodes alter column bonus_days set default 0;
alter table public.promocodes alter column used_count set default 0;
alter table public.promocodes alter column is_active set default true;
alter table public.promocodes alter column valid_from set default now();
alter table public.promocodes alter column created_at set default now();
alter table public.promocodes alter column updated_at set default now();

update public.promocodes set kind = 'discount' where kind is null or kind = '';
update public.promocodes
   set kind = lower(trim(kind))
 where kind is not null
   and kind <> lower(trim(kind));
update public.promocodes set discount_percent = 0 where discount_percent is null;
update public.promocodes set bonus_days = 0 where bonus_days is null;
update public.promocodes set used_count = 0 where used_count is null;
update public.promocodes set is_active = true where is_active is null;
update public.promocodes set valid_from = coalesce(created_at, now()) where valid_from is null;
update public.promocodes set created_at = now() where created_at is null;
update public.promocodes set updated_at = now() where updated_at is null;

-- Legacy columns type/value can be NOT NULL on old installations.
do $$
begin
  if exists (
    select 1 from information_schema.columns
     where table_schema = 'public'
       and table_name = 'promocodes'
       and column_name = 'type'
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
     where table_schema = 'public'
       and table_name = 'promocodes'
       and column_name = 'value'
  ) then
    execute 'alter table public.promocodes alter column value drop not null';
  end if;
end $$;

create table if not exists public.promocode_uses (
  id           uuid primary key default gen_random_uuid(),
  promocode_id uuid not null references public.promocodes(id) on delete cascade,
  user_id      uuid not null references auth.users(id) on delete cascade,
  payment_id   uuid references public.payments(id) on delete set null,
  used_at      timestamptz not null default now()
);

alter table public.promocode_uses add column if not exists payment_id uuid;
alter table public.promocode_uses add column if not exists used_at timestamptz;

alter table public.promocode_uses alter column used_at set default now();
update public.promocode_uses set used_at = now() where used_at is null;

-- Normalize duplicate promo codes before creating the unique index.
drop index if exists public.promocodes_code_upper_uq;
drop index if exists public.promocode_uses_promo_user_uq;

do $$
declare
  r record;
  v_keep uuid;
  v_drop uuid[];
begin
  for r in
    select
      upper(code) as code_upper,
      array_agg(
        id
        order by coalesce(used_count, 0) desc,
                 coalesce(created_at, now()) asc,
                 id
      ) as ids
    from public.promocodes
    where code is not null
    group by upper(code)
    having count(*) > 1
  loop
    v_keep := r.ids[1];
    v_drop := r.ids[2:array_length(r.ids, 1)];

    update public.promocode_uses
       set promocode_id = v_keep
     where promocode_id = any (v_drop);

    delete from public.promocodes where id = any (v_drop);
  end loop;
end $$;

delete from public.promocode_uses a
using public.promocode_uses b
where a.promocode_id = b.promocode_id
  and a.user_id = b.user_id
  and a.ctid > b.ctid;

create unique index if not exists promocodes_code_upper_uq
  on public.promocodes (upper(code));

create index if not exists promocodes_active_idx
  on public.promocodes (is_active, valid_until);

create unique index if not exists promocode_uses_promo_user_uq
  on public.promocode_uses (promocode_id, user_id);

create index if not exists promocode_uses_user_idx
  on public.promocode_uses (user_id, used_at desc);

-- ═══════════════════════════════════════════════════════════════════════════
--  7. user_subscriptions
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

alter table public.user_subscriptions add column if not exists starts_at timestamptz;
alter table public.user_subscriptions add column if not exists ends_at timestamptz;
alter table public.user_subscriptions add column if not exists source text;
alter table public.user_subscriptions add column if not exists payment_id uuid;
alter table public.user_subscriptions add column if not exists created_at timestamptz;

alter table public.user_subscriptions alter column starts_at set default now();
alter table public.user_subscriptions alter column source set default 'payment';
alter table public.user_subscriptions alter column created_at set default now();

update public.user_subscriptions set starts_at = now() where starts_at is null;
update public.user_subscriptions set source = 'payment' where source is null;
update public.user_subscriptions set created_at = now() where created_at is null;

create index if not exists user_subscriptions_user_idx
  on public.user_subscriptions (user_id, ends_at desc);

create index if not exists user_subscriptions_ends_idx
  on public.user_subscriptions (ends_at desc);

-- ═══════════════════════════════════════════════════════════════════════════
--  8. profiles
-- ═══════════════════════════════════════════════════════════════════════════
alter table if exists public.profiles
  add column if not exists is_premium boolean not null default false;

alter table if exists public.profiles
  add column if not exists last_seen timestamptz;

-- Public profile rows stay readable by authenticated users: search, chats and
-- user cards depend on it. Only the owner or an admin may modify a row.
alter table public.profiles enable row level security;

do $$
declare
  r record;
begin
  for r in
    select policyname
      from pg_policies
     where schemaname = 'public'
       and tablename = 'profiles'
  loop
    execute format('drop policy if exists %I on public.profiles', r.policyname);
  end loop;
end $$;

create policy profiles_select_authenticated
  on public.profiles
  for select
  to authenticated
  using (true);

create policy profiles_insert_self_or_admin
  on public.profiles
  for insert
  to authenticated
  with check (id = auth.uid() or public.is_admin());

create policy profiles_update_self_or_admin
  on public.profiles
  for update
  to authenticated
  using (id = auth.uid() or public.is_admin())
  with check (id = auth.uid() or public.is_admin());

create policy profiles_delete_admin
  on public.profiles
  for delete
  to authenticated
  using (public.is_admin());

-- ═══════════════════════════════════════════════════════════════════════════
--  9. RLS: rewrite the policies for managed tables
-- ═══════════════════════════════════════════════════════════════════════════
alter table public.user_roles          enable row level security;
alter table public.moderation_log      enable row level security;
alter table public.premium_plans       enable row level security;
alter table public.payments            enable row level security;
alter table public.promocodes          enable row level security;
alter table public.promocode_uses      enable row level security;
alter table public.user_subscriptions  enable row level security;

do $$
declare
  r record;
begin
  for r in
    select tablename, policyname
      from pg_policies
     where schemaname = 'public'
       and tablename in (
         'user_roles', 'moderation_log', 'premium_plans', 'payments',
         'promocodes', 'promocode_uses', 'user_subscriptions'
       )
  loop
    execute format(
      'drop policy if exists %I on public.%I',
      r.policyname,
      r.tablename
    );
  end loop;
end $$;

create policy user_roles_select_own_or_admin
  on public.user_roles
  for select
  to authenticated
  using (user_id = auth.uid() or public.is_admin());

create policy user_roles_root_write
  on public.user_roles
  for all
  to authenticated
  using (public.is_root())
  with check (public.is_root());

create policy moderation_log_select_admins
  on public.moderation_log
  for select
  to authenticated
  using (public.is_admin());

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

create policy payments_select_own_or_admin
  on public.payments
  for select
  to authenticated
  using (user_id = auth.uid() or public.is_admin());

create policy promocodes_select_admin
  on public.promocodes
  for select
  to authenticated
  using (public.is_admin());

create policy promocode_uses_select_own_or_admin
  on public.promocode_uses
  for select
  to authenticated
  using (user_id = auth.uid() or public.is_admin());

create policy user_subscriptions_select_own_or_admin
  on public.user_subscriptions
  for select
  to authenticated
  using (user_id = auth.uid() or public.is_admin());

-- ═══════════════════════════════════════════════════════════════════════════
-- 10. updated_at trigger helper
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

drop trigger if exists trg_user_roles_touch on public.user_roles;
create trigger trg_user_roles_touch
  before update on public.user_roles
  for each row execute function public.ather_touch_updated_at();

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
-- 11. profiles.is_premium synchronization
-- ═══════════════════════════════════════════════════════════════════════════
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
     set is_premium =
       (new.premium_until is not null and new.premium_until > now())
       or (new.premium_until is null and coalesce(new.is_premium, false))
   where id = new.user_id;

  return new;
end;
$$;

drop trigger if exists trg_user_roles_sync_premium on public.user_roles;
create trigger trg_user_roles_sync_premium
  after insert or update of is_premium, premium_until or delete
  on public.user_roles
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
     set is_premium =
       (r.premium_until is not null and r.premium_until > now())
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

-- ═══════════════════════════════════════════════════════════════════════════
-- 12. Drop old RPC signatures before recreating them
-- ═══════════════════════════════════════════════════════════════════════════
drop function if exists public.validate_promocode(text);
drop function if exists public.validate_promocode(text, text);

drop function if exists public.consume_promocode(text, uuid);
drop function if exists public.consume_promocode(text, uuid, uuid);

drop function if exists public.grant_premium(uuid, text);
drop function if exists public.grant_premium(uuid, text, uuid);
drop function if exists public.grant_premium(uuid, text, uuid, text);
drop function if exists public.grant_premium(uuid, text, uuid, text, integer);
drop function if exists public.grant_premium(uuid, text, uuid, text, integer, integer);

drop function if exists public.redeem_free_promo(text);
drop function if exists public.redeem_free_promo(text, text);

drop function if exists public.get_user_limits();
drop function if exists public.get_user_limits(uuid);

drop function if exists public.finalize_payment(uuid);
drop function if exists public.finalize_payment(uuid, text);
drop function if exists public.finalize_payment(uuid, text, numeric);
drop function if exists public.finalize_payment(uuid, text, numeric, jsonb);

drop function if exists public.apply_payment_success(uuid);
drop function if exists public.apply_payment_success(uuid, text);
drop function if exists public.apply_payment_success(uuid, text, numeric);
drop function if exists public.apply_payment_success(uuid, text, numeric, jsonb);

drop function if exists public.expire_premium_subscriptions();

-- ═══════════════════════════════════════════════════════════════════════════
-- 13. validate_promocode
-- ═══════════════════════════════════════════════════════════════════════════
create function public.validate_promocode(p_code text, p_plan_id text)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_uid      uuid := auth.uid();
  v_plan     public.premium_plans%rowtype;
  v_promo    public.promocodes%rowtype;
  v_discount integer := 0;
  v_final    integer := 0;
  v_bonus    integer := 0;
  v_code     text := upper(trim(coalesce(p_code, '')));
begin
  if v_uid is null then
    return jsonb_build_object('valid', false, 'error', 'Требуется авторизация');
  end if;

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
    select 1
      from public.promocode_uses
     where promocode_id = v_promo.id
       and user_id = v_uid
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
      v_final := round(
        greatest(coalesce(v_plan.price_rub, 0), 0) * (100 - v_discount) / 100.0
      )::integer;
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
grant execute on function public.validate_promocode(text, text)
  to authenticated, service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 14. consume_promocode (service_role only)
-- ═══════════════════════════════════════════════════════════════════════════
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
  v_promo    public.promocodes%rowtype;
  v_new_used integer;
  v_code     text := upper(trim(coalesce(p_code, '')));
begin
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

  v_new_used := coalesce(v_promo.used_count, 0) + 1;

  update public.promocodes
     set used_count = v_new_used,
         is_active = case
                       when v_promo.max_uses is not null
                            and v_new_used >= v_promo.max_uses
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
grant execute on function public.consume_promocode(text, uuid, uuid)
  to service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 15. grant_premium (service_role only)
-- ═══════════════════════════════════════════════════════════════════════════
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
  v_start  timestamptz;
  v_sub_id uuid;
  v_source text;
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
  v_start := now();
  v_until := v_base + make_interval(days => v_days);

  v_source := case
                when p_source in ('payment', 'promo', 'admin', 'family')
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

revoke all on function public.grant_premium(uuid, text, uuid, text, integer, integer)
  from public;
grant execute on function public.grant_premium(uuid, text, uuid, text, integer, integer)
  to service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 16. redeem_free_promo (client, 0 ₽ / free_days)
-- ═══════════════════════════════════════════════════════════════════════════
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

  select *
    into v_promo
    from public.promocodes
   where id = (v_check->>'promo_id')::uuid
   for update;

  if not found then
    raise exception 'promo_not_found';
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

  if v_promo.kind = 'free_days' then
    v_days := greatest(coalesce(v_promo.bonus_days, 0), 0);
    v_grant := public.grant_premium(
      v_uid, p_plan_id, v_payment_id, 'promo', 0, v_days
    );
  else
    v_grant := public.grant_premium(
      v_uid, p_plan_id, v_payment_id, 'promo', 0, null
    );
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
grant execute on function public.redeem_free_promo(text, text)
  to authenticated, service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 17. finalize_payment (webhook, service_role only)
-- ═══════════════════════════════════════════════════════════════════════════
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

  if coalesce(v_payment.status, 'pending') <> 'pending' then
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
         raw_webhook = coalesce(p_raw, '{}'::jsonb)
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
  from public;
grant execute on function public.finalize_payment(uuid, text, numeric, jsonb)
  to service_role;

-- Backward-compatible name used by older webhook builds.
create function public.apply_payment_success(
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
begin
  return public.finalize_payment(
    p_payment_id, p_transaction_id, p_amount, p_raw
  );
end;
$$;

revoke all on function public.apply_payment_success(uuid, text, numeric, jsonb)
  from public;
grant execute on function public.apply_payment_success(uuid, text, numeric, jsonb)
  to service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 18. get_user_limits (client)
-- ═══════════════════════════════════════════════════════════════════════════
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
  -- Never trust a client-supplied id: limits always belong to the JWT owner.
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
-- 19. expiry + grants
-- ═══════════════════════════════════════════════════════════════════════════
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
grant execute on function public.expire_premium_subscriptions()
  to service_role;

revoke all on function public.ather_touch_updated_at() from public;
revoke all on function public.sync_profile_premium() from public;
revoke all on function public.sync_premium_profiles() from public;
revoke all on function public.sync_moderation_log_actor() from public;
grant execute on function public.sync_premium_profiles() to service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- 20. table grants
-- ═══════════════════════════════════════════════════════════════════════════
grant select on public.user_roles          to authenticated;
grant select on public.moderation_log      to authenticated;
grant select on public.premium_plans       to anon, authenticated;
grant select on public.payments            to authenticated;
grant select on public.promocodes          to authenticated;
grant select on public.promocode_uses      to authenticated;
grant select on public.user_subscriptions  to authenticated;

grant select, insert, update on public.profiles to authenticated;

grant all on public.user_roles          to service_role;
grant all on public.moderation_log      to service_role;
grant all on public.premium_plans       to service_role;
grant all on public.payments            to service_role;
grant all on public.promocodes          to service_role;
grant all on public.promocode_uses      to service_role;
grant all on public.user_subscriptions  to service_role;
grant all on public.profiles            to service_role;

revoke insert, update, delete on public.user_roles          from anon, authenticated;
revoke insert, update, delete on public.moderation_log      from anon, authenticated;
revoke insert, update, delete on public.premium_plans       from anon, authenticated;
revoke insert, update, delete on public.payments            from anon, authenticated;
revoke insert, update, delete on public.promocodes          from anon, authenticated;
revoke insert, update, delete on public.promocode_uses      from anon, authenticated;
revoke insert, update, delete on public.user_subscriptions  from anon, authenticated;

-- ═══════════════════════════════════════════════════════════════════════════
-- 21. backfill and reload PostgREST schema cache
-- ═══════════════════════════════════════════════════════════════════════════
select public.sync_premium_profiles();

commit;

notify pgrst, 'reload schema';

-- Verification (run manually if needed):
--   select id, name, price_rub, duration_days, is_active, kind
--     from public.premium_plans order by sort_order;
--   select column_name, data_type
--     from information_schema.columns
--    where table_schema = 'public' and table_name = 'moderation_log'
--    order by ordinal_position;
--   select public.validate_promocode('TEST', 'monthly');
--   select public.get_user_limits();
