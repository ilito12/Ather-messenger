-- ============================================================================
--  Ather Messenger v3.0.1 — АДМИН-ПАНЕЛЬ (Блок 6)
--
--  Идемпотентно создаёт/дополняет:
--    user_roles, admin_permissions, feature_flags, moderation_log,
--    bans, content_reports
--  и RPC:
--    admin_metrics(), run_sentinel(), admin_force_logout(uuid)
--
--  Применение:
--    supabase db push
--  или вставить в Dashboard → SQL Editor.
--
--  Root: nikitagoryushev@gmail.com (должен уже существовать в auth.users).
-- ============================================================================

begin;

create extension if not exists pgcrypto;

-- ── 1. user_roles ──────────────────────────────────────────────────────────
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

alter table public.user_roles add column if not exists is_premium boolean default false;
alter table public.user_roles add column if not exists premium_until timestamptz;
alter table public.user_roles add column if not exists is_banned boolean default false;
alter table public.user_roles add column if not exists ban_until timestamptz;
alter table public.user_roles add column if not exists ban_reason text;
alter table public.user_roles add column if not exists banned_by uuid;
alter table public.user_roles add column if not exists created_at timestamptz default now();
alter table public.user_roles add column if not exists updated_at timestamptz default now();

update public.user_roles set role = 'user' where role is null;
update public.user_roles set is_premium = false where is_premium is null;
update public.user_roles set is_banned = false where is_banned is null;

-- Helper-функции ОБЯЗАНЫ быть созданы до политик: сами политики к
-- user_roles больше не обращаются, иначе Postgres выдаёт
-- «infinite recursion detected in policy for relation "user_roles"».
create or replace function public.has_role(p_roles text[])
returns boolean
language sql
stable
security definer
set search_path = public, auth, pg_temp
as $$
  select exists (
    select 1 from public.user_roles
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
    array['root', 'admin_1', 'admin_2', 'admin_3', 'admin_4', 'admin_5', 'moderator']::text[]
  );
$$;

revoke all on function public.has_role(text[]) from public;
revoke all on function public.is_root() from public;
revoke all on function public.is_admin() from public;
grant execute on function public.has_role(text[]) to authenticated, service_role;
grant execute on function public.is_root() to authenticated, service_role;
grant execute on function public.is_admin() to authenticated, service_role;

alter table public.user_roles enable row level security;

drop policy if exists user_roles_select_own_or_root on public.user_roles;
create policy user_roles_select_own_or_root
  on public.user_roles
  for select
  to authenticated
  using (
    user_id = auth.uid()
    or public.is_root()
  );

drop policy if exists user_roles_root_write on public.user_roles;
create policy user_roles_root_write
  on public.user_roles
  for all
  to authenticated
  using (public.is_root())
  with check (public.is_root());

grant select on public.user_roles to authenticated;
grant all on public.user_roles to service_role;

-- ── 2. admin_permissions ───────────────────────────────────────────────────
create table if not exists public.admin_permissions (
  role                  text primary key,
  can_ban_users         boolean not null default false,
  can_ban_admins        boolean not null default false,
  can_delete_chats      boolean not null default false,
  can_join_any_chat     boolean not null default false,
  can_give_premium      boolean not null default false,
  can_create_promocodes boolean not null default false,
  can_view_logs         boolean not null default false,
  can_moderate_posts    boolean not null default false,
  can_assign_roles      boolean not null default false,
  ban_max_days          integer not null default 0,
  level                 integer not null default 0,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now()
);

alter table public.admin_permissions add column if not exists can_ban_users boolean default false;
alter table public.admin_permissions add column if not exists can_ban_admins boolean default false;
alter table public.admin_permissions add column if not exists can_delete_chats boolean default false;
alter table public.admin_permissions add column if not exists can_join_any_chat boolean default false;
alter table public.admin_permissions add column if not exists can_give_premium boolean default false;
alter table public.admin_permissions add column if not exists can_create_promocodes boolean default false;
alter table public.admin_permissions add column if not exists can_view_logs boolean default false;
alter table public.admin_permissions add column if not exists can_moderate_posts boolean default false;
alter table public.admin_permissions add column if not exists can_assign_roles boolean default false;
alter table public.admin_permissions add column if not exists ban_max_days integer default 0;
alter table public.admin_permissions add column if not exists level integer default 0;

