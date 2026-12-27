#!/bin/bash
# Kiểm thử allowlist nhóm 2, 3, 5, 6 (Unix, bash 3.2-compatible, chạy trong sandbox).

set -u

SCRIPT_DIR=$(cd "$(dirname "$0")/../.." && pwd -P)

# shellcheck source=../../sh/lib/common.sh
. "$SCRIPT_DIR/sh/lib/common.sh"
# shellcheck source=../../sh/lib/group_system.sh
. "$SCRIPT_DIR/sh/lib/group_system.sh"
# shellcheck source=../../sh/lib/group_ai.sh
. "$SCRIPT_DIR/sh/lib/group_ai.sh"
# shellcheck source=../../sh/lib/group_packages.sh
. "$SCRIPT_DIR/sh/lib/group_packages.sh"
# shellcheck source=../../sh/lib/group_trash.sh
. "$SCRIPT_DIR/sh/lib/group_trash.sh"

TEST_OS="Linux"
uname() {
  if [ "${1:-}" = "-s" ]; then
    printf '%s\n' "$TEST_OS"
  else
    command uname "$@"
  fi
}

SANDBOX=$(mktemp -d) || { printf 'FAIL: cannot create sandbox\n'; exit 1; }
SANDBOX=$(cd "$SANDBOX" && pwd -P) || exit 1
ORIG_HOME="${HOME:-}"
ORIG_TMPDIR="${TMPDIR:-}"
CLEANUP_ELEVATED=0

cleanup_all() {
  common_cleanup 2>/dev/null || true
  if [ -n "${SANDBOX:-}" ] && [ -d "$SANDBOX" ]; then
    chmod -R u+rwx "$SANDBOX" 2>/dev/null || true
    rm -rf -- "$SANDBOX" 2>/dev/null || true
  fi
}
trap cleanup_all EXIT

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

new_home() {
  local label="$1"
  HOME="$SANDBOX/home_$label"
  TMPDIR="$SANDBOX/tmp_$label"
  mkdir -p "$HOME" "$TMPDIR"
  export HOME TMPDIR
  XDG_CACHE_HOME=""
  XDG_DATA_HOME=""
  export XDG_CACHE_HOME XDG_DATA_HOME
  common_cleanup 2>/dev/null || true
  common_init || { fail "common_init ($label)"; exit 1; }
}

in_manifest() {
  grep -Fxq -e "$1" "$PATHS" 2>/dev/null
}

assert_listed_and_allowed() {
  local label="$1"
  local allowed_fn="$2"
  local p="$3"
  if ! in_manifest "$p"; then
    fail "$label (not listed: $p)"
    return 1
  fi
  if ! "$allowed_fn" "$p"; then
    fail "$label (not allowed: $p)"
    return 1
  fi
  pass "$label"
}

assert_neither() {
  local label="$1"
  local allowed_fn="$2"
  local p="$3"
  if in_manifest "$p"; then
    fail "$label (unexpectedly listed: $p)"
    return 1
  fi
  if "$allowed_fn" "$p"; then
    fail "$label (unexpectedly allowed: $p)"
    return 1
  fi
  pass "$label"
}

assert_no_dupes() {
  local label="$1"
  local total uniq
  total=$(wc -l < "$PATHS" | tr -d ' ')
  uniq=$(sort "$PATHS" | uniq | wc -l | tr -d ' ')
  if [ "$total" = "$uniq" ]; then
    pass "$label ($total paths, no duplicates)"
  else
    fail "$label (total=$total uniq=$uniq)"
  fi
}

mk_old_file() {
  local f="$1"
  mkdir -p "$(dirname "$f")"
  printf 'data\n' > "$f"
  touch -t 202001010000 "$f"
}

mk_fresh_file() {
  local f="$1"
  mkdir -p "$(dirname "$f")"
  printf 'data\n' > "$f"
}

mk_dir_item() {
  local d="$1"
  mkdir -p "$d"
  printf 'x\n' > "$d/item"
}

# =========================================================================
# Group 2: Linux
# =========================================================================
TEST_OS="Linux"
new_home "g2_linux"

for b in \
  ".cache/google-chrome" \
  ".cache/chromium" \
  ".cache/BraveSoftware/Brave-Browser" \
  ".cache/microsoft-edge"; do
  for leaf in "Cache" "Code Cache" "GPUCache"; do
    mk_dir_item "$HOME/$b/Default/$leaf"
  done
done

