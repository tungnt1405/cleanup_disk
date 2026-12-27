#!/usr/bin/env bash
set -u

SCRIPT_DIR=$(CDPATH= cd -P "$(dirname "$0")" && pwd -P)
CLEANUP_SCRIPT_PATH="$SCRIPT_DIR/cleanup.sh"
umask 077

# shellcheck source=sh/lib/common.sh
. "$SCRIPT_DIR/sh/lib/common.sh"
# shellcheck source=sh/lib/disk_info.sh
. "$SCRIPT_DIR/sh/lib/disk_info.sh"
# shellcheck source=sh/lib/group_system.sh
. "$SCRIPT_DIR/sh/lib/group_system.sh"
# shellcheck source=sh/lib/group_ai.sh
. "$SCRIPT_DIR/sh/lib/group_ai.sh"
# shellcheck source=sh/lib/group_packages.sh
. "$SCRIPT_DIR/sh/lib/group_packages.sh"
# shellcheck source=sh/lib/group_zero.sh
. "$SCRIPT_DIR/sh/lib/group_zero.sh"
# shellcheck source=sh/lib/group_trash.sh
. "$SCRIPT_DIR/sh/lib/group_trash.sh"
# shellcheck source=sh/lib/group_large.sh
. "$SCRIPT_DIR/sh/lib/group_large.sh"
# shellcheck source=sh/lib/group_browser.sh
. "$SCRIPT_DIR/sh/lib/group_browser.sh"
# shellcheck source=sh/lib/group_os_update.sh
. "$SCRIPT_DIR/sh/lib/group_os_update.sh"
# shellcheck source=sh/lib/disk_usage.sh
. "$SCRIPT_DIR/sh/lib/disk_usage.sh"
# shellcheck source=sh/lib/report.sh
. "$SCRIPT_DIR/sh/lib/report.sh"

_SPIN_PID=""

_spin_stop() {
  if [ -n "${_SPIN_PID:-}" ]; then
    kill "$_SPIN_PID" 2>/dev/null || true
    wait "$_SPIN_PID" 2>/dev/null || true
    _SPIN_PID=""
  fi
}

trap '_spin_stop; common_cleanup' EXIT
trap '_spin_stop; exit 130' INT
trap '_spin_stop; exit 143' TERM

common_init || {
  printf 'Lỗi: không tạo được thư mục làm việc tạm.\n' >&2
  exit 1
}

# Không cho phép biến môi trường đặt sẵn ngưỡng ngày giữ lại chat/log AI.
_GAI_DAYS=7
_usage_ai_days() {
  printf 'Cách dùng: %s [--ai-days N]\n' "$0" >&2
  printf '  --ai-days N   Số ngày giữ lại chat và log AI (số nguyên 1..3650, mặc định: 7)\n' >&2
}
_parse_ai_days() {
  local val="${1:-}"
  if [ -z "$val" ]; then
    printf 'Lỗi: --ai-days thiếu giá trị.\n' >&2
    _usage_ai_days
    exit 2
  fi
  case "$val" in
    *[!0-9]*)
      printf 'Lỗi: giá trị --ai-days không hợp lệ: %s (phải là số nguyên thập phân 1..3650).\n' "$val" >&2
      _usage_ai_days
      exit 2
      ;;
  esac
  local stripped="$val"
  while [ "${stripped#0}" != "$stripped" ]; do
    stripped="${stripped#0}"
  done
  [ -n "$stripped" ] || stripped=0
  if [ "${#stripped}" -gt 4 ]; then
    printf 'Lỗi: giá trị --ai-days ngoài phạm vi 1..3650: %s.\n' "$val" >&2
    _usage_ai_days
    exit 2
  fi
  local num=$(( 10#$stripped ))
  if [ "$num" -lt 1 ] || [ "$num" -gt 3650 ]; then
    printf 'Lỗi: giá trị --ai-days ngoài phạm vi 1..3650: %s.\n' "$val" >&2
    _usage_ai_days
    exit 2
  fi
  _GAI_DAYS="$num"
}
_seen_ai_days=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --ai-days)
      if [ "$_seen_ai_days" -eq 1 ]; then
        printf 'Lỗi: cờ --ai-days bị lặp lại.\n' >&2
        _usage_ai_days
        exit 2
      fi
      if [ "$#" -lt 2 ]; then
        printf 'Lỗi: --ai-days thiếu giá trị.\n' >&2
        _usage_ai_days
        exit 2
      fi
      _parse_ai_days "$2"
      _seen_ai_days=1
      shift 2
      ;;
    --ai-days=*)
      if [ "$_seen_ai_days" -eq 1 ]; then
        printf 'Lỗi: cờ --ai-days bị lặp lại.\n' >&2
        _usage_ai_days
        exit 2
      fi
      _parse_ai_days "${1#--ai-days=}"
      _seen_ai_days=1
      shift
      ;;
    *)
      shift
      ;;
  esac
