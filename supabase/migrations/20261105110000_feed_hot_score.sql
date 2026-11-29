-- ============================================================
-- BLOCK 1: Ather Feed — hot_score
-- Ошибка 42703: column feed_posts.hot_score does not exist
--
-- 1) добавляет feed_posts.hot_score (default 0, not null)
-- 2) считает Reddit Hot Score при каждом голосе:
--    log10(max(1, votes)) + sign(votes) * age_seconds / 45000
-- 3) бэкфиллит уже существующие посты
-- ============================================================

-- ── 1. Колонка ───────────────────────────────────────────────
alter table public.feed_posts
  add column if not exists hot_score double precision;

-- Если колонку когда-то добавили вручную без default — нормализуем.
update public.feed_posts
   set hot_score = 0
 where hot_score is null;

alter table public.feed_posts
  alter column hot_score set default 0;

alter table public.feed_posts
  alter column hot_score set not null;

create index if not exists feed_posts_hot_score_idx
  on public.feed_posts (hot_score desc);

create index if not exists feed_votes_post_id_idx
  on public.feed_votes (post_id);

-- ── 2. Пересчёт hot_score для одного поста ───────────────────
-- votes  = сумма голосов (+1 / -1) из feed_votes
-- age    = секунды с момента создания поста
-- Формула: log10(max(1, votes)) + sign(votes) * age / 45000
create or replace function public.feed_recalc_hot_score(p_post_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_votes   numeric := 0;
  v_created timestamptz;
  v_age     numeric := 0;
  v_hot     double precision;
begin
  if p_post_id is null then
    return;
  end if;

  select p.created_at
    into v_created
    from public.feed_posts p
   where p.id = p_post_id;

  -- Пост уже удалён — считать нечего.
  if v_created is null then
    return;
  end if;

  select coalesce(sum(v.vote), 0)::numeric
    into v_votes
    from public.feed_votes v
   where v.post_id = p_post_id;

  v_age := greatest(
    0,
    extract(epoch from (now() - v_created))::numeric
  );

  v_hot := (
    log(10::numeric, greatest(1::numeric, v_votes))
    + sign(v_votes) * v_age / 45000.0
  )::double precision;

  update public.feed_posts
     set hot_score = v_hot
   where id = p_post_id;
end;
$$;

-- ── 3. Триггер на голоса ─────────────────────────────────────
create or replace function public.feed_votes_hot_score_trigger()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'DELETE' then
    perform public.feed_recalc_hot_score(old.post_id);
    return old;
  end if;

  -- На всякий случай: если у голоса поменялся пост — пересчитываем оба.
  if tg_op = 'UPDATE' and old.post_id is distinct from new.post_id then
    perform public.feed_recalc_hot_score(old.post_id);
  end if;

  perform public.feed_recalc_hot_score(new.post_id);
  return new;
end;
$$;

drop trigger if exists feed_votes_hot_score on public.feed_votes;

create trigger feed_votes_hot_score
  after insert or update of vote, post_id or delete
  on public.feed_votes
  for each row
  execute function public.feed_votes_hot_score_trigger();

-- ── 4. Бэкфилл существующих постов ───────────────────────────
update public.feed_posts p
   set hot_score = (
     select (
       log(
         10::numeric,
         greatest(1::numeric, coalesce(sum(v.vote), 0)::numeric)
       )
       + sign(coalesce(sum(v.vote), 0)::numeric)
         * greatest(
             0,
             extract(epoch from (now() - p.created_at))::numeric
           )
         / 45000.0
     )::double precision
       from public.feed_votes v
      where v.post_id = p.id
   );

-- Посты без голосов: sign(0) = 0, log10(1) = 0 → 0.
update public.feed_posts p
   set hot_score = 0
 where not exists (
   select 1 from public.feed_votes v where v.post_id = p.id
 );

-- PostgREST мог закэшировать схему без новой колонки.
notify pgrst, 'reload schema';