for app in Code Cursor; do
  for leaf in "Cache" "CachedData" "CachedExtensionVSIXs" "Code Cache" "GPUCache" "DawnWebGPUCache" "DawnGraphiteCache"; do
    mk_dir_item "$HOME/.config/$app/$leaf"
  done
done

mk_old_file "$HOME/.cache/foo-updater/update.zip"
mk_fresh_file "$HOME/.cache/fresh-updater/update.zip"
mk_old_file "$HOME/.cache/foo-updater/pending"
mk_dir_item "$HOME/.cache/bar-updater/pending"
mk_old_file "$HOME/.cache/-updater/update.zip"

mkdir -p "$SANDBOX/ext_target_l"
printf 'secret\n' > "$SANDBOX/ext_target_l/secret"
mkdir -p "$HOME/.cache/google-chrome/SymProf"
ln -s "$SANDBOX/ext_target_l" "$HOME/.cache/google-chrome/SymProf/Code Cache"

group_system_scan

for b in \
  ".cache/google-chrome" \
  ".cache/chromium" \
  ".cache/BraveSoftware/Brave-Browser" \
  ".cache/microsoft-edge"; do
  for leaf in "Cache" "Code Cache" "GPUCache"; do
    assert_neither "g2 linux excludes browser $b/Default/$leaf" group_system_allowed "$HOME/$b/Default/$leaf"
  done
done

for app in Code Cursor; do
  for leaf in "CachedExtensionVSIXs" "Code Cache" "GPUCache" "DawnWebGPUCache" "DawnGraphiteCache"; do
    assert_listed_and_allowed "g2 linux $app/$leaf" group_system_allowed "$HOME/.config/$app/$leaf"
  done
done

assert_listed_and_allowed "g2 linux old update.zip" group_system_allowed "$HOME/.cache/foo-updater/update.zip"
assert_neither "g2 linux fresh update.zip" group_system_allowed "$HOME/.cache/fresh-updater/update.zip"
assert_neither "g2 linux pending file" group_system_allowed "$HOME/.cache/foo-updater/pending"
assert_neither "g2 linux pending dir" group_system_allowed "$HOME/.cache/bar-updater/pending"
assert_neither "g2 linux bare -updater" group_system_allowed "$HOME/.cache/-updater/update.zip"
assert_neither "g2 linux symlinked Code Cache" group_system_allowed "$HOME/.cache/google-chrome/SymProf/Code Cache"
assert_no_dupes "g2 linux no dupes"

# Linux KDE RecentDocuments (*.desktop directly inside, no age limit)
new_home "g2_linux_kde"
mkdir -p "$HOME/.local/share/RecentDocuments/subdir"
mkdir -p "$HOME/.local/share/RecentDocuments/dir.desktop"
mk_fresh_file "$HOME/.local/share/RecentDocuments/doc1.desktop"
mk_fresh_file "$HOME/.local/share/RecentDocuments/note.txt"
mk_fresh_file "$HOME/.local/share/RecentDocuments/.hidden.desktop"
mk_fresh_file "$HOME/.local/share/RecentDocuments/subdir/nested.desktop"
mk_fresh_file "$HOME/.local/share/RecentDocuments/dir.desktop/inside"

group_system_scan

assert_listed_and_allowed "g2 linux KDE fresh *.desktop" group_system_allowed "$HOME/.local/share/RecentDocuments/doc1.desktop"
assert_neither "g2 linux KDE non-desktop file" group_system_allowed "$HOME/.local/share/RecentDocuments/note.txt"
assert_neither "g2 linux KDE hidden .desktop" group_system_allowed "$HOME/.local/share/RecentDocuments/.hidden.desktop"
assert_neither "g2 linux KDE nested desktop" group_system_allowed "$HOME/.local/share/RecentDocuments/subdir/nested.desktop"
assert_neither "g2 linux KDE dir named *.desktop" group_system_allowed "$HOME/.local/share/RecentDocuments/dir.desktop"
if group_system_zero_roots | grep -Fq "RecentDocuments"; then
  fail "g2 linux group 6 must not reach RecentDocuments"
else
  pass "g2 linux group 6 cannot reach RecentDocuments"
fi

# =========================================================================
# Group 2: macOS (Darwin)
# =========================================================================
TEST_OS="Darwin"
new_home "g2_darwin"

