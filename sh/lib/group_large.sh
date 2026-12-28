# shellcheck shell=bash
# Nhóm 8: liệt kê dữ liệu lớn đã định danh; chỉ xóa mục người dùng chọn.

_GL_HOMES_CACHE=""
_GL_INSTALLED_CACHE=""
GROUP_LARGE_UNREADABLE=0
GROUP_LARGE_UNREADABLE_PATHS=""

group_large_unreadable_reset() {
  GROUP_LARGE_UNREADABLE=0
  GROUP_LARGE_UNREADABLE_PATHS=""
  if [ -n "${CLEANUP_DIR:-}" ] && [ -d "$CLEANUP_DIR" ]; then
    rm -f -- "$CLEANUP_DIR/group_large.unreadable" 2>/dev/null || true
  fi
}

_group_large_unreadable_add() {
  local p="${1:-}"
  local nl=$'\n'
  local f=""
  [ -n "$p" ] || return 0
  is_bad_path "$p" && return 0
  if [ -n "${CLEANUP_DIR:-}" ] && [ -d "$CLEANUP_DIR" ]; then
    f="$CLEANUP_DIR/group_large.unreadable"
    if [ -f "$f" ] && grep -Fxq -e "$p" "$f" 2>/dev/null; then
      GROUP_LARGE_UNREADABLE=1
      return 0
    fi
    printf '%s\n' "$p" >> "$f" 2>/dev/null || true
  fi
  case "${nl}${GROUP_LARGE_UNREADABLE_PATHS}${nl}" in
    *"${nl}${p}${nl}"*) ;;
    *)
      if [ -n "$GROUP_LARGE_UNREADABLE_PATHS" ]; then
        GROUP_LARGE_UNREADABLE_PATHS="${GROUP_LARGE_UNREADABLE_PATHS}${nl}${p}"
      else
        GROUP_LARGE_UNREADABLE_PATHS="$p"
      fi
      ;;
  esac
  GROUP_LARGE_UNREADABLE=1
  return 0
}

group_large_unreadable() {
  if [ "${GROUP_LARGE_UNREADABLE:-0}" = "1" ]; then
    return 0
  fi
  if [ -n "${CLEANUP_DIR:-}" ] && [ -s "$CLEANUP_DIR/group_large.unreadable" ]; then
    return 0
  fi
  return 1
}

group_large_print_unreadable() {
  local include_help="${1:-1}"
  local p found=0
  if [ -n "${CLEANUP_DIR:-}" ] && [ -s "$CLEANUP_DIR/group_large.unreadable" ]; then
    while IFS= read -r p; do
      [ -n "$p" ] || continue
      printf '  Không đọc được: %s\n' "$(sanitize_display "$p")"
      found=1
    done < "$CLEANUP_DIR/group_large.unreadable"
  elif [ -n "${GROUP_LARGE_UNREADABLE_PATHS:-}" ]; then
    while IFS= read -r p; do
      [ -n "$p" ] || continue
      printf '  Không đọc được: %s\n' "$(sanitize_display "$p")"
      found=1
    done <<EOF
$GROUP_LARGE_UNREADABLE_PATHS
EOF
  fi
  if [ "$found" -eq 1 ]; then
    printf '  Tổng có thể thấp hơn thực tế.\n'
    if [ "$include_help" = "1" ]; then
      print_permission_help
    fi
  fi
}

_group_large_home() {
  [ -n "${HOME:-}" ] || return 1
  safe_root_dir "$HOME"
}

_group_large_homes() {
  if [ -n "${_GL_HOMES_CACHE:-}" ]; then
    printf '%s\n' "$_GL_HOMES_CACHE"
    return 0
  fi
  local os="${CLEANUP_OS:-$(uname -s 2>/dev/null)}"
  local cur="" h hc seen="" found=0
  local nl=$'\n'
  cur=$(_group_large_home 2>/dev/null) || cur=""
  if [ -n "$cur" ]; then
    printf '%s\n' "$cur"
    seen="${cur}${nl}"
    found=1
  fi
  if [ "${CLEANUP_ELEVATED:-0}" = "1" ] && command -v _gs_other_users >/dev/null 2>&1; then
    while IFS= read -r h; do
      [ -n "$h" ] || continue
      hc=$(safe_root_dir "$h" 2>/dev/null) || continue
      case "${nl}${seen}" in
        *"${nl}${hc}${nl}"*) continue ;;
      esac
      seen="${seen}${hc}${nl}"
      printf '%s\n' "$hc"
      found=1
    done <<EOF
$(_gs_other_users "$os")
EOF
  fi
  [ "$found" -eq 1 ]
}

_group_large_emit() {
  local p
  for p in "$@"; do
    [ -e "$p" ] || [ -L "$p" ] || continue
    is_bad_path "$p" && continue
    printf '%s\n' "$p"
  done
}

