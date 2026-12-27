#!/bin/bash
# Kiểm thử chức năng lưu báo cáo (Unix, bash 3.2-compatible, chạy trong sandbox).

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
LINE_CONF=$(printf '%s\n' "$OUT_M3_CANCEL" | grep -n "Xóa vĩnh viễn 2 mục" | head -n 1 | cut -d: -f1)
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
LINE_B1_CONF=$(printf '%s\n' "$OUT_B1" | grep -n "Xóa vĩnh viễn 2 mục" | head -n 1 | cut -d: -f1)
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
if contains "$OUT_R_DEF" "Số báo cáo: 2"; then
  pass "menu R counts only runs with known report files or empty (got 2)"
else
  fail "menu R wrong run count (out: $(printf '%s\n' "$OUT_R_DEF" | grep 'Số báo cáo:'))"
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

# =========================================================================
# 9. Menu 2 (disk usage): xem-thu-muc-lon.txt, top 3 on screen, fallback 10
# =========================================================================
M2_HOME="$SANDBOX/m2_home"
mkdir -p "$M2_HOME"
for idx in 01 02 03 04 05 06 07 08 09 10 11 12; do
  mkdir -p "$M2_HOME/dir_$idx"
  dd if=/dev/zero of="$M2_HOME/dir_$idx/data.bin" bs=1024 count="$((10#$idx * 4))" >/dev/null 2>&1
done
APP_M2="$SANDBOX/m2 app"
make_app_copy "$APP_M2" "clone"
cat > "$SANDBOX/m2_snip.sh" <<EOF
CLEANUP_OS=Linux
export CLEANUP_OS
_disk_usage_roots() {
  printf '%s\0' "$M2_HOME"
}
EOF
inject_before_loop "$APP_M2" "$SANDBOX/m2_snip.sh"
M2_OLD_HOME="$HOME"
HOME="$M2_HOME"
export HOME

OUT_M2=$(printf '2\n\n12\n' | "$APP_M2/cleanup.sh" 2>&1)
RUN_M2=$(find "$APP_M2/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
if [ -n "$RUN_M2" ] && [ -f "$RUN_M2/xem-thu-muc-lon.txt" ]; then
  if grep -Fq "dir_12" "$RUN_M2/xem-thu-muc-lon.txt" && grep -Fq "dir_01" "$RUN_M2/xem-thu-muc-lon.txt" && grep -Eq 'Thời gian: [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}' "$RUN_M2/xem-thu-muc-lon.txt"; then
    pass "menu 2: xem-thu-muc-lon.txt contains all 12 subfolders and header timestamp"
  else
    fail "menu 2: xem-thu-muc-lon.txt missing expected subfolders or timestamp"
  fi
else
  fail "menu 2: xem-thu-muc-lon.txt not created"
fi
if contains "$OUT_M2" "dir_12" && contains "$OUT_M2" "dir_10" && not_contains "$OUT_M2" "dir_09" && contains "$OUT_M2" "Danh sách chi tiết đã lưu tại: $APP_M2/tmp/"; then
  pass "menu 2: screen shows only top 3 per root and report folder path"
else
  fail "menu 2: screen output unexpected (expected top 3 + path)"
fi
rm -rf -- "$APP_M2/tmp"

# Menu 2 symlink fallback -> prints top 10, not dir_02/dir_01
M2_SYM_TARGET="$SANDBOX/m2_sym_target"
mkdir -p "$M2_SYM_TARGET"
ln -s "$M2_SYM_TARGET" "$APP_M2/tmp"
OUT_M2_SYM=$(printf '2\n\n12\n' | "$APP_M2/cleanup.sh" 2>&1)
if contains "$OUT_M2_SYM" "dir_12" && contains "$OUT_M2_SYM" "dir_03" && not_contains "$OUT_M2_SYM" "dir_02" && contains "$OUT_M2_SYM" "Cảnh báo"; then
  pass "menu 2 symlink fallback: prints top 10 per root and warns"
else
  fail "menu 2 symlink fallback: did not show top 10 with warning"
fi
if [ -z "$(ls -A "$M2_SYM_TARGET" 2>/dev/null)" ]; then
  pass "menu 2 symlink fallback: wrote nothing to symlink target"
else
  fail "menu 2 symlink fallback: unexpectedly wrote to symlink target"
fi
rm -f -- "$APP_M2/tmp"

# Menu 2 empty -> no folder created
M2_EMPTY_HOME="$SANDBOX/m2_empty_home"
mkdir -p "$M2_EMPTY_HOME"
cat > "$SANDBOX/m2_empty_snip.sh" <<EOF
CLEANUP_OS=Linux
export CLEANUP_OS
_disk_usage_roots() {
  printf '%s\0' "$M2_EMPTY_HOME"
}
EOF
APP_M2E="$SANDBOX/m2 empty app"
make_app_copy "$APP_M2E" "clone"
inject_before_loop "$APP_M2E" "$SANDBOX/m2_empty_snip.sh"
HOME="$M2_EMPTY_HOME"
export HOME
printf '2\n\n12\n' | "$APP_M2E/cleanup.sh" >/dev/null 2>&1
if [ ! -e "$APP_M2E/tmp" ] || [ -z "$(find "$APP_M2E/tmp" -type f 2>/dev/null)" ]; then
  pass "menu 2 empty: creates no report folder"
else
  fail "menu 2 empty: unexpectedly created report files"
fi
HOME="$M2_OLD_HOME"
export HOME

# =========================================================================
# 10. Menu 9 (browser cache): cache-trinh-duyet.txt, list+path before prompt,
#     cancel, confirmed deletion, running browser skip reason, empty, symlink
# =========================================================================
M9_HOME="$SANDBOX/m9_home"
mkdir -p "$M9_HOME/.cache/google-chrome/Default/Cache" "$M9_HOME/.cache/google-chrome/Default/Code Cache" "$M9_HOME/.cache/mozilla/firefox/prof1/cache2"
dd if=/dev/zero of="$M9_HOME/.cache/google-chrome/Default/Cache/c1.bin" bs=1024 count=8 >/dev/null 2>&1
dd if=/dev/zero of="$M9_HOME/.cache/google-chrome/Default/Code Cache/c2.bin" bs=1024 count=4 >/dev/null 2>&1
dd if=/dev/zero of="$M9_HOME/.cache/mozilla/firefox/prof1/cache2/f1.bin" bs=1024 count=6 >/dev/null 2>&1

M9_BIN="$SANDBOX/m9_bin"
mkdir -p "$M9_BIN"
cat > "$M9_BIN/pgrep" <<'EOF'
#!/bin/sh
# Pretend firefox is running, chrome is not
case "$*" in
  *firefox*) exit 0 ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$M9_BIN/pgrep"

