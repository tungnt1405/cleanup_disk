# shellcheck shell=bash
# Menu 9: cache trình duyệt (Unix).

_GB_HOMES_CACHE=""

_gb_table() {
  local os="${CLEANUP_OS:-$(uname -s 2>/dev/null)}"
  local home="${1:-${HOME:-}}"
  case "$os" in
    Darwin)
      printf 'chrome|Google Chrome|%s\n' "$home/Library/Caches/Google/Chrome"
      printf 'chromium|Chromium|%s\n' "$home/Library/Caches/Chromium"
      printf 'brave|Brave|%s\n' "$home/Library/Caches/BraveSoftware/Brave-Browser"
      printf 'edge|Microsoft Edge|%s\n' "$home/Library/Caches/Microsoft Edge"
      printf 'firefox|Firefox|%s\n' "$home/Library/Caches/Firefox/Profiles"
      ;;
    Linux)
      printf 'chrome|Google Chrome|%s\n' "$home/.cache/google-chrome"
      printf 'chromium|Chromium|%s\n' "$home/.cache/chromium"
      printf 'brave|Brave|%s\n' "$home/.cache/BraveSoftware/Brave-Browser"
      printf 'edge|Microsoft Edge|%s\n' "$home/.cache/microsoft-edge"
      printf 'firefox|Firefox|%s\n' "$home/.cache/mozilla/firefox"
      ;;
  esac
}