_group_large_emit_children() {
  local root="$1"
  local p
  [ -d "$root" ] && [ ! -L "$root" ] || return 0
  path_no_symlink "$root" || return 0
  for p in "$root"/* "$root"/.[!.]* "$root"/..?*; do
    [ -e "$p" ] || [ -L "$p" ] || continue
    [ -d "$p" ] || continue
    is_bad_path "$p" && continue
    printf '%s\n' "$p"
  done
}

_group_large_leftover_table() {
  cat <<'EOF'
cursor|Cursor|com.todesktop.230313mzl4w4u92|Library/Application Support/Cursor
chatgpt-atlas|ChatGPT Atlas|com.openai.atlas|Library/Application Support/com.openai.atlas;Library/Caches/com.openai.atlas
messenger|Messenger|com.facebook.archon.developerID,com.facebook.archon|Library/Application Support/Messenger
zalo|Zalo|com.vng.zalo|Library/Application Support/ZaloData
vscode|Visual Studio Code|com.microsoft.VSCode|Library/Application Support/Code
antigravity|Antigravity|com.google.antigravity|Library/Application Support/Antigravity
discord|Discord|com.hnc.Discord|Library/Application Support/discord
slack|Slack|com.tinyspeck.slackmacgap|Library/Application Support/Slack
tft|Teamfight Tactics|com.riotgames.league.teamfighttactics,com.riotgames.league.teamfighttacticsvn|@tft-containers
EOF
}

_group_large_lower() {
  printf '%s' "${1:-}" | LC_ALL=C tr 'A-Z' 'a-z'
}

_group_large_leftover_name() {
  local target="${1:-}"
  local key name ids rels
  [ -n "$target" ] || return 1
  while IFS='|' read -r key name ids rels; do
    if [ "$key" = "$target" ]; then
      printf '%s\n' "$name"
      return 0
    fi
  done <<EOF
$(_group_large_leftover_table)
EOF
  return 1
}

_group_large_app_dirs() {
  local home
  printf '%s\n' '/Applications'
  while IFS= read -r home; do
    [ -n "$home" ] || continue
    printf '%s/Applications\n' "$home"
  done <<EOF
$(_group_large_homes)
EOF
}

_group_large_mdfind_query() {
  local query="${1:-}"
  [ -n "$query" ] || return 1
  command -v mdfind >/dev/null 2>&1 || return 1
  mdfind "$query"
}

_group_large_plutil_bundle_id() {
  local plist="${1:-}"
  [ -n "$plist" ] || return 1
  command -v plutil >/dev/null 2>&1 || return 1
  plutil -extract CFBundleIdentifier raw -o - "$plist" 2>/dev/null
}

_group_large_tft_has_marker() {
  local container="${1:-}"
  local pf
  [ -d "$container" ] && [ ! -L "$container" ] || return 1
  [ -d "$container/Data/Library/Preferences" ] && [ ! -L "$container/Data/Library/Preferences" ] || return 1
  for pf in "$container/Data/Library/Preferences/"com.riotgames.league.teamfighttactics*.plist; do
    [ -f "$pf" ] && [ ! -L "$pf" ] && return 0
  done
  return 1
}

_group_large_read_app_bundle_ids() {
  local app_path="${1:-}"
  local bid wapp found_wrapper=0
  if [ -f "$app_path/Contents/Info.plist" ]; then
    bid=$(_group_large_plutil_bundle_id "$app_path/Contents/Info.plist") || return 1
    [ -n "$bid" ] || return 1
    printf '%s\n' "$(_group_large_lower "$bid")"
    return 0
  fi
  if [ -d "$app_path/Wrapper" ]; then
    ls -A "$app_path/Wrapper" >/dev/null 2>&1 || return 1
    for wapp in "$app_path/Wrapper/"*.app; do
      [ -e "$wapp" ] || [ -L "$wapp" ] || continue
      [ -d "$wapp" ] || continue
      found_wrapper=1
      if [ -f "$wapp/Info.plist" ]; then
        bid=$(_group_large_plutil_bundle_id "$wapp/Info.plist") || return 1
        [ -n "$bid" ] || return 1
        printf '%s\n' "$(_group_large_lower "$bid")"
      else
        return 1
      fi
    done
    [ "$found_wrapper" -eq 1 ] && return 0
    return 1
  fi
  return 1
}

_group_large_leftover_state_compute() {
  local target_key="${1:-}"
  local os="${CLEANUP_OS:-$(uname -s 2>/dev/null)}"
  local nl=$'\n'
  local app_dir entry sub app_path base name_l ids_out bid_l
  local seen_names="$nl" seen_ids="$nl"
  local canary_out mout installed_keys=""
  local key name ids rels id_rest cur_id is_inst

  [ "$os" = "Darwin" ] || { printf 'unknown\n'; return 0; }
  command -v plutil >/dev/null 2>&1 || { printf 'unknown\n'; return 0; }

  while IFS= read -r app_dir; do
    [ -n "$app_dir" ] || continue
    if [ ! -e "$app_dir" ] && [ ! -L "$app_dir" ]; then
      if [ "$app_dir" = "/Applications" ]; then
        printf 'unknown\n'
        return 0
      fi
      continue
    fi
    if [ ! -d "$app_dir" ]; then
      printf 'unknown\n'
      return 0
    fi
    if ! ls -A "$app_dir" >/dev/null 2>&1; then
      printf 'unknown\n'
      return 0
    fi
    for entry in "$app_dir/"*; do
      [ -e "$entry" ] || [ -L "$entry" ] || continue
      case "$entry" in
        *.app)
          if [ -L "$entry" ] && [ ! -e "$entry" ]; then
            base=$(basename "$entry")
            name_l=$(_group_large_lower "${base%.app}")
            seen_names="${seen_names}${name_l}${nl}"
            printf 'unknown\n'
            return 0
          fi
          [ -d "$entry" ] || continue
          base=$(basename "$entry")
          name_l=$(_group_large_lower "${base%.app}")
          seen_names="${seen_names}${name_l}${nl}"
          ids_out=$(_group_large_read_app_bundle_ids "$entry") || {
            printf 'unknown\n'
            return 0
          }
          while IFS= read -r bid_l; do
            [ -n "$bid_l" ] || continue
            seen_ids="${seen_ids}${bid_l}${nl}"
          done <<EOF
$ids_out
EOF
          ;;
        *)
          if [ -L "$entry" ] && [ ! -e "$entry" ]; then
            printf 'unknown\n'
            return 0
          fi
          [ -d "$entry" ] || continue
          if ! ls -A "$entry" >/dev/null 2>&1; then
            printf 'unknown\n'
            return 0
          fi
          for sub in "$entry/"*.app; do
            [ -e "$sub" ] || [ -L "$sub" ] || continue
            if [ -L "$sub" ] && [ ! -e "$sub" ]; then
              base=$(basename "$sub")
              name_l=$(_group_large_lower "${base%.app}")
              seen_names="${seen_names}${name_l}${nl}"
              printf 'unknown\n'
              return 0
            fi
            [ -d "$sub" ] || continue
            base=$(basename "$sub")
            name_l=$(_group_large_lower "${base%.app}")
            seen_names="${seen_names}${name_l}${nl}"
            ids_out=$(_group_large_read_app_bundle_ids "$sub") || {
              printf 'unknown\n'
              return 0
            }
            while IFS= read -r bid_l; do
              [ -n "$bid_l" ] || continue
              seen_ids="${seen_ids}${bid_l}${nl}"
            done <<EOF
$ids_out
EOF
          done
          ;;
      esac
    done
  done <<EOF
$(_group_large_app_dirs)
EOF

  canary_out=$(_group_large_mdfind_query 'kMDItemCFBundleIdentifier == "com.apple.finder"' 2>/dev/null) || {
    printf 'unknown\n'
    return 0
  }
  [ -n "$canary_out" ] || {
    printf 'unknown\n'
    return 0
  }

  while IFS='|' read -r key name ids rels; do
    [ -n "$key" ] || continue
    if [ -n "$target_key" ] && [ "$key" != "$target_key" ]; then
      continue
    fi
    is_inst=0
    name_l=$(_group_large_lower "$name")
    case "$seen_names" in
      *"${nl}${name_l}${nl}"*) is_inst=1 ;;
    esac
    if [ "$is_inst" -eq 0 ]; then
      id_rest="$ids"
      while [ -n "$id_rest" ]; do
        case "$id_rest" in
          *,*)
            cur_id="${id_rest%%,*}"
            id_rest="${id_rest#*,}"
            ;;
          *)
            cur_id="$id_rest"
            id_rest=""
            ;;
        esac
        bid_l=$(_group_large_lower "$cur_id")
        case "$seen_ids" in
          *"${nl}${bid_l}${nl}"*)
            is_inst=1
            break
            ;;
        esac
      done
    fi
    if [ "$is_inst" -eq 0 ]; then
      id_rest="$ids"
      while [ -n "$id_rest" ]; do
        case "$id_rest" in
          *,*)
            cur_id="${id_rest%%,*}"
            id_rest="${id_rest#*,}"
            ;;
          *)
            cur_id="$id_rest"
            id_rest=""
            ;;
        esac
        mout=$(_group_large_mdfind_query "kMDItemCFBundleIdentifier == \"$cur_id\"" 2>/dev/null) || {
          printf 'unknown\n'
          return 0
        }
        if [ -n "$mout" ]; then
          is_inst=1
          break
        fi
      done
    fi
    if [ "$is_inst" -eq 1 ]; then
      installed_keys="${installed_keys}${key}${nl}"
    fi
  done <<EOF
$(_group_large_leftover_table)
EOF

  printf 'ok\n%s' "$installed_keys"
}

_group_large_leftover_app_absent() {
  local target_key="${1:-}"
  local nl=$'\n'
  local state first_line
  [ -n "$target_key" ] || return 1
  if [ -n "${_GL_INSTALLED_CACHE:-}" ]; then
    state="$_GL_INSTALLED_CACHE"
  else
    state=$(_group_large_leftover_state_compute "$target_key") || return 1
  fi
  first_line="${state%%$nl*}"
  [ "$first_line" = "ok" ] || return 1
  case "${state}${nl}" in
    *"${nl}${target_key}${nl}"*) return 1 ;;
  esac
  return 0
}

_group_large_leftover_candidates_for_home() {
  local home="${1:-}"
  local key name ids rels rest rel container nb
  [ -n "$home" ] || return 0
  while IFS='|' read -r key name ids rels; do
    [ -n "$key" ] || continue
    _group_large_leftover_app_absent "$key" || continue
    if [ "$rels" = "@tft-containers" ]; then
      if [ -d "$home/Library/Containers" ] && [ ! -L "$home/Library/Containers" ]; then
        for container in "$home/Library/Containers/"*; do
          [ -e "$container" ] || [ -L "$container" ] || continue
          [ -d "$container" ] && [ ! -L "$container" ] || continue
          nb="$container/Data/Library/Application Support/NoBackup"
          [ -e "$nb" ] || [ -L "$nb" ] || continue
          _group_large_tft_has_marker "$container" || continue
          _group_large_emit "$nb"
        done
      fi
    else
      rest="$rels"
      while [ -n "$rest" ]; do
        case "$rest" in
          *\;*)
            rel="${rest%%;*}"
            rest="${rest#*;}"
            ;;
          *)
            rel="$rest"
            rest=""
            ;;
        esac
        [ -n "$rel" ] || continue
        _group_large_emit "$home/$rel"
      done
    fi
  done <<EOF
$(_group_large_leftover_table)
EOF
}

_group_large_leftover_category_in_home() {
  local home="${1:-}"
  local p="${2:-}"
  local os="${CLEANUP_OS:-$(uname -s 2>/dev/null)}"
  local key name ids rels rest rel cid
  [ "$os" = "Darwin" ] || return 1
  [ -n "$home" ] && [ -n "$p" ] || return 1
  while IFS='|' read -r key name ids rels; do
    [ -n "$key" ] || continue
    if [ "$rels" = "@tft-containers" ]; then
      case "$p" in
        "$home/Library/Containers/"*"/Data/Library/Application Support/NoBackup")
          cid="${p#"$home/Library/Containers/"}"
          cid="${cid%"/Data/Library/Application Support/NoBackup"}"
          case "$cid" in
            ''|*/*|.|..) continue ;;
          esac
          if _group_large_tft_has_marker "$home/Library/Containers/$cid"; then
            printf 'leftover:%s\n' "$key"
            return 0
          fi
          ;;
      esac
    else
      rest="$rels"
      while [ -n "$rest" ]; do
        case "$rest" in
          *\;*)
            rel="${rest%%;*}"
            rest="${rest#*;}"
            ;;
          *)
            rel="$rest"
            rest=""
            ;;
        esac
        [ -n "$rel" ] || continue
        if [ "$p" = "$home/$rel" ]; then
          printf 'leftover:%s\n' "$key"
          return 0
        fi
      done
    fi
  done <<EOF
