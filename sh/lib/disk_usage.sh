# shellcheck shell=bash
# Menu 9: phân tích các thư mục con trực tiếp, chỉ đọc.

_disk_usage_roots() {
  case "${CLEANUP_OS:-$(uname -s 2>/dev/null)}" in
    Darwin)
      printf '%s\0' \
        "${HOME:-}" \
        "${HOME:-}/Library" \
        "${HOME:-}/Library/Application Support" \
        "${HOME:-}/Library/Caches" \
        "${HOME:-}/Library/Containers"
      ;;
    Linux)
      printf '%s\0' \
        "${HOME:-}" \
        "${HOME:-}/.cache" \
        "${HOME:-}/.local/share" \
        "${HOME:-}/.config" \
        "${HOME:-}/.var/app"
      ;;
  esac
}

_disk_usage_directories() {
  local root="$1"
  local p
  for p in "$root"/* "$root"/.[!.]* "$root"/..?*; do
    [ -e "$p" ] || [ -L "$p" ] || continue
    [ -d "$p" ] || continue
    [ -L "$p" ] && continue
    path_no_symlink "$p" || continue
    path_same_fs "$root" "$p" || continue
    printf '%s\0' "$p"
  done
}

disk_usage_report() {
  local root candidate canonical details size display du_status unreadable=0 limit=0
  local tmp tab
  [ -n "${CLEANUP_DIR:-}" ] && [ -d "$CLEANUP_DIR" ] || {
    printf 'Lỗi: phiên làm việc chưa được khởi tạo.\n' >&2
    return 1
  }
  tmp="$CLEANUP_DIR/disk_usage.$$"
  tab=$(printf '\t')
  while IFS= read -r -d '' root; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    [ -L "$root" ] && continue
    printf '[%s]\n' "$(sanitize_display "$root")"
    canonical=$(safe_root_dir "$root") || {
      unreadable=1
      continue
    }
    if ! ls -A "$canonical" >/dev/null 2>&1; then
      unreadable=1
      continue
    fi
    : > "$tmp" || {
      printf 'Lỗi: không tạo được dữ liệu phân tích dung lượng.\n' >&2
      return 1
    }
    while IFS= read -r -d '' candidate; do
      if ! ls -A "$candidate" >/dev/null 2>&1; then
        unreadable=1
        continue
      fi
      details=$(du -xsk "$candidate" 2>/dev/null)
      du_status=$?
      if [ "$du_status" -ne 0 ]; then
        unreadable=1
      fi
      size=$(printf '%s\n' "$details" | awk 'NR == 1 && $1 ~ /^[0-9]+$/ { print $1 * 1024; exit }')
      case "$size" in
        ''|*[!0-9]*) unreadable=1; continue ;;
      esac
      display=$(sanitize_display "$candidate")
      printf '%s\t%s\n' "$size" "$display" >> "$tmp" || {
        printf 'Lỗi: không ghi được dữ liệu phân tích dung lượng.\n' >&2
        return 1
      }
    done < <(_disk_usage_directories "$canonical")
    while IFS="$tab" read -r size display; do
      [ "$limit" -lt 10 ] || break
      printf '  %s  %s\n' "$(format_bytes "$size")" "$display"
      limit=$((limit + 1))
    done < <(LC_ALL=C sort -t "$tab" -k1,1nr -k2,2 "$tmp")
    limit=0
  done < <(_disk_usage_roots)
  rm -f -- "$tmp"
  if [ "$unreadable" -eq 1 ]; then
    printf '%s\n' 'Có thư mục không đọc được do thiếu quyền; dung lượng có thể thấp hơn thực tế.'
    if [ "${CLEANUP_OS:-$(uname -s 2>/dev/null)}" = "Darwin" ]; then
      printf '%s\n' 'Hãy cấp Full Disk Access cho Terminal để xem đầy đủ.'
    fi
  fi
  return 0
}
