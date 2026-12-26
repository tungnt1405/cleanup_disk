#!/bin/bash
# Kiểm thử nhóm 6 & 7: thùng rác Unix (bash 3.2-compatible, chạy trong sandbox).

set -u

SCRIPT_DIR=$(cd "$(dirname "$0")/../.." && pwd -P)

# shellcheck source=../../sh/lib/common.sh
. "$SCRIPT_DIR/sh/lib/common.sh"
# shellcheck source=../../sh/lib/report.sh
. "$SCRIPT_DIR/sh/lib/report.sh"
# shellcheck source=../../sh/lib/group_trash.sh
. "$SCRIPT_DIR/sh/lib/group_trash.sh"

report_root() { printf '%s\n' "$SANDBOX/reports"; }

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
CLEANUP_ELEVATED=0
EXT_VOL_ROOTS=""

_gt_volume_roots() {
  if [ -n "$EXT_VOL_ROOTS" ]; then
    printf '%s\n' "$EXT_VOL_ROOTS"
  fi
}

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
  EXT_VOL_ROOTS=""
  CLEANUP_ELEVATED=0
  common_cleanup 2>/dev/null || true
  common_init || { fail "common_init ($label)"; exit 1; }
}

manifest_has_group_path() {
  local target_grp="$1"
  local target_path="$2"
  local sz kind grp p
  [ -f "$MANIFEST" ] || return 1
  while IFS=$'\t' read -r -d '' sz kind grp p; do
    if [ "$grp" = "$target_grp" ] && [ "$p" = "$target_path" ]; then
      return 0
    fi
  done < "$MANIFEST"
  return 1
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

assert_exists() {
  local label="$1"
  local p="$2"
  if [ -e "$p" ] || [ -L "$p" ]; then
    pass "$label"
  else
    fail "$label (missing: $p)"
  fi
}

assert_gone() {
  local label="$1"
  local p="$2"
  if [ ! -e "$p" ] && [ ! -L "$p" ]; then
    pass "$label"
  else
    fail "$label (still exists: $p)"
  fi
}

assert_contains() {
  local label="$1"
  local haystack="$2"
  local needle="$3"
  case "$haystack" in
    *"$needle"*) pass "$label" ;;
    *) fail "$label (missing '$needle' in: $haystack)" ;;
  esac
}

assert_not_contains() {
  local label="$1"
  local haystack="$2"
  local needle="$3"
  case "$haystack" in
    *"$needle"*) fail "$label (unexpected '$needle' in: $haystack)" ;;
    *) pass "$label" ;;
  esac
}

# =========================================================================
# 1. Linux: normal item + project + companion .trashinfo + orphan .trashinfo
# =========================================================================
TEST_OS="Linux"
new_home "linux_basic"

FILES="$HOME/.local/share/Trash/files"
INFO="$HOME/.local/share/Trash/info"
mkdir -p "$FILES" "$INFO" "$FILES/myproj/.git" "$FILES/normaldir"
printf 'hello\n' > "$FILES/normal.txt"
printf '[Trash Info]\nPath=/tmp/normal.txt\n' > "$INFO/normal.txt.trashinfo"
printf 'code\n' > "$FILES/myproj/main.sh"
printf '[Trash Info]\nPath=/tmp/myproj\n' > "$INFO/myproj.trashinfo"
printf '[Trash Info]\nPath=/tmp/gone\n' > "$INFO/orphan.trashinfo"
printf 'x\n' > "$FILES/normaldir/a"

group_trash_scan

if manifest_has_group_path 6 "$FILES/normal.txt"; then
  pass "linux: normal file in group 6"
else
  fail "linux: normal file not in group 6"
fi
if manifest_has_group_path 6 "$INFO/normal.txt.trashinfo"; then
  pass "linux: normal companion .trashinfo in group 6"
else
  fail "linux: normal companion .trashinfo not in group 6"
fi
if manifest_has_group_path 6 "$INFO/orphan.trashinfo"; then
  pass "linux: orphan .trashinfo in group 6"
else
  fail "linux: orphan .trashinfo not in group 6"
fi
if manifest_has_group_path 6 "$FILES/myproj"; then
  fail "linux: project dir MUST NOT be in group 6"
