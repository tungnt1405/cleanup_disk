#!/bin/bash
# Kiểm thử chức năng lưu báo cáo đối soát (Unix, bash 3.2-compatible, chạy trong sandbox).

set -u

REPO_DIR=$(CDPATH= cd -P "$(dirname "$0")/../.." && pwd -P)
SANDBOX=$(mktemp -d "${TMPDIR:-/tmp}/cleanup-report-test.XXXXXX") || exit 1
SANDBOX=$(CDPATH= cd -P "$SANDBOX" && pwd -P) || exit 1

HOME="$SANDBOX/home with spaces"
TMPDIR="$SANDBOX/tmp with spaces"
export HOME TMPDIR
mkdir -p "$HOME" "$TMPDIR"

cleanup_all() {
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

contains() {
  case "$1" in
    *"$2"*) return 0 ;;
    *) return 1 ;;
  esac
}

not_contains() {
  case "$1" in
    *"$2"*) return 1 ;;
    *) return 0 ;;
  esac
}

# Tạo bản sao sandbox của cleanup.sh + sh/ (luôn copy từ REPO_DIR)
make_app_copy() {
  local dst="$1"
  local mode="${2:-curl}"
  mkdir -p "$dst/sh" || return 1
  cp "$REPO_DIR/cleanup.sh" "$dst/cleanup.sh" || return 1
  cp -R "$REPO_DIR/sh/"* "$dst/sh/" || return 1
  chmod +x "$dst/cleanup.sh" || return 1
  if [ "$mode" = "clone" ]; then
    mkdir -p "$dst/.git" || return 1
  elif [ "$mode" = "clone-file" ]; then
    printf 'gitdir: /nowhere\n' > "$dst/.git" || return 1
  fi
}

# Chèn fixture giả lập cho group_system (group 2) vào bản sao sandbox để tránh quét dữ liệu thật
inject_fixture_scan() {
  local copy="$1"
  local f1="$2"
  local f2="$3"
  awk -v f1="$f1" -v f2="$f2" '
    /^while :; do$/ {
      print "group_system_scan() {"
      print "  manifest_add 2 file \"" f1 "\""
      print "  manifest_add 2 file \"" f2 "\""
      print "}"
      print "group_system_allowed() {"
      print "  [ \"${1:-}\" = \"" f1 "\" ] || [ \"${1:-}\" = \"" f2 "\" ]"
      print "}"
      print "group_ai_scan() { return 0; }"
      print "group_zero_scan() { return 0; }"
      print "group_packages_scan() { return 0; }"
      print "group_trash_scan() { return 0; }"
    }
    { print }
  ' "$copy/cleanup.sh" > "$copy/cleanup.sh.new" || return 1
  mv "$copy/cleanup.sh.new" "$copy/cleanup.sh" || return 1
  chmod +x "$copy/cleanup.sh" || return 1
}

# Chèn thêm đoạn code tùy chỉnh trước vòng lặp chính trong bản sao sandbox
inject_before_loop() {
  local copy="$1"
  local snippet_file="$2"
  awk -v sf="$snippet_file" '
    /^while :; do$/ {
      while ((getline line < sf) > 0) print line
      close(sf)
    }
    { print }
  ' "$copy/cleanup.sh" > "$copy/cleanup.sh.new" || return 1
  mv "$copy/cleanup.sh.new" "$copy/cleanup.sh" || return 1
  chmod +x "$copy/cleanup.sh" || return 1
}

# =========================================================================
# 1. Root selection & timestamp format & same-second -1/-2
# =========================================================================
# shellcheck source=../../sh/lib/common.sh
. "$REPO_DIR/sh/lib/common.sh"
# shellcheck source=../../sh/lib/report.sh
. "$REPO_DIR/sh/lib/report.sh"

CLONE_DIR="$SANDBOX/app clone dir"
make_app_copy "$CLONE_DIR" "clone"
CLONE_FILE="$SANDBOX/app clone file"
make_app_copy "$CLONE_FILE" "clone-file"
CURL_DIR="$SANDBOX/app curl"
make_app_copy "$CURL_DIR" "curl"

