-- ============================================================================
--  Ather Messenger — fix migration
--  1) chats_type_check  (direct / group / channel / saved)
--  2) RLS for chats, chat_members, messages, profiles, fcm_tokens
--  3) unique index for fcm_tokens (user_id, fcm_token)
--  4) trigger: INSERT on messages -> Edge Function send-push (pg_net)
--
--  Безопасно запускать повторно (идемпотентно), кроме блока с секретами внизу.
--  ВАЖНО: constraint добавляется как NOT VALID — старые строки не проверяются,
--  новые проверяются. Как почистить старые данные — см. блок 1.
-- ============================================================================

begin;

-- ── 0. Extensions ───────────────────────────────────────────────────────────
create extension if not exists pgcrypto;
create extension if not exists pg_net;

-- ── 1. chats.type ───────────────────────────────────────────────────────────
-- Сначала посмотреть, какие значения реально лежат в таблице:
--   select type, count(*) from public.chats group by 1 order by 2 desc;
alter table public.chats drop constraint if exists chats_type_check;

alter table public.chats
  add constraint chats_type_check
  check (type is null or type in ('direct', 'group', 'channel', 'saved'))
  not valid;

do $$
declare
  bad_count integer;
begin
  select count(*) into bad_count
  from public.chats
  where type is not null
    and type not in ('direct', 'group', 'channel', 'saved');

  if bad_count > 0 then
    raise warning
      'chats_type_check: % строк с недопустимым type. Исправь их и выполни: alter table public.chats validate constraint chats_type_check;',
      bad_count;
  else
    raise notice 'chats_type_check: OK, все значения допустимы';
  end if;
end $$;

-- ── 2. Helper-функции (SECURITY DEFINER — обходят RLS, без рекурсии) ────────
-- ВАЖНО: chat_members — это VIEW над chat_participants (без колонки is_banned),
-- и политики RLS нельзя создавать на view. Поэтому работаем напрямую с
-- chat_participants, где есть is_banned.
create or replace function public.is_chat_member(
  p_chat_id uuid,
  p_user_id uuid default auth.uid()
)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.chat_participants m
    where m.chat_id = p_chat_id
      and m.user_id = p_user_id
      and coalesce(m.is_banned, false) = false
  );
$$;

create or replace function public.can_read_chat(
  p_chat_id uuid,
  p_user_id uuid default auth.uid()
)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select public.is_chat_member(p_chat_id, p_user_id)
      or exists (
        select 1
        from public.chats c
        where c.id = p_chat_id
          and coalesce(c.is_public, false) = true
      );
$$;

create or replace function public.is_chat_owner(
  p_chat_id uuid,
  p_user_id uuid default auth.uid()
)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.chats c
    where c.id = p_chat_id
      and c.created_by = p_user_id
  );
$$;

revoke all on function public.is_chat_member(uuid, uuid) from public;
revoke all on function public.can_read_chat(uuid, uuid)  from public;
revoke all on function public.is_chat_owner(uuid, uuid)  from public;

grant execute on function public.is_chat_member(uuid, uuid) to authenticated, service_role;
grant execute on function public.can_read_chat(uuid, uuid)  to authenticated, service_role;
grant execute on function public.is_chat_owner(uuid, uuid)  to authenticated, service_role;

-- ── 3. RLS ──────────────────────────────────────────────────────────────────
alter table public.chats             enable row level security;
alter table public.chat_participants enable row level security;
alter table public.messages          enable row level security;
alter table public.profiles          enable row level security;
alter table public.fcm_tokens        enable row level security;

-- chats ---------------------------------------------------------------------
drop policy if exists chats_select on public.chats;
create policy chats_select on public.chats
  for select to authenticated
  using (
    created_by = auth.uid()
    or public.can_read_chat(id)
  );

drop policy if exists chats_insert on public.chats;
create policy chats_insert on public.chats
  for insert to authenticated
  with check (coalesce(created_by, id) = auth.uid());

drop policy if exists chats_update on public.chats;
create policy chats_update on public.chats
  for update to authenticated
  using (created_by = auth.uid())
  with check (created_by = auth.uid());

drop policy if exists chats_delete on public.chats;
create policy chats_delete on public.chats
  for delete to authenticated
  using (created_by = auth.uid());

-- chat_participants ---------------------------------------------------------
-- Старые политики нового поколения (cp_*) заменяем на более полные:
-- владелец чата теперь может править/читать участников чата (кик, мьют, роли).
drop policy if exists cp_select_own on public.chat_participants;
drop policy if exists cp_update_own on public.chat_participants;
drop policy if exists cp_delete_self on public.chat_participants;
drop policy if exists cp_insert_only_own_new_chat on public.chat_participants;
drop policy if exists cp_insert_via_own_chat_or_invite on public.chat_participants;

drop policy if exists chat_members_select on public.chat_participants;
create policy chat_members_select on public.chat_participants
  for select to authenticated
  using (user_id = auth.uid() or public.can_read_chat(chat_id));

drop policy if exists chat_members_insert on public.chat_participants;
create policy chat_members_insert on public.chat_participants
  for insert to authenticated
  with check (
    -- владелец чата может добавить любого участника
    public.is_chat_owner(chat_id)
    or (
      -- участник может самовольно вступить только в свой чат или по инвайту
      user_id = auth.uid()
      and (
        exists (
          select 1 from public.chats c
          where c.id = chat_id and coalesce(c.created_by, c.id) = auth.uid()
        )
        or exists (
          select 1 from public.chats c
          where c.id = chat_id and c.invite_code is not null
        )
      )
    )
  );

