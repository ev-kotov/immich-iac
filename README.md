# Immich Stack на Podman (rootless)

Развёртывание Immich v3.2.4 на AlmaLinux 8 с rootless Podman, Quadlet, Traefik, внешним диском `/srv` и резервным копированием через restic.

---

## Состав стека

| Компонент | Образ | Назначение |
| ----------- | ------- | ------------ |
| `immich-server` | `ghcr.io/immich-app/immich-server:v3.2.4` | Основной API и веб-интерфейс |
| `immich-machine-learning` | `ghcr.io/immich-app/immich-machine-learning:v3.2.4` | Распознавание лиц, объектов |
| `immich-db` | `ghcr.io/immich-app/postgres:17-vectorchord1.1.1-pgvector0.8.5` | PostgreSQL с VectorChord |
| `immich-redis` | `docker.io/redis:7-alpine` | Кэш и очереди |
| Traefik | внешний | Reverse proxy, TLS через Let's Encrypt |

---

## Структура репозитория

```txt
/home/kot/projects/immich-iac/
├── traefik-public.network          # Сеть Podman
├── immich.env                      # Переменные окружения
├── immich-db.container             # PostgreSQL
├── immich-redis.container          # Redis
├── immich-ml.container             # Machine Learning
├── immich-server.container         # Immich Server + метки Traefik
├── immich-backup.service           # Сервис бэкапа БД
├── immich-backup.timer             # Таймер бэкапа (6 мин после boot)
├── podman-prune.service            # Очистка образов
├── podman-prune.timer              # Таймер очистки (10 мин после boot)
├── backup-db.sh                    # Скрипт pg_dump
├── deploy.sh                       # Скрипт развёртывания
└── restic.exclude                  # Генерируется deploy.sh
```

Данные на внешнем диске:

```txt
/srv/immich-data/
├── postgres/          # БД (владелец — суб-UID 999)
├── upload/            # Медиафайлы
├── model-cache/       # Кэш ML-моделей
└── backups/           # Дампы pg_dump для restic
```

---

## Требования к системе

- AlmaLinux 8 (или RHEL 8)
- Podman 4.9.x
- **cgroups v2** с делегированием контроллеров
- Podman user socket
- linger для пользователя `kot`
- Traefik в сети `traefik-public`, читающий Podman socket

### Проверка cgroups v2

```bash
stat -fc %T /sys/fs/cgroup/
# Ожидается: cgroup2fs
```

Если `tmpfs` — включи v2:

```bash
sudo grubby --update-kernel=ALL --args="systemd.unified_cgroup_hierarchy=1"
sudo mkdir -p /etc/systemd/system/user@.service.d
sudo tee /etc/systemd/system/user@.service.d/delegate.conf << 'EOF'
[Service]
Delegate=cpu cpuset io memory pids
EOF
sudo systemctl daemon-reload
sudo reboot
```

После перезагрузки проверь:

```bash
cat /sys/fs/cgroup/user.slice/user-$(id -u).slice/user@$(id -u).service/cgroup.controllers
# Должно содержать: cpu cpuset io memory pids
```

### Проверка Podman socket

```bash
systemctl --user enable --now podman.socket
ls -la /run/user/$UID/podman/podman.sock
```

---

## Развёртывание

### 1. Выгрузить файлы

Все файлы — в `/home/kot/projects/immich-iac/` через SFTP.

### 2. Подготовить систему (один раз)

```bash
# Убедиться, что Podman socket работает
systemctl --user enable --now podman.socket

# Проверить, что Traefik в сети traefik-public
podman network inspect traefik-public | grep -i traefik
```

### 3. Первый запуск

```bash
chmod +x /home/kot/projects/immich-iac/deploy.sh
sh /home/kot/projects/immich-iac/deploy.sh
```

### 4. Создать расширения БД (один раз при чистой установке)

После первого запуска базы (через 10–15 секунд):

```bash
podman exec immich-db psql -U postgres -d immich -c "CREATE EXTENSION IF NOT EXISTS vchord CASCADE;"
podman exec immich-db psql -U postgres -d immich -c "CREATE EXTENSION IF NOT EXISTS earthdistance CASCADE;"
```

Проверка:

```bash
podman exec immich-db psql -U postgres -d immich -c "\dx"
```

Должны быть: `vchord`, `vector`, `earthdistance`, `cube`, `pg_trgm`, `unaccent`, `uuid-ossp`, `plpgsql`.

### 5. Перезапустить сервер

```bash
systemctl --user restart immich-server.service
podman logs immich-server
```

Ожидаемые строки:

```txt
Nest application successfully started
Immich Server is listening on http://[::1]:2283 [v3.2.4] [production]
Machine learning server became healthy
```

### 6. Открыть в браузере

```txt
https://media.standcat.ru
```

---

## Повседневная эксплуатация

### Обновление конфигов

1. Правишь файлы в `/home/kot/projects/immich-iac/` через SFTP.
2. Запускаешь:

```bash
sh /home/kot/projects/immich-iac/deploy.sh
```

### Обновление версии Immich

Меняешь тег **только в двух `.container` файлах**:

- `immich-server.container` → `Image=ghcr.io/immich-app/immich-server:vX.Y.Z`
- `immich-ml.container` → `Image=ghcr.io/immich-app/immich-machine-learning:vX.Y.Z`

Не меняй `IMMICH_VERSION` в `immich.env` — он там не используется.