$(_group_large_leftover_table)
EOF
  return 1
}

_group_large_candidates_for_home() {
  local home="${1:-}"
  local os
  [ -n "$home" ] || return 0
  os="${CLEANUP_OS:-$(uname -s 2>/dev/null)}"
  case "$os" in
    Darwin)
      _group_large_emit "$home/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"
      _group_large_emit "$home/Library/Parallels/Downloads/"*.iso "$home/Library/iTunes/iPhone Software Updates/"*.ipsw
      _group_large_emit_children "$home/.gemini/antigravity-ide/browser_recordings"
      _group_large_emit_children "$home/.gemini/antigravity/browser_recordings"
      _group_large_emit "$home/Library/Caches/ms-playwright" "$home/Library/Caches/ms-playwright-go" "$home/Library/Caches/Cypress" "$home/.cache/puppeteer"
      _group_large_emit "$home/Library/Application Support/Google/Chrome/OptGuideOnDeviceModel"
      _group_large_emit "$home/.cache/huggingface/hub" "$home/.ollama/models"
      _group_large_emit "$home/Library/Developer/Xcode/DerivedData" "$home/Library/Developer/Xcode/iOS DeviceSupport" "$home/Library/Developer/CoreSimulator/Caches"
      _group_large_leftover_candidates_for_home "$home"
      ;;
    Linux)
      _group_large_emit "$home/.docker/desktop/vms/0/data/Docker.raw"
      _group_large_emit_children "$home/.gemini/antigravity-ide/browser_recordings"
      _group_large_emit_children "$home/.gemini/antigravity/browser_recordings"
      _group_large_emit "$home/.cache/ms-playwright" "$home/.cache/ms-playwright-go" "$home/.cache/Cypress" "$home/.cache/puppeteer"
      _group_large_emit "$home/.config/google-chrome/OptGuideOnDeviceModel"
      _group_large_emit "$home/.cache/huggingface/hub" "$home/.ollama/models"
      ;;
  esac
}

