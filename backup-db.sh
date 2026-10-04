#!/usr/bin/env bash
set -e

BACKUP_DIR="/srv/immich-data/backups"
ENV_FILE="/home/kot/projects/immich-iac/immich.env"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

mkdir -p "$BACKUP_DIR"

export $(grep -E '^(POSTGRES_USER|POSTGRES_PASSWORD|POSTGRES_DB)=' "$ENV_FILE" | xargs)

if ! podman ps --format '{{.Names}}' | grep -q "^immich-db$"; then
    echo "Ошибка: контейнер immich-db не запущен. Бэкап невозможен." >&2
    exit 1
fi

echo "=== Запуск резервного копирования БД Immich ==="
podman exec -e PGPASSWORD="$POSTGRES_PASSWORD" immich-db \
    pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -F c \
    | gzip > "$BACKUP_DIR/immich_db_$TIMESTAMP.sql.gz"

find "$BACKUP_DIR" -type f -name "immich_db_*.sql.gz" -mtime +3 -delete

echo "=== [УСПЕХ] Дамп сохранён в $BACKUP_DIR ==="