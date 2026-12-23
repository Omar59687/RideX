begin;

-- Notifications Foreground Realtime Publication (Batch 6 — P9 Y07)
-- Enables Supabase Realtime postgres_changes (INSERT / UPDATE) on
-- public.notifications under the existing session-bound RLS policy
-- (`notifications_recipient_or_admin_select` from 20261203130000_p9_y02_notification_contracts.sql).
-- Existing RPCs (`user_list_notifications`, `user_unread_notification_count`,
-- `user_mark_notification_read`, `user_mark_all_notifications_read`) remain the
-- authoritative read/write contracts.
-- NOTE: Prepared locally; NOT deployed to hosted Supabase without authorization.

alter table public.notifications replica identity full;

do $$
begin
  if exists (
    select 1
    from pg_publication
    where pubname = 'supabase_realtime'
  ) and not exists (
    select 1
    from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'notifications'
  ) then
    alter publication supabase_realtime add table public.notifications;
  end if;
end $$;

commit;
