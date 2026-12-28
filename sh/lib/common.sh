# shellcheck shell=bash
# Thư viện dùng chung cho cleanup.sh (bash 3.2-compatible).

common_init() {
  umask 077
  local base
  base="${TMPDIR:-/tmp}"
  base="${base%/}"
  [ -n "$base" ] || base="/tmp"
  CLEANUP_TMP_BASE="$base"
  CLEANUP_DIR=$(mktemp -d "$base/cleanup_disk.XXXXXX") || {
    printf 'Lỗi: không tạo được thư mục tạm dưới %s\n' "$base" >&2
    return 1
  }
  MANIFEST="$CLEANUP_DIR/manifest"
  PATHS="$CLEANUP_DIR/paths"
  : > "$MANIFEST"
  : > "$PATHS"
  MANIFEST_COUNT=0
  CLEAN_FREED=0
  if stat -c %s / >/dev/null 2>&1; then
    STAT_STYLE=gnu
  elif stat -f %z / >/dev/null 2>&1; then
    STAT_STYLE=bsd
  else
    printf 'Lỗi: không hỗ trợ lệnh stat (GNU/BSD).\n' >&2
    return 1
  fi
  return 0
}

common_cleanup() {
  [ -n "${CLEANUP_DIR:-}" ] || return 0
  local base="${CLEANUP_TMP_BASE:-}"
  [ -n "$base" ] || return 0
  case "$CLEANUP_DIR" in
    "$base"/cleanup_disk.*) ;;
    *) return 0 ;;
  esac
  [ "$CLEANUP_DIR" != "$base" ] || return 0
  [ -d "$CLEANUP_DIR" ] || return 0
  rm -rf -- "$CLEANUP_DIR"
  return 0
}

_spin_start() {
  local label="${1:-}"
  local ell='...'
  case "$label" in
    *...) ell='' ;;
  esac
  if [ -t 1 ]; then
    printf '\r\033[K\033[?7l  [|] %s%s\033[?7h' "$label" "$ell"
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
  else
    printf '  [...] %s%s\n' "$label" "$ell"
  fi
  return 0
}

_spin_stop() {
  if [ -n "${_SPIN_PID:-}" ]; then
    kill "$_SPIN_PID" 2>/dev/null || true
    wait "$_SPIN_PID" 2>/dev/null || true
    _SPIN_PID=""
  fi
  if [ "$#" -gt 0 ] && [ -n "${1:-}" ]; then
    if [ -t 1 ]; then
      printf '\r  [✓] %s\033[K\n' "$1"
    else
      printf '  [✓] %s\n' "$1"
    fi
  fi
  return 0
}

format_bytes() {
  local bytes="${1:-0}"
  case "$bytes" in
    ''|*[!0-9]*) bytes=0 ;;
  esac
  awk -v b="$bytes" 'BEGIN {
    if (b < 0) b = 0;
    split("B KB MB GB TB", u, " ");
    i = 1;
    while (b >= 1024 && i < 5) { b = b / 1024; i++ }
    printf "%.2f %s\n", b, u[i]
  }'
}

ask_confirm() {
  local prompt="${1:-}"
  local ans=""
  printf '%s' "$prompt"
  IFS= read -r ans || true
  case "$ans" in
    y|Y) return 0 ;;
    *) return 1 ;;
  esac
}

wait_enter() {
  printf '%s\n' 'Nhấn Enter để quay lại menu chính...'
  IFS= read -r _ || true
  return 0
}

_permission_app_name() {
  case "${TERM_PROGRAM:-}" in
    Apple_Terminal) printf 'Terminal' ;;
    iTerm.app) printf 'iTerm' ;;
    vscode) printf 'Visual Studio Code' ;;
    WarpTerminal) printf 'Warp' ;;
    ghostty) printf 'Ghostty' ;;
    WezTerm) printf 'WezTerm' ;;
    *) printf 'ứng dụng Terminal bạn đang dùng' ;;
  esac
}