drop policy if exists chat_members_update on public.chat_participants;
create policy chat_members_update on public.chat_participants
  for update to authenticated
  using (user_id = auth.uid() or public.is_chat_owner(chat_id))
  with check (user_id = auth.uid() or public.is_chat_owner(chat_id));

drop policy if exists chat_members_delete on public.chat_participants;
create policy chat_members_delete on public.chat_participants
  for delete to authenticated
  using (user_id = auth.uid() or public.is_chat_owner(chat_id));

-- messages ------------------------------------------------------------------
drop policy if exists messages_select on public.messages;
create policy messages_select on public.messages
  for select to authenticated
  using (public.can_read_chat(chat_id));

drop policy if exists messages_insert on public.messages;
create policy messages_insert on public.messages
  for insert to authenticated
  with check (
    sender_id = auth.uid()
    and public.is_chat_member(chat_id)
  );

drop policy if exists messages_update on public.messages;
create policy messages_update on public.messages
  for update to authenticated
  using (sender_id = auth.uid())
  with check (sender_id = auth.uid());

drop policy if exists messages_delete on public.messages;
create policy messages_delete on public.messages
  for delete to authenticated
  using (sender_id = auth.uid());

-- profiles ------------------------------------------------------------------
drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles
  for select to authenticated
  using (true);

drop policy if exists profiles_insert on public.profiles;
create policy profiles_insert on public.profiles
  for insert to authenticated
  with check (id = auth.uid());

drop policy if exists profiles_update on public.profiles;
create policy profiles_update on public.profiles
  for update to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());

-- fcm_tokens ----------------------------------------------------------------
drop policy if exists fcm_tokens_select on public.fcm_tokens;
create policy fcm_tokens_select on public.fcm_tokens
  for select to authenticated
  using (user_id = auth.uid());

drop policy if exists fcm_tokens_insert on public.fcm_tokens;
create policy fcm_tokens_insert on public.fcm_tokens
  for insert to authenticated
  with check (user_id = auth.uid());

drop policy if exists fcm_tokens_update on public.fcm_tokens;
create policy fcm_tokens_update on public.fcm_tokens
  for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

drop policy if exists fcm_tokens_delete on public.fcm_tokens;
create policy fcm_tokens_delete on public.fcm_tokens
  for delete to authenticated
  using (user_id = auth.uid());

-- ── 4. fcm_tokens: дедуп + уникальный индекс под upsert ────────────────────
delete from public.fcm_tokens a
using public.fcm_tokens b
where a.ctid < b.ctid
  and a.user_id = b.user_id
  and a.fcm_token = b.fcm_token;

create unique index if not exists fcm_tokens_user_token_key
  on public.fcm_tokens (user_id, fcm_token);

-- ── 5. Trigger: новое сообщение -> Edge Function send-push ─────────────────
-- URL и ключ НЕ хардкодим, читаем из Supabase Vault (см. блок 6).
create or replace function public.notify_push_on_message()
returns trigger
language plpgsql
security definer
set search_path = public, net, vault, pg_temp
as $$
declare
  v_url text;
  v_key text;
begin
  select decrypted_secret into v_url
  from vault.decrypted_secrets
  where name = 'push_function_url'
  limit 1;

  select decrypted_secret into v_key
  from vault.decrypted_secrets
  where name = 'push_service_role_key'
  limit 1;

  if v_url is null or v_key is null then
    raise warning 'send-push: secrets push_function_url / push_service_role_key не заданы в Vault';
    return new;
  end if;

  perform net.http_post(
    url     := v_url,
    headers := jsonb_build_object(
      'Content-Type',  'application/json',
      'Authorization', 'Bearer ' || v_key
    ),
    body    := jsonb_build_object('record', to_jsonb(new))
  );

  return new;
exception
  when others then
    -- Никогда не роняем INSERT сообщения из-за пуша
    raise warning 'send-push trigger error: %', sqlerrm;
    return new;
end;
$$;

drop trigger if exists on_message_send_push on public.messages;
create trigger on_message_send_push
  after insert on public.messages
  for each row
  execute function public.notify_push_on_message();

-- ── 6. Секреты для триггера (ВЫПОЛНИТЬ ОТДЕЛЬНО, подставив свои значения) ──
-- Локально:  http://kong:8000/functions/v1/send-push
-- В облаке:  https://xafgeschfbsowypcchjv.supabase.co/functions/v1/send-push
--
-- do $$
-- declare v_id uuid;
-- begin
--   select id into v_id from vault.secrets where name = 'push_function_url';
--   if v_id is null then
--     perform vault.create_secret('http://kong:8000/functions/v1/send-push', 'push_function_url');
--   else
--     perform vault.update_secret(v_id, 'http://kong:8000/functions/v1/send-push');
--   end if;
--
--   select id into v_id from vault.secrets where name = 'push_service_role_key';
--   if v_id is null then
--     perform vault.create_secret('<SERVICE_ROLE_KEY>', 'push_service_role_key');
--   else
--     perform vault.update_secret(v_id, '<SERVICE_ROLE_KEY>');
--   end if;
-- end $$;

commit;