_group_large_candidates() {
  local home
  while IFS= read -r home; do
    [ -n "$home" ] || continue
    _group_large_candidates_for_home "$home"
  done <<EOF
$(_group_large_homes)
EOF
}

_group_large_is_candidate_in_home() {
  local home="${1:-}"
  local p="${2:-}"
  local candidate cat
  [ -n "$home" ] && [ -n "$p" ] || return 1
  if cat=$(_group_large_leftover_category_in_home "$home" "$p"); then
    case "$cat" in
      leftover:*)
        _group_large_leftover_app_absent "${cat#leftover:}" || return 1
        [ -e "$p" ] || [ -L "$p" ] || return 1
        is_bad_path "$p" && return 1
        return 0
        ;;
    esac
  fi
  while IFS= read -r candidate; do
    [ "$candidate" = "$p" ] && return 0
  done <<EOF
$(_group_large_candidates_for_home "$home")
EOF
  return 1
}

_group_large_is_candidate() {
  local p="${1:-}"
  local home
  [ -n "$p" ] || return 1
  home=$(_group_large_owner_home "$p") || return 1
  _group_large_is_candidate_in_home "$home" "$p"
}

_group_large_forbidden_name() {
  local name
  name=$(basename "${1:-}") || return 1
  case "$name" in
    [Pp][Ee][Nn][Dd][Ii][Nn][Gg]|*[Cc][Oo][Nn][Ff][Ii][Gg]*|*[Aa][Uu][Tt][Hh]*|*[Cc][Rr][Ee][Dd][Ee][Nn][Tt][Ii][Aa][Ll][Ss]*)
      return 0
      ;;
  esac
  return 1
}

