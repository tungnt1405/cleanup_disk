#!/bin/bash
# Kiểm thử menu cache trình duyệt và bản cập nhật hệ điều hành (Unix).
set -u

SCRIPT_DIR=$(CDPATH= cd -P "$(dirname "$0")/../.." && pwd -P)
SANDBOX=$(mktemp -d "${TMPDIR:-/tmp}/cleanup-browser-os-test.XXXXXX") || exit 1
SANDBOX=$(CDPATH= cd -P "$SANDBOX" && pwd -P)
HOME="$SANDBOX/home"
TMPDIR="$SANDBOX/tmp"
export HOME TMPDIR
mkdir -p "$HOME" "$TMPDIR"

cleanup_test_sandbox() {
  common_cleanup 2>/dev/null || true
  case "$SANDBOX" in ""|/|"$HOME"|"$TMPDIR") return ;; esac
  rm -rf -- "$SANDBOX" 2>/dev/null || true
}
trap cleanup_test_sandbox EXIT

APP_COPY="$SANDBOX/app-copy"
mkdir -p "$APP_COPY/sh"
cp "$SCRIPT_DIR/cleanup.sh" "$APP_COPY/cleanup.sh"
cp -R "$SCRIPT_DIR/sh/"* "$APP_COPY/sh/"
chmod +x "$APP_COPY/cleanup.sh"

. "$SCRIPT_DIR/sh/lib/common.sh"
. "$SCRIPT_DIR/sh/lib/disk_info.sh"
. "$SCRIPT_DIR/sh/lib/report.sh"
. "$SCRIPT_DIR/sh/lib/group_browser.sh"
. "$SCRIPT_DIR/sh/lib/group_os_update.sh"
. "$SCRIPT_DIR/sh/lib/group_large.sh"

report_root() { printf '%s\n' "$SANDBOX/reports"; }

common_init || exit 1
CLEANUP_ELEVATED=0
FAILURES=0

run_case() {
  local name="$1"
  shift
  if "$@"; then
    printf 'PASS: %s\n' "$name"
  else
    printf 'FAIL: %s\n' "$name"
    FAILURES=$((FAILURES + 1))
  fi
}

contains() {
  case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac
}

reset_manifest() {
  : > "$MANIFEST"
  : > "$PATHS"
  MANIFEST_COUNT=0
  CLEAN_FREED=0
}

test_menu_contract() {
  local output
  for bad in 0 13 ''; do
    output=$(printf '%s\n12\n' "$bad" | "$APP_COPY/cleanup.sh" 2>&1) || return 1
    contains "$output" 'Lựa chọn không hợp lệ.' || return 1
  done
  output=$(printf '1\n\n12\n' | "$APP_COPY/cleanup.sh" 2>&1) || return 1
  contains "$output" '  1. Xem trước dung lượng có thể dọn' || return 1
  contains "$output" '  R. Xóa báo cáo đã lưu' || return 1
  contains "$output" '  12. Thoát (Q)' || return 1
  if contains "$output" 'Không gồm:'; then return 1; fi
  contains "$output" '[6/8] Cache trình duyệt' || return 1
  contains "$output" '[7/8] Dữ liệu lớn' || return 1
  contains "$output" '[8/8] Bản cập nhật hệ điều hành' || return 1
  contains "$output" 'Để dọn, chọn mục 3 cho phần 1 đến 5, hoặc mục 9, 10, 11 cho phần 6, 7, 8.' || return 1
  output=$(printf '3\nn\n\n12\n' | "$APP_COPY/cleanup.sh" 2>&1) || return 1
  contains "$output" 'Cache trình duyệt, dữ liệu lớn và bản cập nhật hệ điều hành được dọn riêng ở mục 9, 10, 11.' || return 1
  if contains "$output" '/8]'; then return 1; fi
  printf '1\n\n12\n' | "$APP_COPY/cleanup.sh" >/dev/null 2>&1
  printf '2\n\n12\n' | "$APP_COPY/cleanup.sh" >/dev/null 2>&1
  return 0
}

test_browser_picker() {
  local original_os="${CLEANUP_OS:-}"
  CLEANUP_OS=Linux
  local chrome="$HOME/.cache/google-chrome/Default/Cache"
  local cookies="$HOME/.cache/google-chrome/Default/Cookies"
  local history="$HOME/.cache/google-chrome/Default/History"
  local sw="$HOME/.cache/google-chrome/Default/Service Worker"
  mkdir -p "$chrome" "$cookies" "$history" "$sw"
  printf x > "$cookies/keep"; printf x > "$history/keep"; printf x > "$sw/keep"
  dd if=/dev/zero of="$chrome/data.bin" bs=1024 count=1024 >/dev/null 2>&1
  TEST_BROWSER_RUNNING=0
  group_browser_blocked() { [ "$TEST_BROWSER_RUNNING" = "1" ]; }
  local output
  output=$(printf '1\nXOA\n' | group_browser_menu 2>&1) || return 1
  contains "$output" '[1] ' || return 1
  contains "$output" 'CẢNH BÁO: xóa cache trình duyệt ảnh hưởng đến việc bạn đang dùng:' || return 1
  [ -e "$cookies/keep" ] && [ -e "$history/keep" ] && [ -e "$sw/keep" ] || return 1
  [ ! -e "$chrome" ] || return 1

  mkdir -p "$chrome"
  dd if=/dev/zero of="$chrome/data.bin" bs=1024 count=1024 >/dev/null 2>&1
  TEST_BROWSER_RUNNING=1
  output=$(printf '1\nXOA\n' | group_browser_menu 2>&1) || return 1
  contains "$output" ' (đang mở, sẽ được bỏ qua)' || return 1
  [ -d "$chrome" ] || return 1
  unset -f group_browser_blocked
  . "$SCRIPT_DIR/sh/lib/group_browser.sh"
  if [ -n "$original_os" ]; then CLEANUP_OS="$original_os"; else unset CLEANUP_OS; fi
  return 0
}

test_browser_process_fail_closed() {
  local original_os="${CLEANUP_OS:-}"
  local os base leaf
  for os in Darwin Linux; do
    CLEANUP_OS="$os"
    if [ "$os" = Darwin ]; then
      for base in \
        '/Library/Caches/Google/Chrome/Default/Cache' \
        '/Library/Caches/Chromium/Default/Cache' \
        '/Library/Caches/BraveSoftware/Brave-Browser/Default/Cache' \
        '/Library/Caches/Microsoft Edge/Default/Cache' \
        '/Library/Caches/Firefox/Profiles/profile/cache2'; do
        pgrep() { return 2; }
        group_browser_blocked "$HOME$base" || { unset -f pgrep; return 1; }
        unset -f pgrep
        pgrep() { return 3; }
        group_browser_blocked "$HOME$base" || { unset -f pgrep; return 1; }
        unset -f pgrep
        pgrep() { return 1; }
        if group_browser_blocked "$HOME$base"; then unset -f pgrep; return 1; fi
        unset -f pgrep
      done
    else
      for base in \
        '/.cache/google-chrome/Default/Cache' \
        '/.cache/chromium/Default/Cache' \
        '/.cache/BraveSoftware/Brave-Browser/Default/Cache' \
        '/.cache/microsoft-edge/Default/Cache' \
        '/.cache/mozilla/firefox/profile/cache2'; do
        pgrep() { return 2; }
        group_browser_blocked "$HOME$base" || { unset -f pgrep; return 1; }
        unset -f pgrep
        pgrep() { return 3; }
        group_browser_blocked "$HOME$base" || { unset -f pgrep; return 1; }
        unset -f pgrep
        pgrep() { return 1; }
        if group_browser_blocked "$HOME$base"; then unset -f pgrep; return 1; fi
        unset -f pgrep
      done
    fi
  done
  CLEANUP_OS=Linux
  pgrep() { return 1; }
  if ! group_browser_blocked "$HOME/chromium/.cache/not-a-browser/Cache"; then unset -f pgrep; return 1; fi
  unset -f pgrep
  pgrep() { return 1; }
  if group_browser_blocked "$HOME/.cache/chromium/Default/Cache"; then unset -f pgrep; return 1; fi
  unset -f pgrep
  command() {
    if [ "${1:-}" = "-v" ] && [ "${2:-}" = "pgrep" ]; then
      return 1
    fi
    builtin command "$@"
  }
  if ! group_browser_blocked "$HOME/.cache/chromium/Default/Cache"; then unset -f command; return 1; fi
  unset -f command
  if [ -n "$original_os" ]; then CLEANUP_OS="$original_os"; else unset CLEANUP_OS; fi
  return 0
}

test_browser_allowlist_and_mac_paths() {
  local original_os="${CLEANUP_OS:-}"
  CLEANUP_OS=Linux
  local cache="$HOME/.cache/google-chrome/Default/Cache"
  mkdir -p "$cache"
  group_browser_confirm_allowed "$cache" || { unset -f pgrep 2>/dev/null || true; return 1; }
  if group_browser_confirm_allowed "$HOME/.cache/google-chrome/Default/Cookies"; then return 1; fi
  if group_browser_confirm_allowed "$HOME/chromium/.cache/google-chrome/Default/Cache"; then return 1; fi

  CLEANUP_OS=Darwin
  local macbase="$HOME/Library/Caches/Google/Chrome"
  cache="$macbase/Default/Cache"
  mkdir -p "$cache"
  pgrep() { return 1; }
  group_browser_confirm_allowed "$cache" || { unset -f pgrep; return 1; }
  unset -f pgrep
  if group_browser_confirm_allowed "$macbase/Default/Cookies"; then return 1; fi
  if [ -n "$original_os" ]; then CLEANUP_OS="$original_os"; else unset CLEANUP_OS; fi
  return 0
}

