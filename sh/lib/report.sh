# shellcheck shell=bash
# Thư viện lưu và dọn dẹp báo cáo cho cleanup.sh (bash 3.2-compatible).

REPORT_ACTIVE=0
REPORT_ANY_WRITTEN=0
REPORT_RUN_DIR=""
REPORT_WARNED=0
REPORT_RESULT_ACTIVE=0
REPORT_RESULT_FILE=""
REPORT_RESULT_INCOMPLETE=0
REPORT_RESULT_WARNED=0
REPORT_TIMESTAMP=""
REPORT_CHOWN_ENABLED=0
REPORT_CHOWN_DECIDED=0

report_is_clone() {
  local base="${SCRIPT_DIR:-}"
  [ -n "$base" ] || return 1
  if [ -d "$base/.git" ] || [ -f "$base/.git" ]; then
    return 0
  fi
  return 1
}

report_root() {
  if report_is_clone; then
    printf '%s\n' "${SCRIPT_DIR}/tmp"
    return 0
  fi
  local os="${CLEANUP_OS:-$(uname -s 2>/dev/null)}"
  case "$os" in
    Darwin)
      printf '%s\n' "${HOME:-}/Library/Application Support/cleanup-disk"
      ;;
    *)
      printf '%s\n' "${HOME:-}/.local/state/cleanup-disk"
      ;;
  esac
}

report_group_filename() {
  case "${1:-}" in
    2) printf '1-he-thong.txt' ;;
    3) printf '2-ung-dung-ai.txt' ;;
    4) printf '3-file-0kb.txt' ;;
    5) printf '4-package-cache.txt' ;;
    6) printf '5-thung-rac.txt' ;;
    8) printf 'du-lieu-lon.txt' ;;
    9) printf 'cache-trinh-duyet.txt' ;;
    10) printf 'cap-nhat-he-dieu-hanh.txt' ;;
    *) return 1 ;;
  esac
}

report_is_known_file() {
  case "${1:-}" in
    1-he-thong.txt|2-ung-dung-ai.txt|3-file-0kb.txt|4-package-cache.txt|5-thung-rac.txt|tong-ket.txt|ket-qua-xoa.txt|xem-thu-muc-lon.txt|cache-trinh-duyet.txt|du-lieu-lon.txt|cap-nhat-he-dieu-hanh.txt|du-an-trong-thung-rac.txt)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

_report_is_numeric() {
  case "${1:-}" in
    ''|*[!0-9]*) return 1 ;;
    *) return 0 ;;
  esac
}

_report_decide_chown() {
  local parent="${1:-}"
  if [ "${REPORT_CHOWN_DECIDED:-0}" = "1" ]; then
    return 0
  fi
  REPORT_CHOWN_DECIDED=1
  REPORT_CHOWN_ENABLED=0
  [ "$(id -u)" -eq 0 ] || return 0
  _report_is_numeric "${SUDO_UID:-}" || return 0
  _report_is_numeric "${SUDO_GID:-}" || return 0
  local owner
  owner=$(path_owner_uid "$parent" 2>/dev/null) || return 0
  if [ "$owner" = "$SUDO_UID" ]; then
    REPORT_CHOWN_ENABLED=1
  fi
  return 0
}

_report_chown_new() {
  local target="${1:-}"
  [ -n "$target" ] || return 0
  [ "${REPORT_CHOWN_ENABLED:-0}" = "1" ] || return 0
  chown -h "${SUDO_UID}:${SUDO_GID}" "$target" 2>/dev/null || true
  return 0
}

_report_warn_once() {
  local msg="${1:-}"
  if [ "${REPORT_WARNED:-0}" = "0" ]; then
    REPORT_WARNED=1
    printf 'Cảnh báo: %s\n' "$msg" >&2
  fi
}

_report_result_warn_once() {
  local msg="${1:-}"
  if [ "${REPORT_RESULT_WARNED:-0}" = "0" ]; then
    REPORT_RESULT_WARNED=1
    printf 'Cảnh báo: %s\n' "$msg" >&2
  fi
}

