# shellcheck shell=bash
# Nhóm 3: cache/log/tmp của các ứng dụng AI, SQLite log của Codex và chat AI cũ (Unix).

_GAI_DAYS=7
_GAI_DRY=0

_gai_days() {
  local d="${_GAI_DAYS:-7}"
  case "$d" in
    ''|*[!0-9]*) printf '7\n'; return 0 ;;
  esac
  while [ "${d#0}" != "$d" ]; do
    d="${d#0}"
  done
  [ -n "$d" ] || d=0
  if [ "${#d}" -gt 4 ]; then
    printf '7\n'
    return 0
  fi
  local n=$(( 10#$d ))
  if [ "$n" -lt 1 ] || [ "$n" -gt 3650 ]; then
    printf '7\n'
    return 0
  fi
  printf '%s\n' "$n"
}

_gai_lower() {
  printf '%s' "${1:-}" | LC_ALL=C tr '[:upper:]' '[:lower:]'
}

_gai_app_from_root() {
  local n
  n=$(basename "${1:-}")
  n="${n#.}"
  _gai_lower "$n"
}

_gai_agent_from_app() {
  local a="${1:-}"
  case "$a" in
    antigravity|"antigravity-ide"|"antigravity ide"|"antigravity-cli") printf 'antigravity\n' ;;
    claude|codex|copilot|opencode|hermes) printf '%s\n' "$a" ;;
    *) return 1 ;;
  esac
}

_gai_agent_label() {
  case "${1:-}" in
    claude) printf 'Claude\n' ;;
    antigravity) printf 'Antigravity\n' ;;
    copilot) printf 'Copilot\n' ;;
    opencode) printf 'OpenCode\n' ;;
    hermes) printf 'Hermes\n' ;;
    codex) printf 'Codex\n' ;;
    *) printf '%s\n' "${1:-}" ;;
  esac
}

_gai_agent_exe_names() {
  case "${1:-}" in
    claude) printf '%s\n' claude claude-code Claude ;;
    codex) printf '%s\n' codex Codex ;;
    copilot) printf '%s\n' copilot github-copilot ;;
    opencode) printf '%s\n' opencode opencode.exe .opencode OpenCode ;;
    hermes) printf '%s\n' hermes hermes-agent ;;
    antigravity) printf '%s\n' antigravity antigravity-ide antigravity-cli agy Antigravity ;;
    *) return 1 ;;
  esac
}

_gai_agent_pattern() {
  case "${1:-}" in
    claude)
      printf '%s\n' '^([^[:space:]]*/)?\.?claude(-code)?(\.exe)?([[:space:]]|$)|^([^[:space:]]*/)?(node|bun|deno)[[:space:]]+(-[^[:space:]]+[[:space:]]+)*([^[:space:]]*/)?(@anthropic-ai/claude-code/[^[:space:]]*|claude(\.(c|m)?js|\.exe)?([[:space:]]|$))|/Claude\.app/Contents/MacOS/Claude'
      ;;
    codex)
      printf '%s\n' '^([^[:space:]]*/)?\.?codex(\.exe)?([[:space:]]|$)|^([^[:space:]]*/)?(node|bun|deno)[[:space:]]+(-[^[:space:]]+[[:space:]]+)*([^[:space:]]*/)?(@openai/codex/[^[:space:]]*|codex(\.(c|m)?js|\.exe)?([[:space:]]|$))|/Codex\.app/Contents/MacOS/Codex'
      ;;
    copilot)
      printf '%s\n' '^([^[:space:]]*/)?\.?(copilot|github-copilot)(\.exe)?([[:space:]]|$)|^([^[:space:]]*/)?(node|bun|deno)[[:space:]]+(-[^[:space:]]+[[:space:]]+)*([^[:space:]]*/)?(@github/copilot/[^[:space:]]*|copilot(\.(c|m)?js|\.exe)?([[:space:]]|$))'
      ;;
    opencode)
      printf '%s\n' '^([^[:space:]]*/)?\.?opencode(\.exe)?([[:space:]]|$)|^([^[:space:]]*/)?(node|bun|deno)[[:space:]]+(-[^[:space:]]+[[:space:]]+)*([^[:space:]]*/)?(opencode-ai/[^[:space:]]*|\.?opencode(\.(c|m)?js|\.exe)?([[:space:]]|$))|/OpenCode\.app/Contents/MacOS/OpenCode'
      ;;
    hermes)
      printf '%s\n' '^([^[:space:]]*/)?\.?(hermes|hermes-agent)(\.exe)?([[:space:]]|$)|^([^[:space:]]*/)?(node|bun|deno|python[0-9.]*)[[:space:]]+(-[^[:space:]]+[[:space:]]+)*([^[:space:]]*/)?hermes(-agent)?(\.(c|m)?js|\.py|\.exe)?([[:space:]]|$)'
      ;;
    antigravity)
      printf '%s\n' '^([^[:space:]]*/)?\.?(antigravity|antigravity-ide|antigravity-cli|agy)(\.exe)?([[:space:]]|$)|/Antigravity( IDE)?\.app/Contents/MacOS/'
      ;;
    *) return 1 ;;
  esac
}

_gai_agent_is_running() {
  local agent="${1:-}"
  local pat os rc nm names
  pat=$(_gai_agent_pattern "$agent") || return 0
  if ! command -v pgrep >/dev/null 2>&1; then
    return 0
  fi
  os="${CLEANUP_OS:-$(uname -s 2>/dev/null)}"
  if [ "$os" = "Darwin" ]; then
    pgrep -a -f "$pat" >/dev/null 2>&1
    rc=$?
  else
    pgrep -f "$pat" >/dev/null 2>&1
    rc=$?
  fi
  if [ "$rc" -eq 0 ]; then
    return 0
  elif [ "$rc" -ne 1 ]; then
    return 0
  fi
  names=$(_gai_agent_exe_names "$agent") || return 0
  for nm in $names; do
    if [ "$os" = "Darwin" ]; then
      pgrep -a -x "$nm" >/dev/null 2>&1
      rc=$?
    else
      pgrep -x "$nm" >/dev/null 2>&1
      rc=$?
    fi
    if [ "$rc" -eq 0 ]; then
      return 0
    elif [ "$rc" -ne 1 ]; then
      return 0
    fi
  done
  return 1
}

group_ai_reset() {
  if [ -n "${CLEANUP_DIR:-}" ] && [ -d "$CLEANUP_DIR" ]; then
    rm -f -- \
      "$CLEANUP_DIR/group_ai.skipped" \
      "$CLEANUP_DIR/group_ai.checked" \
      "$CLEANUP_DIR/group_ai.has_chats" \
      "$CLEANUP_DIR/group_ai.oc_info" \
      "$CLEANUP_DIR/group_ai.oc_v2_roots" \
      "$CLEANUP_DIR/group_ai.oc_v2_members" \
      "$CLEANUP_DIR/group_ai.oc_leg_ids" \
      "$CLEANUP_DIR/group_ai.oc_has_legacy" 2>/dev/null || true
  fi
  return 0
}

_gai_agent_running_cached() {
  local agent="${1:-}"
  local cf="" line
  if [ -n "${CLEANUP_DIR:-}" ] && [ -d "$CLEANUP_DIR" ]; then
    cf="$CLEANUP_DIR/group_ai.checked"
    if [ -f "$cf" ]; then
      line=$(grep -E "^${agent}=[01]$" "$cf" 2>/dev/null | head -n 1 || true)
      if [ "$line" = "${agent}=0" ]; then
        return 0
      elif [ "$line" = "${agent}=1" ]; then
        return 1
      fi
    fi
  fi
  if _gai_agent_is_running "$agent"; then
    if [ -n "$cf" ]; then
      printf '%s=0\n' "$agent" >> "$cf" 2>/dev/null || true
    fi
    return 0
  fi
  if [ -n "$cf" ]; then
    printf '%s=1\n' "$agent" >> "$cf" 2>/dev/null || true
  fi
  return 1
}

_gai_mark_skipped() {
  local agent="${1:-}"
  local sf=""
  [ -n "$agent" ] || return 0
  if [ -n "${CLEANUP_DIR:-}" ] && [ -d "$CLEANUP_DIR" ]; then
    sf="$CLEANUP_DIR/group_ai.skipped"
    if [ -f "$sf" ] && grep -Fxq -e "$agent" "$sf" 2>/dev/null; then
      return 0
    fi
    printf '%s\n' "$agent" >> "$sf" 2>/dev/null || true
  fi
  return 0
}

group_ai_skipped_agents() {
  local sf="" agent
  if [ -n "${CLEANUP_DIR:-}" ] && [ -s "$CLEANUP_DIR/group_ai.skipped" ]; then
    sf="$CLEANUP_DIR/group_ai.skipped"
    while IFS= read -r agent; do
      [ -n "$agent" ] || continue
      printf '  %s [ĐANG CHẠY - sẽ bỏ qua]\n' "$(_gai_agent_label "$agent")"
    done < "$sf"
  fi
  return 0
}

_gai_mark_has_chats() {
  if [ -n "${CLEANUP_DIR:-}" ] && [ -d "$CLEANUP_DIR" ]; then
    : > "$CLEANUP_DIR/group_ai.has_chats" 2>/dev/null || true
  fi
  return 0
}