r=$(SCRIPT_DIR="$CLONE_DIR" CLEANUP_OS=Darwin report_root)
if [ "$r" = "$CLONE_DIR/tmp" ]; then
  pass "clone (.git dir) root = <project>/tmp"
else
  fail "clone (.git dir) root got='$r' want='$CLONE_DIR/tmp'"
fi

r=$(SCRIPT_DIR="$CLONE_FILE" CLEANUP_OS=Linux report_root)
if [ "$r" = "$CLONE_FILE/tmp" ]; then
  pass "clone (.git file) root = <project>/tmp"
else
  fail "clone (.git file) root got='$r' want='$CLONE_FILE/tmp'"
fi

r=$(SCRIPT_DIR="$CURL_DIR" CLEANUP_OS=Darwin report_root)
if [ "$r" = "$HOME/Library/Application Support/cleanup-disk" ]; then
  pass "curl Darwin root"
else
  fail "curl Darwin root got='$r' want='$HOME/Library/Application Support/cleanup-disk'"
fi

r=$(SCRIPT_DIR="$CURL_DIR" CLEANUP_OS=Linux report_root)
if [ "$r" = "$HOME/.local/state/cleanup-disk" ]; then
  pass "curl Linux root"
else
  fail "curl Linux root got='$r' want='$HOME/.local/state/cleanup-disk'"
fi

# 2. Same second gets -1 and -2 + folder name format + YYYY-MM-DD HH:MM:SS timestamp
date() {
  case "${1:-}" in
    +%Y%m%d) printf '20261226\n' ;;
    +%H%M%S) printf '120000\n' ;;
    *) command date "$@" ;;
  esac
}
SCRIPT_DIR="$CLONE_DIR"
report_begin
d1="$REPORT_RUN_DIR"
ts1="$REPORT_TIMESTAMP"
report_begin
d2="$REPORT_RUN_DIR"
unset -f date

if [ "$d1" = "$CLONE_DIR/tmp/20261226/120000-1" ] && [ -d "$d1" ]; then
  pass "first run folder format hhmmss-1"
else
  fail "first run folder got='$d1'"
fi
if [ "$d2" = "$CLONE_DIR/tmp/20261226/120000-2" ] && [ -d "$d2" ]; then
  pass "second run same second gets hhmmss-2"
else
  fail "second run folder got='$d2'"
fi
if [ "$ts1" = "2026-12-26 12:00:00" ]; then
  pass "timestamp format is YYYY-MM-DD HH:MM:SS"
else
  fail "timestamp format got='$ts1' want='2026-12-26 12:00:00'"
fi
rm -rf -- "$CLONE_DIR/tmp"

# =========================================================================
# 3. End-to-end menu 1, 3, 4: no paths on screen, path before confirm, files
# =========================================================================
FIX_DIR="$SANDBOX/fixtures"
mkdir -p "$FIX_DIR"
FIX1="$FIX_DIR/secret_file_one.tmp"
FIX2="$FIX_DIR/secret_file_two.tmp"
printf 'hello world 12345\n' > "$FIX1"
printf 'second file 67890\n' > "$FIX2"

APP_E2E="$SANDBOX/e2e clone app"
make_app_copy "$APP_E2E" "clone"
inject_fixture_scan "$APP_E2E" "$FIX1" "$FIX2"

# Menu 1: preview
OUT_M1=$(printf '1\n\n12\n' | "$APP_E2E/cleanup.sh" 2>&1)
if not_contains "$OUT_M1" "$FIX1" && not_contains "$OUT_M1" "$FIX2"; then
  pass "menu 1: no item paths printed on screen"
else
  fail "menu 1: item path leaked to screen"
fi
if contains "$OUT_M1" "Chi tiết: 1-he-thong.txt" && contains "$OUT_M1" "Danh sách chi tiết đã lưu tại: $APP_E2E/tmp/"; then
  pass "menu 1: prints detail filename and run folder path"
