-- ═══════════════════════════════════════════════════════════════════════════
--  Ather v3.0.1 — reports + feed fixes (applied 2026-11-11 via MCP)
--
--  Fixes:
--    * content_reports.resolution + status CHECK (rejected, not ignored)
--    * submit_report RPC with duplicate protection
--    * admin_resolve_report rewired to content_reports (BAN/WARN/SKIP)
--    * admin_list_reports returns resolution/resolved_by/resolved_at
--    * feed soft-delete columns, author/admin RLS, feed_soft_delete_post
--    * feed_views unique index for feed_mark_view
--    * comments_count decrement on soft delete
-- ═══════════════════════════════════════════════════════════════════════════

alter table public.content_reports add column if not exists resolution text;
update public.content_reports set status = 'rejected' where status = 'ignored';

alter table public.content_reports drop constraint if exists content_reports_status_check;
alter table public.content_reports
  add constraint content_reports_status_check
  check (status in ('pending', 'resolved', 'rejected'));

create unique index if not exists content_reports_reporter_message_uq
  on public.content_reports (reporter_id, message_id)
  where message_id is not null;

-- ── submit_report ──────────────────────────────────────────────────────────
create or replace function public.submit_report(
  p_message_id uuid,
  p_reason text,
  p_comment text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_uid     uuid := auth.uid();
  v_msg     record;
  v_reason  text := left(trim(coalesce(p_reason, '')), 200);
  v_comment text := left(trim(coalesce(p_comment, '')), 500);
  v_text    text;
  v_id      uuid;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'not_authenticated');
  end if;
  if length(v_reason) < 3 then
    return jsonb_build_object('ok', false, 'error', 'reason_too_short');
  end if;

  select id, chat_id, sender_id into v_msg
    from public.messages where id = p_message_id;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'message_not_found');
  end if;
  if v_msg.sender_id = v_uid then
    return jsonb_build_object('ok', false, 'error', 'cannot_report_self');
  end if;
  if not public.can_read_chat(v_msg.chat_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;

  v_text := v_reason;
  if v_comment <> '' then
    v_text := v_text || ' · ' || v_comment;
  end if;

  begin
    insert into public.content_reports
      (reporter_id, reported_user_id, chat_id, message_id, reason, status, auto_flagged)
    values
      (v_uid, v_msg.sender_id, v_msg.chat_id, p_message_id, v_text, 'pending', false)
    returning id into v_id;
  exception when unique_violation then
    return jsonb_build_object('ok', false, 'error', 'already_reported');
  end;

  return jsonb_build_object('ok', true, 'report_id', v_id, 'status', 'pending');
end;
$$;

revoke all on function public.submit_report(uuid, text, text) from public, anon;
grant execute on function public.submit_report(uuid, text, text) to authenticated;

-- ── admin_resolve_report ───────────────────────────────────────────────────
create or replace function public.admin_resolve_report(
  p_report_id uuid,
  p_action text,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_uid    uuid := auth.uid();
  v_action text := lower(trim(coalesce(p_action, 'ignore')));
  v_reason text := nullif(trim(coalesce(p_reason, '')), '');
  v_status text;
  v_report record;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'not_authenticated');
  end if;
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  if v_action not in ('ban', 'warn', 'skip', 'ignore') then
    return jsonb_build_object('ok', false, 'error', 'unsupported_action');
  end if;

  select id, reporter_id, reported_user_id, chat_id, message_id, reason
    into v_report
    from public.content_reports where id = p_report_id;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'report_not_found');
  end if;

  v_status := case when v_action in ('skip', 'ignore') then 'rejected' else 'resolved' end;

  if v_action = 'ban' and v_report.reported_user_id is not null then
    perform public.admin_ban_user(
      v_report.reported_user_id, coalesce(v_reason, 'Нарушение правил'), 0
    );
  elsif v_action = 'warn' and v_report.reported_user_id is not null then
    perform public.admin_warn_user(
      v_report.reported_user_id, coalesce(nullif(v_reason, ''), 'Нарушение правил')
    );
  end if;

  update public.content_reports
     set status = v_status,
         resolution = v_action,
         resolved_by = v_uid,
         resolved_at = now()
   where id = p_report_id;

  insert into public.moderation_log
    (action, target_user, target_id, moderator_id, actor_id, chat_id, message_id, details, meta)
  values
    ('resolve_report', v_report.reported_user_id::text, v_report.reported_user_id,
     v_uid, v_uid, v_report.chat_id, v_report.message_id,
     jsonb_build_object('report_id', p_report_id, 'action', v_action,
                        'status', v_status, 'reason', v_reason),
     jsonb_build_object('report_id', p_report_id, 'action', v_action,
                        'status', v_status, 'reason', v_reason));

  return jsonb_build_object(
    'ok', true, 'report_id', p_report_id, 'status', v_status,
    'resolution', v_action, 'resolved_at', now()
  );
end;
$$;

revoke all on function public.admin_resolve_report(uuid, text, text) from public, anon;
grant execute on function public.admin_resolve_report(uuid, text, text) to authenticated, service_role;

