-- ============================================================================
--  ⚠️ УСТАРЕЛО. Используйте supabase/home-relay-full.sql — там полная схема:
--     profiles, user_roles, chats, chat_participants, messages,
--     relay_devices/relay_messages и все RPC (relay_push/pull/profile,
--     send_message_guarded, mark_chat_read).
--  Этот файл оставлен только для старых установок; он создаёт лишь
--  relay-таблицы и relay_push, без локального зеркала сообщений.
-- ============================================================================
-- ============================================================================
--  Ather Messenger — home relay (для домашнего Supabase)
--  Выполнить в SQL Editor ЛОКАЛЬНОГО (домашнего) Supabase.
--  Обычно это делает scripts/setup_ather_server.sh автоматически (docker exec + psql),
--  файл нужен для ручного запуска или восстановления.
--
--  Назначение: принимать зашифрованные сообщения от приложения, пока
--  облако недоступно. Это НЕ полноценная реплика и НЕ второй бэкенд:
--  локальная SQLite-очередь на телефоне остаётся источником истины.
-- ============================================================================

create extension if not exists pgcrypto;

-- 1. Устройства, которым разрешено писать в relay ---------------------------
create table if not exists public.relay_devices (
  token_hash   text primary key,
  label        text,
  created_at   timestamptz not null default now(),
  last_seen_at timestamptz
);

-- 2. Сами сообщения --------------------------------------------------------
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

create index if not exists relay_messages_created_idx
  on public.relay_messages (created_at desc);

-- Прямой доступ закрыт полностью: только через RPC ниже.
alter table public.relay_devices  enable row level security;
alter table public.relay_messages enable row level security;

-- 3. RPC приёма ------------------------------------------------------------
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
declare
  v_hash text;
begin
  if p_token is null or length(p_token) < 32 then
    raise exception 'invalid relay token' using errcode = '28000';
  end if;

  v_hash := encode(digest(p_token, 'sha256'), 'hex');

  if not exists (
    select 1 from public.relay_devices where token_hash = v_hash
  ) then
    raise exception 'invalid relay token' using errcode = '28000';
  end if;

  update public.relay_devices
     set last_seen_at = now()
   where token_hash = v_hash;

  insert into public.relay_messages (
    client_msg_id, chat_id, sender_id, content, type, reply_to, created_at
  )
  values (
    p_client_msg_id, p_chat_id, p_sender_id, p_content,
    coalesce(nullif(p_type, ''), 'text'), p_reply_to, coalesce(p_created_at, now())
  )
  on conflict (client_msg_id) do nothing;
end;
$$;

revoke all on function public.relay_push(
  text, uuid, uuid, uuid, text, text, timestamptz, uuid
) from public;

grant execute on function public.relay_push(
  text, uuid, uuid, uuid, text, text, timestamptz, uuid
) to anon, authenticated;

-- 4. Регистрация устройства (выполнить ОДИН раз, токен придумать длинный) ---
-- Сгенерировать токен на сервере:  openssl rand -hex 32
-- Затем:
--   insert into public.relay_devices (token_hash, label)
--   values (encode(digest('<RAW_TOKEN>', 'sha256'), 'hex'), 'phone-1');
--
-- Этот же RAW_TOKEN передаётся приложению:
--   --dart-define=HOME_RELAY_TOKEN=<RAW_TOKEN>
--
-- Проверка:
--   select * from public.relay_messages order by created_at desc limit 10;