done

CLEANUP_ELEVATED=0
if [ "$(id -u)" -eq 0 ]; then
  CLEANUP_ELEVATED=1
fi

BANNER='[!] ĐANG CHẠY BẰNG QUYỀN ROOT/ADMIN: sẽ quét cả hệ thống và mọi tài khoản trên máy.'

_os_label() {
  case "$(uname -s)" in
    Linux) printf 'Linux' ;;
    Darwin) printf 'macOS' ;;
    *) uname -s ;;
  esac
}

_print_header() {
  disk_info_refresh
  printf '============================================================\n'
  printf '  DỌN DẸP Ổ ĐĨA - DISK CLEANUP\n'
  printf '============================================================\n'
  if [ "$CLEANUP_ELEVATED" = "1" ]; then
    printf '%s\n' "$BANNER"
  fi
  printf 'Hệ điều hành : %s\n' "$(_os_label)"
  printf 'Thư mục nhà : %s\n' "${HOME:-}"
  disk_info_print
  printf '%s\n' '------------------------------------------------------------'
  printf 'MENU CHÍNH\n'
  printf '  1. Xem trước dung lượng có thể dọn\n'
  printf '  2. Xem thư mục chiếm nhiều dung lượng\n'
  printf '  3. Dọn tất cả phần an toàn (mục 4 đến 8)\n'
  printf '  4. Dọn log hệ thống, file tạm và danh sách mở gần đây\n'
  printf '  5. Dọn cache, log và đoạn chat cũ của ứng dụng AI\n'
  printf '  6. Dọn file rỗng và thư mục trống\n'
  printf '  7. Dọn cache của npm, Python, Go, Rust...\n'
  printf '  8. Dọn thùng rác\n'
  printf '  9. Dọn cache trình duyệt\n'
  printf '  10. Tìm và dọn dữ liệu lớn\n'
  printf '  11. Dọn bản cập nhật hệ điều hành\n'
  printf '  R. Xóa báo cáo đã lưu\n'
  printf '  12. Thoát (Q)\n'
  printf '%s\n' '------------------------------------------------------------'
}

_reset_manifest() {
  : > "$MANIFEST"
  : > "$PATHS"
  MANIFEST_COUNT=0
  CLEAN_FREED=0
  GROUP_SYSTEM_UNREADABLE=0
  GROUP_TRASH_UNREADABLE=0
  GROUP_TRASH_FINDER_EMPTIED=0
  group_ai_reset
  group_large_unreadable_reset
  report_reset
}

_group_name() {
  case "$1" in
    2) printf 'Log hệ thống, file tạm và danh sách mở gần đây' ;;
    3) printf 'Ứng dụng AI: cache, log và đoạn chat cũ hơn %s ngày' "${_GAI_DAYS:-7}" ;;
    4) printf 'File rỗng và thư mục trống' ;;
    5) printf 'Cache của npm, Python, Go, Rust...' ;;
    6) printf 'Thùng rác' ;;
    8) printf 'Dữ liệu lớn' ;;
    9) printf 'Cache trình duyệt' ;;
    10) printf 'Bản cập nhật hệ điều hành' ;;
    *) printf 'Không xác định' ;;
  esac
}