test_os_update_not_elevated_and_busy() {
  local original_os="${CLEANUP_OS:-}"
  CLEANUP_OS=Linux
  CLEANUP_ELEVATED=0
  group_os_update_busy() { return 1; }
  group_os_update_actions() { printf 'journal\tunknown\tLog hệ thống đã lưu\tXóa log hệ thống cũ hơn 30 ngày\n'; }
  local out
  out=$(group_os_update_menu <<'EOF'
1
XOA
EOF
) || return 1
  contains "$out" '[1/1] Bản cập nhật hệ điều hành' || return 1
  contains "$out" 'Cần chạy bằng quyền root/Administrator để dọn các mục này.' || return 1
  contains "$out" 'Cách chạy với quyền cao hơn để dọn:' || return 1
  if contains "$out" 'để xem đầy đủ:'; then return 1; fi
  unset -f group_os_update_busy
  unset -f group_os_update_actions
  . "$SCRIPT_DIR/sh/lib/group_os_update.sh"
  if [ -n "$original_os" ]; then CLEANUP_OS="$original_os"; else unset CLEANUP_OS; fi
  return 0
}

test_os_update_action_and_busy_confirm() {
  CLEANUP_ELEVATED=1
  OS_UPDATE_TEST_BUSY=0
  OS_UPDATE_TEST_LOG="$SANDBOX/os-actions"
  : > "$OS_UPDATE_TEST_LOG"
  group_os_update_busy() { [ "${OS_UPDATE_TEST_BUSY:-0}" = "1" ]; }
  group_os_update_actions() {
    printf '1\t0\tGoi thử nghiệm\tNội dung thử nghiệm\n'
  }
  group_os_update_run_action() {
    printf 'called:%s\n' "$1" >> "$OS_UPDATE_TEST_LOG"
    [ "$1" = "1" ]
  }
  local out
  out=$(OS_UPDATE_TEST_BUSY=0; group_os_update_menu <<'EOF' 2>&1
1
XOA
EOF
) || return 1
  contains "$out" 'Đã giải phóng:' || return 1
  [ "$(wc -l < "$OS_UPDATE_TEST_LOG" | tr -d ' ')" -eq "1" ] || return 1

  OS_UPDATE_TEST_BUSY=1
  out=$(printf '1\nXOA\n' | group_os_update_menu 2>&1) || return 1
  contains "$out" 'Hệ điều hành đang tải, cài hoặc chờ khởi động lại để cập nhật. Không dọn lúc này.' || return 1
  unset -f group_os_update_busy group_os_update_actions group_os_update_run_action
  . "$SCRIPT_DIR/sh/lib/group_os_update.sh"
  return 0
}

test_os_malformed_snap_name_rejected() {
  for bad in 'bad name' 'bad;name' '../snap' 'snap$(x)' ''; do
    if group_os_update_snap_remove "$bad" '1'; then return 1; fi
  done
  if group_os_update_snap_remove 'valid-name' '1x'; then return 1; fi
  return 0
}

test_os_apt_journal_snap_parsing_and_exact_actions() {
  local original_os="${CLEANUP_OS:-}"
  CLEANUP_OS=Linux
  local log="$SANDBOX/os-exact.log"
  : > "$log"
  apt-get() {
    printf 'apt-get %s\n' "$*" >> "$log"
    if [ "${1:-}" = "-s" ]; then
      printf 'The following packages will be REMOVED:\n  Remv oldkernel [1.0]\n  Purg tinypkg [2.0]\n'
      return 0
    fi
    return 0
  }
  journalctl() {
    printf 'journalctl %s\n' "$*" >> "$log"
    if [ "${1:-}" = "--disk-usage" ]; then
      printf 'Archived and active journals take up 1.2G in the file system.\n'
    fi
    return 0
  }
  snap() {
    printf 'snap %s\n' "$*" >> "$log"
    if [ "${1:-}" = "list" ]; then
      printf 'Name Version Rev Tracking Publisher Notes\ncode 1 123 latest/stable vendor disabled\nother 2 456 latest/stable vendor -\n'
    fi
    return 0
  }
  pgrep() { return 1; }
  local actions
  actions=$(group_os_update_actions)
  contains "$actions" 'oldkernel' || { unset -f apt-get journalctl snap pgrep; return 1; }
  contains "$actions" 'tinypkg' || { unset -f apt-get journalctl snap pgrep; return 1; }
  contains "$actions" '1.20 GB' || { unset -f apt-get journalctl snap pgrep; return 1; }
  contains "$actions" 'snap:code:123' || { unset -f apt-get journalctl snap pgrep; return 1; }
  group_os_update_run_action apt </dev/null || { unset -f apt-get journalctl snap pgrep; return 1; }
  group_os_update_run_action journal </dev/null || { unset -f apt-get journalctl snap pgrep; return 1; }
  group_os_update_run_action 'snap:code:123' </dev/null || { unset -f apt-get journalctl snap pgrep; return 1; }
  grep -Fxq 'apt-get -y autoremove --purge' "$log" || { unset -f apt-get journalctl snap pgrep; return 1; }
  grep -Fxq 'journalctl --vacuum-time=30d' "$log" || { unset -f apt-get journalctl snap pgrep; return 1; }
  grep -Fxq 'snap remove code --revision=123' "$log" || { unset -f apt-get journalctl snap pgrep; return 1; }
  unset -f apt-get journalctl snap pgrep
  if [ -n "$original_os" ]; then CLEANUP_OS="$original_os"; else unset CLEANUP_OS; fi
  return 0
}

test_os_busy_exact_names() {
  local original_os="${CLEANUP_OS:-}"
  local process_name
  CLEANUP_OS=Linux
  for process_name in apt apt-get dpkg dnf yum zypper pacman snap; do
    pgrep() {
      [ "$1" = "-x" ] && [ "$2" = "$process_name" ] && return 0
      return 1
    }
    if ! group_os_update_busy; then unset -f pgrep; return 1; fi
    unset -f pgrep
  done
  pgrep() { return 2; }
  if ! group_os_update_busy; then unset -f pgrep; return 1; fi
  unset -f pgrep
  pgrep() { return 1; }
  if group_os_update_busy; then unset -f pgrep; return 1; fi
  unset -f pgrep
  if [ -n "$original_os" ]; then CLEANUP_OS="$original_os"; else unset CLEANUP_OS; fi
  return 0
}

test_os_snap_notes_column() {
  local original_os="${CLEANUP_OS:-}"
  CLEANUP_OS=Linux
  apt-get() { return 0; }
  journalctl() { return 1; }
  snap() {
    [ "${1:-}" = "list" ] || return 0
    printf '%s\n' \
      'Name Version Rev Tracking Publisher Notes' \
      'disabled 1 100 latest/stable vendor -' \
      'single 1 101 latest/stable vendor disabled' \
      'base-disabled 1 102 latest/stable vendor base,disabled' \
      'disabled-classic 1 103 latest/stable vendor disabled,classic' \
      'base-only 1 104 latest/stable vendor base' \
      'classic-only 1 105 latest/stable vendor classic'
  }
  local actions
  actions=$(_gou_linux_actions)
  unset -f apt-get journalctl snap
  if [ -n "$original_os" ]; then CLEANUP_OS="$original_os"; else unset CLEANUP_OS; fi
  contains "$actions" 'snap:single:101' || return 1
  contains "$actions" 'snap:base-disabled:102' || return 1
  contains "$actions" 'snap:disabled-classic:103' || return 1
  case "$actions" in
    *'snap:disabled:100'*|*'snap:base-only:104'*|*'snap:classic-only:105'*) return 1 ;;
  esac
  return 0
}

_test_write_asset() {
  local path="$1" build="$2" os_version="$3"
  mkdir -p "$path/AssetData" "$path/META-INF" || return 1
  cat > "$path/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>MobileAssetProperties</key>
  <dict>
    <key>Build</key><string>$build</string>
    <key>OSVersion</key><string>$os_version</string>
    <key>PrerequisiteBuild</key><string>24G90</string>
    <key>PrerequisiteOSVersion</key><string>15.6.1</string>
  </dict>
</dict>
</plist>
EOF
}

_test_macos_expect_busy() {
  local expected="$1" actual=0 before after
  before=$({ find "$TEST_FIXTURE_TREE" -exec ls -ld {} \; 2>/dev/null; find "$TEST_FIXTURE_TREE" -type f -perm -u+r -exec cksum {} \; 2>/dev/null; } | sort)
  if group_os_update_busy; then actual=1; fi
  after=$({ find "$TEST_FIXTURE_TREE" -exec ls -ld {} \; 2>/dev/null; find "$TEST_FIXTURE_TREE" -type f -perm -u+r -exec cksum {} \; 2>/dev/null; } | sort)
  [ "$before" = "$after" ] && [ "$actual" = "$expected" ]
}