for b in \
  "Library/Caches/Google/Chrome" \
  "Library/Caches/Chromium" \
  "Library/Caches/BraveSoftware/Brave-Browser" \
  "Library/Caches/Microsoft Edge"; do
  for leaf in "Cache" "Code Cache" "GPUCache"; do
    mk_dir_item "$HOME/$b/Default/$leaf"
  done
done

for app in Code Cursor; do
  for leaf in "Cache" "CachedData" "CachedExtensionVSIXs" "Code Cache" "GPUCache" "DawnWebGPUCache" "DawnGraphiteCache"; do
    mk_dir_item "$HOME/Library/Application Support/$app/$leaf"
  done
done

mk_old_file "$HOME/Library/Caches/app-updater/update.zip"
mk_fresh_file "$HOME/Library/Caches/fresh-updater/update.zip"
mk_old_file "$HOME/Library/Caches/app-updater/pending"
mk_dir_item "$HOME/Library/Caches/app2-updater/pending"

# Antigravity must NOT be picked up by Group 2
mk_dir_item "$HOME/Library/Application Support/Antigravity/Cache"
mk_dir_item "$HOME/Library/Application Support/antigravity/Code Cache"

group_system_scan

for b in \
  "Library/Caches/Google/Chrome" \
  "Library/Caches/Chromium" \
  "Library/Caches/BraveSoftware/Brave-Browser" \
  "Library/Caches/Microsoft Edge"; do
  for leaf in "Cache" "Code Cache" "GPUCache"; do
    assert_neither "g2 darwin excludes browser $b/Default/$leaf" group_system_allowed "$HOME/$b/Default/$leaf"
  done
done

for app in Code Cursor; do
  for leaf in "CachedExtensionVSIXs" "Code Cache" "GPUCache" "DawnWebGPUCache" "DawnGraphiteCache"; do
    assert_listed_and_allowed "g2 darwin $app/$leaf" group_system_allowed "$HOME/Library/Application Support/$app/$leaf"
  done
done

assert_listed_and_allowed "g2 darwin old update.zip" group_system_allowed "$HOME/Library/Caches/app-updater/update.zip"
assert_neither "g2 darwin fresh update.zip" group_system_allowed "$HOME/Library/Caches/fresh-updater/update.zip"
assert_neither "g2 darwin pending file" group_system_allowed "$HOME/Library/Caches/app-updater/pending"
assert_neither "g2 darwin pending dir" group_system_allowed "$HOME/Library/Caches/app2-updater/pending"
assert_neither "g2 darwin excludes Antigravity Cache" group_system_allowed "$HOME/Library/Application Support/Antigravity/Cache"
assert_neither "g2 darwin excludes antigravity Code Cache" group_system_allowed "$HOME/Library/Application Support/antigravity/Code Cache"
assert_no_dupes "g2 darwin no dupes"

# macOS com.apple.sharedfilelist: only Recent*.sfl{,2,3,4} and ApplicationRecentDocuments dir
new_home "g2_darwin_sfl"
SFL_DIR="$HOME/Library/Application Support/com.apple.sharedfilelist"
mkdir -p "$SFL_DIR"
mk_fresh_file "$SFL_DIR/com.apple.LSSharedFileList.RecentApplications.sfl"
mk_fresh_file "$SFL_DIR/com.apple.LSSharedFileList.RecentDocuments.sfl2"
mk_fresh_file "$SFL_DIR/com.apple.LSSharedFileList.RecentServers.sfl3"
mk_fresh_file "$SFL_DIR/com.apple.LSSharedFileList.RecentHosts.sfl4"
mk_dir_item "$SFL_DIR/com.apple.LSSharedFileList.ApplicationRecentDocuments"
mk_fresh_file "$SFL_DIR/com.apple.LSSharedFileList.FavoriteItems.sfl2"
mk_fresh_file "$SFL_DIR/com.apple.LSSharedFileList.FavoriteVolumes.sfl3"
mk_fresh_file "$SFL_DIR/com.apple.LSSharedFileList.FavoriteServers.sfl4"
mk_fresh_file "$SFL_DIR/com.apple.LSSharedFileList.ProjectsItems.sfl2"
mk_fresh_file "$SFL_DIR/com.apple.LSSharedFileList.iCloudItems.sfl3"
mk_fresh_file "$SFL_DIR/com.apple.LSSharedFileList.RecentFoo.plist"
mk_fresh_file "$SFL_DIR/other.sfl2"
mk_dir_item "$SFL_DIR/com.apple.LSSharedFileList.RecentBadDir.sfl2"

group_system_scan

