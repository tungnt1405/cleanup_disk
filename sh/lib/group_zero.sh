# shellcheck shell=bash
# Nhóm 4: file 0KB và thư mục rỗng cũ hơn 24 giờ (Unix).

_gz_collect_roots() {
  local fn
  for fn in group_system_zero_roots group_ai_zero_roots group_packages_zero_roots; do
    if command -v "$fn" >/dev/null 2>&1; then
      "$fn" 2>/dev/null
    fi
  done
}

_gz_root_owner_check() {
  local croot="$1"
  local p="$2"
  [ -n "$p" ] || return 1
  if [ "${CLEANUP_ELEVATED:-0}" = "1" ]; then
    return 0
  fi
  local uid own
  uid=$(id -u) || return 1
  own=$(path_owner_uid "$p") || return 1
  [ -n "$own" ] || return 1
  [ "$own" = "$uid" ]
}

_gz_pkg_name_allowed() {
  local croot="$1"
  local name="$2"
  local apt=0
  if command -v _gp_is_apt_root >/dev/null 2>&1 && _gp_is_apt_root "$croot"; then
    apt=1
  fi
  case "$name" in
    lock|*.lock|*.lck|_locks) return 1 ;;
  esac
  if [ "$apt" = "1" ]; then
    case "$name" in
      partial) return 1 ;;
      *.deb) return 0 ;;
      *) return 1 ;;
    esac
  fi
  return 0
}

_gz_dir_empty() {
  local d="$1"
  local e
  ls -A "$d" >/dev/null 2>&1 || return 1
  for e in "$d"/* "$d"/.[!.]* "$d"/..?*; do
    if [ -e "$e" ] || [ -L "$e" ]; then
      return 1
    fi
  done
  return 0
}

_gz_scan_pass() {
  local roots="$1"
  local pass="$2"
  local root croot p name kind sz
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    croot=$(safe_root_dir "$root") || continue
    [ -L "$croot" ] && continue
    is_bad_path "$croot" && continue
    path_no_symlink "$croot" || continue
    is_project_dir "$croot" && continue
    for p in "$croot"/* "$croot"/.[!.]* "$croot"/..?*; do
      [ -e "$p" ] || [ -L "$p" ] || continue
      is_bad_path "$p" && continue
      [ -L "$p" ] && continue
      name=$(basename "$p")
      case "$name" in
        .*) continue ;;
      esac
      if [ "$pass" = "file" ]; then
        [ -f "$p" ] || continue
        kind="file"
        _gz_root_owner_check "$croot" "$p" || continue
        if ! _gz_pkg_name_allowed "$croot" "$name"; then
          continue
        fi
        sz=$(path_size_bytes "$p") || continue
        [ "$sz" = "0" ] || continue
      else
        [ -d "$p" ] || continue
        is_project_dir "$p" && continue
        kind="dir"
        _gz_root_owner_check "$croot" "$p" || continue
        if ! _gz_pkg_name_allowed "$croot" "$name"; then
          continue
        fi
        _gz_dir_empty "$p" || continue
      fi
      is_older_than_hours "$p" 24 || continue
      path_no_symlink "$p" || continue
      path_same_fs "$croot" "$p" || continue
      manifest_add 4 "$kind" "$p" || true
    done
  done <<EOF
$roots
EOF
  return 0
}

group_zero_scan() {
  local os
  os=$(uname -s)
  case "$os" in
    Linux|Darwin) ;;
    *) return 0 ;;
  esac
  local roots
  roots=$(_gz_collect_roots)
  _gz_scan_pass "$roots" file
  _gz_scan_pass "$roots" dir
  return 0
}

group_zero_allowed() {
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
  local kind sz
  if [ -d "$p" ]; then
    kind="dir"
    is_project_dir "$p" && return 1
    _gz_dir_empty "$p" || return 1
  elif [ -f "$p" ]; then
    kind="file"
    sz=$(path_size_bytes "$p") || return 1
    [ "$sz" = "0" ] || return 1
  else
    return 1
  fi
  is_older_than_hours "$p" 24 || return 1
  local parent name roots root croot
  parent=$(dirname "$p")
  name=$(basename "$p")
  case "$name" in
    .*) return 1 ;;
  esac
  roots=$(_gz_collect_roots)
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    croot=$(safe_root_dir "$root") || continue
    [ -L "$croot" ] && continue
    is_bad_path "$croot" && continue
    path_no_symlink "$croot" || continue
    is_project_dir "$croot" && continue
    [ "$parent" = "$croot" ] || continue
    _gz_root_owner_check "$croot" "$p" || continue
    if ! _gz_pkg_name_allowed "$croot" "$name"; then
      continue
    fi
    if path_same_fs "$croot" "$p"; then
      return 0
    fi
  done <<EOF
$roots
EOF
  return 1
}

group_zero_clean() {
  _clean_group_kind 4 group_zero_allowed file ""
  _clean_group_kind 4 group_zero_allowed dir nonrecursive
  return 0
}