_gb_find_by_path() {
  local home="${1:-}"
  local p="${2:-}"
  local row browser_id browser_name base
  while IFS='|' read -r browser_id browser_name base; do
    [ -n "$base" ] || continue
    case "$p" in
      "$base"|"$base"/*)
        printf '%s|%s|%s\n' "$browser_id" "$browser_name" "$base"
        return 0
        ;;
    esac
  done <<EOF
$(_gb_table "$home")
EOF
  return 1
}

_gb_process_status() {
  local name="${1:-}"
  if ! command -v pgrep >/dev/null 2>&1; then
    return 0
  fi
  pgrep -x "$name" >/dev/null 2>&1
  local rc=$?
  [ "$rc" -eq 1 ] && return 1
  [ "$rc" -eq 0 ] && return 0
  return 0
}

_gb_macos_process_status() {
  local pattern="${1:-}"
  if ! command -v pgrep >/dev/null 2>&1; then
    return 0
  fi
  pgrep -fi "$pattern" >/dev/null 2>&1
  local rc=$?
  [ "$rc" -eq 1 ] && return 1
  [ "$rc" -eq 0 ] && return 0
  return 0
}

_gb_target_homes() {
  if [ -n "${_GB_HOMES_CACHE:-}" ]; then
    printf '%s\n' "$_GB_HOMES_CACHE"
    return 0
  fi
  local os="${CLEANUP_OS:-$(uname -s 2>/dev/null)}"
  local cur="" h hc seen="" found=0
  local nl=$'\n'
  cur=$(safe_root_dir "${HOME:-}" 2>/dev/null) || cur=""
  if [ -n "$cur" ]; then
    printf '%s\n' "$cur"
    seen="${cur}${nl}"
    found=1
  fi
  if [ "${CLEANUP_ELEVATED:-0}" = "1" ] && command -v _gs_other_users >/dev/null 2>&1; then
    while IFS= read -r h; do
      [ -n "$h" ] || continue
      hc=$(safe_root_dir "$h" 2>/dev/null) || continue
      case "${nl}${seen}" in
        *"${nl}${hc}${nl}"*) continue ;;
      esac
      seen="${seen}${hc}${nl}"
      printf '%s\n' "$hc"
      found=1
    done <<EOF
$(_gs_other_users "$os")
EOF
  fi
  [ "$found" -eq 1 ]
}

_gb_owner_for_path() {
  local p="${1:-}"
  local home found
  [ -n "$p" ] || return 1
  while IFS= read -r home; do
    [ -n "$home" ] || continue
    if found=$(_gb_find_by_path "$home" "$p"); then
      printf '%s|%s\n' "$home" "$found"
      return 0
    fi
  done <<EOF
$(_gb_target_homes)
EOF
  return 1
}

_gb_entry_label() {
  local home="${1:-}"
  local browser_name="${2:-}"
  local cur="${3:-}"
  if [ -n "$cur" ] && [ "$home" = "$cur" ]; then
    printf '%s\n' "$browser_name"
  else
    printf '%s (user: %s)\n' "$browser_name" "$(basename "$home")"
  fi
}

group_browser_blocked() {
  local p="${1:-}"
  local os="${CLEANUP_OS:-$(uname -s 2>/dev/null)}"
  local found home browser_id browser_name base
  found=$(_gb_owner_for_path "$p") || return 0
  home="${found%%|*}"
  found="${found#*|}"
  browser_id="${found%%|*}"
  found="${found#*|}"
  browser_name="${found%%|*}"
  base="${found#*|}"
  case "$os:$browser_id" in
    Darwin:chrome) _gb_macos_process_status 'Google Chrome\.app/Contents/MacOS/Google Chrome' ;;
    Darwin:chromium) _gb_macos_process_status 'Chromium\.app/Contents/MacOS/Chromium' ;;
    Darwin:brave) _gb_macos_process_status 'Brave Browser\.app/Contents/MacOS/Brave Browser' ;;
    Darwin:edge) _gb_macos_process_status 'Microsoft Edge\.app/Contents/MacOS/Microsoft Edge' ;;
    Darwin:firefox) _gb_macos_process_status 'Firefox\.app/Contents/MacOS/firefox' ;;
    Linux:chrome)
      _gb_process_status chrome && return 0
      _gb_process_status google-chrome && return 0
      _gb_process_status google-chrome-stable
      ;;
    Linux:chromium)
      _gb_process_status chromium && return 0
      _gb_process_status chromium-browse && return 0
      _gb_process_status chrome
      ;;
    Linux:brave)
      _gb_process_status brave && return 0
      _gb_process_status brave-browser
      ;;
    Linux:edge)
      _gb_process_status msedge && return 0
      _gb_process_status microsoft-edge
      ;;
    Linux:firefox)
      _gb_process_status firefox && return 0
      _gb_process_status firefox-bin && return 0
      _gb_process_status firefox-esr
      ;;
    *) return 0 ;;
  esac
}

_gb_collect_paths() {
  local home="${1:-}"
  local row browser_id browser_name base prof leaf p
  while IFS='|' read -r browser_id browser_name base; do
    [ -n "$base" ] || continue
    [ -d "$base" ] || continue
    [ -L "$base" ] && continue
    base=$(safe_root_dir "$base") || continue
    for prof in "$base"/*; do
      [ -d "$prof" ] || continue
      [ -L "$prof" ] && continue
      if [ "$browser_id" = "firefox" ]; then
        p="$prof/cache2"
        [ -d "$p" ] || continue
        [ -L "$p" ] && continue
        printf '%s\t%s\t%s\n' "$p" "$browser_id" "$browser_name"
      else
        for leaf in Cache "Code Cache" GPUCache; do
          p="$prof/$leaf"
          [ -d "$p" ] || continue
          [ -L "$p" ] && continue
          printf '%s\t%s\t%s\n' "$p" "$browser_id" "$browser_name"
        done
      fi
    done
  done <<EOF
$(_gb_table "$home")
EOF
}

group_browser_scan() {
  local _GB_HOMES_CACHE="" home p browser_id browser_name size
  _GB_HOMES_CACHE=$(_gb_target_homes) || return 1
  while IFS= read -r home; do
    [ -n "$home" ] || continue
    while IFS=$'\t' read -r p browser_id browser_name; do
      [ -n "$p" ] || continue
      is_bad_path "$p" && continue
      path_no_symlink "$p" || continue
      size=$(path_alloc_bytes "$p") || continue
      case "$size" in ''|*[!0-9]*) continue ;; esac
      [ "$size" -gt 0 ] || continue
      manifest_add 9 dir "$p" || true
    done <<EOF
$(_gb_collect_paths "$home")
EOF
  done <<EOF
$_GB_HOMES_CACHE
EOF
  return 0
}

_gb_browser_name_for_path() {
  local p="${1:-}"
  local found browser_name
  found=$(_gb_owner_for_path "$p") || return 1
  found="${found#*|}"
  browser_name="${found#*|}"
  browser_name="${browser_name%%|*}"
  printf '%s\n' "$browser_name"
}

_gb_browser_id_for_path() {
  local p="${1:-}"
  local found
  found=$(_gb_owner_for_path "$p") || return 1
  found="${found#*|}"
  printf '%s\n' "${found%%|*}"
}

group_browser_confirm_allowed() {
  local p="${1:-}"
  local found home browser_id browser_name base prof leaf id name
  [ -n "$p" ] || return 1
  is_bad_path "$p" && return 1
  path_no_symlink "$p" || return 1
  [ -d "$p" ] && [ ! -L "$p" ] || return 1
  found=$(_gb_owner_for_path "$p") || return 1
  home="${found%%|*}"
  found="${found#*|}"
  browser_id="${found%%|*}"
  while IFS='|' read -r id name base; do
    [ "$id" = "$browser_id" ] || continue
    case "$p" in
      "$base"/*/*)
        prof="${p#"$base"/}"
        prof="${prof%%/*}"
        [ -n "$prof" ] || return 1
        leaf="${p#"$base"/"$prof"/}"
        if [ "$browser_id" = "firefox" ]; then
          [ "$leaf" = "cache2" ] || return 1
        else
          case "$leaf" in Cache|"Code Cache"|GPUCache) ;; *) return 1 ;; esac
        fi
        path_same_fs "$base" "$p" || return 1
        [ -d "$base" ] && [ ! -L "$base" ] || return 1
        _tree_has_mount_point "$p" && return 1
        if group_browser_blocked "$p"; then return 1; fi
        return 0
        ;;
    esac
  done <<EOF
