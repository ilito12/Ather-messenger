-- ============================================================================
--  Ather Messenger v3.0.1 — стикеры (Блок 1)
--  Идемпотентная миграция: таблицы, индексы, RLS, Storage bucket `stickers`.
--
--  Применение:
--    supabase db push
--  или вставить файл в Supabase Dashboard → SQL Editor.
-- ============================================================================

begin;

create extension if not exists pgcrypto;

-- ── 1. sticker_packs ────────────────────────────────────────────────────────
create table if not exists public.sticker_packs (
  id            uuid primary key default gen_random_uuid(),
  owner_id      uuid references auth.users(id) on delete cascade,
  name          text not null,
  title         text not null default '',
  thumbnail_url text,
  is_public     boolean not null default false,
  created_at    timestamptz not null default now()
);

-- Догоняем недостающие колонки, если таблица уже существовала.
alter table public.sticker_packs add column if not exists owner_id uuid;
alter table public.sticker_packs add column if not exists name text;
alter table public.sticker_packs add column if not exists title text default '';
alter table public.sticker_packs add column if not exists thumbnail_url text;
alter table public.sticker_packs add column if not exists is_public boolean default false;
alter table public.sticker_packs add column if not exists created_at timestamptz default now();

-- name/title могут быть NOT NULL в старой версии — не трогаем, если так.
update public.sticker_packs set title = coalesce(title, '') where title is null;
update public.sticker_packs set is_public = false where is_public is null;

create unique index if not exists sticker_packs_owner_name_uidx
  on public.sticker_packs (owner_id, name);

create index if not exists sticker_packs_public_idx
  on public.sticker_packs (is_public, created_at desc);

-- ── 2. sticker_items ───────────────────────────────────────────────────────
create table if not exists public.sticker_items (
  id         uuid primary key default gen_random_uuid(),
  pack_id    uuid not null references public.sticker_packs(id) on delete cascade,
  file_url   text not null,
  emoji      text,
  position   integer not null default 0,
  created_at timestamptz not null default now()
);

alter table public.sticker_items add column if not exists pack_id uuid;
alter table public.sticker_items add column if not exists file_url text;
alter table public.sticker_items add column if not exists emoji text;
alter table public.sticker_items add column if not exists position integer default 0;
alter table public.sticker_items add column if not exists created_at timestamptz default now();

create index if not exists sticker_items_pack_position_idx
  on public.sticker_items (pack_id, position);

-- ── 3. RLS ─────────────────────────────────────────────────────────────────
alter table public.sticker_packs enable row level security;
alter table public.sticker_items enable row level security;

drop policy if exists "sticker_packs_select" on public.sticker_packs;
create policy "sticker_packs_select"
  on public.sticker_packs
  for select
  to authenticated, anon
  using (is_public = true or owner_id = auth.uid());

drop policy if exists "sticker_packs_insert" on public.sticker_packs;
create policy "sticker_packs_insert"
  on public.sticker_packs
  for insert
  to authenticated
  with check (owner_id = auth.uid());

drop policy if exists "sticker_packs_update" on public.sticker_packs;
create policy "sticker_packs_update"
  on public.sticker_packs
  for update
  to authenticated
  using (owner_id = auth.uid())
  with check (owner_id = auth.uid());

drop policy if exists "sticker_packs_delete" on public.sticker_packs;
create policy "sticker_packs_delete"
  on public.sticker_packs
  for delete
  to authenticated
  using (owner_id = auth.uid());

drop policy if exists "sticker_items_select" on public.sticker_items;
create policy "sticker_items_select"
  on public.sticker_items
  for select
  to authenticated, anon
  using (
    exists (
      select 1
      from public.sticker_packs p
      where p.id = sticker_items.pack_id
        and (p.is_public = true or p.owner_id = auth.uid())
    )
  );

drop policy if exists "sticker_items_insert" on public.sticker_items;
create policy "sticker_items_insert"
  on public.sticker_items
  for insert
  to authenticated
  with check (
    exists (
      select 1
      from public.sticker_packs p
      where p.id = sticker_items.pack_id
        and p.owner_id = auth.uid()
    )
  );

drop policy if exists "sticker_items_update" on public.sticker_items;
create policy "sticker_items_update"
  on public.sticker_items
  for update
  to authenticated
  using (
    exists (
      select 1
      from public.sticker_packs p
      where p.id = sticker_items.pack_id
        and p.owner_id = auth.uid()
    )
  )
  with check (
    exists (
      select 1
      from public.sticker_packs p
      where p.id = sticker_items.pack_id
        and p.owner_id = auth.uid()
    )
  );

drop policy if exists "sticker_items_delete" on public.sticker_items;
create policy "sticker_items_delete"
  on public.sticker_items
  for delete
  to authenticated
  using (
    exists (
      select 1
      from public.sticker_packs p
      where p.id = sticker_items.pack_id
        and p.owner_id = auth.uid()
    )
  );

-- ── 4. Storage bucket `stickers` ───────────────────────────────────────────
insert into storage.buckets (id, name, public)
values ('stickers', 'stickers', true)
on conflict (id) do update set public = true;

drop policy if exists "stickers_public_read" on storage.objects;
create policy "stickers_public_read"
  on storage.objects
  for select
  to public
  using (bucket_id = 'stickers');

-- Прямая запись разрешена только в собственную папку <uid>/...
-- Edge Function пишет service-role-ключом и RLS обходит.
drop policy if exists "stickers_authenticated_insert" on storage.objects;
create policy "stickers_authenticated_insert"
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'stickers'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "stickers_authenticated_update" on storage.objects;
create policy "stickers_authenticated_update"
  on storage.objects
  for update
  to authenticated
  using (
    bucket_id = 'stickers'
    and (storage.foldername(name))[1] = auth.uid()::text
  )
  with check (
    bucket_id = 'stickers'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "stickers_authenticated_delete" on storage.objects;
create policy "stickers_authenticated_delete"
  on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'stickers'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

commit;