assert_listed_and_allowed "g2 darwin SFL Recent*.sfl" group_system_allowed "$SFL_DIR/com.apple.LSSharedFileList.RecentApplications.sfl"
assert_listed_and_allowed "g2 darwin SFL Recent*.sfl2" group_system_allowed "$SFL_DIR/com.apple.LSSharedFileList.RecentDocuments.sfl2"
assert_listed_and_allowed "g2 darwin SFL Recent*.sfl3" group_system_allowed "$SFL_DIR/com.apple.LSSharedFileList.RecentServers.sfl3"
assert_listed_and_allowed "g2 darwin SFL Recent*.sfl4" group_system_allowed "$SFL_DIR/com.apple.LSSharedFileList.RecentHosts.sfl4"
assert_listed_and_allowed "g2 darwin SFL ApplicationRecentDocuments dir" group_system_allowed "$SFL_DIR/com.apple.LSSharedFileList.ApplicationRecentDocuments"
assert_neither "g2 darwin SFL keeps FavoriteItems.sfl2" group_system_allowed "$SFL_DIR/com.apple.LSSharedFileList.FavoriteItems.sfl2"
assert_neither "g2 darwin SFL keeps FavoriteVolumes.sfl3" group_system_allowed "$SFL_DIR/com.apple.LSSharedFileList.FavoriteVolumes.sfl3"
assert_neither "g2 darwin SFL keeps FavoriteServers.sfl4" group_system_allowed "$SFL_DIR/com.apple.LSSharedFileList.FavoriteServers.sfl4"
assert_neither "g2 darwin SFL keeps ProjectsItems.sfl2" group_system_allowed "$SFL_DIR/com.apple.LSSharedFileList.ProjectsItems.sfl2"
assert_neither "g2 darwin SFL keeps iCloudItems.sfl3" group_system_allowed "$SFL_DIR/com.apple.LSSharedFileList.iCloudItems.sfl3"
assert_neither "g2 darwin SFL refuses RecentFoo.plist" group_system_allowed "$SFL_DIR/com.apple.LSSharedFileList.RecentFoo.plist"
assert_neither "g2 darwin SFL refuses other.sfl2" group_system_allowed "$SFL_DIR/other.sfl2"
assert_neither "g2 darwin SFL refuses dir named Recent*.sfl2" group_system_allowed "$SFL_DIR/com.apple.LSSharedFileList.RecentBadDir.sfl2"

if group_system_zero_roots | grep -Fq "com.apple.sharedfilelist"; then
  fail "g2 darwin group 6 must not reach com.apple.sharedfilelist"
else
  pass "g2 darwin group 6 cannot reach com.apple.sharedfilelist"
fi

# End-to-end clean: favorites survive while recents are deleted
group_system_clean >/dev/null
if [ ! -e "$SFL_DIR/com.apple.LSSharedFileList.RecentDocuments.sfl2" ] && [ ! -e "$SFL_DIR/com.apple.LSSharedFileList.ApplicationRecentDocuments" ]; then
  pass "g2 darwin SFL clean deletes recents"
else
  fail "g2 darwin SFL clean did not delete recents"
fi
if [ -f "$SFL_DIR/com.apple.LSSharedFileList.FavoriteItems.sfl2" ] \
  && [ -f "$SFL_DIR/com.apple.LSSharedFileList.FavoriteVolumes.sfl3" ] \
  && [ -f "$SFL_DIR/com.apple.LSSharedFileList.FavoriteServers.sfl4" ] \
  && [ -f "$SFL_DIR/com.apple.LSSharedFileList.ProjectsItems.sfl2" ] \
  && [ -f "$SFL_DIR/com.apple.LSSharedFileList.iCloudItems.sfl3" ]; then
  pass "g2 darwin SFL clean preserves all favorites"
else
  fail "g2 darwin SFL clean deleted favorites!"
fi

# ApplicationRecentDocuments as a file (wrong kind) must be refused
new_home "g2_darwin_sfl_kind"
SFL_KIND_DIR="$HOME/Library/Application Support/com.apple.sharedfilelist"
mkdir -p "$SFL_KIND_DIR"
mk_fresh_file "$SFL_KIND_DIR/com.apple.LSSharedFileList.ApplicationRecentDocuments"
group_system_scan
assert_neither "g2 darwin SFL refuses ApplicationRecentDocuments file" group_system_allowed "$SFL_KIND_DIR/com.apple.LSSharedFileList.ApplicationRecentDocuments"