$(_gb_table "$home")
EOF
  return 1
}

_gb_build_report() {
  local ids_file="${1:-}"
  local body_file="${2:-}"
  local print_screen="${3:-0}"
  local _GB_HOMES_CACHE=""
  local cur tab size kind group p index=0 total=0 grand_total=0
  local found home browser_id browser_name key label
  local bfound bhome bbrowser_id bsize bkind bgroup bp bkey blocked line
  _GB_COUNT=0
  _GB_TOTAL=0
  : > "$ids_file"
  : > "$body_file"
  [ -f "$MANIFEST" ] || return 0
  _GB_HOMES_CACHE=$(_gb_target_homes) || return 0
  cur=$(safe_root_dir "${HOME:-}" 2>/dev/null) || cur=""
  tab=$(printf '\t')
  while IFS=$'\t' read -r -d '' size kind group p; do
    [ "$group" = "9" ] || continue
    found=$(_gb_owner_for_path "$p") || continue
    home="${found%%|*}"
    found="${found#*|}"
    browser_id="${found%%|*}"
    found="${found#*|}"
    browser_name="${found%%|*}"
    key="${home}${tab}${browser_id}"
    if ! grep -Fxq -- "$key" "$ids_file"; then
      printf '%s\n' "$key" >> "$ids_file"
      index=$((index + 1))
      total=0
      blocked=0
      while IFS=$'\t' read -r -d '' bsize bkind bgroup bp; do
        [ "$bgroup" = "9" ] || continue
        bfound=$(_gb_owner_for_path "$bp") || continue
        bhome="${bfound%%|*}"
        bfound="${bfound#*|}"
        bbrowser_id="${bfound%%|*}"
        bkey="${bhome}${tab}${bbrowser_id}"
        [ "$bkey" = "$key" ] || continue
        total=$((total + bsize))
        if group_browser_blocked "$bp"; then blocked=1; fi
      done < "$MANIFEST"
      grand_total=$((grand_total + total))
      label=$(_gb_entry_label "$home" "$browser_name" "$cur")
      line="  [$index] $(format_bytes "$total")  $(sanitize_display "$label")"
      [ "$blocked" -eq 0 ] || line="$line (đang mở, sẽ được bỏ qua)"
      if [ "$print_screen" = "1" ]; then
        printf '%s\n' "$line"
      fi
      printf '%s\n' "$line" >> "$body_file"
      while IFS=$'\t' read -r -d '' bsize bkind bgroup bp; do
        [ "$bgroup" = "9" ] || continue
        bfound=$(_gb_owner_for_path "$bp") || continue
        bhome="${bfound%%|*}"
        bfound="${bfound#*|}"
        bbrowser_id="${bfound%%|*}"
        bkey="${bhome}${tab}${bbrowser_id}"
        [ "$bkey" = "$key" ] || continue
        printf '      %s  %s\n' "$(format_bytes "$bsize")" "$(sanitize_display "$bp")" >> "$body_file"
      done < "$MANIFEST"
    fi
  done < "$MANIFEST"
  _GB_COUNT=$index
  _GB_TOTAL=$grand_total
  return 0
}

