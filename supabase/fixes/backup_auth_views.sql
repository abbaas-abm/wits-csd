-- ==========================================================
-- Let the read-only wits_backup login (backup_role.sql) back up the
-- sign-in accounts. Run in the Supabase SQL editor after backup_role.sql;
-- safe to run again (e.g. after Supabase adds columns to auth.users).
--
-- Supabase doesn't let anyone grant other roles access to the auth
-- schema, so these views read auth.users and auth.identities with their
-- owner's (postgres's) access, and only wits_backup may read the views.
-- backup_mirror is not exposed through the API, so the app can't see it.
--
-- Generated columns are left out so the CSVs load straight back into
-- auth.users / auth.identities (see deploy/backup/backup.sh).
-- ==========================================================

create schema if not exists backup_mirror;
revoke all on schema backup_mirror from public;
grant usage on schema backup_mirror to wits_backup;

do $$
declare
  t text;
  cols text;
begin
  foreach t in array array['users', 'identities'] loop
    select string_agg(quote_ident(column_name), ', ' order by ordinal_position)
      into cols
      from information_schema.columns
     where table_schema = 'auth'
       and table_name = t
       and is_generated = 'NEVER';
    execute format('drop view if exists backup_mirror.%I', t);
    execute format('create view backup_mirror.%I as select %s from auth.%I', t, cols, t);
    execute format('revoke all on backup_mirror.%I from public, anon, authenticated, service_role', t);
    execute format('grant select on backup_mirror.%I to wits_backup', t);
  end loop;
end $$;

-- These grants from the first version of backup_role.sql do nothing
-- without schema access; tidy them away.
revoke select on auth.users, auth.identities from wits_backup;
