#!/bin/bash
# Kiểm thử dữ liệu còn sót lại của ứng dụng macOS đã gỡ cài đặt (mục 10 / nhóm 8).
set -u

SCRIPT_DIR=$(CDPATH= cd -P "$(dirname "$0")/../.." && pwd -P)
SANDBOX=$(mktemp -d "${TMPDIR:-/tmp}/cleanup-large-leftover-test.XXXXXX") || exit 1
SANDBOX=$(CDPATH= cd -P "$SANDBOX" && pwd -P)

CHMOD_PATHS=""

track_chmod() {
  CHMOD_PATHS="${CHMOD_PATHS}
$1"
}

restore_perms() {
  local p
  [ -n "$CHMOD_PATHS" ] || return 0
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    chmod 755 "$p" 2>/dev/null || true
  done <<EOF
$CHMOD_PATHS
EOF
  CHMOD_PATHS=""
}

cleanup_all() {
  restore_perms
  common_cleanup 2>/dev/null || true
  case "$SANDBOX" in ""|/|"${SCRIPT_DIR}") return ;; esac
  if [ -d "$SANDBOX" ]; then
    chmod -R u+rwx "$SANDBOX" 2>/dev/null || true
    rm -rf -- "$SANDBOX" 2>/dev/null || true
  fi
}
trap cleanup_all EXIT

. "$SCRIPT_DIR/sh/lib/common.sh"
. "$SCRIPT_DIR/sh/lib/disk_info.sh"
. "$SCRIPT_DIR/sh/lib/report.sh"
. "$SCRIPT_DIR/sh/lib/group_large.sh"

report_root() { printf '%s\n' "$CURRENT_REPORTS"; }

PASS_COUNT=0
FAIL_COUNT=0
SKIP_COUNT=0

pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
  printf 'PASS: %s\n' "$1"
}

fail() {
  FAIL_COUNT=$((FAIL_COUNT + 1))
  printf 'FAIL: %s\n' "$1"
}

skip() {
  SKIP_COUNT=$((SKIP_COUNT + 1))
  printf 'SKIP: %s\n' "$1"
}

assert_contains() {
  local label="$1"
  local haystack="$2"
  local needle="$3"
  case "$haystack" in
    *"$needle"*) pass "$label" ;;
    *) fail "$label (missing '$needle')" ;;
  esac
}

assert_not_contains() {
  local label="$1"
  local haystack="$2"
  local needle="$3"
  case "$haystack" in
    *"$needle"*) fail "$label (unexpected '$needle')" ;;
    *) pass "$label" ;;
  esac
}

assert_eq() {
  local label="$1"
  local got="$2"
  local want="$3"
  if [ "$got" = "$want" ]; then
    pass "$label"
  else
    fail "$label (got='$got' want='$want')"
  fi
}

make_file_kb() {
  local path="$1"
  local kb="$2"
  mkdir -p "$(dirname "$path")"
  dd if=/dev/zero of="$path" bs=1024 count="$kb" >/dev/null 2>&1
}

make_app() {
  local app_dir="$1"
  local bundle_id="${2:-}"
  mkdir -p "$app_dir/Contents"
  if [ -n "$bundle_id" ]; then
    cat > "$app_dir/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>${bundle_id}</string>
</dict></plist>
EOF
  fi
}

make_ios_wrapper_app() {
  local app_dir="$1"
  local inner_name="$2"
  local bundle_id="$3"
  mkdir -p "$app_dir/Wrapper/$inner_name.app"
  cat > "$app_dir/Wrapper/$inner_name.app/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>${bundle_id}</string>
</dict></plist>
EOF
}

manifest_has_path() {
  local target="$1"
  local sz kind grp p
  [ -f "$MANIFEST" ] || return 1
  while IFS=$'\t' read -r -d '' sz kind grp p; do
    if [ "$p" = "$target" ]; then
      return 0
    fi
  done < "$MANIFEST"
  return 1
}

