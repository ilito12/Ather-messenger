-- Audit записи для действий ботов.
-- admin_actions_log.admin_id имеет FK на auth.users, поэтому telegram id
-- кладём в props (у бота нет строки в auth.users).

create table if not exists public.bot_audit_log (
  id           uuid primary key default gen_random_uuid(),
  telegram_id  bigint,
  action       text not null,
  props        jsonb not null default '{}'::jsonb,
  created_at   timestamptz not null default now()
);

create index if not exists bot_audit_log_created_idx
  on public.bot_audit_log (created_at desc);

create index if not exists bot_audit_log_action_idx
  on public.bot_audit_log (action, created_at desc);

alter table public.bot_audit_log enable row level security;

-- Бот ходит с service_role: RLS ему не мешает, но closed-by-default для всех.
drop policy if exists bot_audit_log_admin_read on public.bot_audit_log;
create policy bot_audit_log_admin_read on public.bot_audit_log
  for select to authenticated using (public.is_admin());

grant all on public.bot_audit_log to service_role;

-- Удобное представление для админки.
create or replace view public.bot_audit_recent as
  select id, telegram_id, action, props, created_at
  from public.bot_audit_log
  order by created_at desc
  limit 200;

grant select on public.bot_audit_recent to service_role;

notify pgrst, 'reload schema';
