# Обработчик документов: переносит файл в ~/GoogleDrive (оставляя симлинк),
# подтягивает свежую версию с Drive и открывает: pdf локально, Office в Google Docs.
#
# Переменные (для тестов):
#   GDRIVE_DIR        локальная папка (по умолчанию ~/GoogleDrive)
#   GDRIVE_OPEN_CMD   если задана, вместо реального открытия вызывается
#                     "$GDRIVE_OPEN_CMD" <pdf|word|grid|deck|url> <аргумент>
#   GDRIVE_SYSTEMCTL  путь к systemctl (по умолчанию подставляет Nix)
remote="gdrive:LegionNixOS"

notify() { notify-send -a gdrive-open "gdrive-open" "$*" 2>/dev/null || true; }

# Защита от самозацикливания: если открытие снова приведёт сюда, прерываемся.
if [ -n "${GDRIVE_OPEN_ACTIVE:-}" ]; then
  notify "refusing recursive open"
  exit 1
fi
export GDRIVE_OPEN_ACTIVE=1

# Запуск приложения: закрываем fd блокировки и снимаем флаг рекурсии, чтобы
# независимые открытия из запущенного приложения работали.
launch() {
  local kind="$1" arg="$2"
  exec 9>&-
  if [ -n "${GDRIVE_OPEN_CMD:-}" ]; then
    exec env -u GDRIVE_OPEN_ACTIVE "$GDRIVE_OPEN_CMD" "$kind" "$arg"
  fi
  case "$kind" in
    pdf) exec env -u GDRIVE_OPEN_ACTIVE pdfcraft "$arg" ;;
    word) exec env -u GDRIVE_OPEN_ACTIVE wordcraft "$arg" ;;
    grid) exec env -u GDRIVE_OPEN_ACTIVE gridcraft "$arg" ;;
    deck) exec env -u GDRIVE_OPEN_ACTIVE deckcraft "$arg" ;;
    url) exec env -u GDRIVE_OPEN_ACTIVE xdg-open "$arg" ;; # только https-ссылки на Docs
    *) echo "gdrive-open: unknown kind $kind" >&2; exit 2 ;;
  esac
}

# Тип по MIME (ровно 11 типов, которые мы регистрируем), затем по расширению
# (glob'ы shared-mime-info): `file` часто принимает OOXML за zip, а старый
# Office за CDFV2.
classify() {
  local f="$1" mime ext
  mime="$(file -b --mime-type -- "$f" 2>/dev/null || true)"
  case "$mime" in
    application/pdf) kind=pdf; return 0 ;;
    application/msword | application/vnd.openxmlformats-officedocument.wordprocessingml.document | application/vnd.oasis.opendocument.text | application/rtf)
      kind=word; return 0 ;;
    application/vnd.ms-excel | application/vnd.openxmlformats-officedocument.spreadsheetml.sheet | application/vnd.oasis.opendocument.spreadsheet)
      kind=grid; return 0 ;;
    application/vnd.ms-powerpoint | application/vnd.openxmlformats-officedocument.presentationml.presentation | application/vnd.oasis.opendocument.presentation)
      kind=deck; return 0 ;;
    *) ;;
  esac
  ext="${f##*.}"
  case "${ext,,}" in
    pdf) kind=pdf ;;
    doc | docx | odt | rtf) kind=word ;;
    xls | xla | xlc | xld | xll | xlm | xlt | xlw | xlsx | ods) kind=grid ;;
    ppt | pot | pps | ppz | pptx | odp) kind=deck ;;
    *)
      notify "unsupported type: $mime"
      exit 1
      ;;
  esac
}

# Перенос файла в GoogleDrive под блокировкой синхронизации. Возвращает 0 и
# обновляет src при успехе; иначе файл остаётся на месте.
try_move() {
  local rel dest dev_src dev_gd
  rel="${src#"$home"/}"
  # Якорь bisync не переносим.
  if [ "$(basename -- "$src")" = "RCLONE_TEST" ]; then return 1; fi
  # Скрытые каталоги (~/.cache, ~/.local ...) не трогаем.
  if [[ "$rel" == .* || "$rel" == */.* ]]; then return 1; fi
  # Git-репозитории: потолок поиска — $HOME, чтобы dotfiles-репо в ~ не мешал.
  if GIT_CEILING_DIRECTORIES="$home" git -C "$(dirname -- "$src")" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    return 1
  fi
  mkdir -p -- "$gd"
  # Между файловыми системами mv копирует: это не атомарно, не переносим.
  dev_src="$(stat -c %d -- "$src")"
  dev_gd="$(stat -c %d -- "$gd")"
  if [ "$dev_src" != "$dev_gd" ]; then return 1; fi

  dest="$gd/$rel"
  exec 9>"${XDG_RUNTIME_DIR:?XDG_RUNTIME_DIR is required}/gdrive-sync.lock"
  if ! flock -w 30 9; then
    notify "sync is busy, opened in place"
    exec 9>&-
    return 1
  fi
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    notify "already exists in GoogleDrive, opened in place: $rel"
    exec 9>&-
    return 1
  fi
  mkdir -p -- "$(dirname -- "$dest")"
  if ! mv -T --update=none-fail -- "$src" "$dest"; then
    notify "move to GoogleDrive failed, opened in place: $rel"
    exec 9>&-
    return 1
  fi
  if ! ln -s -- "$dest" "$src"; then
    notify "moved to $dest, link failed"
  fi
  exec 9>&-
  src="$dest"
  return 0
}

if [ "$#" -ne 1 ]; then
  echo "usage: gdrive-open <file>" >&2
  exit 64
fi

home="$(realpath -m -- "$HOME")"
gd="$(realpath -m -- "${GDRIVE_DIR:-$HOME/GoogleDrive}")"

if ! src="$(realpath -e -- "$1")" || [ ! -f "$src" ]; then
  echo "gdrive-open: not a file: $1" >&2
  exit 1
fi

kind=""
classify "$src"

in_gd=0
[[ "$src" == "$gd"/* ]] && in_gd=1

if [ "$in_gd" -eq 0 ]; then
  # Симлинк, ведущий за пределы GoogleDrive, и файлы вне $HOME открываем на месте.
  if [ ! -L "$1" ] && [[ "$src" == "$home"/* ]] && try_move; then
    in_gd=1
  fi
fi

if [ "$in_gd" -eq 0 ]; then
  launch "$kind" "$src"
fi

# Свежая версия с Drive: sync идёт отдельным юнитом (не в этом процессе), чтобы
# не плодить параллельные bisync. Офлайн/медленно не мешает открыть локальную копию.
synced=1
if ! timeout 10 "$GDRIVE_SYSTEMCTL" --user start gdrive-sync.service; then
  synced=0
  notify "offline/slow, opened local copy"
fi

if [ "$kind" = pdf ]; then
  launch pdf "$src"
fi

case "$kind" in
  word) service="document" ;;
  grid) service="spreadsheets" ;;
  deck) service="presentation" ;;
  *) ;;
esac

id=""
if [ "$synced" -eq 1 ]; then
  rel="${src#"$gd"/}"
  if json="$(timeout 5 rclone lsjson --stat --low-level-retries 1 "$remote/$rel" 2>/dev/null)"; then
    id="$(jq -r 'select(.IsDir == false) | .ID // empty' <<<"$json" 2>/dev/null || true)"
  fi
fi

if [[ "$id" =~ ^[A-Za-z0-9_-]{10,}$ ]]; then
  launch url "https://docs.google.com/$service/d/$id/edit"
fi
notify "no Drive file ID yet, opened locally"
launch "$kind" "$src"