_scan_group() {
  case "$1" in
    2) group_system_scan ;;
    3) group_ai_scan ;;
    4) group_zero_scan ;;
    5) group_packages_scan ;;
    6) group_trash_scan ;;
    8) group_large_scan ;;
    9) group_browser_scan ;;
    10) _gou_scan_actions ;;
  esac
}

_scan_group_ui() {
  local g="$1"
  local position="${2:-1}"
  local total="${3:-1}"
  local label="$position/$total: $(_group_name "$g")"
  local ell='...'
  case "$label" in *...) ell='' ;; esac
  local i ch
  if [ -t 1 ]; then
    printf '\r\033[K\033[?7l  [|] Đang tìm %s%s\033[?7h' "$label" "$ell"
    (
      i=0
      while :; do
        case $((i % 4)) in
          0) ch='|' ;;
          1) ch='/' ;;
          2) ch='-' ;;
          3) ch='\' ;;
        esac
        printf '\r  [%s' "$ch"
        i=$((i + 1))
        sleep 0.15 2>/dev/null || sleep 1
      done
    ) &
    _SPIN_PID=$!
    _scan_group "$g"
    _spin_stop
    printf '\r  [✓] Đã tìm xong %s: %s\033[K\n' "$position/$total" "$(_group_name "$g")"
  else
    printf '  [...] Đang tìm %s%s\n' "$label" "$ell"
    _scan_group "$g"
    printf '  [✓] Đã tìm xong %s: %s\n' "$position/$total" "$(_group_name "$g")"
  fi
}

_scan_groups_ui() {
  local total="$#"
  local index=0
  local g
  for g in "$@"; do
    index=$((index + 1))
    _scan_group_ui "$g" "$index" "$total"
  done
}

_clean_group() {
  case "$1" in
    2) group_system_clean ;;
    3) group_ai_clean ;;
    4) group_zero_clean ;;
    5) group_packages_clean ;;
    6) group_trash_clean ;;
  esac
}