_group_large_category_in_home() {
  local home="${1:-}"
  local p="${2:-}"
  [ -n "$home" ] && [ -n "$p" ] || return 1
  case "$p" in
    "$home/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"|"$home/.docker/desktop/vms/0/data/Docker.raw")
      printf 'docker\n'
      ;;
    "$home/Library/Parallels/Downloads/"*.iso|"$home/Library/iTunes/iPhone Software Updates/"*.ipsw)
      printf 'os-images\n'
      ;;
    "$home/.gemini/antigravity-ide/browser_recordings/"*|"$home/.gemini/antigravity/browser_recordings/"*)
      printf 'recordings\n'
      ;;
    "$home/Library/Caches/ms-playwright"|"$home/Library/Caches/ms-playwright-go"|"$home/Library/Caches/Cypress"|"$home/.cache/ms-playwright"|"$home/.cache/ms-playwright-go"|"$home/.cache/Cypress"|"$home/.cache/puppeteer")
      printf 'test-browsers\n'
      ;;
    "$home/Library/Application Support/Google/Chrome/OptGuideOnDeviceModel"|"$home/.config/google-chrome/OptGuideOnDeviceModel")
      printf 'chrome-model\n'
      ;;
    "$home/.cache/huggingface/hub")
      printf 'ai-models\n'
      ;;
    "$home/.ollama/models")
      printf 'ollama-models\n'
      ;;
    "$home/Library/Developer/Xcode/DerivedData"|"$home/Library/Developer/Xcode/iOS DeviceSupport"|"$home/Library/Developer/CoreSimulator/Caches")
      printf 'xcode\n'
      ;;
    *)
      _group_large_leftover_category_in_home "$home" "$p"
      ;;
  esac
}

_group_large_owner_home() {
  local p="${1:-}"
  local home
  [ -n "$p" ] || return 1
  while IFS= read -r home; do
    [ -n "$home" ] || continue
    if _group_large_category_in_home "$home" "$p" >/dev/null; then
      printf '%s\n' "$home"
      return 0
    fi
  done <<EOF
$(_group_large_homes)
EOF
  return 1
}

_group_large_category() {
  local p="${1:-}"
  local home
  home=$(_group_large_owner_home "$p") || return 1
  _group_large_category_in_home "$home" "$p"
}