# _report_ensure_dir <dir> <check_symlink>
# check_symlink=1 cho thư mục báo cáo gốc, ngày, phiên; 0 cho thư mục cha đã có sẵn phía trên gốc.
_report_ensure_dir() {
  local dir="${1:-}"
  local check_sym="${2:-1}"
  [ -n "$dir" ] || return 1
  if [ "$check_sym" = "1" ] && [ -L "$dir" ]; then
    return 1
  fi
  if [ -e "$dir" ]; then
    [ -d "$dir" ] || return 1
    return 0
  fi
  local parent
  parent=$(dirname "$dir")
  if [ -n "$parent" ] && [ "$parent" != "$dir" ] && [ "$parent" != "/" ]; then
    _report_ensure_dir "$parent" 0 || return 1
  fi
  _report_decide_chown "$parent"
  if [ "$check_sym" = "1" ] && [ -L "$dir" ]; then
    return 1
  fi
  mkdir "$dir" 2>/dev/null || {
    [ -d "$dir" ] || return 1
    if [ "$check_sym" = "1" ] && [ -L "$dir" ]; then
      return 1
    fi
    return 0
  }
  _report_chown_new "$dir"
  return 0
}

_report_format_ts() {
  local d="${1:-}"
  local t="${2:-}"
  if [ "${#d}" -eq 8 ] && [ "${#t}" -eq 6 ]; then
    printf '%s-%s-%s %s:%s:%s' \
      "${d:0:4}" "${d:4:2}" "${d:6:2}" \
      "${t:0:2}" "${t:2:2}" "${t:4:2}"
  else
    printf '%s %s' "$d" "$t"
  fi
}

report_reset() {
  REPORT_ACTIVE=0
  REPORT_ANY_WRITTEN=0
  REPORT_RUN_DIR=""
  REPORT_WARNED=0
  REPORT_RESULT_ACTIVE=0
  REPORT_RESULT_FILE=""
  REPORT_RESULT_INCOMPLETE=0
  REPORT_RESULT_WARNED=0
  REPORT_TIMESTAMP=""
  REPORT_CHOWN_ENABLED=0
  REPORT_CHOWN_DECIDED=0
  PREVIEW_EXTENDED=0
  _PREVIEW_G9_COUNT=""
  _PREVIEW_G10_COUNT=""
  _PREVIEW_SAFE_TOTAL=0
  _PREVIEW_OPT_TOTAL=0
  _PREVIEW_TOTAL=0
}

report_begin() {
  umask 077
  report_reset

  local root date_str time_str date_dir n cand
  root=$(report_root)
  if [ -z "$root" ]; then
    _report_warn_once "không xác định được thư mục lưu báo cáo; sẽ hiển thị danh sách trực tiếp trên màn hình."
    return 1
  fi
  if [ -L "$root" ]; then
    _report_warn_once "không ghi vào thư mục báo cáo vì đây là liên kết ($root); sẽ hiển thị danh sách trên màn hình."
    return 1
  fi
  if ! _report_ensure_dir "$root" 1; then
    _report_warn_once "không tạo được thư mục báo cáo ($root); sẽ hiển thị danh sách trực tiếp trên màn hình."
    return 1
  fi

  date_str=$(date +%Y%m%d) || {
    _report_warn_once "không lấy được ngày hệ thống; sẽ hiển thị danh sách trực tiếp trên màn hình."
    return 1
  }
  time_str=$(date +%H%M%S) || {
    _report_warn_once "không lấy được giờ hệ thống; sẽ hiển thị danh sách trực tiếp trên màn hình."
    return 1
  }
  REPORT_TIMESTAMP=$(_report_format_ts "$date_str" "$time_str")

  date_dir="${root}/${date_str}"
  if [ -L "$date_dir" ]; then
    _report_warn_once "không ghi vào thư mục ngày vì đây là liên kết ($date_dir); sẽ hiển thị danh sách trên màn hình."
    return 1
  fi
  if ! _report_ensure_dir "$date_dir" 1; then
    _report_warn_once "không tạo được thư mục ngày ($date_dir); sẽ hiển thị danh sách trực tiếp trên màn hình."
    return 1
  fi

  _report_decide_chown "$date_dir"

  n=1
  while [ "$n" -le 9999 ]; do
    cand="${date_dir}/${time_str}-${n}"
    if [ -e "$cand" ] || [ -L "$cand" ]; then
      n=$((n + 1))
      continue
    fi
    if mkdir "$cand" 2>/dev/null; then
      _report_chown_new "$cand"
      REPORT_RUN_DIR="$cand"
      REPORT_ACTIVE=1
      return 0
    fi
    if [ -e "$cand" ] || [ -L "$cand" ]; then
      n=$((n + 1))
      continue
    fi
    break
  done

  _report_warn_once "không tạo được thư mục báo cáo dưới $date_dir; sẽ hiển thị danh sách trên màn hình."
  return 1
}