# Default stubs: sandboxed /Applications and healthy canary-only mdfind
reset_stubs() {
  _group_large_app_dirs() {
    printf '%s\n' "$FAKE_APPS"
    printf '%s/Applications\n' "$HOME"
  }
  _group_large_mdfind_query() {
    case "${1:-}" in
      *'com.apple.finder'*)
        printf '/System/Library/CoreServices/Finder.app\n'
        return 0
        ;;
      *)
        return 0
        ;;
    esac
  }
  pgrep() { return 1; }
}

new_env() {
  local label="$1"
  local os="${2:-Darwin}"
  restore_perms
  CURRENT_ROOT="$SANDBOX/$label"
  HOME="$CURRENT_ROOT/home"
  TMPDIR="$CURRENT_ROOT/tmp"
  FAKE_APPS="$CURRENT_ROOT/Applications"
  CURRENT_REPORTS="$CURRENT_ROOT/reports"
  mkdir -p "$HOME" "$TMPDIR" "$FAKE_APPS" "$HOME/Applications" "$CURRENT_REPORTS"
  export HOME TMPDIR
  CLEANUP_OS="$os"
  CLEANUP_ELEVATED=0
  CLEANUP_LARGE_MIN_BYTES=1
  _GL_INSTALLED_CACHE=""
  reset_stubs
  common_cleanup 2>/dev/null || true
  common_init || { fail "common_init ($label)"; exit 1; }
  report_reset
  group_large_unreadable_reset
}

make_sandbox_app() {
  local root="$1"
  local fake_apps="$2"
  local os="${3:-Darwin}"
  local min_bytes="${4:-1}"
  mkdir -p "$root/app/sh" "$root/tmp" "$root/reports"
  cp "$SCRIPT_DIR/cleanup.sh" "$root/app/cleanup.sh"
  cp -R "$SCRIPT_DIR/sh/"* "$root/app/sh/"
  chmod +x "$root/app/cleanup.sh"
  awk -v reports_dir="$root/reports" -v os="$os" -v minb="$min_bytes" -v fapps="$fake_apps" '
    /^BANNER=/ {
      print "CLEANUP_ELEVATED=0"
      print "CLEANUP_OS=" os
      print "CLEANUP_LARGE_MIN_BYTES=" minb
      print "report_root() { printf \"%s\\n\" \"" reports_dir "\"; }"
      print "pgrep() { return 1; }"
    }
    /^while :;/ {
      print "_group_large_app_dirs() { printf \"%s\\n\" \"" fapps "\"; printf \"%s/Applications\\n\" \"$HOME\"; }"
      print "_group_large_mdfind_query() { case \"${1:-}\" in *com.apple.finder*) printf \"/System/Library/CoreServices/Finder.app\\n\"; return 0;; *) return 0;; esac; }"
    }
    { print }
  ' "$root/app/cleanup.sh" > "$root/app/cleanup.sh.tmp" && mv "$root/app/cleanup.sh.tmp" "$root/app/cleanup.sh"
  chmod +x "$root/app/cleanup.sh"
}

setup_plutil_stub() {
  if command -v plutil >/dev/null 2>&1; then
    HAS_PLUTIL=1
    return 0
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    HAS_PLUTIL=0
    return 0
  fi
  local stub_dir="$SANDBOX/bin"
  local stub="$stub_dir/plutil"
  mkdir -p "$stub_dir" || {
    HAS_PLUTIL=0
    return 0
  }
  cat > "$stub" <<'EOF'
#!/usr/bin/env python3
import plistlib
import sys

if (
    len(sys.argv) != 7
    or sys.argv[1] != "-extract"
    or sys.argv[2] != "CFBundleIdentifier"
    or sys.argv[3] != "raw"
    or sys.argv[4] != "-o"
    or sys.argv[5] != "-"
):
    sys.exit(1)

plist_path = sys.argv[6]
try:
    with open(plist_path, "rb") as f:
        data = plistlib.load(f)
except Exception:
    sys.exit(1)

if not isinstance(data, dict) or "CFBundleIdentifier" not in data:
    sys.exit(1)

value = data["CFBundleIdentifier"]
if not isinstance(value, str):
    sys.exit(1)

print(value)
EOF
  chmod +x "$stub" || {
    HAS_PLUTIL=0
    return 0
  }
  PATH="$stub_dir:$PATH"
  export PATH
  HAS_PLUTIL=1
}

