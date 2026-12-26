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

. "$SCRIPT_DIR/sh/lib/common.sh"
. "$SCRIPT_DIR/sh/lib/disk_info.sh"
. "$SCRIPT_DIR/sh/lib/group_browser.sh"
. "$SCRIPT_DIR/sh/lib/group_os_update.sh"
. "$SCRIPT_DIR/sh/lib/group_large.sh"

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
    output=$(printf '%s\n12\n' "$bad" | "$SCRIPT_DIR/cleanup.sh" 2>&1) || return 1
    contains "$output" 'Lựa chọn không hợp lệ.' || return 1
  done
  output=$(printf '1\n\n12\n' | "$SCRIPT_DIR/cleanup.sh" 2>&1) || return 1
  contains "$output" '  1. Xem trước những gì có thể dọn' || return 1
  contains "$output" '  12. Thoát ứng dụng (Q - quit)' || return 1
  contains "$output" 'Không gồm: cache trình duyệt (mục 9), dữ liệu lớn (mục 10), bản cập nhật hệ điều hành (mục 11).' || return 1
  printf '1\n\n12\n' | "$SCRIPT_DIR/cleanup.sh" >/dev/null 2>&1
  printf '2\n\n12\n' | "$SCRIPT_DIR/cleanup.sh" >/dev/null 2>&1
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
  contains "$output" '[ĐANG CHẠY - sẽ bỏ qua]' || return 1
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
  CLEANUP_OS=Linux
  for name in apt apt-get dpkg dnf yum zypper pacman snap; do
    pgrep() {
      [ "$1" = "-x" ] && [ "$2" = "$name" ] && return 0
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

test_macos_fixed_roots_and_installer_format() {
  local original_os="${CLEANUP_OS:-}"
  CLEANUP_OS=Darwin
  export CLEANUP_MACOS_APPLICATIONS_ROOT="$SANDBOX/moved-applications"
  export CLEANUP_MACOS_ASSETS_DOWNLOAD_ROOT="$SANDBOX/moved-download"
  export CLEANUP_MACOS_ASSETS_ROOT="$SANDBOX/moved-assets"
  export CLEANUP_MACOS_UPDATES_ROOT="$SANDBOX/moved-updates"
  [ "$(_gou_macos_applications_root)" = "/Applications" ] || return 1
  [ "$(_gou_macos_assets_download_root)" = "/System/Library/AssetsV2/downloadDir" ] || return 1
  [ "$(_gou_macos_assets_root)" = "/System/Library/AssetsV2" ] || return 1
  [ "$(_gou_macos_updates_root)" = "/Library/Updates" ] || return 1
  unset CLEANUP_MACOS_APPLICATIONS_ROOT CLEANUP_MACOS_ASSETS_DOWNLOAD_ROOT CLEANUP_MACOS_ASSETS_ROOT CLEANUP_MACOS_UPDATES_ROOT
  if [ -n "$original_os" ]; then CLEANUP_OS="$original_os"; else unset CLEANUP_OS; fi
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

run_case 'menu contract maps and rejects keys' test_menu_contract
run_case 'browser picker deletes only selected cache leaves' test_browser_picker
run_case 'browser process detection fails closed' test_browser_process_fail_closed
run_case 'browser allowlist and macOS exact base paths' test_browser_allowlist_and_mac_paths
run_case 'OS update lists without elevation' test_os_update_not_elevated_and_busy
run_case 'OS update runs chosen action once and rechecks busy state' test_os_update_action_and_busy_confirm
run_case 'malformed snap names are rejected' test_os_malformed_snap_name_rejected
run_case 'OS update parses apt journal snap and runs exact arguments' test_os_apt_journal_snap_parsing_and_exact_actions
run_case 'OS update Linux busy check uses exact names and status' test_os_busy_exact_names
run_case 'macOS fixed roots ignore environment variables' test_macos_fixed_roots_and_installer_format
run_case 'unknown browser path fails closed as running' test_browser_unknown_path_is_running

if [ "$FAILURES" -ne 0 ]; then
  printf 'FAIL: %d test case(s)\n' "$FAILURES"
  exit 1
fi
printf 'All browser and OS update Unix tests passed.\n'
