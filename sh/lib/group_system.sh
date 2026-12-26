# shellcheck shell=bash
# Nhóm 2: log hệ thống, file tạm, file mở gần nhất và cache an toàn (Unix).

_gs_excluded_tmp_name() {
  case "${1:-}" in
    systemd-private-*|snap-private-tmp|.X11-unix|.XIM-unix|.ICE-unix|.font-unix|.Test-unix|tmux-*|com.apple.*|launchd-*)
      return 0
      ;;
  esac
  return 1
}

_gs_rotated_log_name() {
  local n="${1:-}"
  case "$n" in
    *.gz|*.xz|*.bz2|*.old) return 0 ;;
  esac
  if [ "${_GS_OS:-Linux}" = "Linux" ]; then
    case "$n" in
      *.[1-9]|*.log.[0-9]*) return 0 ;;
    esac
  else
    case "$n" in
      *.[0-9]|*.log.[0-9]*) return 0 ;;
    esac
  fi
  return 1
}

_gs_add_item() {
  local p="$1"
  local kind="$2"
  local days="${3:-0}"
  [ -e "$p" ] || [ -L "$p" ] || return 0
  is_bad_path "$p" && return 0
  [ -L "$p" ] && return 0
  if [ "$kind" = "dir" ]; then
    [ -d "$p" ] || return 0
    is_project_dir "$p" && return 0
  else
    [ -f "$p" ] || return 0
  fi
  path_no_symlink "$p" || return 0
  if [ "${days:-0}" -gt 0 ]; then
    is_older_than "$p" "$days" || return 0
  fi
  local parent cparent
  parent=$(dirname "$p")
  cparent=$(canonical_dir "$parent") || return 0
  path_same_fs "$cparent" "$p" || return 0
  manifest_add "${_GS_GROUP:-2}" "$kind" "$p" || true
  return 0
}

_gs_scan_dir_children() {
  local root="$1"
  local days="${2:-0}"
  local kfilter="${3:-}"
  [ -d "$root" ] || return 0
  [ -L "$root" ] && return 0
  is_bad_path "$root" && return 0
  path_no_symlink "$root" || return 0
  is_project_dir "$root" && return 0
  local croot p kind
  croot=$(safe_root_dir "$root") || return 0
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
    if [ -n "$kfilter" ] && [ "$kind" != "$kfilter" ]; then
      continue
    fi
    _gs_add_item "$p" "$kind" "$days"
  done
  return 0
}