test_os_macos_pending_assets() {
  if [ ! -x /usr/libexec/PlistBuddy ]; then
    printf 'SKIP: macOS pending asset fixtures require /usr/libexec/PlistBuddy.\n'
    return 0
  fi
  local original_os="${CLEANUP_OS:-}"
  local tree="$SANDBOX/macos-assets-fixtures"
  local root asset failed=0
  CLEANUP_OS=Darwin
  mkdir -p "$tree" || return 1
  TEST_FIXTURE_TREE="$tree"
  TEST_MA_ROOT="$tree/empty"
  TEST_SW_PRODUCT=15.6.1
  TEST_SW_BUILD=24G90
  TEST_SW_FAIL=0
  _gou_macos_pending_root() { printf '%s\n' "$TEST_MA_ROOT"; }
  _gou_macos_assets_download_root() { printf '%s\n' "$SANDBOX/no-download-dir"; }
  sw_vers() {
    [ "$TEST_SW_FAIL" = 0 ] || return 1
    case "${1:-}" in
      -productVersion) printf '%s\n' "$TEST_SW_PRODUCT" ;;
      -buildVersion) printf '%s\n' "$TEST_SW_BUILD" ;;
      *) return 1 ;;
    esac
  }
  pgrep() { return 1; }

  mkdir -p "$TEST_MA_ROOT"
  printf 'metadata, not a package\n' > "$TEST_MA_ROOT/update.xml"
  _test_macos_expect_busy 0 || failed=1
  TEST_MA_ROOT="$tree/absent"
  _test_macos_expect_busy 0 || failed=1

  root="$tree/real-package"
  TEST_MA_ROOT="$root"
  asset="$root/c4a9838885d0a788e6594eb5d9bea8a0d7d510d7.asset"
  _test_write_asset "$asset" 26C91 27.3.1 || return 1
  _test_macos_expect_busy 1 || failed=1

  root="$tree/same-build"
  TEST_MA_ROOT="$root"
  _test_write_asset "$root/update.asset" 24G90 27.3.1 || return 1
  _test_macos_expect_busy 0 || failed=1

  root="$tree/older-version"
  TEST_MA_ROOT="$root"
  _test_write_asset "$root/update.asset" 26C91 15.6 || return 1
  _test_macos_expect_busy 0 || failed=1

  root="$tree/same-version-different-build"
  TEST_MA_ROOT="$root"
  _test_write_asset "$root/update.asset" 26C91 15.6.1 || return 1
  _test_macos_expect_busy 1 || failed=1

  root="$tree/numeric-newer"
  TEST_MA_ROOT="$root"
  TEST_SW_PRODUCT=15.9
  _test_write_asset "$root/update.asset" 26C91 15.10 || return 1
  _test_macos_expect_busy 1 || failed=1

  root="$tree/numeric-older"
  TEST_MA_ROOT="$root"
  TEST_SW_PRODUCT=15.10
  _test_write_asset "$root/update.asset" 26C91 15.9 || return 1
  _test_macos_expect_busy 0 || failed=1

  root="$tree/numeric-equal"
  TEST_MA_ROOT="$root"
  TEST_SW_PRODUCT=15.6
  _test_write_asset "$root/update.asset" 26C91 15.6.0 || return 1
  _test_macos_expect_busy 1 || failed=1

  root="$tree/numeric-leading-zero"
  TEST_MA_ROOT="$root"
  TEST_SW_PRODUCT=15.8.1
  _test_write_asset "$root/update.asset" 26C91 15.08.1 || return 1
  _test_macos_expect_busy 1 || failed=1

  root="$tree/multiple-packages"
  TEST_MA_ROOT="$root"
  TEST_SW_PRODUCT=15.6.1
  TEST_SW_BUILD=24G90
  _test_write_asset "$root/a-stale.asset" 24G90 15.6.1 || return 1
  _test_write_asset "$root/z-pending.asset" 26C91 27.3.1 || return 1
  _test_macos_expect_busy 1 || failed=1

  root="$tree/after-update"
  TEST_MA_ROOT="$root"
  TEST_SW_PRODUCT=27.3.1
  TEST_SW_BUILD=26C91
  _test_write_asset "$root/update.asset" 26C91 27.3.1 || return 1
  _test_macos_expect_busy 0 || failed=1

  root="$tree/trailing-letter-same-build"
  TEST_MA_ROOT="$root"
  TEST_SW_PRODUCT=27.3
  TEST_SW_BUILD=26C5031d
  _test_write_asset "$root/update.asset" 26C5031d 27.3 || return 1
  _test_macos_expect_busy 0 || failed=1

  root="$tree/trailing-letter-different-build"
  TEST_MA_ROOT="$root"
  _test_write_asset "$root/update.asset" 26C91 27.3 || return 1
  _test_macos_expect_busy 1 || failed=1

  root="$tree/missing-build"
  TEST_MA_ROOT="$root"
  mkdir -p "$root/missing.asset/AssetData" "$root/missing.asset/META-INF"
  cat > "$root/missing.asset/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>MobileAssetProperties</key><dict>
<key>OSVersion</key><string>27.3.1</string></dict></dict></plist>
EOF
  _test_macos_expect_busy 1 || failed=1

  root="$tree/missing-version-same-build"
  TEST_MA_ROOT="$root"
  mkdir -p "$root/missing.asset/AssetData" "$root/missing.asset/META-INF"
  cat > "$root/missing.asset/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>MobileAssetProperties</key><dict>
<key>Build</key><string>24G90</string></dict></dict></plist>
EOF
  _test_macos_expect_busy 1 || failed=1

  root="$tree/missing-info"
  TEST_MA_ROOT="$root"
  mkdir -p "$root/broken.asset/AssetData" "$root/broken.asset/META-INF"
  _test_macos_expect_busy 1 || failed=1

  root="$tree/corrupt-info"
  TEST_MA_ROOT="$root"
  mkdir -p "$root/broken.asset/AssetData" "$root/broken.asset/META-INF"
  printf 'not a plist\n' > "$root/broken.asset/Info.plist"
  _test_macos_expect_busy 1 || failed=1

  root="$tree/dangling-package"
  TEST_MA_ROOT="$root"
  mkdir -p "$root"
  ln -s "$root/missing-target" "$root/dangling.asset"
  _test_macos_expect_busy 1 || failed=1

  root="$tree/malformed-version"
  TEST_MA_ROOT="$root"
  _test_write_asset "$root/update.asset" 26C91 bad.version || return 1
  _test_macos_expect_busy 1 || failed=1

  root="$tree/malformed-build"
  TEST_MA_ROOT="$root"
  _test_write_asset "$root/update.asset" bad 27.3.1 || return 1
  _test_macos_expect_busy 1 || failed=1

  root="$tree/sw-vers-failure"
  TEST_MA_ROOT="$root"
  _test_write_asset "$root/update.asset" 26C91 27.3.1 || return 1
  TEST_SW_FAIL=1
  _test_macos_expect_busy 1 || failed=1
  TEST_SW_FAIL=0

  root="$tree/sw-vers-malformed"
  TEST_MA_ROOT="$root"
  _test_write_asset "$root/update.asset" 26C91 27.3.1 || return 1
  TEST_SW_PRODUCT=not-a-version
  _test_macos_expect_busy 1 || failed=1
  TEST_SW_PRODUCT=27.3.1

  root="$tree/sw-vers-malformed-build"
  TEST_MA_ROOT="$root"
  _test_write_asset "$root/update.asset" 26C91 27.3.1 || return 1
  TEST_SW_BUILD=bad
  _test_macos_expect_busy 1 || failed=1
  TEST_SW_BUILD=24G90

  root="$tree/not-a-directory"
  TEST_MA_ROOT="$root"
  printf x > "$root"
  _test_macos_expect_busy 1 || failed=1

  if [ "$(id -u)" -ne 0 ]; then
    root="$tree/unreadable-directory"
    TEST_MA_ROOT="$root"
    _test_write_asset "$root/update.asset" 26C91 27.3.1 || return 1
    chmod 000 "$root"
    _test_macos_expect_busy 1 || failed=1
    chmod 755 "$root"

    root="$tree/unreadable-package-directory"
    TEST_MA_ROOT="$root"
    _test_write_asset "$root/update.asset" 26C91 27.3.1 || return 1
    chmod 000 "$root/update.asset"
    _test_macos_expect_busy 1 || failed=1
    chmod 755 "$root/update.asset"

    root="$tree/unreadable-package"
    TEST_MA_ROOT="$root"
    _test_write_asset "$root/update.asset" 26C91 27.3.1 || return 1
    chmod 000 "$root/update.asset/Info.plist"
    _test_macos_expect_busy 1 || failed=1
    chmod 644 "$root/update.asset/Info.plist"
  else
    printf 'SKIP: chmod-000 asset cases require a non-root test user.\n'
  fi

  unset -f _gou_macos_pending_root _gou_macos_assets_download_root sw_vers pgrep
  . "$SCRIPT_DIR/sh/lib/group_os_update.sh"
  if [ -n "$original_os" ]; then CLEANUP_OS="$original_os"; else unset CLEANUP_OS; fi
  [ "$failed" -eq 0 ]
}