insert into public.admin_permissions (
  role, can_ban_users, can_ban_admins, can_delete_chats, can_join_any_chat,
  can_give_premium, can_create_promocodes, can_view_logs, can_moderate_posts,
  can_assign_roles, ban_max_days, level
) values
  ('root',      true,  true,  true,  true,  true,  true,  true,  true,  true,  36500, 6),
  ('admin_1',   true,  true,  true,  true,  true,  true,  true,  true,  false, 365,   5),
  ('admin_2',   true,  false, true,  true,  true,  true,  true,  true,  false, 180,   4),
  ('admin_3',   true,  false, false, true,  false, false, true,  true,  false, 90,    3),
  ('admin_4',   true,  false, false, false, false, false, true,  true,  false, 30,    2),
  ('admin_5',   true,  false, false, false, false, false, false, true,  false, 7,     1),
  ('moderator', false, false, false, false, false, false, false, true,  false, 0,     0)
on conflict (role) do nothing;

alter table public.admin_permissions enable row level security;

drop policy if exists admin_permissions_select_auth on public.admin_permissions;
create policy admin_permissions_select_auth
  on public.admin_permissions
  for select
  to authenticated
  using (true);

drop policy if exists admin_permissions_root_write on public.admin_permissions;
create policy admin_permissions_root_write
  on public.admin_permissions
  for all
  to authenticated
  using (public.is_root())
  with check (public.is_root());

grant select on public.admin_permissions to authenticated;
grant all on public.admin_permissions to service_role;

