# Следит за ~/GoogleDrive и после паузы в изменениях запускает gdrive-sync.service.
# Всё через systemd, чтобы повторные старты не плодили параллельных синхронизаций.
dir="${GDRIVE_DIR:-$HOME/GoogleDrive}"
debounce=5

mkdir -p "$dir"

# Исключаем временные и конфликтные файлы: их создаёт сам bisync/редакторы,
# реакция на них дала бы бесконечный цикл синхронизаций.
exclude='(RCLONE_TEST$|\.partial$|\.rclone_chunk|\.~lock\.|\.tmp$|\.swp$|~$|cnf_v[0-9]*)'

while read -r _; do
  # Дребезг: ждём, пока поток событий стихнет на debounce секунд.
  while read -r -t "$debounce" _; do :; done
  systemctl --user start --no-block gdrive-sync.service || true
done < <(inotifywait -m -r -q -e close_write,create,delete,move --exclude "$exclude" "$dir")

# inotifywait завершился: пусть systemd перезапустит юнит.
exit 1