_print_group() {
  local g="$1"
  local position="${2:-1}"
  local total="${3:-1}"
  local gt pretty cnt fname wrote_report=0 body_file names_file actions_file has_content=0
  printf '[%s/%s] %s\n' "$position" "$total" "$(_group_name "$g")"
  case "$g" in
    9)
      gt=$(manifest_group_total 9)
      pretty=$(format_bytes "$gt")
      names_file="$CLEANUP_DIR/group_browser.names"
      body_file="$CLEANUP_DIR/group_browser.report"
      _gb_build_report "$names_file" "$body_file" 0
      cnt="$_GB_COUNT"
      _PREVIEW_G9_COUNT="$cnt"
      [ "$cnt" -gt 0 ] && has_content=1
      if [ "$has_content" = "1" ] && [ "${REPORT_ACTIVE:-0}" = "1" ]; then
        if report_write_text_file "cache-trinh-duyet.txt" "CACHE TRÌNH DUYỆT" "$cnt" "$pretty" "$body_file"; then
          wrote_report=1
        fi
      fi
      if [ "$has_content" = "1" ] && [ "$wrote_report" = "0" ]; then
        cat "$body_file"
      fi
      rm -f -- "$body_file" "$names_file"
      printf '  Có thể dọn: %s (%s mục)\n' "$pretty" "$cnt"
      if [ "$wrote_report" = "1" ]; then
        printf '  Chi tiết: cache-trinh-duyet.txt\n'
      fi
      return 0
      ;;
    8)
      gt=$(manifest_group_total 8)
      pretty=$(format_bytes "$gt")
      cnt=$(manifest_group_count 8)
      body_file="$CLEANUP_DIR/group_large.report"
      local large_unr=0
      if command -v group_large_unreadable >/dev/null 2>&1 && group_large_unreadable; then
        large_unr=1
      fi
      if [ "$cnt" -gt 0 ] || [ "$large_unr" -eq 1 ]; then
        has_content=1
        : > "$body_file"
        if [ "$cnt" -gt 0 ]; then
          _group_large_print_manifest "$MANIFEST" > "$body_file"
        fi
        if [ "$large_unr" -eq 1 ]; then
          group_large_print_unreadable 1 >> "$body_file"
        fi
      fi
      if [ "$has_content" = "1" ] && [ "${REPORT_ACTIVE:-0}" = "1" ]; then
        if [ "$cnt" -eq 0 ] && [ "$large_unr" -eq 1 ]; then
          if report_write_text_file "du-lieu-lon.txt" "DỮ LIỆU LỚN" "" "" "$body_file"; then
            wrote_report=1
          fi
        elif report_write_text_file "du-lieu-lon.txt" "DỮ LIỆU LỚN" "$cnt" "$pretty" "$body_file"; then
          wrote_report=1
        fi
      fi
      if [ "$cnt" -gt 0 ] && [ "$wrote_report" = "0" ]; then
        _group_large_print_manifest "$MANIFEST"
      fi
      rm -f -- "$body_file"
      if [ "$large_unr" -eq 1 ] && [ "$cnt" -eq 0 ]; then
        printf '  Dữ liệu lớn: không đọc được\n'
        group_large_print_unreadable 0
      else
        printf '  Có thể dọn: %s (%s mục)\n' "$pretty" "$cnt"
        if [ "$large_unr" -eq 1 ]; then
          group_large_print_unreadable 0
        fi
      fi
      if [ "$wrote_report" = "1" ]; then
        printf '  Chi tiết: du-lieu-lon.txt\n'
      fi
      return 0
      ;;
    10)
      actions_file="$CLEANUP_DIR/group_os_update.actions"
      body_file="$CLEANUP_DIR/group_os_update.report"
      _gou_build_report "$actions_file" "$body_file"
      cnt="$_GOU_COUNT"
      _PREVIEW_G10_COUNT="$cnt"
      if [ "$cnt" -gt 0 ] || [ "${_GOU_REPORT_COUNT:-0}" -gt 0 ]; then
        has_content=1
      fi
      if [ "$has_content" = "1" ] && [ "${REPORT_ACTIVE:-0}" = "1" ]; then
        if report_write_text_file "cap-nhat-he-dieu-hanh.txt" "BẢN CẬP NHẬT HỆ ĐIỀU HÀNH" "$cnt" "" "$body_file"; then
          wrote_report=1
        fi
      fi
      if [ "$has_content" = "1" ] && [ "$wrote_report" = "0" ]; then
        cat "$body_file"
      fi
      rm -f -- "$body_file"
      printf '  Có thể dọn: %s mục (dung lượng không tính vào tổng)\n' "$cnt"
      if [ "$wrote_report" = "1" ]; then
        printf '  Chi tiết: cap-nhat-he-dieu-hanh.txt\n'
      fi
      if group_os_update_busy; then
        printf 'Hệ điều hành đang tải, cài hoặc chờ khởi động lại để cập nhật. Không dọn lúc này.\n'
      fi
      return 0
      ;;
  esac
  gt=$(manifest_group_total "$g")
  pretty=$(format_bytes "$gt")
  cnt=$(manifest_group_count "$g")
  if [ "${REPORT_ACTIVE:-0}" = "1" ]; then
    if report_write_group "$g" "$(_group_name "$g")"; then
      wrote_report=1
    fi
  fi
  if [ "$wrote_report" = "0" ]; then
    manifest_print_group "$g"
  fi
  if [ "$g" = "2" ] && command -v group_system_unreadable >/dev/null 2>&1 && group_system_unreadable; then
    printf '  Không đọc được danh sách mở gần đây.\n'
  fi
  if [ "$g" = "6" ] && group_trash_unreadable; then
    if [ "$gt" -gt 0 ]; then
      printf '  Có thể dọn: %s (%s mục)\n' "$pretty" "$cnt"
    fi
    printf '  Không đọc được thùng rác.\n'
    if [ "${CLEANUP_OS:-$(uname -s 2>/dev/null)}" = "Darwin" ]; then
      printf '  Nếu chỉ muốn dọn thùng rác, mở Finder và chọn Dọn sạch Thùng rác.\n'
      if [ "${CLEANUP_ELEVATED:-0}" != "1" ] && [ "${_CURRENT_MENU:-}" != "8" ]; then
        printf '  Hoặc vào mục 8 để dọn toàn bộ thùng rác bằng Finder.\n'
      fi
    fi
  else
    printf '  Có thể dọn: %s (%s mục)\n' "$pretty" "$cnt"
  fi
  if [ "$g" = "3" ]; then
    group_ai_skipped_agents
    if command -v group_ai_opencode_lines >/dev/null 2>&1; then
      group_ai_opencode_lines
    fi
    if group_ai_has_chats; then
      printf '  Lưu ý: các đoạn chat cũ hơn %s ngày sẽ bị xóa vĩnh viễn.\n' "${_GAI_DAYS:-7}"
    fi
  fi
  if [ "$wrote_report" = "1" ]; then
    fname=$(report_group_filename "$g")
    printf '  Chi tiết: %s\n' "$fname"
  fi
  if [ "$g" = "6" ]; then
    group_trash_projects_notice
  fi
}