# Absent sharedfilelist is NOT unreadable
new_home "g2_darwin_sfl_absent"
group_system_scan
if group_system_unreadable; then
  fail "g2 darwin absent sharedfilelist must not be unreadable"
else
  pass "g2 darwin absent sharedfilelist is not unreadable"
fi

# Unreadable sharedfilelist sets flag silently
if [ "$(id -u)" -eq 0 ]; then
  skip "g2 darwin unreadable sharedfilelist (running as root)"
else
  new_home "g2_darwin_sfl_unr"
  SFL_UNR="$HOME/Library/Application Support/com.apple.sharedfilelist"
  mkdir -p "$SFL_UNR"
  chmod 000 "$SFL_UNR"
  ERR_SFL="$SANDBOX/g2_sfl_stderr"
  group_system_scan 2>"$ERR_SFL"
  if [ ! -s "$ERR_SFL" ] && group_system_unreadable; then
    pass "g2 darwin unreadable sharedfilelist sets flag silently"
  else
    fail "g2 darwin unreadable sharedfilelist expected empty stderr and flag=1"
  fi
  chmod 700 "$SFL_UNR"
fi

# =========================================================================
# Group 3: Linux & Darwin
# =========================================================================
# Stub pgrep returning 1 so real agents running on host do not skip test fixtures.
G3_STUB_BIN="$SANDBOX/g3_stub_bin"
mkdir -p "$G3_STUB_BIN"
printf '#!/bin/sh\nexit 1\n' > "$G3_STUB_BIN/pgrep"
chmod +x "$G3_STUB_BIN/pgrep"
G3_ORIG_PATH="$PATH"
PATH="$G3_STUB_BIN:$PATH"
export PATH

for os in Linux Darwin; do
  TEST_OS="$os"
  new_home "g3_$os"

  mk_dir_item "$HOME/.codex/cache"
  mk_dir_item "$HOME/.codex/tmp"
  mk_dir_item "$HOME/.codex/temp"
  mk_dir_item "$HOME/.gemini/tmp"
  mk_dir_item "$HOME/.antigravity-ide/Code Cache"
  mk_dir_item "$HOME/.antigravity-ide/GPUCache"
  mk_dir_item "$HOME/.antigravity-ide/CachedData"
  mk_dir_item "$HOME/.antigravity-ide/CachedExtensionVSIXs"
  mk_dir_item "$HOME/.antigravity-ide/DawnWebGPUCache"
  mk_dir_item "$HOME/.antigravity-ide/DawnGraphiteCache"
  mk_dir_item "$HOME/.antigravity ide/Code Cache"

  if [ "$os" = "Linux" ]; then
    mk_old_file "$HOME/.cache/codex/logs/old.log"
    mk_dir_item "$HOME/.cache/codex/tmp"
    mk_dir_item "$HOME/.local/share/antigravity ide/GPUCache"
    mk_dir_item "$HOME/.cache/antigravity-ide/DawnGraphiteCache"
  else
    mk_old_file "$HOME/Library/Caches/codex/logs/old.log"
    mk_dir_item "$HOME/Library/Caches/codex/tmp"
    mk_dir_item "$HOME/Library/Application Support/antigravity ide/GPUCache"
    mk_dir_item "$HOME/Library/Caches/antigravity-ide/DawnGraphiteCache"
  fi

  group_ai_scan

  assert_listed_and_allowed "g3 $os .codex/cache" group_ai_allowed "$HOME/.codex/cache"
  assert_neither "g3 $os .codex/tmp excluded" group_ai_allowed "$HOME/.codex/tmp"
  assert_neither "g3 $os .codex/temp excluded" group_ai_allowed "$HOME/.codex/temp"
  assert_neither "g3 $os .gemini/tmp excluded" group_ai_allowed "$HOME/.gemini/tmp"
  for leaf in "Code Cache" "GPUCache" "CachedData" "CachedExtensionVSIXs" "DawnWebGPUCache" "DawnGraphiteCache"; do
    assert_listed_and_allowed "g3 $os .antigravity-ide/$leaf" group_ai_allowed "$HOME/.antigravity-ide/$leaf"
  done
  assert_listed_and_allowed "g3 $os .antigravity ide/Code Cache" group_ai_allowed "$HOME/.antigravity ide/Code Cache"

  if [ "$os" = "Linux" ]; then
    assert_neither "g3 Linux .cache/codex/logs dir excluded" group_ai_allowed "$HOME/.cache/codex/logs"
    assert_listed_and_allowed "g3 Linux .cache/codex/logs/old.log" group_ai_allowed "$HOME/.cache/codex/logs/old.log"
    assert_neither "g3 Linux .cache/codex/tmp excluded" group_ai_allowed "$HOME/.cache/codex/tmp"
    assert_listed_and_allowed "g3 Linux .local/share/antigravity ide/GPUCache" group_ai_allowed "$HOME/.local/share/antigravity ide/GPUCache"
    assert_listed_and_allowed "g3 Linux .cache/antigravity-ide/DawnGraphiteCache" group_ai_allowed "$HOME/.cache/antigravity-ide/DawnGraphiteCache"
  else
    assert_neither "g3 Darwin Library/Caches/codex/logs dir excluded" group_ai_allowed "$HOME/Library/Caches/codex/logs"
    assert_listed_and_allowed "g3 Darwin Library/Caches/codex/logs/old.log" group_ai_allowed "$HOME/Library/Caches/codex/logs/old.log"
    assert_neither "g3 Darwin Library/Caches/codex/tmp excluded" group_ai_allowed "$HOME/Library/Caches/codex/tmp"
    assert_listed_and_allowed "g3 Darwin Library/Application Support/antigravity ide/GPUCache" group_ai_allowed "$HOME/Library/Application Support/antigravity ide/GPUCache"
    assert_listed_and_allowed "g3 Darwin Library/Caches/antigravity-ide/DawnGraphiteCache" group_ai_allowed "$HOME/Library/Caches/antigravity-ide/DawnGraphiteCache"
  fi
  assert_no_dupes "g3 $os no dupes"