group_browser_menu() {
  local count choice ids_file size kind group p index total=0 grand_total=0 answer free
  local cur tab found home browser_id browser_name key entry_key bfound bhome bbrowser_id bkey label
  local bsize bkind bgroup bp body_file wrote_report=0 line
  _gb_target_homes >/dev/null || return 1
  : > "$MANIFEST"
  : > "$PATHS"
  MANIFEST_COUNT=0
  CLEAN_FREED=0
  report_reset
  printf '[1/1] Cache trình duyệt\n'
  if command -v _spin_start >/dev/null 2>&1; then
    _spin_start 'Đang tìm 1/1: Cache trình duyệt'
  else
    printf '  [...] Đang tìm 1/1: Cache trình duyệt...\n'
  fi
  group_browser_scan
  if command -v _spin_stop >/dev/null 2>&1; then
    _spin_stop 'Đã tìm xong 1/1: Cache trình duyệt'
  else
    printf '  [✓] Đã tìm xong 1/1: Cache trình duyệt\n'
  fi
  count=$(manifest_count)
  if [ "$count" -eq 0 ]; then
    printf 'Không tìm thấy cache trình duyệt nào.\n'
    return 0
  fi
  ids_file="$CLEANUP_DIR/group_browser.names"
  body_file="$CLEANUP_DIR/group_browser.report"
  _gb_build_report "$ids_file" "$body_file" 1
  count=$_GB_COUNT
  grand_total=$_GB_TOTAL
  if report_begin; then
    if report_write_text_file "cache-trinh-duyet.txt" "CACHE TRÌNH DUYỆT" "$count" "$(format_bytes "$grand_total")" "$body_file"; then
      wrote_report=1
    fi
  fi
  rm -f -- "$body_file"
  if [ "$wrote_report" -eq 1 ]; then
    printf 'Danh sách chi tiết đã lưu tại: %s\n' "$REPORT_RUN_DIR"
  fi
  printf '%s\n' 'CẢNH BÁO: xóa cache trình duyệt ảnh hưởng đến việc bạn đang dùng:'
  printf '%s\n' '  - Trang web mở lần đầu sẽ chậm hơn và tốn mạng vì phải tải lại dữ liệu.'
  printf '%s\n' '  - Hãy lưu việc đang làm rồi thoát hẳn trình duyệt trước khi dọn.'
  printf '%s\n' '  - Không xóa mật khẩu, cookie, lịch sử, dấu trang hay tiện ích.'
  printf '%s\n' '  - Cache sẽ đầy lại khi bạn dùng tiếp, nên chỉ dọn khi thật cần dung lượng.'
  printf 'Nhập số mục cần xóa, cách nhau bằng dấu cách (Enter để hủy): '
  if ! IFS= read -r choice; then choice=""; fi
  if [ -z "$choice" ]; then printf 'Đã hủy xóa.\n'; return 0; fi
  ids_file="$CLEANUP_DIR/group_browser.selection"
  if ! group_selection_validate "$choice" "$count" "$ids_file"; then
    printf 'Lựa chọn không hợp lệ.\n'
    return 0
  fi
  : > "$CLEANUP_DIR/group_browser.selected" || return 1
  cur=$(safe_root_dir "${HOME:-}" 2>/dev/null) || cur=""
  tab=$(printf '\t')
  total=0
  while IFS=$'\t' read -r -d '' size kind group p; do
    [ "$group" = "9" ] || continue
    found=$(_gb_owner_for_path "$p") || continue
    home="${found%%|*}"
    found="${found#*|}"
    browser_id="${found%%|*}"
    key="${home}${tab}${browser_id}"
    index=0
    while IFS= read -r entry_key; do
      [ -n "$entry_key" ] || continue
      index=$((index + 1))
      [ "$entry_key" = "$key" ] || continue
      if grep -Fxq -- "$index" "$CLEANUP_DIR/group_browser.selection"; then
        printf '%s\t%s\t%s\t%s\0' "$size" "$kind" "$group" "$p" >> "$CLEANUP_DIR/group_browser.selected"
        total=$((total + size))
      fi
    done < "$CLEANUP_DIR/group_browser.names"
  done < "$MANIFEST"
  printf 'CẢNH BÁO: dữ liệu bị xóa vĩnh viễn, không vào thùng rác.\n'
  index=0
  while IFS= read -r entry_key; do
    [ -n "$entry_key" ] || continue
    index=$((index + 1))
    if grep -Fxq -- "$index" "$CLEANUP_DIR/group_browser.selection"; then
      local browser_total=0
      label=""
      while IFS=$'\t' read -r -d '' bsize bkind bgroup bp; do
        [ "$bgroup" = "9" ] || continue
        bfound=$(_gb_owner_for_path "$bp") || continue
        bhome="${bfound%%|*}"
        bfound="${bfound#*|}"
        bbrowser_id="${bfound%%|*}"
        bkey="${bhome}${tab}${bbrowser_id}"
        [ "$bkey" = "$entry_key" ] || continue
        browser_total=$((browser_total + bsize))
        if [ -z "$label" ]; then
          bfound="${bfound#*|}"
          browser_name="${bfound%%|*}"
          label=$(_gb_entry_label "$bhome" "$browser_name" "$cur")
        fi
      done < "$MANIFEST"
      printf '  [%s] %s  %s\n' "$index" "$(format_bytes "$browser_total")" "$(sanitize_display "$label")"
    fi
  done < "$CLEANUP_DIR/group_browser.names"
  printf 'Gõ XOA để xác nhận: '
  if ! IFS= read -r answer; then answer=""; fi
  if [ "$answer" != "XOA" ]; then printf 'Đã hủy xóa.\n'; return 0; fi
  CLEAN_DEL_COUNT=0
  CLEAN_SKIP_COUNT=0
  CLEAN_ERR_COUNT=0
  report_result_begin || true
  if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ]; then
    report_result_append "[1/1] Cache trình duyệt" || true
  fi
  local saved="$MANIFEST"
  MANIFEST="$CLEANUP_DIR/group_browser.selected"
  _clean_group_kind 9 group_browser_confirm_allowed "" "" group_browser_blocked
  MANIFEST="$saved"
  printf '  Đã xóa %s, bỏ qua %s, lỗi %s\n' "${CLEAN_DEL_COUNT:-0}" "${CLEAN_SKIP_COUNT:-0}" "${CLEAN_ERR_COUNT:-0}"
  printf 'Đã giải phóng: %s\n' "$(format_bytes "$CLEAN_FREED")"
  report_result_finish "$CLEAN_FREED"
  disk_info_refresh
  free="${DISK_FREE_BYTES:-0}"
  printf 'Ổ đĩa đang trống: %s\n' "$(format_bytes "$free")"
  return 0
}