_gs_scan_profile_leaf() {
  local base="$1"
  local leaf="$2"
  [ -d "$base" ] || return 0
  [ -L "$base" ] && return 0
  is_bad_path "$base" && return 0
  path_no_symlink "$base" || return 0
  is_project_dir "$base" && return 0
  local cbase prof p
  cbase=$(canonical_dir "$base") || return 0
  for prof in "$cbase"/*; do
    [ -d "$prof" ] || continue
    [ -L "$prof" ] && continue
    is_bad_path "$prof" && continue
    is_project_dir "$prof" && continue
    p="$prof/$leaf"
    [ -d "$p" ] || continue
    [ -L "$p" ] && continue
    is_bad_path "$p" && continue
    is_project_dir "$p" && continue
    path_no_symlink "$p" || continue
    path_same_fs "$cbase" "$p" || continue
    manifest_add "${_GS_GROUP:-2}" dir "$p" || true
  done
  return 0
}

_gs_scan_nested_children() {
  local base="$1"
  local leaf="$2"
  local days="${3:-0}"
  local kfilter="${4:-}"
  [ -d "$base" ] || return 0
  [ -L "$base" ] && return 0
  is_bad_path "$base" && return 0
  path_no_symlink "$base" || return 0
  is_project_dir "$base" && return 0
  local cbase prod d
  cbase=$(canonical_dir "$base") || return 0
  for prod in "$cbase"/*; do
    [ -d "$prod" ] || continue
    [ -L "$prod" ] && continue
    is_bad_path "$prod" && continue
    is_project_dir "$prod" && continue
    d="$prod/$leaf"
    [ -d "$d" ] || continue
    [ -L "$d" ] && continue
    _gs_scan_dir_children "$d" "$days" "$kfilter"
  done
  return 0
}

_gs_scan_children_of_profile_dirs() {
  local base="$1"
  local days="${2:-0}"
  local kfilter="${3:-}"
  [ -d "$base" ] || return 0
  [ -L "$base" ] && return 0
  is_bad_path "$base" && return 0
  path_no_symlink "$base" || return 0
  is_project_dir "$base" && return 0
  local cbase prod
  cbase=$(canonical_dir "$base") || return 0
  for prod in "$cbase"/*; do
    [ -d "$prod" ] || continue
    [ -L "$prod" ] && continue
    is_bad_path "$prod" && continue
    is_project_dir "$prod" && continue
    _gs_scan_dir_children "$prod" "$days" "$kfilter"
  done
  return 0
}

_gs_scan_temp_root() {
  local root="$1"
  local owner_filter="${2:-0}"
  local croot p kind name uid own
  [ -d "$root" ] || return 0
  croot=$(safe_root_dir "$root") || return 0
  [ -L "$croot" ] && return 0
  is_bad_path "$croot" && return 0
  path_no_symlink "$croot" || return 0
  is_project_dir "$croot" && return 0
  uid=$(id -u)
  for p in "$croot"/* "$croot"/.[!.]* "$croot"/..?*; do
    [ -e "$p" ] || [ -L "$p" ] || continue
    is_bad_path "$p" && continue
    [ -L "$p" ] && continue
    name=$(basename "$p")
    _gs_excluded_tmp_name "$name" && continue
    if [ -d "$p" ]; then
      kind="dir"
      is_project_dir "$p" && continue
    elif [ -f "$p" ]; then
      kind="file"
    else
      continue
    fi
    if [ "$owner_filter" = "1" ]; then
      own=$(path_owner_uid "$p") || continue
      [ "$own" = "$uid" ] || continue
    fi
    is_older_than "$p" 7 || continue
    path_same_fs "$croot" "$p" || continue
    manifest_add "${_GS_GROUP:-2}" "$kind" "$p" || true
  done
  return 0
}

_gs_scan_dir_glob_files() {
  local root="$1"
  local days="${2:-0}"
  local glob="$3"
  [ -d "$root" ] || return 0
  [ -L "$root" ] && return 0
  is_bad_path "$root" && return 0
  path_no_symlink "$root" || return 0
  is_project_dir "$root" && return 0
  local croot f
  croot=$(safe_root_dir "$root") || return 0
  for f in "$croot"/$glob; do
    [ -e "$f" ] || [ -L "$f" ] || continue
    is_bad_path "$f" && continue
    [ -L "$f" ] && continue
    [ -f "$f" ] || continue
    _gs_add_item "$f" file "$days"
  done
  return 0
}

_gs_scan_rotated_logs() {
  local root="$1"
  local croot f
  [ -d "$root" ] || return 0
  croot=$(safe_root_dir "$root") || return 0
  [ -L "$croot" ] && return 0
  is_bad_path "$croot" && return 0
  path_no_symlink "$croot" || return 0
  is_project_dir "$croot" && return 0
  for f in "$croot"/*; do
    [ -f "$f" ] || continue
    [ -L "$f" ] && continue
    is_bad_path "$f" && continue
    _gs_rotated_log_name "$(basename "$f")" || continue
    is_older_than "$f" 7 || continue
    path_same_fs "$croot" "$f" || continue
    manifest_add "${_GS_GROUP:-2}" file "$f" || true
  done
  return 0
}

_gs_scan_updater_zip() {
  local base="$1"
  [ -d "$base" ] || return 0
  [ -L "$base" ] && return 0
  is_bad_path "$base" && return 0
  path_no_symlink "$base" || return 0
  is_project_dir "$base" && return 0
  local cbase dir pname f
  cbase=$(canonical_dir "$base") || return 0
  for dir in "$cbase"/*-updater; do
    [ -d "$dir" ] || continue
    [ -L "$dir" ] && continue
    is_bad_path "$dir" && continue
    is_project_dir "$dir" && continue
    pname=$(basename "$dir")
    [ "$pname" != "-updater" ] || continue
    path_no_symlink "$dir" || continue
    f="$dir/update.zip"
    [ -f "$f" ] || continue
    [ -L "$f" ] && continue
    is_bad_path "$f" && continue
    is_older_than "$f" 7 || continue
    path_no_symlink "$f" || continue
    path_same_fs "$cbase" "$f" || continue
    manifest_add "${_GS_GROUP:-2}" file "$f" || true
  done
  return 0
}

_gs_scan_user_home() {
  local home="$1"
  [ -n "$home" ] || return 0
  [ -d "$home" ] || return 0
  [ -L "$home" ] && return 0
  is_bad_path "$home" && return 0
  is_project_dir "$home" && return 0
  local os="${_GS_OS:-Linux}"
  local f app leaf
  if [ "$os" = "Linux" ]; then
    for f in "$home"/.xsession-errors*; do
      [ -f "$f" ] || continue
      [ -L "$f" ] && continue
      is_bad_path "$f" && continue
      is_older_than "$f" 7 || continue
      path_no_symlink "$f" || continue
      path_same_fs "$home" "$f" || continue
      manifest_add "${_GS_GROUP:-2}" file "$f" || true
    done
    _gs_scan_dir_glob_files "$home/.local/share/xorg" 7 '*.log'
    _gs_add_item "$home/.local/share/recently-used.xbel" file 0
    _gs_add_item "$home/.recently-used.xbel" file 0
    _gs_scan_dir_children "$home/.cache/thumbnails" 0 ""
    for leaf in "Cache" "Code Cache" "GPUCache"; do
      _gs_scan_profile_leaf "$home/.cache/google-chrome" "$leaf"
      _gs_scan_profile_leaf "$home/.cache/chromium" "$leaf"
      _gs_scan_profile_leaf "$home/.cache/BraveSoftware/Brave-Browser" "$leaf"
      _gs_scan_profile_leaf "$home/.cache/microsoft-edge" "$leaf"
    done
    _gs_scan_profile_leaf "$home/.cache/mozilla/firefox" "cache2"
    _gs_scan_updater_zip "$home/.cache"
    for app in Code Cursor; do
      if [ -d "$home/.config/$app" ] && [ ! -L "$home/.config/$app" ] && ! is_project_dir "$home/.config/$app"; then
        for leaf in "Cache" "CachedData" "CachedExtensionVSIXs" "Code Cache" "GPUCache" "DawnWebGPUCache" "DawnGraphiteCache"; do
          _gs_add_item "$home/.config/$app/$leaf" dir 0
        done
        _gs_scan_dir_children "$home/.config/$app/logs" 7 ""
      fi
    done
    _gs_scan_profile_leaf "$home/.cache/JetBrains" "caches"
    _gs_scan_nested_children "$home/.cache/JetBrains" "log" 7 ""
    _gs_scan_nested_children "$home/.local/share/JetBrains" "log" 7 ""
  else
    _gs_scan_dir_children "$home/Library/Logs" 7 ""
    _gs_scan_dir_children "$home/Library/Application Support/com.apple.sharedfilelist" 0 ""
    _gs_add_item "$home/Library/Preferences/com.apple.recentitems.plist" file 0
    _gs_scan_dir_children "$home/Library/Caches/com.apple.QuickLook.thumbnailcache" 0 ""
    for leaf in "Cache" "Code Cache" "GPUCache"; do
      _gs_scan_profile_leaf "$home/Library/Caches/Google/Chrome" "$leaf"
      _gs_scan_profile_leaf "$home/Library/Caches/Chromium" "$leaf"
      _gs_scan_profile_leaf "$home/Library/Caches/BraveSoftware/Brave-Browser" "$leaf"
      _gs_scan_profile_leaf "$home/Library/Caches/Microsoft Edge" "$leaf"
    done
    _gs_scan_profile_leaf "$home/Library/Caches/Firefox/Profiles" "cache2"
    _gs_scan_updater_zip "$home/Library/Caches"
    for app in Code Cursor; do
      if [ -d "$home/Library/Application Support/$app" ] && [ ! -L "$home/Library/Application Support/$app" ] && ! is_project_dir "$home/Library/Application Support/$app"; then
        for leaf in "Cache" "CachedData" "CachedExtensionVSIXs" "Code Cache" "GPUCache" "DawnWebGPUCache" "DawnGraphiteCache"; do
          _gs_add_item "$home/Library/Application Support/$app/$leaf" dir 0
        done
        _gs_scan_dir_children "$home/Library/Application Support/$app/logs" 7 ""
      fi
    done
    _gs_scan_profile_leaf "$home/Library/Caches/JetBrains" "caches"
    _gs_scan_children_of_profile_dirs "$home/Library/Logs/JetBrains" 7 file
  fi
  return 0
}

_gs_other_users() {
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

_gs_scan_temp_current() {
  local os="$1"
  local elevated="${CLEANUP_ELEVATED:-0}"
  local list r filt
  list="${TMPDIR:-/tmp}
/var/tmp"
  if [ "$elevated" = "1" ]; then
    if [ "$os" = "Darwin" ]; then
      list="$list
/private/tmp
/private/var/tmp"
    else
      list="$list
/tmp"
    fi
    filt="0"
  else
    filt="1"
  fi
  while IFS= read -r r; do
    [ -n "$r" ] || continue
    _gs_scan_temp_root "$r" "$filt"
  done <<EOF
$list
EOF
  return 0
}

_gs_scan_system_elevated() {
  local os="$1"
  if [ "$os" = "Linux" ]; then
    _gs_scan_rotated_logs "/var/log"
    _gs_scan_dir_children "/var/crash" 7 file
  else
    _gs_scan_rotated_logs "/Library/Logs"
    _gs_scan_rotated_logs "/private/var/log"
  fi
  return 0
}

group_system_scan() {
  local os cur h
  os=$(uname -s)
  case "$os" in
    Linux|Darwin) ;;
    *)
      printf 'Cảnh báo: hệ điều hành %s không được hỗ trợ cho log hệ thống, file tạm và cache an toàn.\n' "$os" >&2
      return 0
      ;;
  esac
  _GS_OS="$os"
  _GS_GROUP=2
  cur=$(canonical_dir "${HOME:-}" 2>/dev/null) || cur=""
  if [ -n "$cur" ] && [ -d "$cur" ] && ! is_bad_path "$cur"; then
    _gs_scan_user_home "$cur"
  fi
  _gs_scan_temp_current "$os"
  if [ "${CLEANUP_ELEVATED:-0}" = "1" ]; then
    _gs_scan_system_elevated "$os"
    _gs_other_users "$os" | while IFS= read -r h; do
      [ -n "$h" ] || continue
      _gs_scan_user_home "$h"
    done
  fi
  return 0
}

_gs_parent_is() {
  [ "$(dirname "$1")" = "$2" ]
}

_gs_age_ok() {
  local p="$1"
  local days="${2:-0}"
  if [ "$days" -le 0 ]; then
    return 0
  fi
  is_older_than "$p" "$days"
}

_gs_match_profile_leaf() {
  local p="$1"
  local base="$2"
  local leaf="$3"
  local cbase parent
  [ -d "$base" ] || return 1
  [ -L "$base" ] && return 1
  path_no_symlink "$base" || return 1
  cbase=$(canonical_dir "$base") || return 1
  [ "$(basename "$p")" = "$leaf" ] || return 1
  parent=$(dirname "$p")
  [ "$(dirname "$parent")" = "$cbase" ] || return 1
  case "$(basename "$parent")" in ''|.|..) return 1 ;; esac
  path_same_fs "$cbase" "$p" || return 1
  return 0
}

_gs_match_nested_leaf() {
  local p="$1"
  local base="$2"
  local leaf="$3"
  local cbase prod
  [ -d "$base" ] || return 1
  [ -L "$base" ] && return 1
  path_no_symlink "$base" || return 1
  cbase=$(canonical_dir "$base") || return 1
  [ "$(basename "$p")" = "$leaf" ] || return 1
  prod=$(dirname "$p")
  [ "$(dirname "$prod")" = "$cbase" ] || return 1
  case "$(basename "$prod")" in ''|.|..) return 1 ;; esac
  path_same_fs "$cbase" "$p" || return 1
  return 0
}

_gs_match_nested_children() {
  local p="$1"
  local base="$2"
  local leaf="$3"
  local cbase parent dprod
  [ -d "$base" ] || return 1
  [ -L "$base" ] && return 1
  path_no_symlink "$base" || return 1
  cbase=$(canonical_dir "$base") || return 1
  parent=$(dirname "$p")
  [ "$(basename "$parent")" = "$leaf" ] || return 1
  dprod=$(dirname "$parent")
  [ "$(dirname "$dprod")" = "$cbase" ] || return 1
  case "$(basename "$dprod")" in ''|.|..) return 1 ;; esac
  path_same_fs "$cbase" "$p" || return 1
  return 0
}

_gs_match_profile_child() {
  local p="$1"
  local base="$2"
  local cbase parent
  [ -d "$base" ] || return 1
  [ -L "$base" ] && return 1
  path_no_symlink "$base" || return 1
  cbase=$(canonical_dir "$base") || return 1
  parent=$(dirname "$p")
  [ "$(dirname "$parent")" = "$cbase" ] || return 1
  case "$(basename "$parent")" in ''|.|..) return 1 ;; esac
  path_same_fs "$cbase" "$p" || return 1
  return 0
}

_gs_match_updater_zip() {
  local p="$1"
  local base="$2"
  local cbase parent pname
  [ -d "$base" ] || return 1
  [ -L "$base" ] && return 1
  path_no_symlink "$base" || return 1
  cbase=$(canonical_dir "$base") || return 1
  [ "$(basename "$p")" = "update.zip" ] || return 1
  parent=$(dirname "$p")
  [ -d "$parent" ] || return 1
  [ -L "$parent" ] && return 1
  is_project_dir "$parent" && return 1
  [ "$(dirname "$parent")" = "$cbase" ] || return 1
  pname=$(basename "$parent")
  case "$pname" in
    -updater) return 1 ;;
    *-updater) ;;
    *) return 1 ;;
  esac
  path_same_fs "$cbase" "$p" || return 1
  return 0
}

_gs_allowed_in_home() {
  local home="$1"
  local p="$2"
  local kind="$3"
  local os="$4"
  local app leaf
  [ -d "$home" ] || return 1
  if [ "$os" = "Linux" ]; then
    if [ "$(dirname "$p")" = "$home" ]; then
      case "$(basename "$p")" in
        .xsession-errors*)
          if [ "$kind" = "file" ] && path_same_fs "$home" "$p" && _gs_age_ok "$p" 7; then
            return 0
          fi
          ;;
      esac
    fi
    if [ "$kind" = "file" ] && _gs_parent_is "$p" "$home/.local/share/xorg"; then
      case "$(basename "$p")" in
        *.log)
          if path_same_fs "$home/.local/share/xorg" "$p" && _gs_age_ok "$p" 7; then
            return 0
          fi
          ;;
      esac
    fi
    if [ "$kind" = "file" ]; then
      if [ "$p" = "$home/.local/share/recently-used.xbel" ] || [ "$p" = "$home/.recently-used.xbel" ]; then
        if path_same_fs "$home" "$p"; then
          return 0
        fi
      fi
    fi
    if _gs_parent_is "$p" "$home/.cache/thumbnails"; then
      if path_same_fs "$home/.cache/thumbnails" "$p"; then
        return 0
      fi
    fi
    for leaf in "Cache" "Code Cache" "GPUCache"; do
      _gs_match_profile_leaf "$p" "$home/.cache/google-chrome" "$leaf" && return 0
      _gs_match_profile_leaf "$p" "$home/.cache/chromium" "$leaf" && return 0
      _gs_match_profile_leaf "$p" "$home/.cache/BraveSoftware/Brave-Browser" "$leaf" && return 0
      _gs_match_profile_leaf "$p" "$home/.cache/microsoft-edge" "$leaf" && return 0
    done
    _gs_match_profile_leaf "$p" "$home/.cache/mozilla/firefox" "cache2" && return 0
    if [ "$kind" = "file" ] && _gs_match_updater_zip "$p" "$home/.cache" && _gs_age_ok "$p" 7; then
      return 0
    fi
    for app in Code Cursor; do
      [ -d "$home/.config/$app" ] && [ ! -L "$home/.config/$app" ] && ! is_project_dir "$home/.config/$app" || continue
      if [ "$kind" = "dir" ]; then
        for leaf in "Cache" "CachedData" "CachedExtensionVSIXs" "Code Cache" "GPUCache" "DawnWebGPUCache" "DawnGraphiteCache"; do
          if [ "$p" = "$home/.config/$app/$leaf" ]; then
            if path_same_fs "$(dirname "$p")" "$p"; then
              return 0
            fi
          fi
        done
      fi
      if _gs_parent_is "$p" "$home/.config/$app/logs"; then
        if path_same_fs "$home/.config/$app/logs" "$p" && _gs_age_ok "$p" 7; then
          return 0
        fi
      fi
    done
    _gs_match_nested_leaf "$p" "$home/.cache/JetBrains" "caches" && return 0
    _gs_match_nested_children "$p" "$home/.cache/JetBrains" "log" && _gs_age_ok "$p" 7 && return 0
    _gs_match_nested_children "$p" "$home/.local/share/JetBrains" "log" && _gs_age_ok "$p" 7 && return 0
    return 1
  fi
  if _gs_parent_is "$p" "$home/Library/Logs"; then
    if path_same_fs "$home/Library/Logs" "$p" && _gs_age_ok "$p" 7; then
      return 0
    fi
  fi
  if _gs_parent_is "$p" "$home/Library/Application Support/com.apple.sharedfilelist"; then
    if path_same_fs "$home/Library/Application Support/com.apple.sharedfilelist" "$p"; then
      return 0
    fi
  fi
  if [ "$kind" = "file" ] && [ "$p" = "$home/Library/Preferences/com.apple.recentitems.plist" ]; then
    if path_same_fs "$home/Library/Preferences" "$p"; then
      return 0
    fi
  fi
  if _gs_parent_is "$p" "$home/Library/Caches/com.apple.QuickLook.thumbnailcache"; then
    if path_same_fs "$home/Library/Caches/com.apple.QuickLook.thumbnailcache" "$p"; then
      return 0
    fi
  fi
  for leaf in "Cache" "Code Cache" "GPUCache"; do
    _gs_match_profile_leaf "$p" "$home/Library/Caches/Google/Chrome" "$leaf" && return 0
    _gs_match_profile_leaf "$p" "$home/Library/Caches/Chromium" "$leaf" && return 0
    _gs_match_profile_leaf "$p" "$home/Library/Caches/BraveSoftware/Brave-Browser" "$leaf" && return 0
    _gs_match_profile_leaf "$p" "$home/Library/Caches/Microsoft Edge" "$leaf" && return 0
  done
  _gs_match_profile_leaf "$p" "$home/Library/Caches/Firefox/Profiles" "cache2" && return 0
  if [ "$kind" = "file" ] && _gs_match_updater_zip "$p" "$home/Library/Caches" && _gs_age_ok "$p" 7; then
    return 0
  fi
  for app in Code Cursor; do
    [ -d "$home/Library/Application Support/$app" ] && [ ! -L "$home/Library/Application Support/$app" ] && ! is_project_dir "$home/Library/Application Support/$app" || continue
    if [ "$kind" = "dir" ]; then
      for leaf in "Cache" "CachedData" "CachedExtensionVSIXs" "Code Cache" "GPUCache" "DawnWebGPUCache" "DawnGraphiteCache"; do
        if [ "$p" = "$home/Library/Application Support/$app/$leaf" ]; then
          if path_same_fs "$(dirname "$p")" "$p"; then
            return 0
          fi
        fi
      done
    fi
    if _gs_parent_is "$p" "$home/Library/Application Support/$app/logs"; then
      if path_same_fs "$home/Library/Application Support/$app/logs" "$p" && _gs_age_ok "$p" 7; then
        return 0
      fi
    fi
  done
  _gs_match_nested_leaf "$p" "$home/Library/Caches/JetBrains" "caches" && return 0
  _gs_match_profile_child "$p" "$home/Library/Logs/JetBrains" && _gs_age_ok "$p" 7 && return 0
  return 1
}

group_system_allowed() {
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
  _GS_OS="$os"
  local elevated="${CLEANUP_ELEVATED:-0}"
  local uid own r cr parent
  uid=$(id -u)
  parent=$(dirname "$p")
  local list="${TMPDIR:-/tmp}
/var/tmp"
  if [ "$elevated" = "1" ]; then
    if [ "$os" = "Darwin" ]; then
      list="$list
/private/tmp
/private/var/tmp"
    else
      list="$list
/tmp"
    fi
  fi
  while IFS= read -r r; do
    [ -n "$r" ] || continue
    cr=$(safe_root_dir "$r") || continue
    if [ "$parent" = "$cr" ]; then
      _gs_excluded_tmp_name "$(basename "$p")" && continue
      if [ "$elevated" != "1" ]; then
        own=$(path_owner_uid "$p") || continue
        [ "$own" = "$uid" ] || continue
      fi
      if path_same_fs "$cr" "$p" && _gs_age_ok "$p" 7; then
        return 0
      fi
    fi
  done <<EOF
$list
EOF
  if [ "$elevated" = "1" ]; then
    if [ "$os" = "Linux" ]; then
      local vlog vcrash
      vlog=$(safe_root_dir /var/log 2>/dev/null) || vlog=""
      if [ -n "$vlog" ] && [ "$parent" = "$vlog" ] && [ "$kind" = "file" ]; then
        if _gs_rotated_log_name "$(basename "$p")" && path_same_fs "$vlog" "$p" && _gs_age_ok "$p" 7; then
          return 0
        fi
      fi
      vcrash=$(safe_root_dir /var/crash 2>/dev/null) || vcrash=""
      if [ -n "$vcrash" ] && [ "$parent" = "$vcrash" ] && [ "$kind" = "file" ]; then
        if path_same_fs "$vcrash" "$p" && _gs_age_ok "$p" 7; then
          return 0
        fi
      fi
    else
      for r in /Library/Logs /private/var/log; do
        cr=$(safe_root_dir "$r") || continue
        if [ "$parent" = "$cr" ] && [ "$kind" = "file" ]; then
          if _gs_rotated_log_name "$(basename "$p")" && path_same_fs "$cr" "$p" && _gs_age_ok "$p" 7; then
            return 0
          fi
        fi
      done
    fi
  fi
  local cur curc h
  cur="${HOME:-}"
  curc=$(canonical_dir "$cur" 2>/dev/null) || curc=""
  if [ -n "$curc" ] && _gs_allowed_in_home "$curc" "$p" "$kind" "$os"; then
    return 0
  fi
  if [ "$elevated" = "1" ]; then
    while IFS= read -r h; do
      [ -n "$h" ] || continue
      if _gs_allowed_in_home "$h" "$p" "$kind" "$os"; then
        return 0
      fi
    done <<EOF
$(_gs_other_users "$os")
EOF
  fi
  return 1
}

group_system_clean() {
  clean_group 2 group_system_allowed
  return 0
}

_gs_print_dir_root() {
  local d="${1:-}"
  local c
  [ -n "$d" ] || return 0
  [ -d "$d" ] || return 0
  c=$(safe_root_dir "$d") || return 0
  [ -L "$c" ] && return 0
  is_bad_path "$c" && return 0
  path_no_symlink "$c" || return 0
  is_project_dir "$c" && return 0
  printf '%s\n' "$c"
}

_gs_print_profile_leaf() {
  local base="$1"
  local leaf="$2"
  local cbase prof p
  [ -d "$base" ] || return 0
  [ -L "$base" ] && return 0
  is_bad_path "$base" && return 0
  path_no_symlink "$base" || return 0
  is_project_dir "$base" && return 0
  cbase=$(canonical_dir "$base") || return 0
  for prof in "$cbase"/*; do
    [ -d "$prof" ] || continue
    [ -L "$prof" ] && continue
    is_bad_path "$prof" && continue
    is_project_dir "$prof" && continue
    p="$prof/$leaf"
    [ -d "$p" ] || continue
    [ -L "$p" ] && continue
    is_bad_path "$p" && continue
    path_no_symlink "$p" || continue
    printf '%s\n' "$p"
  done
  return 0
}

_gs_print_nested_children_root() {
  local base="$1"
  local leaf="$2"
  local cbase prod d
  [ -d "$base" ] || return 0
  [ -L "$base" ] && return 0
  is_bad_path "$base" && return 0
  path_no_symlink "$base" || return 0
  is_project_dir "$base" && return 0
  cbase=$(canonical_dir "$base") || return 0
  for prod in "$cbase"/*; do
    [ -d "$prod" ] || continue
    [ -L "$prod" ] && continue
    is_bad_path "$prod" && continue
    is_project_dir "$prod" && continue
    d="$prod/$leaf"
    if [ -d "$d" ] && [ ! -L "$d" ]; then
      is_bad_path "$d" && continue
      path_no_symlink "$d" || continue
      printf '%s\n' "$d"
    fi
  done
  return 0
}

_gs_print_profile_dirs() {
  local base="$1"
  local cbase prod
  [ -d "$base" ] || return 0
  [ -L "$base" ] && return 0
  is_bad_path "$base" && return 0
  path_no_symlink "$base" || return 0
  is_project_dir "$base" && return 0
  cbase=$(canonical_dir "$base") || return 0
  for prod in "$cbase"/*; do
    [ -d "$prod" ] || continue
    [ -L "$prod" ] && continue
    is_bad_path "$prod" && continue
    is_project_dir "$prod" && continue
    path_no_symlink "$prod" || continue
    printf '%s\n' "$prod"
  done
  return 0
}

_gs_user_zero_roots() {
  local home="$1"
  local os="$2"
  local app leaf
  [ -d "$home" ] || return 0
  [ -L "$home" ] && return 0
  is_bad_path "$home" && return 0
  is_project_dir "$home" && return 0
  if [ "$os" = "Linux" ]; then
    _gs_print_dir_root "$home/.cache/thumbnails"
    _gs_print_dir_root "$home/.local/share/xorg"
    for leaf in "Cache" "Code Cache" "GPUCache"; do
      _gs_print_profile_leaf "$home/.cache/google-chrome" "$leaf"
      _gs_print_profile_leaf "$home/.cache/chromium" "$leaf"
      _gs_print_profile_leaf "$home/.cache/BraveSoftware/Brave-Browser" "$leaf"
      _gs_print_profile_leaf "$home/.cache/microsoft-edge" "$leaf"
    done
    _gs_print_profile_leaf "$home/.cache/mozilla/firefox" "cache2"
    for app in Code Cursor; do
      for leaf in "Cache" "CachedData" "CachedExtensionVSIXs" "Code Cache" "GPUCache" "DawnWebGPUCache" "DawnGraphiteCache" "logs"; do
        _gs_print_dir_root "$home/.config/$app/$leaf"
      done
    done
    _gs_print_profile_leaf "$home/.cache/JetBrains" "caches"
    _gs_print_nested_children_root "$home/.cache/JetBrains" "log"
    _gs_print_nested_children_root "$home/.local/share/JetBrains" "log"
  else
    _gs_print_dir_root "$home/Library/Caches/com.apple.QuickLook.thumbnailcache"
    _gs_print_dir_root "$home/Library/Logs"
    for leaf in "Cache" "Code Cache" "GPUCache"; do
      _gs_print_profile_leaf "$home/Library/Caches/Google/Chrome" "$leaf"
      _gs_print_profile_leaf "$home/Library/Caches/Chromium" "$leaf"
      _gs_print_profile_leaf "$home/Library/Caches/BraveSoftware/Brave-Browser" "$leaf"
      _gs_print_profile_leaf "$home/Library/Caches/Microsoft Edge" "$leaf"
    done
    _gs_print_profile_leaf "$home/Library/Caches/Firefox/Profiles" "cache2"
    for app in Code Cursor; do
      for leaf in "Cache" "CachedData" "CachedExtensionVSIXs" "Code Cache" "GPUCache" "DawnWebGPUCache" "DawnGraphiteCache" "logs"; do
        _gs_print_dir_root "$home/Library/Application Support/$app/$leaf"
      done
    done
    _gs_print_profile_leaf "$home/Library/Caches/JetBrains" "caches"
    _gs_print_profile_dirs "$home/Library/Logs/JetBrains"
  fi
  return 0
}

group_system_zero_roots() {
  local os r cur h
  os=$(uname -s)
  case "$os" in
    Linux|Darwin) ;;
    *) return 0 ;;
  esac
  _GS_OS="$os"
  for r in "${TMPDIR:-/tmp}" /var/tmp; do
    _gs_print_dir_root "$r"
  done
  if [ "${CLEANUP_ELEVATED:-0}" = "1" ]; then
    if [ "$os" = "Darwin" ]; then
      _gs_print_dir_root /private/tmp
      _gs_print_dir_root /private/var/tmp
    else
      _gs_print_dir_root /tmp
    fi
  fi
  cur=$(canonical_dir "${HOME:-}" 2>/dev/null) || cur=""
  if [ -n "$cur" ]; then
    _gs_user_zero_roots "$cur" "$os"
  fi
  if [ "${CLEANUP_ELEVATED:-0}" = "1" ]; then
    _gs_other_users "$os" | while IFS= read -r h; do
      [ -n "$h" ] || continue
      _gs_user_zero_roots "$h" "$os"
    done
  fi
  return 0
}