done

PATH="$G3_ORIG_PATH"
export PATH

# =========================================================================
# Group 5: Packages (new roots + negative cases)
# =========================================================================
for os in Linux Darwin; do
  TEST_OS="$os"
  new_home "g5_$os"

  for r in \
    "Library/Caches/pnpm" \
    ".cache/pnpm" \
    "Library/Caches/typescript" \
    ".cache/typescript" \
    "Library/Caches/node-gyp" \
    ".cache/node-gyp" \
    ".nvm/.cache" \
    "Library/Caches/deno" \
    ".cache/deno"; do
    mk_dir_item "$HOME/$r/pkg1"
  done

  mk_dir_item "$HOME/.npm/_npx/pkg"

  mkdir -p "$SANDBOX/ext_pkg_$os"
  printf 'keep\n' > "$SANDBOX/ext_pkg_$os/keep"
  ln -s "$SANDBOX/ext_pkg_$os" "$HOME/.cache/pnpm/sym_pkg"

  group_packages_scan

  for r in \
    "Library/Caches/pnpm" \
    ".cache/pnpm" \
    "Library/Caches/typescript" \
    ".cache/typescript" \
    "Library/Caches/node-gyp" \
    ".cache/node-gyp" \
    ".nvm/.cache" \
    "Library/Caches/deno" \
    ".cache/deno"; do
    assert_listed_and_allowed "g5 $os $r/pkg1" group_packages_allowed "$HOME/$r/pkg1"
  done

  assert_neither "g5 $os .npm/_npx excluded" group_packages_allowed "$HOME/.npm/_npx/pkg"
  assert_neither "g5 $os symlinked cache excluded" group_packages_allowed "$HOME/.cache/pnpm/sym_pkg"
  assert_no_dupes "g5 $os no dupes"
done

# =========================================================================
# Group 6: Trash unreadable warning
# =========================================================================
if [ "$(id -u)" -eq 0 ]; then
  skip "g6 unreadable trash warning (running as root)"
else
  TEST_OS="Darwin"
  new_home "g6_warn"
  mkdir -p "$HOME/.Trash"
  printf 'junk\n' > "$HOME/.Trash/junk"
  chmod 000 "$HOME/.Trash"
  ERR_FILE="$SANDBOX/g6_stderr"
  group_trash_scan 2>"$ERR_FILE"
  if [ ! -s "$ERR_FILE" ] && group_trash_unreadable; then
    pass "g6 unreadable trash sets flag silently without printing to stderr during scan"
  else
    fail "g6 unreadable trash expected empty stderr and unreadable flag (stderr: $(cat "$ERR_FILE"))"
  fi
  chmod 700 "$HOME/.Trash"
fi

printf '\nSummary: %d passed, %d failed, %d skipped\n' "$PASS_COUNT" "$FAIL_COUNT" "$SKIP_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
