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

QUADLET_DIR="$HOME/.config/containers/systemd"
USER_UNIT_DIR="$HOME/.config/systemd/user"
PROJECT_DIR="$HOME/projects/immich-iac"
DATA_DIR="/srv/immich-data"
PODMAN_SOCK="/run/user/$UID/podman/podman.sock"


log "$I" "Preparing directories and files."
mkdir -p "$QUADLET_DIR"
mkdir -p "$USER_UNIT_DIR"
mkdir -p "$DATA_DIR/postgres"
mkdir -p "$DATA_DIR/model-cache"
mkdir -p "$DATA_DIR/upload"
mkdir -p "$DATA_DIR/backups"

log "$I" "Correct rights."
chmod 644 "$PROJECT_DIR/immich.env"
chmod 755 "$DATA_DIR/backups"
chmod +x "$PROJECT_DIR/backup-db.sh"

log "$I" "Containers. Creating Quadlet network symlinks."
ln -sf "$PROJECT_DIR/immich-db.container" "$QUADLET_DIR/"
ln -sf "$PROJECT_DIR/immich-redis.container" "$QUADLET_DIR/"
ln -sf "$PROJECT_DIR/immich-ml.container" "$QUADLET_DIR/"
ln -sf "$PROJECT_DIR/immich-server.container" "$QUADLET_DIR/"

log "$I" "Services and timers. Creating systemd unit symlinks."
ln -sf "$PROJECT_DIR/immich-backup.service" "$USER_UNIT_DIR/"
ln -sf "$PROJECT_DIR/immich-backup.timer" "$USER_UNIT_DIR/"

log "$I" "Reloading systemd configuration"
systemctl --user daemon-reload

log "$I" "Restart services"
systemctl --user restart immich-server.service

log "$I" "Enable and restart timers"
systemctl --user enable immich-backup.timer
systemctl --user restart immich-backup.timer

log "$I" "Check status... Please, waiting."
sleep 3
systemctl --user status immich-server.service --no-pager
podman ps --filter name=immich-server
systemctl --user list-timers --no-pager
log "$S" "Service deployed."
