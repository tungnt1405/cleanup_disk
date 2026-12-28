# shellcheck shell=bash
# Menu 11: bản cập nhật hệ điều hành (Unix).

_gou_free_bytes() {
  disk_info_refresh 2>/dev/null || true
  case "${DISK_FREE_BYTES:-}" in ''|*[!0-9]*) printf '0' ;; *) printf '%s' "$DISK_FREE_BYTES" ;; esac
}

group_os_update_busy() {
  local os="${CLEANUP_OS:-$(uname -s 2>/dev/null)}"
  case "$os" in
    Darwin)
      local download_dir=$(_gou_macos_assets_download_root)
      if [ -d "$download_dir" ]; then
        [ -r "$download_dir" ] && [ -x "$download_dir" ] || return 0
        local found
        found=$(find "$download_dir" -mindepth 1 -maxdepth 1 -name '*MacSoftwareUpdate*' -print -quit 2>/dev/null) || return 0
        [ -n "$found" ] && return 0
      elif [ -e "$download_dir" ]; then
        return 0
      fi
      local pending_root=$(_gou_macos_pending_root)
      if [ -d "$pending_root" ]; then
        [ -r "$pending_root" ] && [ -x "$pending_root" ] || return 0
        local asset asset_info asset_build asset_version running_version running_build version_order
        for asset in "$pending_root"/*.asset; do
          [ -e "$asset" ] || [ -L "$asset" ] || continue
          [ -d "$asset" ] && [ ! -L "$asset" ] && [ -r "$asset" ] && [ -x "$asset" ] || return 0
          asset_info="$asset/Info.plist"
          [ -f "$asset_info" ] && [ ! -L "$asset_info" ] && [ -r "$asset_info" ] || return 0
          asset_build=$(/usr/libexec/PlistBuddy -c 'Print :MobileAssetProperties:Build' "$asset_info" 2>/dev/null) || return 0
          asset_version=$(/usr/libexec/PlistBuddy -c 'Print :MobileAssetProperties:OSVersion' "$asset_info" 2>/dev/null) || return 0
          [[ "$asset_build" =~ ^[0-9]+[A-Za-z][0-9]+[A-Za-z]?$ ]] || return 0
          case "$asset_version" in ''|*[!0-9.]*) return 0 ;; esac
          case "$asset_version" in .*|*.|*..*) return 0 ;; esac
          running_version=$(sw_vers -productVersion 2>/dev/null) || return 0
          running_build=$(sw_vers -buildVersion 2>/dev/null) || return 0
          [[ "$running_build" =~ ^[0-9]+[A-Za-z][0-9]+[A-Za-z]?$ ]] || return 0
          case "$running_version" in ''|*[!0-9.]*) return 0 ;; esac
          case "$running_version" in .*|*.|*..*) return 0 ;; esac
          [ "$asset_build" = "$running_build" ] && continue
          version_order=$(_gou_macos_version_compare "$asset_version" "$running_version") || return 0
          case "$version_order" in
            -1) ;;
            0|1) return 0 ;;
            *) return 0 ;;
          esac
        done
      elif [ -e "$pending_root" ] || [ -L "$pending_root" ]; then
        return 0
      fi
      [ -d '/macOS Install Data' ] && return 0
      if command -v pgrep >/dev/null 2>&1; then
        pgrep -fi 'InstallAssistant' >/dev/null 2>&1
        local rc=$?
        [ "$rc" -eq 0 ] && return 0
        [ "$rc" -eq 1 ] || return 0
      else
        return 0
      fi
      return 1
      ;;
    Linux)
      [ -e /var/run/reboot-required ] && return 0
      if ! command -v pgrep >/dev/null 2>&1; then
        return 0
      fi
      local name
      for name in apt apt-get dpkg dnf yum zypper pacman snap; do
        pgrep -x "$name" >/dev/null 2>&1
        local rc=$?
        [ "$rc" -eq 0 ] && return 0
        [ "$rc" -eq 1 ] || return 0
      done
      return 1
      ;;
  esac
  return 0
}

_gou_linux_actions() {
  if command -v apt-get >/dev/null 2>&1; then
    local apt_output names=""
    apt_output=$(LC_ALL=C apt-get -s autoremove --purge </dev/null 2>/dev/null) || apt_output=""
    if [ -n "$apt_output" ]; then
      names=$(printf '%s\n' "$apt_output" | LC_ALL=C awk '
        /^[[:space:]]*(Remv|Purg)[[:space:]]+/ {
          sub(/^[[:space:]]*(Remv|Purg)[[:space:]]+/, "")
          sub(/[[:space:]].*$/, "")
          if ($0 != "" && !seen[$0]) {
            seen[$0]=1
            names = (names == "" ? $0 : names ", " $0)
          }
        }
        END { print names }
      ')
    fi
    [ -n "$names" ] && printf 'apt\tunknown\tGói apt không còn dùng: %s\tGỡ kernel cũ và gói không còn dùng; kernel đang chạy được giữ lại\n' "$names"
  fi
  if command -v journalctl >/dev/null 2>&1; then
    local size raw num
    raw=$(LC_ALL=C journalctl --disk-usage </dev/null 2>/dev/null) || raw=""
    size=$(printf '%s\n' "$raw" | LC_ALL=C awk '{for(i=1;i<=NF;i++) if($i ~ /^[0-9]+([.][0-9]+)?[KMGT]?(B)?$/ && $i ~ /[KMGT]([B])?$/){print $i; exit}}')
    if [ -n "$size" ]; then
      case "$size" in
        *TB) num="${size%TB}"; size=$(awk -v n="$num" 'BEGIN { printf "%.2f TB", n }') ;;
        *GB) num="${size%GB}"; size=$(awk -v n="$num" 'BEGIN { printf "%.2f GB", n }') ;;
        *MB) num="${size%MB}"; size=$(awk -v n="$num" 'BEGIN { printf "%.2f MB", n }') ;;
        *KB) num="${size%KB}"; size=$(awk -v n="$num" 'BEGIN { printf "%.2f KB", n }') ;;
        *T) num="${size%T}"; size=$(awk -v n="$num" 'BEGIN { printf "%.2f TB", n }') ;;
        *G) num="${size%G}"; size=$(awk -v n="$num" 'BEGIN { printf "%.2f GB", n }') ;;
        *M) num="${size%M}"; size=$(awk -v n="$num" 'BEGIN { printf "%.2f MB", n }') ;;
        *K) num="${size%K}"; size=$(awk -v n="$num" 'BEGIN { printf "%.2f KB", n }') ;;
        *B) num="${size%B}"; size=$(awk -v n="$num" 'BEGIN { printf "%.2f B", n }') ;;
      esac
      printf 'journal\t%s\tLog hệ thống đã lưu\tXóa log hệ thống cũ hơn 30 ngày\n' "$size"
    else
      printf 'journal\tunknown\tLog hệ thống đã lưu\tXóa log hệ thống cũ hơn 30 ngày\n'
    fi
  fi
  if command -v snap >/dev/null 2>&1; then
    LC_ALL=C snap list --all </dev/null 2>/dev/null | awk '
      NR>1 {
        disabled=0
        note_count=split($NF, notes, ",")
        for (i=1;i<=note_count;i++) if (notes[i]=="disabled") disabled=1
        if (disabled) print "snap:" $1 ":" $3 "\tunknown\t" $1 " (revision " $3 ")\tXóa bản snap cũ đã tắt; không quay lại bản trước được"
      }
    '
  fi
}

_gou_macos_applications_root() {
  printf '%s\n' '/Applications'
}

_gou_macos_assets_download_root() {
  printf '%s\n' '/System/Library/AssetsV2/downloadDir'
}

_gou_macos_updates_root() {
  printf '%s\n' '/Library/Updates'
}

_gou_macos_assets_root() {
  printf '%s\n' '/System/Library/AssetsV2'
}

_gou_macos_pending_root() {
  printf '%s\n' '/System/Library/AssetsV2/com_apple_MobileAsset_MacSoftwareUpdate'
}

_gou_macos_version_compare() {
  local left="$1" right="$2" left_part right_part left_number right_number
  while [ -n "$left" ] || [ -n "$right" ]; do
    if [ -n "$left" ]; then
      case "$left" in
        *.*) left_part="${left%%.*}"; left="${left#*.}" ;;
        *) left_part="$left"; left="" ;;
      esac
    else
      left_part=0
    fi
    if [ -n "$right" ]; then
      case "$right" in
        *.*) right_part="${right%%.*}"; right="${right#*.}" ;;
        *) right_part="$right"; right="" ;;
      esac
    else
      right_part=0
    fi
    left_number=$((10#$left_part))
    right_number=$((10#$right_part))
    if [ "$left_number" -gt "$right_number" ]; then
      printf '1\n'
      return 0
    fi
    if [ "$left_number" -lt "$right_number" ]; then
      printf '%s\n' '-1'
      return 0
    fi
  done
  printf '0\n'
}

_gou_macos_path_size() {
  local p="${1:-}"
  [ -n "$p" ] || return 1
  [ -d "$p" ] || [ -f "$p" ] || return 1
  [ -L "$p" ] && return 1
  [ -r "$p" ] && [ -x "$p" ] || return 1
  path_alloc_bytes "$p" 2>/dev/null
}

_gou_macos_updates_size() {
  local p="$(_gou_macos_updates_root)"
  [ -d "$p" ] || [ -f "$p" ] || return 1
  _gou_macos_path_size "$p"
}

_gou_macos_assets_size() {
  local root="$(_gou_macos_assets_root)"
  local download="$(_gou_macos_assets_download_root)"
  local p size total=0
  [ -d "$root" ] || [ -d "$download" ] || return 1
  [ -r "$root" ] && [ -x "$root" ] || return 1
  for p in "$download" "$root"/*SoftwareUpdate*; do
    [ -e "$p" ] || [ -L "$p" ] || continue
    [ -L "$p" ] && return 1
    [ -d "$p" ] || [ -f "$p" ] || continue
    [ -r "$p" ] && [ -x "$p" ] || return 1
    size=$(_gou_macos_path_size "$p") || return 1
    case "$size" in ''|*[!0-9]*) return 1 ;; esac
    total=$((total + size))
  done
  printf '%s\n' "$total"
}

_gou_macos_installer_allowed() {
  local p="${1:-}"
  local apps="$(_gou_macos_applications_root)"
  [ -d "$p" ] || return 1
  [ -L "$p" ] && return 1
  is_bad_path "$p" && return 1
  path_no_symlink "$p" || return 1
  case "$(dirname "$p")" in "$apps") ;; *) return 1 ;; esac
  case "$(basename "$p")" in 'Install macOS'*'.app') ;; *) return 1 ;; esac
  path_same_fs "$apps" "$p" || return 1
  return 0
}

_gou_darwin_actions() {
  local p
  local apps="$(_gou_macos_applications_root)"
  [ -d "$apps" ] || return 0
  [ -L "$apps" ] && return 0
  for p in "$apps"/Install\ macOS*.app; do
    [ -e "$p" ] || [ -L "$p" ] || continue
    _gou_macos_installer_allowed "$p" || continue
    local size
    size=$(path_alloc_bytes "$p") || size=unknown
    if [ "$size" != "unknown" ]; then
      size=$(format_bytes "$size")
    fi
    printf 'macapp:%s\t%s\t%s\tBộ cài macOS, cần thì phải tải lại\n' "$p" "$size" "$(sanitize_display "$p")"
  done
}

group_os_update_actions() {
  local os="${CLEANUP_OS:-$(uname -s 2>/dev/null)}"
  case "$os" in Linux) _gou_linux_actions ;; Darwin) _gou_darwin_actions ;; esac
}

_gou_validate_snap_name() {
  case "$1" in ''|*[[:cntrl:]]*|*[*?[\ ]*) return 1 ;; esac
  case "$1" in *[!abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._+-]*) return 1 ;; esac
  case "$2" in ''|*[!0-9]*) return 1 ;; esac
  return 0
}

group_os_update_snap_remove() {
  local name="${1:-}"
  local revision="${2:-}"
  _gou_validate_snap_name "$name" "$revision" || return 1
  snap remove "$name" "--revision=$revision" </dev/null
}

group_os_update_run_action() {
  local id="${1:-}"
  local os="${CLEANUP_OS:-$(uname -s 2>/dev/null)}"
  case "$os:$id" in
    Linux:apt)
      DEBIAN_FRONTEND=noninteractive apt-get -y autoremove --purge </dev/null
      ;;
    Linux:journal)
      journalctl --vacuum-time=30d </dev/null
      ;;
    Linux:snap*)
      local name rev
      name="${id#snap:}"
      rev="${name#*:}"
      name="${name%%:*}"
      group_os_update_snap_remove "$name" "$rev"
      ;;
    Darwin:macapp*)
      local p="${id#macapp:}"
      _gou_macos_installer_allowed "$p" || return 1
      safe_delete "$p" dir || return 1
      ;;
    *) return 1 ;;
  esac
}

_gou_scan_actions() {
  local actions="${1:-$CLEANUP_DIR/group_os_update.actions}"
  : > "$actions"
  group_os_update_actions > "$actions"
}

_gou_build_report() {
  local actions="${1:-}"
  local body_file="${2:-}"
  local index=0 count=0 report_count=0 id size name note
  local assets_size updates_size assets_display updates_root updates_display
  local os="${CLEANUP_OS:-$(uname -s 2>/dev/null)}"
  _GOU_COUNT=0
  _GOU_REPORT_COUNT=0
  : > "$body_file"
  if [ -f "$actions" ]; then
    while IFS=$'\t' read -r id size name note; do
      [ -n "$id" ] || continue
      index=$((index + 1))
      count=$((count + 1))
      case "$size" in unknown) size='chưa rõ' ;; unreadable) size='không đọc được' ;; esac
      printf '  [%s] %s  %s\n' "$index" "$size" "$name" >> "$body_file"
      [ -n "$note" ] && printf '      %s\n' "$note" >> "$body_file"
    done < "$actions"
  fi
  report_count=0
  case "$os" in
    Darwin)
      local has_assets=0 has_updates=0
      assets_size=$(_gou_macos_assets_size) || assets_size=unreadable
      updates_size=$(_gou_macos_updates_size) || updates_size=unreadable
      if [ -n "$(_gou_macos_assets_root)" ] && { [ -d "$(_gou_macos_assets_root)" ] || [ -d "$(_gou_macos_assets_download_root)" ]; }; then
        has_assets=1
        report_count=$((report_count + 1))
        case "$assets_size" in unreadable) assets_display='không đọc được' ;; *) assets_display=$(format_bytes "$assets_size") ;; esac
      fi
      updates_root=$(_gou_macos_updates_root)
      if [ -d "$updates_root" ] || [ -f "$updates_root" ]; then
        has_updates=1
        report_count=$((report_count + 1))
        case "$updates_size" in unreadable) updates_display='không đọc được' ;; *) updates_display=$(format_bytes "$updates_size") ;; esac
      fi
      if [ "$report_count" -gt 0 ]; then
        if [ "$count" -eq 0 ] && [ "$assets_size" != "unreadable" ] && [ "$updates_size" != "unreadable" ] && ! group_os_update_busy; then
          printf 'Không có bản cập nhật cũ nào cần dọn.\n' >> "$body_file"
        fi
        printf 'Các thư mục dưới đây do macOS tự quản lý, không cần xóa:\n' >> "$body_file"
        if [ "$has_assets" -eq 1 ]; then
          printf '  %s  /System/Library/AssetsV2\n' "$assets_display" >> "$body_file"
        fi
        if [ "$has_updates" -eq 1 ]; then
          printf '  %s  /Library/Updates\n' "$updates_display" >> "$body_file"
        fi
      fi
      ;;
    Linux)
      local linux_report_header=0
      if command -v dnf >/dev/null 2>&1; then
        [ "$linux_report_header" -eq 1 ] || { printf 'Bạn có thể tự chạy các lệnh sau để dọn thêm:\n' >> "$body_file"; linux_report_header=1; }
        printf '  sudo dnf remove --oldinstallonly  (xóa các bản kernel cũ)\n' >> "$body_file"
        report_count=$((report_count + 1))
      fi
      if command -v pacman >/dev/null 2>&1; then
        [ "$linux_report_header" -eq 1 ] || { printf 'Bạn có thể tự chạy các lệnh sau để dọn thêm:\n' >> "$body_file"; linux_report_header=1; }
        printf '  sudo paccache -r  (xóa gói cũ đã tải về, cần cài pacman-contrib)\n' >> "$body_file"
        report_count=$((report_count + 1))
      fi
      if command -v flatpak >/dev/null 2>&1; then
        [ "$linux_report_header" -eq 1 ] || { printf 'Bạn có thể tự chạy các lệnh sau để dọn thêm:\n' >> "$body_file"; linux_report_header=1; }
        printf '  flatpak uninstall --unused  (xóa thành phần Flatpak không còn dùng)\n' >> "$body_file"
        report_count=$((report_count + 1))
      fi
      ;;
  esac
  _GOU_COUNT=$count
  _GOU_REPORT_COUNT=$report_count
  return 0
}

group_os_update_menu() {
  local count=0 report_count=0 choice ids_file index id size name note answer free before after
  local body_file wrote_report=0
  report_reset
  printf '[1/1] Bản cập nhật hệ điều hành\n'
  local actions="$CLEANUP_DIR/group_os_update.actions"
  body_file="$CLEANUP_DIR/group_os_update.report"
  if command -v _spin_start >/dev/null 2>&1; then
    _spin_start 'Đang tìm 1/1: Bản cập nhật hệ điều hành'
  else
    printf '  [...] Đang tìm 1/1: Bản cập nhật hệ điều hành...\n'
  fi
  _gou_scan_actions "$actions"
  _gou_build_report "$actions" "$body_file"
  if command -v _spin_stop >/dev/null 2>&1; then
    _spin_stop 'Đã tìm xong 1/1: Bản cập nhật hệ điều hành'
  else
    printf '  [✓] Đã tìm xong 1/1: Bản cập nhật hệ điều hành\n'
  fi
  count=$_GOU_COUNT
  report_count=$_GOU_REPORT_COUNT
  if [ "$count" -eq 0 ] && [ "$report_count" -eq 0 ]; then
    rm -f -- "$body_file"
    printf 'Không tìm thấy bản cập nhật hệ điều hành nào để dọn.\n'
  else
    cat "$body_file"
    if report_begin; then
      if report_write_text_file "cap-nhat-he-dieu-hanh.txt" "BẢN CẬP NHẬT HỆ ĐIỀU HÀNH" "$count" "" "$body_file"; then
        wrote_report=1
      fi
    fi
    rm -f -- "$body_file"
    if [ "$wrote_report" -eq 1 ]; then
      printf 'Danh sách chi tiết đã lưu tại: %s\n' "$REPORT_RUN_DIR"
    fi
  fi
  if group_os_update_busy; then
    printf 'Hệ điều hành đang tải, cài hoặc chờ khởi động lại để cập nhật. Không dọn lúc này.\n'
    return 0
  fi
  if [ "$count" -eq 0 ]; then return 0; fi
  if [ "${CLEANUP_ELEVATED:-0}" != "1" ]; then
    printf 'Cần chạy bằng quyền root/Administrator để dọn các mục này.\n'
    print_sudo_help "dọn"
    return 0
  fi
  printf 'Nhập số mục cần xóa, cách nhau bằng dấu cách (Enter để hủy): '
  if ! IFS= read -r choice; then choice=""; fi
  if [ -z "$choice" ]; then printf 'Đã hủy xóa.\n'; return 0; fi
  ids_file="$CLEANUP_DIR/group_os_update.selection"
  if ! group_selection_validate "$choice" "$count" "$ids_file"; then
    printf 'Lựa chọn không hợp lệ.\n'
    return 0
  fi
  printf 'CẢNH BÁO: dữ liệu bị xóa vĩnh viễn, không vào thùng rác.\n'
  index=0
  while IFS=$'\t' read -r id size name note; do
    [ -n "$id" ] || continue
    index=$((index + 1))
    if grep -Fxq "$index" "$ids_file"; then
      case "$size" in unknown) size='chưa rõ' ;; unreadable) size='không đọc được' ;; esac
      printf '  [%s] %s  %s\n' "$index" "$size" "$name"
      [ -n "$note" ] && printf '      %s\n' "$note"
    fi
  done < "$actions"
  printf 'Gõ XOA để xác nhận: '
  if ! IFS= read -r answer; then answer=""; fi
  if [ "$answer" != "XOA" ]; then
    printf 'Đã hủy xóa.\n'
    return 0
  fi
  CLEAN_DEL_COUNT=0
  CLEAN_SKIP_COUNT=0
  CLEAN_ERR_COUNT=0
  report_result_begin || true
  if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ]; then
    report_result_append "[1/1] Bản cập nhật hệ điều hành" || true
  fi
  if group_os_update_busy; then
    printf 'Hệ điều hành đang tải, cài hoặc chờ khởi động lại để cập nhật. Không dọn lúc này.\n'
    if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ]; then
      report_result_append "  [BỎ QUA] Hệ điều hành đang tải, cài hoặc chờ khởi động lại để cập nhật. Không dọn lúc này." || true
    fi
    index=0
    while IFS=$'\t' read -r id size name note; do
      [ -n "$id" ] || continue
      index=$((index + 1))
      if grep -Fxq "$index" "$ids_file"; then
        CLEAN_SKIP_COUNT=$((CLEAN_SKIP_COUNT + 1))
      fi
    done < "$actions"
    printf '  Đã xóa %s, bỏ qua %s, lỗi %s\n' "$CLEAN_DEL_COUNT" "$CLEAN_SKIP_COUNT" "$CLEAN_ERR_COUNT"
    report_result_finish 0
    return 0
  fi
  before=$(_gou_free_bytes)
  index=0
  local stopped_busy=0
  while IFS=$'\t' read -r id size name note; do
    [ -n "$id" ] || continue
    index=$((index + 1))
    if grep -Fxq "$index" "$ids_file"; then
      if [ "$stopped_busy" -eq 1 ]; then
        CLEAN_SKIP_COUNT=$((CLEAN_SKIP_COUNT + 1))
        report_result_log "  [BỎ QUA] $name (hệ điều hành đang bận cập nhật)"
        continue
      fi
      if group_os_update_busy; then
        printf 'Hệ điều hành đang tải, cài hoặc chờ khởi động lại để cập nhật. Không dọn lúc này.\n'
        stopped_busy=1
        CLEAN_SKIP_COUNT=$((CLEAN_SKIP_COUNT + 1))
        report_result_log "  [BỎ QUA] $name (hệ điều hành đang bận cập nhật)"
        continue
      fi
      if group_os_update_run_action "$id"; then
        CLEAN_DEL_COUNT=$((CLEAN_DEL_COUNT + 1))
        report_result_log "  [ĐÃ XÓA] $name"
      else
        CLEAN_ERR_COUNT=$((CLEAN_ERR_COUNT + 1))
        report_result_log "  [LỖI] $name"
      fi
    fi
  done < "$actions"
  after=$(_gou_free_bytes)
  if [ "$after" -gt "$before" ]; then
    before=$((after-before))
  else
    before=0
  fi
  printf '  Đã xóa %s, bỏ qua %s, lỗi %s\n' "$CLEAN_DEL_COUNT" "$CLEAN_SKIP_COUNT" "$CLEAN_ERR_COUNT"
  printf 'Đã giải phóng: %s\n' "$(format_bytes "$before")"
  report_result_finish "$before"
  disk_info_refresh
  free="${DISK_FREE_BYTES:-0}"
  printf 'Ổ đĩa đang trống: %s\n' "$(format_bytes "$free")"
  return 0
}