test_macos_fixed_roots_and_installer_format() {
  local original_os="${CLEANUP_OS:-}"
  CLEANUP_OS=Darwin
  export CLEANUP_MACOS_APPLICATIONS_ROOT="$SANDBOX/moved-applications"
  export CLEANUP_MACOS_ASSETS_DOWNLOAD_ROOT="$SANDBOX/moved-download"
  export CLEANUP_MACOS_ASSETS_ROOT="$SANDBOX/moved-assets"
  export CLEANUP_MACOS_PENDING_ROOT="$SANDBOX/moved-pending"
  export CLEANUP_MACOS_UPDATES_ROOT="$SANDBOX/moved-updates"
  [ "$(_gou_macos_applications_root)" = "/Applications" ] || return 1
  [ "$(_gou_macos_assets_download_root)" = "/System/Library/AssetsV2/downloadDir" ] || return 1
  [ "$(_gou_macos_assets_root)" = "/System/Library/AssetsV2" ] || return 1
  if declare -f _gou_macos_pending_root >/dev/null 2>&1; then
    [ "$(_gou_macos_pending_root)" = "/System/Library/AssetsV2/com_apple_MobileAsset_MacSoftwareUpdate" ] || return 1
  else
    return 1
  fi
  [ "$(_gou_macos_updates_root)" = "/Library/Updates" ] || return 1
  unset CLEANUP_MACOS_APPLICATIONS_ROOT CLEANUP_MACOS_ASSETS_DOWNLOAD_ROOT CLEANUP_MACOS_ASSETS_ROOT CLEANUP_MACOS_PENDING_ROOT CLEANUP_MACOS_UPDATES_ROOT
  if [ -n "$original_os" ]; then CLEANUP_OS="$original_os"; else unset CLEANUP_OS; fi
  return 0
}

test_variable_scopes_do_not_leak() {
  local original_os="${CLEANUP_OS:-}"
  local output="$SANDBOX/scope-check.log"
  local input="$SANDBOX/scope-check.in"
  local failed=0
  local id=sentinel-id name=sentinel-name num=sentinel-num
  local assets_size=sentinel-assets updates_size=sentinel-updates
  local assets_display=sentinel-assets-display updates_root=sentinel-updates-root updates_display=sentinel-updates-display
  local bsize=sentinel-bsize bkind=sentinel-bkind bgroup=sentinel-bgroup bp=sentinel-bp browser_name=sentinel-browser-name
  local cache="$HOME/.cache/google-chrome/Default/Cache"
  local fixture_root="$SANDBOX/scope-assets"
  mkdir -p "$cache" "$fixture_root/assets" "$fixture_root/updates" || return 1
  dd if=/dev/zero of="$cache/data" bs=4096 count=1 >/dev/null 2>&1 || return 1
  CLEANUP_OS=Linux
  group_browser_confirm_allowed "$cache" || failed=1
  [ "$id" = sentinel-id ] && [ "$name" = sentinel-name ] || failed=1

  journalctl() {
    [ "${1:-}" = "--disk-usage" ] && printf 'Archived and active journals take up 1.2G in the file system.\n'
  }
  apt-get() { return 0; }
  snap() { return 0; }
  _gou_linux_actions > "$output" 2>&1 || { unset -f journalctl apt-get snap; return 1; }
  unset -f journalctl apt-get snap
  [ "$num" = sentinel-num ] || failed=1

  CLEANUP_OS=Darwin
  _gou_macos_assets_root() { printf '%s\n' "$fixture_root/assets"; }
  _gou_macos_updates_root() { printf '%s\n' "$fixture_root/updates"; }
  _gou_macos_assets_download_root() { printf '%s\n' "$fixture_root/no-download"; }
  _gou_macos_assets_size() { printf '100\n'; }
  _gou_macos_updates_size() { printf '200\n'; }
  group_os_update_actions() { printf 'test\t1\tfixture action\tnote\n'; }
  group_os_update_busy() { return 1; }
  CLEANUP_ELEVATED=0
  group_os_update_menu > "$output" 2>&1 || {
    unset -f _gou_macos_assets_root _gou_macos_updates_root _gou_macos_assets_download_root _gou_macos_assets_size _gou_macos_updates_size group_os_update_actions group_os_update_busy
    return 1
  }
  [ "$assets_size" = sentinel-assets ] && [ "$updates_size" = sentinel-updates ] &&
    [ "$assets_display" = sentinel-assets-display ] && [ "$updates_root" = sentinel-updates-root ] &&
    [ "$updates_display" = sentinel-updates-display ] || failed=1
  unset -f _gou_macos_assets_root _gou_macos_updates_root _gou_macos_assets_download_root _gou_macos_assets_size _gou_macos_updates_size group_os_update_actions group_os_update_busy
  . "$SCRIPT_DIR/sh/lib/group_os_update.sh"

  CLEANUP_OS=Linux
  group_browser_blocked() { return 1; }
  printf '1\nkhong\n' > "$input" || { unset -f group_browser_blocked; return 1; }
  group_browser_menu < "$input" > "$output" 2>&1 || { unset -f group_browser_blocked; return 1; }
  unset -f group_browser_blocked
  . "$SCRIPT_DIR/sh/lib/group_browser.sh"
  grep -Fq 'Google Chrome' "$output" || failed=1
  grep -Fq 'Gõ XOA' "$output" || failed=1
  [ -e "$cache/data" ] || failed=1
  reset_manifest
  [ "$bsize" = sentinel-bsize ] && [ "$bkind" = sentinel-bkind ] &&
    [ "$bgroup" = sentinel-bgroup ] && [ "$bp" = sentinel-bp ] &&
    [ "$browser_name" = sentinel-browser-name ] || failed=1
  if [ -n "$original_os" ]; then CLEANUP_OS="$original_os"; else unset CLEANUP_OS; fi
  [ "$failed" -eq 0 ]
}

test_os_update_cancel_and_busy_do_not_report_freed() {
  local output="$SANDBOX/os-cancel-busy.log"
  local calls
  CLEANUP_OS=Linux
  CLEANUP_ELEVATED=1
  OS_UPDATE_TEST_LOG="$SANDBOX/os-cancel-busy-actions"
  : > "$OS_UPDATE_TEST_LOG"
  group_os_update_actions() { printf 'test\t1\tfixture action\tnote\n'; }
  group_os_update_run_action() {
    printf 'called:%s\n' "$1" >> "$OS_UPDATE_TEST_LOG"
    return 0
  }
  calls=0
  group_os_update_busy() { return 1; }
  printf '1\nkhong\n' | group_os_update_menu > "$output" 2>&1 || return 1
  grep -Fq 'Đã hủy xóa.' "$output" || return 1
  if grep -Fq 'Đã giải phóng:' "$output"; then return 1; fi
  [ ! -s "$OS_UPDATE_TEST_LOG" ] || return 1

  calls=0
  group_os_update_busy() {
    calls=$((calls + 1))
    [ "$calls" -ge 2 ]
  }
  printf '1\nXOA\n' | group_os_update_menu > "$output" 2>&1 || return 1
  grep -Fq 'Hệ điều hành đang tải, cài hoặc chờ khởi động lại để cập nhật. Không dọn lúc này.' "$output" || return 1
  if grep -Fq 'Đã giải phóng:' "$output"; then return 1; fi
  [ ! -s "$OS_UPDATE_TEST_LOG" ] || return 1
  unset -f group_os_update_actions group_os_update_run_action group_os_update_busy
  . "$SCRIPT_DIR/sh/lib/group_os_update.sh"
  return 0
}

test_browser_unknown_path_is_running() {
  local original_os="${CLEANUP_OS:-}"
  CLEANUP_OS=Linux
  pgrep() { return 1; }
  if ! group_browser_blocked "$HOME/not-a-browser/cache"; then unset -f pgrep; return 1; fi
  unset -f pgrep
  if [ -n "$original_os" ]; then CLEANUP_OS="$original_os"; else unset CLEANUP_OS; fi
  return 0
}

_setup_elevated_sandbox() {
  local root="$1"
  mkdir -p "$root/app/sh" "$root/root_home" "$root/users/alice" "$root/users/bob" "$root/tmp" "$root/reports"
  cp "$SCRIPT_DIR/cleanup.sh" "$root/app/cleanup.sh"
  cp -R "$SCRIPT_DIR/sh/"* "$root/app/sh/"
  chmod +x "$root/app/cleanup.sh"
  # Patch sandbox copy only: set CLEANUP_ELEVATED=1 after startup and stub _gs_other_users to fake homes
  awk -v users_dir="$root/users" -v reports_dir="$root/reports" '
    /^BANNER=/ {
      print "CLEANUP_ELEVATED=1"
      print "CLEANUP_OS=Darwin"
      print "CLEANUP_LARGE_MIN_BYTES=1"
      print "_gs_other_users() {"
      print "  printf \"%s\\n\" \"" users_dir "/alice\""
      print "  printf \"%s\\n\" \"" users_dir "/bob\""
      print "}"
      print "report_root() { printf \"%s\\n\" \"" reports_dir "\"; }"
      print "group_os_update_actions() { :; }"
      print "group_os_update_busy() { return 1; }"
      print "pgrep() { return 1; }"
    }
    { print }
  ' "$root/app/cleanup.sh" > "$root/app/cleanup.sh.tmp" && mv "$root/app/cleanup.sh.tmp" "$root/app/cleanup.sh"
  chmod +x "$root/app/cleanup.sh"

  # Fake browser caches for alice and bob
  mkdir -p "$root/users/alice/Library/Caches/Google/Chrome/Default/Cache"
  mkdir -p "$root/users/alice/Library/Caches/Google/Chrome/Default/Cookies"
  mkdir -p "$root/users/alice/Library/Caches/Google/Chrome/Default/History"
  printf 'a-cookie' > "$root/users/alice/Library/Caches/Google/Chrome/Default/Cookies/keep"
  printf 'a-history' > "$root/users/alice/Library/Caches/Google/Chrome/Default/History/keep"
  dd if=/dev/zero of="$root/users/alice/Library/Caches/Google/Chrome/Default/Cache/data.bin" bs=1024 count=512 >/dev/null 2>&1

  mkdir -p "$root/users/bob/Library/Caches/Google/Chrome/Default/Cache"
  mkdir -p "$root/users/bob/Library/Caches/Google/Chrome/Default/Cookies"
  mkdir -p "$root/users/bob/Library/Caches/Google/Chrome/Default/History"
  printf 'b-cookie' > "$root/users/bob/Library/Caches/Google/Chrome/Default/Cookies/keep"
  printf 'b-history' > "$root/users/bob/Library/Caches/Google/Chrome/Default/History/keep"
  dd if=/dev/zero of="$root/users/bob/Library/Caches/Google/Chrome/Default/Cache/data.bin" bs=1024 count=1024 >/dev/null 2>&1

  # Fake large data for alice (smaller) and bob (larger)
  mkdir -p "$root/users/alice/.cache/huggingface/hub"
  dd if=/dev/zero of="$root/users/alice/.cache/huggingface/hub/model.bin" bs=1024 count=512 >/dev/null 2>&1
  mkdir -p "$root/users/bob/Library/Caches/ms-playwright"
  dd if=/dev/zero of="$root/users/bob/Library/Caches/ms-playwright/browser.bin" bs=1024 count=2048 >/dev/null 2>&1
}