manifest_group_count() {
  local group="${1:-}"
  local sz kind grp p count=0
  if [ -f "$MANIFEST" ]; then
    while IFS=$'\t' read -r -d '' sz kind grp p; do
      [ "$grp" = "$group" ] || continue
      count=$(( count + 1 ))
    done < "$MANIFEST"
  fi
  printf '%s\n' "$count"
}

report_write_group() {
  local g="${1:-}"
  local gname="${2:-}"
  local fname fpath cnt gt pretty sz kind grp p ok=1 trash_unr=0 sys_unr=0 os=""
  [ "${REPORT_ACTIVE:-0}" = "1" ] || return 1
  [ -n "${REPORT_RUN_DIR:-}" ] || return 1
  fname=$(report_group_filename "$g") || return 1
  fpath="${REPORT_RUN_DIR}/${fname}"
  if [ -L "$fpath" ]; then
    _report_warn_once "không ghi file báo cáo vì đây là liên kết ($fpath); sẽ hiển thị danh sách trên màn hình."
    return 1
  fi
  cnt=$(manifest_group_count "$g")
  gt=$(manifest_group_total "$g")
  pretty=$(format_bytes "$gt")
  if [ "$g" = "6" ] && command -v group_trash_unreadable >/dev/null 2>&1 && group_trash_unreadable; then
    trash_unr=1
    os="${CLEANUP_OS:-$(uname -s 2>/dev/null)}"
  fi
  if [ "$g" = "2" ] && command -v group_system_unreadable >/dev/null 2>&1 && group_system_unreadable; then
    sys_unr=1
  fi
  local ai_skipped="" ai_oc=""
  if [ "$g" = "3" ]; then
    if command -v group_ai_skipped_agents >/dev/null 2>&1; then
      ai_skipped=$(group_ai_skipped_agents)
    fi
    if command -v group_ai_opencode_lines >/dev/null 2>&1; then
      ai_oc=$(group_ai_opencode_lines)
    fi
  fi
  {
    printf '%s\n' "$gname" &&
    printf 'Thời gian: %s\n' "${REPORT_TIMESTAMP:-}" &&
    if [ "$trash_unr" -eq 1 ] && [ "$cnt" -eq 0 ]; then
      printf '\n' &&
      printf 'Không đọc được thùng rác; có thể vẫn còn dữ liệu bên trong.\n' &&
      if [ "$os" = "Darwin" ]; then
        printf 'Nếu chỉ muốn dọn thùng rác, mở Finder và chọn Dọn sạch Thùng rác.\n'
      fi &&
      print_permission_help
    else
      printf 'Số mục: %s\n' "$cnt" &&
      printf 'Tổng dung lượng: %s\n' "$pretty" &&
      printf '\n' &&
      if [ -n "$ai_skipped" ]; then
        printf '%s\n' "$ai_skipped"
      fi &&
      if [ -n "$ai_oc" ]; then
        printf '%s\n' "$ai_oc"
      fi &&
      if [ "$sys_unr" -eq 1 ]; then
        printf 'Không đọc được danh sách mở gần đây.\n'
      fi &&
      if [ "$cnt" -eq 0 ]; then
        if [ -z "$ai_skipped" ] && [ -z "$ai_oc" ] && [ "$sys_unr" -eq 0 ]; then
          printf 'Không có mục nào.\n'
        fi
      else
        if [ "$trash_unr" -eq 1 ]; then
          printf 'Có thùng rác không đọc được; danh sách có thể thiếu.\n' &&
          if [ "$os" = "Darwin" ]; then
            printf 'Nếu chỉ muốn dọn thùng rác, mở Finder và chọn Dọn sạch Thùng rác.\n'
          fi &&
          print_permission_help
        fi &&
        if [ -f "$MANIFEST" ]; then
          while IFS=$'\t' read -r -d '' sz kind grp p; do
            [ "$grp" = "$g" ] || continue
            printf '  %s  %s\n' "$(format_bytes "$sz")" "$(sanitize_display "$p")" || { ok=0; break; }
          done < "$MANIFEST"
        fi
        [ "$ok" -eq 1 ]
      fi
    fi
  } > "$fpath" 2>/dev/null
  if [ "$?" -eq 0 ] && [ "$ok" -eq 1 ]; then
    _report_chown_new "$fpath"
    REPORT_ANY_WRITTEN=1
    return 0
  fi
  rm -f -- "$fpath" 2>/dev/null || true
  _report_warn_once "không ghi được file báo cáo ($fpath); sẽ hiển thị danh sách trực tiếp trên màn hình."
  return 1
}