HAS_PLUTIL=0
setup_plutil_stub

if [ "$HAS_PLUTIL" -eq 1 ]; then

# =========================================================================
# 1. Uninstalled app listed with Vietnamese note (spaces in path)
# =========================================================================
new_env "uninstalled_basic" "Darwin"
CURSOR_DATA="$HOME/Library/Application Support/Cursor"
ATLAS_APP_SUP="$HOME/Library/Application Support/com.openai.atlas"
ATLAS_CACHE="$HOME/Library/Caches/com.openai.atlas"
make_file_kb "$CURSOR_DATA/state.bin" 64
make_file_kb "$ATLAS_APP_SUP/a.bin" 32
make_file_kb "$ATLAS_CACHE/c.bin" 32

group_large_scan
if manifest_has_path "$CURSOR_DATA"; then
  pass "uninstalled Cursor listed"
else
  fail "uninstalled Cursor missing from manifest"
fi
if manifest_has_path "$ATLAS_APP_SUP" && manifest_has_path "$ATLAS_CACHE"; then
  pass "uninstalled ChatGPT Atlas both dirs listed"
else
  fail "uninstalled ChatGPT Atlas dirs missing from manifest"
fi
NOTE=$(group_large_note "$CURSOR_DATA" 2>/dev/null || true)
assert_contains "note names Cursor" "$NOTE" "Cursor"
assert_contains "note says uninstalled" "$NOTE" "đã gỡ cài đặt"
assert_contains "note mentions settings/history/messages/unsaved" "$NOTE" "cài đặt, lịch sử, tin nhắn hoặc file chưa lưu"
assert_contains "note says permanent loss" "$NOTE" "mất vĩnh viễn"

# =========================================================================
# 2. Installed by app name (even with unrelated bundle id)
# =========================================================================
new_env "installed_by_name" "Darwin"
make_app "$FAKE_APPS/Discord.app" "com.example.other"
DISCORD_DATA="$HOME/Library/Application Support/discord"
make_file_kb "$DISCORD_DATA/cache.bin" 64

group_large_scan
if manifest_has_path "$DISCORD_DATA"; then
  fail "installed by name should not be listed"
else
  pass "installed by name excluded"
fi

# =========================================================================
# 3. Installed by bundle id under a different app name (case-insensitive)
# =========================================================================
new_env "installed_by_id" "Darwin"
make_app "$FAKE_APPS/TotallyRenamed.app" "COM.MICROSOFT.VSCODE"
VSCODE_DATA="$HOME/Library/Application Support/Code"
make_file_kb "$VSCODE_DATA/storage.bin" 64

group_large_scan
if manifest_has_path "$VSCODE_DATA"; then
  fail "installed by id (different name, case-insensitive) should not be listed"
else
  pass "installed by id (different name, case-insensitive) excluded"
fi

# =========================================================================
# 4. Installed in /Applications subfolder (one level) and ~/Applications
# =========================================================================
new_env "installed_sub_and_home" "Darwin"
make_app "$FAKE_APPS/Utilities/SlackHelper.app" "com.tinyspeck.slackmacgap"
make_app "$HOME/Applications/MyMessenger.app" "com.facebook.archon"
SLACK_DATA="$HOME/Library/Application Support/Slack"
MSG_DATA="$HOME/Library/Application Support/Messenger"
make_file_kb "$SLACK_DATA/s.bin" 64
make_file_kb "$MSG_DATA/m.bin" 64

