#!/usr/bin/env bash
set -e

PODMAN_SH_LIB="$HOME/projects/podman-sh-lib"
source "$PODMAN_SH_LIB/lib/podman.sh"

QUADLET_DIR="$HOME/.config/containers/systemd"
USER_UNIT_DIR="$HOME/.config/systemd/user"
PROJECT_DIR="$HOME/projects/immich-iac"
DATA_DIR="/srv/immich-data"
PODMAN_SOCK="/run/user/$UID/podman/podman.sock"

base_log_step "Preparing directories and files."

mkdir -p "$DATA_DIR/postgres"
mkdir -p "$DATA_DIR/model-cache"
mkdir -p "$DATA_DIR/upload"
mkdir -p "$DATA_DIR/backups"

base_log_step "Correct rights."

chmod 755 "$DATA_DIR/backups"
chmod 644 "$PROJECT_DIR/immich.env"
chmod +x "$PROJECT_DIR/backup-db.sh"

base_log_step "Containers. Creating Quadlet symlinks."

ln -sf "$PROJECT_DIR/immich-db.container" "$QUADLET_DIR/"
ln -sf "$PROJECT_DIR/immich-redis.container" "$QUADLET_DIR/"
ln -sf "$PROJECT_DIR/immich-ml.container" "$QUADLET_DIR/"
ln -sf "$PROJECT_DIR/immich-server.container" "$QUADLET_DIR/"

base_log_step "Services and timers. Creating systemd unit symlinks."

ln -sf "$PROJECT_DIR/immich-backup.service" "$USER_UNIT_DIR/"
ln -sf "$PROJECT_DIR/immich-backup.timer" "$USER_UNIT_DIR/"

base_log_step "Reloading systemd user configuration"
systemctl --user daemon-reload

base_log_step "Restart user services"
systemctl --user restart immich-server.service

base_log_step "Start timers"
systemctl --user enable --now immich-backup.timer

base_log_step "Check status... Please, waiting."
sleep 3
systemctl --user status immich-server.service --no-pager
podman ps --filter name=immich-server
systemctl --user list-timers --no-pager

base_log_ok "Service deployed."