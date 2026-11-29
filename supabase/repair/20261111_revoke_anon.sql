-- ═══════════════════════════════════════════════════════════════════════════
--  Security hardening: revoke EXECUTE on sensitive SECURITY DEFINER functions
--  from anon/public. Authenticated users keep access where the function body
--  already checks is_admin()/auth.uid().
-- ═══════════════════════════════════════════════════════════════════════════

do $$
declare
  r record;
begin
  for r in
    select p.oid::regprocedure as sig
    from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and (
        p.proname = any (array[
          'admin_ban_user','admin_clear_cache','admin_force_logout','admin_get_live_users',
          'admin_get_profile_full','admin_get_user_card','admin_list_audit','admin_list_reports',
          'admin_list_users','admin_log_impersonation','admin_metrics','admin_nuke_chat',
          'admin_resolve_report','admin_set_shadowban','admin_set_user_role',
          'admin_toggle_feature_flag','admin_unban_user','admin_warn_user','run_sentinel',
          'sentinel_nightly_cleanup','admin_dashboard_stats','admin_activity_series',
          'request_admin_job','auto_assign_root',
          'activate_premium','activate_premium_by_request','apply_payment_success',
          'finalize_payment','consume_promocode','redeem_free_promo','validate_promocode',
          'preview_promo','grant_premium','get_user_limits','ban_all_chat_members',
          'create_invite_link','create_new_chat','create_public_chat','delete_message',
          'demote_member','feed_mark_view','feed_vote','find_or_create_direct_chat',
          'get_or_create_direct_chat','get_user_profile','forward_message','join_by_invite',
          'join_chat_by_invite','join_public_chat','kick_user_from_chat','leave_chat',
          'list_chat_kicks','log_analytics_batch','logout_all_other_sessions',
          'mark_chat_read','mark_media_ready','mute_member','my_admin_level',
          'my_profile_full','promote_member','resolve_join_request','restore_message',
          'search_users','search_public_chats','search_profile_by_phone',
          'find_profile','find_profile_by_phone','find_profile_by_short_id',
          'send_message_guarded','toggle_broadcast_mode','toggle_message_reaction',
          'transfer_ownership','unkick_user','unmute_member','get_admin_level',
          'get_visible_messages','get_chats_with_unread','get_presence','is_user_banned',
          'can_read_chat','can_view_presence','is_chat_member','is_chat_owner',
          'is_chat_participant','update_presence','touch_presence','check_login_block',
          'clear_login_attempts','check_message_rate_limit',
          'check_message_send_permissions','handle_new_user','handle_new_message',
          'handle_new_message_push','notify_push_on_message','on_message_read_insert',
          'prevent_role_escalation','sync_moderation_log_aliases','sync_premium_to_profiles',
          'update_feed_votes','update_chat_last_message','update_chat_member_count',
          'feed_on_comment_delete','feed_on_comment_insert','feed_recalc_hot_score',
          'feed_votes_hot_score_trigger','trigger_send_notification','trigger_send_push',
          'trigger_send_push_notification','trigger_smart_processor','send_push_notification',
          'decrement_chat_messages'
        ])
      )
  loop
    execute format('revoke all on function %s from public, anon', r.sig);
  end loop;
end;
$$;

-- The tables behind the new dashboard must not be anon-readable either
-- (RLS policies already limit rows to admins; this closes the grant too).
revoke all on public.admin_jobs from anon;
revoke all on public.bot_heartbeat from anon;

notify pgrst, 'reload schema';
