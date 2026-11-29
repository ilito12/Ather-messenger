-- ============================================================================
--  Ather Messenger — Premium stack v3.0.1
--  1) user_subscriptions: история интервалов подписки (ledger).
--     Не заменяет user_roles.premium_until — это источник истины для
--     текущего статуса, а таблица ведёт ИСТОРИЮ начислений (для админки,
--     семейной подписки и споров с пользователями).
--  2) feature_flags seed: voice_messages (микрофон в чате управляется флагом).
--  Идемпотентно.
-- ============================================================================

begin;

-- ── 1. user_subscriptions ───────────────────────────────────────────────────
create table if not exists public.user_subscriptions (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users(id) on delete cascade,
  plan_id     text not null,
  starts_at   timestamptz not null default now(),
  ends_at     timestamptz not null,
  source      text not null default 'payment'
              check (source in ('payment', 'promo', 'admin', 'family')),
  payment_id  uuid references public.payments(id) on delete set null,
  created_at  timestamptz not null default now()
);

create index if not exists user_subscriptions_user_idx
  on public.user_subscriptions (user_id, ends_at desc);

alter table public.user_subscriptions enable row level security;

drop policy if exists user_subscriptions_select_own on public.user_subscriptions;
create policy user_subscriptions_select_own on public.user_subscriptions
  for select to authenticated
  using (user_id = auth.uid());

-- Вставку делает только сервисная роль (webhook/edge functions) — она
-- обходит RLS, отдельной insert-политики не даём умышленно.

-- ── 2. feature_flags: voice_messages ────────────────────────────────────────
insert into public.feature_flags (key, enabled, description)
values ('voice_messages', true, 'Голосовые сообщения: кнопка микрофона в чате')
on conflict (key) do nothing;

commit;
