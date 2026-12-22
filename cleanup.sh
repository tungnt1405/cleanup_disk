#!/usr/bin/env bash
set -u

SCRIPT_DIR=$(CDPATH= cd -P "$(dirname "$0")" && pwd -P)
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

trap 'common_cleanup' EXIT

common_init || {
  printf 'Lỗi: không khởi tạo được phiên làm việc tạm.\n' >&2
  exit 1
}

CLEANUP_ELEVATED=0
if [ "$(id -u)" -eq 0 ]; then
  CLEANUP_ELEVATED=1
fi

BANNER='[!] ĐANG CHẠY QUYỀN ROOT/ADMIN - quét sâu hệ thống và tất cả user local.'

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
  printf '  0. Kiểm tra danh sách có thể dọn dẹp\n'
  printf '  1. Kiểm tra và dọn dẹp dung lượng\n'
  printf '  2. Chỉ dọn dẹp log hệ thống, file tạm, file mở gần nhất\n'
  printf '  3. Chỉ dọn dẹp cache ứng dụng AI (Claude, Antigravity, Copilot, OpenCode, Hermes)\n'
  printf '  4. Chỉ dọn dẹp thư mục và file thừa (0 KB)\n'
  printf '  5. Chỉ dọn dẹp package cache (npm, Python, Go, Rust, ...)\n'
  printf '  6. Chỉ dọn dẹp thùng rác\n'
  printf '  7. Thoát ứng dụng (Q - quit)\n'
  printf '%s\n' '------------------------------------------------------------'
}

_reset_manifest() {
  : > "$MANIFEST"
  : > "$PATHS"
  MANIFEST_COUNT=0
  CLEAN_FREED=0
}

_group_name() {
  case "$1" in
    2) printf 'Log hệ thống, file tạm, file mở gần nhất và cache an toàn' ;;
    3) printf 'Ứng dụng AI (Claude, Antigravity, Copilot, OpenCode, Hermes)' ;;
    4) printf 'File và thư mục thừa (0 KB)' ;;
    5) printf 'Package cache (npm, Python, Go, Rust, ...)' ;;
    6) printf 'Thùng rác' ;;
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
  esac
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
  local gt pretty
  gt=$(manifest_group_total "$g")
  pretty=$(format_bytes "$gt")
  printf '[NHÓM %s] %s\n' "$g" "$(_group_name "$g")"
  manifest_print_group "$g"
  printf '  Tổng nhóm %s: %s\n' "$g" "$pretty"
}

_print_summary() {
  local total free
  total=$(manifest_total)
  free="${DISK_FREE_BYTES:-0}"
  printf 'Tổng dung lượng có thể giải phóng: %s\n' "$(format_bytes "$total")"
  printf 'Dung lượng còn trống hiện tại: %s\n' "$(format_bytes "$free")"
  printf 'Dung lượng còn trống dự kiến sau khi dọn: %s\n' "$(format_bytes $(( free + total )))"
}

_do_clean_groups() {
  local g freed free
  CLEAN_FREED=0
  for g in "$@"; do
    _clean_group "$g"
  done
  freed="$CLEAN_FREED"
  printf 'Đã giải phóng: %s\n' "$(format_bytes "$freed")"
  disk_info_refresh
  free="${DISK_FREE_BYTES:-0}"
  printf 'Còn trống hiện tại: %s\n' "$(format_bytes "$free")"
}

_confirm_and_clean() {
  local cnt total
  cnt=$(manifest_count)
  total=$(manifest_total)
  if [ "$CLEANUP_ELEVATED" = "1" ]; then
    printf '%s\n' "$BANNER"
  fi
  if ask_confirm "Xóa $cnt mục ($(format_bytes "$total"))? [y/N]: "; then
    _do_clean_groups "$@"
  else
    printf 'Đã hủy xóa.\n'
  fi
}

while :; do
  _print_header
  printf 'Chọn [0-7]: '
  if ! IFS= read -r choice; then
    printf '\n'
    exit 0
  fi
  choice="${choice%$'\r'}"
  case "$choice" in
    q|Q)
      exit 0
      ;;
    0)
      _reset_manifest
      for g in 2 3 4 5 6; do
        _scan_group "$g"
      done
      for g in 2 3 4 5 6; do
        _print_group "$g"
      done
      _print_summary
      wait_enter
      ;;
    1)
      _reset_manifest
      for g in 2 3 4 5 6; do
        _scan_group "$g"
      done
      for g in 2 3 4 5 6; do
        _print_group "$g"
      done
      _print_summary
      _confirm_and_clean 2 3 4 5 6
      wait_enter
      ;;
    2|3|4|5|6)
      _reset_manifest
      _scan_group "$choice"
      _print_group "$choice"
      _print_summary
      _confirm_and_clean "$choice"
      wait_enter
      ;;
    7)
      printf 'Nhập Q để thoát, phím khác để quay lại menu: '
      if ! IFS= read -r ans7; then
        printf '\n'
        exit 0
      fi
      ans7="${ans7%$'\r'}"
      case "$ans7" in
        q|Q) exit 0 ;;
      esac
      ;;
    *)
      printf 'Lựa chọn không hợp lệ.\n'
      ;;
  esac
done