report_write_summary() {
  local total="${1:-0}"
  local free="${2:-0}"
  shift 2
  local fpath g gname cnt gt pretty index=0 total_groups="$#" ok=1
  [ "${REPORT_ACTIVE:-0}" = "1" ] || return 1
  [ -n "${REPORT_RUN_DIR:-}" ] || return 1
  fpath="${REPORT_RUN_DIR}/tong-ket.txt"
  if [ -L "$fpath" ]; then
    _report_warn_once "không ghi file tổng kết vì đây là liên kết ($fpath)."
    return 1
  fi
  local oc_note="" oc_info="" oc_mode="" oc_est=""
  if command -v group_ai_opencode_prompt_info >/dev/null 2>&1; then
    oc_info=$(group_ai_opencode_prompt_info 2>/dev/null) || oc_info=""
    if [ -n "$oc_info" ]; then
      IFS=$'\t' read -r oc_mode oc_est <<< "$oc_info"
      if [ -n "$oc_est" ]; then
        if [ "$oc_mode" = "compact" ]; then
          oc_note="Nén dữ liệu OpenCode: ước tính thêm ${oc_est}."
        else
          oc_note="Đoạn chat OpenCode cũ: ước tính thêm ${oc_est}."
        fi
      fi
    fi
  fi
  {
    printf 'TỔNG KẾT BÁO CÁO QUÉT\n' &&
    printf 'Thời gian: %s\n' "${REPORT_TIMESTAMP:-}" &&
    printf '\n' &&
    for g in "$@"; do
      index=$((index + 1))
      gname=$(_group_name "$g")
      if [ "$g" = "10" ]; then
        cnt="${_PREVIEW_G10_COUNT:-0}"
        printf '[%s/%s] %s: %s mục (dung lượng không tính vào tổng)\n' "$index" "$total_groups" "$gname" "$cnt" || { ok=0; break; }
      else
        if [ "$g" = "9" ] && [ -n "${_PREVIEW_G9_COUNT:-}" ]; then
          cnt="$_PREVIEW_G9_COUNT"
        else
          cnt=$(manifest_group_count "$g")
        fi
        gt=$(manifest_group_total "$g")
        pretty=$(format_bytes "$gt")
        if [ "$g" = "6" ] && command -v group_trash_unreadable >/dev/null 2>&1 && group_trash_unreadable; then
          if [ "$cnt" -eq 0 ]; then
            printf '[%s/%s] %s: không đọc được\n' "$index" "$total_groups" "$gname" || { ok=0; break; }
          else
            printf '[%s/%s] %s: %s (%s mục, có phần không đọc được)\n' "$index" "$total_groups" "$gname" "$pretty" "$cnt" || { ok=0; break; }
          fi
        elif [ "$g" = "2" ] && command -v group_system_unreadable >/dev/null 2>&1 && group_system_unreadable; then
          if [ "$cnt" -eq 0 ]; then
            printf '[%s/%s] %s: %s (%s mục, không đọc được danh sách mở gần đây)\n' "$index" "$total_groups" "$gname" "$pretty" "$cnt" || { ok=0; break; }
          else
            printf '[%s/%s] %s: %s (%s mục, có phần không đọc được)\n' "$index" "$total_groups" "$gname" "$pretty" "$cnt" || { ok=0; break; }
          fi
        elif [ "$g" = "8" ] && command -v group_large_unreadable >/dev/null 2>&1 && group_large_unreadable; then
          if [ "$cnt" -eq 0 ]; then
            printf '[%s/%s] %s: không đọc được\n' "$index" "$total_groups" "$gname" || { ok=0; break; }
          else
            printf '[%s/%s] %s: %s (%s mục, có phần không đọc được)\n' "$index" "$total_groups" "$gname" "$pretty" "$cnt" || { ok=0; break; }
          fi
        else
          printf '[%s/%s] %s: %s (%s mục)\n' "$index" "$total_groups" "$gname" "$pretty" "$cnt" || { ok=0; break; }
        fi
      fi
    done &&
    [ "$ok" -eq 1 ] &&
    printf '\n' &&
    if [ "${PREVIEW_EXTENDED:-0}" = "1" ]; then
      printf 'Dọn được ở mục 3: %s\n' "$(format_bytes "${_PREVIEW_SAFE_TOTAL:-0}")" &&
      printf 'Dọn riêng ở mục 9 và 10: %s\n' "$(format_bytes "${_PREVIEW_OPT_TOTAL:-0}")"
    fi &&
    printf 'Tổng dung lượng có thể giải phóng: %s\n' "$(format_bytes "$total")" &&
    if [ -n "$oc_note" ]; then
      printf '%s\n' "$oc_note"
    fi &&
    printf 'Ổ đĩa đang trống: %s\n' "$(format_bytes "$free")" &&
    printf 'Ước tính còn trống sau khi dọn: %s\n' "$(format_bytes $(( free + total )))"
  } > "$fpath" 2>/dev/null
  if [ "$?" -eq 0 ] && [ "$ok" -eq 1 ]; then
    _report_chown_new "$fpath"
    return 0
  fi
  rm -f -- "$fpath" 2>/dev/null || true
  _report_warn_once "không ghi được file tổng kết ($fpath)."
  return 1
}