else
  pass "linux: project dir excluded from group 6"
fi
if manifest_has_group_path 7 "$FILES/myproj"; then
  pass "linux: project dir in group 7"
else
  fail "linux: project dir missing from group 7"
fi
if manifest_has_group_path 6 "$INFO/myproj.trashinfo"; then
  fail "linux: project companion .trashinfo MUST NOT be in group 6"
else
  pass "linux: project companion .trashinfo excluded from group 6"
fi
if manifest_has_group_path 7 "$INFO/myproj.trashinfo"; then
  fail "linux: project companion .trashinfo MUST NOT inflate group 7 count"
else
  pass "linux: project companion .trashinfo not counted as separate group 7 entry"
fi

# group_trash_unreadable should be false (1) when readable
if group_trash_unreadable; then
  fail "linux: readable trash reported unreadable"
else
  pass "linux: readable trash not unreadable"
fi

# Notice mentions 1 project
NOTICE=$(group_trash_projects_notice)
assert_contains "linux: project notice format" "$NOTICE" "Có 1 thư mục dự án trong thùng rác ("
assert_contains "linux: project notice suffix" "$NOTICE" ", chỉ xóa được ở mục 8 sau khi xác nhận riêng."

# Clean group 6 (normal trash): normal items and orphan go, project & its companion stay
group_trash_clean >/dev/null
assert_gone "linux: normal file deleted" "$FILES/normal.txt"
assert_gone "linux: normal .trashinfo deleted" "$INFO/normal.txt.trashinfo"
assert_gone "linux: orphan .trashinfo deleted" "$INFO/orphan.trashinfo"
assert_gone "linux: normal dir deleted" "$FILES/normaldir"
assert_exists "linux: project kept after group 6 clean" "$FILES/myproj"
assert_exists "linux: project companion .trashinfo kept after group 6 clean" "$INFO/myproj.trashinfo"

# Project menu: 'y' must NOT delete
OUT_Y=$(printf 'y\n' | group_trash_projects_menu)
assert_contains "linux: project menu warning" "$OUT_Y" "CẢNH BÁO: đây là thư mục dự án (mã nguồn), xóa là mất vĩnh viễn."
assert_contains "linux: project menu prompt" "$OUT_Y" "Gõ XOA để xóa các thư mục dự án này: "
assert_exists "linux: 'y' does not delete project" "$FILES/myproj"
assert_exists "linux: 'y' does not delete project companion" "$INFO/myproj.trashinfo"

# Project menu: 'XOA ' (trailing space) must NOT delete
printf 'XOA \n' | group_trash_projects_menu >/dev/null
assert_exists "linux: 'XOA ' does not delete project" "$FILES/myproj"
assert_exists "linux: 'XOA ' does not delete project companion" "$INFO/myproj.trashinfo"

# Project menu: exact 'XOA' deletes project AND its companion
OUT_XOA=$(printf 'XOA\n' | group_trash_projects_menu)
assert_gone "linux: exact 'XOA' deletes project" "$FILES/myproj"
assert_gone "linux: exact 'XOA' deletes project companion" "$INFO/myproj.trashinfo"
assert_contains "linux: exact 'XOA' reports deleted" "$OUT_XOA" "[ĐÃ XÓA]"

# =========================================================================
# 2. Linux: external volume roots via _gt_volume_roots (with space & Vietnamese)
# =========================================================================
TEST_OS="Linux"
new_home "linux_extvol"

EXT_VOL="$SANDBOX/ext_Ổ đĩa dữ liệu & backup"
EXT_FILES="$EXT_VOL/.Trash-1000/files"
EXT_INFO="$EXT_VOL/.Trash-1000/info"
mkdir -p "$EXT_FILES" "$EXT_INFO" "$EXT_FILES/proj_ext"
printf 'x\n' > "$EXT_FILES/proj_ext/package.json"
printf 'data\n' > "$EXT_FILES/extfile.bin"
printf '[Trash Info]\nPath=/ext/extfile.bin\n' > "$EXT_INFO/extfile.bin.trashinfo"
printf '[Trash Info]\nPath=/ext/proj_ext\n' > "$EXT_INFO/proj_ext.trashinfo"

