#!/usr/bin/env bash
set -e

log() {
    echo "[$(date +'%Y-%m-%dT%H:%M:%S%z')] [$1] $2"
}

I="INFO"
W="WARNING"
E="ERROR"
S="SUCCESS"

log "$I" "Checking environment."
log "$I" "User: $USER."
log "$I" "Home directory: $HOME."

BACKUP_DIR="/srv/immich-data/backups"
ENV_FILE="$HOME/projects/immich-iac/immich.env"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

log "$I" "Preparing directories and files."
mkdir -p "$BACKUP_DIR"

export $(grep -E '^(POSTGRES_USER|POSTGRES_PASSWORD|POSTGRES_DB)=' "$ENV_FILE" | xargs)

if ! podman ps --format '{{.Names}}' | grep -q "^immich-db$"; then
    log "$E" "Com=ntainer immich-db not started. Backup inposible." >&2
    exit 1
fi

log "$I" "Run backup Immich DB and rotation."

podman exec -e PGPASSWORD="$POSTGRES_PASSWORD" immich-db \
    pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -F c \
    | gzip > "$BACKUP_DIR/immich_db_$TIMESTAMP.sql.gz"

find "$BACKUP_DIR" -type f -name "immich_db_*.sql.gz" -mtime +3 -delete

log "$S" "Backup saved in $BACKUP_DIR"