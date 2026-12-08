# Двусторонняя синхронизация ~/GoogleDrive <-> gdrive:LegionNixOS (rclone bisync).
# Единая точка входа: таймер, watcher и gdrive-open (через gdrive-sync.service)
# вызывают именно её, а flock гарантирует один bisync за раз.
#
# Использование: gdrive-sync [--resync]   (--resync только вручную, после ошибки)
# Коды выхода: 0 ok / remote не настроен; 75 Drive недоступен (не ошибка юнита);
#              1 bisync остановлен после ошибки, нужен ручной --resync.
#
# Переменные (нужны тестам, по умолчанию не трогать):
#   GDRIVE_DIR        локальная папка (по умолчанию ~/GoogleDrive)
#   GDRIVE_LOCK_WAIT  сколько секунд ждать чужой запуск (по умолчанию 0 = пропустить)
dir="${GDRIVE_DIR:-$HOME/GoogleDrive}"
remote_name="gdrive"
remote="$remote_name:LegionNixOS"
# Постоянный каталог состояния (не ~/.cache: его чистка тихо вызвала бы resync).
state="${XDG_STATE_HOME:-$HOME/.local/state}/gdrive-bisync"
runtime="${XDG_RUNTIME_DIR:?XDG_RUNTIME_DIR is required}"

log() { printf 'gdrive-sync: %s\n' "$*"; }

manual_resync=0
if [ "${1:-}" = "--resync" ]; then
  manual_resync=1
fi

mkdir -p "$dir" "$state/backup"

# Remote настраивается пользователем руками (`rclone config`); без него это не
# ошибка, иначе таймер каждую минуту плодил бы упавшие юниты.
if ! rclone listremotes | grep -qx "$remote_name:"; then
  log "rclone remote '$remote_name' is not configured, skipping (run: rclone config)"
  exit 0
fi

exec 9>"$runtime/gdrive-sync.lock"
if ! flock -w "${GDRIVE_LOCK_WAIT:-0}" 9; then
  log "another sync is running, skipping"
  exit 0
fi

# Прерванный bisync оставляет *.lst-err; слепой автоматический --resync мог бы
# воскресить удалённое или затереть правки, поэтому ждём решения пользователя.
# nullglob: без совпадений массив пуст (compgen в неинтерактивном bash недоступен).
shopt -s nullglob
err_files=("$state"/*-err)
lst_files=("$state"/*.lst*)
shopt -u nullglob

if [ "$manual_resync" -eq 0 ] && [ "${#err_files[@]}" -gt 0 ]; then
  log "bisync stopped after an error, run: gdrive-sync --resync"
  notify-send -a gdrive-sync "gdrive" "bisync stopped after an error, run: gdrive-sync --resync" 2>/dev/null || true
  exit 1
fi

# Папка на Drive должна существовать до первого bisync. Офлайн: быстро выходим
# кодом 75 (SuccessExitStatus в юните), следующий тик таймера догонит.
if ! rclone mkdir --low-level-retries 2 --contimeout 15s "$remote"; then
  log "remote unreachable, retry next tick"
  exit 75
fi

# Якорь для --check-access: неизменяемый RCLONE_TEST на обеих сторонах. Он же
# защищает от "Safety abort: all files were changed" на папке из одного файла,
# а пропавший локальный якорь (папку опустошили/отмонтировали) останавливает синк.
anchor="RCLONE_TEST"
marker="$state/anchor-initialized"
if [ ! -e "$dir/$anchor" ]; then
  # Создаём один раз: на настоящем первом запуске или при миграции со старым
  # состоянием, когда папка непустая. Дальше пропажа якоря фатальна.
  if [ ! -e "$marker" ] && { [ "${#lst_files[@]}" -eq 0 ] || [ -n "$(ls -A -- "$dir")" ]; }; then
    log "creating anchor $dir/$anchor"
    printf 'rclone bisync --check-access anchor, do not edit or delete\n' >"$dir/$anchor"
  else
    log "$dir/$anchor is missing (folder emptied/unmounted?), sync stopped"
    notify-send -a gdrive-sync "gdrive" "GoogleDrive anchor missing (folder emptied/unmounted?), sync stopped" 2>/dev/null || true
    exit 1
  fi
fi
marker_existed=0
[ -e "$marker" ] && marker_existed=1
touch "$marker"

# На Drive якорь проверяем только пока маркер не стоял: дальше --check-access
# сам остановит синк, если якоря нет, без лишнего запроса на каждом тике.
if [ "$marker_existed" -eq 0 ] && [ -z "$(rclone lsf --files-only "$remote/$anchor" 2>/dev/null || true)" ]; then
  log "uploading anchor to $remote"
  rclone copyto "$dir/$anchor" "$remote/$anchor"
fi

flags=(
  --workdir "$state"
  --backup-dir1 "$state/backup"
  --resilient --recover --max-lock 2m
  --conflict-resolve path2 --conflict-loser num
  --conflict-suffix cnf_v --suffix-keep-extension
  # size+modtime: Drive хранит modtime, а checksum/--slow-hash-sync-only давали
  # "hash unexpectedly blank" (на локальной стороне листинг без хешей, на Drive md5).
  --compare "size,modtime"
  --check-access
  --drive-skip-gdocs
)

if [ "$manual_resync" -eq 1 ]; then
  log "manual --resync"
  flags+=(--resync --resync-mode newer)
elif [ "${#lst_files[@]}" -eq 0 ]; then
  # Нет ни одного листинга: настоящий первый запуск.
  log "no bisync state, first run with --resync"
  flags+=(--resync --resync-mode newer)
else
  log "bisync $dir <-> $remote"
fi

exec rclone bisync "$dir" "$remote" "${flags[@]}"
