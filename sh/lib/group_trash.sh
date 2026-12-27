# shellcheck shell=bash
# Nhóm 6 & 7: thùng rác (Unix). Nhóm 7 chứa thư mục dự án trong thùng rác.

GROUP_TRASH_UNREADABLE=0
GROUP_TRASH_FINDER_EMPTIED=0

group_trash_unreadable() {
  [ "${GROUP_TRASH_UNREADABLE:-0}" = "1" ]
}

_gt_unescape_octal() {
  local s="${1:-}"
  printf '%s' "$s" | awk '
    {
      out = ""
      n = length($0)
      for (i = 1; i <= n; i++) {
        ch = substr($0, i, 1)
        if (ch == "\\" && i + 3 <= n) {
          oct = substr($0, i + 1, 3)
          if (oct == "040") { out = out " "; i += 3; continue }
          if (oct == "011") { out = out "\t"; i += 3; continue }
          if (oct == "012") { out = out "\n"; i += 3; continue }
          if (oct == "134") { out = out "\\"; i += 3; continue }
        }
        out = out ch
      }
      printf "%s", out
    }
  '
}

_gt_other_users() {
  local os="${1:-Linux}"
  local base cur curc h hc n
  case "$os" in
    Linux) base="/home" ;;
    Darwin) base="/Users" ;;
    *) return 0 ;;
  esac
  [ -d "$base" ] || return 0
  cur=$(canonical_dir "${HOME:-}" 2>/dev/null) || cur="${HOME:-}"
  for h in "$base"/*; do
    [ -d "$h" ] || continue
    [ -L "$h" ] && continue
    is_bad_path "$h" && continue
    n=$(basename "$h")
    case "$n" in
      .*|Public|Default|"Default User"|"All Users"|Shared) continue ;;
    esac
    is_project_dir "$h" && continue
    hc=$(canonical_dir "$h") || continue
    [ "$hc" = "$cur" ] && continue
    printf '%s\n' "$hc"
  done
  return 0
}

_gt_target_uids() {
  local os="${1:-Linux}"
  local cur_uid cur h u seen
  cur_uid=$(id -u 2>/dev/null) || cur_uid=""
  seen=""
  if [ -n "$cur_uid" ]; then
    printf '%s\n' "$cur_uid"
    seen=":$cur_uid:"
  fi
  if [ "${CLEANUP_ELEVATED:-0}" = "1" ]; then
    cur=$(canonical_dir "${HOME:-}" 2>/dev/null) || cur=""
    if [ -n "$cur" ] && ! is_bad_path "$cur"; then
      u=$(path_owner_uid "$cur" 2>/dev/null) || u=""
      case "$u" in
        ''|*[!0-9]*) ;;
        *)
          case "$seen" in
            *":$u:"*) ;;
            *)
              printf '%s\n' "$u"
              seen="${seen}${u}:"
              ;;
          esac
          ;;
      esac
    fi
    while IFS= read -r h; do
      [ -n "$h" ] || continue
      u=$(path_owner_uid "$h") || continue
      [ -n "$u" ] || continue
      case "$u" in
        *[!0-9]*) continue ;;
      esac
      case "$seen" in
        *":$u:"*) continue ;;
      esac
      printf '%s\n' "$u"
      seen="${seen}${u}:"
    done <<EOF
$(_gt_other_users "$os")
EOF
  fi
  return 0
}

_gt_roots_for_home() {
  local home="$1"
  local os="$2"
  if [ "$os" = "Linux" ]; then
    printf '%s\n' \
      "$home/.local/share/Trash/files" \
      "$home/.local/share/Trash/info" \
      "$home/.Trash"
  else
    printf '%s\n' "$home/.Trash"
  fi
}

_gt_darwin_is_local_mount() {
  local vol="${1:-}"
  [ -n "$vol" ] || return 1
  command -v mount >/dev/null 2>&1 || return 1
  mount 2>/dev/null | awk -v vol="$vol" '
    BEGIN { found = 0; bad = 0 }
    {
      line = $0
      pos = index(line, " on ")
      if (pos == 0) next
      rest = substr(line, pos + 4)
      paren = index(rest, " (")
      if (paren == 0) next
      mp = substr(rest, 1, paren - 1)
      if (mp != vol) next
      opts = substr(rest, paren + 2)
      sub(/\)$/, "", opts)
      split(opts, arr, ",")
      fstype = arr[1]
      gsub(/^ +| +$/, "", fstype)
      if (fstype ~ /^(smbfs|afpfs|nfs|nfs4|webdav|cifs|ftp|autofs|devfs|fdesc|procfs|tmpfs|osxfuse|macfuse)$/) {
        bad = 1
      } else {
        found = 1
      }
    }
    END { exit ((found && !bad) ? 0 : 1) }
  '
}

_gt_linux_mount_points() {
  [ -r /proc/self/mounts ] || return 0
  awk '
    function unesc(s,    out, i, n, ch, oct) {
      out = ""
      n = length(s)
      for (i = 1; i <= n; i++) {
        ch = substr(s, i, 1)
        if (ch == "\\" && i + 3 <= n) {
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
    {
      fstype = $3
      opts = $4
      if (fstype ~ /^(proc|sysfs|devtmpfs|devpts|tmpfs|cgroup|cgroup2|pstore|bpf|tracefs|debugfs|securityfs|configfs|fusectl|hugetlbfs|mqueue|ramfs|autofs|rpc_pipefs|nsfs|overlay|squashfs|iso9660|udf|devfs|binfmt_misc|efivarfs|selinuxfs|fuse\.portal|fuse\.gvfsd-fuse)$/) next
      if (fstype ~ /^(nfs|nfs4|cifs|smb|smbfs|smb3|sshfs|fuse\.sshfs|fuse\.rclone|glusterfs|ceph|lustre|afs|davfs|webdav|ncpfs|9p)$/) next
      if (opts ~ /(^|,)ro(,|$)/) next
      mp = unesc($2)
      if (mp == "/" || mp == "/boot" || mp == "/boot/efi" || mp == "/dev" || mp == "/proc" || mp == "/sys" || mp == "/run" || mp == "/tmp" || mp == "/var/tmp" || mp == "/home") next
      print mp
    }
  ' /proc/self/mounts 2>/dev/null
}

_gt_volume_roots() {
  local os="${1:-Linux}"
  local uid="${2:-}"
  [ -n "$uid" ] || return 0
  case "$uid" in
    *[!0-9]*) return 0 ;;
  esac
  if [ "$os" = "Darwin" ]; then
    local vol
    [ -d /Volumes ] || return 0
    for vol in /Volumes/*; do
      [ -d "$vol" ] || continue
      [ -L "$vol" ] && continue
      is_bad_path "$vol" && continue
      _gt_darwin_is_local_mount "$vol" || continue
      printf '%s\n' "$vol/.Trashes/$uid"
    done
  elif [ "$os" = "Linux" ]; then
    local mp
    while IFS= read -r mp; do
      [ -n "$mp" ] || continue
      [ -d "$mp" ] || continue
      [ -L "$mp" ] && continue
      is_bad_path "$mp" && continue
      [ -w "$mp" ] || continue
      printf '%s\n' \
        "$mp/.Trash/$uid/files" \
        "$mp/.Trash/$uid/info" \
        "$mp/.Trash-$uid/files" \
        "$mp/.Trash-$uid/info"
    done <<EOF
$(_gt_linux_mount_points)
EOF
  fi
  return 0
}

_gt_all_roots() {
  local os cur h uid raw
  os=$(uname -s)
  case "$os" in
    Linux|Darwin) ;;
    *) return 0 ;;
  esac
  raw=""
  cur=$(canonical_dir "${HOME:-}" 2>/dev/null) || cur=""
  if [ -n "$cur" ] && ! is_bad_path "$cur"; then
    raw="$(_gt_roots_for_home "$cur" "$os")"
  fi
  if [ "${CLEANUP_ELEVATED:-0}" = "1" ]; then
    while IFS= read -r h; do
      [ -n "$h" ] || continue
      raw="${raw}
$(_gt_roots_for_home "$h" "$os")"
    done <<EOF
$(_gt_other_users "$os")
EOF
  fi
  while IFS= read -r uid; do
    [ -n "$uid" ] || continue
    raw="${raw}
$(_gt_volume_roots "$os" "$uid")"
  done <<EOF
$(_gt_target_uids "$os")
EOF
  printf '%s\n' "$raw" | awk 'NF && !seen[$0]++'
  return 0
}

_gt_companion_files_item() {
  local info_path="${1:-}"
  local base parent trash_dir name
  [ -n "$info_path" ] || return 1
  base=$(basename "$info_path")
  case "$base" in
    *.trashinfo) ;;
    *) return 1 ;;
  esac
  parent=$(dirname "$info_path")
  [ "$(basename "$parent")" = "info" ] || return 1
  trash_dir=$(dirname "$parent")
  name="${base%.trashinfo}"
  [ -n "$name" ] || return 1
  printf '%s\n' "$trash_dir/files/$name"
}

_gt_companion_info_file() {
  local files_item="${1:-}"
  local name parent trash_dir
  [ -n "$files_item" ] || return 1
  name=$(basename "$files_item")
  [ -n "$name" ] || return 1
  parent=$(dirname "$files_item")
  [ "$(basename "$parent")" = "files" ] || return 1
  trash_dir=$(dirname "$parent")
  printf '%s\n' "$trash_dir/info/$name.trashinfo"
}

_gt_info_item_should_skip_scan() {
  local p="${1:-}"
  local files_item
  files_item=$(_gt_companion_files_item "$p") || return 1
  if [ -e "$files_item" ] || [ -L "$files_item" ]; then
    [ -L "$files_item" ] && return 0
    is_bad_path "$files_item" && return 0
    if [ -d "$files_item" ]; then
      is_project_dir "$files_item" && return 0
    elif [ ! -f "$files_item" ]; then
      return 0
    fi
    if [ ! -f "$PATHS" ] || ! grep -Fxq -e "$files_item" "$PATHS" 2>/dev/null; then
      return 0
    fi
  fi
  return 1
}

_gt_info_item_should_skip_clean() {
  local p="${1:-}"
  local files_item
  files_item=$(_gt_companion_files_item "$p") || return 1
  if [ -e "$files_item" ] || [ -L "$files_item" ]; then
    return 0
  fi
  # Only delete .trashinfo when its companion files/<name> no longer exists.
  return 1
}

_gt_order_roots_files_first() {
  awk '
    NF {
      if ($0 ~ /\/files$/) {
        print $0
      } else if ($0 ~ /\/info$/) {
        info[++ni] = $0
      } else {
        other[++no] = $0
      }
    }
    END {
      for (i = 1; i <= no; i++) print other[i]
      for (i = 1; i <= ni; i++) print info[i]
    }
  '
}

group_trash_scan() {
  GROUP_TRASH_UNREADABLE=0
  GROUP_TRASH_FINDER_EMPTIED=0
  local os
  os=$(uname -s)
  case "$os" in
    Linux|Darwin) ;;
    *)
      printf 'Cảnh báo: hệ điều hành %s không được hỗ trợ cho thùng rác.\n' "$os" >&2
      return 0
      ;;
  esac
  local roots root croot p kind
  roots=$(_gt_all_roots | _gt_order_roots_files_first)
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    [ -L "$root" ] && continue
    is_bad_path "$root" && continue
    path_no_symlink "$root" || continue
    if ! ls -A "$root" >/dev/null 2>&1; then
      GROUP_TRASH_UNREADABLE=1
      continue
    fi
    croot=$(safe_root_dir "$root") || continue
    [ -L "$croot" ] && continue
    is_bad_path "$croot" && continue
    path_no_symlink "$croot" || continue
    is_project_dir "$croot" && continue
    for p in "$croot"/* "$croot"/.[!.]* "$croot"/..?*; do
      [ -e "$p" ] || [ -L "$p" ] || continue
      is_bad_path "$p" && continue
      [ -L "$p" ] && continue
      path_same_fs "$croot" "$p" || continue
      if [ -d "$p" ]; then
        kind="dir"
        if is_project_dir "$p"; then
          manifest_add 7 "$kind" "$p" allow-project || true
          continue
        fi
      elif [ -f "$p" ]; then
        kind="file"
        if _gt_info_item_should_skip_scan "$p"; then
          continue
        fi
      else
        continue
      fi
      manifest_add 6 "$kind" "$p" || true
    done
  done <<EOF
$roots
EOF
  return 0
}

group_trash_clean() {
  clean_group 6 group_trash_allowed
  return 0
}

_gt_path_in_valid_root() {
  local p="${1:-}"
  local os parent roots root croot
  os=$(uname -s)
  case "$os" in
    Linux|Darwin) ;;
    *) return 1 ;;
  esac
  parent=$(dirname "$p")
  roots=$(_gt_all_roots)
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    [ -L "$root" ] && continue
    is_bad_path "$root" && continue
    path_no_symlink "$root" || continue
    croot=$(safe_root_dir "$root") || continue
    [ -L "$croot" ] && continue
    is_bad_path "$croot" && continue
    path_no_symlink "$croot" || continue
    is_project_dir "$croot" && continue
    [ "$parent" = "$croot" ] || continue
    if path_same_fs "$croot" "$p"; then
      return 0
    fi
  done <<EOF
$roots
EOF
  return 1
}

group_trash_allowed() {
  local p="${1:-}"
  [ -n "$p" ] || return 1
  case "$p" in
    /*) ;;
    *) return 1 ;;
  esac
  is_bad_path "$p" && return 1
  path_no_symlink "$p" || return 1
  [ -e "$p" ] || [ -L "$p" ] || return 1
  [ -L "$p" ] && return 1
  if [ -d "$p" ]; then
    is_project_dir "$p" && return 1
  elif [ -f "$p" ]; then
    _gt_info_item_should_skip_clean "$p" && return 1
  else
    return 1
  fi
  _gt_path_in_valid_root "$p"
}

group_trash_project_allowed() {
  local p="${1:-}"
  [ -n "$p" ] || return 1
  case "$p" in
    /*) ;;
    *) return 1 ;;
  esac
  is_bad_path "$p" && return 1
  path_no_symlink "$p" || return 1
  [ -d "$p" ] || return 1
  [ -L "$p" ] && return 1
  is_project_dir "$p" || return 1
  _gt_path_in_valid_root "$p"
}

_gt_projects_stats() {
  local sz kind grp p count=0 total=0
  if [ -f "$MANIFEST" ]; then
    while IFS=$'\t' read -r -d '' sz kind grp p; do
      [ "$grp" = "7" ] || continue
      count=$(( count + 1 ))
      case "$sz" in
        ''|*[!0-9]*) continue ;;
      esac
      total=$(( total + sz ))
    done < "$MANIFEST"
  fi
  printf '%s %s\n' "$count" "$total"
}

group_trash_projects_notice() {
  local stats count total
  stats=$(_gt_projects_stats)
  count="${stats%% *}"
  total="${stats#* }"
  case "$count" in
    ''|*[!0-9]*|0) return 0 ;;
  esac
  printf '  Có %d thư mục dự án trong thùng rác (%s). Muốn xóa, hãy vào mục 8.\n' \
    "$count" "$(format_bytes "$total")"
  return 0
}

_gt_delete_companion_info() {
  local files_item="${1:-}"
  local info_file info_dir
  info_file=$(_gt_companion_info_file "$files_item") || return 0
  [ -f "$info_file" ] || return 0
  [ -L "$info_file" ] && return 0
  is_bad_path "$info_file" && return 0
  path_no_symlink "$info_file" || return 0
  info_dir=$(dirname "$info_file")
  path_same_fs "$info_dir" "$info_file" || return 0
  safe_delete "$info_file" file || true
  return 0
}

group_trash_projects_menu() {
  local stats count total sz kind grp p pretty ans="" body_file wrote_report=0 proj_freed=0
  stats=$(_gt_projects_stats)
  count="${stats%% *}"
  total="${stats#* }"
  case "$count" in
    ''|*[!0-9]*|0) return 0 ;;
  esac
  body_file="$CLEANUP_DIR/group_trash_projects.report"
  : > "$body_file"
  printf '\nThư mục dự án trong thùng rác (%d mục, %s):\n' "$count" "$(format_bytes "$total")"
  while IFS=$'\t' read -r -d '' sz kind grp p; do
    [ "$grp" = "7" ] || continue
    pretty=$(format_bytes "$sz")
    printf '  %s  %s\n' "$pretty" "$(sanitize_display "$p")"
    printf '  %s  %s\n' "$pretty" "$(sanitize_display "$p")" >> "$body_file"
  done < "$MANIFEST"
  if [ "${REPORT_ACTIVE:-0}" = "1" ]; then
    if report_write_text_file "du-an-trong-thung-rac.txt" "THƯ MỤC DỰ ÁN TRONG THÙNG RÁC" "$count" "$(format_bytes "$total")" "$body_file"; then
      wrote_report=1
    fi
  fi
  rm -f -- "$body_file"
  if [ "$wrote_report" -eq 1 ]; then
    printf '  Chi tiết: du-an-trong-thung-rac.txt\n'
  fi
  printf '%s\n' 'CẢNH BÁO: đây là thư mục dự án (mã nguồn), xóa là mất vĩnh viễn.'
  printf '%s' 'Gõ XOA để xóa các thư mục dự án này: '
  IFS= read -r ans || ans=""
  if [ "$ans" != "XOA" ]; then
    printf '%s\n' 'Đã giữ lại các thư mục dự án trong thùng rác.'
    return 0
  fi
  CLEAN_DEL_COUNT=0
  CLEAN_SKIP_COUNT=0
  CLEAN_ERR_COUNT=0
  report_result_begin append || true
  if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ]; then
    report_result_append "Thư mục dự án trong thùng rác" || true
  fi
  while IFS=$'\t' read -r -d '' sz kind grp p; do
    [ "$grp" = "7" ] || continue
    if ! group_trash_project_allowed "$p"; then
      CLEAN_SKIP_COUNT=$((CLEAN_SKIP_COUNT + 1))
      report_result_log "  [BỎ QUA] $(sanitize_display "$p")"
      continue
    fi
    if safe_delete "$p" "$kind" allow-project; then
      case "$sz" in
        ''|*[!0-9]*) sz=0 ;;
      esac
      CLEAN_FREED=$(( ${CLEAN_FREED:-0} + sz ))
      proj_freed=$((proj_freed + sz))
      CLEAN_DEL_COUNT=$((CLEAN_DEL_COUNT + 1))
      _gt_delete_companion_info "$p"
      report_result_log "  [ĐÃ XÓA] $(sanitize_display "$p")"
    else
      CLEAN_ERR_COUNT=$((CLEAN_ERR_COUNT + 1))
      report_result_log "  [LỖI] $(sanitize_display "$p")"
    fi
  done < "$MANIFEST"
  printf '  Đã xóa %s, bỏ qua %s, lỗi %s\n' "$CLEAN_DEL_COUNT" "$CLEAN_SKIP_COUNT" "$CLEAN_ERR_COUNT"
  report_result_finish "$proj_freed"
  return 0
}

_gt_finder_osascript() {
  local script="${1:-}"
  local timeout="${2:-300}"
  case "$timeout" in
    ''|*[!0-9]*) timeout=300 ;;
  esac
  osascript -e "with timeout of ${timeout} seconds" -e "$script" -e 'end timeout' </dev/null 2>&1
}

_gt_finder_parse_info() {
  local raw="${1:-}"
  printf '%s' "$raw" | LC_ALL=C awk '
    {
      if (NR > 1) { bad = 1; exit }
      line = $0
      sub(/\r$/, "", line)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", line)
      n = split(line, a, "|")
      if (n != 3) { bad = 1; exit }
      cnt_s = a[1]
      bytes_s = a[2]
      unk_s = a[3]
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", cnt_s)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", bytes_s)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", unk_s)
      if (cnt_s !~ /^[0-9]+$/) { bad = 1; exit }
      if (unk_s !~ /^[0-9]+$/) { bad = 1; exit }
      sub(/^0+/, "", cnt_s); if (cnt_s == "") cnt_s = "0"
      sub(/^0+/, "", unk_s); if (unk_s == "") unk_s = "0"
      if (length(cnt_s) > 15 || length(unk_s) > 15) { bad = 1; exit }
      cnt = cnt_s + 0
      unk = unk_s + 0
      if (unk > cnt) { bad = 1; exit }

      if (bytes_s ~ /^[0-9]+$/) {
        sub(/^0+/, "", bytes_s); if (bytes_s == "") bytes_s = "0"
        if (length(bytes_s) > 18) { bad = 1; exit }
        bytes_out = bytes_s
      } else if (bytes_s ~ /^[0-9]+([.,][0-9]+)?[eE][+]?[0-9]+$/) {
        norm = bytes_s
        gsub(/,/, ".", norm)
        pos = index(norm, "e")
        if (pos == 0) pos = index(norm, "E")
        exp_s = substr(norm, pos + 1)
        sub(/^\+/, "", exp_s)
        sub(/^0+/, "", exp_s); if (exp_s == "") exp_s = "0"
        if (length(exp_s) > 3) { bad = 1; exit }
        exp_n = exp_s + 0
        if (exp_n < 0 || exp_n > 18) { bad = 1; exit }
        val = norm + 0
        if (val < 0) { bad = 1; exit }
        bytes_out = sprintf("%.0f", val)
        if (bytes_out !~ /^[0-9]+$/) { bad = 1; exit }
      } else {
        bad = 1; exit
      }
      print cnt_s "|" bytes_out "|" unk_s
    }
    END {
      if (NR == 0 || bad) exit 1
    }
  '
}

_gt_disk_free_bytes() {
  disk_info_refresh 2>/dev/null || true
  case "${DISK_FREE_BYTES:-}" in
    ''|*[!0-9]*) printf '0\n' ;;
    *) printf '%s\n' "$DISK_FREE_BYTES" ;;
  esac
}

_gt_wait_disk_free_after() {
  local before="${1:-0}"
  local prev="" cur="" i=0
  case "$before" in
    ''|*[!0-9]*) before=0 ;;
  esac
  prev=$(_gt_disk_free_bytes)
  while [ "$i" -lt 10 ]; do
    sleep 1
    cur=$(_gt_disk_free_bytes)
    if [ "$cur" = "$prev" ] && [ "$cur" -gt "$before" ]; then
      printf '%s\n' "$cur"
      return 0
    fi
    prev="$cur"
    i=$((i + 1))
  done
  printf '%s\n' "$prev"
  return 0
}

_gt_finder_can_offer() {
  [ "${CLEANUP_OS:-$(uname -s 2>/dev/null)}" = "Darwin" ] || return 1
  [ "${CLEANUP_ELEVATED:-0}" != "1" ] || return 1
  group_trash_unreadable || return 1
  command -v osascript >/dev/null 2>&1 || return 1
  return 0
}

group_trash_finder_menu() {
  GROUP_TRASH_FINDER_EMPTIED=0
  _gt_finder_can_offer || return 0
  local ans="" empty_out="" empty_rc=0 count_out="" count_rc=0 count_val=""
  local info_script="" info_out="" info_rc=0 info_parsed=""
  local item_count=0 trash_bytes=0 unknown_count=0 size_mode="error" trash_pretty=""
  local has_disk=0 disk_before=0 disk_after=0 disk_delta=0 size_line="" disk_line=""
  local msg="" status_line="" free=""
  local auto_msg="Không có quyền điều khiển Finder (mã lỗi -1743). Hãy vào Cài đặt hệ thống > Quyền riêng tư & Bảo mật > Tự động hóa (System Settings > Privacy & Security > Automation) để bật quyền cho ứng dụng Terminal đang dùng."

  info_script='tell application "Finder"
  set trashItems to every item of trash
  set itemCount to count of trashItems
  set totalBytes to 0
  set unknownCount to 0
  repeat with anItem in trashItems
    try
      set sz to physical size of anItem
      if sz is missing value then
        set unknownCount to unknownCount + 1
      else
        set totalBytes to totalBytes + sz
      end if
    on error
      set unknownCount to unknownCount + 1
    end try
  end repeat
  return (itemCount as string) & "|" & (totalBytes as string) & "|" & (unknownCount as string)
end tell'

  printf '\nDọn toàn bộ thùng rác bằng Finder:\n'
  printf '  Finder có thể dọn thùng rác mà không cần cấp Quyền truy cập đầy đủ vào ổ đĩa.\n'
  printf '  macOS có thể hỏi quyền cho phép điều khiển Finder.\n'
  printf '  Thao tác này xóa vĩnh viễn TOÀN BỘ thùng rác, gồm cả thư mục dự án và thùng rác\n'
  printf '  của các ổ đĩa đang kết nối; không thể chọn riêng từng mục.\n'

  info_out=$(_gt_finder_osascript "$info_script" 30 2>&1)
  info_rc=$?
  if [ "$info_rc" -eq 0 ] && info_parsed=$(_gt_finder_parse_info "$info_out"); then
    item_count="${info_parsed%%|*}"
    trash_bytes="${info_parsed#*|}"
    unknown_count="${trash_bytes#*|}"
    trash_bytes="${trash_bytes%%|*}"
    if [ "$item_count" -eq 0 ]; then
      printf '  Thùng rác đang trống.\n'
      return 0
    elif [ "$unknown_count" -eq 0 ]; then
      size_mode="full"
      trash_pretty=$(format_bytes "$trash_bytes")
      printf '  Thùng rác có %s mục, tổng %s.\n' "$item_count" "$trash_pretty"
    elif [ "$unknown_count" -lt "$item_count" ]; then
      size_mode="partial"
      trash_pretty=$(format_bytes "$trash_bytes")
      printf '  Thùng rác có %s mục, ít nhất %s (%s mục chưa tính được dung lượng).\n' \
        "$item_count" "$trash_pretty" "$unknown_count"
    else
      size_mode="none"
      printf '  Thùng rác có %s mục, chưa tính được dung lượng.\n' "$item_count"
    fi
  else
    size_mode="error"
    printf '  Chưa tính được dung lượng thùng rác.\n'
    if [ "$info_rc" -ne 0 ]; then
      case "$info_out" in
        *-1743*) printf '%s\n' "$auto_msg" ;;
      esac
    fi
  fi

  printf '%s' 'Gõ XOA để dọn toàn bộ thùng rác bằng Finder: '
  if ! IFS= read -r ans; then
    printf '\nĐã hủy dọn thùng rác bằng Finder.\n'
    return 0
  fi
  ans="${ans%$'\r'}"
  if [ "$ans" != "XOA" ]; then
    printf 'Đã hủy dọn thùng rác bằng Finder.\n'
    return 0
  fi

  if command -v disk_info_refresh >/dev/null 2>&1; then
    has_disk=1
    disk_before=$(_gt_disk_free_bytes)
  fi

  printf 'Đang nhờ Finder dọn thùng rác, việc này có thể mất vài phút...\n'
  empty_out=$(_gt_finder_osascript 'tell application "Finder" to empty trash' 2>&1)
  empty_rc=$?

  report_result_begin append || true
  if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ]; then
    report_result_append "Thùng rác (Finder)" || true
  fi

  if [ "$empty_rc" -ne 0 ]; then
    case "$empty_out" in
      *-1743*)
        msg="$auto_msg"
        status_line="  [LỖI -1743] Không có quyền điều khiển Finder."
        ;;
      *-1712*)
        msg="Finder chưa phản hồi kịp và có thể vẫn đang dọn thùng rác (mã lỗi -1712). Hãy mở Finder để kiểm tra."
        status_line="  [CHƯA XÁC NHẬN] Finder chưa phản hồi kịp (mã lỗi -1712); có thể vẫn đang dọn thùng rác."
        ;;
      *)
        msg="Không dọn được thùng rác bằng Finder."
        status_line="  [LỖI] Không dọn được thùng rác bằng Finder."
        ;;
    esac
    printf '%s\n' "$msg"
    if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ]; then
      report_result_append "$status_line" || true
      report_result_append "  $msg" || true
    fi
    report_result_finish_note "Dung lượng giải phóng bởi Finder: không đo được."
    return 0
  fi

  count_out=$(_gt_finder_osascript 'tell application "Finder" to count items of trash' 30 2>&1)
  count_rc=$?
  count_val=$(printf '%s' "$count_out" | tr -d '[:space:]')

  if [ "$count_rc" -ne 0 ]; then
    case "$count_out" in
      *-1743*)
        msg="Không có quyền điều khiển Finder để kiểm tra lại thùng rác (mã lỗi -1743). Hãy vào Cài đặt hệ thống > Quyền riêng tư & Bảo mật > Tự động hóa (System Settings > Privacy & Security > Automation) để bật quyền cho ứng dụng Terminal đang dùng."
        status_line="  [LỖI -1743] Không kiểm tra được thùng rác sau khi dọn."
        ;;
      *)
        msg="Chưa xác nhận được thùng rác đã trống sau khi gọi Finder. Hãy mở Finder để kiểm tra."
        status_line="  [CHƯA XÁC NHẬN] Không đếm được số mục còn lại trong thùng rác."
        ;;
    esac
    printf '%s\n' "$msg"
    if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ]; then
      report_result_append "$status_line" || true
      report_result_append "  $msg" || true
    fi
  else
    case "$count_val" in
      0)
        GROUP_TRASH_FINDER_EMPTIED=1
        msg="Đã dọn sạch toàn bộ thùng rác bằng Finder (còn 0 mục)."
        status_line="  [ĐÃ XÓA] Toàn bộ thùng rác đã được dọn bằng Finder (còn 0 mục)."
        printf '%s\n' "$msg"
        if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ]; then
          report_result_append "$status_line" || true
        fi
        case "$size_mode" in
          full) size_line="Đã dọn khoảng ${trash_pretty} từ thùng rác." ;;
          partial) size_line="Đã dọn ít nhất ${trash_pretty} từ thùng rác." ;;
          *) size_line="" ;;
        esac
        if [ -n "$size_line" ]; then
          printf '%s\n' "$size_line"
          if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ]; then
            report_result_append "$size_line" || true
          fi
        fi
        if [ "$has_disk" -eq 1 ]; then
          disk_after=$(_gt_wait_disk_free_after "$disk_before")
          if [ "$disk_after" -gt "$disk_before" ]; then
            disk_delta=$((disk_after - disk_before))
            disk_line="Ổ đĩa trống thêm khoảng $(format_bytes "$disk_delta") (đo trước và sau khi dọn)."
          else
            disk_line="Dung lượng trống của ổ đĩa chưa thay đổi; macOS có thể cần thêm thời gian."
          fi
          printf '%s\n' "$disk_line"
          if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ]; then
            report_result_append "$disk_line" || true
          fi
        fi
        report_result_finish_note ""
        if [ "$has_disk" -eq 1 ]; then
          free="$disk_after"
          printf 'Ổ đĩa đang trống: %s\n' "$(format_bytes "$free")"
        fi
        return 0
        ;;
      *[!0-9]*|'')
        msg="Chưa xác nhận được thùng rác đã trống sau khi gọi Finder. Hãy mở Finder để kiểm tra."
        status_line="  [CHƯA XÁC NHẬN] Kết quả đếm từ Finder không hợp lệ."
        printf '%s\n' "$msg"
        if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ]; then
          report_result_append "$status_line" || true
        fi
        ;;
      *)
        msg="Thùng rác vẫn còn ${count_val} mục (có thể đang được mở hoặc chưa đủ quyền xóa)."
        status_line="  [CHƯA SẠCH] Thùng rác vẫn còn ${count_val} mục sau khi dọn bằng Finder."
        printf '%s\n' "$msg"
        if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ]; then
          report_result_append "$status_line" || true
        fi
        ;;
    esac
  fi

  report_result_finish_note "Dung lượng giải phóng bởi Finder: không đo được (xem dung lượng trống của ổ đĩa)."
  if command -v disk_info_refresh >/dev/null 2>&1; then
    disk_info_refresh
    free="${DISK_FREE_BYTES:-0}"
    printf 'Ổ đĩa đang trống: %s\n' "$(format_bytes "$free")"
  fi
  return 0
}