_permission_script_cmd() {
  local p="${CLEANUP_SCRIPT_PATH:-}"
  local cmd='sudo HOME="$HOME" bash cleanup.sh'
  if [ -n "$p" ] && ! is_bad_path "$p"; then
    case "$p" in
      /*)
        case "$p" in
          *'"'*|*'$'*|*'`'*|*'\'*) ;;
          *) cmd="sudo HOME=\"\$HOME\" bash \"$p\"" ;;
        esac
        ;;
    esac
  fi
  local days="${_GAI_DAYS:-7}"
  case "$days" in
    ''|*[!0-9]*) days=7 ;;
  esac
  if [ "$days" -ne 7 ]; then
    cmd="${cmd} --ai-days ${days}"
  fi
  printf '%s' "$cmd"
}

print_sudo_help() {
  local purpose="${1:-xem đầy đủ}"
  local cmd
  cmd=$(_permission_script_cmd)
  printf 'Cách chạy với quyền cao hơn để %s:\n' "$purpose"
  printf '  1. Thoát công cụ (chọn 12), giữ nguyên cửa sổ Terminal.\n'
  printf '  2. Chạy lệnh sau rồi nhập mật khẩu máy (khi gõ, mật khẩu không hiện ra):\n'
  printf '     %s\n' "$cmd"
  printf '  3. Chọn lại mục vừa chạy.\n'
  printf '  Lưu ý: khi chạy bằng sudo, công cụ quét dữ liệu của mọi tài khoản trên máy. Hãy xem kỹ danh sách trước khi xóa.\n'
}

print_permission_help() {
  local os="${CLEANUP_OS:-$(uname -s 2>/dev/null)}"
  local app
  case "$os" in
    Darwin)
      app=$(_permission_app_name)
      printf 'Cách cấp quyền để xem đầy đủ:\n'
      printf '  1. Mở Cài đặt hệ thống > Quyền riêng tư & Bảo mật > Quyền truy cập đầy đủ vào ổ đĩa\n'
      printf '     (tiếng Anh: System Settings > Privacy & Security > Full Disk Access)\n'
      printf '  2. Bật công tắc cho %s. Nếu chưa có trong danh sách, bấm dấu + rồi chọn %s trong thư mục Ứng dụng.\n' "$app" "$app"
      printf '  3. Thoát hẳn %s (Command + Q), mở lại rồi chạy lại công cụ.\n' "$app"
      printf '  Mở nhanh trang cài đặt bằng lệnh:\n'
      printf '     open "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"\n'
      ;;
    Linux)
      if [ "${CLEANUP_ELEVATED:-0}" = "1" ] || [ "$(id -u 2>/dev/null || printf '1')" -eq 0 ]; then
        printf 'Một số thư mục được hệ điều hành bảo vệ nên không đọc được, kể cả khi có quyền cao nhất.\n'
      else
        print_sudo_help
      fi
      ;;
  esac
}

is_bad_path() {
  local p="${1:-}"
  [ -n "$p" ] || return 1
  local LC_ALL=C
  case "$p" in
    *[[:cntrl:]]*) return 0 ;;
  esac
  return 1
}

path_no_symlink() {
  local p="${1:-}"
  [ -n "$p" ] || return 1
  case "$p" in
    /*) ;;
    *) return 1 ;;
  esac
  [ "$p" = "/" ] && return 1
  case "$p" in
    */|*//*|*/./*|*/.|*/../*|*/..) return 1 ;;
  esac
  local rest="${p#/}"
  local comp cur=""
  while [ -n "$rest" ]; do
    case "$rest" in
      */*)
        comp="${rest%%/*}"
        rest="${rest#*/}"
        ;;
      *)
        comp="$rest"
        rest=""
        ;;
    esac
    if [ -z "$comp" ] || [ "$comp" = "." ] || [ "$comp" = ".." ]; then
      return 1
    fi
    cur="$cur/$comp"
    if [ -L "$cur" ]; then
      return 1
    fi
  done
  return 0
}

