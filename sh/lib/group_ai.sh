# shellcheck shell=bash
# Nhóm 3: cache/log/tmp của các ứng dụng AI và session AI cũ (Unix).

_gai_lower() {
  printf '%s' "${1:-}" | LC_ALL=C tr '[:upper:]' '[:lower:]'
}

_gai_app_from_root() {
  local n
  n=$(basename "${1:-}")
  n="${n#.}"
  _gai_lower "$n"
}

_gai_other_users() {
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

_gai_home_roots() {
  local home="$1"
  local is_current="$2"
  local os="$3"
  local app
  for app in claude antigravity antigravity-ide "antigravity ide" copilot opencode hermes codex; do
    if [ "$os" = "Linux" ]; then
      printf '%s\n' "$home/.$app"
      printf '%s\n' "$home/.cache/$app"
      printf '%s\n' "$home/.local/share/$app"
      if [ "$is_current" = "1" ]; then
        case "${XDG_CACHE_HOME:-}" in
          /*) printf '%s\n' "${XDG_CACHE_HOME%/}/$app" ;;
        esac
        case "${XDG_DATA_HOME:-}" in
          /*) printf '%s\n' "${XDG_DATA_HOME%/}/$app" ;;
        esac
      fi
    else
      printf '%s\n' "$home/.$app"
      printf '%s\n' "$home/Library/Caches/$app"
      printf '%s\n' "$home/Library/Application Support/$app"
    fi
  done
}

_gai_dir_name_ok() {
  local app="${1:-}"
  local low="${2:-}"
  case "$low" in
    tmp|temp)
      [ "$app" = "codex" ] && return 1
      return 0
      ;;
    cache|caches|log|logs|debug|"code cache"|gpucache|cacheddata|cachedextensionvsixs|dawnwebgpucache|dawngraphitecache)
      return 0
      ;;
  esac
  return 1
}

_gai_session_name_ok() {
  case "${1:-}" in
    sessions|session-state|history|chats|conversations) return 0 ;;
  esac
  return 1
}

_gai_scan_jsonl_dir() {
  local croot="$1"
  local projdir="$2"
  local pd f name
  [ -d "$projdir" ] || return 0
  [ -L "$projdir" ] && return 0
  is_bad_path "$projdir" && return 0
  path_no_symlink "$projdir" || return 0
  is_project_dir "$projdir" && return 0
  path_same_fs "$croot" "$projdir" || return 0
  for pd in "$projdir"/*; do
    [ -d "$pd" ] || continue
    [ -L "$pd" ] && continue
    is_bad_path "$pd" && continue
    is_project_dir "$pd" && continue
    path_no_symlink "$pd" || continue
    path_same_fs "$croot" "$pd" || continue
    for f in "$pd"/*.jsonl; do
      [ -f "$f" ] || continue
      [ -L "$f" ] && continue
      is_bad_path "$f" && continue
      name=$(basename "$f")
      case "$name" in
        *.db|*.sqlite|*.sqlite3) continue ;;
      esac
      is_older_than "$f" 30 || continue
      path_no_symlink "$f" || continue
      path_same_fs "$croot" "$f" || continue
      manifest_add 3 file "$f" || true
    done
  done
  return 0
}

_gai_scan_todos_dir() {
  local croot="$1"
  local todos="$2"
  local f
  [ -d "$todos" ] || return 0
  [ -L "$todos" ] && return 0
  is_bad_path "$todos" && return 0
  path_no_symlink "$todos" || return 0
  is_project_dir "$todos" && return 0
  path_same_fs "$croot" "$todos" || return 0
  for f in "$todos"/*.json; do
    [ -f "$f" ] || continue
    [ -L "$f" ] && continue
    is_bad_path "$f" && continue
    is_older_than "$f" 30 || continue
    path_no_symlink "$f" || continue
    path_same_fs "$croot" "$f" || continue
    manifest_add 3 file "$f" || true
  done
  return 0
}

_gai_scan_session_dir() {
  local croot="$1"
  local sdir="$2"
  local f low
  [ -d "$sdir" ] || return 0
  [ -L "$sdir" ] && return 0
  is_bad_path "$sdir" && return 0
  path_no_symlink "$sdir" || return 0
  is_project_dir "$sdir" && return 0
  path_same_fs "$croot" "$sdir" || return 0
  for f in "$sdir"/* "$sdir"/.[!.]* "$sdir"/..?*; do
    [ -f "$f" ] || continue
    [ -L "$f" ] && continue
    is_bad_path "$f" && continue
    low=$(_gai_lower "$(basename "$f")")
    case "$low" in
      *.db|*.sqlite|*.sqlite3) continue ;;
    esac
    is_older_than "$f" 30 || continue
    path_no_symlink "$f" || continue
    path_same_fs "$croot" "$f" || continue
    manifest_add 3 file "$f" || true
  done
  return 0
}

_gai_scan_root() {
  local app="$1"
  local root="$2"
  local croot p name low d lowd sdir
  [ -d "$root" ] || return 0
  croot=$(safe_root_dir "$root") || return 0
  [ -L "$croot" ] && return 0
  is_bad_path "$croot" && return 0
  path_no_symlink "$croot" || return 0
  is_project_dir "$croot" && return 0

  for p in "$croot"/* "$croot"/.[!.]* "$croot"/..?*; do
    [ -e "$p" ] || [ -L "$p" ] || continue
    is_bad_path "$p" && continue
    [ -L "$p" ] && continue
    name=$(basename "$p")
    low=$(_gai_lower "$name")
    if [ -d "$p" ]; then
      if _gai_dir_name_ok "$app" "$low"; then
        is_project_dir "$p" && continue
        path_no_symlink "$p" || continue
        path_same_fs "$croot" "$p" || continue
        manifest_add 3 dir "$p" || true
      fi
    elif [ -f "$p" ]; then
      case "$name" in
        *.log|*.log.*)
          path_no_symlink "$p" || continue
          path_same_fs "$croot" "$p" || continue
          manifest_add 3 file "$p" || true
          ;;
      esac
    fi
  done

  if [ "$app" = "claude" ]; then
    _gai_scan_jsonl_dir "$croot" "$croot/projects"
    _gai_scan_todos_dir "$croot" "$croot/todos"
  else
    for sdir in sessions session-state history chats conversations; do
      for d in "$croot"/*; do
        [ -d "$d" ] || continue
        [ -L "$d" ] && continue
        is_bad_path "$d" && continue
        lowd=$(_gai_lower "$(basename "$d")")
        if [ "$lowd" = "$sdir" ]; then
          _gai_scan_session_dir "$croot" "$d"
        fi
      done
    done
  fi
  return 0
}

_gai_scan_home() {
  local home="$1"
  local is_current="$2"
  local os="$3"
  local root
  _gai_home_roots "$home" "$is_current" "$os" | while IFS= read -r root; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    _gai_scan_root "$(_gai_app_from_root "$root")" "$root"
  done
  return 0
}

group_ai_scan() {
  local os cur h
  os=$(uname -s)
  case "$os" in
    Linux|Darwin) ;;
    *)
      printf 'Cảnh báo: hệ điều hành %s không được hỗ trợ cho cache và session ứng dụng AI.\n' "$os" >&2
      return 0
      ;;
  esac
  cur=$(canonical_dir "${HOME:-}" 2>/dev/null) || cur=""
  if [ -n "$cur" ] && [ -d "$cur" ] && ! is_bad_path "$cur"; then
    _gai_scan_home "$cur" 1 "$os"
  fi
  if [ "${CLEANUP_ELEVATED:-0}" = "1" ]; then
    _gai_other_users "$os" | while IFS= read -r h; do
      [ -n "$h" ] || continue
      _gai_scan_home "$h" 0 "$os"
    done
  fi
  return 0
}

_gai_allowed_in_root() {
  local app="$1"
  local croot="$2"
  local p="$3"
  local kind="$4"
  local parent gp name low lowparent
  is_project_dir "$croot" && return 1
  parent=$(dirname "$p")
  name=$(basename "$p")
  low=$(_gai_lower "$name")
  if [ "$parent" = "$croot" ]; then
    if [ "$kind" = "dir" ]; then
      if _gai_dir_name_ok "$app" "$low"; then
        if path_same_fs "$croot" "$p"; then
          return 0
        fi
      fi
    elif [ "$kind" = "file" ]; then
      case "$name" in
        *.log|*.log.*)
          if path_same_fs "$croot" "$p"; then
            return 0
          fi
          ;;
      esac
    fi
  fi
  if [ "$app" = "claude" ]; then
    if [ "$kind" = "file" ]; then
      if [ "$parent" = "$croot/todos" ]; then
        case "$name" in
          *.json)
            if [ -d "$croot/todos" ] && [ ! -L "$croot/todos" ] && ! is_project_dir "$croot/todos"; then
              if path_no_symlink "$croot/todos" && path_same_fs "$croot" "$p" && is_older_than "$p" 30; then
                return 0
              fi
            fi
            ;;
        esac
      fi
      gp=$(dirname "$parent")
      if [ "$gp" = "$croot/projects" ]; then
        case "$name" in
          *.jsonl)
            case "$name" in
              *.db|*.sqlite|*.sqlite3) return 1 ;;
            esac
            if [ -d "$croot/projects" ] && [ ! -L "$croot/projects" ] && ! is_project_dir "$croot/projects"; then
              if [ -d "$parent" ] && [ ! -L "$parent" ] && ! is_project_dir "$parent"; then
                if path_no_symlink "$parent" && path_same_fs "$croot" "$p" && is_older_than "$p" 30; then
                  return 0
                fi
              fi
            fi
            ;;
        esac
      fi
    fi
    return 1
  fi
  if [ "$kind" = "file" ]; then
    lowparent=$(_gai_lower "$(basename "$parent")")
    if _gai_session_name_ok "$lowparent"; then
      if [ "$(dirname "$parent")" = "$croot" ]; then
        case "$low" in
          *.db|*.sqlite|*.sqlite3) return 1 ;;
        esac
        if [ -d "$parent" ] && [ ! -L "$parent" ] && ! is_project_dir "$parent"; then
          if path_no_symlink "$parent" && path_same_fs "$croot" "$p" && is_older_than "$p" 30; then
            return 0
          fi
        fi
      fi
    fi
  fi
  return 1
}

_gai_allowed_home() {
  local home="$1"
  local is_current="$2"
  local os="$3"
  local p="$4"
  local kind="$5"
  local root croot app
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    croot=$(safe_root_dir "$root") || continue
    app=$(_gai_app_from_root "$root")
    if _gai_allowed_in_root "$app" "$croot" "$p" "$kind"; then
      return 0
    fi
  done <<EOF
$(_gai_home_roots "$home" "$is_current" "$os")
EOF
  return 1
}

group_ai_allowed() {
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
  local os cur h
  os=$(uname -s)
  case "$os" in
    Linux|Darwin) ;;
    *) return 1 ;;
  esac
  cur=$(canonical_dir "${HOME:-}" 2>/dev/null) || cur=""
  if [ -n "$cur" ] && _gai_allowed_home "$cur" 1 "$os" "$p" "$kind"; then
    return 0
  fi
  if [ "${CLEANUP_ELEVATED:-0}" = "1" ]; then
    while IFS= read -r h; do
      [ -n "$h" ] || continue
      if _gai_allowed_home "$h" 0 "$os" "$p" "$kind"; then
        return 0
      fi
    done <<EOF
$(_gai_other_users "$os")
EOF
  fi
  return 1
}

group_ai_clean() {
  clean_group 3 group_ai_allowed
  return 0
}

_gai_print_zero_roots_home() {
  local home="$1"
  local is_current="$2"
  local os="$3"
  local root croot app p low
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    croot=$(safe_root_dir "$root") || continue
    [ -L "$croot" ] && continue
    is_bad_path "$croot" && continue
    path_no_symlink "$croot" || continue
    is_project_dir "$croot" && continue
    app=$(_gai_app_from_root "$root")
    for p in "$croot"/*; do
      [ -d "$p" ] || continue
      [ -L "$p" ] && continue
      is_bad_path "$p" && continue
      is_project_dir "$p" && continue
      low=$(_gai_lower "$(basename "$p")")
      if _gai_dir_name_ok "$app" "$low"; then
        path_no_symlink "$p" || continue
        printf '%s\n' "$p"
      fi
    done
  done <<EOF
$(_gai_home_roots "$home" "$is_current" "$os")
EOF
  return 0
}

group_ai_zero_roots() {
  local os cur h
  os=$(uname -s)
  case "$os" in
    Linux|Darwin) ;;
    *) return 0 ;;
  esac
  cur=$(canonical_dir "${HOME:-}" 2>/dev/null) || cur=""
  if [ -n "$cur" ] && [ -d "$cur" ] && ! is_bad_path "$cur"; then
    _gai_print_zero_roots_home "$cur" 1 "$os"
  fi
  if [ "${CLEANUP_ELEVATED:-0}" = "1" ]; then
    _gai_other_users "$os" | while IFS= read -r h; do
      [ -n "$h" ] || continue
      _gai_print_zero_roots_home "$h" 0 "$os"
    done
  fi
  return 0
}