report_write_text_file() {
  local fname="${1:-}"
  local title="${2:-}"
  local cnt="${3:-}"
  local total_label="${4:-}"
  local body_file="${5:-}"
  local fpath
  [ "${REPORT_ACTIVE:-0}" = "1" ] || return 1
  [ -n "${REPORT_RUN_DIR:-}" ] || return 1
  [ -n "$fname" ] || return 1
  fpath="${REPORT_RUN_DIR}/${fname}"
  if [ -L "$fpath" ]; then
    _report_warn_once "không ghi file báo cáo vì đây là liên kết ($fpath); sẽ hiển thị danh sách trên màn hình."
    return 1
  fi
  if {
    printf '%s\n' "$title" &&
    printf 'Thời gian: %s\n' "${REPORT_TIMESTAMP:-}" &&
    { [ -z "$cnt" ] || printf 'Số mục: %s\n' "$cnt"; } &&
    { [ -z "$total_label" ] || printf 'Tổng dung lượng: %s\n' "$total_label"; } &&
    printf '\n' &&
    if [ -n "$body_file" ] && [ -f "$body_file" ]; then
      cat "$body_file"
    fi
  } > "$fpath" 2>/dev/null; then
    _report_chown_new "$fpath"
    REPORT_ANY_WRITTEN=1
    return 0
  fi
  rm -f -- "$fpath" 2>/dev/null || true
  _report_warn_once "không ghi được file báo cáo ($fpath); sẽ hiển thị danh sách trực tiếp trên màn hình."
  return 1
}

report_result_begin() {
  local mode="${1:-}"
  REPORT_RESULT_ACTIVE=0
  REPORT_RESULT_FILE=""
  REPORT_RESULT_INCOMPLETE=0
  REPORT_RESULT_WARNED=0
  [ "${REPORT_ACTIVE:-0}" = "1" ] || return 1
  [ -n "${REPORT_RUN_DIR:-}" ] || return 1
  [ -d "$REPORT_RUN_DIR" ] && [ ! -L "$REPORT_RUN_DIR" ] || return 1
  local fpath="${REPORT_RUN_DIR}/ket-qua-xoa.txt"
  if [ -L "$fpath" ]; then
    _report_result_warn_once "không ghi file kết quả xóa vì đây là liên kết ($fpath); sẽ in trên màn hình."
    return 1
  fi
  if [ "$mode" = "append" ] && [ -f "$fpath" ]; then
    if printf '\n' >> "$fpath" 2>/dev/null; then
      REPORT_RESULT_FILE="$fpath"
      REPORT_RESULT_ACTIVE=1
      return 0
    fi
    _report_result_warn_once "không ghi được file kết quả xóa ($fpath), sẽ in trực tiếp trên màn hình."
    return 1
  fi
  if {
    printf 'KẾT QUẢ XÓA\n' &&
    printf 'Thời gian: %s\n' "${REPORT_TIMESTAMP:-}" &&
    printf '\n'
  } > "$fpath" 2>/dev/null; then
    _report_chown_new "$fpath"
    REPORT_RESULT_FILE="$fpath"
    REPORT_RESULT_ACTIVE=1
    return 0
  fi
  rm -f -- "$fpath" 2>/dev/null || true
  _report_result_warn_once "không ghi được file kết quả xóa ($fpath), sẽ in trực tiếp trên màn hình."
  return 1
}