_print_groups() {
  local total="$#"
  local index=0
  local g
  for g in "$@"; do
    index=$((index + 1))
    _print_group "$g" "$index" "$total"
  done
}

_print_opencode_total_note() {
  local oc_info oc_mode oc_est
  if command -v group_ai_opencode_prompt_info >/dev/null 2>&1; then
    oc_info=$(group_ai_opencode_prompt_info 2>/dev/null) || oc_info=""
    if [ -n "$oc_info" ]; then
      IFS=$'\t' read -r oc_mode oc_est <<< "$oc_info"
      if [ -n "$oc_est" ]; then
        if [ "$oc_mode" = "compact" ]; then
          printf 'Nén dữ liệu OpenCode: ước tính thêm %s.\n' "$oc_est"
        else
          printf 'Đoạn chat OpenCode cũ: ước tính thêm %s.\n' "$oc_est"
        fi
      fi
    fi
  fi
}

_print_summary() {
  local total free any_unr=0
  total=$(manifest_total)
  free="${DISK_FREE_BYTES:-0}"
  printf 'Tổng dung lượng có thể giải phóng: %s\n' "$(format_bytes "$total")"
  _print_opencode_total_note
  printf 'Ổ đĩa đang trống: %s\n' "$(format_bytes "$free")"
  printf 'Ước tính còn trống sau khi dọn: %s\n' "$(format_bytes $(( free + total )))"
  if command -v group_trash_unreadable >/dev/null 2>&1 && group_trash_unreadable; then
    any_unr=1
  fi
  if command -v group_system_unreadable >/dev/null 2>&1 && group_system_unreadable; then
    any_unr=1
  fi
  if [ "$any_unr" -eq 1 ]; then
    print_permission_help
  fi
}

