-- ============================================================
-- BLOCK 2: Push-уведомления
--
-- Пересоздаёт триггер on_message_send_push и функцию
-- notify_push_on_message(). Триггер вызывает Edge Function
-- send-push через pg_net при INSERT в public.messages.
--
-- ВАЖНО: перед использованием задайте секреты Vault (см. конец файла).
-- URL имеет аварийный fallback на облачную функцию, service_role_key
-- обязан лежать в Vault.
-- ============================================================

create extension if not exists pg_net;

-- Уникальность нужна для upsert из клиента:
-- fcm_tokens.upsert(..., onConflict: 'user_id,fcm_token')
create unique index if not exists fcm_tokens_user_token_key
  on public.fcm_tokens (user_id, fcm_token);

-- ── 1. Функция-отправитель ──────────────────────────────────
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
  select decrypted_secret
    into v_url
    from vault.decrypted_secrets
   where name = 'push_function_url'
   limit 1;

  select decrypted_secret
    into v_key
    from vault.decrypted_secrets
   where name = 'push_service_role_key'
   limit 1;

  -- URL не является секретом: если в Vault пусто, используем облако.
  if v_url is null or btrim(v_url) = '' then
    v_url := 'https://xafgeschfbsowypcchjv.supabase.co/functions/v1/send-push';
  end if;

  if v_key is null or btrim(v_key) = '' then
    raise warning
      'send-push: secret push_service_role_key не задан в Vault — пуш пропущен';
    return new;
  end if;

  perform net.http_post(
    url := v_url,
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || v_key
    ),
    body := jsonb_build_object('record', to_jsonb(new))
  );

  return new;
exception
  when others then
    -- INSERT сообщения не должен падать из-за пуша.
    raise warning 'send-push trigger error: % (sqlstate %)', sqlerrm, sqlstate;
    return new;
end;
$$;

-- ── 2. Триггер ──────────────────────────────────────────────
drop trigger if exists on_message_send_push on public.messages;

create trigger on_message_send_push
  after insert on public.messages
  for each row
  execute function public.notify_push_on_message();

-- ── 3. Диагностика секретов ─────────────────────────────────
do $$
declare
  v_url int;
  v_key int;
begin
  select count(*) into v_url
    from vault.secrets where name = 'push_function_url';
  select count(*) into v_key
    from vault.secrets where name = 'push_service_role_key';

  if v_url = 0 then
    raise notice
      'send-push: push_function_url отсутствует — будет использован облачный fallback URL';
  end if;
  if v_key = 0 then
    raise warning
      'send-push: push_service_role_key отсутствует — уведомления НЕ будут отправляться';
  end if;
end $$;

-- ── 4. Задать секреты (ВЫПОЛНИТЬ ОТДЕЛЬНО) ──────────────────
-- Подставьте SERVICE_ROLE_KEY из Supabase -> Project Settings -> API.
--
-- do $$
-- declare v_id uuid;
-- begin
--   select id into v_id from vault.secrets where name = 'push_function_url';
--   if v_id is null then
--     perform vault.create_secret(
--       'https://xafgeschfbsowypcchjv.supabase.co/functions/v1/send-push',
--       'push_function_url'
--     );
--   else
--     perform vault.update_secret(
--       v_id,
--       'https://xafgeschfbsowypcchjv.supabase.co/functions/v1/send-push'
--     );
--   end if;
--
--   select id into v_id from vault.secrets where name = 'push_service_role_key';
--   if v_id is null then
--     perform vault.create_secret('<SERVICE_ROLE_KEY>', 'push_service_role_key');
--   else
--     perform vault.update_secret(v_id, '<SERVICE_ROLE_KEY>');
--   end if;
-- end $$;