EXT_VOL_ROOTS="$(printf '%s\n%s' "$EXT_FILES" "$EXT_INFO")"
group_trash_scan

if manifest_has_group_path 6 "$EXT_FILES/extfile.bin"; then
  pass "linux extvol: normal file in group 6"
else
  fail "linux extvol: normal file missing from group 6"
fi
if manifest_has_group_path 7 "$EXT_FILES/proj_ext"; then
  pass "linux extvol: project dir in group 7"
else
  fail "linux extvol: project dir missing from group 7"
fi
if manifest_has_group_path 6 "$EXT_INFO/proj_ext.trashinfo"; then
  fail "linux extvol: project companion must not be in group 6"
else
  pass "linux extvol: project companion excluded from group 6"
fi

group_trash_clean >/dev/null
assert_gone "linux extvol: normal file deleted" "$EXT_FILES/extfile.bin"
assert_gone "linux extvol: normal companion deleted" "$EXT_INFO/extfile.bin.trashinfo"
assert_exists "linux extvol: project kept" "$EXT_FILES/proj_ext"
assert_exists "linux extvol: project companion kept" "$EXT_INFO/proj_ext.trashinfo"

# =========================================================================
# 3. Linux: \040 decoding helper for /proc/self/mounts
# =========================================================================
DECODED=$(_gt_unescape_octal '/mnt/My\040Drive\040&amp;\011x\134y')
assert_eq "linux: octal unescape \\040 \\011 \\134" "$DECODED" "$(printf '/mnt/My Drive &amp;\tx\\y')"

# =========================================================================
# 4. Darwin: normal + project + external volume + symlinked volume skipped
# =========================================================================
TEST_OS="Darwin"
new_home "darwin_basic"

mkdir -p "$HOME/.Trash/proj_mac/.git"
printf 'mac\n' > "$HOME/.Trash/macfile.txt"
printf 'src\n' > "$HOME/.Trash/proj_mac/README.md"

DARWIN_VOL="$SANDBOX/darwin_vol_My Drive"
DARWIN_TRASH="$DARWIN_VOL/.Trashes/501"
mkdir -p "$DARWIN_TRASH/ext_proj"
printf 'e\n' > "$DARWIN_TRASH/ext_file.txt"
printf 'Cargo\n' > "$DARWIN_TRASH/ext_proj/Cargo.toml"

# Symlinked volume root must be skipped even if returned by _gt_volume_roots
REAL_SYM_TARGET="$SANDBOX/real_sym_vol"
mkdir -p "$REAL_SYM_TARGET/.Trashes/501"
printf 'keep\n' > "$REAL_SYM_TARGET/.Trashes/501/secret.txt"
ln -s "$REAL_SYM_TARGET" "$SANDBOX/sym_vol"

EXT_VOL_ROOTS="$(printf '%s\n%s' "$DARWIN_TRASH" "$SANDBOX/sym_vol/.Trashes/501")"
group_trash_scan

if manifest_has_group_path 6 "$HOME/.Trash/macfile.txt"; then
  pass "darwin: normal file in group 6"
else
  fail "darwin: normal file missing from group 6"
fi
if manifest_has_group_path 7 "$HOME/.Trash/proj_mac"; then
  pass "darwin: project dir in group 7"
else
  fail "darwin: project dir missing from group 7"
fi
if manifest_has_group_path 6 "$DARWIN_TRASH/ext_file.txt"; then
  pass "darwin extvol: normal file in group 6"
else
  fail "darwin extvol: normal file missing from group 6"
fi
if manifest_has_group_path 7 "$DARWIN_TRASH/ext_proj"; then
  pass "darwin extvol: project dir in group 7"
else
  fail "darwin extvol: project dir missing from group 7"
fi
if manifest_has_group_path 6 "$SANDBOX/sym_vol/.Trashes/501/secret.txt"; then
  fail "darwin: symlinked volume MUST be skipped"
else
  pass "darwin: symlinked volume skipped"
fi