else
  fail "menu 1: missing detail filename or run folder path"
fi
RUN_M1=$(find "$APP_E2E/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
if [ -n "$RUN_M1" ] && [ -f "$RUN_M1/1-he-thong.txt" ] && [ -f "$RUN_M1/tong-ket.txt" ] && [ ! -e "$RUN_M1/ket-qua-xoa.txt" ]; then
  if grep -Fq "$FIX1" "$RUN_M1/1-he-thong.txt" && grep -Fq "Không có mục nào." "$RUN_M1/2-ung-dung-ai.txt" && grep -Eq 'Thời gian: [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}' "$RUN_M1/1-he-thong.txt"; then
    pass "menu 1: report files created with YYYY-MM-DD HH:MM:SS and no ket-qua-xoa.txt"
  else
    fail "menu 1: report file contents unexpected"
  fi
else
  fail "menu 1: expected report files missing in '$RUN_M1'"
fi
rm -rf -- "$APP_E2E/tmp"

# Menu 3: cancel
OUT_M3_CANCEL=$(printf '3\nn\n\n12\n' | "$APP_E2E/cleanup.sh" 2>&1)
if not_contains "$OUT_M3_CANCEL" "$FIX1" && not_contains "$OUT_M3_CANCEL" "$FIX2"; then
  pass "menu 3 cancel: no item paths on screen"
else
  fail "menu 3 cancel: item path leaked to screen"
fi
LINE_PATH=$(printf '%s\n' "$OUT_M3_CANCEL" | grep -n "Danh sách chi tiết đã lưu tại:" | head -n 1 | cut -d: -f1)
LINE_CONF=$(printf '%s\n' "$OUT_M3_CANCEL" | grep -n "Xóa 2 mục" | head -n 1 | cut -d: -f1)
if [ -n "$LINE_PATH" ] && [ -n "$LINE_CONF" ] && [ "$LINE_PATH" -lt "$LINE_CONF" ]; then
  pass "menu 3 cancel: report path printed before y/N confirmation"
else
  fail "menu 3 cancel: report path not before confirmation (path=$LINE_PATH conf=$LINE_CONF)"
fi
RUN_M3C=$(find "$APP_E2E/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
if [ -n "$RUN_M3C" ] && [ ! -e "$RUN_M3C/ket-qua-xoa.txt" ] && [ -f "$FIX1" ] && [ -f "$FIX2" ]; then
  pass "menu 3 cancel: no ket-qua-xoa.txt and fixtures preserved"
else
  fail "menu 3 cancel: unexpected state after cancel"
fi
rm -rf -- "$APP_E2E/tmp"

# Menu 4: cancel
OUT_M4_CANCEL=$(printf '4\nn\n\n12\n' | "$APP_E2E/cleanup.sh" 2>&1)
if not_contains "$OUT_M4_CANCEL" "$FIX1" && contains "$OUT_M4_CANCEL" "Danh sách chi tiết đã lưu tại:"; then
  pass "menu 4 cancel: no item paths on screen and path shown"
else
  fail "menu 4 cancel: unexpected output"
fi
rm -rf -- "$APP_E2E/tmp"

# Menu 3: confirmed deletion on fixtures
OUT_M3_DEL=$(printf '3\ny\n\n12\n' | "$APP_E2E/cleanup.sh" 2>&1)
if not_contains "$OUT_M3_DEL" "$FIX1" && not_contains "$OUT_M3_DEL" "$FIX2"; then
  pass "menu 3 delete: no item paths printed on screen"
else
  fail "menu 3 delete: item path leaked to screen"
fi
if contains "$OUT_M3_DEL" "Đã xóa 2, bỏ qua 0, lỗi 0" && contains "$OUT_M3_DEL" "Kết quả xóa đã lưu tại:"; then
  pass "menu 3 delete: counts and result file path printed"
else
  fail "menu 3 delete: missing counts or result path"
fi
RUN_M3D=$(find "$APP_E2E/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
if [ -n "$RUN_M3D" ] && [ -f "$RUN_M3D/ket-qua-xoa.txt" ] && [ ! -e "$FIX1" ] && [ ! -e "$FIX2" ]; then
  if grep -Fq "[ĐÃ XÓA] $FIX1" "$RUN_M3D/ket-qua-xoa.txt" && grep -Fq "Đã giải phóng:" "$RUN_M3D/ket-qua-xoa.txt"; then
    pass "menu 3 delete: ket-qua-xoa.txt has deleted lines and freed space"
  else
    fail "menu 3 delete: ket-qua-xoa.txt missing expected lines"
  fi
else
  fail "menu 3 delete: fixtures not deleted or ket-qua-xoa.txt missing"
fi
if printf '%s\n' "$OUT_M3_DEL" | grep -Eq 'Đã giải phóng: [1-9]'; then
  pass "menu 3 delete: CLEAN_FREED non-zero"
else
  fail "menu 3 delete: CLEAN_FREED appears zero"
fi
rm -rf -- "$APP_E2E/tmp"

# =========================================================================
# 4. Partial write failures (item B): tong-ket, group 5, ket-qua-xoa midway
# =========================================================================
printf 'hello b1\n' > "$FIX1"
printf 'hello b2\n' > "$FIX2"

# B(1): tong-ket.txt fails, run folder path MUST still be printed before confirm
APP_B1="$SANDBOX/b1 app"
make_app_copy "$APP_B1" "clone"
inject_fixture_scan "$APP_B1" "$FIX1" "$FIX2"
cat > "$SANDBOX/b1_snip.sh" <<'EOF'
report_write_summary() {
  _report_warn_once "không ghi được file tổng kết (gia lap)."
  return 1
}
EOF
inject_before_loop "$APP_B1" "$SANDBOX/b1_snip.sh"
OUT_B1=$(printf '3\nn\n\n12\n' | "$APP_B1/cleanup.sh" 2>&1)
LINE_B1_PATH=$(printf '%s\n' "$OUT_B1" | grep -n "Danh sách chi tiết đã lưu tại:" | head -n 1 | cut -d: -f1)
LINE_B1_CONF=$(printf '%s\n' "$OUT_B1" | grep -n "Xóa 2 mục" | head -n 1 | cut -d: -f1)
if [ -n "$LINE_B1_PATH" ] && [ -n "$LINE_B1_CONF" ] && [ "$LINE_B1_PATH" -lt "$LINE_B1_CONF" ] && contains "$OUT_B1" "Cảnh báo:"; then
  pass "B(1): tong-ket.txt failure warns and still prints run folder path before confirm"
else
  fail "B(1): expected path before confirm and warning (path=$LINE_B1_PATH conf=$LINE_B1_CONF)"
fi
rm -rf -- "$APP_B1/tmp"

# B(2): group 5 (packages) fails after groups 2-4 written -> path still printed, group 5 on screen
APP_B2="$SANDBOX/b2 app"
make_app_copy "$APP_B2" "clone"
FIX_PKG="$FIX_DIR/pkg_fail_visible.tmp"
printf 'pkg data\n' > "$FIX_PKG"
inject_fixture_scan "$APP_B2" "$FIX1" "$FIX2"
cat > "$SANDBOX/b2_snip.sh" <<EOF
group_packages_scan() {
  manifest_add 5 file "$FIX_PKG"
}
_orig_rwg=\$(declare -f report_write_group | sed '1s/^report_write_group /_real_report_write_group /')
eval "\$_orig_rwg"
report_write_group() {
  if [ "\${1:-}" = "5" ]; then
    _report_warn_once "gia lap loi ghi nhom 5."
    return 1
  fi
  _real_report_write_group "\$@"
}
EOF
inject_before_loop "$APP_B2" "$SANDBOX/b2_snip.sh"
OUT_B2=$(printf '3\nn\n\n12\n' | "$APP_B2/cleanup.sh" 2>&1)
if contains "$OUT_B2" "Danh sách chi tiết đã lưu tại:" && contains "$OUT_B2" "$FIX_PKG" && not_contains "$OUT_B2" "$FIX1"; then
  pass "B(2): group 5 write fail prints group 5 on screen while keeping run folder path"
else
  fail "B(2): unexpected output when group 5 fails"
fi
rm -rf -- "$APP_B2/tmp"

# B(3): ket-qua-xoa.txt fails midway -> warns once, prints remaining line on screen, marks (không đầy đủ)
APP_B3="$SANDBOX/b3 app"
make_app_copy "$APP_B3" "clone"
inject_fixture_scan "$APP_B3" "$FIX1" "$FIX2"
cat > "$SANDBOX/b3_snip.sh" <<'EOF'
_rra_calls=0
report_result_append() {
  _rra_calls=$((_rra_calls + 1))
  if [ "$_rra_calls" -ge 3 ]; then
    REPORT_RESULT_ACTIVE=0
    REPORT_RESULT_INCOMPLETE=1
    printf 'Cảnh báo: không ghi được file kết quả xóa (%s), các dòng còn lại sẽ in trực tiếp trên màn hình.\n' "$REPORT_RESULT_FILE" >&2
    return 1
  fi
  printf '%s\n' "${1:-}" >> "$REPORT_RESULT_FILE"
}
EOF
inject_before_loop "$APP_B3" "$SANDBOX/b3_snip.sh"
OUT_B3=$(printf '3\ny\n\n12\n' | "$APP_B3/cleanup.sh" 2>&1)
if contains "$OUT_B3" "$FIX2" && contains "$OUT_B3" "(không đầy đủ)" && contains "$OUT_B3" "Kết quả xóa đã lưu tại:"; then
  pass "B(3): ket-qua-xoa.txt midway failure prints remaining line and marks (không đầy đủ)"
else
  fail "B(3): unexpected output on midway result failure"
fi
rm -rf -- "$APP_B3/tmp"

# =========================================================================
# 5. Fallback & parent symlink (item D)
# =========================================================================
printf 'hello fallback\n' > "$FIX1"
printf 'hello fallback 2\n' > "$FIX2"

APP_SYM="$SANDBOX/sym app"
make_app_copy "$APP_SYM" "clone"
inject_fixture_scan "$APP_SYM" "$FIX1" "$FIX2"
SYM_TARGET="$SANDBOX/sym_target"
mkdir -p "$SYM_TARGET"
ln -s "$SYM_TARGET" "$APP_SYM/tmp"

OUT_SYM=$(printf '1\n\n12\n' | "$APP_SYM/cleanup.sh" 2>&1)
if contains "$OUT_SYM" "$FIX1" && contains "$OUT_SYM" "Cảnh báo"; then
  pass "symlink root fallback: warns and prints full list on screen"
else
  fail "symlink root fallback: did not fall back to screen list"
fi
if [ -z "$(ls -A "$SYM_TARGET" 2>/dev/null)" ]; then
  pass "symlink root fallback: wrote nothing to symlink target"
else
  fail "symlink root fallback: unexpectedly wrote to symlink target"
fi

# D: symlinked ~/.local/state (above root) MUST still work on Linux
REAL_STATE="$SANDBOX/real_local_state"
FAKE_HOME_D="$SANDBOX/home_symlink_state"
mkdir -p "$REAL_STATE" "$FAKE_HOME_D/.local"
ln -s "$REAL_STATE" "$FAKE_HOME_D/.local/state"
D_OLD_HOME="$HOME"
HOME="$FAKE_HOME_D"
export HOME
CLEANUP_OS=Linux
export CLEANUP_OS
SCRIPT_DIR="$SANDBOX/app curl"
if report_begin && [ -d "$REPORT_RUN_DIR" ] && contains "$REPORT_RUN_DIR" "$FAKE_HOME_D/.local/state/cleanup-disk/"; then
  pass "D: symlinked ~/.local/state above report root is allowed"
else
  fail "D: symlinked ~/.local/state was wrongly refused (dir='${REPORT_RUN_DIR:-}')"
fi
# Symlinked cleanup-disk root itself MUST still be refused
rm -rf -- "$REAL_STATE/cleanup-disk"
SYM_CD_TARGET="$SANDBOX/sym_cd_target"
mkdir -p "$SYM_CD_TARGET"
ln -s "$SYM_CD_TARGET" "$REAL_STATE/cleanup-disk"
if ! report_begin; then
  pass "D: symlinked cleanup-disk root is still refused"
else
  fail "D: symlinked cleanup-disk root should have been refused"
fi
HOME="$D_OLD_HOME"
export HOME
unset CLEANUP_OS

if [ "$(id -u)" -eq 0 ]; then
  skip "unwritable root fallback (running as root)"
else
  APP_RO="$SANDBOX/ro app"
  make_app_copy "$APP_RO" "clone"
  inject_fixture_scan "$APP_RO" "$FIX1" "$FIX2"
  mkdir -p "$APP_RO/tmp"
  chmod 555 "$APP_RO/tmp"
  OUT_RO=$(printf '1\n\n12\n' | "$APP_RO/cleanup.sh" 2>&1)
  chmod 755 "$APP_RO/tmp"
  if contains "$OUT_RO" "$FIX1" && contains "$OUT_RO" "Cảnh báo"; then
    pass "unwritable root fallback: warns and prints full list on screen"
  else
    fail "unwritable root fallback: did not fall back to screen list"
  fi
fi

# =========================================================================
# 6. sudo chown owner check (item C)
# =========================================================================
CHOWN_LOG="$SANDBOX/chown.log"
: > "$CHOWN_LOG"
C_HOME_OWNED="$SANDBOX/c_home_owned"
C_HOME_ROOT="$SANDBOX/c_home_root"
mkdir -p "$C_HOME_OWNED" "$C_HOME_ROOT"

id() {
  if [ "${1:-}" = "-u" ]; then printf '0\n'; else command id "$@"; fi
}
chown() {
  printf '%s\n' "$*" >> "$CHOWN_LOG"
}
path_owner_uid() {
  case "${1:-}" in
    "$C_HOME_OWNED"*) printf '501\n' ;;
    "$C_HOME_ROOT"*) printf '0\n' ;;
    *) printf '0\n' ;;
  esac
}

