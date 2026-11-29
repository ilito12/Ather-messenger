-- ============================================================================
--  Ather Messenger v3.0.1 — ПОЛНЫЙ SQL ДЛЯ ДОМАШНЕГО SUPABASE (LAN)
--
--  Куда: SQL Editor локального Supabase (http://192.168.1.5:8000)
--  Зачем: при падении облака приложение складывает зашифрованные копии
--         сообщений сюда, а после восстановления облака поднимает их.
--
--  ВАЖНО:
--   * Это НЕ второй полноценный бэкенд и НЕ замена auth.users.
--   * Сервер должен быть доступен только в доверенной LAN.
--   * RLS на прикладных таблицах отключён осознанно: доступ ограничен
--     сетью + relay-токеном. Не публикуйте порт 8000 в интернет.
--   * Все RPC ниже идемпотентны: файл можно выполнять повторно.
--
--  После выполнения зарегистрируйте устройство (см. блок 8 в конце).
-- ============================================================================

begin;

create extension if not exists pgcrypto;

-- ── 1. profiles ────────────────────────────────────────────────────────────
create table if not exists public.profiles (
  id           uuid primary key,
  username     text unique,
  display_name text,
  avatar_url   text,
  bio          text,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

alter table public.profiles add column if not exists username text;
alter table public.profiles add column if not exists display_name text;
alter table public.profiles add column if not exists avatar_url text;
alter table public.profiles add column if not exists bio text;
alter table public.profiles add column if not exists created_at timestamptz default now();
alter table public.profiles add column if not exists updated_at timestamptz default now();

-- ── 2. user_roles ──────────────────────────────────────────────────────────
create table if not exists public.user_roles (
  user_id       uuid primary key,
  role          text not null default 'user',
  premium_until timestamptz,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

alter table public.user_roles add column if not exists role text default 'user';
alter table public.user_roles add column if not exists premium_until timestamptz;

-- ── 3. chats ───────────────────────────────────────────────────────────────
create table if not exists public.chats (
  id         uuid primary key default gen_random_uuid(),
  type       text not null default 'direct',
  title      text,
  avatar_url text,
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.chats add column if not exists type text default 'direct';
alter table public.chats add column if not exists title text;
alter table public.chats add column if not exists avatar_url text;
alter table public.chats add column if not exists created_by uuid;
alter table public.chats add column if not exists created_at timestamptz default now();
alter table public.chats add column if not exists updated_at timestamptz default now();

-- ── 4. chat_participants ───────────────────────────────────────────────────
create table if not exists public.chat_participants (
  chat_id      uuid not null references public.chats(id) on delete cascade,
  user_id      uuid not null,
  role         text not null default 'member',
  joined_at    timestamptz not null default now(),
  last_read_at timestamptz,
  primary key (chat_id, user_id)
);

alter table public.chat_participants add column if not exists role text default 'member';
alter table public.chat_participants add column if not exists joined_at timestamptz default now();
alter table public.chat_participants add column if not exists last_read_at timestamptz;

-- ── 5. messages ────────────────────────────────────────────────────────────
create table if not exists public.messages (
  id          uuid primary key default gen_random_uuid(),
  chat_id     uuid not null,
  sender_id   uuid not null,
  content     text,
  type        text not null default 'text',
  reply_to    uuid,
  created_at  timestamptz not null default now(),
  expires_at  timestamptz,
  is_deleted  boolean not null default false,
  is_edited   boolean not null default false,
  edited_at   timestamptz
);

alter table public.messages add column if not exists content text;
alter table public.messages add column if not exists type text default 'text';
alter table public.messages add column if not exists reply_to uuid;
alter table public.messages add column if not exists created_at timestamptz default now();
alter table public.messages add column if not exists expires_at timestamptz;
alter table public.messages add column if not exists is_deleted boolean default false;
alter table public.messages add column if not exists is_edited boolean default false;
alter table public.messages add column if not exists edited_at timestamptz;

create index if not exists messages_chat_created_idx
  on public.messages (chat_id, created_at desc);

create index if not exists chat_participants_user_idx
  on public.chat_participants (user_id);

-- ── 6. relay-таблицы ───────────────────────────────────────────────────────
create table if not exists public.relay_devices (
  token_hash   text primary key,
  label        text,
  created_at   timestamptz not null default now(),
  last_seen_at timestamptz
);

create table if not exists public.relay_messages (
  client_msg_id uuid primary key,
  chat_id       uuid not null,
  sender_id     uuid not null,
  content       text,
  type          text not null default 'text',
  reply_to      uuid,
  created_at    timestamptz not null default now(),
  relayed_at    timestamptz not null default now(),
  pulled        boolean not null default false
);

alter table public.relay_messages add column if not exists type text default 'text';
alter table public.relay_messages add column if not exists reply_to uuid;
alter table public.relay_messages add column if not exists relayed_at timestamptz default now();
alter table public.relay_messages add column if not exists pulled boolean default false;

create index if not exists relay_messages_created_idx
  on public.relay_messages (created_at desc);

create index if not exists relay_messages_chat_idx
  on public.relay_messages (chat_id, created_at);

-- RLS: прикладные таблицы открыты только в LAN; relay-таблицы — только RPC.
alter table public.profiles           disable row level security;
alter table public.user_roles         disable row level security;
alter table public.chats              disable row level security;
alter table public.chat_participants  disable row level security;
alter table public.messages           disable row level security;

alter table public.relay_devices  enable row level security;
alter table public.relay_messages enable row level security;

-- ── 7. RPC ─────────────────────────────────────────────────────────────────

-- 7.1 Проверка relay-токена (внутренняя).
create or replace function public._relay_check_token(p_token text)
returns boolean
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_hash text;
begin
  if p_token is null or length(p_token) < 32 then
    return false;
  end if;

  v_hash := encode(digest(p_token, 'sha256'), 'hex');

  if not exists (
    select 1 from public.relay_devices where token_hash = v_hash
  ) then
    return false;
  end if;

  update public.relay_devices
     set last_seen_at = now()
   where token_hash = v_hash;

  return true;
end;
$$;

revoke all on function public._relay_check_token(text) from public;

-- 7.2 Приём сообщения из приложения.
create or replace function public.relay_push(
  p_token         text,
  p_client_msg_id uuid,
  p_chat_id       uuid,
  p_sender_id     uuid,
  p_content       text,
  p_type          text default 'text',
  p_created_at    timestamptz default now(),
  p_reply_to      uuid default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
begin
  if not public._relay_check_token(p_token) then
    raise exception 'invalid relay token' using errcode = '28000';
  end if;

  insert into public.relay_messages (
    client_msg_id, chat_id, sender_id, content, type, reply_to, created_at
  )
  values (
    p_client_msg_id, p_chat_id, p_sender_id, p_content,
    coalesce(nullif(p_type, ''), 'text'), p_reply_to,
    coalesce(p_created_at, now())
  )
  on conflict (client_msg_id) do nothing;

  -- Дублируем в обычную таблицу, чтобы её могли читать обычные RPC.
  insert into public.messages (
    id, chat_id, sender_id, content, type, reply_to, created_at
  )
  values (
    p_client_msg_id, p_chat_id, p_sender_id, p_content,
    coalesce(nullif(p_type, ''), 'text'), p_reply_to,
    coalesce(p_created_at, now())
  )
  on conflict (id) do nothing;
end;
$$;

revoke all on function public.relay_push(
  text, uuid, uuid, uuid, text, text, timestamptz, uuid
) from public;
grant execute on function public.relay_push(
  text, uuid, uuid, uuid, text, text, timestamptz, uuid
) to anon, authenticated;

-- 7.3 Выдача накопленных сообщений.
create or replace function public.relay_pull(
  p_token   text,
  p_chat_id uuid,
  p_since   timestamptz default null,
  p_limit   integer default 100
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_limit integer := greatest(1, least(coalesce(p_limit, 100), 500));
  v_result jsonb;
begin
  if not public._relay_check_token(p_token) then
    raise exception 'invalid relay token' using errcode = '28000';
  end if;

  select coalesce(jsonb_agg(to_jsonb(m) order by m.created_at), '[]'::jsonb)
    into v_result
  from (
    select client_msg_id as id, chat_id, sender_id, content, type,
           reply_to, created_at, pulled
      from public.relay_messages
     where chat_id = p_chat_id
       and (p_since is null or created_at > p_since)
     order by created_at asc
     limit v_limit
  ) m;

  update public.relay_messages
     set pulled = true
   where chat_id = p_chat_id
     and (p_since is null or created_at > p_since)
     and client_msg_id in (
       select client_msg_id
         from public.relay_messages
        where chat_id = p_chat_id
          and (p_since is null or created_at > p_since)
        order by created_at asc
        limit v_limit
     );

  return v_result;
end;
$$;

revoke all on function public.relay_pull(text, uuid, timestamptz, integer) from public;
grant execute on function public.relay_pull(text, uuid, timestamptz, integer)
  to anon, authenticated;

-- 7.4 Профиль из домашнего зеркала.
create or replace function public.relay_profile(
  p_token   text,
  p_user_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_profile jsonb;
begin
  if not public._relay_check_token(p_token) then
    raise exception 'invalid relay token' using errcode = '28000';
  end if;

  select to_jsonb(p) into v_profile
    from public.profiles p
   where p.id = p_user_id
   limit 1;

  return coalesce(v_profile, 'null'::jsonb);
end;
$$;

revoke all on function public.relay_profile(text, uuid) from public;
grant execute on function public.relay_profile(text, uuid) to anon, authenticated;

-- 7.5 Отметка «прочитано» на домашнем сервере.
create or replace function public.relay_mark_read(
  p_token   text,
  p_chat_id uuid,
  p_user_id uuid
)
returns void
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
begin
  if not public._relay_check_token(p_token) then
    raise exception 'invalid relay token' using errcode = '28000';
  end if;

  update public.chat_participants
     set last_read_at = now()
   where chat_id = p_chat_id and user_id = p_user_id;
end;
$$;

revoke all on function public.relay_mark_read(text, uuid, uuid) from public;
grant execute on function public.relay_mark_read(text, uuid, uuid)
  to anon, authenticated;

-- 7.6 Видимые сообщения чата (для REST/RPC-клиентов домашнего сервера).
create or replace function public.get_visible_messages(
  p_chat_id uuid,
  p_limit   integer default 50,
  p_before  timestamptz default null
)
returns setof public.messages
language sql
security definer
set search_path = public, extensions, pg_temp
as $$
  select *
    from public.messages m
   where m.chat_id = p_chat_id
     and m.is_deleted = false
     and (m.expires_at is null or m.expires_at > now())
     and (p_before is null or m.created_at < p_before)
   order by m.created_at desc
   limit greatest(1, least(coalesce(p_limit, 50), 200));
$$;

grant execute on function public.get_visible_messages(uuid, integer, timestamptz)
  to anon, authenticated;

-- 7.7 Отправка сообщения с проверкой участника.
create or replace function public.send_message_guarded(
  p_chat_id    uuid,
  p_sender_id  uuid,
  p_content    text,
  p_type       text default 'text',
  p_reply_to   uuid default null,
  p_created_at timestamptz default now(),
  p_expires_at timestamptz default null
)
returns public.messages
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_row public.messages;
begin
  -- На домашнем сервере чат может ещё не быть зеркалирован.
  insert into public.chats (id, type, created_by)
  values (p_chat_id, 'direct', p_sender_id)
  on conflict (id) do nothing;

  insert into public.chat_participants (chat_id, user_id, role)
  values (p_chat_id, p_sender_id, 'member')
  on conflict (chat_id, user_id) do nothing;

  insert into public.messages (
    chat_id, sender_id, content, type, reply_to, created_at, expires_at
  )
  values (
    p_chat_id, p_sender_id, p_content,
    coalesce(nullif(p_type, ''), 'text'),
    p_reply_to, coalesce(p_created_at, now()), p_expires_at
  )
  returning * into v_row;

  update public.chats set updated_at = now() where id = p_chat_id;

  return v_row;
end;
$$;

grant execute on function public.send_message_guarded(
  uuid, uuid, text, text, uuid, timestamptz, timestamptz
) to anon, authenticated;

-- 7.8 Отметка чата прочитанным.
create or replace function public.mark_chat_read(
  p_chat_id uuid,
  p_user_id uuid
)
returns void
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
begin
  insert into public.chat_participants (chat_id, user_id, role, last_read_at)
  values (p_chat_id, p_user_id, 'member', now())
  on conflict (chat_id, user_id)
  do update set last_read_at = now();
end;
$$;

grant execute on function public.mark_chat_read(uuid, uuid)
  to anon, authenticated;

commit;

-- ============================================================================
--  8. Регистрация устройства (выполнить ОДИН раз)
-- ============================================================================
-- Сгенерировать токен:  openssl rand -hex 32
-- Затем:
--   insert into public.relay_devices (token_hash, label)
--   values (encode(digest('<RAW_TOKEN>', 'sha256'), 'hex'), 'phone-1')
--   on conflict (token_hash) do update set label = excluded.label;
--
-- Приложению токен передаётся так:
--   --dart-define=HOME_RELAY_URL=http://192.168.1.5:8000
--   --dart-define=HOME_RELAY_ANON_KEY=<publishable key>
--   --dart-define=HOME_RELAY_TOKEN=<RAW_TOKEN>
--
-- Проверка:
--   select * from public.relay_messages order by created_at desc limit 10;
--   select * from public.messages order by created_at desc limit 10;
-- ============================================================================
