-- ============================================================================
-- Ather Messenger v3.0.1 — БЛОК 1
--   1) Выдать root пользователю nikitagoryushev@gmail.com
--   2) feature_flags: колонка enabled + rollout + дефолтные флаги
--   3) feed_posts / feed_comments: канонические FK на profiles
--      (нужны PostgREST для `profiles!feed_posts_author_id_fkey`)
--   4) Перезагрузить схему PostgREST
-- Идемпотентно: можно запускать повторно.
-- ============================================================================

begin;

-- ── 1. ROOT ─────────────────────────────────────────────────────────────────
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
    raise exception
      'Пользователь nikitagoryushev@gmail.com не найден в auth.users. Сначала зарегистрируйте его.';
  end if;

  update public.user_roles
     set role = 'root'
   where user_id = v_user_id;

  get diagnostics v_rows = row_count;

  if v_rows = 0 then
    insert into public.user_roles (user_id, role)
    values (v_user_id, 'root');
  end if;

  raise notice 'root выдан user_id=%', v_user_id;
end $$;

-- ── 2. FEATURE FLAGS ────────────────────────────────────────────────────────
create table if not exists public.feature_flags (
  key         text primary key,
  enabled     boolean not null default true,
  description text,
  rollout     integer not null default 100,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

alter table public.feature_flags add column if not exists description text;
alter table public.feature_flags add column if not exists rollout     integer not null default 100;
alter table public.feature_flags add column if not exists created_at  timestamptz not null default now();
alter table public.feature_flags add column if not exists updated_at  timestamptz not null default now();

-- триггер updated_at
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists trg_feature_flags_updated_at on public.feature_flags;
create trigger trg_feature_flags_updated_at
  before update on public.feature_flags
  for each row execute function public.set_updated_at();

alter table public.feature_flags enable row level security;

drop policy if exists feature_flags_select_all on public.feature_flags;
create policy feature_flags_select_all on public.feature_flags
  for select to anon, authenticated
  using (true);

drop policy if exists feature_flags_write_root on public.feature_flags;
create policy feature_flags_write_root on public.feature_flags
  for all to authenticated
  using (
    exists (
      select 1 from public.user_roles
       where user_id = auth.uid() and role = 'root'
    )
  )
  with check (
    exists (
      select 1 from public.user_roles
       where user_id = auth.uid() and role = 'root'
    )
  );

grant select on public.feature_flags to anon, authenticated;
grant all    on public.feature_flags to service_role;

insert into public.feature_flags (key, enabled, description, rollout) values
  ('maintenance_mode',        false, 'Режим обслуживания: ограничить доступ к приложению', 100),
  ('beta_payments_disabled',  false, 'Бета-режим: скрыть оплату Premium',                 100),
  ('forward_message',         true,  'Пересылка сообщений',                               100),
  ('ttl_messages',            true,  'Исчезающие сообщения (TTL)',                        100),
  ('mentions',                true,  'Упоминания через @',                                100),
  ('premium_badges',          true,  'Premium-бейджи',                                    100),
  ('qr_profile',              true,  'QR-профиль',                                        100),
  ('voice_messages',          true,  'Голосовые сообщения',                               100),
  ('voice_waveform',          true,  'Волновая форма голосовых',                          100),
  ('live_wallpapers',         true,  'Живые обои',                                        100),
  ('media_album',             true,  'Альбомы медиа',                                     100),
  ('p2p_radar',               true,  'P2P радар (Bluetooth/Wi-Fi)',                       100),
  ('offline_mode',            true,  'Офлайн-очередь и домашний relay',                   100)
on conflict (key) do nothing;

-- ── 3. FK ДЛЯ ЛЕНТЫ ─────────────────────────────────────────────────────────
-- PostgREST ищет связь по pg_constraint. Если FK называется иначе, удаляем
-- его и создаём канонический feed_posts_author_id_fkey.
do $$
declare
  r record;
begin
  if to_regclass('public.feed_posts') is not null
     and to_regclass('public.profiles') is not null then

    -- Удаляем ЛЮБОЙ одиночный FK на author_id (в т.ч. на auth.users),
    -- чтобы остался только канонический FK на public.profiles.
    for r in
      select c.conname, c.confrelid
        from pg_constraint c
        join pg_class t      on t.oid = c.conrelid
        join pg_namespace n  on n.oid = t.relnamespace
        join pg_attribute a  on a.attrelid = t.oid and a.attnum = any (c.conkey)
       where n.nspname = 'public'
         and t.relname = 'feed_posts'
         and c.contype = 'f'
         and array_length(c.conkey, 1) = 1
         and a.attname = 'author_id'
    loop
      if r.conname <> 'feed_posts_author_id_fkey'
         or r.confrelid <> 'public.profiles'::regclass then
        execute format('alter table public.feed_posts drop constraint %I', r.conname);
      end if;
    end loop;

    if not exists (
      select 1
        from pg_constraint c
        join pg_class t     on t.oid = c.conrelid
        join pg_namespace n on n.oid = t.relnamespace
       where n.nspname = 'public'
         and t.relname = 'feed_posts'
         and c.conname = 'feed_posts_author_id_fkey'
    ) then
      alter table public.feed_posts
        add constraint feed_posts_author_id_fkey
        foreign key (author_id)
        references public.profiles(id)
        on delete cascade
        not valid;
    end if;

    begin
      alter table public.feed_posts validate constraint feed_posts_author_id_fkey;
    exception when others then
      raise notice 'feed_posts FK создан как NOT VALID (есть осиротевшие author_id): %', sqlerrm;
    end;
  else
    raise notice 'feed_posts или profiles не найдены — FK пропущен';
  end if;
end $$;

do $$
declare
  r record;
begin
  if to_regclass('public.feed_comments') is not null
     and to_regclass('public.profiles') is not null then

    for r in
      select c.conname, c.confrelid
        from pg_constraint c
        join pg_class t      on t.oid = c.conrelid
        join pg_namespace n  on n.oid = t.relnamespace
        join pg_attribute a  on a.attrelid = t.oid and a.attnum = any (c.conkey)
       where n.nspname = 'public'
         and t.relname = 'feed_comments'
         and c.contype = 'f'
         and array_length(c.conkey, 1) = 1
         and a.attname = 'author_id'
    loop
      if r.conname <> 'feed_comments_author_id_fkey'
         or r.confrelid <> 'public.profiles'::regclass then
        execute format('alter table public.feed_comments drop constraint %I', r.conname);
      end if;
    end loop;

    if not exists (
      select 1
        from pg_constraint c
        join pg_class t     on t.oid = c.conrelid
        join pg_namespace n on n.oid = t.relnamespace
       where n.nspname = 'public'
         and t.relname = 'feed_comments'
         and c.conname = 'feed_comments_author_id_fkey'
    ) then
      alter table public.feed_comments
        add constraint feed_comments_author_id_fkey
        foreign key (author_id)
        references public.profiles(id)
        on delete cascade
        not valid;
    end if;

    begin
      alter table public.feed_comments validate constraint feed_comments_author_id_fkey;
    exception when others then
      raise notice 'feed_comments FK создан как NOT VALID (есть осиротевшие author_id): %', sqlerrm;
    end;
  else
    raise notice 'feed_comments или profiles не найдены — FK пропущен';
  end if;
end $$;

create index if not exists feed_posts_author_id_idx    on public.feed_posts (author_id);
create index if not exists feed_comments_author_id_idx on public.feed_comments (author_id);

-- ── 4. ЧТЕНИЕ РОЛЕЙ / ПРАВ КЛИЕНТОМ ─────────────────────────────────────────
-- Нужно, чтобы AdminService.getMyRole()/getMyPermissions() работали под RLS.
create or replace function public.is_staff()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
      from public.user_roles
     where user_id = auth.uid()
       and role in ('root', 'admin_1', 'admin_2', 'admin_3', 'admin_4', 'admin_5', 'moderator')
  );
$$;

create or replace function public.is_root()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
      from public.user_roles
     where user_id = auth.uid()
       and role = 'root'
  );
$$;

revoke all on function public.is_staff() from public;
revoke all on function public.is_root()  from public;
grant execute on function public.is_staff() to authenticated;
grant execute on function public.is_root()  to authenticated;

do $$
begin
  if to_regclass('public.user_roles') is not null then
    grant select on public.user_roles to authenticated;

    drop policy if exists user_roles_select_own on public.user_roles;
    create policy user_roles_select_own on public.user_roles
      for select to authenticated
      using (user_id = auth.uid() or public.is_staff());
  end if;

  if to_regclass('public.admin_permissions') is not null then
    grant select on public.admin_permissions to authenticated;

    drop policy if exists admin_permissions_select_auth on public.admin_permissions;
    create policy admin_permissions_select_auth on public.admin_permissions
      for select to authenticated
      using (true);
  end if;
end $$;

-- ── 5. POSTGREST ────────────────────────────────────────────────────────────
notify pgrst, 'reload schema';

commit;

-- Проверка после применения:
-- select u.email, r.role
--   from auth.users u
--   left join public.user_roles r on r.user_id = u.id
--  where lower(u.email) = lower('nikitagoryushev@gmail.com');