group_large_scan
if manifest_has_path "$SLACK_DATA"; then
  fail "installed in subfolder should not be listed"
else
  pass "installed in subfolder excluded"
fi
if manifest_has_path "$MSG_DATA"; then
  fail "installed in ~/Applications should not be listed"
else
  pass "installed in ~/Applications excluded"
fi

# =========================================================================
# 5. Installed as iOS Wrapper/*.app/Info.plist
# =========================================================================
new_env "installed_ios_wrapper" "Darwin"
make_ios_wrapper_app "$FAKE_APPS/TFT.app" "TFTMobile" "com.riotgames.league.teamfighttacticsvn"
TFT_CONTAINER="$HOME/Library/Containers/11111111-2222-3333-4444-555555555555"
TFT_NOBACKUP="$TFT_CONTAINER/Data/Library/Application Support/NoBackup"
make_file_kb "$TFT_CONTAINER/Data/Library/Preferences/com.riotgames.league.teamfighttacticsvn.plist" 1
make_file_kb "$TFT_NOBACKUP/game.pak" 64

group_large_scan
if manifest_has_path "$TFT_NOBACKUP"; then
  fail "iOS Wrapper app should mark TFT as installed"
else
  pass "iOS Wrapper app marks TFT as installed"
fi

# =========================================================================
# 6. Installed ONLY per mdfind
# =========================================================================
new_env "installed_mdfind_only" "Darwin"
ZALO_DATA="$HOME/Library/Application Support/ZaloData"
make_file_kb "$ZALO_DATA/db.bin" 64
_group_large_mdfind_query() {
  case "${1:-}" in
    *'com.apple.finder'*)
      printf '/System/Library/CoreServices/Finder.app\n'
      return 0
      ;;
    *'com.vng.zalo'*)
      printf '/Volumes/External/Zalo.app\n'
      return 0
      ;;
    *)
      return 0
      ;;
  esac
}

group_large_scan
if manifest_has_path "$ZALO_DATA"; then
  fail "mdfind-only app should not be listed"
else
  pass "mdfind-only app excluded"
fi

# =========================================================================
# 7. mdfind missing / failing / canary empty => nothing leftover listed
# =========================================================================
new_env "mdfind_fail_cases" "Darwin"
CURSOR_DATA="$HOME/Library/Application Support/Cursor"
make_file_kb "$CURSOR_DATA/data.bin" 64

# 7a. mdfind returns non-zero (missing/error)
_group_large_mdfind_query() { return 1; }
group_large_scan
assert_eq "mdfind failing: nothing listed" "$(manifest_count)" "0"

# 7b. canary returns empty
_group_large_mdfind_query() { return 0; }
group_large_scan
assert_eq "mdfind canary empty: nothing listed" "$(manifest_count)" "0"

# 7c. mdfind fails on a bundle id query after canary succeeds
_group_large_mdfind_query() {
  case "${1:-}" in
    *'com.apple.finder'*)
      printf '/System/Library/CoreServices/Finder.app\n'
      return 0
      ;;
    *)
      return 2
      ;;
  esac
}
group_large_scan
assert_eq "mdfind id query fails: nothing listed" "$(manifest_count)" "0"

# =========================================================================
# 8. Unreadable app dir or app with unreadable/missing Info.plist => fail closed
# =========================================================================
new_env "app_no_plist" "Darwin"
CURSOR_DATA="$HOME/Library/Application Support/Cursor"
make_file_kb "$CURSOR_DATA/data.bin" 64
make_app "$FAKE_APPS/Broken.app" ""
group_large_scan
assert_eq "app missing Info.plist: fail closed (nothing listed)" "$(manifest_count)" "0"

if [ "$(id -u)" -eq 0 ]; then
  skip "chmod 000 app dir test (running as root)"