group_trash_clean >/dev/null
assert_gone "darwin: home normal file deleted" "$HOME/.Trash/macfile.txt"
assert_gone "darwin: extvol normal file deleted" "$DARWIN_TRASH/ext_file.txt"
assert_exists "darwin: home project kept" "$HOME/.Trash/proj_mac"
assert_exists "darwin: extvol project kept" "$DARWIN_TRASH/ext_proj"
assert_exists "darwin: symlinked volume item untouched" "$REAL_SYM_TARGET/.Trashes/501/secret.txt"

# Empty readable trash does NOT trigger unreadable
new_home "darwin_empty"
mkdir -p "$HOME/.Trash"
group_trash_scan
if group_trash_unreadable; then
  fail "darwin: empty readable trash reported unreadable"
else
  pass "darwin: empty readable trash not unreadable"
fi
EMPTY_NOTICE=$(group_trash_projects_notice)
assert_eq "darwin: no projects notice empty" "$EMPTY_NOTICE" ""

# =========================================================================
# 5. Unreadable trash root (both Darwin & Linux)
# =========================================================================
if [ "$(id -u)" -eq 0 ]; then
  skip "unreadable trash tests (running as root)"
else
  TEST_OS="Darwin"
  new_home "darwin_unreadable"
  mkdir -p "$HOME/.Trash"
  printf 'junk\n' > "$HOME/.Trash/junk"
  chmod 000 "$HOME/.Trash"
  ERR_FILE="$SANDBOX/darwin_unreadable_stderr"
  group_trash_scan 2>"$ERR_FILE"
  if group_trash_unreadable; then
    pass "darwin: group_trash_unreadable returns 0"
  else
    fail "darwin: group_trash_unreadable should return 0"
  fi
  ERR_TXT=$(cat "$ERR_FILE")
  assert_contains "darwin: stderr keeps Full Disk Access warning" "$ERR_TXT" "Cảnh báo: không đọc được thùng rác $HOME/.Trash; trên macOS hãy cấp Full Disk Access cho Terminal."
  assert_contains "darwin: stderr adds Finder hint" "$ERR_TXT" "Hoặc mở Finder và chọn Dọn sạch Thùng rác."
  chmod 700 "$HOME/.Trash"

  TEST_OS="Linux"
  new_home "linux_unreadable"
  mkdir -p "$HOME/.local/share/Trash/files"
  printf 'junk\n' > "$HOME/.local/share/Trash/files/junk"
  chmod 000 "$HOME/.local/share/Trash/files"
  ERR_FILE="$SANDBOX/linux_unreadable_stderr"
  group_trash_scan 2>"$ERR_FILE"
  if group_trash_unreadable; then
    pass "linux: group_trash_unreadable returns 0"
  else
    fail "linux: group_trash_unreadable should return 0"
  fi
  chmod 700 "$HOME/.local/share/Trash/files"
fi

# =========================================================================
# 6. Companion kept when safe_delete fails or item becomes a project
# =========================================================================
TEST_OS="Linux"
new_home "linux_companion_guard"

C_FILES="$HOME/.local/share/Trash/files"
C_INFO="$HOME/.local/share/Trash/info"
mkdir -p "$C_FILES" "$C_INFO" "$C_FILES/turns_proj"
printf 'locked\n' > "$C_FILES/fail_del.txt"
printf '[Trash Info]\nPath=/tmp/fail_del.txt\n' > "$C_INFO/fail_del.txt.trashinfo"
printf 'x\n' > "$C_FILES/turns_proj/readme.txt"
printf '[Trash Info]\nPath=/tmp/turns_proj\n' > "$C_INFO/turns_proj.trashinfo"
printf 'ok\n' > "$C_FILES/ok.txt"
printf '[Trash Info]\nPath=/tmp/ok.txt\n' > "$C_INFO/ok.txt.trashinfo"
ln -s "$C_FILES/ok.txt" "$C_FILES/sym_item"
printf '[Trash Info]\nPath=/tmp/sym_item\n' > "$C_INFO/sym_item.trashinfo"

group_trash_scan

# Simulate item becoming a project between scan and clean
mkdir -p "$C_FILES/turns_proj/.git"

