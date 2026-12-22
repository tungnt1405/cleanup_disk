# shellcheck shell=bash
# Lấy và hiển thị dung lượng ổ đĩa chứa HOME.

disk_info_refresh() {
  DISK_TOTAL_BYTES=0
  DISK_USED_BYTES=0
  DISK_FREE_BYTES=0
  if ! command -v df >/dev/null 2>&1; then
    printf 'Cảnh báo: không tìm thấy lệnh df, đặt dung lượng ổ đĩa về 0.\n' >&2
    return 0
  fi
  local out fields total used avail
  if ! out=$(df -kP "${HOME:-/}" 2>/dev/null); then
    printf 'Cảnh báo: không đọc được dung lượng ổ đĩa, đặt về 0.\n' >&2
    return 0
  fi
  fields=$(printf '%s\n' "$out" | awk 'NR == 2 { print $2, $3, $4 }')
  if [ -z "$fields" ]; then
    printf 'Cảnh báo: không đọc được dung lượng ổ đĩa, đặt về 0.\n' >&2
    return 0
  fi
  set -- $fields
  if [ "$#" -ne 3 ]; then
    printf 'Cảnh báo: dữ liệu df không hợp lệ, đặt về 0.\n' >&2
    return 0
  fi
  total="$1"
  used="$2"
  avail="$3"
  case "$total$used$avail" in
    *[!0-9]*)
      printf 'Cảnh báo: dữ liệu df không hợp lệ, đặt về 0.\n' >&2
      return 0
      ;;
  esac
  DISK_TOTAL_BYTES=$(( total * 1024 ))
  DISK_USED_BYTES=$(( used * 1024 ))
  DISK_FREE_BYTES=$(( avail * 1024 ))
  return 0
}

disk_info_print() {
  local total="${DISK_TOTAL_BYTES:-0}"
  local used="${DISK_USED_BYTES:-0}"
  local free="${DISK_FREE_BYTES:-0}"
  printf 'Dung lượng (ổ hệ thống):\n'
  printf '  Tổng cộng   : %s\n' "$(format_bytes "$total")"
  printf '  Đã sử dụng  : %s\n' "$(format_bytes "$used")"
  printf '  Còn trống   : %s\n' "$(format_bytes "$free")"
}