SUDO_UID=501
SUDO_GID=20
export SUDO_UID SUDO_GID
CLEANUP_OS=Linux
export CLEANUP_OS
SCRIPT_DIR="$CURL_DIR"

HOME="$C_HOME_ROOT"
export HOME
: > "$CHOWN_LOG"
report_begin >/dev/null 2>&1
if [ ! -s "$CHOWN_LOG" ]; then
  pass "C: sudo does NOT chown when pre-existing parent is owned by root"
else
  fail "C: sudo wrongly chowned under root-owned parent ($(cat "$CHOWN_LOG"))"
fi

HOME="$C_HOME_OWNED"
export HOME
: > "$CHOWN_LOG"
report_begin >/dev/null 2>&1
if grep -Fq "501:20" "$CHOWN_LOG"; then
  pass "C: sudo chowns newly created dirs when pre-existing parent is owned by SUDO_UID"
else
  fail "C: sudo did not chown under SUDO_UID-owned parent"
fi

# Date folder already exists and owned by SUDO_UID -> run folder and report files chowned
common_init >/dev/null 2>&1
HOME="$C_HOME_OWNED"
export HOME
: > "$CHOWN_LOG"
report_begin >/dev/null 2>&1
report_write_group 2 "Test group" >/dev/null 2>&1
if grep -Fq "501:20 $REPORT_RUN_DIR" "$CHOWN_LOG" && grep -Fq "501:20 $REPORT_RUN_DIR/1-he-thong.txt" "$CHOWN_LOG"; then
  pass "C: sudo chowns run folder and report file when date folder already exists and is owned by SUDO_UID"
