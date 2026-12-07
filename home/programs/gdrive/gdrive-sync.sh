# Двусторонняя синхронизация ~/GoogleDrive <-> gdrive:LegionNixOS (rclone bisync).
# Единая точка входа: таймер, watcher и gdrive-open вызывают именно её, а flock
# гарантирует, что одновременно работает только один bisync.
#
# Переменные (нужны тестам, по умолчанию не трогать):
#   GDRIVE_DIR        локальная папка (по умолчанию ~/GoogleDrive)
#   GDRIVE_LOCK_WAIT  сколько секунд ждать чужой запуск (по умолчанию 0 = пропустить)
dir="${GDRIVE_DIR:-$HOME/GoogleDrive}"
remote_name="gdrive"
remote_path="LegionNixOS"
remote="$remote_name:$remote_path"
state_dir="${XDG_CACHE_HOME:-$HOME/.cache}/rclone/bisync"

log() { printf 'gdrive-sync: %s\n' "$*"; }

mkdir -p "$dir"

# Remote настраивается пользователем руками (`rclone config`); без него это не
# ошибка, иначе таймер каждую минуту плодил бы упавшие юниты.
if ! rclone listremotes | grep -qx "$remote_name:"; then
  log "rclone remote '$remote_name' is not configured, skipping (run: rclone config)"
  exit 0
fi

exec 9>"${XDG_RUNTIME_DIR:-/tmp}/gdrive-sync.lock"
if ! flock -w "${GDRIVE_LOCK_WAIT:-0}" 9; then
  log "another sync is running, skipping"
  exit 0
fi

# Папка на Drive должна существовать до первого bisync. Офлайн падаем здесь же:
# следующий тик таймера догонит, листинги bisync и есть очередь.
rclone mkdir "$remote"

flags=(
  --resilient --recover --max-lock 2m
  --conflict-resolve path2 --conflict-loser num
  --conflict-suffix cnf_v --suffix-keep-extension
  --compare "size,modtime,checksum"
)

# Листинги bisync лежат в state_dir; их отсутствие значит первый запуск и
# требует --resync (один раз).
if compgen -G "$state_dir/*..${remote_name}_${remote_path}.path1.lst" >/dev/null; then
  log "bisync $dir <-> $remote"
else
  log "no bisync state, first run with --resync"
  flags+=(--resync)
fi

exec rclone bisync "$dir" "$remote" "${flags[@]}"