_print_preview_summary() {
  local safe=0 opt=0 g gt total free any_unr=0
  for g in 2 3 4 5 6; do
    gt=$(manifest_group_total "$g")
    safe=$((safe + gt))
  done
  for g in 9 8; do
    gt=$(manifest_group_total "$g")
    opt=$((opt + gt))
  done
  total=$((safe + opt))
  _PREVIEW_SAFE_TOTAL="$safe"
  _PREVIEW_OPT_TOTAL="$opt"
  _PREVIEW_TOTAL="$total"
  free="${DISK_FREE_BYTES:-0}"
  printf 'Dọn được ở mục 3: %s\n' "$(format_bytes "$safe")"
  printf 'Dọn riêng ở mục 9 và 10: %s\n' "$(format_bytes "$opt")"
  printf 'Tổng dung lượng có thể giải phóng: %s\n' "$(format_bytes "$total")"
  _print_opencode_total_note
  if command -v group_large_unreadable >/dev/null 2>&1 && group_large_unreadable; then
    printf 'Lưu ý: phần 7 (Dữ liệu lớn) có thư mục chưa đọc được, tổng có thể thấp hơn thực tế.\n'
    any_unr=1
  fi
  if command -v group_trash_unreadable >/dev/null 2>&1 && group_trash_unreadable; then
    any_unr=1
  fi
  if command -v group_system_unreadable >/dev/null 2>&1 && group_system_unreadable; then
    any_unr=1
  fi
  printf 'Ổ đĩa đang trống: %s\n' "$(format_bytes "$free")"
  printf 'Ước tính còn trống sau khi dọn: %s\n' "$(format_bytes $(( free + total )))"
  if [ "$any_unr" -eq 1 ]; then
    print_permission_help
  fi
}

_print_report_saved() {
  if [ "${REPORT_ANY_WRITTEN:-0}" = "1" ] && [ -n "${REPORT_RUN_DIR:-}" ]; then
    printf 'Danh sách chi tiết đã lưu tại: %s\n' "$REPORT_RUN_DIR"
  fi
}

_do_clean_groups() {
  local g freed free index=0 total="$#"
  CLEAN_FREED=0
  report_result_begin || true
  for g in "$@"; do
    index=$((index + 1))
    local gname ell='...'
    gname=$(_group_name "$g")
    case "$gname" in *...) ell='' ;; esac
    printf 'Đang dọn %s/%s: %s%s\n' "$index" "$total" "$gname" "$ell"
    CLEAN_DEL_COUNT=0
    CLEAN_SKIP_COUNT=0
    CLEAN_ERR_COUNT=0
    if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ]; then
      report_result_append "[$index/$total] $gname" || true
    fi
    _clean_group "$g"
    printf '  Đã xóa %s, bỏ qua %s, lỗi %s\n' "${CLEAN_DEL_COUNT:-0}" "${CLEAN_SKIP_COUNT:-0}" "${CLEAN_ERR_COUNT:-0}"
  done
  freed="$CLEAN_FREED"
  printf 'Đã giải phóng: %s\n' "$(format_bytes "$freed")"
  report_result_finish "$freed"
  disk_info_refresh
  free="${DISK_FREE_BYTES:-0}"
  printf 'Ổ đĩa đang trống: %s\n' "$(format_bytes "$free")"
}

_confirm_and_clean() {
  local cnt total oc_info="" oc_mode="" oc_est="" has_g3=0 g prompt
  cnt=$(manifest_count)
  total=$(manifest_total)
  for g in "$@"; do
    if [ "$g" = "3" ]; then
      has_g3=1
      break
    fi
  done
  if [ "$has_g3" -eq 1 ] && command -v group_ai_opencode_prompt_info >/dev/null 2>&1; then
    oc_info=$(group_ai_opencode_prompt_info 2>/dev/null) || oc_info=""
    if [ -n "$oc_info" ]; then
      IFS=$'\t' read -r oc_mode oc_est <<< "$oc_info"
    fi
  fi
  if [ "$CLEANUP_ELEVATED" = "1" ]; then
    printf '%s\n' "$BANNER"
  fi
  if [ -n "$oc_mode" ]; then
    if [ "$cnt" -eq 0 ]; then
      if [ "$oc_mode" = "compact" ]; then
        prompt="Nén dữ liệu OpenCode (khoảng ${oc_est})? [y/N]: "
      else
        prompt="Xóa vĩnh viễn các đoạn chat OpenCode cũ (khoảng ${oc_est})? [y/N]: "
      fi
    else
      if [ "$oc_mode" = "compact" ]; then
        prompt="Xóa vĩnh viễn $cnt mục ($(format_bytes "$total")) và nén dữ liệu OpenCode (khoảng ${oc_est})? [y/N]: "
      else
        prompt="Xóa vĩnh viễn $cnt mục ($(format_bytes "$total")) và các đoạn chat OpenCode cũ (khoảng ${oc_est})? [y/N]: "
      fi
    fi
  else
    prompt="Xóa vĩnh viễn $cnt mục ($(format_bytes "$total"))? [y/N]: "
  fi
  if ask_confirm "$prompt"; then
    _do_clean_groups "$@"
  else
    printf 'Đã hủy xóa.\n'
  fi
}

