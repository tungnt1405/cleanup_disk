# shellcheck shell=bash
# Nhóm 6: thùng rác (Unix).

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

_gt_all_roots() {
  local os cur h
  os=$(uname -s)
  case "$os" in
    Linux|Darwin) ;;
    *) return 0 ;;
  esac
  cur=$(canonical_dir "${HOME:-}" 2>/dev/null) || cur=""
  if [ -n "$cur" ] && ! is_bad_path "$cur"; then
    _gt_roots_for_home "$cur" "$os"
  fi
  if [ "${CLEANUP_ELEVATED:-0}" = "1" ]; then
    _gt_other_users "$os" | while IFS= read -r h; do
      [ -n "$h" ] || continue
      _gt_roots_for_home "$h" "$os"
    done
  fi
  return 0
}

group_trash_scan() {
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
  roots=$(_gt_all_roots)
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    [ -L "$root" ] && continue
    is_bad_path "$root" && continue
    path_no_symlink "$root" || continue
    if ! ls -A "$root" >/dev/null 2>&1; then
      printf 'Cảnh báo: không đọc được thùng rác %s; trên macOS hãy cấp Full Disk Access cho Terminal.\n' "$(sanitize_display "$root")" >&2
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
      if [ -d "$p" ]; then
        kind="dir"
        is_project_dir "$p" && continue
      elif [ -f "$p" ]; then
        kind="file"
      else
        continue
      fi
      path_same_fs "$croot" "$p" || continue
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
  local kind
  if [ -d "$p" ]; then
    kind="dir"
    is_project_dir "$p" && return 1
  elif [ -f "$p" ]; then
    kind="file"
  else
    return 1
  fi
  local os
  os=$(uname -s)
  case "$os" in
    Linux|Darwin) ;;
    *) return 1 ;;
  esac
  local parent roots root croot
  parent=$(dirname "$p")
  roots=$(_gt_all_roots)
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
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