else
  fail "C: sudo did not chown run folder/file when date folder already existed (log: $(cat "$CHOWN_LOG"))"
fi

# Date folder already exists and owned by another uid -> NO chown
C_HOME_OTHER="$SANDBOX/c_home_other"
mkdir -p "$C_HOME_OTHER/.local/state/cleanup-disk"
path_owner_uid() {
  case "${1:-}" in
    "$C_HOME_OWNED"*) printf '501\n' ;;
    "$C_HOME_ROOT"*) printf '0\n' ;;
    "$C_HOME_OTHER"*) printf '999\n' ;;
    *) printf '0\n' ;;
  esac
}
HOME="$C_HOME_OTHER"
export HOME
report_begin >/dev/null 2>&1
: > "$CHOWN_LOG"
report_begin >/dev/null 2>&1
report_write_group 2 "Test group" >/dev/null 2>&1
if [ ! -s "$CHOWN_LOG" ]; then
  pass "C: sudo does NOT chown when pre-existing date folder is owned by another uid"
else
  fail "C: sudo wrongly chowned under other-uid date folder ($(cat "$CHOWN_LOG"))"
fi

unset -f id chown path_owner_uid
unset SUDO_UID SUDO_GID CLEANUP_OS
HOME="$D_OLD_HOME"
export HOME

