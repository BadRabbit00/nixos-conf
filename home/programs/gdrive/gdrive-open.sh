# Обработчик документов: переносит файл в ~/GoogleDrive (оставляя симлинк),
# подтягивает свежую версию с Drive и открывает: pdf локально, Office в Google Docs.
#
# Переменные (для тестов):
#   GDRIVE_DIR       локальная папка (по умолчанию ~/GoogleDrive)
#   GDRIVE_OPEN_CMD  если задана, вместо реального открытия вызывается
#                    "$GDRIVE_OPEN_CMD" <pdf|word|grid|deck|url> <аргумент>
remote="gdrive:LegionNixOS"

notify() { notify-send -a gdrive-open "gdrive-open" "$*" 2>/dev/null || true; }

launch() {
  local kind="$1" arg="$2"
  if [ -n "${GDRIVE_OPEN_CMD:-}" ]; then
    exec "$GDRIVE_OPEN_CMD" "$kind" "$arg"
  fi
  case "$kind" in
    pdf) exec pdfcraft "$arg" ;;
    word) exec wordcraft "$arg" ;;
    grid) exec gridcraft "$arg" ;;
    deck) exec deckcraft "$arg" ;;
    url) exec xdg-open "$arg" ;;
    *) echo "gdrive-open: unknown kind $kind" >&2; exit 2 ;;
  esac
}

# Открыть файл по типу, без Drive (локальный запасной вариант).
launch_local() {
  local file="$1" ext="${1##*.}"
  case "${ext,,}" in
    pdf) launch pdf "$file" ;;
    doc | docx | odt | rtf) launch word "$file" ;;
    xls | xlsx | ods) launch grid "$file" ;;
    ppt | pptx | odp) launch deck "$file" ;;
    *) launch url "$file" ;; # неизвестный тип: пусть решает xdg-open
  esac
}

if [ "$#" -ne 1 ]; then
  echo "usage: gdrive-open <file>" >&2
  exit 64
fi

home="$(realpath -m -- "$HOME")"
gd="$(realpath -m -- "${GDRIVE_DIR:-$HOME/GoogleDrive}")"

# realpath разворачивает и симлинк, ведущий в GoogleDrive.
if ! src="$(realpath -e -- "$1")" || [ ! -f "$src" ]; then
  echo "gdrive-open: not a file: $1" >&2
  exit 1
fi

if [[ "$src" == "$gd"/* ]]; then
  :
elif [[ "$src" == "$home"/* ]]; then
  rel="${src#"$home"/}"
  # Скрытые каталоги (~/.cache, ~/.local ...) и git-репозитории не трогаем.
  if [[ "$rel" == .* || "$rel" == */.* ]]; then
    launch_local "$src"
  fi
  if git -C "$(dirname -- "$src")" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    launch_local "$src"
  fi
  dest="$gd/$rel"
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    notify "already exists in GoogleDrive, opened in place: $rel"
    launch_local "$src"
  fi
  mkdir -p -- "$(dirname -- "$dest")"
  mv -- "$src" "$dest"
  ln -s -- "$dest" "$src"
  src="$dest"
else
  launch_local "$src"
fi

# Свежая версия с Drive перед открытием; офлайн не мешает открыть локальную копию.
if ! GDRIVE_LOCK_WAIT=10 timeout 10 gdrive-sync; then
  notify "offline, opened local copy"
fi

rel="${src#"$gd"/}"
ext="${src##*.}"
ext="${ext,,}"
case "$ext" in
  pdf) launch pdf "$src" ;;
  doc | docx | odt | rtf) service="document"; kind="word" ;;
  xls | xlsx | ods) service="spreadsheets"; kind="grid" ;;
  ppt | pptx | odp) service="presentation"; kind="deck" ;;
  *) launch url "$src" ;;
esac

id=""
if json="$(rclone lsjson --stat "$remote/$rel" 2>/dev/null)"; then
  id="$(jq -r '.ID // empty' <<<"$json")"
fi

if [ -n "$id" ]; then
  launch url "https://docs.google.com/$service/d/$id/edit"
fi
notify "no Drive file ID yet, opened locally"
launch "$kind" "$src"