group_large_allowed() {
  local p="${1:-}"
  local home category
  [ -n "$p" ] || return 1
  case "$p" in
    /*) ;;
    *) return 1 ;;
  esac
  is_bad_path "$p" && return 1
  path_no_symlink "$p" || return 1
  [ -e "$p" ] || [ -L "$p" ] || return 1
  [ ! -L "$p" ] || return 1
  home=$(_group_large_owner_home "$p") || return 1
  _group_large_is_candidate_in_home "$home" "$p" || return 1
  _group_large_forbidden_name "$p" && return 1
  path_same_fs "$home" "$p" || return 1
  if [ -d "$p" ]; then
    is_project_dir "$p" && return 1
    _tree_has_mount_point "$p" && return 1
  elif [ ! -f "$p" ]; then
    return 1
  fi
  category=$(_group_large_category_in_home "$home" "$p") || return 1
  [ -n "$category" ]
}

group_large_note() {
  local category app_name
  category=$(_group_large_category "${1:-}") || return 1
  case "$category" in
    docker) printf 'Mất VĨNH VIỄN mọi image, container và volume (kể cả database) của Docker Desktop\n' ;;
    os-images) printf 'Bộ cài hệ điều hành, cần thì phải tải lại\n' ;;
    recordings) printf 'Bản ghi trình duyệt của Antigravity, xóa là không xem lại được\n' ;;
    test-browsers) printf 'Trình duyệt kiểm thử, phải cài lại trước khi chạy test\n' ;;
    chrome-model) printf 'Model AI trong Chrome, Chrome có thể tự tải lại\n' ;;
    ai-models|ollama-models) printf 'Model AI đã tải, phải tải lại; model tự tạo sẽ mất\n' ;;
    xcode) printf 'Dữ liệu build của Xcode, tự tạo lại khi build\n' ;;
    leftover:*)
      app_name=$(_group_large_leftover_name "${category#leftover:}") || return 1
      printf '%s đã gỡ cài đặt; dữ liệu cục bộ như cài đặt, lịch sử, tin nhắn hoặc file chưa lưu sẽ mất vĩnh viễn\n' "$app_name"
      ;;
    *) return 1 ;;
  esac
}

_group_large_pgrep() {
  local mode="$1"
  local pattern="$2"
  local rc
  if ! command -v pgrep >/dev/null 2>&1; then
    return 0
  fi
  pgrep "$mode" "$pattern" >/dev/null 2>&1
  rc=$?
  [ "$rc" -eq 1 ] && return 1
  return 0
}

group_large_blocked() {
  local p="${1:-}"
  local category os app_name
  category=$(_group_large_category "$p") || return 1
  os="${CLEANUP_OS:-$(uname -s 2>/dev/null)}"
  case "$category:$os" in
    docker:Darwin) _group_large_pgrep -f 'Docker\.app/Contents/MacOS/|com\.docker\.backend' ;;
    docker:Linux) _group_large_pgrep -f 'com\.docker\.backend' ;;
    recordings:Darwin) _group_large_pgrep -f 'Antigravity( IDE)?\.app/Contents/MacOS/' ;;
    recordings:Linux) _group_large_pgrep -x antigravity ;;
    chrome-model:Darwin) _group_large_pgrep -f 'Google Chrome\.app/Contents/MacOS/Google Chrome' ;;
    chrome-model:Linux) _group_large_pgrep -x chrome ;;
    xcode:Darwin) _group_large_pgrep -f 'Xcode\.app/Contents/MacOS/Xcode' ;;
    ollama-models:Darwin)
      _group_large_pgrep -x ollama && return 0
      _group_large_pgrep -f 'Ollama\.app/Contents/MacOS/' && return 0
      return 1
      ;;
    ollama-models:Linux) _group_large_pgrep -x ollama ;;
    leftover:*:Darwin)
      app_name=$(_group_large_leftover_name "${category#leftover:}") || return 0
      _group_large_pgrep -f "${app_name}\\.app/Contents/"
      ;;
    *) return 1 ;;
  esac
}

_group_large_min_bytes() {
  local value="${CLEANUP_LARGE_MIN_BYTES:-104857600}"
  case "$value" in
    ''|*[!0-9]*) value=104857600 ;;
  esac
  while [ "${value#0}" != "$value" ]; do
    value="${value#0}"
  done
  [ -n "$value" ] || value=0
  if [ "${#value}" -gt 18 ]; then
    value=104857600
  fi
  printf '%s\n' "$((10#$value))"
}

_group_large_check_glob_parent() {
  local root="${1:-}"
  local home="${2:-}"
  [ -n "$root" ] && [ -n "$home" ] || return 0
  [ -d "$root" ] || return 0
  [ ! -L "$root" ] || return 0
  is_bad_path "$root" && return 0
  path_no_symlink "$root" || return 0
  path_same_fs "$home" "$root" || return 0
  if ! ls -A "$root" >/dev/null 2>&1; then
    _group_large_unreadable_add "$root"
  fi
  return 0
}

_group_large_check_glob_parents() {
  local os="${CLEANUP_OS:-$(uname -s 2>/dev/null)}"
  local home
  while IFS= read -r home; do
    [ -n "$home" ] || continue
    case "$os" in
      Darwin)
        _group_large_check_glob_parent "$home/Library/Parallels/Downloads" "$home"
        _group_large_check_glob_parent "$home/Library/iTunes/iPhone Software Updates" "$home"
        _group_large_check_glob_parent "$home/.gemini/antigravity-ide/browser_recordings" "$home"
        _group_large_check_glob_parent "$home/.gemini/antigravity/browser_recordings" "$home"
        ;;
      Linux)
        _group_large_check_glob_parent "$home/.gemini/antigravity-ide/browser_recordings" "$home"
        _group_large_check_glob_parent "$home/.gemini/antigravity/browser_recordings" "$home"
        ;;
    esac
  done <<EOF
$(_group_large_homes)
EOF
  return 0
}

_group_large_dir_unreadable() {
  local p="${1:-}"
  local home d1 d2
  [ -n "$p" ] && [ -d "$p" ] && [ ! -L "$p" ] || return 1
  is_bad_path "$p" && return 1
  path_no_symlink "$p" || return 1
  home=$(_group_large_owner_home "$p") || return 1
  _group_large_forbidden_name "$p" && return 1
  path_same_fs "$home" "$p" || return 1
  is_project_dir "$p" && return 1
  d1=$(path_device_id "$p" 2>/dev/null) || return 1
  d2=$(path_device_id "$(dirname "$p")" 2>/dev/null) || return 1
  if [ -n "$d1" ] && [ -n "$d2" ] && [ "$d1" != "$d2" ]; then
    return 1
  fi
  if ! ls -A "$p" >/dev/null 2>&1; then
    return 0
  fi
  return 1
}

_group_large_du_only_vanished() {
  local err_file="${1:-}"
  local line seen=0
  [ -s "$err_file" ] || return 1
  while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] || continue
    seen=1
    case "$line" in
      *'No such file or directory') ;;
      *) return 1 ;;
    esac
  done < "$err_file"
  [ "$seen" -eq 1 ]
}

group_large_scan() {
  local _GL_HOMES_CACHE="" _GL_INSTALLED_CACHE="" os min_bytes raw sorted du_err tab p kind size du_out du_rc
  group_large_unreadable_reset
  [ -d "${CLEANUP_DIR:-}" ] || return 1
  [ -f "${MANIFEST:-}" ] && [ -f "${PATHS:-}" ] || return 1
  _GL_HOMES_CACHE=$(_group_large_homes) || return 0
  os="${CLEANUP_OS:-$(uname -s 2>/dev/null)}"
  if [ "$os" = "Darwin" ]; then
    _GL_INSTALLED_CACHE=$(_group_large_leftover_state_compute)
  fi
  _group_large_check_glob_parents
  min_bytes=$(_group_large_min_bytes)
  raw="$CLEANUP_DIR/group_large.raw.$$"
  sorted="$CLEANUP_DIR/group_large.sorted.$$"
  du_err="$CLEANUP_DIR/group_large.du.err.$$"
  : > "$raw" || return 1
  tab=$(printf '\t')
  while IFS= read -r p; do
    if [ -d "$p" ] && _group_large_dir_unreadable "$p"; then
      _group_large_unreadable_add "$p"
      continue
    fi
    group_large_allowed "$p" || continue
    if [ -d "$p" ]; then
      kind=dir
      du_out=$(LC_ALL=C du -xsk "$p" 2>"$du_err")
      du_rc=$?
      if [ ! -e "$p" ] && [ ! -L "$p" ]; then
        rm -f -- "$du_err"
        continue
      fi
      if [ "$du_rc" -ne 0 ] && ! _group_large_du_only_vanished "$du_err"; then
        rm -f -- "$du_err"
        _group_large_unreadable_add "$p"
        continue
      fi
      rm -f -- "$du_err"
      size=$(printf '%s\n' "$du_out" | awk '{ print $1 * 1024 }')
      case "$size" in
        ''|*[!0-9]*)
          _group_large_unreadable_add "$p"
          continue
          ;;
      esac
    else
      kind=file
      if ! size=$(path_alloc_bytes "$p"); then
        _group_large_unreadable_add "$p"
        continue
      fi
      case "$size" in
        ''|*[!0-9]*)
          _group_large_unreadable_add "$p"
          continue
          ;;
      esac
    fi
    [ "$size" -ge "$min_bytes" ] || continue
    printf '%s\t%s\t%s\n' "$size" "$kind" "$p" >> "$raw" || return 1
  done <<EOF
$(_group_large_candidates)
EOF
  if [ -s "$raw" ]; then
    LC_ALL=C sort -t "$tab" -k1,1nr -k3,3 "$raw" > "$sorted" || {
      rm -f -- "$raw" "$sorted"
      return 1
    }
    while IFS=$'\t' read -r size kind p; do
      manifest_add 8 "$kind" "$p" || true
    done < "$sorted"
  fi
  rm -f -- "$raw" "$sorted" "$du_err"
  return 0
}

_group_large_print_manifest() {
  local manifest="$1"
  local _GL_HOMES_CACHE=""
  local size kind group p index=0 note suffix
  _GL_HOMES_CACHE=$(_group_large_homes) || true
  while IFS=$'\t' read -r -d '' size kind group p; do
    [ "$group" = "8" ] || continue
    index=$((index + 1))
    note=$(group_large_note "$p") || note=""
    suffix=""
    if group_large_blocked "$p"; then
      suffix=' (đang mở, sẽ được bỏ qua)'
    fi
    printf '  [%s] %s  %s\n' "$index" "$(format_bytes "$size")" "$(sanitize_display "$p")"
    printf '      %s%s\n' "$(sanitize_display "$note")" "$suffix"
  done < "$manifest"
}

_group_large_validate_selection() {
  local input="$1"
  local count="$2"
  local ids_file="$3"
  group_selection_validate "$input" "$count" "$ids_file"
}

_group_large_confirm_allowed() {
  local p="${1:-}"
  group_large_allowed "$p" || return 1
  if group_large_blocked "$p"; then
    return 1
  fi
  return 0
}

_group_large_clean_selected() {
  local selected="$1"
  local _GL_INSTALLED_CACHE=""
  local saved_manifest="$MANIFEST"
  MANIFEST="$selected"
  _clean_group_kind 8 _group_large_confirm_allowed "" "" group_large_blocked
  MANIFEST="$saved_manifest"
}

group_large_menu() {
  local count choice ids_file selected_file size kind group p index total=0 grand_total=0
  local answer free body_file wrote_report=0 has_unr=0
  : > "$MANIFEST"
  : > "$PATHS"
  MANIFEST_COUNT=0
  CLEAN_FREED=0
  group_large_unreadable_reset
  report_reset
  if command -v _spin_start >/dev/null 2>&1; then
    _spin_start 'Đang tìm 1/1: Dữ liệu lớn'
  else
    printf '  [...] Đang tìm 1/1: Dữ liệu lớn...\n'
  fi
  if ! group_large_scan; then
    if command -v _spin_stop >/dev/null 2>&1; then
      _spin_stop 'Đã tìm xong 1/1: Dữ liệu lớn'
    else
      printf '  [✓] Đã tìm xong 1/1: Dữ liệu lớn\n'
    fi
    printf 'Lỗi: không tìm được danh sách dữ liệu lớn.\n' >&2
    return 1
  fi
  if command -v _spin_stop >/dev/null 2>&1; then
    _spin_stop 'Đã tìm xong 1/1: Dữ liệu lớn'
  else
    printf '  [✓] Đã tìm xong 1/1: Dữ liệu lớn\n'
  fi
  printf '[1/1] Dữ liệu lớn\n'
  count=$(manifest_count)
  if group_large_unreadable; then
    has_unr=1
  fi
  if [ "$count" -eq 0 ] && [ "$has_unr" -eq 0 ]; then
    printf 'Không tìm thấy dữ liệu lớn nào.\n'
    return 0
  fi
  body_file="$CLEANUP_DIR/group_large.report"
  : > "$body_file"
  if [ "$count" -gt 0 ]; then
    _group_large_print_manifest "$MANIFEST" > "$body_file"
  fi
  if [ "$has_unr" -eq 1 ]; then
    group_large_print_unreadable >> "$body_file"
  fi
  cat "$body_file"
  grand_total=$(manifest_group_total 8)
  if report_begin; then
    if [ "$count" -eq 0 ] && [ "$has_unr" -eq 1 ]; then
      if report_write_text_file "du-lieu-lon.txt" "DỮ LIỆU LỚN" "" "" "$body_file"; then
        wrote_report=1
      fi
    elif report_write_text_file "du-lieu-lon.txt" "DỮ LIỆU LỚN" "$count" "$(format_bytes "$grand_total")" "$body_file"; then
      wrote_report=1
    fi
  fi
  rm -f -- "$body_file"
  if [ "$wrote_report" -eq 1 ]; then
    printf 'Danh sách chi tiết đã lưu tại: %s\n' "$REPORT_RUN_DIR"
  fi
  if [ "$count" -eq 0 ]; then
    return 0
  fi
  printf 'Nhập số mục cần xóa, cách nhau bằng dấu cách (Enter để hủy): '
  if ! IFS= read -r choice; then
    choice=""
  fi
  if [ -z "$choice" ]; then
    printf 'Đã hủy xóa.\n'
    return 0
  fi
  ids_file="$CLEANUP_DIR/group_large.selection"
  selected_file="$CLEANUP_DIR/group_large.selected"
  if ! _group_large_validate_selection "$choice" "$count" "$ids_file"; then
    printf 'Lựa chọn không hợp lệ.\n'
    return 0
  fi
  : > "$selected_file" || return 1
  index=0
  while IFS=$'\t' read -r -d '' size kind group p; do
    [ "$group" = "8" ] || continue
    index=$((index + 1))
    if grep -Fxq "$index" "$ids_file"; then
      printf '%s\t%s\t%s\t%s\0' "$size" "$kind" "$group" "$p" >> "$selected_file" || return 1
      total=$((total + size))
      printf '  [%s] %s  %s\n' "$index" "$(format_bytes "$size")" "$(sanitize_display "$p")"
    fi
  done < "$MANIFEST"
  printf '  Tổng mục đã chọn: %s\n' "$(format_bytes "$total")"
  printf '%s\n' 'CẢNH BÁO: dữ liệu bị xóa vĩnh viễn, không vào thùng rác.'
  printf 'Gõ XOA để xác nhận: '
  if ! IFS= read -r answer; then
    answer=""
  fi
  if [ "$answer" != "XOA" ]; then
    printf 'Đã hủy xóa.\n'
    return 0
  fi
  printf 'Đang dọn 1/1: Dữ liệu lớn...\n'
  CLEAN_DEL_COUNT=0
  CLEAN_SKIP_COUNT=0
  CLEAN_ERR_COUNT=0
  report_result_begin || true
  if [ "${REPORT_RESULT_ACTIVE:-0}" = "1" ]; then
    report_result_append "[1/1] Dữ liệu lớn" || true
  fi
  _group_large_clean_selected "$selected_file"
  printf '  Đã xóa %s, bỏ qua %s, lỗi %s\n' "${CLEAN_DEL_COUNT:-0}" "${CLEAN_SKIP_COUNT:-0}" "${CLEAN_ERR_COUNT:-0}"
  printf 'Đã giải phóng: %s\n' "$(format_bytes "$CLEAN_FREED")"
  report_result_finish "$CLEAN_FREED"
  disk_info_refresh
  free="${DISK_FREE_BYTES:-0}"
  printf 'Ổ đĩa đang trống: %s\n' "$(format_bytes "$free")"
  return 0
}