group_ai_has_chats() {
  [ -n "${CLEANUP_DIR:-}" ] && [ -f "$CLEANUP_DIR/group_ai.has_chats" ]
}

_gai_emit() {
  local agent="$1"
  local kind="$2"
  local p="$3"
  local is_chat="${4:-0}"
  if [ "${_GAI_DRY:-0}" = "1" ]; then
    _gai_mark_skipped "$agent"
    return 0
  fi
  if manifest_add 3 "$kind" "$p"; then
    if [ "$is_chat" = "1" ]; then
      _gai_mark_has_chats
    fi
  fi
  return 0
}

_gai_is_uuid() {
  case "${1:-}" in
    [0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]-[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]-[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]-[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]-[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F])
      return 0
      ;;
    *) return 1 ;;
  esac
}

_gai_is_digits_len() {
  local val="${1:-}" len="${2:-0}"
  [ "${#val}" -eq "$len" ] || return 1
  case "$val" in
    ''|*[!0-9]*) return 1 ;;
    *) return 0 ;;
  esac
}

_gai_is_codex_logs_sqlite() {
  local name="${1:-}" mid
  case "$name" in
    logs_*.sqlite)
      mid="${name#logs_}"
      mid="${mid%.sqlite}"
      [ -n "$mid" ] || return 1
      case "$mid" in
        *[!0-9]*) return 1 ;;
        *) return 0 ;;
      esac
      ;;
  esac
  return 1
}

_gai_is_codex_logs_sidecar() {
  local name="${1:-}" base
  case "$name" in
    logs_*.sqlite-wal) base="${name%-wal}" ;;
    logs_*.sqlite-shm) base="${name%-shm}" ;;
    *) return 1 ;;
  esac
  _gai_is_codex_logs_sqlite "$base"
}

_gai_sidecar_main() {
  local p="${1:-}" name dir base
  name=$(basename "$p")
  dir=$(dirname "$p")
  case "$name" in
    *-wal) base="${name%-wal}" ;;
    *-shm) base="${name%-shm}" ;;
    *) return 1 ;;
  esac
  if _gai_is_codex_logs_sqlite "$base"; then
    printf '%s/%s\n' "$dir" "$base"
    return 0
  fi
  case "$base" in
    *.db)
      if _gai_is_uuid "${base%.db}"; then
        printf '%s/%s\n' "$dir" "$base"
        return 0
      fi
      ;;
  esac
  return 1
}

_gai_dir_all_older_than() {
  local croot="$1"
  local dir="$2"
  local days="$3"
  local listf errf item rc=0
  [ -d "$dir" ] || return 1
  [ -L "$dir" ] && return 1
  is_bad_path "$dir" && return 1
  is_project_dir "$dir" && return 1
  path_no_symlink "$dir" || return 1
  path_same_fs "$croot" "$dir" || return 1
  is_older_than "$dir" "$days" || return 1
  listf=$(mktemp "${CLEANUP_DIR:-/tmp}/gai_find.XXXXXX") || return 1
  errf="${listf}.err"
  find "$dir" -print0 >"$listf" 2>"$errf"
  rc=$?
  if [ "$rc" -ne 0 ] || [ -s "$errf" ]; then
    rm -f -- "$listf" "$errf"
    return 1
  fi
  while IFS= read -r -d '' item; do
    [ -n "$item" ] || continue
    if [ -L "$item" ] || is_bad_path "$item" || ! path_same_fs "$croot" "$item" || ! is_older_than "$item" "$days"; then
      rm -f -- "$listf" "$errf"
      return 1
    fi
  done < "$listf"
  rm -f -- "$listf" "$errf"
  return 0
}

_gai_antigravity_roots() {
  local home="$1"
  printf '%s\n' "$home/.gemini/antigravity"
  printf '%s\n' "$home/.gemini/antigravity-cli"
  printf '%s\n' "$home/.gemini/antigravity-ide"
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
    cache|caches|"code cache"|gpucache|cacheddata|cachedextensionvsixs|dawnwebgpucache|dawngraphitecache)
      return 0
      ;;
  esac
  return 1
}

_gai_log_dir_name_ok() {
  case "${1:-}" in
    log|logs|debug) return 0 ;;
  esac
  return 1
}

_gai_session_name_ok() {
  case "${1:-}" in
    sessions|session-state|history|chats|conversations) return 0 ;;
  esac
  return 1
}