APP_M9="$SANDBOX/m9 app"
make_app_copy "$APP_M9" "clone"
cat > "$SANDBOX/m9_snip.sh" <<EOF
CLEANUP_OS=Linux
export CLEANUP_OS
PATH="$M9_BIN:\$PATH"
export PATH
EOF
inject_before_loop "$APP_M9" "$SANDBOX/m9_snip.sh"
M9_OLD_HOME="$HOME"
HOME="$M9_HOME"
export HOME

# Cancel (Enter at selection prompt)
OUT_M9C=$(printf '9\n\n\n12\n' | "$APP_M9/cleanup.sh" 2>&1)
LINE_M9_LIST=$(printf '%s\n' "$OUT_M9C" | grep -n "Google Chrome" | head -n 1 | cut -d: -f1)
LINE_M9_PATH=$(printf '%s\n' "$OUT_M9C" | grep -n "Danh sách chi tiết đã lưu tại:" | head -n 1 | cut -d: -f1)
LINE_M9_PROMPT=$(printf '%s\n' "$OUT_M9C" | grep -n "Nhập số mục cần xóa" | head -n 1 | cut -d: -f1)
if [ -n "$LINE_M9_LIST" ] && [ -n "$LINE_M9_PATH" ] && [ -n "$LINE_M9_PROMPT" ] && [ "$LINE_M9_LIST" -lt "$LINE_M9_PROMPT" ] && [ "$LINE_M9_PATH" -lt "$LINE_M9_PROMPT" ]; then
  pass "menu 9 cancel: list and report path printed before prompt"
else
  fail "menu 9 cancel: list/path not before prompt (list=$LINE_M9_LIST path=$LINE_M9_PATH prompt=$LINE_M9_PROMPT)"
