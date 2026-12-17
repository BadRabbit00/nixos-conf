# Общий детектор "квота Google Drive исчерпана" для gdrive-sync и gdrive-open.
#
# Использование: gdrive-quota status | mark-exceeded | notify-once
#   status         печатает "exceeded" или "ok" (код выхода всегда 0)
#   mark-exceeded  записать в кеш "exceeded" (когда загрузка упала с storageQuotaExceeded)
#   notify-once    одно уведомление за сессию входа (маркер в $XDG_RUNTIME_DIR)
#
# Переменные (для тестов):
#   GDRIVE_QUOTA_CMD  команда, печатающая JSON как `rclone about gdrive: --json`
#                     (вместо похода в сеть); ненулевой код = "Drive недоступен"
runtime="${XDG_RUNTIME_DIR:?XDG_RUNTIME_DIR is required}"
cache="$runtime/gdrive-quota"
notified="$runtime/gdrive-quota-notified"
ttl=600

write_cache() {
  local tmp
  tmp="$(mktemp -p "$runtime" gdrive-quota.XXXXXX)"
  printf '%s %s\n' "$(date +%s)" "$1" >"$tmp"
  mv -f -- "$tmp" "$cache"
}

about_json() {
  if [ -n "${GDRIVE_QUOTA_CMD:-}" ]; then
    "$GDRIVE_QUOTA_CMD"
  else
    # Короткий таймаут: gdrive-open не должен подвисать офлайн.
    timeout 8 rclone about gdrive: --json --low-level-retries 1 --retries 1 --contimeout 5s
  fi
}

status() {
  local ts="" state="" now json verdict
  if [ -r "$cache" ]; then
    read -r ts state <"$cache" || true
  fi
  now="$(date +%s)"
  if [[ "$ts" =~ ^[0-9]+$ ]] && [ $((now - ts)) -lt "$ttl" ] && [ -n "$state" ]; then
    echo "$state"
    return 0
  fi

  # free может быть отрицательным; нет числа (безлимит/мусор) = не исчерпана.
  if json="$(about_json 2>/dev/null)" &&
    verdict="$(jq -r 'if (.free | type) == "number" and .free <= 0 then "exceeded" else "ok" end' <<<"$json" 2>/dev/null)"; then
    state="$verdict"
  else
    # Офлайн: держимся за прошлое значение, без кеша считаем что квота в порядке.
    # Время обновляем, чтобы не долбить сеть при каждом вызове.
    case "$state" in exceeded | ok) ;; *) state=ok ;; esac
  fi
  write_cache "$state"
  echo "$state"
}

case "${1:-}" in
  status) status ;;
  mark-exceeded) write_cache exceeded ;;
  notify-once)
    if [ ! -e "$notified" ]; then
      : >"$notified"
      notify-send -a gdrive-sync "gdrive" "Google Drive переполнен (нет квоты): синхронизация на паузе, документы открываются локально в craft-приложениях" 2>/dev/null || true
    fi
    ;;
  *)
    echo "usage: gdrive-quota status|mark-exceeded|notify-once" >&2
    exit 64
    ;;
esac