-- ── 3. feature_flags ───────────────────────────────────────────────────────
create table if not exists public.feature_flags (
  key         text primary key,
  enabled     boolean not null default true,
  description text,
  rollout     integer not null default 100,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

alter table public.feature_flags add column if not exists description text;
alter table public.feature_flags add column if not exists rollout integer default 100;
alter table public.feature_flags add column if not exists created_at timestamptz default now();
alter table public.feature_flags add column if not exists updated_at timestamptz default now();

insert into public.feature_flags (key, enabled, description, rollout) values
  ('maintenance_mode', false, 'Режим обслуживания: приложение показывает заглушку', 100),
  ('forward_message',  true,  'Пересылка сообщений', 100),
  ('ttl_messages',     true,  'Самоуничтожающиеся сообщения (TTL)', 100),
  ('mentions',         true,  'Упоминания через @', 100),
  ('premium_badges',   true,  'Premium-бейджи', 100),
  ('qr_profile',       true,  'QR-профиль', 100),
  ('voice_messages',   true,  'Голосовые сообщения', 100),
  ('live_wallpapers',  true,  'Живые обои', 100),
  ('media_album',      true,  'Медиа-альбомы', 100),
  ('p2p_radar',        true,  'P2P-радар (Bluetooth/Wi-Fi)', 100),
  ('offline_mode',     true,  'Офлайн-очередь и домашний relay', 100)
on conflict (key) do update
  set description = excluded.description,
      updated_at = now();

alter table public.feature_flags enable row level security;

drop policy if exists feature_flags_select_all on public.feature_flags;
create policy feature_flags_select_all
  on public.feature_flags
  for select
  to anon, authenticated
  using (true);

drop policy if exists feature_flags_write_root on public.feature_flags;
create policy feature_flags_write_root
  on public.feature_flags
  for all
  to authenticated
  using (public.is_root())
  with check (public.is_root());

grant select on public.feature_flags to anon, authenticated;
grant all on public.feature_flags to service_role;

-- ── 4. moderation_log ──────────────────────────────────────────────────────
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

alter table public.moderation_log add column if not exists target_user uuid;
alter table public.moderation_log add column if not exists moderator_id uuid;
alter table public.moderation_log add column if not exists chat_id uuid;
alter table public.moderation_log add column if not exists message_id uuid;
alter table public.moderation_log add column if not exists details jsonb default '{}'::jsonb;
alter table public.moderation_log add column if not exists created_at timestamptz default now();

create index if not exists moderation_log_created_idx
  on public.moderation_log (created_at desc);

create index if not exists moderation_log_target_idx
  on public.moderation_log (target_user, created_at desc);

alter table public.moderation_log enable row level security;

drop policy if exists moderation_log_select_admins on public.moderation_log;
create policy moderation_log_select_admins
  on public.moderation_log
  for select
  to authenticated
  using (public.is_admin());

grant select on public.moderation_log to authenticated;
grant all on public.moderation_log to service_role;

-- ── 5. bans ────────────────────────────────────────────────────────────────
create table if not exists public.bans (
  id         bigserial primary key,
  user_id    uuid not null,
  banned_by  uuid,
  reason     text not null default '',
  ban_type   text not null default 'global',
  chat_id    uuid,
  starts_at  timestamptz not null default now(),
  ends_at    timestamptz,
  is_active  boolean not null default true
);

alter table public.bans add column if not exists banned_by uuid;
alter table public.bans add column if not exists reason text default '';
alter table public.bans add column if not exists ban_type text default 'global';
alter table public.bans add column if not exists chat_id uuid;
alter table public.bans add column if not exists starts_at timestamptz default now();
alter table public.bans add column if not exists ends_at timestamptz;
alter table public.bans add column if not exists is_active boolean default true;

create index if not exists bans_user_active_idx
  on public.bans (user_id, is_active);

alter table public.bans enable row level security;

drop policy if exists bans_select_admins on public.bans;
create policy bans_select_admins
  on public.bans
  for select
  to authenticated
  using (
    public.has_role(
      array['root', 'admin_1', 'admin_2', 'admin_3', 'admin_4', 'admin_5']::text[]
    )
  );

grant select on public.bans to authenticated;
grant all on public.bans to service_role;

-- ── 6. content_reports ─────────────────────────────────────────────────────
create table if not exists public.content_reports (
  id          uuid primary key default gen_random_uuid(),
  reporter_id uuid,
  target_type text not null default 'message',
  target_id   uuid,
  chat_id     uuid,
  message_id  uuid,
  reason      text,
  status      text not null default 'pending',
  resolved_by uuid,
  resolved_at timestamptz,
  created_at  timestamptz not null default now()
);

alter table public.content_reports add column if not exists reporter_id uuid;
alter table public.content_reports add column if not exists target_type text default 'message';
alter table public.content_reports add column if not exists target_id uuid;
alter table public.content_reports add column if not exists chat_id uuid;
alter table public.content_reports add column if not exists message_id uuid;
alter table public.content_reports add column if not exists reason text;
alter table public.content_reports add column if not exists status text default 'pending';
alter table public.content_reports add column if not exists resolved_by uuid;
alter table public.content_reports add column if not exists resolved_at timestamptz;
alter table public.content_reports add column if not exists created_at timestamptz default now();

create index if not exists content_reports_status_idx
  on public.content_reports (status, created_at desc);

alter table public.content_reports enable row level security;

drop policy if exists content_reports_select_admins on public.content_reports;
create policy content_reports_select_admins
  on public.content_reports
  for select
  to authenticated
  using (public.is_admin());

grant select on public.content_reports to authenticated;
grant all on public.content_reports to service_role;

-- ── 7. last_seen для метрики онлайн-сессий ─────────────────────────────────
do $$
begin
  if to_regclass('public.profiles') is not null then
    execute 'alter table public.profiles add column if not exists last_seen timestamptz';
  end if;
end $$;

-- ── 8. Root ────────────────────────────────────────────────────────────────
do $$
declare
  v_user_id uuid;
  v_rows    integer := 0;
begin
  select id
    into v_user_id
    from auth.users
   where lower(email) = lower('nikitagoryushev@gmail.com')
   limit 1;

  if v_user_id is null then
    raise notice 'root nikitagoryushev@gmail.com не найден в auth.users — пропускаю';
    return;
  end if;

  update public.user_roles set role = 'root' where user_id = v_user_id;
  get diagnostics v_rows = row_count;

  if v_rows = 0 then
    insert into public.user_roles (user_id, role)
    values (v_user_id, 'root');
  end if;

  raise notice 'root назначен: %', v_user_id;
end $$;

-- ── 9. RPC admin_metrics() ─────────────────────────────────────────────────
create or replace function public.admin_metrics()
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_users_total      bigint := 0;
  v_users_today      bigint := 0;
  v_chats_total      bigint := 0;
  v_messages_total   bigint := 0;
  v_premium_total    bigint := 0;
  v_users_banned     bigint := 0;
  v_sessions_active  bigint := 0;
  v_reports_pending  bigint := 0;
  v_flags            jsonb  := '[]'::jsonb;
begin
  if auth.uid() is not null and not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if to_regclass('public.profiles') is not null then
    execute 'select count(*) from public.profiles' into v_users_total;
    execute 'select count(*) from public.profiles where created_at >= now() - interval ''1 day'''
      into v_users_today;
    if exists (
      select 1 from information_schema.columns
       where table_schema = 'public' and table_name = 'profiles' and column_name = 'last_seen'
    ) then
      execute 'select count(*) from public.profiles where last_seen >= now() - interval ''10 minutes'''
        into v_sessions_active;
    end if;
  end if;

  if to_regclass('public.chats') is not null then
    execute 'select count(*) from public.chats' into v_chats_total;
  end if;

  if to_regclass('public.messages') is not null then
    execute 'select count(*) from public.messages' into v_messages_total;
  end if;

  if to_regclass('public.user_roles') is not null then
    execute 'select count(*) from public.user_roles where coalesce(is_premium, false) = true'
      into v_premium_total;
    execute 'select count(*) from public.user_roles where coalesce(is_banned, false) = true'
      into v_users_banned;
  end if;

  if to_regclass('public.content_reports') is not null then
    execute 'select count(*) from public.content_reports where status = ''pending'''
      into v_reports_pending;
  end if;

  if to_regclass('public.feature_flags') is not null then
    execute '
      select coalesce(
        jsonb_agg(
          jsonb_build_object(
            ''key'', key,
            ''enabled'', coalesce(enabled, false),
            ''description'', coalesce(description, ''''),
            ''rollout'', coalesce(rollout, 100)
          ) order by key
        ),
        ''[]''::jsonb
      )
      from public.feature_flags
    ' into v_flags;
  end if;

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

revoke all on function public.admin_metrics() from public;
grant execute on function public.admin_metrics() to authenticated, service_role;

-- ── 10. RPC run_sentinel() ─────────────────────────────────────────────────
create or replace function public.run_sentinel()
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_expired bigint := 0;
begin
  if auth.uid() is not null and not public.has_role(
    array['root', 'admin_1']::text[]
  ) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if to_regclass('public.messages') is not null then
    begin
      execute 'delete from public.messages where expires_at is not null and expires_at < now()';
      get diagnostics v_expired = row_count;
    exception when undefined_column then
      v_expired := 0;
    end;
  end if;

  return jsonb_build_object(
    'expired_messages_deleted', v_expired,
    'ran_at', now()
  );
end;
$$;

revoke all on function public.run_sentinel() from public;
grant execute on function public.run_sentinel() to authenticated, service_role;

-- ── 11. RPC admin_force_logout(uuid) ───────────────────────────────────────
create or replace function public.admin_force_logout(p_user_id uuid)
returns integer
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_count integer := 0;
begin
  if auth.uid() is not null and not public.is_root() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  delete from auth.sessions where user_id = p_user_id;
  get diagnostics v_count = row_count;

  return v_count;
end;
$$;

revoke all on function public.admin_force_logout(uuid) from public;
grant execute on function public.admin_force_logout(uuid) to authenticated, service_role;

commit;

-- ============================================================================
--  Проверка:
--    select * from public.admin_metrics();
--    select * from public.feature_flags order by key;
--    select * from public.user_roles where role = 'root';
-- ============================================================================