# Override safe_delete to fail only for fail_del.txt
_orig_safe_delete_body=$(declare -f safe_delete | sed '1s/^safe_delete /_real_safe_delete /')
eval "$_orig_safe_delete_body"
safe_delete() {
  if [ "${1:-}" = "$C_FILES/fail_del.txt" ]; then
    return 1
  fi
  _real_safe_delete "$@"
}

group_trash_clean >/dev/null

# Restore safe_delete
eval "$(declare -f _real_safe_delete | sed '1s/^_real_safe_delete /safe_delete /')"
unset -f _real_safe_delete

assert_exists "companion guard: failed delete item kept" "$C_FILES/fail_del.txt"
assert_exists "companion guard: failed delete .trashinfo kept" "$C_INFO/fail_del.txt.trashinfo"
assert_exists "companion guard: became-project dir kept" "$C_FILES/turns_proj"
assert_exists "companion guard: became-project .trashinfo kept" "$C_INFO/turns_proj.trashinfo"
assert_exists "companion guard: symlink item kept" "$C_FILES/sym_item"
assert_exists "companion guard: symlink .trashinfo kept" "$C_INFO/sym_item.trashinfo"
assert_gone "companion guard: normal item deleted" "$C_FILES/ok.txt"
assert_gone "companion guard: normal .trashinfo deleted" "$C_INFO/ok.txt.trashinfo"

# =========================================================================
# 7. Companion NOT listed at scan time when manifest_add refuses files/X
# =========================================================================
TEST_OS="Linux"
new_home "linux_manifest_refused"

R_FILES="$HOME/.local/share/Trash/files"
R_INFO="$HOME/.local/share/Trash/info"
mkdir -p "$R_FILES" "$R_INFO"
printf 'refused\n' > "$R_FILES/refused.txt"
printf '[Trash Info]\nPath=/tmp/refused.txt\n' > "$R_INFO/refused.txt.trashinfo"
printf 'kept_ok\n' > "$R_FILES/good.txt"
printf '[Trash Info]\nPath=/tmp/good.txt\n' > "$R_INFO/good.txt.trashinfo"

eval "$(declare -f manifest_add | sed '1s/^manifest_add /_real_manifest_add /')"
manifest_add() {
  if [ "${3:-}" = "$R_FILES/refused.txt" ]; then
    return 1
  fi
  _real_manifest_add "$@"
}

# Also verify files are ordered before info even if _gt_volume_roots returns info first
EXT_VOL_ROOTS="$(printf '%s\n%s' "$R_INFO" "$R_FILES")"
group_trash_scan

eval "$(declare -f _real_manifest_add | sed '1s/^_real_manifest_add /manifest_add /')"
unset -f _real_manifest_add

if manifest_has_group_path 6 "$R_INFO/refused.txt.trashinfo"; then
  fail "scan refused: .trashinfo must not be listed when manifest_add refused files/X"
else
  pass "scan refused: .trashinfo skipped when manifest_add refused files/X"
fi
if manifest_has_group_path 6 "$R_INFO/good.txt.trashinfo"; then
  pass "scan refused: normal .trashinfo still listed"
else
  fail "scan refused: normal .trashinfo missing"
fi

# =========================================================================
# 8. Elevated sudo: _gt_target_uids includes HOME owner UID without dupes
# =========================================================================
TEST_OS="Darwin"
new_home "sudo_uids"
CLEANUP_ELEVATED=1

id() {
  if [ "${1:-}" = "-u" ]; then
    printf '0\n'
  else
    command id "$@"
  fi
}
path_owner_uid() {
  if [ "${1:-}" = "$HOME" ]; then
    printf '501\n'
  else
    printf '501\n'
  fi
}
_gt_other_users() {
  printf '%s\n' "$SANDBOX/other_u501"
}

UIDS_OUT=$(_gt_target_uids "Darwin" | tr '\n' ',')
unset -f id path_owner_uid
_gt_other_users() { :; }

assert_eq "sudo elevated: _gt_target_uids includes 0 and HOME owner 501 once" "$UIDS_OUT" "0,501,"

printf '\nSummary: %d passed, %d failed, %d skipped\n' "$PASS_COUNT" "$FAIL_COUNT" "$SKIP_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
