-- ==========================================================
-- Read-only database login for the nightly backups
-- (deploy/backup/backup.sh). Run in the Supabase SQL editor.
--
-- 1. Replace CHANGE-ME below with a long random password: letters and
--    numbers only, so it works unescaped in a connection string.
-- 2. Run it.
-- 3. Put this line in the server's .env (and .env.local), with the same
--    password:
--    BACKUP_DATABASE_URL=postgresql://wits_backup.glxcwndygdowqmptrxbq:CHANGE-ME@aws-1-eu-west-1.pooler.supabase.com:5432/postgres
--
-- The role can read the app's tables and file records, and nothing else.
-- Every session it opens is read-only. Sign-in accounts are reached
-- through backup_auth_views.sql (run that next).
-- bypassrls lets pg_dump read tables that have row level security on.
-- ==========================================================

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'wits_backup') then
    create role wits_backup with login bypassrls connection limit 2;
  end if;
end $$;

alter role wits_backup with password 'CHANGE-ME';
alter role wits_backup set default_transaction_read_only = on;

grant usage on schema public, storage to wits_backup;
grant select on all tables in schema public to wits_backup;
grant select on all sequences in schema public to wits_backup;
alter default privileges in schema public grant select on tables to wits_backup;
alter default privileges in schema public grant select on sequences to wits_backup;
grant select on storage.buckets, storage.objects to wits_backup;