is_under_root() {
  local root="${1:-}"
  local path="${2:-}"
  [ -n "$root" ] && [ -n "$path" ] || return 1
  [ "$root" = "/" ] && return 1
  root="${root%/}"
  [ -n "$root" ] || return 1
  [ "$path" = "$root" ] && return 0
  case "$path" in
    "$root"/*) return 0 ;;
  esac
  return 1
}

canonical_dir() {
  local d="${1:-}"
  [ -n "$d" ] || return 1
  [ -d "$d" ] || return 1
  ( CDPATH= cd -P "$d" 2>/dev/null && pwd -P ) || return 1
}

safe_root_dir() {
  local d="${1:-}"
  local p prefix rest cur comp
  [ -n "$d" ] || return 1
  [ -d "$d" ] || return 1
  p=$(canonical_dir "$d") || return 1
  case "$d" in
    /tmp|/tmp/*) prefix="/tmp" ;;
    /var/tmp|/var/tmp/*) prefix="/var/tmp" ;;
    /var/log|/var/log/*) prefix="/var/log" ;;
    /var/folders|/var/folders/*) prefix="/var/folders" ;;
    *) prefix="" ;;
  esac
  if [ -n "$prefix" ]; then
    local cprefix
    cprefix=$(canonical_dir "$prefix") || return 1
    if [ "$d" != "$prefix" ]; then
      rest="${d#"$prefix"/}"
      cur="$prefix"
      while [ -n "$rest" ]; do
        case "$rest" in
          */*)
            comp="${rest%%/*}"
            rest="${rest#*/}"
            ;;
          *)
            comp="$rest"
            rest=""
            ;;
        esac
        [ -n "$comp" ] || continue
        case "$comp" in
          .|..) return 1 ;;
        esac
        cur="$cur/$comp"
        if [ -L "$cur" ]; then
          return 1
        fi
      done
    fi
    case "$p" in
      "$cprefix"|"$cprefix"/*) ;;
      *) return 1 ;;
    esac
  else
    if [ -L "$d" ]; then
      return 1
    fi
    path_no_symlink "$d" || return 1
  fi
  if [ -L "$p" ]; then
    return 1
  fi
  printf '%s\n' "$p"
}

_mtime_epoch() {
  case "${STAT_STYLE:-}" in
    gnu) stat -c %Y "$1" 2>/dev/null ;;
    bsd) stat -f %m "$1" 2>/dev/null ;;
    *) return 1 ;;
  esac
}

path_owner_uid() {
  local p="${1:-}"
  [ -n "$p" ] || return 1
  case "${STAT_STYLE:-}" in
    gnu) stat -c %u "$p" 2>/dev/null ;;
    bsd) stat -f %u "$p" 2>/dev/null ;;
    *) return 1 ;;
  esac
}

path_device_id() {
  local p="${1:-}"
  [ -n "$p" ] || return 1
  case "${STAT_STYLE:-}" in
    gnu) stat -c %d "$p" 2>/dev/null ;;
    bsd) stat -f %d "$p" 2>/dev/null ;;
    *) return 1 ;;
  esac
}

path_same_fs() {
  local root="${1:-}"
  local p="${2:-}"
  [ -n "$root" ] && [ -n "$p" ] || return 1
  local d1 d2
  d1=$(path_device_id "$root") || return 1
  d2=$(path_device_id "$p") || return 1
  [ -n "$d1" ] && [ -n "$d2" ] || return 1
  [ "$d1" = "$d2" ]
}

_mount_table_match() {
  local target="${1:-}"
  local mode="${2:-tree}"
  [ -n "$target" ] || return 2
  if [ -r /proc/self/mountinfo ]; then
    awk -v target="$target" -v mode="$mode" '
      function unesc(s,    out, i, ch, oct) {
        out = ""
        for (i = 1; i <= length(s); i++) {
          ch = substr(s, i, 1)
          if (ch == "\\" && i + 3 <= length(s)) {
            oct = substr(s, i + 1, 3)
            if (oct == "040") { out = out " "; i += 3; continue }
            if (oct == "011") { out = out "\t"; i += 3; continue }
            if (oct == "012") { out = out "\n"; i += 3; continue }
            if (oct == "134") { out = out "\\"; i += 3; continue }
          }
          out = out ch
        }
        return out
      }
      BEGIN { found = 0 }
      {
        mp = unesc($5)
        if (mode == "exact") {
          if (mp == target) { found = 1; exit 0 }
        } else {
          if (mp == target || target == "/" || index(mp, target "/") == 1) { found = 1; exit 0 }
        }
      }
      END { exit (found ? 0 : 1) }
    ' /proc/self/mountinfo 2>/dev/null
    return $?
  fi
  if [ "${CLEANUP_OS:-$(uname -s 2>/dev/null)}" = "Darwin" ] && command -v mount >/dev/null 2>&1; then
    mount 2>/dev/null | awk -v target="$target" -v mode="$mode" '
      BEGIN { found = 0 }
      {
        line = $0
        sub(/^.* on /, "", line)
        sub(/ \([^()]*\)$/, "", line)
        if (mode == "exact") {
          if (line == target) { found = 1; exit 0 }
        } else {
          if (line == target || target == "/" || index(line, target "/") == 1) { found = 1; exit 0 }
        }
      }
      END { exit (found ? 0 : 1) }
    ' 2>/dev/null
    return $?
  fi
  return 1
}

is_mount_point() {
  local p="${1:-}"
  [ -n "$p" ] || return 1
  [ -d "$p" ] || return 1
  [ -L "$p" ] && return 1
  local croot
  croot=$(canonical_dir "$p") || return 1
  _mount_table_match "$croot" exact && return 0
  local parent
  parent=$(dirname "$p") || return 1
  local d1 d2
  d1=$(path_device_id "$p") || return 1
  d2=$(path_device_id "$parent") || return 1
  [ -n "$d1" ] && [ -n "$d2" ] || return 1
  [ "$d1" != "$d2" ]
}

_tree_has_mount_point() {
  local root="${1:-}"
  local croot root_dev parent_dev d d_dev rc
  [ -n "$root" ] || return 1
  [ -d "$root" ] || return 1
  [ -L "$root" ] && return 0
  croot=$(canonical_dir "$root") || return 0
  _mount_table_match "$croot" tree
  rc=$?
  if [ "$rc" -eq 0 ] || [ "$rc" -gt 1 ]; then
    return 0
  fi
  root_dev=$(path_device_id "$root") || return 0
  [ -n "$root_dev" ] || return 0
  parent_dev=$(path_device_id "$(dirname "$root")") || return 0
  [ -n "$parent_dev" ] || return 0
  [ "$root_dev" != "$parent_dev" ] && return 0
  while IFS= read -r -d '' d; do
    [ -n "$d" ] || continue
    d_dev=$(path_device_id "$d") || return 0
    [ -n "$d_dev" ] || return 0
    if [ "$d_dev" != "$root_dev" ]; then
      return 0
    fi
  done < <(find "$root" -xdev -type d -print0 2>/dev/null)
  return 1
}

_is_older_than_seconds() {
  local p="${1:-}"
  local seconds="${2:-0}"
  [ -n "$p" ] || return 1
  [ -e "$p" ] || [ -L "$p" ] || return 1
  case "$seconds" in
    ''|*[!0-9]*) return 1 ;;
  esac
  local m now cutoff
  m=$(_mtime_epoch "$p") || return 1
  case "$m" in
    ''|*[!0-9]*) return 1 ;;
  esac
  now=$(date +%s) || return 1
  cutoff=$(( now - seconds ))
  [ "$m" -lt "$cutoff" ]
}

is_older_than() {
  local days="${2:-0}"
  case "$days" in
    ''|*[!0-9]*) return 1 ;;
  esac
  _is_older_than_seconds "${1:-}" "$(( days * 86400 ))"
}

is_older_than_hours() {
  local hours="${2:-0}"
  case "$hours" in
    ''|*[!0-9]*) return 1 ;;
  esac
  _is_older_than_seconds "${1:-}" "$(( hours * 3600 ))"
}

path_size_bytes() {
  local p="${1:-}"
  [ -n "$p" ] || return 1
  [ -L "$p" ] && return 1
  if [ -f "$p" ]; then
    case "${STAT_STYLE:-}" in
      gnu) stat -c %s "$p" 2>/dev/null ;;
      bsd) stat -f %z "$p" 2>/dev/null ;;
      *) return 1 ;;
    esac
  elif [ -d "$p" ]; then
    du -xsk "$p" 2>/dev/null | awk '{ print $1 * 1024 }'
  else
    return 1
  fi
}

path_alloc_bytes() {
  local p="${1:-}"
  [ -n "$p" ] || return 1
  [ -L "$p" ] && return 1
  if [ -d "$p" ]; then
    path_size_bytes "$p"
  elif [ -f "$p" ]; then
    local blocks block_size output
    case "${STAT_STYLE:-}" in
      gnu)
        output=$(stat -c '%b %B' "$p" 2>/dev/null) || return 1
        set -- $output
        [ "$#" -eq 2 ] || return 1
        blocks="$1"
        block_size="$2"
        case "$blocks$block_size" in
          ''|*[!0-9]*) return 1 ;;
        esac
        printf '%s\n' "$(( blocks * block_size ))"
        ;;
      bsd)
        blocks=$(stat -f %b "$p" 2>/dev/null) || return 1
        case "$blocks" in
          ''|*[!0-9]*) return 1 ;;
        esac
        printf '%s\n' "$(( blocks * 512 ))"
        ;;
      *) return 1 ;;
    esac
  else
    return 1
  fi
}

is_project_dir() {
  local d="${1:-}"
  [ -n "$d" ] || return 1
  [ -d "$d" ] || return 1
  local m f
  for m in .git .svn .hg package.json pyproject.toml Cargo.toml go.mod pom.xml build.gradle build.gradle.kts composer.json; do
    f="$d/$m"
    if [ -e "$f" ] || [ -L "$f" ]; then
      return 0
    fi
  done
  return 1
}

manifest_add() {
  local group="${1:-}"
  local kind="${2:-}"
  local p="${3:-}"
  local mode="${4:-}"
  [ -n "$group" ] || return 1
  [ "$kind" = "file" ] || [ "$kind" = "dir" ] || return 1
  [ -n "$p" ] || return 1
  case "$p" in
    /*) ;;
    *) return 1 ;;
  esac
  is_bad_path "$p" && return 1
  path_no_symlink "$p" || return 1
  if [ "$kind" = "file" ]; then
    [ -f "$p" ] || return 1
  else
    [ -d "$p" ] || return 1
    if [ "$mode" != "allow-project" ] && is_project_dir "$p"; then
      return 1
    fi
  fi
  [ -f "$MANIFEST" ] || return 1
  [ -f "$PATHS" ] || return 1
  if grep -Fxq -e "$p" "$PATHS" 2>/dev/null; then
    return 1
  fi
  if [ "$kind" = "dir" ]; then
    _tree_has_mount_point "$p" && return 1
  fi
  local sz
  sz=$(path_alloc_bytes "$p") || return 1
  case "$sz" in
    ''|*[!0-9]*) return 1 ;;
  esac
  printf '%s\t%s\t%s\t%s\0' "$sz" "$kind" "$group" "$p" >> "$MANIFEST" || return 1
  printf '%s\n' "$p" >> "$PATHS" || return 1
  MANIFEST_COUNT=$(( ${MANIFEST_COUNT:-0} + 1 ))
  return 0
}

manifest_total() {
  local sz kind grp p total=0
  if [ -f "$MANIFEST" ]; then
    while IFS=$'\t' read -r -d '' sz kind grp p; do
      [ "$grp" = "7" ] && continue
      case "$sz" in
        ''|*[!0-9]*) continue ;;
      esac
      total=$(( total + sz ))
    done < "$MANIFEST"
  fi
  printf '%s\n' "$total"
}

manifest_count() {
  local sz kind grp p count=0
  if [ -f "$MANIFEST" ]; then
    while IFS=$'\t' read -r -d '' sz kind grp p; do
      [ "$grp" = "7" ] && continue
      count=$(( count + 1 ))
    done < "$MANIFEST"
  fi
  printf '%s\n' "$count"
}

manifest_group_total() {
  local group="${1:-}"
  local sz kind grp p total=0
  if [ -f "$MANIFEST" ]; then
    while IFS=$'\t' read -r -d '' sz kind grp p; do
      [ "$grp" = "$group" ] || continue
      case "$sz" in
        ''|*[!0-9]*) continue ;;
      esac
      total=$(( total + sz ))
    done < "$MANIFEST"
  fi
  printf '%s\n' "$total"
}

sanitize_display() {
  printf '%s' "${1:-}" | LC_ALL=C tr -d '\000-\037\177'
}

manifest_print_group() {
  local group="${1:-}"
  local sz kind grp p pretty
  if [ -f "$MANIFEST" ]; then
    while IFS=$'\t' read -r -d '' sz kind grp p; do
      [ "$grp" = "$group" ] || continue
      pretty=$(format_bytes "$sz")
      printf '  %s  %s\n' "$pretty" "$(sanitize_display "$p")"
    done < "$MANIFEST"
  fi
}

_dir_is_empty_safe() {
  local d="${1:-}"
  local e
  [ -d "$d" ] || return 1
  [ -L "$d" ] && return 1
  ls -A "$d" >/dev/null 2>&1 || return 1
  for e in "$d"/* "$d"/.[!.]* "$d"/..?*; do
    if [ -e "$e" ] || [ -L "$e" ]; then
      return 1
    fi
  done
  return 0
}

safe_delete() {
  local p="${1:-}"
  local kind="${2:-}"
  local mode="${3:-}"
  [ -n "$p" ] || return 1
  case "$kind" in
    file|dir) ;;
    *) return 1 ;;
  esac
  is_bad_path "$p" && return 1
  path_no_symlink "$p" || return 1
  [ -L "$p" ] && return 1
  if [ "$kind" = "file" ]; then
    [ -f "$p" ] || return 1
    rm -f -- "$p" 2>/dev/null || return 1
    if [ -e "$p" ] || [ -L "$p" ]; then
      return 1
    fi
  else
    [ -d "$p" ] || return 1
    _tree_has_mount_point "$p" && return 1
    if [ "$mode" != "allow-project" ] && is_project_dir "$p"; then
      return 1
    fi
    if [ "$mode" = "nonrecursive" ]; then
      _dir_is_empty_safe "$p" || return 1
      rmdir "$p" 2>/dev/null || return 1
    else
      rm -rf -- "$p" 2>/dev/null || return 1
    fi
    if [ -e "$p" ] || [ -L "$p" ]; then
      return 1
    fi
  fi
  return 0
}

group_selection_validate() {
  local input="${1:-}"
  local count="${2:-0}"
  local ids_file="${3:-}"
  local rest="$input"
  local token normalized index added=0
  case "$count" in ''|*[!0-9]*) return 1 ;; esac
  [ -n "$ids_file" ] || return 1
  : > "$ids_file" || return 1
  while [ -n "$rest" ]; do
    while [ "${rest# }" != "$rest" ]; do rest="${rest# }"; done
    [ -n "$rest" ] || break
    case "$rest" in
      *' '*)
        token="${rest%% *}"
        rest="${rest#* }"
        ;;
      *)
        token="$rest"
        rest=""
        ;;
    esac
    case "$token" in ''|*[!0-9]*) return 1 ;; esac
    normalized="$token"
    while [ "${normalized#0}" != "$normalized" ]; do normalized="${normalized#0}"; done
    [ -n "$normalized" ] || normalized=0
    [ "${#normalized}" -le "${#count}" ] || return 1
    index=$((10#$normalized))
    [ "$index" -ge 1 ] && [ "$index" -le "$count" ] || return 1
    if ! grep -Fxq "$index" "$ids_file"; then
      printf '%s\n' "$index" >> "$ids_file" || return 1
      added=$((added + 1))
    fi
  done
  [ "$added" -gt 0 ]
}

_clean_group_kind() {
  local group="${1:-}"
  local allowed_fn="${2:-}"
  local kind_filter="${3:-}"
  local mode="${4:-}"
  local blocked_fn="${5:-}"
  local sz kind grp p line
  [ -f "$MANIFEST" ] || return 0
  while IFS=$'\t' read -r -d '' sz kind grp p; do
    [ "$grp" = "$group" ] || continue
    if [ -n "$kind_filter" ] && [ "$kind" != "$kind_filter" ]; then
      continue
    fi
    if ! "$allowed_fn" "$p"; then
      if [ -n "$blocked_fn" ] && "$blocked_fn" "$p"; then
        line="  [BỎ QUA - ĐANG CHẠY] $(sanitize_display "$p")"
      else
        line="  [BỎ QUA] $(sanitize_display "$p")"
      fi
      CLEAN_SKIP_COUNT=$(( ${CLEAN_SKIP_COUNT:-0} + 1 ))
      if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ] && report_result_append "$line"; then
        :
      else
        printf '%s\n' "$line"
      fi
      continue
    fi
    if safe_delete "$p" "$kind" "$mode"; then
      case "$sz" in
        ''|*[!0-9]*) sz=0 ;;
      esac
      CLEAN_FREED=$(( ${CLEAN_FREED:-0} + sz ))
      CLEAN_DEL_COUNT=$(( ${CLEAN_DEL_COUNT:-0} + 1 ))
      line="  [ĐÃ XÓA] $(sanitize_display "$p")"
      if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ] && report_result_append "$line"; then
        :
      else
        printf '%s\n' "$line"
      fi
    else
      CLEAN_ERR_COUNT=$(( ${CLEAN_ERR_COUNT:-0} + 1 ))
      line="  [LỖI] $(sanitize_display "$p")"
      if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ] && report_result_append "$line"; then
        :
      else
        printf '%s\n' "$line"
      fi
    fi
  done < "$MANIFEST"
  return 0
}

clean_group() {
  _clean_group_kind "${1:-}" "${2:-}" "" ""
  return 0
}