test_elevated_menus_scan_multiple_users() {
  local root="$SANDBOX/elev-scan"
  _setup_elevated_sandbox "$root" || return 1
  local out_m1 out_m9 out_m10 run_dir
  out_m1=$(HOME="$root/root_home" TMPDIR="$root/tmp" sh -c 'printf "1\n\n12\n" | "$1"' _ "$root/app/cleanup.sh" 2>&1) || return 1
  contains "$out_m1" '[6/8] Cache trình duyệt' || return 1
  contains "$out_m1" '(2 mục)' || return 1
  contains "$out_m1" '[7/8] Dữ liệu lớn' || return 1
  run_dir=$(find "$root/reports" -type f -name 'cache-trinh-duyet.txt' 2>/dev/null | head -n 1)
  [ -n "$run_dir" ] || return 1
  run_dir=$(dirname "$run_dir")
  [ -f "$run_dir/cache-trinh-duyet.txt" ] || return 1
  [ -f "$run_dir/du-lieu-lon.txt" ] || return 1
  grep -Fq 'Google Chrome (user: alice)' "$run_dir/cache-trinh-duyet.txt" || return 1
  grep -Fq 'Google Chrome (user: bob)' "$run_dir/cache-trinh-duyet.txt" || return 1
  grep -Fq "$root/users/alice/.cache/huggingface/hub" "$run_dir/du-lieu-lon.txt" || return 1
  grep -Fq "$root/users/bob/Library/Caches/ms-playwright" "$run_dir/du-lieu-lon.txt" || return 1

  out_m9=$(HOME="$root/root_home" TMPDIR="$root/tmp" sh -c 'printf "9\n\n\n12\n" | "$1"' _ "$root/app/cleanup.sh" 2>&1) || return 1
  contains "$out_m9" 'Google Chrome (user: alice)' || return 1
  contains "$out_m9" 'Google Chrome (user: bob)' || return 1
  contains "$out_m9" '[1] ' || return 1
  contains "$out_m9" '[2] ' || return 1

  out_m10=$(HOME="$root/root_home" TMPDIR="$root/tmp" sh -c 'printf "10\n\n\n12\n" | "$1"' _ "$root/app/cleanup.sh" 2>&1) || return 1
  contains "$out_m10" "$root/users/bob/Library/Caches/ms-playwright" || return 1
  contains "$out_m10" "$root/users/alice/.cache/huggingface/hub" || return 1
  # Verify bob (larger) appears before alice (smaller)
  local line_bob line_alice
  line_bob=$(printf '%s\n' "$out_m10" | grep -nF "$root/users/bob/Library/Caches/ms-playwright" | head -n 1 | cut -d: -f1)
  line_alice=$(printf '%s\n' "$out_m10" | grep -nF "$root/users/alice/.cache/huggingface/hub" | head -n 1 | cut -d: -f1)
  [ -n "$line_bob" ] && [ -n "$line_alice" ] && [ "$line_bob" -lt "$line_alice" ] || return 1
  return 0
}

test_elevated_delete_one_user_keeps_other() {
  local root="$SANDBOX/elev-del"
  _setup_elevated_sandbox "$root" || return 1
  # Menu 9: select entry 1 (alice's Chrome) and confirm XOA
  HOME="$root/root_home" TMPDIR="$root/tmp" sh -c 'printf "9\n1\nXOA\n\n12\n" | "$1"' _ "$root/app/cleanup.sh" >/dev/null 2>&1 || return 1
  [ ! -e "$root/users/alice/Library/Caches/Google/Chrome/Default/Cache" ] || return 1
  [ -e "$root/users/alice/Library/Caches/Google/Chrome/Default/Cookies/keep" ] || return 1
  [ -e "$root/users/alice/Library/Caches/Google/Chrome/Default/History/keep" ] || return 1
  [ -d "$root/users/bob/Library/Caches/Google/Chrome/Default/Cache" ] || return 1

  # Menu 10: select entry 2 (alice's smaller large data) and confirm XOA; bob's remains
  HOME="$root/root_home" TMPDIR="$root/tmp" sh -c 'printf "10\n2\nXOA\n\n12\n" | "$1"' _ "$root/app/cleanup.sh" >/dev/null 2>&1 || return 1
  [ ! -e "$root/users/alice/.cache/huggingface/hub" ] || return 1
  [ -d "$root/users/bob/Library/Caches/ms-playwright" ] || return 1
  return 0
}

test_not_elevated_excludes_other_users() {
  local original_os="${CLEANUP_OS:-}"
  local original_elev="${CLEANUP_ELEVATED:-0}"
  local root="$SANDBOX/no-elev"
  local alice="$root/alice"
  mkdir -p "$alice/Library/Caches/Google/Chrome/Default/Cache" "$alice/.cache/huggingface/hub"
  dd if=/dev/zero of="$alice/Library/Caches/Google/Chrome/Default/Cache/data.bin" bs=1024 count=64 >/dev/null 2>&1
  dd if=/dev/zero of="$alice/.cache/huggingface/hub/model.bin" bs=1024 count=64 >/dev/null 2>&1
  CLEANUP_OS=Darwin
  CLEANUP_ELEVATED=0
  CLEANUP_LARGE_MIN_BYTES=1
  _gs_other_users() { printf '%s\n' "$alice"; }
  reset_manifest
  group_browser_scan
  if grep -Fq "$alice" "$PATHS"; then unset -f _gs_other_users; CLEANUP_ELEVATED="$original_elev"; return 1; fi
  if group_browser_confirm_allowed "$alice/Library/Caches/Google/Chrome/Default/Cache"; then unset -f _gs_other_users; CLEANUP_ELEVATED="$original_elev"; return 1; fi
  if ! group_browser_blocked "$alice/Library/Caches/Google/Chrome/Default/Cache"; then unset -f _gs_other_users; CLEANUP_ELEVATED="$original_elev"; return 1; fi
  reset_manifest
  group_large_scan
  if grep -Fq "$alice" "$PATHS"; then unset -f _gs_other_users; CLEANUP_ELEVATED="$original_elev"; return 1; fi
  if group_large_allowed "$alice/.cache/huggingface/hub"; then unset -f _gs_other_users; CLEANUP_ELEVATED="$original_elev"; return 1; fi
  if _group_large_category "$alice/.cache/huggingface/hub" >/dev/null 2>&1; then unset -f _gs_other_users; CLEANUP_ELEVATED="$original_elev"; return 1; fi
  unset -f _gs_other_users
  CLEANUP_ELEVATED="$original_elev"
  if [ -n "$original_os" ]; then CLEANUP_OS="$original_os"; else unset CLEANUP_OS; fi
  return 0
}