# =========================================================================
# 7. Menu R: narrow deletion, .DS_Store (item E), counting rule
# =========================================================================
APP_R="$SANDBOX/r app"
make_app_copy "$APP_R" "clone"

OUT_R_EMPTY=$(printf 'R\n\n12\n' | "$APP_R/cleanup.sh" 2>&1)
if contains "$OUT_R_EMPTY" "Chưa có báo cáo nào."; then
  pass "menu R when empty prints 'Chưa có báo cáo nào.'"
else
  fail "menu R when empty missing message"
fi

RROOT="$APP_R/tmp"
mkdir -p "$RROOT/20261226/100000-1"
printf 'report\n' > "$RROOT/20261226/100000-1/1-he-thong.txt"
printf 'summary\n' > "$RROOT/20261226/100000-1/tong-ket.txt"
printf 'ds\n' > "$RROOT/20261226/100000-1/.DS_Store"

mkdir -p "$RROOT/20261226/100000-2"
printf 'report2\n' > "$RROOT/20261226/100000-2/1-he-thong.txt"
printf 'keep me\n' > "$RROOT/20261226/100000-2/user-note.txt"

# Folder with ONLY an unknown file must NOT be counted as a run
mkdir -p "$RROOT/20261226/100000-4"
printf 'only user data\n' > "$RROOT/20261226/100000-4/notes.txt"

