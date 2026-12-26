# shellcheck shell=bash
# Nhóm 5: package cache (Unix).

_gp_is_apt_root() {
  case "${1:-}" in
    /var/cache/apt/archives) return 0 ;;
  esac
  return 1
}

_gp_skip_name() {
  local n="$1"
  local apt="$2"
  case "$n" in
    lock|*.lock|*.lck|_locks) return 0 ;;
  esac
  if [ "$apt" = "1" ]; then
    case "$n" in
      partial) return 0 ;;
    esac
  fi
  return 1
}

_gp_home_roots() {
  local home="$1"
  local is_cur="$2"
  local has_go=0 gc gm
  printf '%s\n' \
    "$home/.npm/_cacache" \
    "$home/.local/share/pnpm/store" \
    "$home/Library/pnpm/store" \
    "$home/.cache/yarn" \
    "$home/Library/Caches/Yarn" \
    "$home/.bun/install/cache" \
    "$home/.cache/pip" \
    "$home/Library/Caches/pip" \
    "$home/.cache/uv" \
    "$home/Library/Caches/uv" \
    "$home/.cache/pypoetry" \
    "$home/Library/Caches/pypoetry" \
    "$home/.cargo/registry/cache" \
    "$home/.cargo/registry/src" \
    "$home/.cargo/git/db" \
    "$home/.cargo/git/checkouts" \
    "$home/Library/Caches/Homebrew" \
    "$home/.cache/Homebrew" \
    "$home/.gradle/caches" \
    "$home/.gradle/daemon" \
    "$home/.cache/composer" \
    "$home/Library/Caches/composer" \
    "$home/Library/Caches/CocoaPods" \
    "$home/.local/share/NuGet/v3-cache" \
    "$home/Library/Caches/NuGet" \
    "$home/Library/Caches/pnpm" \
    "$home/.cache/pnpm" \
    "$home/Library/Caches/typescript" \
    "$home/.cache/typescript" \
    "$home/Library/Caches/node-gyp" \
    "$home/.cache/node-gyp" \
    "$home/.nvm/.cache" \
    "$home/Library/Caches/deno" \
    "$home/.cache/deno"
  if [ "$is_cur" = "1" ] && command -v go >/dev/null 2>&1; then
    has_go=1
    gc=$(go env GOCACHE 2>/dev/null) || gc=""
    gm=$(go env GOMODCACHE 2>/dev/null) || gm=""
  fi
  if [ "$has_go" = "1" ]; then
    case "$gc" in
      /*) printf '%s\n' "${gc%/}" ;;
      *) printf '%s\n' "$home/.cache/go-build" "$home/Library/Caches/go-build" ;;
    esac
    case "$gm" in
      /*)
        case "${gm%/}" in
          */cache) printf '%s\n' "${gm%/}" ;;
          *) printf '%s\n' "${gm%/}/cache" ;;
        esac
        ;;
      *) printf '%s\n' "$home/go/pkg/mod/cache" ;;
    esac
  else
    printf '%s\n' "$home/.cache/go-build" "$home/go/pkg/mod/cache" "$home/Library/Caches/go-build"
  fi
}

_gp_other_users() {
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

_gp_all_roots() {
  local os cur h
  os=$(uname -s)
  case "$os" in
    Linux|Darwin) ;;
    *) return 0 ;;
  esac
  cur=$(canonical_dir "${HOME:-}" 2>/dev/null) || cur=""
  if [ -n "$cur" ] && ! is_bad_path "$cur"; then
    _gp_home_roots "$cur" 1
  fi
  if [ "$os" = "Linux" ] && [ -d "/var/cache/apt/archives" ]; then
    if [ "${CLEANUP_ELEVATED:-0}" = "1" ] || [ -w "/var/cache/apt/archives" ]; then
      printf '%s\n' "/var/cache/apt/archives"
    fi
  fi
  if [ "${CLEANUP_ELEVATED:-0}" = "1" ]; then
    if [ "$os" = "Linux" ]; then
      printf '%s\n' "/var/cache/dnf" "/var/cache/yum"
    fi
    _gp_other_users "$os" | while IFS= read -r h; do
      [ -n "$h" ] || continue
      _gp_home_roots "$h" 0
    done
  fi
  return 0
}

_gp_print_existing_roots() {
  local root croot
  local roots
  roots=$(_gp_all_roots)
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    croot=$(safe_root_dir "$root") || continue
    [ -L "$croot" ] && continue
    is_bad_path "$croot" && continue
    path_no_symlink "$croot" || continue
    is_project_dir "$croot" && continue
    printf '%s\n' "$croot"
  done <<EOF
$roots
EOF
  return 0
}

group_packages_scan() {
  local os
  os=$(uname -s)
  case "$os" in
    Linux|Darwin) ;;
    *)
      printf 'Cảnh báo: hệ điều hành %s không được hỗ trợ cho package cache.\n' "$os" >&2
      return 0
      ;;
  esac
  local roots root croot
  roots=$(_gp_all_roots)
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    croot=$(safe_root_dir "$root") || continue
    [ -L "$croot" ] && continue
    is_bad_path "$croot" && continue
    path_no_symlink "$croot" || continue
    is_project_dir "$croot" && continue
    local apt=0
    if _gp_is_apt_root "$croot"; then
      apt=1
    fi
    local p name kind
    for p in "$croot"/* "$croot"/.[!.]* "$croot"/..?*; do
      [ -e "$p" ] || [ -L "$p" ] || continue
      is_bad_path "$p" && continue
      [ -L "$p" ] && continue
      name=$(basename "$p")
      _gp_skip_name "$name" "$apt" && continue
      if [ "$apt" = "1" ]; then
        [ -f "$p" ] || continue
        case "$name" in
          *.deb) ;;
          *) continue ;;
        esac
        kind="file"
      else
        if [ -d "$p" ]; then
          kind="dir"
          is_project_dir "$p" && continue
        elif [ -f "$p" ]; then
          kind="file"
        else
          continue
        fi
      fi
      path_same_fs "$croot" "$p" || continue
      manifest_add 5 "$kind" "$p" || true
    done
  done <<EOF
$roots
EOF
  return 0
}

group_packages_clean() {
  clean_group 5 group_packages_allowed
  return 0
}

group_packages_allowed() {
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
  local parent name roots root croot apt
  parent=$(dirname "$p")
  name=$(basename "$p")
  roots=$(_gp_all_roots)
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    croot=$(safe_root_dir "$root") || continue
    [ -L "$croot" ] && continue
    is_bad_path "$croot" && continue
    path_no_symlink "$croot" || continue
    is_project_dir "$croot" && continue
    [ "$parent" = "$croot" ] || continue
    apt=0
    if _gp_is_apt_root "$croot"; then
      apt=1
    fi
    _gp_skip_name "$name" "$apt" && continue
    if [ "$apt" = "1" ]; then
      [ "$kind" = "file" ] || continue
      case "$name" in
        *.deb) ;;
        *) continue ;;
      esac
    fi
    if path_same_fs "$croot" "$p"; then
      return 0
    fi
  done <<EOF
$roots
EOF
  return 1
}

group_packages_zero_roots() {
  _gp_print_existing_roots
  return 0
}
