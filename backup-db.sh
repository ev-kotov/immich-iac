#!/usr/bin/env bash
set -e

source "$HOME/projects/podman-sh-lib/lib/podman.sh"

BACKUP_DIR="/srv/immich-data/backups"
ENV_FILE="$HOME/projects/immich-iac/immich.env"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

base_log_step "Preparing directories and files."
mkdir -p "$BACKUP_DIR"

export $(grep -E '^(POSTGRES_USER|POSTGRES_PASSWORD|POSTGRES_DB)=' "$ENV_FILE" | xargs)

if ! podman ps --format '{{.Names}}' | grep -q "^immich-db$"; then
    base_log_error "Container immich-db not started. Backup inposible." >&2
    exit 1
fi

base_log_step "Run backup and rotation."

podman exec -e PGPASSWORD="$POSTGRES_PASSWORD" immich-db \
    pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -F c \
    | gzip > "$BACKUP_DIR/immich_db_$TIMESTAMP.sql.gz"

podman_marker_set "$BACKUP_DIR/.last-dump-is-ok"

find "$BACKUP_DIR" -type f -name "immich_db_*.sql.gz" -mtime +3 -delete

MSG="Backup completed and saved to $BACKUP_DIR"

base_log_ok "$MSG"

source "$HOME/projects/notify-sh-lib/lib/email.sh"
email_send "genre-grunt-dander@duck.com" "Systemd notify - immich database backup" "$MSG" 