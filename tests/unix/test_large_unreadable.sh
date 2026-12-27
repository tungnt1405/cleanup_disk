#!/bin/bash
# Kiểm thử dữ liệu lớn (nhóm 8) khi có thư mục/thư mục con/thư mục cha glob không đọc được (Unix).
set -u

SCRIPT_DIR=$(CDPATH= cd -P "$(dirname "$0")/../.." && pwd -P)
SANDBOX=$(mktemp -d "${TMPDIR:-/tmp}/cleanup-large-unr-test.XXXXXX") || exit 1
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

make_sandbox_app() {
  local root="$1"
  local os="${2:-Darwin}"
  local elevated="${3:-0}"
  local min_bytes="${4:-1}"
  mkdir -p "$root/app/sh" "$root/home" "$root/tmp" "$root/reports"
  cp "$SCRIPT_DIR/cleanup.sh" "$root/app/cleanup.sh"
  cp -R "$SCRIPT_DIR/sh/"* "$root/app/sh/"
  chmod +x "$root/app/cleanup.sh"
  awk -v reports_dir="$root/reports" -v os="$os" -v elev="$elevated" -v minb="$min_bytes" '
    /^BANNER=/ {
      print "CLEANUP_ELEVATED=" elev
      print "CLEANUP_OS=" os
      print "CLEANUP_LARGE_MIN_BYTES=" minb
      print "report_root() { printf \"%s\\n\" \"" reports_dir "\"; }"
      print "group_os_update_actions() { :; }"
      print "group_os_update_busy() { return 1; }"
      print "pgrep() { return 1; }"
    }
    { print }
  ' "$root/app/cleanup.sh" > "$root/app/cleanup.sh.tmp" && mv "$root/app/cleanup.sh.tmp" "$root/app/cleanup.sh"
  chmod +x "$root/app/cleanup.sh"
}

new_env() {
  local label="$1"
  local os="${2:-Darwin}"
  restore_perms
  CURRENT_ROOT="$SANDBOX/$label"
  HOME="$CURRENT_ROOT/home"
  TMPDIR="$CURRENT_ROOT/tmp"
  CURRENT_REPORTS="$CURRENT_ROOT/reports"
  mkdir -p "$HOME" "$TMPDIR" "$CURRENT_REPORTS"
  export HOME TMPDIR
  CLEANUP_OS="$os"
  CLEANUP_ELEVATED=0
  CLEANUP_LARGE_MIN_BYTES=1
  pgrep() { return 1; }
  common_cleanup 2>/dev/null || true
  common_init || { fail "common_init ($label)"; exit 1; }
  report_reset
  if command -v group_large_unreadable_reset >/dev/null 2>&1; then
    group_large_unreadable_reset
  fi
}