report_result_log() {
  local line="${1:-}"
  if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ] && report_result_append "$line"; then
    return 0
  fi
  printf '%s\n' "$line"
  return 0
}

report_result_append() {
  local line="${1:-}"
  [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ] || return 1
  [ -n "${REPORT_RESULT_FILE:-}" ] || return 1
  if printf '%s\n' "$line" >> "$REPORT_RESULT_FILE" 2>/dev/null; then
    return 0
  fi
  REPORT_RESULT_ACTIVE=0
  REPORT_RESULT_INCOMPLETE=1
  _report_result_warn_once "không ghi được file kết quả xóa ($REPORT_RESULT_FILE), các dòng còn lại sẽ in trực tiếp trên màn hình."
  return 1
}

report_result_finish() {
  local freed="${1:-0}"
  report_result_finish_note "Đã giải phóng: $(format_bytes "$freed")"
  return 0
}

report_result_finish_note() {
  local note="${1:-}"
  if [ -n "${REPORT_RESULT_FILE:-}" ]; then
    if [ "${REPORT_RESULT_INCOMPLETE:-0}" = "1" ]; then
      printf 'Kết quả xóa đã lưu tại: %s (không đầy đủ)\n' "$REPORT_RESULT_FILE"
    elif [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ]; then
      if [ -n "$note" ]; then
        if printf '\n%s\n' "$note" >> "$REPORT_RESULT_FILE" 2>/dev/null; then
          printf 'Kết quả xóa đã lưu tại: %s\n' "$REPORT_RESULT_FILE"
        else
          printf 'Kết quả xóa đã lưu tại: %s (không đầy đủ)\n' "$REPORT_RESULT_FILE"
        fi
      else
        printf 'Kết quả xóa đã lưu tại: %s\n' "$REPORT_RESULT_FILE"
      fi
    fi
  fi
  REPORT_RESULT_ACTIVE=0
  REPORT_RESULT_FILE=""
  REPORT_RESULT_INCOMPLETE=0
  return 0
}

_report_is_date_name() {
  case "${1:-}" in
    [0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]) return 0 ;;
    *) return 1 ;;
  esac
}

_report_is_run_name() {
  case "${1:-}" in
    [0-9][0-9][0-9][0-9][0-9][0-9]-[0-9]*)
      local suffix="${1#*-}"
      case "$suffix" in
        ''|*[!0-9]*) return 1 ;;
        *) return 0 ;;
      esac
      ;;
    *) return 1 ;;
  esac
}