test_elevated_symlink_in_other_user_refused() {
  local original_os="${CLEANUP_OS:-}"
  local original_elev="${CLEANUP_ELEVATED:-0}"
  local root="$SANDBOX/elev-sym"
  local alice="$root/alice"
  local real_cache="$root/real_cache"
  local real_prof="$root/real_prof"
  local real_large="$root/real_large"
  mkdir -p "$alice/Library/Caches/Google/Chrome/Default/Cookies" "$alice/Library/Caches/Google/Chrome/Default/History"
  mkdir -p "$real_cache" "$real_prof/Cache" "$real_large" "$alice/.cache/huggingface"
  printf 'c' > "$alice/Library/Caches/Google/Chrome/Default/Cookies/keep"
  printf 'h' > "$alice/Library/Caches/Google/Chrome/Default/History/keep"
  dd if=/dev/zero of="$real_cache/data.bin" bs=1024 count=64 >/dev/null 2>&1
  dd if=/dev/zero of="$real_prof/Cache/data.bin" bs=1024 count=64 >/dev/null 2>&1
  dd if=/dev/zero of="$real_large/model.bin" bs=1024 count=64 >/dev/null 2>&1
  ln -s "$real_cache" "$alice/Library/Caches/Google/Chrome/Default/Cache"
  ln -s "$real_prof" "$alice/Library/Caches/Google/Chrome/ProfileSym"
  ln -s "$real_large" "$alice/.cache/huggingface/hub"
  CLEANUP_OS=Darwin
  CLEANUP_ELEVATED=1
  CLEANUP_LARGE_MIN_BYTES=1
  _gs_other_users() { printf '%s\n' "$alice"; }
  pgrep() { return 1; }
  reset_manifest
  group_browser_scan
  if grep -Fq "$alice" "$PATHS"; then unset -f _gs_other_users pgrep; CLEANUP_ELEVATED="$original_elev"; return 1; fi
  if group_browser_confirm_allowed "$alice/Library/Caches/Google/Chrome/Default/Cache"; then unset -f _gs_other_users pgrep; CLEANUP_ELEVATED="$original_elev"; return 1; fi
  if group_browser_confirm_allowed "$alice/Library/Caches/Google/Chrome/ProfileSym/Cache"; then unset -f _gs_other_users pgrep; CLEANUP_ELEVATED="$original_elev"; return 1; fi
  reset_manifest
  group_large_scan
  if grep -Fq "$alice" "$PATHS"; then unset -f _gs_other_users pgrep; CLEANUP_ELEVATED="$original_elev"; return 1; fi
  if group_large_allowed "$alice/.cache/huggingface/hub"; then unset -f _gs_other_users pgrep; CLEANUP_ELEVATED="$original_elev"; return 1; fi
  [ -e "$alice/Library/Caches/Google/Chrome/Default/Cookies/keep" ] || { unset -f _gs_other_users pgrep; CLEANUP_ELEVATED="$original_elev"; return 1; }
  [ -e "$alice/Library/Caches/Google/Chrome/Default/History/keep" ] || { unset -f _gs_other_users pgrep; CLEANUP_ELEVATED="$original_elev"; return 1; }
  unset -f _gs_other_users pgrep
  CLEANUP_ELEVATED="$original_elev"
  if [ -n "$original_os" ]; then CLEANUP_OS="$original_os"; else unset CLEANUP_OS; fi
  return 0
}

test_elevated_running_app_guard_skips() {
  local original_os="${CLEANUP_OS:-}"
  local original_elev="${CLEANUP_ELEVATED:-0}"
  local root="$SANDBOX/elev-run"
  local alice="$root/alice"
  local chrome="$alice/Library/Caches/Google/Chrome/Default/Cache"
  local model="$alice/Library/Application Support/Google/Chrome/OptGuideOnDeviceModel"
  mkdir -p "$chrome" "$model"
  dd if=/dev/zero of="$chrome/data.bin" bs=1024 count=64 >/dev/null 2>&1
  dd if=/dev/zero of="$model/model.bin" bs=1024 count=64 >/dev/null 2>&1
  CLEANUP_OS=Darwin
  CLEANUP_ELEVATED=1
  CLEANUP_LARGE_MIN_BYTES=1
  _gs_other_users() { printf '%s\n' "$alice"; }
  pgrep() { return 0; }
  local out_b out_l
  out_b=$(printf '1\nXOA\n' | group_browser_menu 2>&1) || { unset -f _gs_other_users pgrep; CLEANUP_ELEVATED="$original_elev"; return 1; }
  contains "$out_b" 'Google Chrome (user: alice)' || { unset -f _gs_other_users pgrep; CLEANUP_ELEVATED="$original_elev"; return 1; }
  contains "$out_b" ' (đang mở, sẽ được bỏ qua)' || { unset -f _gs_other_users pgrep; CLEANUP_ELEVATED="$original_elev"; return 1; }
  [ -d "$chrome" ] || { unset -f _gs_other_users pgrep; CLEANUP_ELEVATED="$original_elev"; return 1; }
  out_l=$(printf '1\nXOA\n' | group_large_menu 2>&1) || { unset -f _gs_other_users pgrep; CLEANUP_ELEVATED="$original_elev"; return 1; }
  contains "$out_l" ' (đang mở, sẽ được bỏ qua)' || { unset -f _gs_other_users pgrep; CLEANUP_ELEVATED="$original_elev"; return 1; }
  [ -d "$model" ] || { unset -f _gs_other_users pgrep; CLEANUP_ELEVATED="$original_elev"; return 1; }
  unset -f _gs_other_users pgrep
  CLEANUP_ELEVATED="$original_elev"
  if [ -n "$original_os" ]; then CLEANUP_OS="$original_os"; else unset CLEANUP_OS; fi
  return 0
}

test_elevated_current_home_not_duplicated() {
  local original_os="${CLEANUP_OS:-}"
  local original_elev="${CLEANUP_ELEVATED:-0}"
  local original_home="$HOME"
  local root="$SANDBOX/elev-dup"
  local cur_home="$root/cur"
  local alice="$root/alice"
  mkdir -p "$cur_home/Library/Caches/Google/Chrome/Default/Cache" "$cur_home/.cache/huggingface/hub"
  mkdir -p "$alice/Library/Caches/Google/Chrome/Default/Cache" "$alice/.cache/huggingface/hub"
  dd if=/dev/zero of="$cur_home/Library/Caches/Google/Chrome/Default/Cache/data.bin" bs=1024 count=64 >/dev/null 2>&1
  dd if=/dev/zero of="$cur_home/.cache/huggingface/hub/model.bin" bs=1024 count=64 >/dev/null 2>&1
  dd if=/dev/zero of="$alice/Library/Caches/Google/Chrome/Default/Cache/data.bin" bs=1024 count=64 >/dev/null 2>&1
  dd if=/dev/zero of="$alice/.cache/huggingface/hub/model.bin" bs=1024 count=64 >/dev/null 2>&1
  HOME="$cur_home"
  CLEANUP_OS=Darwin
  CLEANUP_ELEVATED=1
  CLEANUP_LARGE_MIN_BYTES=1
  _gs_other_users() {
    printf '%s\n' "$cur_home"
    printf '%s\n' "$alice"
    printf '%s\n' "$alice"
  }
  pgrep() { return 1; }
  reset_manifest
  group_browser_scan
  local b_count
  b_count=$(manifest_count)
  if [ "$b_count" -ne 2 ]; then
    HOME="$original_home"; unset -f _gs_other_users pgrep; CLEANUP_ELEVATED="$original_elev"; return 1
  fi
  local names_f="$CLEANUP_DIR/dup.names" body_f="$CLEANUP_DIR/dup.body"
  _gb_build_report "$names_f" "$body_f" 0
  if [ "$_GB_COUNT" -ne 2 ]; then
    HOME="$original_home"; unset -f _gs_other_users pgrep; CLEANUP_ELEVATED="$original_elev"; return 1
  fi
  # Current HOME keeps today's label without "(user: ...)"
  if ! grep -Eq '\[1\] [0-9.]+ [A-Z]+  Google Chrome$' "$body_f"; then
    HOME="$original_home"; unset -f _gs_other_users pgrep; CLEANUP_ELEVATED="$original_elev"; return 1
  fi
  grep -Fq 'Google Chrome (user: alice)' "$body_f" || {
    HOME="$original_home"; unset -f _gs_other_users pgrep; CLEANUP_ELEVATED="$original_elev"; return 1
  }
  reset_manifest
  group_large_scan
  local l_count
  l_count=$(manifest_count)
  HOME="$original_home"
  unset -f _gs_other_users pgrep
  CLEANUP_ELEVATED="$original_elev"
  if [ -n "$original_os" ]; then CLEANUP_OS="$original_os"; else unset CLEANUP_OS; fi
  [ "$l_count" -eq 2 ]
}

test_elevated_menu3_excludes_group8_and_9() {
  local root="$SANDBOX/elev-m3"
  _setup_elevated_sandbox "$root" || return 1
  local out
  out=$(HOME="$root/root_home" TMPDIR="$root/tmp" sh -c 'printf "1\n\n3\nn\n\n12\n" | "$1"' _ "$root/app/cleanup.sh" 2>&1) || return 1
  contains "$out" '[6/8] Cache trình duyệt' || return 1
  contains "$out" '[7/8] Dữ liệu lớn' || return 1
  local m3_part
  m3_part=$(printf '%s\n' "$out" | awk '/^\[1\/5\]/{flag=1} flag{print}')
  if contains "$m3_part" "$root/users/alice/Library/Caches/Google/Chrome"; then return 1; fi
  if contains "$m3_part" "$root/users/bob/Library/Caches/Google/Chrome"; then return 1; fi
  if contains "$m3_part" "$root/users/alice/.cache/huggingface/hub"; then return 1; fi
  if contains "$m3_part" "$root/users/bob/Library/Caches/ms-playwright"; then return 1; fi
  return 0
}