else
  new_env "app_dir_unreadable" "Darwin"
  CURSOR_DATA="$HOME/Library/Application Support/Cursor"
  make_file_kb "$CURSOR_DATA/data.bin" 64
  chmod 000 "$FAKE_APPS"
  track_chmod "$FAKE_APPS"
  group_large_scan
  assert_eq "unreadable app dir: fail closed (nothing listed)" "$(manifest_count)" "0"
  restore_perms
fi

# 8b. Dangling *.app symlink at top level => fail closed (nothing listed)
new_env "dangling_app_symlink" "Darwin"
CURSOR_DATA="$HOME/Library/Application Support/Cursor"
SLACK_DATA="$HOME/Library/Application Support/Slack"
make_file_kb "$CURSOR_DATA/data.bin" 64
make_file_kb "$SLACK_DATA/data.bin" 64
ln -s "$CURRENT_ROOT/unmounted/Slack.app" "$FAKE_APPS/Slack.app"
group_large_scan
assert_eq "dangling top-level .app symlink: fail closed (nothing listed)" "$(manifest_count)" "0"

# 8c. Dangling *.app symlink in one-level subfolder => fail closed
new_env "dangling_sub_app_symlink" "Darwin"
CURSOR_DATA="$HOME/Library/Application Support/Cursor"
make_file_kb "$CURSOR_DATA/data.bin" 64
mkdir -p "$FAKE_APPS/Utilities"
ln -s "$CURRENT_ROOT/unmounted/Discord.app" "$FAKE_APPS/Utilities/Discord.app"
group_large_scan
assert_eq "dangling subfolder .app symlink: fail closed (nothing listed)" "$(manifest_count)" "0"

# 8d. Dangling non-.app symlinked folder => fail closed
new_env "dangling_folder_symlink" "Darwin"
CURSOR_DATA="$HOME/Library/Application Support/Cursor"
make_file_kb "$CURSOR_DATA/data.bin" 64
ln -s "$CURRENT_ROOT/unmounted/AppsFolder" "$FAKE_APPS/ExternalApps"
group_large_scan
assert_eq "dangling non-.app folder symlink: fail closed (nothing listed)" "$(manifest_count)" "0"

# 8e. Resolvable symlinked non-.app folder is searched for apps
new_env "resolvable_folder_symlink" "Darwin"
EXT_FOLDER="$CURRENT_ROOT/ext_apps_folder"
make_app "$EXT_FOLDER/MySlack.app" "com.tinyspeck.slackmacgap"
ln -s "$EXT_FOLDER" "$FAKE_APPS/LinkedApps"
SLACK_DATA="$HOME/Library/Application Support/Slack"
CURSOR_DATA="$HOME/Library/Application Support/Cursor"
make_file_kb "$SLACK_DATA/data.bin" 64
make_file_kb "$CURSOR_DATA/data.bin" 64
group_large_scan
if manifest_has_path "$SLACK_DATA"; then
  fail "resolvable symlinked folder: Slack should be detected as installed"
else
  pass "resolvable symlinked folder: Slack excluded"
fi
if manifest_has_path "$CURSOR_DATA"; then
  pass "resolvable symlinked folder: uninstalled Cursor still listed"
else
  fail "resolvable symlinked folder: uninstalled Cursor should still be listed"
fi

# =========================================================================
# 9. Below threshold => not listed
# =========================================================================
new_env "below_threshold" "Darwin"
CURSOR_DATA="$HOME/Library/Application Support/Cursor"
make_file_kb "$CURSOR_DATA/tiny.bin" 4
CLEANUP_LARGE_MIN_BYTES=104857600
group_large_scan
assert_eq "below threshold: nothing listed" "$(manifest_count)" "0"

# =========================================================================
# 10. Symlinked data dir refused
# =========================================================================
new_env "symlink_refused" "Darwin"
REAL_TARGET="$CURRENT_ROOT/real_cursor"
make_file_kb "$REAL_TARGET/data.bin" 64
mkdir -p "$HOME/Library/Application Support"
ln -s "$REAL_TARGET" "$HOME/Library/Application Support/Cursor"