-- ── admin_list_reports ─────────────────────────────────────────────────────
create or replace function public.admin_list_reports(
  p_status text default 'pending',
  p_limit integer default 100,
  p_offset integer default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_role text;
  v_rows jsonb;
  v_status text := nullif(trim(coalesce(p_status, '')), '');
begin
  if auth.uid() is not null then
    select role into v_role from public.user_roles where user_id = auth.uid();
    if coalesce(v_role, '') not in
       ('root','admin_1','admin_2','admin_3','admin_4','admin_5','moderator') then
      raise exception 'forbidden' using errcode = '42501';
    end if;
  end if;

  select coalesce(jsonb_agg(to_jsonb(t)), '[]'::jsonb) into v_rows
    from (
      select r.id, r.reporter_id, r.reported_user_id, r.chat_id, r.message_id,
             r.reason, r.status, r.resolution, r.auto_flagged,
             r.resolved_by, r.resolved_at, r.created_at,
             rp.username as reporter_username,
             ru.username as reported_username,
             ru.full_name as reported_full_name
        from public.content_reports r
        left join public.profiles rp on rp.id = r.reporter_id
        left join public.profiles ru on ru.id = r.reported_user_id
       where (v_status is null or v_status = 'all' or r.status = v_status
              or (v_status = 'rejected' and r.status = 'ignored'))
       order by r.created_at desc
       limit greatest(1, least(coalesce(p_limit, 100), 500))
      offset greatest(0, coalesce(p_offset, 0))
    ) t;
  return v_rows;
end;
$$;

revoke all on function public.admin_list_reports(text, integer, integer) from public, anon;
grant execute on function public.admin_list_reports(text, integer, integer) to authenticated, service_role;

-- ── Feed: soft delete + RLS ────────────────────────────────────────────────
alter table public.feed_posts add column if not exists deleted_at timestamptz;
alter table public.feed_posts add column if not exists deleted_by uuid;
alter table public.feed_comments add column if not exists deleted_at timestamptz;
alter table public.feed_comments add column if not exists deleted_by uuid;

drop policy if exists feed_posts_insert on public.feed_posts;
drop policy if exists feed_posts_update on public.feed_posts;
drop policy if exists feed_posts_delete on public.feed_posts;
create policy feed_posts_insert on public.feed_posts
  for insert to authenticated with check (auth.uid() = author_id);
create policy feed_posts_update on public.feed_posts
  for update to authenticated
  using (auth.uid() = author_id or public.is_admin())
  with check (auth.uid() = author_id or public.is_admin());
create policy feed_posts_delete on public.feed_posts
  for delete to authenticated
  using (auth.uid() = author_id or public.is_admin());

drop policy if exists feed_comments_insert on public.feed_comments;
drop policy if exists feed_comments_update on public.feed_comments;
drop policy if exists feed_comments_delete on public.feed_comments;
create policy feed_comments_insert on public.feed_comments
  for insert to authenticated with check (auth.uid() = author_id);
create policy feed_comments_update on public.feed_comments
  for update to authenticated
  using (auth.uid() = author_id or public.is_admin())
  with check (auth.uid() = author_id or public.is_admin());
create policy feed_comments_delete on public.feed_comments
  for delete to authenticated
  using (auth.uid() = author_id or public.is_admin());

create or replace function public.feed_soft_delete_post(p_post_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_author uuid;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'not_authenticated');
  end if;
  select author_id into v_author from public.feed_posts where id = p_post_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'post_not_found');
  end if;
  if v_author <> v_uid and not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;

  update public.feed_posts
     set is_deleted = true, deleted_at = now(), deleted_by = v_uid
   where id = p_post_id;
  update public.feed_comments
     set is_deleted = true, deleted_at = now(), deleted_by = v_uid
   where post_id = p_post_id and is_deleted = false;
  return jsonb_build_object('ok', true, 'post_id', p_post_id);
end;
$$;

revoke all on function public.feed_soft_delete_post(uuid) from public, anon;
grant execute on function public.feed_soft_delete_post(uuid) to authenticated;

-- ── Feed: views / votes / comment counters ─────────────────────────────────
create unique index if not exists feed_views_post_user_uq
  on public.feed_views (post_id, user_id);

revoke all on function public.feed_mark_view(uuid) from public, anon;
grant execute on function public.feed_mark_view(uuid) to authenticated;

revoke all on function public.feed_vote(text, uuid, integer) from public, anon;
grant execute on function public.feed_vote(text, uuid, integer) to authenticated;

create or replace function public.feed_on_comment_soft_delete()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if coalesce(old.is_deleted, false) = false and coalesce(new.is_deleted, false) = true then
    update public.feed_posts
       set comments_count = greatest(0, comments_count - 1)
     where id = new.post_id;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_feed_comment_soft_delete on public.feed_comments;
create trigger trg_feed_comment_soft_delete
after update of is_deleted on public.feed_comments
for each row execute function public.feed_on_comment_soft_delete();

notify pgrst, 'reload schema';