test_env_homes_cache_ignored() {
  local root="$SANDBOX/env-cache"
  local attacker="$root/attacker"
  local cur_home="$root/cur_home"
  local app="$root/app"
  local reports="$root/reports"
  mkdir -p "$app/sh" "$cur_home" "$root/tmp" "$reports"
  mkdir -p "$attacker/Library/Caches/Google/Chrome/Default/Cache"
  mkdir -p "$attacker/.cache/huggingface/hub"
  dd if=/dev/zero of="$attacker/Library/Caches/Google/Chrome/Default/Cache/data.bin" bs=1024 count=64 >/dev/null 2>&1
  dd if=/dev/zero of="$attacker/.cache/huggingface/hub/model.bin" bs=1024 count=64 >/dev/null 2>&1
  cp "$SCRIPT_DIR/cleanup.sh" "$app/cleanup.sh"
  cp -R "$SCRIPT_DIR/sh/"* "$app/sh/"
  chmod +x "$app/cleanup.sh"
  awk -v reports_dir="$reports" '
    /^BANNER=/ {
      print "CLEANUP_ELEVATED=0"
      print "CLEANUP_OS=Darwin"
      print "CLEANUP_LARGE_MIN_BYTES=1"
      print "report_root() { printf \"%s\\n\" \"" reports_dir "\"; }"
      print "group_os_update_actions() { :; }"
      print "group_os_update_busy() { return 1; }"
      print "pgrep() { return 1; }"
    }
    { print }
  ' "$app/cleanup.sh" > "$app/cleanup.sh.tmp" && mv "$app/cleanup.sh.tmp" "$app/cleanup.sh"
  chmod +x "$app/cleanup.sh"

  local out_m1 out_m9 out_m10
  out_m1=$(HOME="$cur_home" TMPDIR="$root/tmp" _GB_HOMES_CACHE="$attacker" _GL_HOMES_CACHE="$attacker" sh -c 'printf "1\n\n12\n" | "$1"' _ "$app/cleanup.sh" 2>&1) || return 1
  if contains "$out_m1" "$attacker"; then return 1; fi
  if find "$reports" -type f -name 'cache-trinh-duyet.txt' 2>/dev/null | grep -q .; then return 1; fi
  if find "$reports" -type f -name 'du-lieu-lon.txt' 2>/dev/null | grep -q .; then return 1; fi

  out_m9=$(HOME="$cur_home" TMPDIR="$root/tmp" _GB_HOMES_CACHE="$attacker" _GL_HOMES_CACHE="$attacker" sh -c 'printf "9\n\n12\n" | "$1"' _ "$app/cleanup.sh" 2>&1) || return 1
  if contains "$out_m9" 'Google Chrome'; then return 1; fi
  contains "$out_m9" 'Không tìm thấy cache trình duyệt nào.' || return 1

  out_m10=$(HOME="$cur_home" TMPDIR="$root/tmp" _GB_HOMES_CACHE="$attacker" _GL_HOMES_CACHE="$attacker" sh -c 'printf "10\n\n12\n" | "$1"' _ "$app/cleanup.sh" 2>&1) || return 1
  if contains "$out_m10" "$attacker"; then return 1; fi
  contains "$out_m10" 'Không tìm thấy dữ liệu lớn nào.' || return 1

  # Also check allowlist functions directly when libraries are freshly sourced with env vars set
  HOME="$cur_home" CLEANUP_OS=Darwin CLEANUP_ELEVATED=0 CLEANUP_LARGE_MIN_BYTES=1 \
    _GB_HOMES_CACHE="$attacker" _GL_HOMES_CACHE="$attacker" \
    bash -c '
      . "$1/sh/lib/common.sh"
      . "$1/sh/lib/group_browser.sh"
      . "$1/sh/lib/group_large.sh"
      pgrep() { return 1; }
      common_init >/dev/null || exit 2
      if group_browser_confirm_allowed "$2/Library/Caches/Google/Chrome/Default/Cache"; then
        common_cleanup
        exit 1
      fi
      if group_large_allowed "$2/.cache/huggingface/hub"; then
        common_cleanup
        exit 1
      fi
      common_cleanup
      exit 0
    ' _ "$app" "$attacker" || return 1
  return 0
}