group_large_scan
assert_eq "symlinked data dir: not in manifest" "$(manifest_count)" "0"
if group_large_allowed "$HOME/Library/Application Support/Cursor"; then
  fail "symlinked data dir: group_large_allowed must return 1"
else
  pass "symlinked data dir: group_large_allowed refused"
fi

# =========================================================================
# 11. TFT container with and without marker plist
# =========================================================================
new_env "tft_markers" "Darwin"
TFT_WITH="$HOME/Library/Containers/AAAA-BBBB-CCCC"
TFT_WITHOUT="$HOME/Library/Containers/DDDD-EEEE-FFFF"
make_file_kb "$TFT_WITH/Data/Library/Preferences/com.riotgames.league.teamfighttactics.plist" 1
make_file_kb "$TFT_WITH/Data/Library/Application Support/NoBackup/assets.bin" 64
make_file_kb "$TFT_WITHOUT/Data/Library/Preferences/com.example.other.plist" 1
make_file_kb "$TFT_WITHOUT/Data/Library/Application Support/NoBackup/assets.bin" 64

group_large_scan
if manifest_has_path "$TFT_WITH/Data/Library/Application Support/NoBackup"; then
  pass "TFT container with marker plist listed"
else
  fail "TFT container with marker plist missing"
fi
if manifest_has_path "$TFT_WITHOUT/Data/Library/Application Support/NoBackup"; then
  fail "TFT container without marker plist must not be listed"
else
  pass "TFT container without marker plist excluded"
fi

# =========================================================================
# 12. Process running => skipped
# =========================================================================
new_env "process_running" "Darwin"
CURSOR_DATA="$HOME/Library/Application Support/Cursor"
make_file_kb "$CURSOR_DATA/data.bin" 64
pgrep() {
  case "$*" in
    *'Cursor\.app/Contents/'*) return 0 ;;
    *) return 1 ;;
  esac
}
OUT_RUN=$(printf '1\nXOA\n' | group_large_menu 2>&1)
assert_contains "running process: marked open" "$OUT_RUN" "(đang mở, sẽ được bỏ qua)"
if [ -d "$CURSOR_DATA" ]; then
  pass "running process: data dir kept"
else
  fail "running process: data dir was deleted"
fi

# =========================================================================
# 13. App reinstalled between scan and delete => kept
# =========================================================================
new_env "reinstalled_before_delete" "Darwin"
CURSOR_DATA="$HOME/Library/Application Support/Cursor"
make_file_kb "$CURSOR_DATA/data.bin" 64
group_large_scan
if ! manifest_has_path "$CURSOR_DATA"; then
  fail "reinstall test: initial scan should list Cursor"
else
  SELECTED="$CLEANUP_DIR/reinstall.selected"
  cat "$MANIFEST" > "$SELECTED"
  # Simulate reinstalling Cursor AFTER scan, BEFORE delete
  make_app "$FAKE_APPS/Cursor.app" "com.todesktop.230313mzl4w4u92"
  # Even if an outer _GL_INSTALLED_CACHE says "ok" (absent), _group_large_clean_selected must invalidate it
  _GL_INSTALLED_CACHE="ok"
  _group_large_clean_selected "$SELECTED"
  _GL_INSTALLED_CACHE=""
  if [ -d "$CURSOR_DATA" ]; then
    pass "reinstalled between scan and delete: data dir kept"
  else
    fail "reinstalled between scan and delete: data dir was deleted!"
  fi
fi