# .DS_Store in date dir removed; .DS_Store in clone tmp/ MUST survive
printf 'ds-date\n' > "$RROOT/20261226/.DS_Store"
printf 'ds-root\n' > "$RROOT/.DS_Store"
printf 'my personal file\n' > "$RROOT/keep-user-file.txt"

EXT_RUN_TARGET="$SANDBOX/ext_run_target"
mkdir -p "$EXT_RUN_TARGET"
printf 'do not delete\n' > "$EXT_RUN_TARGET/1-he-thong.txt"
ln -s "$EXT_RUN_TARGET" "$RROOT/20261226/100000-3"

# Default answer (Enter) keeps everything
OUT_R_DEF=$(printf 'r\n\n\n12\n' | "$APP_R/cleanup.sh" 2>&1)
if [ -f "$RROOT/20261226/100000-1/1-he-thong.txt" ] && [ -f "$RROOT/keep-user-file.txt" ]; then
  pass "menu R default answer keeps everything"
else
  fail "menu R default answer deleted files"
fi
if contains "$OUT_R_DEF" "Số phiên báo cáo: 2"; then
  pass "menu R counts only runs with known report files or empty (got 2)"
else
  fail "menu R wrong run count (out: $(printf '%s\n' "$OUT_R_DEF" | grep 'Số phiên báo cáo:'))"