Затем:

```bash
systemctl --user daemon-reload
systemctl --user restart immich-server.service
```

### Просмотр логов

```bash
podman logs -f immich-server
podman logs -f immich-db
podman logs -f immich-machine-learning
```

### Статус

```bash
podman ps --format "table {{.Names}}\t{{.Status}}"
systemctl --user list-timers --all
```

---

## Резервное копирование

### Автоматический бэкап БД

`immich-backup.timer` запускает `backup-db.sh` **через 6 минут после загрузки** сервера, затем каждые 24 часа.

Дампы: `/srv/immich-data/backups/immich_db_YYYYMMDD_HHMMSS.sql.gz`

Ротация: хранятся последние 3 дампа (старше удаляются).

### Ручной запуск бэкапа

```bash
systemctl --user start immich-backup.service
```

### Интеграция с restic (от root)

**Важно:** каталог `/srv/immich-data/postgres` содержит файлы, принадлежащие суб-UID. Restic от `kot` не сможет их прочитать. Запускай от `root` с исключением:

```bash
sudo restic backup /srv/immich-data \
    --exclude-file=/home/kot/projects/immich-iac/restic.exclude
```

Файл `restic.exclude` генерируется автоматически:

```txt
/srv/immich-data/postgres
```

Это исключает «живую» папку БД. Restic забирает консистентный дамп из `/srv/immich-data/backups/`.

### Восстановление БД из дампа

```bash
# Остановить сервер
systemctl --user stop immich-server.service

# Восстановить
gunzip -c /srv/immich-data/backups/immich_db_YYYYMMDD_HHMMSS.sql.gz | \
    podman exec -i immich-db pg_restore -U postgres -d immich --clean --if-exists

# Запустить сервер
systemctl --user start immich-server.service
```

---

## Обслуживание

`podman-prune.timer` запускает `podman image prune -f` **через 10 минут после загрузки**, затем раз в 7 дней.

Ручной запуск:

```bash
systemctl --user start podman-prune.service
```

---

## Диагностика

### Immich Server падает

```bash
podman ps -a | grep immich-server
podman logs immich-server
```

Типичные причины:

| Симптом | Причина | Решение |
| --------- | --------- | --------- |
| `pgvecto.rs not available` | Сервер старый, БД на VectorChord | Обновить сервер до v3.x |
| `vchord not available` | Расширение не создано | `CREATE EXTENSION vchord CASCADE;` |
| `ENOTFOUND database` | `DB_HOSTNAME` не передан | Проверить `immich.env`, перезапустить |
| `permission denied` в `/sys/fs/cgroup` | cgroups v1 | Включить cgroups v2 |

### Контейнер не появляется в `podman ps`

Контейнер удаляется после падения. Проверь:

```bash
podman ps -a | grep immich
```

Смотри логи по ID контейнера.

### Traefik не видит сервис

```bash
# Проверить, что immich-server в сети
podman network inspect traefik-public | grep -i immich

# Проверить метки на контейнере
podman inspect immich-server --format '{{json .Config.Labels}}' | jq
```

Если Traefik не читает Podman socket — добавить в конфиг Traefik:

```yaml
providers:
  docker:
    endpoint: "unix:///run/user/1000/podman/podman.sock"
    allowEmptyServices: true
```

### Таймеры не срабатывают

```bash
systemctl --user list-timers --all
systemctl --user status immich-backup.timer
loginctl show-user kot --property=Linger
```

`Linger=yes` обязателен.

### Проверка расширений БД

```bash
podman exec immich-db psql -U postgres -d immich -c "\dx"
podman exec immich-db psql -U postgres -d immich -c "SHOW shared_preload_libraries;"
```

---

## Известные особенности

1. **`shared_preload_libraries=vchord.so`** обязателен в `immich-db.container`. Без него Immich v3 не запустится.

2. **Расширения создаются вручную** при первой инициализации БД. Если база пересоздаётся — создай их снова.

3. **`:U` на Postgres** меняет владельца `/srv/immich-data/postgres` на суб-UID. Это ожидаемо, но означает, что `ls` и `cp` от `kot` работать не будут. Используй `sudo` или `podman unshare`.

4. **Таймеры `OnBootSec`** привязаны к загрузке сервера, а не к wall-clock. При ручном запуске `deploy.sh` на работающем сервере они сработают немедленно.

5. **`onBootSec` не «догоняет»** пропущенные запуски — это не `OnCalendar` + `Persistent`. Для сервера, выключаемого на ночь, это правильный выбор.

---

## Ключевые пути

| Что | Где |
| ----- | ----- |
| Quadlet-юниты | `~/.config/containers/systemd/` (симлинки) |
| User-таймеры | `~/.config/systemd/user/` (симлинки) |
| Проект | `/home/kot/projects/immich-iac/` |
| Данные | `/srv/immich-data/` |
| Бэкапы БД | `/srv/immich-data/backups/` |
| Дамп-метка restic | `/home/kot/projects/immich-iac/restic.exclude` |

---

## Быстрые команды

```bash
# Статус
podman ps
systemctl --user list-timers

# Логи
podman logs -f immich-server

# Перезапуск
systemctl --user restart immich-server.service

# Ручной бэкап
systemctl --user start immich-backup.service

# Ручная очистка образов
systemctl --user start podman-prune.service

# Проверка расширений
podman exec immich-db psql -U postgres -d immich -c "\dx"
```