fi
RUN_M9C=$(find "$APP_M9/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
if [ -n "$RUN_M9C" ] && [ -f "$RUN_M9C/cache-trinh-duyet.txt" ] && [ ! -e "$RUN_M9C/ket-qua-xoa.txt" ]; then
  if grep -Fq "Google Chrome" "$RUN_M9C/cache-trinh-duyet.txt" && grep -Fq "Default/Cache" "$RUN_M9C/cache-trinh-duyet.txt" && grep -Fq "Firefox" "$RUN_M9C/cache-trinh-duyet.txt" && grep -Fq " (đang mở, sẽ được bỏ qua)" "$RUN_M9C/cache-trinh-duyet.txt"; then
    pass "menu 9 cancel: cache-trinh-duyet.txt has browsers + cache folders and no ket-qua-xoa.txt"
  else
    fail "menu 9 cancel: cache-trinh-duyet.txt missing expected contents"
  fi
else
  fail "menu 9 cancel: cache-trinh-duyet.txt missing or ket-qua-xoa.txt unexpectedly created"
fi
rm -rf -- "$APP_M9/tmp"

# Confirm deletion of both 1 (Chrome) and 2 (Firefox, running -> skip reason)
OUT_M9D=$(printf '9\n1 2\nXOA\n\n12\n' | "$APP_M9/cleanup.sh" 2>&1)
RUN_M9D=$(find "$APP_M9/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
if contains "$OUT_M9D" "Đã xóa 2, bỏ qua 1, lỗi 0" && contains "$OUT_M9D" "Kết quả xóa đã lưu tại:"; then
  pass "menu 9 delete: counts and result path printed"
else
  fail "menu 9 delete: missing counts or result path"
fi
if [ -n "$RUN_M9D" ] && [ -f "$RUN_M9D/ket-qua-xoa.txt" ] && grep -Fq "[ĐÃ XÓA]" "$RUN_M9D/ket-qua-xoa.txt" && grep -Fq "[BỎ QUA - ĐANG CHẠY]" "$RUN_M9D/ket-qua-xoa.txt"; then
  pass "menu 9 delete: ket-qua-xoa.txt contains [ĐÃ XÓA] and [BỎ QUA - ĐANG CHẠY]"
else
  fail "menu 9 delete: ket-qua-xoa.txt missing expected result lines"
fi
if [ ! -e "$M9_HOME/.cache/google-chrome/Default/Cache" ] && [ -d "$M9_HOME/.cache/mozilla/firefox/prof1/cache2" ]; then
  pass "menu 9 delete: Chrome cache deleted, running Firefox cache kept"
else
  fail "menu 9 delete: unexpected deletion state"
fi
rm -rf -- "$APP_M9/tmp"

# Menu 9 symlink fallback
M9_SYM_TARGET="$SANDBOX/m9_sym_target"
mkdir -p "$M9_SYM_TARGET"
mkdir -p "$M9_HOME/.cache/google-chrome/Default/Cache"
dd if=/dev/zero of="$M9_HOME/.cache/google-chrome/Default/Cache/c3.bin" bs=1024 count=4 >/dev/null 2>&1
ln -s "$M9_SYM_TARGET" "$APP_M9/tmp"
OUT_M9S=$(printf '9\n1\nXOA\n\n12\n' | "$APP_M9/cleanup.sh" 2>&1)
if contains "$OUT_M9S" "Google Chrome" && contains "$OUT_M9S" "[ĐÃ XÓA]" && contains "$OUT_M9S" "Cảnh báo" && [ -z "$(ls -A "$M9_SYM_TARGET" 2>/dev/null)" ]; then
  pass "menu 9 symlink fallback: list and deletion lines on screen, nothing written to target"
else
  fail "menu 9 symlink fallback: unexpected behavior"
fi
rm -f -- "$APP_M9/tmp"

# Menu 9 empty -> no folder created
M9_EMPTY_HOME="$SANDBOX/m9_empty_home"
mkdir -p "$M9_EMPTY_HOME"
HOME="$M9_EMPTY_HOME"
export HOME
printf '9\n\n12\n' | "$APP_M9/cleanup.sh" >/dev/null 2>&1
if [ ! -e "$APP_M9/tmp" ] || [ -z "$(find "$APP_M9/tmp" -type f 2>/dev/null)" ]; then
  pass "menu 9 empty: creates no report folder"
else
  fail "menu 9 empty: unexpectedly created report files"
fi
HOME="$M9_OLD_HOME"
export HOME

# =========================================================================
# 11. Menu 10 (large data): du-lieu-lon.txt with notes, list+path before prompt,
#     cancel, confirmed deletion, empty, symlink, state isolation after menu 1
# =========================================================================
M10_HOME="$SANDBOX/m10_home"
mkdir -p "$M10_HOME/.cache/ms-playwright" "$M10_HOME/.ollama/models"
dd if=/dev/zero of="$M10_HOME/.cache/ms-playwright/pw.bin" bs=1024 count=20 >/dev/null 2>&1
dd if=/dev/zero of="$M10_HOME/.ollama/models/ol.bin" bs=1024 count=16 >/dev/null 2>&1

M10_BIN="$SANDBOX/m10_bin"
mkdir -p "$M10_BIN"
cat > "$M10_BIN/pgrep" <<'EOF'
#!/bin/sh
case "$*" in
  *ollama*) exit 0 ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$M10_BIN/pgrep"

APP_M10="$SANDBOX/m10 app"
make_app_copy "$APP_M10" "clone"
cat > "$SANDBOX/m10_snip.sh" <<EOF
CLEANUP_OS=Linux
export CLEANUP_OS
CLEANUP_LARGE_MIN_BYTES=1024
export CLEANUP_LARGE_MIN_BYTES
PATH="$M10_BIN:\$PATH"
export PATH
EOF
inject_before_loop "$APP_M10" "$SANDBOX/m10_snip.sh"
M10_OLD_HOME="$HOME"
HOME="$M10_HOME"
export HOME

# Cancel
OUT_M10C=$(printf '10\n\n\n12\n' | "$APP_M10/cleanup.sh" 2>&1)
LINE_M10_LIST=$(printf '%s\n' "$OUT_M10C" | grep -n "ms-playwright" | head -n 1 | cut -d: -f1)
LINE_M10_PATH=$(printf '%s\n' "$OUT_M10C" | grep -n "Danh sách chi tiết đã lưu tại:" | head -n 1 | cut -d: -f1)
LINE_M10_PROMPT=$(printf '%s\n' "$OUT_M10C" | grep -n "Nhập số mục cần xóa" | head -n 1 | cut -d: -f1)
if [ -n "$LINE_M10_LIST" ] && [ -n "$LINE_M10_PATH" ] && [ -n "$LINE_M10_PROMPT" ] && [ "$LINE_M10_LIST" -lt "$LINE_M10_PROMPT" ] && [ "$LINE_M10_PATH" -lt "$LINE_M10_PROMPT" ]; then
  pass "menu 10 cancel: list and report path printed before prompt"
else
  fail "menu 10 cancel: list/path not before prompt (list=$LINE_M10_LIST path=$LINE_M10_PATH prompt=$LINE_M10_PROMPT)"
fi
RUN_M10C=$(find "$APP_M10/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
if [ -n "$RUN_M10C" ] && [ -f "$RUN_M10C/du-lieu-lon.txt" ] && [ ! -e "$RUN_M10C/ket-qua-xoa.txt" ]; then
  if grep -Fq "ms-playwright" "$RUN_M10C/du-lieu-lon.txt" && grep -Fq "Trình duyệt kiểm thử" "$RUN_M10C/du-lieu-lon.txt" && grep -Fq " (đang mở, sẽ được bỏ qua)" "$RUN_M10C/du-lieu-lon.txt"; then
    pass "menu 10 cancel: du-lieu-lon.txt has notes and running tag, no ket-qua-xoa.txt"
  else
    fail "menu 10 cancel: du-lieu-lon.txt missing expected contents"
  fi
else
  fail "menu 10 cancel: du-lieu-lon.txt missing or ket-qua-xoa.txt unexpectedly created"
fi
rm -rf -- "$APP_M10/tmp"

# Confirm deletion (select both 1 and 2; 2 is ollama running -> skip reason)
OUT_M10D=$(printf '10\n1 2\nXOA\n\n12\n' | "$APP_M10/cleanup.sh" 2>&1)
RUN_M10D=$(find "$APP_M10/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
if contains "$OUT_M10D" "Đã xóa 1, bỏ qua 1, lỗi 0" && contains "$OUT_M10D" "Kết quả xóa đã lưu tại:"; then
  pass "menu 10 delete: counts and result path printed"
else
  fail "menu 10 delete: missing counts or result path"
fi
if [ -n "$RUN_M10D" ] && [ -f "$RUN_M10D/ket-qua-xoa.txt" ] && grep -Fq "[ĐÃ XÓA]" "$RUN_M10D/ket-qua-xoa.txt" && grep -Fq "[BỎ QUA - ĐANG CHẠY]" "$RUN_M10D/ket-qua-xoa.txt"; then
  pass "menu 10 delete: ket-qua-xoa.txt contains [ĐÃ XÓA] and [BỎ QUA - ĐANG CHẠY]"
else
  fail "menu 10 delete: ket-qua-xoa.txt missing expected lines"
fi
rm -rf -- "$APP_M10/tmp"

# State isolation: run menu 1 (succeeds), then make tmp a symlink, then run menu 10 -> must NOT write to old folder
APP_ISO="$SANDBOX/iso app"
make_app_copy "$APP_ISO" "clone"
mkdir -p "$M10_HOME/.cache/ms-playwright"
dd if=/dev/zero of="$M10_HOME/.cache/ms-playwright/pw2.bin" bs=1024 count=20 >/dev/null 2>&1
cat > "$SANDBOX/iso_snip.sh" <<EOF
CLEANUP_OS=Linux
export CLEANUP_OS
CLEANUP_LARGE_MIN_BYTES=1024
export CLEANUP_LARGE_MIN_BYTES
PATH="$M10_BIN:\$PATH"
export PATH
group_system_scan() { return 0; }
group_ai_scan() { return 0; }
group_zero_scan() { return 0; }
group_packages_scan() { return 0; }
group_trash_scan() { return 0; }
_iso_count=0
_orig_rb=\$(declare -f report_begin | sed '1s/^report_begin /_real_report_begin /')
eval "\$_orig_rb"
report_begin() {
  _iso_count=\$((_iso_count + 1))
  if [ "\$_iso_count" -ge 2 ]; then
    report_reset
    _report_warn_once "gia lap tu choi thu muc bao cao cho menu 10."
    return 1
  fi
  _real_report_begin "\$@"
}
EOF
inject_before_loop "$APP_ISO" "$SANDBOX/iso_snip.sh"
OUT_ISO=$(printf '1\n\n10\n1\nXOA\n\n12\n' | "$APP_ISO/cleanup.sh" 2>&1)
RUN_ISO=$(find "$APP_ISO/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
if [ -n "$RUN_ISO" ] && [ -f "$RUN_ISO/du-lieu-lon.txt" ] && [ ! -e "$RUN_ISO/ket-qua-xoa.txt" ] && contains "$OUT_ISO" "[ĐÃ XÓA]"; then
  pass "state isolation: menu 10 with refused root after menu 1 does not write to old folder"
else
  fail "state isolation: menu 10 leaked into previous run folder '$RUN_ISO'"
fi
rm -rf -- "$APP_ISO/tmp"

# Menu 10 empty -> no folder created
M10_EMPTY_HOME="$SANDBOX/m10_empty_home"
mkdir -p "$M10_EMPTY_HOME"
HOME="$M10_EMPTY_HOME"
export HOME
printf '10\n\n12\n' | "$APP_M10/cleanup.sh" >/dev/null 2>&1
if [ ! -e "$APP_M10/tmp" ] || [ -z "$(find "$APP_M10/tmp" -type f 2>/dev/null)" ]; then
  pass "menu 10 empty: creates no report folder"
else
  fail "menu 10 empty: unexpectedly created report files"
fi
HOME="$M10_OLD_HOME"
export HOME

# =========================================================================
# 11b. Menu 1 quét chung mục 9, 10, 11: chỉ xem, không hỏi, không xóa
# =========================================================================
P1_HOME="$SANDBOX/p1_home"
P1_CACHE="$P1_HOME/.cache/google-chrome/Default/Cache"
mkdir -p "$P1_CACHE" "$P1_HOME/.cache/ms-playwright"
dd if=/dev/zero of="$P1_CACHE/c.bin" bs=1024 count=2048 >/dev/null 2>&1
dd if=/dev/zero of="$P1_HOME/.cache/ms-playwright/pw.bin" bs=1024 count=3072 >/dev/null 2>&1
cat > "$SANDBOX/p1_snip.sh" <<EOF
CLEANUP_OS=Linux
export CLEANUP_OS
CLEANUP_LARGE_MIN_BYTES=1048576
PATH="$M10_BIN:\$PATH"
export PATH
group_system_scan() { manifest_add 2 file "$FIX1"; }
group_ai_scan() { return 0; }
group_zero_scan() { return 0; }
group_packages_scan() { return 0; }
group_trash_scan() { return 0; }
group_os_update_busy() { return 0; }
group_os_update_actions() {
  printf 'journal\t50.00 MB\tLog hệ thống đã lưu\tXóa log cũ\n'
}
group_os_update_run_action() { printf 'RAN_ACTION\n'; }
safe_delete() { printf 'RAN_DELETE\n'; return 1; }
EOF
APP_P1="$SANDBOX/p1 app"
make_app_copy "$APP_P1" "clone"
inject_before_loop "$APP_P1" "$SANDBOX/p1_snip.sh"
P1_OLD_HOME="$HOME"
HOME="$P1_HOME"
export HOME
OUT_P1=$(printf '1\n\n12\n' | "$APP_P1/cleanup.sh" 2>&1)
RUN_P1=$(find "$APP_P1/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null)
if [ "$(printf '%s\n' "$RUN_P1" | grep -c .)" = "1" ] && grep -Fq "$P1_CACHE" "$RUN_P1/cache-trinh-duyet.txt" && grep -Fq 'ms-playwright' "$RUN_P1/du-lieu-lon.txt" && grep -Fq 'Log hệ thống đã lưu' "$RUN_P1/cap-nhat-he-dieu-hanh.txt" && [ ! -e "$RUN_P1/ket-qua-xoa.txt" ]; then
  pass "menu 1 combined: three extra report files in the same run folder"
else
  fail "menu 1 combined: missing extra report files in '$RUN_P1'"
fi
P1_PART6=$(printf '%s\n' "$OUT_P1" | awk '/^\[6\/8\]/{flag=1} /^\[7\/8\]/{flag=0} flag{print}')
P1_PART7=$(printf '%s\n' "$OUT_P1" | awk '/^\[7\/8\]/{flag=1} /^\[8\/8\]/{flag=0} flag{print}')
P1_PART8=$(printf '%s\n' "$OUT_P1" | awk '/^\[8\/8\]/{flag=1} /^Dọn được ở mục 3:/{flag=0} flag{print}')
if [ -n "$P1_PART6" ] && [ -n "$P1_PART7" ] && [ -n "$P1_PART8" ] && contains "$P1_PART6" "Có thể dọn: 2.00 MB (1 mục)" && contains "$P1_PART7" "Có thể dọn: 3.00 MB (1 mục)" && contains "$P1_PART8" "Có thể dọn: 1 mục (dung lượng không tính vào tổng)" && contains "$P1_PART8" "Hệ điều hành đang tải" && not_contains "$OUT_P1" "$P1_CACHE"; then
  pass "menu 1 combined: per-part totals and busy note on screen, no paths"
else
  fail "menu 1 combined: unexpected per-part output"
fi
if contains "$OUT_P1" "Dọn được ở mục 3: 4.00 KB" && contains "$OUT_P1" "Dọn riêng ở mục 9 và 10: 5.00 MB" && contains "$OUT_P1" "Tổng dung lượng có thể giải phóng: 5.00 MB" && grep -Fq "Dọn riêng ở mục 9 và 10: 5.00 MB" "$RUN_P1/tong-ket.txt" && grep -Fq "[8/8] Bản cập nhật hệ điều hành: 1 mục" "$RUN_P1/tong-ket.txt"; then
  pass "menu 1 combined: totals split into safe and optional, also in tong-ket.txt"
else
  fail "menu 1 combined: totals not split as expected"
fi
if not_contains "$OUT_P1" "Nhập số mục" && not_contains "$OUT_P1" "XOA" && not_contains "$OUT_P1" "RAN_" && [ -f "$P1_CACHE/c.bin" ] && [ -f "$P1_HOME/.cache/ms-playwright/pw.bin" ] && [ -f "$FIX1" ]; then
  pass "menu 1 combined: never prompts and never deletes"
else
  fail "menu 1 combined: prompted or deleted data"
fi
rm -rf -- "$APP_P1/tmp"
# Menu 3 sau menu 1 không được kéo theo dữ liệu mục 9, 10
OUT_P13=$(printf '1\n\n3\nn\n\n12\n' | "$APP_P1/cleanup.sh" 2>&1)
if contains "$OUT_P13" "Xóa vĩnh viễn 1 mục (4.00 KB)?"; then
  pass "menu 3 after menu 1: only the safe items are offered for deletion"
else
  fail "menu 3 after menu 1: extra items offered for deletion"
fi
rm -rf -- "$APP_P1/tmp"
# Không ghi được báo cáo thì in danh sách ra màn hình
ln -s "$SANDBOX/p1_nowhere" "$APP_P1/tmp"
OUT_P1F=$(printf '1\n\n12\n' | "$APP_P1/cleanup.sh" 2>&1)
if contains "$OUT_P1F" "$P1_CACHE" && contains "$OUT_P1F" "ms-playwright" && contains "$OUT_P1F" "Log hệ thống đã lưu" && not_contains "$OUT_P1F" "Chi tiết:"; then
  pass "menu 1 combined: falls back to screen lists without a report folder"
else
  fail "menu 1 combined: no screen fallback"
fi
rm -f -- "$APP_P1/tmp"
HOME="$P1_OLD_HOME"
export HOME

# =========================================================================
# 12. Menu 11 (OS update): cap-nhat-he-dieu-hanh.txt + report-only items,
#     cancel prints only cancel line, confirmed deletion keeps command output
#     on screen and writes ket-qua-xoa.txt, busy reason, empty creates no folder
# =========================================================================
M11_LOG="$SANDBOX/m11_cmd_output"
APP_M11="$SANDBOX/m11 app"
make_app_copy "$APP_M11" "clone"
cat > "$SANDBOX/m11_snip.sh" <<'EOF'
CLEANUP_OS=Linux
export CLEANUP_OS
CLEANUP_ELEVATED=1
export CLEANUP_ELEVATED
group_os_update_busy() { return 1; }
group_os_update_actions() {
  printf 'apt\tunknown\tGói apt không còn dùng: old-kernel\tGỡ kernel cũ\n'
  printf 'journal\t50.00 MB\tLog hệ thống đã lưu\tXóa log cũ\n'
}
group_os_update_run_action() {
  printf 'CMD_OUT_FOR_%s\n' "$1"
  if [ "$1" = "journal" ]; then return 1; fi
  return 0
}
EOF
inject_before_loop "$APP_M11" "$SANDBOX/m11_snip.sh"

# Cancel with Enter at confirmation
OUT_M11C=$(printf '11\n1\n\n\n12\n' | "$APP_M11/cleanup.sh" 2>&1)
RUN_M11C=$(find "$APP_M11/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
if [ -n "$RUN_M11C" ] && [ -f "$RUN_M11C/cap-nhat-he-dieu-hanh.txt" ] && [ ! -e "$RUN_M11C/ket-qua-xoa.txt" ]; then
  if grep -Fq "old-kernel" "$RUN_M11C/cap-nhat-he-dieu-hanh.txt" && grep -Fq "Log hệ thống đã lưu" "$RUN_M11C/cap-nhat-he-dieu-hanh.txt"; then
    pass "menu 11 cancel: cap-nhat-he-dieu-hanh.txt written and no ket-qua-xoa.txt"
  else
    fail "menu 11 cancel: cap-nhat-he-dieu-hanh.txt missing expected items"
  fi
else
  fail "menu 11 cancel: cap-nhat-he-dieu-hanh.txt missing or ket-qua-xoa.txt created"
fi
LINE_M11_PATH=$(printf '%s\n' "$OUT_M11C" | grep -n "Danh sách chi tiết đã lưu tại:" | head -n 1 | cut -d: -f1)
LINE_M11_PROMPT=$(printf '%s\n' "$OUT_M11C" | grep -n "Nhập số mục cần xóa" | head -n 1 | cut -d: -f1)
if [ -n "$LINE_M11_PATH" ] && [ -n "$LINE_M11_PROMPT" ] && [ "$LINE_M11_PATH" -lt "$LINE_M11_PROMPT" ]; then
  pass "menu 11 cancel: report path printed before prompt"
else
  fail "menu 11 cancel: report path not before prompt (path=$LINE_M11_PATH prompt=$LINE_M11_PROMPT)"
fi
# Verify cancel after XOA prompt prints only the cancel line (no extra result summary)
if not_contains "$OUT_M11C" "Đã xóa" && not_contains "$OUT_M11C" "Kết quả xóa đã lưu tại:" && contains "$OUT_M11C" "Đã hủy xóa."; then
  pass "menu 11 cancel: prints only cancel line without deletion summary"
else
  fail "menu 11 cancel: unexpectedly printed extra deletion summary"
fi
rm -rf -- "$APP_M11/tmp"

# Confirm deletion of both 1 (ok) and 2 (fail)
OUT_M11D=$(printf '11\n1 2\nXOA\n\n12\n' | "$APP_M11/cleanup.sh" 2>&1)
RUN_M11D=$(find "$APP_M11/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
if contains "$OUT_M11D" "CMD_OUT_FOR_apt" && contains "$OUT_M11D" "Đã xóa 1, bỏ qua 0, lỗi 1" && contains "$OUT_M11D" "Kết quả xóa đã lưu tại:"; then
  pass "menu 11 delete: command output stays on screen, counts and result path printed"
else
  fail "menu 11 delete: missing command output, counts, or result path"
fi
if [ -n "$RUN_M11D" ] && [ -f "$RUN_M11D/ket-qua-xoa.txt" ] && grep -Fq "[ĐÃ XÓA] Gói apt không còn dùng: old-kernel" "$RUN_M11D/ket-qua-xoa.txt" && grep -Fq "[LỖI] Log hệ thống đã lưu" "$RUN_M11D/ket-qua-xoa.txt"; then
  pass "menu 11 delete: ket-qua-xoa.txt contains [ĐÃ XÓA] and [LỖI]"
else
  fail "menu 11 delete: ket-qua-xoa.txt missing expected lines"
fi
rm -rf -- "$APP_M11/tmp"

# Menu 11 empty -> no folder created
APP_M11E="$SANDBOX/m11 empty app"
make_app_copy "$APP_M11E" "clone"
cat > "$SANDBOX/m11e_snip.sh" <<'EOF'
CLEANUP_OS=Linux
export CLEANUP_OS
PATH="/nonexistent-dir-xyz"
group_os_update_actions() { return 0; }
group_os_update_busy() { return 1; }
EOF
inject_before_loop "$APP_M11E" "$SANDBOX/m11e_snip.sh"
printf '11\n\n12\n' | "$APP_M11E/cleanup.sh" >/dev/null 2>&1
if [ ! -e "$APP_M11E/tmp" ] || [ -z "$(find "$APP_M11E/tmp" -type f 2>/dev/null)" ]; then
  pass "menu 11 empty: creates no report folder"
else
  fail "menu 11 empty: unexpectedly created report files"
fi

# =========================================================================
# 13. Menu 8 projects step: du-an-trong-thung-rac.txt in same run folder,
#     Chi tiết line only, APPEND to ket-qua-xoa.txt keeping earlier lines
# =========================================================================
M8_TRASH_DIR="$SANDBOX/m8_trash_dir"
M8_ORD="$M8_TRASH_DIR/ordinary.txt"
M8_PROJ="$M8_TRASH_DIR/my_project"
mkdir -p "$M8_PROJ/.git"
printf 'ordinary trash data\n' > "$M8_ORD"
printf 'project source data\n' > "$M8_PROJ/main.py"

APP_M8="$SANDBOX/m8 app"
make_app_copy "$APP_M8" "clone"
cat > "$SANDBOX/m8_snip.sh" <<EOF
group_trash_scan() {
  manifest_add 6 file "$M8_ORD"
  manifest_add 7 dir "$M8_PROJ" allow-project
}
group_trash_allowed() {
  [ "\${1:-}" = "$M8_ORD" ]
}
group_trash_project_allowed() {
  [ "\${1:-}" = "$M8_PROJ" ]
}
EOF
inject_before_loop "$APP_M8" "$SANDBOX/m8_snip.sh"

# Answer y to ordinary trash, XOA to projects
OUT_M8=$(printf '8\ny\nXOA\n\n12\n' | "$APP_M8/cleanup.sh" 2>&1)
RUN_M8=$(find "$APP_M8/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
if contains "$OUT_M8" "  Chi tiết: du-an-trong-thung-rac.txt" && contains "$OUT_M8" "my_project"; then
  pass "menu 8 projects: prints detail filename and keeps project list on screen"
else
  fail "menu 8 projects: missing detail filename or project list on screen"
fi
if [ -n "$RUN_M8" ] && [ -f "$RUN_M8/du-an-trong-thung-rac.txt" ] && grep -Fq "$M8_PROJ" "$RUN_M8/du-an-trong-thung-rac.txt"; then
  pass "menu 8 projects: du-an-trong-thung-rac.txt created in same run folder"
else
  fail "menu 8 projects: du-an-trong-thung-rac.txt missing or incomplete"
fi
if [ -n "$RUN_M8" ] && [ -f "$RUN_M8/ket-qua-xoa.txt" ] && grep -Fq "[ĐÃ XÓA] $M8_ORD" "$RUN_M8/ket-qua-xoa.txt" && grep -Fq "[ĐÃ XÓA] $M8_PROJ" "$RUN_M8/ket-qua-xoa.txt"; then
  pass "menu 8 projects: ket-qua-xoa.txt APPENDED keeping ordinary trash line"
else
  fail "menu 8 projects: ket-qua-xoa.txt lost earlier line or missing project line"
fi
rm -rf -- "$APP_M8/tmp"

# =========================================================================
# 14. Menu R removes runs containing the 5 new report filenames
# =========================================================================
APP_RNEW="$SANDBOX/rnew app"
make_app_copy "$APP_RNEW" "clone"
RNEW_ROOT="$APP_RNEW/tmp"
mkdir -p "$RNEW_ROOT/20261226/110000-1" "$RNEW_ROOT/20261226/110000-2" "$RNEW_ROOT/20261226/110000-3" "$RNEW_ROOT/20261226/110000-4" "$RNEW_ROOT/20261226/110000-5"
printf 'a\n' > "$RNEW_ROOT/20261226/110000-1/xem-thu-muc-lon.txt"
printf 'b\n' > "$RNEW_ROOT/20261226/110000-2/cache-trinh-duyet.txt"
printf 'c\n' > "$RNEW_ROOT/20261226/110000-3/du-lieu-lon.txt"
printf 'd\n' > "$RNEW_ROOT/20261226/110000-4/cap-nhat-he-dieu-hanh.txt"
printf 'e\n' > "$RNEW_ROOT/20261226/110000-5/du-an-trong-thung-rac.txt"
OUT_RNEW=$(printf 'R\ny\n\n12\n' | "$APP_RNEW/cleanup.sh" 2>&1)
if contains "$OUT_RNEW" "Số báo cáo: 5" && [ ! -e "$RNEW_ROOT/20261226" ]; then
  pass "menu R: counts and removes runs containing all 5 new report files"
else
  fail "menu R: failed to remove runs with new report files"
fi

# =========================================================================
# 15. Unreadable trash in 5-thung-rac.txt and tong-ket.txt (cases 1-4)
# =========================================================================
TR_EMPTY_HOME="$SANDBOX/tr_empty_home"
mkdir -p "$TR_EMPTY_HOME"
TR_PARTIAL_FILE="$SANDBOX/tr_partial_item.tmp"
printf 'trash item content\n' > "$TR_PARTIAL_FILE"

# Helper: check unreadable 0-item report files
_check_trash_unr_empty() {
  local label="$1"
  local run_dir="$2"
  local pos="$3"
  local expect_macos="$4"
  local f5="$run_dir/5-thung-rac.txt"
  local ft="$run_dir/tong-ket.txt"
  local ok=1
  [ -f "$f5" ] && [ -f "$ft" ] || { fail "$label: missing 5-thung-rac.txt or tong-ket.txt"; return; }
  grep -Fq "Thùng rác" "$f5" || ok=0
  grep -Eq '^Thời gian: [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}$' "$f5" || ok=0
  grep -Fq "Không đọc được thùng rác; có thể vẫn còn dữ liệu bên trong." "$f5" || ok=0
  if grep -Fq "Số mục:" "$f5" || grep -Fq "Tổng dung lượng:" "$f5" || grep -Fq "Không có mục nào." "$f5"; then
    ok=0
  fi
  if [ "$expect_macos" = "1" ]; then
    grep -Fq "Nếu chỉ muốn dọn thùng rác, mở Finder và chọn Dọn sạch Thùng rác." "$f5" || ok=0
    grep -Fq "Cách cấp quyền để xem đầy đủ:" "$f5" || ok=0
  else
    if grep -Fq "Full Disk Access" "$f5"; then ok=0; fi
    grep -Fq 'sudo HOME="$HOME" bash' "$f5" || ok=0
  fi
  grep -Fq "[$pos] Thùng rác: không đọc được" "$ft" || ok=0
  if [ "$ok" -eq 1 ]; then
    pass "$label"
  else
    fail "$label (f5=$(cat "$f5"); ft=$(grep 'Thùng rác' "$ft"))"
  fi
}

# Case 1 (Darwin): unreadable, 0 items (menu 1 and menu 8)
APP_TR_D="$SANDBOX/tr darwin app"
make_app_copy "$APP_TR_D" "clone"
cat > "$SANDBOX/tr_d_snip.sh" <<'EOF'
CLEANUP_OS=Darwin
export CLEANUP_OS
group_system_scan() { return 0; }
group_ai_scan() { return 0; }
group_zero_scan() { return 0; }
group_packages_scan() { return 0; }
group_large_scan() { return 0; }
group_browser_scan() { return 0; }
group_os_update_actions() { return 0; }
group_trash_scan() {
  GROUP_TRASH_UNREADABLE=1
  return 0
}
EOF
inject_before_loop "$APP_TR_D" "$SANDBOX/tr_d_snip.sh"
HOME="$TR_EMPTY_HOME"
export HOME
printf '1\n\n12\n' | "$APP_TR_D/cleanup.sh" >/dev/null 2>&1
RUN_TR_D1=$(find "$APP_TR_D/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
_check_trash_unr_empty "trash case 1 Darwin menu 1" "$RUN_TR_D1" "5/8" "1"
rm -rf -- "$APP_TR_D/tmp"

printf '8\nn\n\n12\n' | "$APP_TR_D/cleanup.sh" >/dev/null 2>&1
RUN_TR_D8=$(find "$APP_TR_D/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
_check_trash_unr_empty "trash case 1 Darwin menu 8" "$RUN_TR_D8" "1/1" "1"
rm -rf -- "$APP_TR_D/tmp"

# Case 1 (Linux): unreadable, 0 items (menu 1 and menu 8)
APP_TR_L="$SANDBOX/tr linux app"
make_app_copy "$APP_TR_L" "clone"
cat > "$SANDBOX/tr_l_snip.sh" <<'EOF'
CLEANUP_OS=Linux
export CLEANUP_OS
group_system_scan() { return 0; }
group_ai_scan() { return 0; }
group_zero_scan() { return 0; }
group_packages_scan() { return 0; }
group_large_scan() { return 0; }
group_browser_scan() { return 0; }
group_os_update_actions() { return 0; }
group_trash_scan() {
  GROUP_TRASH_UNREADABLE=1
  return 0
}
EOF
inject_before_loop "$APP_TR_L" "$SANDBOX/tr_l_snip.sh"
printf '1\n\n12\n' | "$APP_TR_L/cleanup.sh" >/dev/null 2>&1
RUN_TR_L1=$(find "$APP_TR_L/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
_check_trash_unr_empty "trash case 1 Linux menu 1" "$RUN_TR_L1" "5/8" "0"
rm -rf -- "$APP_TR_L/tmp"

printf '8\nn\n\n12\n' | "$APP_TR_L/cleanup.sh" >/dev/null 2>&1
RUN_TR_L8=$(find "$APP_TR_L/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
_check_trash_unr_empty "trash case 1 Linux menu 8" "$RUN_TR_L8" "1/1" "0"
rm -rf -- "$APP_TR_L/tmp"

# Case 2: partially unreadable (items found + GROUP_TRASH_UNREADABLE=1)
APP_TR_P="$SANDBOX/tr partial app"
make_app_copy "$APP_TR_P" "clone"
cat > "$SANDBOX/tr_p_snip.sh" <<EOF
CLEANUP_OS=Linux
export CLEANUP_OS
group_system_scan() { return 0; }
group_ai_scan() { return 0; }
group_zero_scan() { return 0; }
group_packages_scan() { return 0; }
group_large_scan() { return 0; }
group_browser_scan() { return 0; }
group_os_update_actions() { return 0; }
group_trash_scan() {
  GROUP_TRASH_UNREADABLE=1
  manifest_add 6 file "$TR_PARTIAL_FILE"
  return 0
}
EOF
inject_before_loop "$APP_TR_P" "$SANDBOX/tr_p_snip.sh"
printf '1\n\n12\n' | "$APP_TR_P/cleanup.sh" >/dev/null 2>&1
RUN_TR_P1=$(find "$APP_TR_P/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
if [ -n "$RUN_TR_P1" ] && grep -Fq "Số mục: 1" "$RUN_TR_P1/5-thung-rac.txt" && grep -Fq "Tổng dung lượng:" "$RUN_TR_P1/5-thung-rac.txt" && grep -Fq "$TR_PARTIAL_FILE" "$RUN_TR_P1/5-thung-rac.txt" && grep -Fq "Có thùng rác không đọc được; danh sách có thể thiếu." "$RUN_TR_P1/5-thung-rac.txt" && grep -Eq '^\[5/8\] Thùng rác: .+ \(1 mục, có phần không đọc được\)$' "$RUN_TR_P1/tong-ket.txt"; then
  pass "trash case 2 partial menu 1"
else
  fail "trash case 2 partial menu 1 (f5=$(cat "$RUN_TR_P1/5-thung-rac.txt" 2>/dev/null); ft=$(grep 'Thùng rác' "$RUN_TR_P1/tong-ket.txt" 2>/dev/null))"
fi
rm -rf -- "$APP_TR_P/tmp"

printf '8\nn\n\n12\n' | "$APP_TR_P/cleanup.sh" >/dev/null 2>&1
RUN_TR_P8=$(find "$APP_TR_P/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
if [ -n "$RUN_TR_P8" ] && grep -Fq "Số mục: 1" "$RUN_TR_P8/5-thung-rac.txt" && grep -Fq "Tổng dung lượng:" "$RUN_TR_P8/5-thung-rac.txt" && grep -Fq "$TR_PARTIAL_FILE" "$RUN_TR_P8/5-thung-rac.txt" && grep -Fq "Có thùng rác không đọc được; danh sách có thể thiếu." "$RUN_TR_P8/5-thung-rac.txt" && grep -Eq '^\[1/1\] Thùng rác: .+ \(1 mục, có phần không đọc được\)$' "$RUN_TR_P8/tong-ket.txt"; then
  pass "trash case 2 partial menu 8"
else
  fail "trash case 2 partial menu 8 (f5=$(cat "$RUN_TR_P8/5-thung-rac.txt" 2>/dev/null); ft=$(grep 'Thùng rác' "$RUN_TR_P8/tong-ket.txt" 2>/dev/null))"
fi
rm -rf -- "$APP_TR_P/tmp"

# Case 3: readable and empty (menu 1 and menu 8)
APP_TR_E="$SANDBOX/tr empty app"
make_app_copy "$APP_TR_E" "clone"
cat > "$SANDBOX/tr_e_snip.sh" <<'EOF'
CLEANUP_OS=Linux
export CLEANUP_OS
group_system_scan() { return 0; }
group_ai_scan() { return 0; }
group_zero_scan() { return 0; }
group_packages_scan() { return 0; }
group_large_scan() { return 0; }
group_browser_scan() { return 0; }
group_os_update_actions() { return 0; }
group_trash_scan() {
  GROUP_TRASH_UNREADABLE=0
  return 0
}
EOF
inject_before_loop "$APP_TR_E" "$SANDBOX/tr_e_snip.sh"
printf '1\n\n12\n' | "$APP_TR_E/cleanup.sh" >/dev/null 2>&1
RUN_TR_E1=$(find "$APP_TR_E/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
if [ -n "$RUN_TR_E1" ] && grep -Fq "Số mục: 0" "$RUN_TR_E1/5-thung-rac.txt" && grep -Fq "Tổng dung lượng: 0.00 B" "$RUN_TR_E1/5-thung-rac.txt" && grep -Fq "Không có mục nào." "$RUN_TR_E1/5-thung-rac.txt" && grep -Fq "[5/8] Thùng rác: 0.00 B (0 mục)" "$RUN_TR_E1/tong-ket.txt"; then
  pass "trash case 3 readable empty menu 1"
else
  fail "trash case 3 readable empty menu 1"
fi
rm -rf -- "$APP_TR_E/tmp"

printf '8\nn\n\n12\n' | "$APP_TR_E/cleanup.sh" >/dev/null 2>&1
RUN_TR_E8=$(find "$APP_TR_E/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
if [ -n "$RUN_TR_E8" ] && grep -Fq "Số mục: 0" "$RUN_TR_E8/5-thung-rac.txt" && grep -Fq "Tổng dung lượng: 0.00 B" "$RUN_TR_E8/5-thung-rac.txt" && grep -Fq "Không có mục nào." "$RUN_TR_E8/5-thung-rac.txt" && grep -Fq "[1/1] Thùng rác: 0.00 B (0 mục)" "$RUN_TR_E8/tong-ket.txt"; then
  pass "trash case 3 readable empty menu 8"
else
  fail "trash case 3 readable empty menu 8"
fi
rm -rf -- "$APP_TR_E/tmp"

# Case 4: flag must not leak from one menu run to the next (even if scan doesn't reset it)
APP_TR_N="$SANDBOX/tr noleak app"
make_app_copy "$APP_TR_N" "clone"
cat > "$SANDBOX/tr_n_snip.sh" <<'EOF'
CLEANUP_OS=Linux
export CLEANUP_OS
_tr_calls=0
group_system_scan() { return 0; }
group_ai_scan() { return 0; }
group_zero_scan() { return 0; }
group_packages_scan() { return 0; }
group_large_scan() { return 0; }
group_browser_scan() { return 0; }
group_os_update_actions() { return 0; }
group_trash_scan() {
  _tr_calls=$((_tr_calls + 1))
  if [ "$_tr_calls" -eq 1 ]; then
    GROUP_TRASH_UNREADABLE=1
  fi
  return 0
}
EOF
inject_before_loop "$APP_TR_N" "$SANDBOX/tr_n_snip.sh"
printf '1\n\n8\nn\n\n12\n' | "$APP_TR_N/cleanup.sh" >/dev/null 2>&1
RUN_TR_N1=$(find "$APP_TR_N/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | sort | sed -n '1p')
RUN_TR_N2=$(find "$APP_TR_N/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | sort | sed -n '2p')
if [ -n "$RUN_TR_N1" ] && [ -n "$RUN_TR_N2" ] && grep -Fq "Không đọc được thùng rác" "$RUN_TR_N1/5-thung-rac.txt" && grep -Fq "[5/8] Thùng rác: không đọc được" "$RUN_TR_N1/tong-ket.txt" && grep -Fq "Không có mục nào." "$RUN_TR_N2/5-thung-rac.txt" && grep -Fq "[1/1] Thùng rác: 0.00 B (0 mục)" "$RUN_TR_N2/tong-ket.txt"; then
  pass "trash case 4 flag does not leak from menu 1 to menu 8"
else
  fail "trash case 4 flag leaked (r1=$(grep 'Thùng rác' "$RUN_TR_N1/tong-ket.txt" 2>/dev/null); r2=$(grep 'Thùng rác' "$RUN_TR_N2/tong-ket.txt" 2>/dev/null))"
fi
rm -rf -- "$APP_TR_N/tmp"

HOME="$D_OLD_HOME"
export HOME

printf '\nSummary: %d passed, %d failed, %d skipped\n' "$PASS_COUNT" "$FAIL_COUNT" "$SKIP_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
