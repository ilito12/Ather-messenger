-- ============================================================================
--  Ather Messenger — close RLS backdoor
--  Удаляем разведочно-тестовую политику temp_read_all (USING true / CHECK true),
--  которая полностью компрометирует Row Level Security:
--    на chats, chat_participants, messages, profiles.
--
--  Почему это безопасно:
--   1) direct-чаты: find_or_create_direct_chat — SECURITY DEFINER,
--      RLS не применяется, обе строки участников вставляет владелец функции.
--   2) messages: в 20261104090000 уже есть select/insert/update/delete;
--      can_read_chat учитывает участников и публичные чаты.
--   3) chats: chats_select покрывает участников (can_read_chat) и создателя,
--      плюс публичные чаты (is_public) для поиска.
--   4) profiles: profiles_select_all / insert_own / update_own / delete_own.
--   5) Всё остальное (реакции, кик/мьют, presence, push, админка) идёт через
--      SECURITY DEFINER RPC или service-role — RLS их не касается.
--
--  Откат: см. supabase/backups/policies_backup_20261104.txt
-- ============================================================================

begin;

drop policy if exists temp_read_all on public.chats;
drop policy if exists temp_read_all on public.chat_participants;
drop policy if exists temp_read_all on public.messages;
drop policy if exists temp_read_all on public.profiles;

commit;
