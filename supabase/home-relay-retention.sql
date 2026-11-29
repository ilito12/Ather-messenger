-- ============================================================================
--  Ather Messenger — авто-очистка home relay
--  Выполнить на ДОМАШНЕМ Supabase (Studio → SQL Editor) или:
--    docker exec -i supabase-db psql -U postgres -d postgres < home-relay-retention.sql
--
--  Что делает:
--    раз в сутки в 03:17 удаляет из relay_messages записи старше 3 дней.
--    К этому моменту приложение уже выгрузило их в облако (upsert по id),
--    а домашний сервер — это временное хранилище копий, а не архив.
--
--  Если pg_cron в образе недоступен (create extension упадёт), используйте
--  fallback через cron хоста — setup_ather_server.sh делает это автоматически.
-- ============================================================================

create extension if not exists pg_cron;

-- Идемпотентно: сначала снимаем старую версию задания, если она была.
select cron.unschedule(jobid)
  from cron.job
 where jobname = 'ather_relay_cleanup';

select cron.schedule(
  'ather_relay_cleanup',
  '17 3 * * *',
  $$ delete from public.relay_messages
      where relayed_at < now() - interval '3 days' $$
);

-- Проверка, что задание создано:
--   select jobid, jobname, schedule, active from cron.job;
-- История запусков (появится после первого срабатывания):
--   select jobid, status, return_message, start_time
--     from cron.job_run_details order by start_time desc limit 5;

-- Разовая уборка «на сейчас», чтобы не ждать до ночи:
delete from public.relay_messages where relayed_at < now() - interval '3 days';