report_cleanup_menu() {
  local root date_dir dname run_dir rname entry base sz
  local run_count=0 total_bytes=0 removed_runs=0 freed_bytes=0 kept_count=0
  local has_any=0 has_known=0 entry_count=0
  root=$(report_root)
  if [ -z "$root" ] || [ -L "$root" ] || [ ! -d "$root" ]; then
    printf 'Chưa có báo cáo nào.\n'
    return 0
  fi

  for date_dir in "$root"/*; do
    [ -e "$date_dir" ] || [ -L "$date_dir" ] || continue
    dname=$(basename "$date_dir")
    _report_is_date_name "$dname" || continue
    [ -L "$date_dir" ] && continue
    [ -d "$date_dir" ] || continue
    for run_dir in "$date_dir"/*; do
      [ -e "$run_dir" ] || [ -L "$run_dir" ] || continue
      rname=$(basename "$run_dir")
      _report_is_run_name "$rname" || continue
      if [ -L "$run_dir" ]; then
        kept_count=$((kept_count + 1))
        continue
      fi
      [ -d "$run_dir" ] || continue
      has_known=0
      entry_count=0
      for entry in "$run_dir"/* "$run_dir"/.[!.]* "$run_dir"/..?*; do
        [ -e "$entry" ] || [ -L "$entry" ] || continue
        base=$(basename "$entry")
        entry_count=$((entry_count + 1))
        if [ -f "$entry" ] && [ ! -L "$entry" ] && report_is_known_file "$base"; then
          has_known=1
          sz=$(path_size_bytes "$entry" 2>/dev/null) || sz=0
          _report_is_numeric "$sz" || sz=0
          total_bytes=$((total_bytes + sz))
        fi
      done
      if [ "$has_known" -eq 1 ] || [ "$entry_count" -eq 0 ]; then
        has_any=1
        run_count=$((run_count + 1))
      fi
    done
  done

  if [ "$has_any" -eq 0 ]; then
    printf 'Chưa có báo cáo nào.\n'
    return 0
  fi

  printf 'Thư mục báo cáo: %s\n' "$root"
  printf 'Số báo cáo: %s\n' "$run_count"
  printf 'Tổng dung lượng báo cáo: %s\n' "$(format_bytes "$total_bytes")"
  if [ "$kept_count" -gt 0 ]; then
    printf 'Bỏ qua %s mục là liên kết hoặc không hợp lệ.\n' "$kept_count"
  fi
  if ! ask_confirm "Xóa $run_count báo cáo ($(format_bytes "$total_bytes"))? [y/N]: "; then
    printf 'Đã hủy xóa báo cáo.\n'
    return 0
  fi

  local run_kept=0
  for date_dir in "$root"/*; do
    [ -e "$date_dir" ] || [ -L "$date_dir" ] || continue
    dname=$(basename "$date_dir")
    _report_is_date_name "$dname" || continue
    if [ -L "$date_dir" ]; then
      printf '  [GIỮ LẠI] %s (symlink)\n' "$(sanitize_display "$date_dir")"
      continue
    fi
    [ -d "$date_dir" ] || continue
    for run_dir in "$date_dir"/*; do
      [ -e "$run_dir" ] || [ -L "$run_dir" ] || continue
      rname=$(basename "$run_dir")
      _report_is_run_name "$rname" || continue
      if [ -L "$run_dir" ]; then
        printf '  [GIỮ LẠI] %s (symlink)\n' "$(sanitize_display "$run_dir")"
        continue
      fi
      [ -d "$run_dir" ] || continue
      run_kept=0
      for entry in "$run_dir"/* "$run_dir"/.[!.]* "$run_dir"/..?*; do
        [ -e "$entry" ] || [ -L "$entry" ] || continue
        base=$(basename "$entry")
        if [ -f "$entry" ] && [ ! -L "$entry" ] && report_is_known_file "$base"; then
          sz=$(path_size_bytes "$entry" 2>/dev/null) || sz=0
          _report_is_numeric "$sz" || sz=0
          if rm -f -- "$entry" 2>/dev/null; then
            freed_bytes=$((freed_bytes + sz))
          else
            printf '  [LỖI] Không xóa được %s\n' "$(sanitize_display "$entry")"
            run_kept=1
          fi
        elif [ -f "$entry" ] && [ ! -L "$entry" ] && [ "$base" = ".DS_Store" ]; then
          rm -f -- "$entry" 2>/dev/null || run_kept=1
        else
          printf '  [GIỮ LẠI] %s\n' "$(sanitize_display "$entry")"
          run_kept=1
        fi
      done
      if [ "$run_kept" -eq 0 ]; then
        if rmdir "$run_dir" 2>/dev/null; then
          removed_runs=$((removed_runs + 1))
        else
          printf '  [GIỮ LẠI] %s (không rỗng)\n' "$(sanitize_display "$run_dir")"
        fi
      else
        printf '  [GIỮ LẠI] %s (còn file khác)\n' "$(sanitize_display "$run_dir")"
      fi
    done
    if [ -f "$date_dir/.DS_Store" ] && [ ! -L "$date_dir/.DS_Store" ]; then
      rm -f -- "$date_dir/.DS_Store" 2>/dev/null || true
    fi
    rmdir "$date_dir" 2>/dev/null || true
  done

  if ! report_is_clone; then
    if [ -f "$root/.DS_Store" ] && [ ! -L "$root/.DS_Store" ]; then
      rm -f -- "$root/.DS_Store" 2>/dev/null || true
    fi
    rmdir "$root" 2>/dev/null || true
  fi

  printf 'Đã xóa %s báo cáo, giải phóng %s.\n' "$removed_runs" "$(format_bytes "$freed_bytes")"
  return 0
}