test_os_macos_wording_and_menu1_report() {
  local original_os="${CLEANUP_OS:-}"
  local original_elev="${CLEANUP_ELEVATED:-0}"
  local root="$SANDBOX/macos-wording"
  local assets="$root/assets"
  local updates="$root/updates"
  local absent="$root/absent"
  local out header_count failed=0
  local old_suffix='macOS tự quản lý; dùng Cài đặt hệ thống > Cập nhật phần mềm.'
  local new_header='Các thư mục dưới đây do macOS tự quản lý, không cần xóa:'
  local no_old_msg='Không có bản cập nhật cũ nào cần dọn.'
  local not_found_msg='Không tìm thấy bản cập nhật hệ điều hành nào để dọn.'
  local busy_msg='Hệ điều hành đang tải, cài hoặc chờ khởi động lại để cập nhật. Không dọn lúc này.'
  mkdir -p "$assets" "$updates" || return 1

  CLEANUP_OS=Darwin
  CLEANUP_ELEVATED=0
  _gou_macos_assets_root() { printf '%s\n' "$TEST_W_ASSETS"; }
  _gou_macos_assets_download_root() { printf '%s\n' "$TEST_W_DOWNLOAD"; }
  _gou_macos_updates_root() { printf '%s\n' "$TEST_W_UPDATES"; }
  _gou_macos_assets_size() { [ "$TEST_W_ASSETS_OK" = 1 ] && printf '1024\n'; }
  _gou_macos_updates_size() { [ "$TEST_W_UPDATES_OK" = 1 ] && printf '2048\n'; }
  group_os_update_actions() { [ -n "${TEST_W_ACTION:-}" ] && printf '%s\n' "$TEST_W_ACTION"; return 0; }
  group_os_update_busy() { [ "$TEST_W_BUSY" = 1 ]; }

  # 1. Không có mục nào dọn được, cả hai thư mục đọc được, không bận
  TEST_W_ASSETS="$assets"; TEST_W_DOWNLOAD="$absent"; TEST_W_UPDATES="$updates"
  TEST_W_ASSETS_OK=1; TEST_W_UPDATES_OK=1; TEST_W_ACTION=""; TEST_W_BUSY=0
  out=$(group_os_update_menu 2>&1) || failed=1
  contains "$out" "$no_old_msg" || failed=1
  contains "$out" "$new_header" || failed=1
  contains "$out" '  1.00 KB  /System/Library/AssetsV2' || failed=1
  contains "$out" '  2.00 KB  /Library/Updates' || failed=1
  if contains "$out" 'Chỉ xem, không xóa:'; then failed=1; fi
  if contains "$out" "$old_suffix"; then failed=1; fi
  header_count=$(printf '%s\n' "$out" | grep -Fc "$new_header")
  [ "$header_count" -eq 1 ] || failed=1

  # 2. Có mục dọn được -> không in câu "Không có bản cập nhật cũ nào cần dọn."
  TEST_W_ACTION='macapp:/Applications/Install macOS Test.app	1.00 GB	/Applications/Install macOS Test.app	Bộ cài macOS, cần thì phải tải lại'
  out=$(group_os_update_menu 2>&1) || failed=1
  if contains "$out" "$no_old_msg"; then failed=1; fi
  contains "$out" "$new_header" || failed=1
  if contains "$out" "$old_suffix"; then failed=1; fi
  if contains "$out" 'Chỉ xem, không xóa:'; then failed=1; fi
  header_count=$(printf '%s\n' "$out" | grep -Fc "$new_header")
  [ "$header_count" -eq 1 ] || failed=1

  # 3. Có thư mục không đọc được -> không in câu "Không có bản cập nhật cũ nào cần dọn."
  TEST_W_ACTION=""; TEST_W_ASSETS_OK=0; TEST_W_UPDATES_OK=1; TEST_W_BUSY=0
  out=$(group_os_update_menu 2>&1) || failed=1
  if contains "$out" "$no_old_msg"; then failed=1; fi
  contains "$out" "$new_header" || failed=1
  contains "$out" '  không đọc được  /System/Library/AssetsV2' || failed=1
  if contains "$out" "$old_suffix"; then failed=1; fi

  # 4. Đang bận -> không in câu "Không có bản cập nhật cũ nào cần dọn.", giữ câu đang bận
  TEST_W_ASSETS_OK=1; TEST_W_UPDATES_OK=1; TEST_W_BUSY=1
  out=$(group_os_update_menu 2>&1) || failed=1
  if contains "$out" "$no_old_msg"; then failed=1; fi
  contains "$out" "$new_header" || failed=1
  contains "$out" "$busy_msg" || failed=1
  if contains "$out" "$old_suffix"; then failed=1; fi

  # 5. Chỉ có /Library/Updates -> tiêu đề mới in đúng 1 lần, không in đuôi cũ, không in câu không cần dọn
  TEST_W_ASSETS="$absent"; TEST_W_DOWNLOAD="$absent"; TEST_W_UPDATES="$updates"
  TEST_W_ASSETS_OK=0; TEST_W_UPDATES_OK=1; TEST_W_ACTION=""; TEST_W_BUSY=0
  out=$(group_os_update_menu 2>&1) || failed=1
  if contains "$out" "$no_old_msg"; then failed=1; fi
  contains "$out" "$new_header" || failed=1
  contains "$out" '  2.00 KB  /Library/Updates' || failed=1
  if contains "$out" '/System/Library/AssetsV2'; then failed=1; fi
  if contains "$out" 'Chỉ xem, không xóa:'; then failed=1; fi
  if contains "$out" "$old_suffix"; then failed=1; fi
  header_count=$(printf '%s\n' "$out" | grep -Fc "$new_header")
  [ "$header_count" -eq 1 ] || failed=1

  # 6. count = 0 và report_count = 0 -> giữ nguyên câu không tìm thấy, không in trùng
  TEST_W_ASSETS="$absent"; TEST_W_DOWNLOAD="$absent"; TEST_W_UPDATES="$absent"
  TEST_W_ASSETS_OK=0; TEST_W_UPDATES_OK=0; TEST_W_ACTION=""; TEST_W_BUSY=0
  out=$(group_os_update_menu 2>&1) || failed=1
  contains "$out" "$not_found_msg" || failed=1
  if contains "$out" "$no_old_msg"; then failed=1; fi
  if contains "$out" "$new_header"; then failed=1; fi

  # 7. Linux dùng tiêu đề và câu lệnh mới, in tiêu đề đúng 1 lần
  CLEANUP_OS=Linux
  local linux_new_header='Bạn có thể tự chạy các lệnh sau để dọn thêm:'
  local linux_dnf_line='  sudo dnf remove --oldinstallonly  (xóa các bản kernel cũ)'
  local linux_pac_line='  sudo paccache -r  (xóa gói cũ đã tải về, cần cài pacman-contrib)'
  local linux_fp_line='  flatpak uninstall --unused  (xóa thành phần Flatpak không còn dùng)'
  dnf() { return 0; }
  pacman() { return 0; }
  flatpak() { return 0; }
  TEST_W_ACTION=""; TEST_W_BUSY=0
  out=$(group_os_update_menu 2>&1) || failed=1
  unset -f dnf pacman flatpak
  contains "$out" "$linux_new_header" || failed=1
  contains "$out" "$linux_dnf_line" || failed=1
  contains "$out" "$linux_pac_line" || failed=1
  contains "$out" "$linux_fp_line" || failed=1
  if contains "$out" 'Chỉ xem, không xóa:'; then failed=1; fi
  if contains "$out" "$new_header"; then failed=1; fi
  if contains "$out" "$no_old_msg"; then failed=1; fi
  header_count=$(printf '%s\n' "$out" | grep -Fc "$linux_new_header")
  [ "$header_count" -eq 1 ] || failed=1

  # 7b. Linux chỉ có một công cụ -> tiêu đề 1 lần, chỉ hiện dòng tương ứng
  dnf() { return 0; }
  out=$(group_os_update_menu 2>&1) || failed=1
  unset -f dnf
  contains "$out" "$linux_new_header" || failed=1
  contains "$out" "$linux_dnf_line" || failed=1
  if contains "$out" "$linux_pac_line"; then failed=1; fi
  if contains "$out" "$linux_fp_line"; then failed=1; fi
  header_count=$(printf '%s\n' "$out" | grep -Fc "$linux_new_header")
  [ "$header_count" -eq 1 ] || failed=1

  # 7c. Linux chỉ có pacman
  pacman() { return 0; }
  out=$(group_os_update_menu 2>&1) || failed=1
  unset -f pacman
  contains "$out" "$linux_new_header" || failed=1
  contains "$out" "$linux_pac_line" || failed=1
  if contains "$out" "$linux_dnf_line"; then failed=1; fi
  if contains "$out" "$linux_fp_line"; then failed=1; fi
  header_count=$(printf '%s\n' "$out" | grep -Fc "$linux_new_header")
  [ "$header_count" -eq 1 ] || failed=1

  # 7d. Linux chỉ có flatpak
  flatpak() { return 0; }
  out=$(group_os_update_menu 2>&1) || failed=1
  unset -f flatpak
  contains "$out" "$linux_new_header" || failed=1
  contains "$out" "$linux_fp_line" || failed=1
  if contains "$out" "$linux_dnf_line"; then failed=1; fi
  if contains "$out" "$linux_pac_line"; then failed=1; fi
  header_count=$(printf '%s\n' "$out" | grep -Fc "$linux_new_header")
  [ "$header_count" -eq 1 ] || failed=1

  unset -f _gou_macos_assets_root _gou_macos_assets_download_root _gou_macos_updates_root \
    _gou_macos_assets_size _gou_macos_updates_size group_os_update_actions group_os_update_busy
  . "$SCRIPT_DIR/sh/lib/group_os_update.sh"

  # 8. Báo cáo cap-nhat-he-dieu-hanh.txt của mục 1 trên macOS
  local app="$root/app"
  local reports="$root/reports"
  local report_file
  mkdir -p "$app/sh" "$root/home" "$root/tmp" "$reports" || return 1
  cp "$SCRIPT_DIR/cleanup.sh" "$app/cleanup.sh"
  cp -R "$SCRIPT_DIR/sh/"* "$app/sh/"
  chmod +x "$app/cleanup.sh"
  awk -v assets_dir="$assets" -v absent_dir="$absent" -v updates_dir="$updates" -v reports_dir="$reports" '
    /^BANNER=/ {
      print "CLEANUP_OS=Darwin"
      print "CLEANUP_ELEVATED=0"
      print "report_root() { printf \"%s\\n\" \"" reports_dir "\"; }"
      print "_gou_macos_assets_root() { printf \"%s\\n\" \"" assets_dir "\"; }"
      print "_gou_macos_assets_download_root() { printf \"%s\\n\" \"" absent_dir "\"; }"
      print "_gou_macos_updates_root() { printf \"%s\\n\" \"" updates_dir "\"; }"
      print "_gou_macos_assets_size() { printf \"1024\\n\"; }"
      print "_gou_macos_updates_size() { printf \"2048\\n\"; }"
      print "group_os_update_actions() { :; }"
      print "group_os_update_busy() { return 1; }"
    }
    { print }
  ' "$app/cleanup.sh" > "$app/cleanup.sh.tmp" && mv "$app/cleanup.sh.tmp" "$app/cleanup.sh"
  chmod +x "$app/cleanup.sh"
  HOME="$root/home" TMPDIR="$root/tmp" sh -c 'printf "1\n\n12\n" | "$1"' _ "$app/cleanup.sh" >/dev/null 2>&1 || failed=1
  report_file=$(find "$reports" -type f -name 'cap-nhat-he-dieu-hanh.txt' 2>/dev/null | head -n 1)
  if [ -z "$report_file" ] || [ ! -f "$report_file" ]; then
    failed=1
  else
    grep -Fq "$no_old_msg" "$report_file" || failed=1
    grep -Fq "$new_header" "$report_file" || failed=1
    grep -Fq '  1.00 KB  /System/Library/AssetsV2' "$report_file" || failed=1
    grep -Fq '  2.00 KB  /Library/Updates' "$report_file" || failed=1
    if grep -Fq 'Chỉ xem, không xóa:' "$report_file"; then failed=1; fi
    if grep -Fq "$old_suffix" "$report_file"; then failed=1; fi
  fi

  CLEANUP_ELEVATED="$original_elev"
  if [ -n "$original_os" ]; then CLEANUP_OS="$original_os"; else unset CLEANUP_OS; fi
  [ "$failed" -eq 0 ]
}

run_case 'menu contract maps and rejects keys' test_menu_contract
run_case 'browser picker deletes only selected cache leaves' test_browser_picker
run_case 'browser process detection fails closed' test_browser_process_fail_closed
run_case 'browser allowlist and macOS exact base paths' test_browser_allowlist_and_mac_paths
run_case 'OS update lists without elevation' test_os_update_not_elevated_and_busy
run_case 'OS update runs chosen action once and rechecks busy state' test_os_update_action_and_busy_confirm
run_case 'malformed snap names are rejected' test_os_malformed_snap_name_rejected
run_case 'OS update parses apt journal snap and runs exact arguments' test_os_apt_journal_snap_parsing_and_exact_actions
run_case 'OS update Linux busy check uses exact names and status' test_os_busy_exact_names
run_case 'OS update snap detection checks exact Notes elements' test_os_snap_notes_column
run_case 'macOS update assets detect pending packages and fail closed' test_os_macos_pending_assets
run_case 'macOS fixed roots ignore environment variables' test_macos_fixed_roots_and_installer_format
run_case 'browser and OS update helpers keep caller variables unchanged' test_variable_scopes_do_not_leak
run_case 'OS update cancel and busy recheck omit freed-space output' test_os_update_cancel_and_busy_do_not_report_freed
run_case 'unknown browser path fails closed as running' test_browser_unknown_path_is_running
run_case 'elevated menus 1, 9, 10 scan multiple fake users' test_elevated_menus_scan_multiple_users
run_case 'elevated delete one user leaves other user intact' test_elevated_delete_one_user_keeps_other
run_case 'not elevated excludes other users and allowlist refuses' test_not_elevated_excludes_other_users
run_case 'elevated symlink in other user home is refused' test_elevated_symlink_in_other_user_refused
run_case 'elevated running-app guard skips other user entries' test_elevated_running_app_guard_skips
run_case 'elevated current home is not duplicated and keeps label' test_elevated_current_home_not_duplicated
run_case 'elevated menu 3 after menu 1 excludes groups 8 and 9' test_elevated_menu3_excludes_group8_and_9
run_case 'exported _GB_HOMES_CACHE and _GL_HOMES_CACHE are ignored' test_env_homes_cache_ignored
run_case 'macOS update wording and menu 1 report match contract' test_os_macos_wording_and_menu1_report

if [ "$FAILURES" -ne 0 ]; then
  printf 'FAIL: %d test case(s)\n' "$FAILURES"
  exit 1
fi
printf 'All browser and OS update Unix tests passed.\n'