_gai_scan_log_dir() {
  local agent="$1"
  local croot="$2"
  local ldir="$3"
  local days="$4"
  local e low
  [ -d "$ldir" ] || return 0
  [ -L "$ldir" ] && return 0
  is_bad_path "$ldir" && return 0
  path_no_symlink "$ldir" || return 0
  is_project_dir "$ldir" && return 0
  path_same_fs "$croot" "$ldir" || return 0
  for e in "$ldir"/* "$ldir"/.[!.]* "$ldir"/..?*; do
    [ -e "$e" ] || [ -L "$e" ] || continue
    [ -L "$e" ] && continue
    is_bad_path "$e" && continue
    if [ -f "$e" ]; then
      low=$(_gai_lower "$(basename "$e")")
      case "$low" in
        *.db|*.sqlite|*.sqlite3) continue ;;
      esac
      is_older_than "$e" "$days" || continue
      path_no_symlink "$e" || continue
      path_same_fs "$croot" "$e" || continue
      _gai_emit "$agent" file "$e" 0
    elif [ -d "$e" ]; then
      if _gai_dir_all_older_than "$croot" "$e" "$days"; then
        _gai_emit "$agent" dir "$e" 0
      fi
    fi
  done
  return 0
}

_gai_scan_codex_sqlite_dir() {
  local agent="$1"
  local croot="$2"
  local dir="$3"
  local f name sc
  [ -d "$dir" ] || return 0
  [ -L "$dir" ] && return 0
  is_bad_path "$dir" && return 0
  path_no_symlink "$dir" || return 0
  is_project_dir "$dir" && return 0
  path_same_fs "$croot" "$dir" || return 0
  for f in "$dir"/logs_*.sqlite; do
    [ -f "$f" ] || continue
    [ -L "$f" ] && continue
    is_bad_path "$f" && continue
    name=$(basename "$f")
    _gai_is_codex_logs_sqlite "$name" || continue
    path_no_symlink "$f" || continue
    path_same_fs "$croot" "$f" || continue
    _gai_emit "$agent" file "$f" 0
    for sc in "${f}-wal" "${f}-shm"; do
      [ -f "$sc" ] || continue
      [ -L "$sc" ] && continue
      is_bad_path "$sc" && continue
      path_no_symlink "$sc" || continue
      path_same_fs "$croot" "$sc" || continue
      _gai_emit "$agent" file "$sc" 0
    done
  done
  return 0
}

_gai_scan_codex_sessions() {
  local agent="$1"
  local croot="$2"
  local sdir="$3"
  local days="$4"
  local y m d f name
  [ -d "$sdir" ] || return 0
  [ -L "$sdir" ] && return 0
  is_bad_path "$sdir" && return 0
  path_no_symlink "$sdir" || return 0
  is_project_dir "$sdir" && return 0
  path_same_fs "$croot" "$sdir" || return 0
  for y in "$sdir"/*; do
    [ -d "$y" ] || continue
    [ -L "$y" ] && continue
    is_bad_path "$y" && continue
    _gai_is_digits_len "$(basename "$y")" 4 || continue
    is_project_dir "$y" && continue
    path_no_symlink "$y" || continue
    path_same_fs "$croot" "$y" || continue
    for m in "$y"/*; do
      [ -d "$m" ] || continue
      [ -L "$m" ] && continue
      is_bad_path "$m" && continue
      _gai_is_digits_len "$(basename "$m")" 2 || continue
      is_project_dir "$m" && continue
      path_no_symlink "$m" || continue
      path_same_fs "$croot" "$m" || continue
      for d in "$m"/*; do
        [ -d "$d" ] || continue
        [ -L "$d" ] && continue
        is_bad_path "$d" && continue
        _gai_is_digits_len "$(basename "$d")" 2 || continue
        is_project_dir "$d" && continue
        path_no_symlink "$d" || continue
        path_same_fs "$croot" "$d" || continue
        for f in "$d"/*.jsonl; do
          [ -f "$f" ] || continue
          [ -L "$f" ] && continue
          is_bad_path "$f" && continue
          name=$(basename "$f")
          case "$name" in
            *.db|*.sqlite|*.sqlite3) continue ;;
          esac
          is_older_than "$f" "$days" || continue
          path_no_symlink "$f" || continue
          path_same_fs "$croot" "$f" || continue
          _gai_emit "$agent" file "$f" 1
        done
      done
    done
  done
  return 0
}

_gai_scan_codex_archived() {
  local agent="$1"
  local croot="$2"
  local adir="$3"
  local days="$4"
  local f name
  [ -d "$adir" ] || return 0
  [ -L "$adir" ] && return 0
  is_bad_path "$adir" && return 0
  path_no_symlink "$adir" || return 0
  is_project_dir "$adir" && return 0
  path_same_fs "$croot" "$adir" || return 0
  for f in "$adir"/*.jsonl; do
    [ -f "$f" ] || continue
    [ -L "$f" ] && continue
    is_bad_path "$f" && continue
    name=$(basename "$f")
    case "$name" in
      *.db|*.sqlite|*.sqlite3) continue ;;
    esac
    is_older_than "$f" "$days" || continue
    path_no_symlink "$f" || continue
    path_same_fs "$croot" "$f" || continue
    _gai_emit "$agent" file "$f" 1
  done
  return 0
}

_gai_scan_copilot_sessions() {
  local agent="$1"
  local croot="$2"
  local sdir="$3"
  local days="$4"
  local d name
  [ -d "$sdir" ] || return 0
  [ -L "$sdir" ] && return 0
  is_bad_path "$sdir" && return 0
  path_no_symlink "$sdir" || return 0
  is_project_dir "$sdir" && return 0
  path_same_fs "$croot" "$sdir" || return 0
  for d in "$sdir"/*; do
    [ -d "$d" ] || continue
    [ -L "$d" ] && continue
    is_bad_path "$d" && continue
    name=$(basename "$d")
    case "$name" in
      .session-operation-locks|session-store.db) continue ;;
    esac
    _gai_is_uuid "$name" || continue
    if _gai_dir_all_older_than "$croot" "$d" "$days"; then
      _gai_emit "$agent" dir "$d" 1
    fi
  done
  return 0
}

_gai_antigravity_db_old() {
  local croot="$1"
  local db="$2"
  local days="$3"
  local wal="${db}-wal"
  is_older_than "$db" "$days" || return 1
  if [ -e "$wal" ] || [ -L "$wal" ]; then
    [ -f "$wal" ] || return 1
    [ -L "$wal" ] && return 1
    is_bad_path "$wal" && return 1
    path_no_symlink "$wal" || return 1
    path_same_fs "$croot" "$wal" || return 1
    is_older_than "$wal" "$days" || return 1
  fi
  return 0
}

_gai_scan_antigravity_root() {
  local root="$1"
  local days="$2"
  local croot cdir f name stem sc
  local _GAI_DRY=0
  if _gai_agent_running_cached antigravity; then
    _GAI_DRY=1
  fi
  [ -d "$root" ] || return 0
  croot=$(safe_root_dir "$root") || return 0
  [ -L "$croot" ] && return 0
  is_bad_path "$croot" && return 0
  path_no_symlink "$croot" || return 0
  is_project_dir "$croot" && return 0
  cdir="$croot/conversations"
  [ -d "$cdir" ] || return 0
  [ -L "$cdir" ] && return 0
  is_bad_path "$cdir" && return 0
  path_no_symlink "$cdir" || return 0
  is_project_dir "$cdir" && return 0
  path_same_fs "$croot" "$cdir" || return 0
  for f in "$cdir"/*.db "$cdir"/*.pb; do
    [ -f "$f" ] || continue
    [ -L "$f" ] && continue
    is_bad_path "$f" && continue
    name=$(basename "$f")
    case "$name" in
      *.db)
        stem="${name%.db}"
        _gai_is_uuid "$stem" || continue
        path_no_symlink "$f" || continue
        path_same_fs "$croot" "$f" || continue
        _gai_antigravity_db_old "$croot" "$f" "$days" || continue
        _gai_emit antigravity file "$f" 1
        for sc in "${f}-wal" "${f}-shm"; do
          [ -f "$sc" ] || continue
          [ -L "$sc" ] && continue
          is_bad_path "$sc" && continue
          path_no_symlink "$sc" || continue
          path_same_fs "$croot" "$sc" || continue
          _gai_emit antigravity file "$sc" 1
        done
        ;;
      *.pb)
        stem="${name%.pb}"
        _gai_is_uuid "$stem" || continue
        is_older_than "$f" "$days" || continue
        path_no_symlink "$f" || continue
        path_same_fs "$croot" "$f" || continue
        _gai_emit antigravity file "$f" 1
        ;;
    esac
  done
  return 0
}

_gai_claude_uuid_dir_ok() {
  local croot="$1"
  local d="$2"
  local days="$3"
  local name sib
  name=$(basename "$d")
  _gai_is_uuid "$name" || return 1
  sib="$(dirname "$d")/${name}.jsonl"
  if [ -e "$sib" ] || [ -L "$sib" ]; then
    [ -f "$sib" ] || return 1
    [ -L "$sib" ] && return 1
    is_older_than "$sib" "$days" || return 1
  fi
  _gai_dir_all_older_than "$croot" "$d" "$days"
}

_gai_scan_jsonl_dir() {
  local agent="$1"
  local croot="$2"
  local projdir="$3"
  local days="$4"
  local pd f name d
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
      is_older_than "$f" "$days" || continue
      path_no_symlink "$f" || continue
      path_same_fs "$croot" "$f" || continue
      _gai_emit "$agent" file "$f" 1
    done
    for d in "$pd"/*; do
      [ -d "$d" ] || continue
      [ -L "$d" ] && continue
      is_bad_path "$d" && continue
      if _gai_claude_uuid_dir_ok "$croot" "$d" "$days"; then
        _gai_emit "$agent" dir "$d" 1
      fi
    done
  done
  return 0
}

_gai_scan_todos_dir() {
  local agent="$1"
  local croot="$2"
  local todos="$3"
  local days="$4"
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
    is_older_than "$f" "$days" || continue
    path_no_symlink "$f" || continue
    path_same_fs "$croot" "$f" || continue
    _gai_emit "$agent" file "$f" 1
  done
  return 0
}

_gai_scan_session_dir() {
  local agent="$1"
  local croot="$2"
  local sdir="$3"
  local days="$4"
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
    is_older_than "$f" "$days" || continue
    path_no_symlink "$f" || continue
    path_same_fs "$croot" "$f" || continue
    _gai_emit "$agent" file "$f" 1
  done
  return 0
}

_gai_scan_root() {
  local app="$1"
  local root="$2"
  local days="$3"
  local croot p name low d lowd sdir agent
  local _GAI_DRY=0
  agent=$(_gai_agent_from_app "$app") || return 0
  if _gai_agent_running_cached "$agent"; then
    _GAI_DRY=1
  fi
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
        _gai_emit "$agent" dir "$p" 0
      elif _gai_log_dir_name_ok "$low"; then
        _gai_scan_log_dir "$agent" "$croot" "$p" "$days"
      fi
    elif [ -f "$p" ]; then
      case "$name" in
        *.log|*.log.*)
          is_older_than "$p" "$days" || continue
          path_no_symlink "$p" || continue
          path_same_fs "$croot" "$p" || continue
          _gai_emit "$agent" file "$p" 0
          ;;
      esac
    fi
  done

  if [ "$app" = "codex" ] && [ "$(basename "$croot")" = ".codex" ]; then
    _gai_scan_codex_sqlite_dir "$agent" "$croot" "$croot"
    _gai_scan_codex_sqlite_dir "$agent" "$croot" "$croot/sqlite"
  fi

  if [ "$app" = "claude" ]; then
    _gai_scan_jsonl_dir "$agent" "$croot" "$croot/projects" "$days"
    _gai_scan_todos_dir "$agent" "$croot" "$croot/todos" "$days"
  elif [ "$app" = "codex" ]; then
    _gai_scan_codex_sessions "$agent" "$croot" "$croot/sessions" "$days"
    _gai_scan_codex_archived "$agent" "$croot" "$croot/archived_sessions" "$days"
  elif [ "$app" = "copilot" ]; then
    _gai_scan_copilot_sessions "$agent" "$croot" "$croot/session-state" "$days"
    for sdir in sessions history chats conversations; do
      for d in "$croot"/*; do
        [ -d "$d" ] || continue
        [ -L "$d" ] && continue
        is_bad_path "$d" && continue
        lowd=$(_gai_lower "$(basename "$d")")
        if [ "$lowd" = "$sdir" ]; then
          _gai_scan_session_dir "$agent" "$croot" "$d" "$days"
        fi
      done
    done
  else
    for sdir in sessions session-state history chats conversations; do
      for d in "$croot"/*; do
        [ -d "$d" ] || continue
        [ -L "$d" ] && continue
        is_bad_path "$d" && continue
        lowd=$(_gai_lower "$(basename "$d")")
        if [ "$lowd" = "$sdir" ]; then
          _gai_scan_session_dir "$agent" "$croot" "$d" "$days"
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
  local days="$4"
  local root
  _gai_home_roots "$home" "$is_current" "$os" | while IFS= read -r root; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    _gai_scan_root "$(_gai_app_from_root "$root")" "$root" "$days"
  done
  _gai_antigravity_roots "$home" | while IFS= read -r root; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    _gai_scan_antigravity_root "$root" "$days"
  done
  return 0
}

group_ai_scan() {
  local os cur h days
  group_ai_reset
  os=$(uname -s)
  case "$os" in
    Linux|Darwin) ;;
    *)
      printf 'Cảnh báo: hệ điều hành %s không được hỗ trợ cho cache và session ứng dụng AI.\n' "$os" >&2
      return 0
      ;;
  esac
  days=$(_gai_days)
  cur=$(canonical_dir "${HOME:-}" 2>/dev/null) || cur=""
  if [ -n "$cur" ] && [ -d "$cur" ] && ! is_bad_path "$cur"; then
    _gai_scan_home "$cur" 1 "$os" "$days"
  fi
  if [ "${CLEANUP_ELEVATED:-0}" = "1" ]; then
    _gai_other_users "$os" | while IFS= read -r h; do
      [ -n "$h" ] || continue
      _gai_scan_home "$h" 0 "$os" "$days"
    done
  fi
  _gai_oc_scan "$cur" "$os" "$days"
  return 0
}

_gai_allowed_antigravity_root() {
  local croot="$1"
  local p="$2"
  local kind="$3"
  local days="$4"
  local parent name stem main
  [ "$kind" = "file" ] || return 1
  is_project_dir "$croot" && return 1
  parent=$(dirname "$p")
  [ "$parent" = "$croot/conversations" ] || return 1
  [ -d "$parent" ] && [ ! -L "$parent" ] && ! is_project_dir "$parent" || return 1
  path_no_symlink "$parent" || return 1
  path_same_fs "$croot" "$p" || return 1
  name=$(basename "$p")
  case "$name" in
    *.pb)
      stem="${name%.pb}"
      _gai_is_uuid "$stem" || return 1
      is_older_than "$p" "$days" || return 1
      return 0
      ;;
    *.db)
      stem="${name%.db}"
      _gai_is_uuid "$stem" || return 1
      _gai_antigravity_db_old "$croot" "$p" "$days" || return 1
      return 0
      ;;
    *.db-wal|*.db-shm)
      main=$(_gai_sidecar_main "$p") || return 1
      [ -f "$main" ] && [ ! -L "$main" ] && ! is_bad_path "$main" || return 1
      path_no_symlink "$main" || return 1
      path_same_fs "$croot" "$main" || return 1
      _gai_antigravity_db_old "$croot" "$main" "$days" || return 1
      return 0
      ;;
  esac
  return 1
}

_gai_allowed_in_root() {
  local app="$1"
  local croot="$2"
  local p="$3"
  local kind="$4"
  local days="$5"
  local parent gp ggp gggp name low lowparent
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
          if path_same_fs "$croot" "$p" && is_older_than "$p" "$days"; then
            return 0
          fi
          ;;
      esac
    fi
  fi

  # Rule 6: log/logs/debug direct children
  lowparent=$(_gai_lower "$(basename "$parent")")
  if [ "$(dirname "$parent")" = "$croot" ] && _gai_log_dir_name_ok "$lowparent"; then
    [ -d "$parent" ] && [ ! -L "$parent" ] && ! is_project_dir "$parent" || return 1
    path_no_symlink "$parent" || return 1
    if [ "$kind" = "file" ]; then
      case "$low" in
        *.db|*.sqlite|*.sqlite3) return 1 ;;
      esac
      if path_same_fs "$croot" "$p" && is_older_than "$p" "$days"; then
        return 0
      fi
    elif [ "$kind" = "dir" ]; then
      if _gai_dir_all_older_than "$croot" "$p" "$days"; then
        return 0
      fi
    fi
    return 1
  fi

  # Rule 1: Codex SQLite logs directly in ~/.codex and ~/.codex/sqlite
  if [ "$app" = "codex" ] && [ "$(basename "$croot")" = ".codex" ] && [ "$kind" = "file" ]; then
    if [ "$parent" = "$croot" ] || [ "$parent" = "$croot/sqlite" ]; then
      if _gai_is_codex_logs_sqlite "$name" || _gai_is_codex_logs_sidecar "$name"; then
        if [ -d "$parent" ] && [ ! -L "$parent" ] && ! is_project_dir "$parent"; then
          if path_no_symlink "$parent" && path_same_fs "$croot" "$p"; then
            return 0
          fi
        fi
      fi
    fi
  fi

  # Rule 5 + addition: Claude
  if [ "$app" = "claude" ]; then
    if [ "$kind" = "file" ]; then
      if [ "$parent" = "$croot/todos" ]; then
        case "$name" in
          *.json)
            if [ -d "$croot/todos" ] && [ ! -L "$croot/todos" ] && ! is_project_dir "$croot/todos"; then
              if path_no_symlink "$croot/todos" && path_same_fs "$croot" "$p" && is_older_than "$p" "$days"; then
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
                if path_no_symlink "$parent" && path_same_fs "$croot" "$p" && is_older_than "$p" "$days"; then
                  return 0
                fi
              fi
            fi
            ;;
        esac
      fi
    elif [ "$kind" = "dir" ]; then
      gp=$(dirname "$parent")
      if [ "$gp" = "$croot/projects" ]; then
        if [ -d "$croot/projects" ] && [ ! -L "$croot/projects" ] && ! is_project_dir "$croot/projects"; then
          if [ -d "$parent" ] && [ ! -L "$parent" ] && ! is_project_dir "$parent"; then
            if path_no_symlink "$parent" && _gai_claude_uuid_dir_ok "$croot" "$p" "$days"; then
              return 0
            fi
          fi
        fi
      fi
    fi
    return 1
  fi

  # Rule 2: Codex chats
  if [ "$app" = "codex" ] && [ "$kind" = "file" ]; then
    case "$name" in
      *.jsonl)
        case "$name" in
          *.db|*.sqlite|*.sqlite3) return 1 ;;
        esac
        if [ "$parent" = "$croot/archived_sessions" ]; then
          if [ -d "$parent" ] && [ ! -L "$parent" ] && ! is_project_dir "$parent"; then
            if path_no_symlink "$parent" && path_same_fs "$croot" "$p" && is_older_than "$p" "$days"; then
              return 0
            fi
          fi
        fi
        gp=$(dirname "$parent")
        ggp=$(dirname "$gp")
        gggp=$(dirname "$ggp")
        if [ "$gggp" = "$croot/sessions" ]; then
          if _gai_is_digits_len "$(basename "$ggp")" 4 \
            && _gai_is_digits_len "$(basename "$gp")" 2 \
            && _gai_is_digits_len "$(basename "$parent")" 2; then
            if [ -d "$gggp" ] && [ ! -L "$gggp" ] && ! is_project_dir "$gggp" \
              && [ -d "$ggp" ] && [ ! -L "$ggp" ] && ! is_project_dir "$ggp" \
              && [ -d "$gp" ] && [ ! -L "$gp" ] && ! is_project_dir "$gp" \
              && [ -d "$parent" ] && [ ! -L "$parent" ] && ! is_project_dir "$parent"; then
              if path_no_symlink "$parent" && path_same_fs "$croot" "$p" && is_older_than "$p" "$days"; then
                return 0
              fi
            fi
          fi
        fi
        ;;
    esac
    return 1
  fi

  # Rule 3: Copilot UUID session dirs
  if [ "$app" = "copilot" ] && [ "$kind" = "dir" ]; then
    if [ "$parent" = "$croot/session-state" ]; then
      case "$name" in
        .session-operation-locks|session-store.db) return 1 ;;
      esac
      if _gai_is_uuid "$name" && [ -d "$parent" ] && [ ! -L "$parent" ] && ! is_project_dir "$parent"; then
        if path_no_symlink "$parent" && _gai_dir_all_older_than "$croot" "$p" "$days"; then
          return 0
        fi
      fi
    fi
    return 1
  fi

  if [ "$kind" = "file" ]; then
    if _gai_session_name_ok "$lowparent"; then
      if [ "$(dirname "$parent")" = "$croot" ]; then
        case "$low" in
          *.db|*.sqlite|*.sqlite3) return 1 ;;
        esac
        if [ -d "$parent" ] && [ ! -L "$parent" ] && ! is_project_dir "$parent"; then
          if path_no_symlink "$parent" && path_same_fs "$croot" "$p" && is_older_than "$p" "$days"; then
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
  local days="$6"
  local root croot app
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    croot=$(safe_root_dir "$root") || continue
    app=$(_gai_app_from_root "$root")
    if _gai_allowed_in_root "$app" "$croot" "$p" "$kind" "$days"; then
      return 0
    fi
  done <<EOF
$(_gai_home_roots "$home" "$is_current" "$os")
EOF
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    croot=$(safe_root_dir "$root") || continue
    if _gai_allowed_antigravity_root "$croot" "$p" "$kind" "$days"; then
      return 0
    fi
  done <<EOF
$(_gai_antigravity_roots "$home")
EOF
  return 1
}

_gai_agent_for_path_home() {
  local home="$1"
  local is_current="$2"
  local os="$3"
  local p="$4"
  local root croot app
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    case "$p" in
      "$root"/*)
        app=$(_gai_app_from_root "$root")
        _gai_agent_from_app "$app" && return 0
        ;;
    esac
    if [ -d "$root" ]; then
      croot=$(safe_root_dir "$root" 2>/dev/null) || continue
      case "$p" in
        "$croot"/*)
          app=$(_gai_app_from_root "$root")
          _gai_agent_from_app "$app" && return 0
          ;;
      esac
    fi
  done <<EOF
$(_gai_home_roots "$home" "$is_current" "$os")
EOF
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    case "$p" in
      "$root"/*)
        printf 'antigravity\n'
        return 0
        ;;
    esac
    if [ -d "$root" ]; then
      croot=$(safe_root_dir "$root" 2>/dev/null) || continue
      case "$p" in
        "$croot"/*)
          printf 'antigravity\n'
          return 0
          ;;
      esac
    fi
  done <<EOF
$(_gai_antigravity_roots "$home")
EOF
  return 1
}

_gai_agent_for_path() {
  local p="${1:-}"
  local os cur h agent
  [ -n "$p" ] || return 1
  os="${CLEANUP_OS:-$(uname -s 2>/dev/null)}"
  cur=$(canonical_dir "${HOME:-}" 2>/dev/null) || cur=""
  if [ -n "$cur" ]; then
    if agent=$(_gai_agent_for_path_home "$cur" 1 "$os" "$p"); then
      printf '%s\n' "$agent"
      return 0
    fi
  fi
  if [ "${CLEANUP_ELEVATED:-0}" = "1" ]; then
    while IFS= read -r h; do
      [ -n "$h" ] || continue
      if agent=$(_gai_agent_for_path_home "$h" 0 "$os" "$p"); then
        printf '%s\n' "$agent"
        return 0
      fi
    done <<EOF
$(_gai_other_users "$os")
EOF
  fi
  return 1
}

group_ai_blocked() {
  local p="${1:-}" agent
  agent=$(_gai_agent_for_path "$p") || return 0
  _gai_agent_is_running "$agent"
}

group_ai_allowed() {
  local p="${1:-}"
  local days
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
  days=$(_gai_days)
  cur=$(canonical_dir "${HOME:-}" 2>/dev/null) || cur=""
  if [ -n "$cur" ] && _gai_allowed_home "$cur" 1 "$os" "$p" "$kind" "$days"; then
    return 0
  fi
  if [ "${CLEANUP_ELEVATED:-0}" = "1" ]; then
    while IFS= read -r h; do
      [ -n "$h" ] || continue
      if _gai_allowed_home "$h" 0 "$os" "$p" "$kind" "$days"; then
        return 0
      fi
    done <<EOF
$(_gai_other_users "$os")
EOF
  fi
  return 1
}

_gai_sidecar_allowed_with_deleted() {
  local p="${1:-}" main="${2:-}" del_file="${3:-}"
  [ -n "$p" ] && [ -n "$main" ] && [ -n "$del_file" ] || return 1
  # File chính không được xuất hiện lại trên đĩa
  if [ -e "$main" ] || [ -L "$main" ]; then
    return 1
  fi
  # File chính phải đã được xóa thành công trong chính lần dọn này
  [ -f "$del_file" ] && grep -Fxq -e "$main" "$del_file" 2>/dev/null || return 1
  # Kiểm tra an toàn cho sidecar (không áp ngưỡng tuổi cho sidecar khi file chính đã xóa)
  [ -f "$p" ] || return 1
  [ -L "$p" ] && return 1
  is_bad_path "$p" && return 1
  path_no_symlink "$p" || return 1
  local parent
  parent=$(dirname "$p")
  [ -d "$parent" ] && [ ! -L "$parent" ] && ! is_project_dir "$parent" || return 1
  path_same_fs "$parent" "$p" || return 1
  return 0
}

_gai_log_result() {
  local line="${1:-}"
  if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ] && report_result_append "$line"; then
    return 0
  fi
  printf '%s\n' "$line"
  return 0
}

group_ai_clean() {
  local del_file="" sz kind grp p main ok line
  if [ -f "$MANIFEST" ]; then
    if [ -n "${CLEANUP_DIR:-}" ] && [ -d "$CLEANUP_DIR" ]; then
      del_file="$CLEANUP_DIR/group_ai.deleted_mains"
      : > "$del_file" 2>/dev/null || del_file=""
    fi
    while IFS=$'\t' read -r -d '' sz kind grp p; do
      [ "$grp" = "3" ] || continue
      if group_ai_blocked "$p"; then
        CLEAN_SKIP_COUNT=$(( ${CLEAN_SKIP_COUNT:-0} + 1 ))
        _gai_log_result "  [BỎ QUA - ĐANG CHẠY] $(sanitize_display "$p")"
        continue
      fi
      ok=0
      if main=$(_gai_sidecar_main "$p"); then
        if _gai_sidecar_allowed_with_deleted "$p" "$main" "$del_file"; then
          ok=1
        fi
      elif group_ai_allowed "$p"; then
        ok=1
      fi
      if [ "$ok" -ne 1 ]; then
        CLEAN_SKIP_COUNT=$(( ${CLEAN_SKIP_COUNT:-0} + 1 ))
        _gai_log_result "  [BỎ QUA] $(sanitize_display "$p")"
        continue
      fi
      if safe_delete "$p" "$kind" ""; then
        if [ "$kind" = "file" ] && [ -n "$del_file" ]; then
          printf '%s\n' "$p" >> "$del_file" 2>/dev/null || true
        fi
        case "$sz" in
          ''|*[!0-9]*) sz=0 ;;
        esac
        CLEAN_FREED=$(( ${CLEAN_FREED:-0} + sz ))
        CLEAN_DEL_COUNT=$(( ${CLEAN_DEL_COUNT:-0} + 1 ))
        _gai_log_result "  [ĐÃ XÓA] $(sanitize_display "$p")"
      else
        CLEAN_ERR_COUNT=$(( ${CLEAN_ERR_COUNT:-0} + 1 ))
        _gai_log_result "  [LỖI] $(sanitize_display "$p")"
      fi
    done < "$MANIFEST"
  fi
  _gai_oc_clean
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
      if _gai_dir_name_ok "$app" "$low" || _gai_log_dir_name_ok "$low"; then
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

# ---------------------------------------------------------------------------
# OpenCode opencode.db (session_v2 + legacy session)
# ---------------------------------------------------------------------------
_GAI_OC_COMPACT_MIN_BYTES=20971520
_GAI_OC_CMD_TIMEOUT=60

_gai_oc_uri_encode() {
  local s="${1:-}" out="" ch
  local i=0 len=${#s}
  while [ "$i" -lt "$len" ]; do
    ch="${s:$i:1}"
    case "$ch" in
      '%') out="${out}%25" ;;
      '?') out="${out}%3f" ;;
      '#') out="${out}%23" ;;
      ' ') out="${out}%20" ;;
      *) out="${out}${ch}" ;;
    esac
    i=$((i + 1))
  done
  printf '%s' "$out"
}

_gai_oc_valid_id() {
  local id="${1:-}" rest
  local LC_ALL=C
  case "$id" in
    ses_?*)
      rest="${id#ses_}"
      case "$rest" in
        *[!A-Za-z0-9]*) return 1 ;;
        *) return 0 ;;
      esac
      ;;
    *) return 1 ;;
  esac
}

_gai_oc_sql_ro() {
  local db="$1" sql="$2" uri
  uri="file:$(_gai_oc_uri_encode "$db")?mode=ro"
  {
    printf '.timeout 5000\n'
    printf '%s\n' "$sql"
  } | sqlite3 -batch -noheader "$uri"
}

_gai_oc_sql_rw() {
  local db="$1" sql="$2"
  {
    printf '.timeout 5000\n'
    printf '%s\n' "$sql"
  } | sqlite3 -batch -noheader "$db"
}

_gai_oc_file_bytes() {
  local f="${1:-}" sz
  [ -f "$f" ] || { printf '0\n'; return 0; }
  sz=$(path_size_bytes "$f" 2>/dev/null) || sz=0
  case "$sz" in
    ''|*[!0-9]*) sz=0 ;;
  esac
  printf '%s\n' "$sz"
}

_gai_oc_total_bytes() {
  local db="$1" b w
  b=$(_gai_oc_file_bytes "$db")
  w=$(_gai_oc_file_bytes "${db}-wal")
  printf '%s\n' "$(( b + w ))"
}

_gai_oc_avail_bytes() {
  local dir="$1" out avail
  command -v df >/dev/null 2>&1 || { printf '0\n'; return 1; }
  out=$(df -kP "$dir" 2>/dev/null) || { printf '0\n'; return 1; }
  avail=$(printf '%s\n' "$out" | awk 'NR == 2 { print $4 }')
  case "$avail" in
    ''|*[!0-9]*) printf '0\n'; return 1 ;;
  esac
  printf '%s\n' "$(( avail * 1024 ))"
}

_gai_oc_run_with_timeout() {
  local limit="${1:-60}"
  shift
  local pid rc=0 ticks=0 max_ticks
  case "$limit" in
    ''|*[!0-9]*) limit=60 ;;
  esac
  max_ticks=$(( limit * 5 ))
  "$@" </dev/null &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$ticks" -ge "$max_ticks" ]; then
      kill -TERM "$pid" 2>/dev/null || true
      sleep 1
      kill -KILL "$pid" 2>/dev/null || true
      wait "$pid" 2>/dev/null || true
      return 124
    fi
    sleep 0.2 2>/dev/null || sleep 1
    ticks=$((ticks + 1))
  done
  wait "$pid" 2>/dev/null
  rc=$?
  return "$rc"
}

_gai_oc_db_path() {
  local home="${1:-}" os="${2:-Linux}" p1 p2
  [ -n "$home" ] || return 1
  p1="$home/.local/share/opencode/opencode.db"
  if [ -e "$p1" ] || [ -L "$p1" ]; then
    printf '%s\n' "$p1"
    return 0
  fi
  if [ "$os" = "Linux" ]; then
    case "${XDG_DATA_HOME:-}" in
      /*)
        p2="${XDG_DATA_HOME%/}/opencode/opencode.db"
        if [ -e "$p2" ] || [ -L "$p2" ]; then
          printf '%s\n' "$p2"
          return 0
        fi
        ;;
    esac
  fi
  return 1
}

_gai_oc_has_cols() {
  local db="$1" tbl="$2" info
  info=$(_gai_oc_sql_ro "$db" "PRAGMA table_info(${tbl});" 2>/dev/null) || return 1
  [ -n "$info" ] || return 1
  printf '%s\n' "$info" | awk -F'|' '
    $2 == "id" { h_id = 1 }
    $2 == "parent_id" { h_p = 1 }
    $2 == "time_updated" { h_t = 1 }
    END { exit (h_id && h_p && h_t ? 0 : 1) }
  '
}

_gai_oc_table_exists() {
  local db="$1" tbl="$2" res
  res=$(_gai_oc_sql_ro "$db" "SELECT 1 FROM sqlite_master WHERE type='table' AND name='${tbl}' LIMIT 1;" 2>/dev/null) || return 1
  [ "$res" = "1" ]
}

_gai_oc_write_info() {
  local mode="$1" db="$2" count="$3" est="$4" free_b="$5" line="$6"
  [ -n "${CLEANUP_DIR:-}" ] && [ -d "$CLEANUP_DIR" ] || return 0
  {
    printf 'mode=%s\n' "$mode"
    printf 'db=%s\n' "$db"
    printf 'count=%s\n' "$count"
    printf 'est_bytes=%s\n' "$est"
    printf 'free_bytes=%s\n' "$free_b"
    printf 'line=%s\n' "$line"
  } > "$CLEANUP_DIR/group_ai.oc_info" 2>/dev/null || true
}

_gai_oc_read_info_key() {
  local key="$1" f="${CLEANUP_DIR:-}/group_ai.oc_info"
  [ -n "$f" ] && [ -f "$f" ] || return 1
  awk -v k="$key=" 'index($0, k) == 1 { print substr($0, length(k) + 1); exit }' "$f"
}

_gai_oc_preflight() {
  local db="$1" uid owner total_b avail_b ic
  _GAI_OC_SKIP_REASON=""
  _GAI_OC_SKIP_RUNNING=0
  if [ ! -e "$db" ] && [ ! -L "$db" ]; then
    return 2
  fi
  uid=$(id -u 2>/dev/null || printf '0')
  if [ "$uid" = "0" ] || [ "${CLEANUP_ELEVATED:-0}" = "1" ]; then
    _GAI_OC_SKIP_REASON="đang chạy quyền root"
    return 1
  fi
  if [ -L "$db" ] || ! path_no_symlink "$db"; then
    _GAI_OC_SKIP_REASON="file cơ sở dữ liệu là symlink"
    return 1
  fi
  if [ ! -f "$db" ]; then
    _GAI_OC_SKIP_REASON="không phải file thường"
    return 1
  fi
  owner=$(path_owner_uid "$db" 2>/dev/null) || owner=""
  if [ -z "$owner" ] || [ "$owner" != "$uid" ]; then
    _GAI_OC_SKIP_REASON="file không thuộc chủ sở hữu hiện tại"
    return 1
  fi
  if _gai_agent_running_cached opencode; then
    _GAI_OC_SKIP_RUNNING=1
    _gai_mark_skipped opencode
    return 1
  fi
  if ! command -v sqlite3 >/dev/null 2>&1; then
    _GAI_OC_SKIP_REASON="thiếu lệnh sqlite3"
    return 1
  fi
  if ! command -v opencode >/dev/null 2>&1; then
    _GAI_OC_SKIP_REASON="thiếu lệnh opencode"
    return 1
  fi
  total_b=$(_gai_oc_total_bytes "$db")
  avail_b=$(_gai_oc_avail_bytes "$(dirname "$db")") || avail_b=0
  if [ "$avail_b" -lt "$(( total_b * 2 ))" ]; then
    _GAI_OC_SKIP_REASON="dung lượng trống nhỏ hơn 2 lần kích thước DB"
    return 1
  fi
  ic=$(_gai_oc_sql_ro "$db" "PRAGMA integrity_check;" 2>/dev/null) || ic=""
  if [ "$ic" != "ok" ]; then
    _GAI_OC_SKIP_REASON="kiểm tra integrity_check không đạt"
    return 1
  fi
  if ! _gai_oc_has_cols "$db" "session_v2"; then
    _GAI_OC_SKIP_REASON="cấu trúc bảng không đúng mong đợi (session_v2)"
    return 1
  fi
  if _gai_oc_table_exists "$db" "session"; then
    if ! _gai_oc_has_cols "$db" "session"; then
      _GAI_OC_SKIP_REASON="cấu trúc bảng không đúng mong đợi (session)"
      return 1
    fi
  fi
  return 0
}

_gai_oc_sum_child_bytes() {
  local db="$1" tbl="$2" ids_file="$3" sum=0 sqlf first id
  [ -s "$ids_file" ] || { printf '0\n'; return 0; }
  _gai_oc_table_exists "$db" "$tbl" || { printf '0\n'; return 0; }
  sqlf=$(mktemp "${CLEANUP_DIR:-/tmp}/gai_oc_sum.XXXXXX") || { printf '0\n'; return 0; }
  {
    printf '.timeout 5000\n'
    printf 'SELECT COALESCE(SUM(length(CAST(data AS BLOB))), 0) FROM %s WHERE session_id IN (' "$tbl"
    first=1
    while IFS= read -r id; do
      [ -n "$id" ] || continue
      _gai_oc_valid_id "$id" || continue
      if [ "$first" -eq 1 ]; then
        printf "'%s'" "$id"
        first=0
      else
        printf ",'%s'" "$id"
      fi
    done < "$ids_file"
    printf ');\n'
  } > "$sqlf"
  if [ "$first" -eq 1 ]; then
    rm -f -- "$sqlf" 2>/dev/null || true
    printf '0\n'
    return 0
  fi
  sum=$(sqlite3 -batch -noheader "file:$(_gai_oc_uri_encode "$db")?mode=ro" < "$sqlf" 2>/dev/null) || sum=0
  rm -f -- "$sqlf" 2>/dev/null || true
  case "$sum" in
    ''|*[!0-9]*) sum=0 ;;
  esac
  printf '%s\n' "$sum"
}

_gai_oc_compute_selection() {
  local db="$1" days="$2"
  local now_sec cutoff_ms pg_size fl_cnt free_bytes
  local v2_raw v2_roots_f v2_mem_f v2_ids_f leg_raw leg_ids_f bad_roots_f
  local r id row_b=0 b1=0 b2=0 b3=0 b4=0 has_leg=0
  local v2_cnt=0 leg_only_cnt=0

  v2_roots_f="$CLEANUP_DIR/group_ai.oc_v2_roots"
  v2_mem_f="$CLEANUP_DIR/group_ai.oc_v2_members"
  v2_ids_f="$CLEANUP_DIR/group_ai.oc_v2_ids"
  leg_ids_f="$CLEANUP_DIR/group_ai.oc_leg_ids"
  bad_roots_f="$CLEANUP_DIR/group_ai.oc_bad_roots"
  : > "$v2_roots_f"
  : > "$v2_mem_f"
  : > "$v2_ids_f"
  : > "$leg_ids_f"
  : > "$bad_roots_f"
  rm -f -- "$CLEANUP_DIR/group_ai.oc_has_legacy" 2>/dev/null || true

  now_sec=$(date +%s) || return 1
  cutoff_ms=$(( (now_sec - days * 86400) * 1000 ))

  pg_size=$(_gai_oc_sql_ro "$db" "PRAGMA page_size;" 2>/dev/null) || return 1
  fl_cnt=$(_gai_oc_sql_ro "$db" "PRAGMA freelist_count;" 2>/dev/null) || return 1
  case "$pg_size" in ''|*[!0-9]*) pg_size=0 ;; esac
  case "$fl_cnt" in ''|*[!0-9]*) fl_cnt=0 ;; esac
  free_bytes=$(( pg_size * fl_cnt ))

  v2_raw=$(_gai_oc_sql_ro "$db" "
WITH RECURSIVE tree(root_id, id, time_updated) AS (
  SELECT id, id, time_updated FROM session_v2
  WHERE parent_id IS NULL OR parent_id = '' OR parent_id NOT IN (SELECT id FROM session_v2)
  UNION
  SELECT t.root_id, s.id, s.time_updated
  FROM session_v2 s JOIN tree t ON s.parent_id = t.id
),
old_roots AS (
  SELECT root_id FROM tree
  GROUP BY root_id
  HAVING COUNT(*) = SUM(CASE WHEN time_updated IS NOT NULL AND time_updated < ${cutoff_ms} THEN 1 ELSE 0 END)
)
SELECT
  CASE WHEN substr(t.root_id,1,4)='ses_' AND length(t.root_id)>4 AND substr(t.root_id,5) NOT GLOB '*[^A-Za-z0-9]*' THEN t.root_id ELSE '__INVALID__' END
  || char(9) ||
  CASE WHEN substr(t.id,1,4)='ses_' AND length(t.id)>4 AND substr(t.id,5) NOT GLOB '*[^A-Za-z0-9]*' THEN t.id ELSE '__INVALID__' END
FROM tree t JOIN old_roots o ON t.root_id = o.root_id
ORDER BY t.root_id, t.id;" 2>/dev/null) || return 1

  if [ -n "$v2_raw" ]; then
    while IFS=$'\t' read -r r id; do
      [ -n "$r" ] || continue
      if [ "$r" = "__INVALID__" ] || [ "$id" = "__INVALID__" ]; then
        if _gai_oc_valid_id "$r"; then
          printf '%s\n' "$r" >> "$bad_roots_f"
        fi
        continue
      fi
      if ! _gai_oc_valid_id "$r" || ! _gai_oc_valid_id "$id"; then
        if _gai_oc_valid_id "$r"; then
          printf '%s\n' "$r" >> "$bad_roots_f"
        fi
        continue
      fi
    done <<EOF
$v2_raw
EOF
    while IFS=$'\t' read -r r id; do
      [ -n "$r" ] || continue
      _gai_oc_valid_id "$r" && _gai_oc_valid_id "$id" || continue
      if [ -s "$bad_roots_f" ] && grep -Fxq -e "$r" "$bad_roots_f" 2>/dev/null; then
        continue
      fi
      printf '%s\t%s\n' "$r" "$id" >> "$v2_mem_f"
      if ! grep -Fxq -e "$r" "$v2_roots_f" 2>/dev/null; then
        printf '%s\n' "$r" >> "$v2_roots_f"
        v2_cnt=$((v2_cnt + 1))
      fi
      if ! grep -Fxq -e "$id" "$v2_ids_f" 2>/dev/null; then
        printf '%s\n' "$id" >> "$v2_ids_f"
      fi
    done <<EOF
$v2_raw
EOF
  fi

  if _gai_oc_table_exists "$db" "session"; then
    has_leg=1
    : > "$CLEANUP_DIR/group_ai.oc_has_legacy"
    local leg_bad_f="$CLEANUP_DIR/group_ai.oc_leg_bad"
    local leg_roots_f="$CLEANUP_DIR/group_ai.oc_leg_roots"
    : > "$leg_bad_f"
    : > "$leg_roots_f"
    leg_raw=$(_gai_oc_sql_ro "$db" "
WITH RECURSIVE v2_tree(root_id, id, time_updated) AS (
  SELECT id, id, time_updated FROM session_v2
  WHERE parent_id IS NULL OR parent_id = '' OR parent_id NOT IN (SELECT id FROM session_v2)
  UNION
  SELECT t.root_id, s.id, s.time_updated
  FROM session_v2 s JOIN v2_tree t ON s.parent_id = t.id
),
v2_old_roots AS (
  SELECT root_id FROM v2_tree
  GROUP BY root_id
  HAVING COUNT(*) = SUM(CASE WHEN time_updated IS NOT NULL AND time_updated < ${cutoff_ms} THEN 1 ELSE 0 END)
),
v2_kept AS (
  SELECT id FROM v2_tree WHERE root_id NOT IN (SELECT root_id FROM v2_old_roots)
),
leg_tree(root_id, id, time_updated) AS (
  SELECT id, id, time_updated FROM session
  WHERE parent_id IS NULL OR parent_id = '' OR parent_id NOT IN (SELECT id FROM session)
  UNION
  SELECT t.root_id, s.id, s.time_updated
  FROM session s JOIN leg_tree t ON s.parent_id = t.id
),
leg_old_roots AS (
  SELECT root_id FROM leg_tree
  GROUP BY root_id
  HAVING COUNT(*) = SUM(CASE WHEN time_updated IS NOT NULL AND time_updated < ${cutoff_ms} THEN 1 ELSE 0 END)
     AND SUM(CASE WHEN id IN (SELECT id FROM v2_kept) THEN 1 ELSE 0 END) = 0
)
SELECT
  CASE WHEN substr(t.root_id,1,4)='ses_' AND length(t.root_id)>4 AND substr(t.root_id,5) NOT GLOB '*[^A-Za-z0-9]*' THEN t.root_id ELSE '__INVALID__' END
  || char(9) ||
  CASE WHEN substr(t.id,1,4)='ses_' AND length(t.id)>4 AND substr(t.id,5) NOT GLOB '*[^A-Za-z0-9]*' THEN t.id ELSE '__INVALID__' END
FROM leg_tree t JOIN leg_old_roots o ON t.root_id = o.root_id
ORDER BY t.root_id, t.id;" 2>/dev/null) || return 1

    if [ -n "$leg_raw" ]; then
      while IFS=$'\t' read -r r id; do
        [ -n "$r" ] || continue
        if ! _gai_oc_valid_id "$r" || ! _gai_oc_valid_id "$id"; then
          if _gai_oc_valid_id "$r"; then
            printf '%s\n' "$r" >> "$leg_bad_f"
          fi
        fi
      done <<EOF
$leg_raw
EOF
      while IFS=$'\t' read -r r id; do
        [ -n "$r" ] || continue
        _gai_oc_valid_id "$r" && _gai_oc_valid_id "$id" || continue
        if [ -s "$leg_bad_f" ] && grep -Fxq -e "$r" "$leg_bad_f" 2>/dev/null; then
          continue
        fi
        if ! grep -Fxq -e "$r" "$leg_roots_f" 2>/dev/null; then
          printf '%s\n' "$r" >> "$leg_roots_f"
          if ! grep -Fxq -e "$r" "$v2_roots_f" 2>/dev/null; then
            leg_only_cnt=$((leg_only_cnt + 1))
          fi
        fi
        if ! grep -Fxq -e "$id" "$leg_ids_f" 2>/dev/null; then
          printf '%s\n' "$id" >> "$leg_ids_f"
        fi
      done <<EOF
$leg_raw
EOF
    fi
    rm -f -- "$leg_bad_f" "$leg_roots_f" 2>/dev/null || true
  fi
  rm -f -- "$bad_roots_f" 2>/dev/null || true

  b1=$(_gai_oc_sum_child_bytes "$db" "session_message" "$v2_ids_f")
  b2=$(_gai_oc_sum_child_bytes "$db" "session_part" "$v2_ids_f")
  if [ "$has_leg" -eq 1 ]; then
    b3=$(_gai_oc_sum_child_bytes "$db" "message" "$leg_ids_f")
    b4=$(_gai_oc_sum_child_bytes "$db" "part" "$leg_ids_f")
  fi
  row_b=$(( b1 + b2 + b3 + b4 ))

  _GAI_OC_SEL_COUNT=$(( v2_cnt + leg_only_cnt ))
  _GAI_OC_SEL_FREE="$free_bytes"
  _GAI_OC_SEL_EST=$(( free_bytes + row_b ))
  rm -f -- "$v2_ids_f" 2>/dev/null || true
  return 0
}

_gai_oc_scan() {
  local home="${1:-}" os="${2:-Linux}" days="${3:-7}" db rc est_pretty free_pretty
  [ -n "$home" ] || return 0
  [ -n "${CLEANUP_DIR:-}" ] && [ -d "$CLEANUP_DIR" ] || return 0
  db=$(_gai_oc_db_path "$home" "$os") || return 0
  _gai_oc_preflight "$db"
  rc=$?
  if [ "$rc" -eq 2 ]; then
    return 0
  elif [ "$rc" -ne 0 ]; then
    if [ "${_GAI_OC_SKIP_RUNNING:-0}" -eq 1 ]; then
      _gai_oc_write_info "skip_running" "$db" 0 0 0 ""
    else
      _gai_oc_write_info "skip" "$db" 0 0 0 "  OpenCode: bỏ qua (${_GAI_OC_SKIP_REASON})"
    fi
    return 0
  fi
  if ! _gai_oc_compute_selection "$db" "$days"; then
    _gai_oc_write_info "skip" "$db" 0 0 0 "  OpenCode: bỏ qua (không đọc được cơ sở dữ liệu)"
    return 0
  fi
  if [ "${_GAI_OC_SEL_COUNT:-0}" -gt 0 ]; then
    est_pretty=$(format_bytes "$_GAI_OC_SEL_EST")
    _gai_mark_has_chats
    _gai_oc_write_info "clean" "$db" "$_GAI_OC_SEL_COUNT" "$_GAI_OC_SEL_EST" "$_GAI_OC_SEL_FREE" \
      "  OpenCode: ${_GAI_OC_SEL_COUNT} đoạn chat cũ hơn ${days} ngày, ước tính giải phóng ${est_pretty}"
  elif [ "${_GAI_OC_SEL_FREE:-0}" -ge "$_GAI_OC_COMPACT_MIN_BYTES" ]; then
    free_pretty=$(format_bytes "$_GAI_OC_SEL_FREE")
    _gai_oc_write_info "compact" "$db" 0 "$_GAI_OC_SEL_FREE" "$_GAI_OC_SEL_FREE" \
      "  OpenCode: không có đoạn chat cũ hơn ${days} ngày, nhưng còn ${free_pretty} trang trống có thể nén (VACUUM)"
  else
    _gai_oc_write_info "none" "$db" 0 0 "$_GAI_OC_SEL_FREE" ""
  fi
  return 0
}

group_ai_opencode_lines() {
  local line
  line=$(_gai_oc_read_info_key "line" 2>/dev/null) || return 0
  if [ -n "$line" ]; then
    printf '%s\n' "$line"
  fi
  return 0
}

group_ai_opencode_has_work() {
  local mode
  mode=$(_gai_oc_read_info_key "mode" 2>/dev/null) || return 1
  [ "$mode" = "clean" ] || [ "$mode" = "compact" ]
}

group_ai_opencode_prompt_info() {
  local mode est
  mode=$(_gai_oc_read_info_key "mode" 2>/dev/null) || return 1
  case "$mode" in
    clean|compact)
      est=$(_gai_oc_read_info_key "est_bytes" 2>/dev/null) || est=0
      printf '%s\t%s\n' "$mode" "$(format_bytes "$est")"
      return 0
      ;;
  esac
  return 1
}

_gai_oc_log() {
  local line="${1:-}"
  if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ]; then
    report_result_append "$line" || true
  fi
  printf '%s\n' "$line"
  return 0
}

_gai_oc_clean() {
  local mode db days rc help_out timeout_s before_b after_b freed_b
  local v2_roots_f v2_mem_f leg_ids_f failed_ids_f id del_ok=0 del_fail=0
  local r m sqlf first skip_id
  mode=$(_gai_oc_read_info_key "mode" 2>/dev/null) || return 0
  [ "$mode" = "clean" ] || [ "$mode" = "compact" ] || return 0
  db=$(_gai_oc_read_info_key "db" 2>/dev/null) || return 0
  days=$(_gai_days)
  timeout_s="${_GAI_OC_CMD_TIMEOUT:-60}"

  _gai_oc_preflight "$db"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    CLEAN_SKIP_COUNT=$(( ${CLEAN_SKIP_COUNT:-0} + 1 ))
    if [ "${_GAI_OC_SKIP_RUNNING:-0}" -eq 1 ]; then
      _gai_oc_log "  [BỎ QUA - ĐANG CHẠY] OpenCode: opencode.db"
    else
      _gai_oc_log "  [BỎ QUA] OpenCode: ${_GAI_OC_SKIP_REASON}"
    fi
    return 0
  fi

  # Kiểm tra --standalone chỉ ở bước dọn (không gọi opencode lúc quét/xem trước)
  help_out=$(_gai_oc_run_with_timeout "$timeout_s" opencode --standalone session delete --help 2>&1)
  rc=$?
  if [ "$rc" -ne 0 ] || ! printf '%s\n' "$help_out" | grep -q -- '--standalone'; then
    CLEAN_SKIP_COUNT=$(( ${CLEAN_SKIP_COUNT:-0} + 1 ))
    _gai_oc_log "  [BỎ QUA] OpenCode: 'session delete --help' không hỗ trợ --standalone"
    return 0
  fi

  if ! _gai_oc_compute_selection "$db" "$days"; then
    CLEAN_ERR_COUNT=$(( ${CLEAN_ERR_COUNT:-0} + 1 ))
    _gai_oc_log "  [LỖI] OpenCode: không đọc lại được cơ sở dữ liệu"
    return 0
  fi

  if [ "${_GAI_OC_SEL_COUNT:-0}" -eq 0 ] && [ "${_GAI_OC_SEL_FREE:-0}" -lt "$_GAI_OC_COMPACT_MIN_BYTES" ]; then
    return 0
  fi

  before_b=$(_gai_oc_total_bytes "$db")
  v2_roots_f="$CLEANUP_DIR/group_ai.oc_v2_roots"
  v2_mem_f="$CLEANUP_DIR/group_ai.oc_v2_members"
  leg_ids_f="$CLEANUP_DIR/group_ai.oc_leg_ids"
  failed_ids_f="$CLEANUP_DIR/group_ai.oc_failed_ids"
  : > "$failed_ids_f"

  # 1) Xóa các root session_v2 bằng lệnh chính thức (giới hạn thời gian, không bao giờ fallback SQL)
  if [ -s "$v2_roots_f" ]; then
    while IFS= read -r id; do
      [ -n "$id" ] || continue
      if ! _gai_oc_valid_id "$id"; then
        CLEAN_SKIP_COUNT=$(( ${CLEAN_SKIP_COUNT:-0} + 1 ))
        _gai_oc_log "  [BỎ QUA] OpenCode: id không hợp lệ"
        continue
      fi
      if _gai_oc_run_with_timeout "$timeout_s" opencode --standalone session delete "$id" >/dev/null 2>&1; then
        del_ok=$((del_ok + 1))
      else
        del_fail=$((del_fail + 1))
        CLEAN_ERR_COUNT=$(( ${CLEAN_ERR_COUNT:-0} + 1 ))
        _gai_oc_log "  [LỖI] OpenCode: không xóa được $id"
        if [ -s "$v2_mem_f" ]; then
          while IFS=$'\t' read -r r m; do
            [ "$r" = "$id" ] && printf '%s\n' "$m" >> "$failed_ids_f"
          done < "$v2_mem_f"
        else
          printf '%s\n' "$id" >> "$failed_ids_f"
        fi
      fi
    done < "$v2_roots_f"
  fi

  # 2) Kiểm tra lại OpenCode đang chạy trước bước SQL legacy
  if _gai_agent_is_running opencode; then
    CLEAN_SKIP_COUNT=$(( ${CLEAN_SKIP_COUNT:-0} + 1 ))
    _gai_oc_log "  [BỎ QUA - ĐANG CHẠY] OpenCode bắt đầu chạy trước bước xóa SQL legacy"
    rm -f -- "$failed_ids_f" 2>/dev/null || true
    return 0
  fi

  if [ -f "$CLEANUP_DIR/group_ai.oc_has_legacy" ] && [ -s "$leg_ids_f" ]; then
    sqlf=$(mktemp "${CLEANUP_DIR:-/tmp}/gai_oc_leg.XXXXXX") || sqlf=""
    if [ -n "$sqlf" ]; then
      {
        printf 'PRAGMA foreign_keys=ON;\n'
        printf 'BEGIN IMMEDIATE;\n'
        printf 'DELETE FROM session WHERE id IN ('
        first=1
        while IFS= read -r id; do
          [ -n "$id" ] || continue
          _gai_oc_valid_id "$id" || continue
          skip_id=0
          if [ -s "$failed_ids_f" ] && grep -Fxq -e "$id" "$failed_ids_f" 2>/dev/null; then
            skip_id=1
          fi
          [ "$skip_id" -eq 0 ] || continue
          if [ "$first" -eq 1 ]; then
            printf "'%s'" "$id"
            first=0
          else
            printf ",'%s'" "$id"
          fi
        done < "$leg_ids_f"
        printf ');\nCOMMIT;\n'
      } > "$sqlf"
      if [ "$first" -eq 0 ]; then
        if ! _gai_oc_sql_rw "$db" "$(cat "$sqlf")" >/dev/null 2>&1; then
          CLEAN_ERR_COUNT=$(( ${CLEAN_ERR_COUNT:-0} + 1 ))
          _gai_oc_log "  [LỖI] OpenCode: lỗi hoặc bị khóa khi xóa dòng legacy"
          rm -f -- "$sqlf" "$failed_ids_f" 2>/dev/null || true
          return 0
        fi
      fi
      rm -f -- "$sqlf" 2>/dev/null || true
    fi
  fi
  rm -f -- "$failed_ids_f" 2>/dev/null || true

  # 3) Kiểm tra lại OpenCode đang chạy trước bước checkpoint + VACUUM
  if _gai_agent_is_running opencode; then
    CLEAN_SKIP_COUNT=$(( ${CLEAN_SKIP_COUNT:-0} + 1 ))
    _gai_oc_log "  [BỎ QUA - ĐANG CHẠY] OpenCode bắt đầu chạy trước bước VACUUM"
    return 0
  fi

  if ! _gai_oc_sql_rw "$db" "PRAGMA wal_checkpoint(TRUNCATE); VACUUM;" >/dev/null 2>&1; then
    CLEAN_ERR_COUNT=$(( ${CLEAN_ERR_COUNT:-0} + 1 ))
    _gai_oc_log "  [LỖI] OpenCode: lỗi hoặc bị khóa khi nén (VACUUM)"
    return 0
  fi

  after_b=$(_gai_oc_total_bytes "$db")
  freed_b=0
  if [ "$before_b" -gt "$after_b" ]; then
    freed_b=$(( before_b - after_b ))
  fi
  CLEAN_FREED=$(( ${CLEAN_FREED:-0} + freed_b ))
  if [ "${_GAI_OC_SEL_COUNT:-0}" -gt 0 ]; then
    CLEAN_DEL_COUNT=$(( ${CLEAN_DEL_COUNT:-0} + del_ok ))
    _gai_oc_log "  [ĐÃ DỌN] OpenCode: đã xóa ${del_ok} đoạn chat (lỗi ${del_fail}), giải phóng thực tế $(format_bytes "$freed_b")"
  else
    CLEAN_DEL_COUNT=$(( ${CLEAN_DEL_COUNT:-0} + 1 ))
    _gai_oc_log "  [ĐÃ NÉN] OpenCode: giải phóng thực tế $(format_bytes "$freed_b")"
  fi
  return 0
}