fi

# Confirm y
OUT_R_YES=$(printf 'R\ny\n\n12\n' | "$APP_R/cleanup.sh" 2>&1)
if [ ! -e "$RROOT/20261226/100000-1" ]; then
  pass "menu R removes clean matching run folder even with .DS_Store"
else
  fail "menu R did not remove clean matching run folder with .DS_Store"
fi
if [ -f "$RROOT/.DS_Store" ]; then
  pass "menu R keeps .DS_Store in clone tmp/ root"
else
  fail "menu R wrongly deleted .DS_Store in clone tmp/ root"
fi
if [ ! -e "$RROOT/20261226/.DS_Store" ]; then
  pass "menu R removes .DS_Store in date folder"
else
  fail "menu R kept .DS_Store in date folder"
fi
if [ -f "$RROOT/keep-user-file.txt" ]; then
  pass "menu R keeps user file in tmp/"
else
  fail "menu R deleted user file in tmp/"
fi
if [ ! -e "$RROOT/20261226/100000-2/1-he-thong.txt" ] && [ -f "$RROOT/20261226/100000-2/user-note.txt" ]; then
  pass "menu R removes known file and keeps unknown file inside run folder"
else
  fail "menu R mishandled run folder with unknown file"
fi
if [ -L "$RROOT/20261226/100000-3" ] && [ -f "$EXT_RUN_TARGET/1-he-thong.txt" ]; then
  pass "menu R keeps symlinked run folder and its target"
else
  fail "menu R deleted symlinked run folder or target"
fi
if [ -f "$RROOT/20261226/100000-4/notes.txt" ]; then
  pass "menu R keeps folder containing only unknown file"
else
  fail "menu R deleted unknown-only folder"
fi
if [ -d "$RROOT" ]; then
  pass "menu R keeps clone tmp/ root"
else
  fail "menu R removed clone tmp/ root"
fi

# =========================================================================
# 8. Curl-mode end-to-end (item F): menu 1 writes under $HOME/..., R removes root
# =========================================================================
CURL_HOME="$SANDBOX/curl_e2e_home"
mkdir -p "$CURL_HOME"
APP_CURL_E2E="$SANDBOX/curl_e2e_app"
make_app_copy "$APP_CURL_E2E" "curl"
inject_fixture_scan "$APP_CURL_E2E" "$FIX1" "$FIX2"
CURL_OLD_HOME="$HOME"
HOME="$CURL_HOME"
export HOME
CLEANUP_OS=Linux
export CLEANUP_OS
CURL_ROOT="$CURL_HOME/.local/state/cleanup-disk"

OUT_CURL_M1=$(printf '1\n\n12\n' | "$APP_CURL_E2E/cleanup.sh" 2>&1)
if contains "$OUT_CURL_M1" "Danh sách chi tiết đã lưu tại: $CURL_ROOT/" && [ -d "$CURL_ROOT" ]; then
  pass "curl e2e menu 1 writes under HOME report root"
else
  fail "curl e2e menu 1 did not write under $CURL_ROOT"
fi
# Add a .DS_Store inside curl root to confirm R removes it too
printf 'ds\n' > "$CURL_ROOT/.DS_Store"
OUT_CURL_R=$(printf 'R\ny\n\n12\n' | "$APP_CURL_E2E/cleanup.sh" 2>&1)
if [ ! -e "$CURL_ROOT" ]; then
  pass "curl e2e menu R removes report root including .DS_Store"
else
  fail "curl e2e menu R did not remove curl root ($CURL_ROOT)"
fi
HOME="$CURL_OLD_HOME"
export HOME
unset CLEANUP_OS

printf '\nSummary: %d passed, %d failed, %d skipped\n' "$PASS_COUNT" "$FAIL_COUNT" "$SKIP_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