while :; do
  _print_header
  printf 'Chọn [1-12, R]: '
  if ! IFS= read -r choice; then
    printf '\n'
    exit 0
  fi
  choice="${choice%$'\r'}"
  case "$choice" in
    q|Q|12)
      exit 0
      ;;
    r|R)
      report_cleanup_menu
      wait_enter
      ;;
    1)
      _reset_manifest
      _scan_groups_ui 2 3 4 5 6 9 8 10
      report_begin || true
      _print_groups 2 3 4 5 6 9 8 10
      _print_preview_summary
      if [ "${REPORT_ACTIVE:-0}" = "1" ]; then
        PREVIEW_EXTENDED=1
        report_write_summary "$_PREVIEW_TOTAL" "${DISK_FREE_BYTES:-0}" 2 3 4 5 6 9 8 10 || true
      fi
      _print_report_saved
      printf 'Để dọn, chọn mục 3 cho phần 1 đến 5, hoặc mục 9, 10, 11 cho phần 6, 7, 8.\n'
      wait_enter
      ;;
    2)
      report_reset
      printf 'Đang phân tích dung lượng, có thể mất vài phút...\n'
      disk_usage_report
      wait_enter
      ;;
    3)
      _reset_manifest
      _scan_groups_ui 2 3 4 5 6
      report_begin || true
      _print_groups 2 3 4 5 6
      _print_summary
      if [ "${REPORT_ACTIVE:-0}" = "1" ]; then
        report_write_summary "$(manifest_total)" "${DISK_FREE_BYTES:-0}" 2 3 4 5 6 || true
      fi
      _print_report_saved
      printf 'Cache trình duyệt, dữ liệu lớn và bản cập nhật hệ điều hành được dọn riêng ở mục 9, 10, 11.\n'
      _confirm_and_clean 2 3 4 5 6
      wait_enter
      ;;
    4|5|6|7)
      _reset_manifest
      case "$choice" in
        4) group_id=2 ;;
        5) group_id=3 ;;
        6) group_id=4 ;;
        7) group_id=5 ;;
      esac
      _scan_group_ui "$group_id" 1 1
      report_begin || true
      _print_group "$group_id" 1 1
      _print_summary
      if [ "${REPORT_ACTIVE:-0}" = "1" ]; then
        report_write_summary "$(manifest_total)" "${DISK_FREE_BYTES:-0}" "$group_id" || true
      fi
      _print_report_saved
      _confirm_and_clean "$group_id"
      wait_enter
      ;;
    8)
      _CURRENT_MENU="8"
      _reset_manifest
      _scan_group_ui 6 1 1
      report_begin || true
      _print_group 6 1 1
      _print_summary
      if [ "${REPORT_ACTIVE:-0}" = "1" ]; then
        report_write_summary "$(manifest_total)" "${DISK_FREE_BYTES:-0}" 6 || true
      fi
      _print_report_saved
      if [ "$(manifest_count)" -gt 0 ] || ! group_trash_unreadable; then
        _confirm_and_clean 6
      fi
      group_trash_finder_menu
      if [ "${GROUP_TRASH_FINDER_EMPTIED:-0}" != "1" ]; then
        group_trash_projects_menu
      fi
      _CURRENT_MENU=""
      wait_enter
      ;;
    9)
      report_reset
      group_browser_menu
      wait_enter
      ;;
    10)
      report_reset
      group_large_menu
      wait_enter
      ;;
    11)
      report_reset
      group_os_update_menu
      wait_enter
      ;;
    *)
      printf 'Lựa chọn không hợp lệ.\n'
      ;;
  esac
done
