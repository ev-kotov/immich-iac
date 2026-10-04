#!/usr/bin/env bash
set -e

QUADLET_DIR="/home/kot/.config/containers/systemd"
USER_UNIT_DIR="/home/kot/.config/systemd/user"
PROJECT_DIR="/home/kot/projects/immich-iac"
DATA_DIR="/srv/immich-data"
PODMAN_SOCK="/run/user/$UID/podman/podman.sock"

echo "=== Проверка окружения ==="

if [ ! -S "$PODMAN_SOCK" ]; then
    echo "⚠️  Внимание: сокет Podman не найден в $PODMAN_SOCK"
    echo "Убедитесь, что служба podman.socket запущена: 'systemctl --user enable --now podman.socket'"
fi

echo "=== Подготовка каталогов данных на /srv ==="
mkdir -p "$DATA_DIR/postgres"
mkdir -p "$DATA_DIR/model-cache"
mkdir -p "$DATA_DIR/upload"
mkdir -p "$DATA_DIR/backups"

chmod 755 "$DATA_DIR/backups"

echo "=== Корректировка прав доступа ==="
chmod 644 "$PROJECT_DIR/immich.env"
chmod +x "$PROJECT_DIR/backup-db.sh"

echo "=== Генерация restic.exclude ==="
cat << 'EOF' > "$PROJECT_DIR/restic.exclude"
/srv/immich-data/postgres
EOF
chmod 644 "$PROJECT_DIR/restic.exclude"

echo "=== Проверка и подготовка директорий systemd ==="
mkdir -p "$QUADLET_DIR"
mkdir -p "$USER_UNIT_DIR"

echo "=== Очистка старых ошибочных символических ссылок ==="
rm -f "$QUADLET_DIR/immich-backup.service" "$QUADLET_DIR/immich-backup.timer"
rm -f "$QUADLET_DIR/podman-prune.service" "$QUADLET_DIR/podman-prune.timer"

echo "=== Линковка Quadlet-юнитов (контейнеры и сети) ==="
ln -sf "$PROJECT_DIR/traefik-public.network" "$QUADLET_DIR/"
ln -sf "$PROJECT_DIR/immich-db.container" "$QUADLET_DIR/"
ln -sf "$PROJECT_DIR/immich-redis.container" "$QUADLET_DIR/"
ln -sf "$PROJECT_DIR/immich-ml.container" "$QUADLET_DIR/"
ln -sf "$PROJECT_DIR/immich-server.container" "$QUADLET_DIR/"

echo "=== Линковка стандартных пользовательских юнитов (сервисы и таймеры) ==="
ln -sf "$PROJECT_DIR/immich-backup.service" "$USER_UNIT_DIR/"
ln -sf "$PROJECT_DIR/immich-backup.timer" "$USER_UNIT_DIR/"
ln -sf "$PROJECT_DIR/podman-prune.service" "$USER_UNIT_DIR/"
ln -sf "$PROJECT_DIR/podman-prune.timer" "$USER_UNIT_DIR/"

echo "=== Включение linger для пользователя kot ==="
loginctl enable-linger kot

echo "=== Перезагрузка конфигурации systemd ==="
systemctl --user daemon-reload

echo "=== Запуск основного стека Immich ==="
systemctl --user restart immich-server.service

echo "=== Активация таймеров обслуживания ==="
systemctl --user enable immich-backup.timer podman-prune.timer
systemctl --user restart immich-backup.timer podman-prune.timer

echo "=== [УСПЕХ] Инфраструктура Immich развёрнута! ==="
echo "💡 Примечание: при последующих перезагрузках сервера бэкап"
echo "   выполнится ровно через 6 минут после старта, давая базе"
echo "   данных время на инициализацию."
echo ""
echo "=== Текущий статус пользовательских таймеров: ==="
systemctl --user list-timers --no-pager