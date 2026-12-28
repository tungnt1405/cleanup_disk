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
  local total_count=0 total_bytes=0 wrote_report=0 root_hdr
  local tmp body_file screen_top3 screen_top10 tab
  local spin_label='Đang phân tích dung lượng thư mục'
  local spin_done='Đã phân tích xong dung lượng thư mục'
  [ -n "${CLEANUP_DIR:-}" ] && [ -d "$CLEANUP_DIR" ] || {
    printf 'Lỗi: chưa tạo được thư mục làm việc tạm.\n' >&2
    return 1
  }
  tmp="$CLEANUP_DIR/disk_usage.$$"
  body_file="$CLEANUP_DIR/disk_usage_body.$$"
  screen_top3="$CLEANUP_DIR/disk_usage_top3.$$"
  screen_top10="$CLEANUP_DIR/disk_usage_top10.$$"
  tab=$(printf '\t')
  : > "$body_file" || return 1
  : > "$screen_top3" || return 1
  : > "$screen_top10" || return 1
  _spin_start "$spin_label"
  while IFS= read -r -d '' root; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    [ -L "$root" ] && continue
    root_hdr="[$(sanitize_display "$root")]"
    printf '%s\n' "$root_hdr" >> "$body_file" || { _spin_stop "$spin_done"; return 1; }
    printf '%s\n' "$root_hdr" >> "$screen_top3" || { _spin_stop "$spin_done"; return 1; }
    printf '%s\n' "$root_hdr" >> "$screen_top10" || { _spin_stop "$spin_done"; return 1; }
    canonical=$(safe_root_dir "$root") || {
      unreadable=1
      continue
    }
    if ! ls -A "$canonical" >/dev/null 2>&1; then
      unreadable=1
      continue
    fi
    : > "$tmp" || {
      _spin_stop "$spin_done"
      printf 'Lỗi: không tạo được dữ liệu phân tích dung lượng.\n' >&2
      rm -f -- "$body_file" "$screen_top3" "$screen_top10"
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
        _spin_stop "$spin_done"
        printf 'Lỗi: không ghi được dữ liệu phân tích dung lượng.\n' >&2
        rm -f -- "$tmp" "$body_file" "$screen_top3" "$screen_top10"
        return 1
      }
      total_count=$((total_count + 1))
      total_bytes=$((total_bytes + size))
    done < <(_disk_usage_directories "$canonical")
    limit=0
    while IFS="$tab" read -r size display; do
      local line="  $(format_bytes "$size")  $display"
      printf '%s\n' "$line" >> "$body_file" || { _spin_stop "$spin_done"; return 1; }
      if [ "$limit" -lt 3 ]; then
        printf '%s\n' "$line" >> "$screen_top3" || { _spin_stop "$spin_done"; return 1; }
      fi
      if [ "$limit" -lt 10 ]; then
        printf '%s\n' "$line" >> "$screen_top10" || { _spin_stop "$spin_done"; return 1; }
      fi
      limit=$((limit + 1))
    done < <(LC_ALL=C sort -t "$tab" -k1,1nr -k2,2 "$tmp")
    limit=0
  done < <(_disk_usage_roots)
  _spin_stop "$spin_done"
  rm -f -- "$tmp"
  if [ "$unreadable" -eq 1 ]; then
    printf '%s\n' 'Một số thư mục không đọc được vì chưa đủ quyền, nên dung lượng có thể thấp hơn thực tế.' >> "$body_file"
    print_permission_help >> "$body_file"
  fi
  if [ "$total_count" -gt 0 ] || [ "$unreadable" -eq 1 ]; then
    if report_begin; then
      if report_write_text_file "xem-thu-muc-lon.txt" "XEM THƯ MỤC CHIẾM NHIỀU DUNG LƯỢNG" "$total_count" "$(format_bytes "$total_bytes")" "$body_file"; then
        wrote_report=1
      fi
    fi
  fi
  if [ "$wrote_report" -eq 1 ]; then
    cat "$screen_top3"
    printf 'Danh sách chi tiết đã lưu tại: %s\n' "$REPORT_RUN_DIR"
  else
    cat "$screen_top10"
  fi
  rm -f -- "$body_file" "$screen_top3" "$screen_top10"
  if [ "$unreadable" -eq 1 ]; then
    printf '%s\n' 'Một số thư mục không đọc được vì chưa đủ quyền, nên dung lượng có thể thấp hơn thực tế.'
    print_permission_help
  fi
  return 0
}