# =========================================================================
# 14. End-to-end menu 10 run: XOA deletes only selected leftover, sibling & TFT container survive
# =========================================================================
new_env "e2e_menu10" "Darwin"
make_sandbox_app "$CURRENT_ROOT" "$FAKE_APPS" "Darwin" 1
CURSOR_DATA="$HOME/Library/Application Support/Cursor"
SIBLING_DATA="$HOME/Library/Application Support/CursorKeepSibling"
TFT_CONT="$HOME/Library/Containers/9999-8888-7777"
TFT_NB="$TFT_CONT/Data/Library/Application Support/NoBackup"
make_file_kb "$CURSOR_DATA/big.bin" 128
make_file_kb "$SIBLING_DATA/keep.bin" 64
make_file_kb "$TFT_CONT/Data/Library/Preferences/com.riotgames.league.teamfighttacticsvn.plist" 1
make_file_kb "$TFT_NB/tft.bin" 64

# Select item [1] (Cursor, largest: 128 KB) and confirm XOA
OUT_E2E=$(HOME="$HOME" TMPDIR="$TMPDIR" sh -c 'printf "10\n1\nXOA\n\n12\n" | "$1"' _ "$CURRENT_ROOT/app/cleanup.sh" 2>&1)
assert_contains "e2e menu 10: shows Cursor" "$OUT_E2E" "$CURSOR_DATA"
assert_contains "e2e menu 10: shows TFT NoBackup" "$OUT_E2E" "$TFT_NB"
if [ ! -e "$CURSOR_DATA" ]; then
  pass "e2e menu 10: selected Cursor deleted"
else
  fail "e2e menu 10: selected Cursor still exists"
fi
if [ -d "$SIBLING_DATA" ]; then
  pass "e2e menu 10: sibling folder survives"
else
  fail "e2e menu 10: sibling folder was deleted"
fi
if [ -d "$TFT_NB" ] && [ -d "$TFT_CONT" ]; then
  pass "e2e menu 10: unselected TFT NoBackup and container survive"
else
  fail "e2e menu 10: unselected TFT NoBackup or container missing"
fi

# Now delete TFT NoBackup and verify container itself survives
OUT_TFT=$(HOME="$HOME" TMPDIR="$TMPDIR" sh -c 'printf "10\n1\nXOA\n\n12\n" | "$1"' _ "$CURRENT_ROOT/app/cleanup.sh" 2>&1)
if [ ! -e "$TFT_NB" ] && [ -d "$TFT_CONT" ] && [ -f "$TFT_CONT/Data/Library/Preferences/com.riotgames.league.teamfighttacticsvn.plist" ]; then
  pass "e2e menu 10: TFT NoBackup deleted while container and marker plist survive"
else
  fail "e2e menu 10: TFT container was harmed or NoBackup survived"
fi

else
  skip "Darwin leftover cases 1-14 (neither plutil nor python3 is available)"
fi

# =========================================================================
# 15. Linux => no change (leftover data dirs ignored)
# =========================================================================
new_env "linux_unchanged" "Linux"
CURSOR_DATA="$HOME/Library/Application Support/Cursor"
make_file_kb "$CURSOR_DATA/data.bin" 64
group_large_scan
assert_eq "Linux: leftover data dir not listed" "$(manifest_count)" "0"
if group_large_allowed "$CURSOR_DATA"; then
  fail "Linux: group_large_allowed must reject leftover path"
else
  pass "Linux: group_large_allowed rejects leftover path"
fi

# =========================================================================
# 16. plutil missing => fail closed (nothing listed)
# =========================================================================
new_env "plutil_missing" "Darwin"
CURSOR_DATA="$HOME/Library/Application Support/Cursor"
make_file_kb "$CURSOR_DATA/data.bin" 64
command() {
  if [ "${1:-}" = "-v" ] && [ "${2:-}" = "plutil" ]; then
    return 1
  fi
  builtin command "$@"
}
group_large_scan
unset -f command
assert_eq "plutil missing: fail closed (nothing listed)" "$(manifest_count)" "0"

printf '\nSummary: %d passed, %d failed, %d skipped\n' "$PASS_COUNT" "$FAIL_COUNT" "$SKIP_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
