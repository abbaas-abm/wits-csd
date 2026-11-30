#!/bin/sh
# Nightly Supabase database backup (runs in the `backup` compose service).
#
# Runs once at start-up and then every night at 02:30 SAST, writing these
# files per run into /backups (mounted from /var/backups/wits-csd on the
# host) and keeping BACKUP_KEEP_DAYS days of them:
#
#   wits-csd_<stamp>_app.dump              the app: every table, function,
#                                          trigger and policy in the public
#                                          schema, with data (pg_dump)
#   wits-csd_<stamp>_storage.dump          file records: storage.buckets and
#                                          storage.objects, data only (pg_dump)
#   wits-csd_<stamp>_auth_users.csv        sign-in accounts (auth.users)
#   wits-csd_<stamp>_auth_identities.csv   their sign-in methods (auth.identities)
#
# Supabase owns the auth and storage schemas, so they can't be dumped whole;
# a fresh Supabase project already has their structure, so the data above is
# what a restore needs. The auth CSVs come from the backup_mirror views
# (supabase/fixes/backup_auth_views.sql).
#
# Needs BACKUP_DATABASE_URL: a Supabase "Session pooler" connection string
# (port 5432) for the read-only wits_backup role:
#   postgresql://wits_backup.<project-ref>:<password>@<pooler-host>:5432/postgres
#
# Restore into a Supabase project, as postgres, in this order:
#   pg_restore --no-owner --no-privileges -d "$DB" <stamp>_app.dump
#   psql "$DB" -c "\copy auth.users ($(head -1 <stamp>_auth_users.csv)) from '<stamp>_auth_users.csv' with (format csv, header)"
#   psql "$DB" -c "\copy auth.identities ($(head -1 <stamp>_auth_identities.csv)) from '<stamp>_auth_identities.csv' with (format csv, header)"
#   pg_restore --data-only -d "$DB" <stamp>_storage.dump
# (The photos themselves live in Supabase Storage, not in these files.)
set -u

DIR=/backups
KEEP_DAYS="${BACKUP_KEEP_DAYS:-14}"
# 00:30 UTC = 02:30 SAST
RUN_AT_SECONDS=1800

log() {
  echo "[backup] $(date -u +%FT%TZ) $*"
}

finish() {
  # $1 = output file, $2 = exit status of the command that wrote $1.partial
  if [ "$2" -eq 0 ]; then
    mv "$1.partial" "$1"
    log "wrote $(basename "$1") ($(du -h "$1" | cut -f1))"
  else
    rm -f "$1.partial"
    log "FAILED: $(basename "$1")" >&2
  fi
}

dump() {
  # $1 = output file, rest = pg_dump options
  out="$1"
  shift
  pg_dump "$BACKUP_DATABASE_URL" --format=custom "$@" --file="$out.partial"
  finish "$out" $?
}

export_csv() {
  # $1 = output file, $2 = view in backup_mirror
  psql "$BACKUP_DATABASE_URL" -X -q -v ON_ERROR_STOP=1 \
    -c "copy (select * from backup_mirror.$2) to stdout with (format csv, header)" \
    > "$1.partial"
  finish "$1" $?
}

backup() {
  stamp=$(date -u +%Y-%m-%d_%H%M)
  base="$DIR/wits-csd_${stamp}"
  dump "${base}_app.dump" --no-owner --no-privileges --schema=public
  dump "${base}_storage.dump" --data-only \
    --table=storage.buckets --table=storage.objects
  export_csv "${base}_auth_users.csv" users
  export_csv "${base}_auth_identities.csv" identities
  find "$DIR" -name 'wits-csd_*' -mtime +"$KEEP_DAYS" -delete
}

if [ -z "${BACKUP_DATABASE_URL:-}" ]; then
  log "BACKUP_DATABASE_URL is not set; backups are disabled."
  exec sleep infinity
fi

# Account data: keep the files readable by root only.
umask 077
mkdir -p "$DIR"
backup

while true; do
  now=$(date -u +%s)
  since_midnight=$((now % 86400))
  wait=$(( (86400 + RUN_AT_SECONDS - since_midnight) % 86400 ))
  [ "$wait" -eq 0 ] && wait=86400
  sleep "$wait"
  backup
done