make_file_kb() {
  local path="$1"
  local kb="$2"
  mkdir -p "$(dirname "$path")"
  dd if=/dev/zero of="$path" bs=1024 count="$kb" >/dev/null 2>&1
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

# =========================================================================
# 1. All-readable baseline (menu 1 & menu 10 & du-lieu-lon.txt)
# =========================================================================
new_env "all_readable" "Darwin"
make_sandbox_app "$CURRENT_ROOT" "Darwin" 0 1
make_file_kb "$HOME/Library/Caches/ms-playwright/browser.bin" 64

OUT_M1=$(HOME="$HOME" TMPDIR="$TMPDIR" sh -c 'printf "1\n\n12\n" | "$1"' _ "$CURRENT_ROOT/app/cleanup.sh" 2>&1)
assert_contains "all-readable menu 1: part 7 header" "$OUT_M1" "[7/8] Dữ liệu lớn"
assert_contains "all-readable menu 1: 1 item" "$OUT_M1" "(1 mục)"
assert_not_contains "all-readable menu 1: no unreadable line" "$OUT_M1" "Không đọc được:"
assert_not_contains "all-readable menu 1: no lower total note" "$OUT_M1" "Tổng có thể thấp hơn thực tế."
assert_not_contains "all-readable menu 1: no FDA note" "$OUT_M1" "Full Disk Access"
assert_not_contains "all-readable menu 1: no grand total note" "$OUT_M1" "Lưu ý: phần 7"

REPORT_FILE=$(find "$CURRENT_REPORTS" -type f -name 'du-lieu-lon.txt' | head -n 1)
if [ -n "$REPORT_FILE" ] && [ -f "$REPORT_FILE" ]; then
  REP_TXT=$(cat "$REPORT_FILE")
  assert_not_contains "all-readable report: no unreadable line" "$REP_TXT" "Không đọc được:"
  SUMMARY_FILE="$(dirname "$REPORT_FILE")/tong-ket.txt"
  if [ -f "$SUMMARY_FILE" ]; then
    SUM_TXT=$(cat "$SUMMARY_FILE")
    assert_not_contains "all-readable summary: no unreadable marker" "$SUM_TXT" "không đọc được"
  else
    fail "all-readable summary: tong-ket.txt missing"
  fi
else
  fail "all-readable report: du-lieu-lon.txt missing"
fi

OUT_M10=$(HOME="$HOME" TMPDIR="$TMPDIR" sh -c 'printf "10\n\n\n12\n" | "$1"' _ "$CURRENT_ROOT/app/cleanup.sh" 2>&1)
assert_contains "all-readable menu 10: shows item [1]" "$OUT_M10" "[1] "
assert_not_contains "all-readable menu 10: no unreadable line" "$OUT_M10" "Không đọc được:"

# =========================================================================
# 2. Unreadable cases (require non-root for chmod 000)
# =========================================================================
if [ "$(id -u)" -eq 0 ]; then
  skip "chmod 000 tests (running as root)"
else
  # -----------------------------------------------------------------------
  # 2a. Unreadable candidate (with spaces!) next to a readable one
  # -----------------------------------------------------------------------
  new_env "mixed_darwin" "Darwin"
  make_sandbox_app "$CURRENT_ROOT" "Darwin" 0 1
  READABLE_DIR="$HOME/Library/Caches/ms-playwright"
  UNR_DIR="$HOME/Library/Application Support/Google/Chrome/OptGuideOnDeviceModel"
  make_file_kb "$READABLE_DIR/browser.bin" 64
  make_file_kb "$UNR_DIR/weights.bin" 128
  chmod 000 "$UNR_DIR"
  track_chmod "$UNR_DIR"

  # Direct scan: empty stderr, readable in manifest, unreadable NOT in manifest
  ERR_FILE="$CURRENT_ROOT/scan.err"
  OUT_FILE="$CURRENT_ROOT/scan.out"
  group_large_scan >"$OUT_FILE" 2>"$ERR_FILE"
  assert_eq "mixed scan: empty stdout" "$(cat "$OUT_FILE")" ""
  assert_eq "mixed scan: empty stderr" "$(cat "$ERR_FILE")" ""
  if manifest_has_path "$READABLE_DIR"; then
    pass "mixed scan: readable in manifest"
  else
    fail "mixed scan: readable missing from manifest"
  fi
  if manifest_has_path "$UNR_DIR"; then
    fail "mixed scan: unreadable must not be in manifest"
  else
    pass "mixed scan: unreadable excluded from manifest"
  fi
  if command -v group_large_unreadable >/dev/null 2>&1 && group_large_unreadable; then
    pass "mixed scan: group_large_unreadable returns 0"
  else
    fail "mixed scan: group_large_unreadable should return 0"
  fi

  # Menu 1 (Darwin)
  OUT_M1=$(HOME="$HOME" TMPDIR="$TMPDIR" sh -c 'printf "1\n\n12\n" | "$1"' _ "$CURRENT_ROOT/app/cleanup.sh" 2>&1)
  PART7_MIXED=$(printf '%s\n' "$OUT_M1" | awk '/^\[7\/8\]/{flag=1} /^\[8\/8\]/{flag=0} flag{print}')
  if [ -n "$PART7_MIXED" ]; then
    pass "mixed menu 1: part 7 block is non-empty"
  else
    fail "mixed menu 1: part 7 block is empty"
  fi
  assert_contains "mixed menu 1: keeps total for measured (1 mục)" "$PART7_MIXED" "Có thể dọn:"
  assert_contains "mixed menu 1: part 7 has (1 mục)" "$PART7_MIXED" "(1 mục)"
  assert_contains "mixed menu 1: lists unreadable path with spaces" "$OUT_M1" "  Không đọc được: $UNR_DIR"
  assert_contains "mixed menu 1: prints lower total note" "$OUT_M1" "  Tổng có thể thấp hơn thực tế."
  assert_contains "mixed menu 1: prints macOS FDA steps" "$OUT_M1" "Cách cấp quyền để xem đầy đủ:"
  assert_contains "mixed menu 1: prints grand total note" "$OUT_M1" "phần 7"
  assert_contains "mixed menu 1: grand total note mentions lower" "$OUT_M1" "thấp hơn thực tế"
  FDA_CNT=$(printf '%s\n' "$OUT_M1" | grep -Fc "Cách cấp quyền để xem đầy đủ:")
  assert_eq "mixed menu 1: FDA steps shown once" "$FDA_CNT" "1"

  REPORT_FILE=$(find "$CURRENT_REPORTS" -type f -name 'du-lieu-lon.txt' | head -n 1)
  if [ -n "$REPORT_FILE" ] && [ -f "$REPORT_FILE" ]; then
    REP_TXT=$(cat "$REPORT_FILE")
    assert_contains "mixed report: has readable item" "$REP_TXT" "$READABLE_DIR"
    assert_contains "mixed report: has unreadable line" "$REP_TXT" "  Không đọc được: $UNR_DIR"
    assert_contains "mixed report: has lower total note" "$REP_TXT" "  Tổng có thể thấp hơn thực tế."
    assert_contains "mixed report: has FDA steps" "$REP_TXT" "Cách cấp quyền để xem đầy đủ:"
    SUMMARY_FILE="$(dirname "$REPORT_FILE")/tong-ket.txt"
    SUM_TXT=$(cat "$SUMMARY_FILE")
    assert_contains "mixed summary: marks partial unreadable" "$SUM_TXT" "1 mục, có phần không đọc được"
  else
    fail "mixed report: du-lieu-lon.txt missing"
  fi

  # Menu 10: numbering unaffected, select [1] + XOA deletes readable and leaves unreadable untouched
  OUT_M10=$(HOME="$HOME" TMPDIR="$TMPDIR" sh -c 'printf "10\n1\nXOA\n\n12\n" | "$1"' _ "$CURRENT_ROOT/app/cleanup.sh" 2>&1)
  assert_contains "mixed menu 10: readable is [1]" "$OUT_M10" "[1] "
  assert_not_contains "mixed menu 10: no [2]" "$OUT_M10" "[2] "
  assert_contains "mixed menu 10: lists unreadable path" "$OUT_M10" "  Không đọc được: $UNR_DIR"
  assert_contains "mixed menu 10: prints lower total note" "$OUT_M10" "  Tổng có thể thấp hơn thực tế."
  assert_contains "mixed menu 10: prints FDA steps" "$OUT_M10" "Cách cấp quyền để xem đầy đủ:"
  if [ ! -e "$READABLE_DIR" ]; then
    pass "mixed menu 10: XOA deleted readable dir"
  else
    fail "mixed menu 10: XOA should have deleted readable dir"
  fi
  if [ -d "$UNR_DIR" ]; then
    pass "mixed menu 10: unreadable dir untouched after XOA"
  else
    fail "mixed menu 10: unreadable dir was touched"
  fi

  # Menu 3 after menu 1 offers nothing from group 8
  make_file_kb "$READABLE_DIR/browser.bin" 64
  OUT_M3=$(HOME="$HOME" TMPDIR="$TMPDIR" sh -c 'printf "1\n\n3\nn\n\n12\n" | "$1"' _ "$CURRENT_ROOT/app/cleanup.sh" 2>&1)
  M3_PART=$(printf '%s\n' "$OUT_M3" | awk '/^\[1\/5\]/{flag=1} flag{print}')
  assert_not_contains "menu 3: no unreadable path" "$M3_PART" "$UNR_DIR"
  assert_not_contains "menu 3: no readable group 8 path" "$M3_PART" "$READABLE_DIR"
  assert_not_contains "menu 3: no Dữ liệu lớn section" "$M3_PART" "Không đọc được:"
  restore_perms

  # -----------------------------------------------------------------------
  # 2b. Only unreadable candidate (Darwin)
  # -----------------------------------------------------------------------
  new_env "only_unr_darwin" "Darwin"
  make_sandbox_app "$CURRENT_ROOT" "Darwin" 0 1
  UNR_DIR="$HOME/Library/Application Support/Google/Chrome/OptGuideOnDeviceModel"
  make_file_kb "$UNR_DIR/weights.bin" 128
  chmod 000 "$UNR_DIR"
  track_chmod "$UNR_DIR"

  OUT_M1=$(HOME="$HOME" TMPDIR="$TMPDIR" sh -c 'printf "1\n\n12\n" | "$1"' _ "$CURRENT_ROOT/app/cleanup.sh" 2>&1)
  PART7_ONLY=$(printf '%s\n' "$OUT_M1" | awk '/^\[7\/8\]/{flag=1} /^\[8\/8\]/{flag=0} flag{print}')
  if [ -n "$PART7_ONLY" ]; then
    pass "only-unr menu 1: part 7 block is non-empty"
  else
    fail "only-unr menu 1: part 7 block is empty"
  fi
  assert_contains "only-unr menu 1: shows Dữ liệu lớn: không đọc được" "$PART7_ONLY" "  Dữ liệu lớn: không đọc được"
  assert_not_contains "only-unr menu 1: does not show 0 mục for part 7" "$PART7_ONLY" "Có thể dọn: 0.00 B (0 mục)"
  assert_contains "only-unr menu 1: lists unreadable path" "$OUT_M1" "  Không đọc được: $UNR_DIR"
  assert_contains "only-unr menu 1: prints lower total note" "$OUT_M1" "  Tổng có thể thấp hơn thực tế."
  assert_contains "only-unr menu 1: prints FDA steps" "$OUT_M1" "Cách cấp quyền để xem đầy đủ:"

  REPORT_FILE=$(find "$CURRENT_REPORTS" -type f -name 'du-lieu-lon.txt' | head -n 1)
  if [ -n "$REPORT_FILE" ] && [ -f "$REPORT_FILE" ]; then
    REP_TXT=$(cat "$REPORT_FILE")
    assert_contains "only-unr menu 1 report: written with path" "$REP_TXT" "  Không đọc được: $UNR_DIR"
    SUMMARY_FILE="$(dirname "$REPORT_FILE")/tong-ket.txt"
    SUM_TXT=$(cat "$SUMMARY_FILE")
    assert_contains "only-unr summary: marks group 8 unreadable" "$SUM_TXT" "Dữ liệu lớn: không đọc được"
  else
    fail "only-unr menu 1 report: du-lieu-lon.txt should be written"
  fi

  # Menu 10: must NOT print "Không tìm thấy dữ liệu lớn nào." and must NOT prompt for selection
  rm -rf "$CURRENT_REPORTS"/*
  OUT_M10=$(HOME="$HOME" TMPDIR="$TMPDIR" sh -c 'printf "10\n\n12\n" | "$1"' _ "$CURRENT_ROOT/app/cleanup.sh" 2>&1)
  assert_not_contains "only-unr menu 10: no 'Không tìm thấy dữ liệu lớn nào.'" "$OUT_M10" "Không tìm thấy dữ liệu lớn nào."
  assert_not_contains "only-unr menu 10: does not ask for selection" "$OUT_M10" "Nhập số mục cần xóa"
  assert_contains "only-unr menu 10: lists unreadable path" "$OUT_M10" "  Không đọc được: $UNR_DIR"
  assert_contains "only-unr menu 10: prints lower total note" "$OUT_M10" "  Tổng có thể thấp hơn thực tế."
  assert_contains "only-unr menu 10: prints FDA steps" "$OUT_M10" "Cách cấp quyền để xem đầy đủ:"
  REPORT_FILE10=$(find "$CURRENT_REPORTS" -type f -name 'du-lieu-lon.txt' | head -n 1)
  if [ -n "$REPORT_FILE10" ] && [ -f "$REPORT_FILE10" ]; then
    pass "only-unr menu 10 report: du-lieu-lon.txt written"
  else
    fail "only-unr menu 10 report: du-lieu-lon.txt missing"
  fi
  restore_perms

  # -----------------------------------------------------------------------
  # 2c. Only unreadable on Linux (no FDA line)
  # -----------------------------------------------------------------------
  new_env "only_unr_linux" "Linux"
  make_sandbox_app "$CURRENT_ROOT" "Linux" 0 1
  UNR_DIR="$HOME/.config/google-chrome/OptGuideOnDeviceModel"
  make_file_kb "$UNR_DIR/weights.bin" 64
  chmod 000 "$UNR_DIR"
  track_chmod "$UNR_DIR"

  OUT_M10=$(HOME="$HOME" TMPDIR="$TMPDIR" sh -c 'printf "10\n\n12\n" | "$1"' _ "$CURRENT_ROOT/app/cleanup.sh" 2>&1)
  assert_contains "linux only-unr: lists unreadable path" "$OUT_M10" "  Không đọc được: $UNR_DIR"
  assert_contains "linux only-unr: prints lower total note" "$OUT_M10" "  Tổng có thể thấp hơn thực tế."
  assert_not_contains "linux only-unr: omits macOS FDA note" "$OUT_M10" "Full Disk Access"
  assert_contains "linux only-unr: prints sudo steps" "$OUT_M10" 'sudo HOME="$HOME" bash'
  restore_perms

  # -----------------------------------------------------------------------
  # 2d. Unreadable subdirectory inside candidate dir
  # -----------------------------------------------------------------------
  new_env "unr_subdir" "Darwin"
  PARENT_DIR="$HOME/.cache/huggingface/hub"
  SUB_DIR="$PARENT_DIR/models--locked"
  make_file_kb "$PARENT_DIR/public.bin" 64
  make_file_kb "$SUB_DIR/secret.bin" 128
  chmod 000 "$SUB_DIR"
  track_chmod "$SUB_DIR"

  ERR_FILE="$CURRENT_ROOT/sub.err"
  group_large_scan 2>"$ERR_FILE"
  assert_eq "unr subdir: empty stderr" "$(cat "$ERR_FILE")" ""
  if manifest_has_path "$PARENT_DIR"; then
    fail "unr subdir: partially measured dir must not be in manifest"
  else
    pass "unr subdir: partially measured dir excluded from manifest"
  fi
  if command -v group_large_unreadable >/dev/null 2>&1 && group_large_unreadable; then
    UNR_OUT=$(group_large_print_unreadable 2>/dev/null)
    assert_contains "unr subdir: reports parent candidate" "$UNR_OUT" "  Không đọc được: $PARENT_DIR"
  else
    fail "unr subdir: group_large_unreadable should return 0"
  fi
  restore_perms

  # -----------------------------------------------------------------------
  # 2e. Unreadable glob parents (browser_recordings, Parallels/Downloads, iPhone Software Updates)
  # -----------------------------------------------------------------------
  new_env "unr_glob_parents" "Darwin"
  REC_PARENT="$HOME/.gemini/antigravity/browser_recordings"
  PAR_PARENT="$HOME/Library/Parallels/Downloads"
  IPSW_PARENT="$HOME/Library/iTunes/iPhone Software Updates"
  make_file_kb "$REC_PARENT/rec1/frame.bin" 64
  make_file_kb "$PAR_PARENT/ubuntu.iso" 64
  make_file_kb "$IPSW_PARENT/ios.ipsw" 64
  chmod 000 "$REC_PARENT" "$PAR_PARENT" "$IPSW_PARENT"
  track_chmod "$REC_PARENT"
  track_chmod "$PAR_PARENT"
  track_chmod "$IPSW_PARENT"

  ERR_FILE="$CURRENT_ROOT/glob.err"
  group_large_scan 2>"$ERR_FILE"
  assert_eq "unr glob parents: empty stderr" "$(cat "$ERR_FILE")" ""
  assert_eq "unr glob parents: manifest count is 0" "$(manifest_count)" "0"
  if command -v group_large_unreadable >/dev/null 2>&1 && group_large_unreadable; then
    UNR_OUT=$(group_large_print_unreadable 2>/dev/null)
    assert_contains "unr glob parents: reports browser_recordings" "$UNR_OUT" "  Không đọc được: $REC_PARENT"
    assert_contains "unr glob parents: reports Parallels/Downloads" "$UNR_OUT" "  Không đọc được: $PAR_PARENT"
    assert_contains "unr glob parents: reports iPhone Software Updates" "$UNR_OUT" "  Không đọc được: $IPSW_PARENT"
  else
    fail "unr glob parents: group_large_unreadable should return 0"
  fi
  restore_perms

  # -----------------------------------------------------------------------
  # 2f. Symlink, project dir, and below-threshold NOT reported as unreadable
  # -----------------------------------------------------------------------
  new_env "not_unreadable_reasons" "Darwin"
  # Symlink candidate
  SYM_TARGET="$CURRENT_ROOT/sym_target"
  make_file_kb "$SYM_TARGET/big.bin" 128
  mkdir -p "$HOME/Library/Caches"
  ln -s "$SYM_TARGET" "$HOME/Library/Caches/ms-playwright"
  # Project dir candidate
  PROJ_DIR="$HOME/Library/Caches/Cypress"
  mkdir -p "$PROJ_DIR/.git"
  make_file_kb "$PROJ_DIR/file.bin" 128
  # Below-threshold readable candidate
  SMALL_DIR="$HOME/.cache/puppeteer"
  make_file_kb "$SMALL_DIR/small.bin" 4
  CLEANUP_LARGE_MIN_BYTES=10485760

  group_large_scan 2>/dev/null
  if command -v group_large_unreadable >/dev/null 2>&1 && group_large_unreadable; then
    fail "exclusions: symlink/project/below-threshold must not trigger unreadable"
  else
    pass "exclusions: symlink/project/below-threshold not reported as unreadable"
  fi
  assert_eq "exclusions: manifest count is 0" "$(manifest_count)" "0"

  # -----------------------------------------------------------------------
  # 2g. State reset between two scans
  # -----------------------------------------------------------------------
  new_env "state_reset" "Darwin"
  UNR_DIR="$HOME/Library/Application Support/Google/Chrome/OptGuideOnDeviceModel"
  make_file_kb "$UNR_DIR/weights.bin" 64
  chmod 000 "$UNR_DIR"
  track_chmod "$UNR_DIR"
  group_large_scan 2>/dev/null
  if command -v group_large_unreadable >/dev/null 2>&1 && group_large_unreadable; then
    pass "state reset: first scan sets unreadable"
  else
    fail "state reset: first scan should set unreadable"
  fi
  restore_perms
  group_large_scan 2>/dev/null
  if command -v group_large_unreadable >/dev/null 2>&1 && group_large_unreadable; then
    fail "state reset: second readable scan must clear unreadable"
  else
    pass "state reset: second readable scan clears unreadable"
  fi

  # -----------------------------------------------------------------------
  # 2h. Environment preset ignored
  # -----------------------------------------------------------------------
  new_env "env_preset" "Darwin"
  ENV_OUT=$(HOME="$HOME" TMPDIR="$TMPDIR" CLEANUP_OS=Darwin CLEANUP_LARGE_MIN_BYTES=1 \
    GROUP_LARGE_UNREADABLE=1 GROUP_LARGE_UNREADABLE_PATHS="/fake/env/path" \
    bash -c '
      . "$1/sh/lib/common.sh"
      . "$1/sh/lib/group_large.sh"
      pgrep() { return 1; }
      common_init >/dev/null || exit 2
      if command -v group_large_unreadable >/dev/null 2>&1 && group_large_unreadable; then
        common_cleanup
        printf "PRESET_LEAK_LOAD\n"
        exit 0
      fi
      group_large_scan 2>/dev/null
      if command -v group_large_unreadable >/dev/null 2>&1 && group_large_unreadable; then
        common_cleanup
        printf "PRESET_LEAK_SCAN\n"
        exit 0
      fi
      common_cleanup
      printf "CLEAN\n"
    ' _ "$SCRIPT_DIR")
  assert_eq "env preset: ignored at load and scan" "$ENV_OUT" "CLEAN"

  # -----------------------------------------------------------------------
  # 2i. Vanished file during du (ENOENT only vs mixed vs empty stderr vs candidate gone)
  # -----------------------------------------------------------------------
  new_env "du_enoent_only" "Darwin"
  VANISH_DIR="$HOME/Library/Caches/ms-playwright"
  make_file_kb "$VANISH_DIR/browser.bin" 64
  du() {
    command du "$@"
    printf 'du: %s/tmp1: No such file or directory\n' "$VANISH_DIR" >&2
    return 1
  }
  ERR_FILE="$CURRENT_ROOT/du_enoent.err"
  group_large_scan 2>"$ERR_FILE"
  unset -f du
  assert_eq "du enoent-only: empty stderr" "$(cat "$ERR_FILE")" ""
  if manifest_has_path "$VANISH_DIR"; then
    pass "du enoent-only: measured and added to manifest"
  else
    fail "du enoent-only: should be measured and added to manifest"
  fi
  if group_large_unreadable; then
    fail "du enoent-only: must not be marked unreadable"
  else
    pass "du enoent-only: not marked unreadable"
  fi

  new_env "du_mixed_err" "Darwin"
  MIX_DIR="$HOME/Library/Caches/ms-playwright"
  make_file_kb "$MIX_DIR/browser.bin" 64
  du() {
    command du "$@"
    printf 'du: %s/tmp1: No such file or directory\n' "$MIX_DIR" >&2
    printf 'du: %s/locked: Permission denied\n' "$MIX_DIR" >&2
    return 1
  }
  ERR_FILE="$CURRENT_ROOT/du_mixed.err"
  group_large_scan 2>"$ERR_FILE"
  unset -f du
  assert_eq "du mixed-err: empty stderr" "$(cat "$ERR_FILE")" ""
  if manifest_has_path "$MIX_DIR"; then
    fail "du mixed-err: must not be in manifest"
  else
    pass "du mixed-err: excluded from manifest"
  fi
  if group_large_unreadable; then
    pass "du mixed-err: marked unreadable"
  else
    fail "du mixed-err: should be marked unreadable"
  fi

  new_env "du_empty_err" "Darwin"
  EMPTY_ERR_DIR="$HOME/Library/Caches/ms-playwright"
  make_file_kb "$EMPTY_ERR_DIR/browser.bin" 64
  du() {
    command du "$@"
    return 1
  }
  group_large_scan 2>/dev/null
  unset -f du
  if manifest_has_path "$EMPTY_ERR_DIR"; then
    fail "du empty-err: must not be in manifest"
  else
    pass "du empty-err: excluded from manifest"
  fi
  if group_large_unreadable; then
    pass "du empty-err: marked unreadable"
  else
    fail "du empty-err: should be marked unreadable"
  fi

  new_env "du_cand_gone" "Darwin"
  GONE_DIR="$HOME/Library/Caches/ms-playwright"
  make_file_kb "$GONE_DIR/browser.bin" 64
  du() {
    command du "$@"
    rm -rf -- "$GONE_DIR"
    printf 'du: %s: No such file or directory\n' "$GONE_DIR" >&2
    return 1
  }
  group_large_scan 2>/dev/null
  unset -f du
  if manifest_has_path "$GONE_DIR"; then
    fail "du cand-gone: must not be in manifest"
  else
    pass "du cand-gone: excluded from manifest"
  fi
  if group_large_unreadable; then
    fail "du cand-gone: must not be marked unreadable"
  else
    pass "du cand-gone: not marked unreadable"
  fi

  # -----------------------------------------------------------------------
  # 2j. Menu 1 part 7 when report_begin fails: no duplicate lines
  # -----------------------------------------------------------------------
  count_occurrences() {
    local text="$1"
    local needle="$2"
    printf '%s\n' "$text" | grep -Fc -- "$needle" 2>/dev/null || true
  }

  new_env "no_report_mixed" "Darwin"
  make_sandbox_app "$CURRENT_ROOT" "Darwin" 0 1
  READABLE_DIR="$HOME/Library/Caches/ms-playwright"
  UNR_DIR="$HOME/Library/Application Support/Google/Chrome/OptGuideOnDeviceModel"
  make_file_kb "$READABLE_DIR/browser.bin" 64
  make_file_kb "$UNR_DIR/weights.bin" 128
  chmod 000 "$UNR_DIR"
  track_chmod "$UNR_DIR"

  # Inject report_begin stub right before the main loop (after report.sh is sourced)
  awk '/^while :;/ { print "report_begin() { return 1; }" } { print }' "$CURRENT_ROOT/app/cleanup.sh" > "$CURRENT_ROOT/app/cleanup.sh.tmp" && mv "$CURRENT_ROOT/app/cleanup.sh.tmp" "$CURRENT_ROOT/app/cleanup.sh"
  chmod +x "$CURRENT_ROOT/app/cleanup.sh"

  OUT_M1=$(HOME="$HOME" TMPDIR="$TMPDIR" sh -c 'printf "1\n\n12\n" | "$1"' _ "$CURRENT_ROOT/app/cleanup.sh" 2>&1)
  PART7=$(printf '%s\n' "$OUT_M1" | awk '/^\[7\/8\]/{flag=1} /^\[8\/8\]/{flag=0} flag{print}')
  assert_eq "no-report mixed: unreadable path count" "$(count_occurrences "$PART7" "  Không đọc được: $UNR_DIR")" "1"
  assert_eq "no-report mixed: lower total note count" "$(count_occurrences "$PART7" "  Tổng có thể thấp hơn thực tế.")" "1"
  assert_eq "no-report mixed: FDA steps count in part 7" "$(count_occurrences "$PART7" "Cách cấp quyền để xem đầy đủ:")" "0"
  assert_eq "no-report mixed: FDA steps count overall" "$(count_occurrences "$OUT_M1" "Cách cấp quyền để xem đầy đủ:")" "1"
  restore_perms

  new_env "no_report_only_unr" "Darwin"
  make_sandbox_app "$CURRENT_ROOT" "Darwin" 0 1
  UNR_DIR="$HOME/Library/Application Support/Google/Chrome/OptGuideOnDeviceModel"
  make_file_kb "$UNR_DIR/weights.bin" 128
  chmod 000 "$UNR_DIR"
  track_chmod "$UNR_DIR"
  awk '/^while :;/ { print "report_begin() { return 1; }" } { print }' "$CURRENT_ROOT/app/cleanup.sh" > "$CURRENT_ROOT/app/cleanup.sh.tmp" && mv "$CURRENT_ROOT/app/cleanup.sh.tmp" "$CURRENT_ROOT/app/cleanup.sh"
  chmod +x "$CURRENT_ROOT/app/cleanup.sh"

  OUT_M1=$(HOME="$HOME" TMPDIR="$TMPDIR" sh -c 'printf "1\n\n12\n" | "$1"' _ "$CURRENT_ROOT/app/cleanup.sh" 2>&1)
  PART7=$(printf '%s\n' "$OUT_M1" | awk '/^\[7\/8\]/{flag=1} /^\[8\/8\]/{flag=0} flag{print}')
  assert_eq "no-report only-unr: unreadable path count" "$(count_occurrences "$PART7" "  Không đọc được: $UNR_DIR")" "1"
  assert_eq "no-report only-unr: lower total note count" "$(count_occurrences "$PART7" "  Tổng có thể thấp hơn thực tế.")" "1"
  assert_eq "no-report only-unr: FDA steps count in part 7" "$(count_occurrences "$PART7" "Cách cấp quyền để xem đầy đủ:")" "0"
  assert_eq "no-report only-unr: FDA steps count overall" "$(count_occurrences "$OUT_M1" "Cách cấp quyền để xem đầy đủ:")" "1"
  restore_perms

  # -----------------------------------------------------------------------
  # 2l. TERM_PROGRAM mapping, unknown escape value, Linux root vs non-root
  # -----------------------------------------------------------------------
  for pair in \
    "Apple_Terminal|Terminal" \
    "iTerm.app|iTerm" \
    "vscode|Visual Studio Code" \
    "WarpTerminal|Warp" \
    "ghostty|Ghostty" \
    "WezTerm|WezTerm" \
    "UnknownApp|ứng dụng Terminal bạn đang dùng" \
    "|ứng dụng Terminal bạn đang dùng"; do
    tp="${pair%%|*}"
    want="${pair#*|}"
    got=$(CLEANUP_OS=Darwin TERM_PROGRAM="$tp" print_permission_help)
    assert_contains "TERM_PROGRAM='$tp' maps to '$want'" "$got" "Bật công tắc cho $want."
  done
  EVIL_TP=$'Bad\033[31mTerm\007'
  EVIL_OUT=$(CLEANUP_OS=Darwin TERM_PROGRAM="$EVIL_TP" print_permission_help)
  assert_contains "unknown TERM_PROGRAM with escapes uses fallback" "$EVIL_OUT" "ứng dụng Terminal bạn đang dùng"
  assert_not_contains "unknown TERM_PROGRAM never leaks raw value" "$EVIL_OUT" "Bad"

  LINUX_NONROOT=$(CLEANUP_OS=Linux CLEANUP_ELEVATED=0 CLEANUP_SCRIPT_PATH="/tmp/dir with spaces/cleanup.sh" _GAI_DAYS=14 print_permission_help)
  assert_contains "linux non-root shows sudo HOME" "$LINUX_NONROOT" 'sudo HOME="$HOME" bash "/tmp/dir with spaces/cleanup.sh" --ai-days 14'
  assert_not_contains "linux non-root omits FDA" "$LINUX_NONROOT" "Full Disk Access"

  LINUX_UNSAFE=$(CLEANUP_OS=Linux CLEANUP_ELEVATED=0 CLEANUP_SCRIPT_PATH='/tmp/bad$path/cleanup.sh' _GAI_DAYS=7 print_permission_help)
  assert_contains "linux unsafe path falls back to cleanup.sh" "$LINUX_UNSAFE" 'sudo HOME="$HOME" bash cleanup.sh'

  LINUX_ROOT=$(CLEANUP_OS=Linux CLEANUP_ELEVATED=1 print_permission_help)
  assert_contains "linux root shows protected message" "$LINUX_ROOT" "Một số thư mục được hệ điều hành bảo vệ nên không đọc được, kể cả khi có quyền cao nhất."
  assert_not_contains "linux root omits sudo command" "$LINUX_ROOT" "sudo HOME="

  MAC_ROOT=$(CLEANUP_OS=Darwin CLEANUP_ELEVATED=1 TERM_PROGRAM=Apple_Terminal print_permission_help)
  assert_contains "macOS root still shows FDA steps" "$MAC_ROOT" "Cách cấp quyền để xem đầy đủ:"

  # -----------------------------------------------------------------------
  # 2k. _print_summary must NOT print group 8 unreadable note
  # -----------------------------------------------------------------------
  SUM_BODY=$(awk '/^_print_summary\(\)/{flag=1} /^\}/{if(flag){print; flag=0}} flag{print}' "$SCRIPT_DIR/cleanup.sh")
  assert_not_contains "_print_summary: no group_large_unreadable check" "$SUM_BODY" "group_large_unreadable"
  PREV_BODY=$(awk '/^_print_preview_summary\(\)/{flag=1} /^\}/{if(flag){print; flag=0}} flag{print}' "$SCRIPT_DIR/cleanup.sh")
  assert_contains "_print_preview_summary: keeps group_large_unreadable check" "$PREV_BODY" "group_large_unreadable"
fi

printf '\nSummary: %d passed, %d failed, %d skipped\n' "$PASS_COUNT" "$FAIL_COUNT" "$SKIP_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
