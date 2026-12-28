#!/usr/bin/env bash
set -u

SCRIPT_DIR=$(CDPATH= cd -P "$(dirname "$0")" && pwd -P)
ROOT=$(CDPATH= cd -P "$SCRIPT_DIR/../.." && pwd -P)
SANDBOX=$(mktemp -d "${TMPDIR:-/tmp}/cleanup-core-test.XXXXXX") || exit 1
SANDBOX=$(CDPATH= cd -P "$SANDBOX" && pwd -P)
HOME="$SANDBOX/home with & ! % ' dấu"
TMPDIR="$SANDBOX/tmp"
export HOME TMPDIR CLEANUP_LARGE_MIN_BYTES=1
mkdir -p "$HOME" "$TMPDIR"

cleanup_test_sandbox() {
  case "$SANDBOX" in
    ""|/|"$HOME"|"$TMPDIR") return ;;
  esac
  rm -rf -- "$SANDBOX"
}
trap cleanup_test_sandbox EXIT

APP_COPY="$SANDBOX/app-copy"
mkdir -p "$APP_COPY/sh"
cp "$ROOT/cleanup.sh" "$APP_COPY/cleanup.sh"
cp -R "$ROOT/sh/"* "$APP_COPY/sh/"
chmod +x "$APP_COPY/cleanup.sh"

. "$ROOT/sh/lib/common.sh"
. "$ROOT/sh/lib/report.sh"
. "$ROOT/sh/lib/group_zero.sh"
. "$ROOT/sh/lib/disk_info.sh"
. "$ROOT/sh/lib/group_large.sh"
. "$ROOT/sh/lib/disk_usage.sh"

report_root() { printf '%s\n' "$SANDBOX/reports"; }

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
  case "$1" in
    *"$2"*) return 0 ;;
    *) return 1 ;;
  esac
}

reset_manifest() {
  : > "$MANIFEST"
  : > "$PATHS"
  MANIFEST_COUNT=0
  CLEAN_FREED=0
}

set_mtime_hours_ago() {
  local path="$1"
  local hours="$2"
  local stamp
  if stamp=$(date -v-"${hours}"H '+%Y%m%d%H%M.%S' 2>/dev/null); then
    :
  else
    stamp=$(date -d "$hours hours ago" '+%Y%m%d%H%M.%S') || return 1
  fi
  touch -t "$stamp" "$path"
}

group_system_zero_roots() {
  printf '%s\n' "$ZERO_ROOT"
}

group_ai_zero_roots() {
  :
}

group_packages_zero_roots() {
  :
}

test_group_zero_age_and_size() {
  ZERO_ROOT="$HOME/zero-root"
  mkdir -p "$ZERO_ROOT"
  local old_empty="$ZERO_ROOT/old-empty"
  local recent_empty="$ZERO_ROOT/recent-empty"
  local old_one_byte="$ZERO_ROOT/old-one-byte"
  : > "$old_empty"
  : > "$recent_empty"
  printf x > "$old_one_byte"
  set_mtime_hours_ago "$old_empty" 25 || return 1
  set_mtime_hours_ago "$recent_empty" 23 || return 1
  set_mtime_hours_ago "$old_one_byte" 25 || return 1
  reset_manifest
  group_zero_scan
  grep -Fxq "$old_empty" "$PATHS" || return 1
  grep -Fxq "$recent_empty" "$PATHS" && return 1
  grep -Fxq "$old_one_byte" "$PATHS" && return 1
  group_zero_allowed "$old_empty" || return 1
  group_zero_allowed "$recent_empty" && return 1
  if group_zero_allowed "$old_one_byte"; then
    return 1
  fi
  return 0
}

test_sparse_file_uses_allocated_bytes() {
  local sparse="$SANDBOX/sparse-file"
  dd if=/dev/zero of="$sparse" bs=1 count=1 seek=200000000 >/dev/null 2>&1 || return 1
  local allocated apparent manifest_bytes
  allocated=$(path_alloc_bytes "$sparse") || return 1
  apparent=$(path_size_bytes "$sparse") || return 1
  [ "$allocated" -lt 1048576 ] || return 1
  [ "$apparent" -ge 200000000 ] || return 1
  reset_manifest
  manifest_add 99 file "$sparse" || return 1
  manifest_bytes=$(manifest_total) || return 1
  [ "$manifest_bytes" = "$allocated" ]
}

prepare_large_fixtures() {
  local puppeteer="$HOME/.cache/puppeteer"
  case "$(uname -s)" in
    Darwin)
      CYPRESS_ITEM="$HOME/Library/Caches/Cypress"
      SYMLINK_ITEM="$HOME/Library/Caches/ms-playwright"
      ;;
    Linux)
      CYPRESS_ITEM="$HOME/.cache/Cypress"
      SYMLINK_ITEM="$HOME/.cache/ms-playwright"
      ;;
    *) return 1 ;;
  esac
  local cypress="$CYPRESS_ITEM"
  mkdir -p "$puppeteer" "$cypress" "$(dirname "$SYMLINK_ITEM")" || return 1
  dd if=/dev/zero of="$puppeteer/model with & ! % ' dữ liệu.bin" bs=1024 count=64 >/dev/null 2>&1 || return 1
  dd if=/dev/zero of="$cypress/keep.bin" bs=1024 count=1 >/dev/null 2>&1 || return 1
  ln -s "$puppeteer" "$SYMLINK_ITEM" 2>/dev/null || return 1
}

test_large_allowlist_safety() {
  prepare_large_fixtures || return 1
  group_large_allowed "$HOME/.cache/puppeteer" || return 1
  group_large_allowed "$HOME/.cache/puppeteer-sibling" && return 1
  group_large_allowed "$SYMLINK_ITEM" && return 1
  reset_manifest
  group_large_scan || return 1
  grep -Fxq "$HOME/.cache/puppeteer" "$PATHS" || return 1
  grep -Fxq "$CYPRESS_ITEM" "$PATHS" || return 1
  if grep -Fxq "$SYMLINK_ITEM" "$PATHS"; then
    return 1
  fi
  return 0
}

test_chrome_model_allowlist_and_home_name() {
  local original_home="$HOME"
  local original_os="${CLEANUP_OS:-}"
  local model="$SANDBOX/author/.config/google-chrome/OptGuideOnDeviceModel"
  local result=0
  HOME="$SANDBOX/author"
  export HOME CLEANUP_OS=Linux
  mkdir -p "$model" || result=1
  printf x > "$model/model.bin" 2>/dev/null || result=1
  group_large_allowed "$model" || result=1
  reset_manifest
  group_large_scan || result=1
  grep -Fxq "$model" "$PATHS" || result=1
  HOME="$original_home"
  export HOME
  if [ -n "$original_os" ]; then
    CLEANUP_OS="$original_os"
    export CLEANUP_OS
  else
    unset CLEANUP_OS
  fi
  [ "$result" -eq 0 ]
}

test_large_rejects_bad_inputs() {
  local bad output
  for bad in '1 abc' '0' '99' '01x' '*'; do
    output=$(group_large_menu <<EOF
$bad
EOF
) || return 1
    contains "$output" 'Lựa chọn không hợp lệ.' || return 1
    if [ "$bad" = '1 abc' ]; then
      contains "$output" 'Đang tìm 1/1: Dữ liệu lớn' || return 1
      contains "$output" 'Đã tìm xong 1/1: Dữ liệu lớn' || return 1
      contains "$output" '[1/1] Dữ liệu lớn' || return 1
    fi
  done
  [ -d "$HOME/.cache/puppeteer" ] && [ -d "$CYPRESS_ITEM" ]
}

test_large_cancel_and_delete_selected() {
  local output
  output=$(group_large_menu <<'EOF'
1
y
EOF
) || return 1
  contains "$output" "$HOME/.cache/puppeteer" || return 1
  contains "$output" 'Đã hủy xóa.' || return 1
  [ -d "$HOME/.cache/puppeteer" ] || return 1

  output=$(group_large_menu <<'EOF'
1 1
XOA
EOF
) || return 1
  contains "$output" "$HOME/.cache/puppeteer" || return 1
  contains "$output" 'CẢNH BÁO: dữ liệu bị xóa vĩnh viễn, không vào thùng rác.' || return 1
  contains "$output" 'Đang dọn 1/1: Dữ liệu lớn...' || return 1
  [ "$(printf '%s\n' "$output" | grep -Fo "$HOME/.cache/puppeteer" | wc -l | tr -d ' ')" = "2" ] || return 1
  contains "$output" 'Kết quả xóa đã lưu tại:' || return 1
  find "$SANDBOX/reports" -name ket-qua-xoa.txt -exec grep -Fq "[ĐÃ XÓA] $HOME/.cache/puppeteer" {} + || return 1
  [ ! -e "$HOME/.cache/puppeteer" ] || return 1
  [ -f "$CYPRESS_ITEM/keep.bin" ]
}

test_large_rechecks_running_guard() {
  local target="$HOME/.cache/puppeteer"
  mkdir -p "$target"
  dd if=/dev/zero of="$target/recreate.bin" bs=1024 count=64 >/dev/null 2>&1 || return 1
  _blocked_calls=0
  group_large_blocked() {
    _blocked_calls=$((_blocked_calls + 1))
    [ "$_blocked_calls" -ge 3 ]
  }
  local output rc=0
  output=$(group_large_menu <<'EOF'
1
XOA
EOF
) || rc=1
  if [ "$rc" -eq 0 ]; then
    if ! contains "$output" '[BỎ QUA - ĐANG CHẠY]'; then
      if ! find "$SANDBOX/reports" -name ket-qua-xoa.txt -exec grep -Fq '[BỎ QUA - ĐANG CHẠY]' {} + 2>/dev/null; then
        rc=1
      fi
    fi
  fi
  [ -f "$target/recreate.bin" ] || rc=1
  . "$ROOT/sh/lib/group_large.sh"
  return "$rc"
}

expect_guard_status() {
  local expected="$1"
  local p="$2"
  if group_large_blocked "$p"; then
    [ "$expected" = "blocked" ]
  else
    [ "$expected" = "clear" ]
  fi
}

test_running_app_patterns_are_specific() {
  local original_os="${CLEANUP_OS:-}"
  local result=0
  _FAKE_PROCESS_LIST=""
  pgrep() {
    local mode="${1:-}"
    local pattern="${2:-}"
    case "$mode" in
      -x) printf '%s\n' "$_FAKE_PROCESS_LIST" | grep -Fxq "$pattern" ;;
      -f) printf '%s\n' "$_FAKE_PROCESS_LIST" | grep -Eq "$pattern" ;;
      -fi) printf '%s\n' "$_FAKE_PROCESS_LIST" | grep -Eiq "$pattern" ;;
      *) return 2 ;;
    esac
  }

  CLEANUP_OS=Darwin
  _FAKE_PROCESS_LIST='/usr/local/bin/chrome-devtools-mcp'
  expect_guard_status clear "$HOME/Library/Application Support/Google/Chrome/OptGuideOnDeviceModel" || result=1
  _FAKE_PROCESS_LIST='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
  expect_guard_status blocked "$HOME/Library/Application Support/Google/Chrome/OptGuideOnDeviceModel" || result=1
  _FAKE_PROCESS_LIST='/usr/local/bin/antigravity-cli'
  expect_guard_status clear "$HOME/.gemini/antigravity-ide/browser_recordings/recording" || result=1
  _FAKE_PROCESS_LIST='/Applications/Antigravity IDE.app/Contents/MacOS/Antigravity IDE'
  expect_guard_status blocked "$HOME/.gemini/antigravity-ide/browser_recordings/recording" || result=1
  _FAKE_PROCESS_LIST='/tmp/Xcode helper'
  expect_guard_status clear "$HOME/Library/Developer/Xcode/DerivedData" || result=1
  _FAKE_PROCESS_LIST='/Applications/Xcode.app/Contents/MacOS/Xcode'
  expect_guard_status blocked "$HOME/Library/Developer/Xcode/DerivedData" || result=1
  _FAKE_PROCESS_LIST='/Applications/Docker.app/Contents/MacOS/Docker'
  expect_guard_status blocked "$HOME/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw" || result=1
  _FAKE_PROCESS_LIST='ollama'
  expect_guard_status blocked "$HOME/.ollama/models" || result=1
  _FAKE_PROCESS_LIST='/Applications/Ollama.app/Contents/MacOS/Ollama'
  expect_guard_status blocked "$HOME/.ollama/models" || result=1

  CLEANUP_OS=Linux
  _FAKE_PROCESS_LIST='chrome-devtools-mcp'
  expect_guard_status clear "$HOME/.config/google-chrome/OptGuideOnDeviceModel" || result=1
  _FAKE_PROCESS_LIST='chrome'
  expect_guard_status blocked "$HOME/.config/google-chrome/OptGuideOnDeviceModel" || result=1
  _FAKE_PROCESS_LIST='antigravity-cli'
  expect_guard_status clear "$HOME/.gemini/antigravity-ide/browser_recordings/recording" || result=1
  _FAKE_PROCESS_LIST='antigravity'
  expect_guard_status blocked "$HOME/.gemini/antigravity-ide/browser_recordings/recording" || result=1
  _FAKE_PROCESS_LIST='com.docker.backend'
  expect_guard_status blocked "$HOME/.docker/desktop/vms/0/data/Docker.raw" || result=1
  _FAKE_PROCESS_LIST='ollama'
  expect_guard_status blocked "$HOME/.ollama/models" || result=1

  unset -f pgrep
  if [ -n "$original_os" ]; then
    CLEANUP_OS="$original_os"
    export CLEANUP_OS
  else
    unset CLEANUP_OS
  fi
  [ "$result" -eq 0 ]
}

test_menu_three_never_lists_large_data() {
  local output="$SANDBOX/menu-three-large.out"
  printf '3\nn\n\n12\n' | "$APP_COPY/cleanup.sh" > "$output" 2>&1 || return 1
  ! grep -Fq "$HOME/.cache/puppeteer" "$output" && ! grep -Fq 'Dữ liệu lớn' "$output"
}

test_group_headings_numbered_by_position() {
  local output="$SANDBOX/menu-zero.out"
  local position
  printf '1\n\n12\n' | "$APP_COPY/cleanup.sh" > "$output" 2>&1 || return 1
  for position in 1 2 3 4 5 6 7 8; do
    grep -Fq "[$position/8]" "$output" || return 1
  done
  if grep -Fq '....' "$output"; then
    return 1
  fi
  if grep -Eq '([Nn]hóm|NHÓM|nhóm)[[:space:]]+[0-9]' "$output"; then
    return 1
  fi
  local m3_out="$SANDBOX/menu-three-dots.out"
  printf '3\nn\n\n12\n' | "$APP_COPY/cleanup.sh" > "$m3_out" 2>&1 || return 1
  if grep -Fq '....' "$m3_out"; then
    return 1
  fi

  output="$SANDBOX/menu-five.out"
  printf '7\nn\n\n12\n' | "$APP_COPY/cleanup.sh" > "$output" 2>&1 || return 1
  grep -Fq '[1/1]' "$output" || return 1
  if grep -Eq '([Nn]hóm|NHÓM|nhóm)[[:space:]]+[0-9]' "$output"; then
    return 1
  fi
  return 0
}

test_analysis_does_not_delete() {
  local marker="$HOME/.cache/puppeteer/recreate.bin"
  local control_dir="$HOME/"$'control\001name'
  local cache_root
  case "${CLEANUP_OS:-$(uname -s 2>/dev/null)}" in
    Darwin) cache_root="$HOME/Library/Caches" ;;
    Linux) cache_root="$HOME/.cache" ;;
    *) return 1 ;;
  esac
  local unreadable="$cache_root/big-folder"
  local locked="$unreadable/locked"
  local report_status
  [ -f "$marker" ] || return 1
  mkdir -p "$control_dir" || return 1
  mkdir -p "$locked" || return 1
  dd if=/dev/zero of="$unreadable/data.bin" bs=1024 count=128 >/dev/null 2>&1 || return 1
  chmod 000 "$locked" || return 1
  disk_usage_report > "$SANDBOX/disk-usage.out"
  report_status=$?
  chmod 700 "$locked" || return 1
  [ "$report_status" -eq 0 ] || return 1
  grep -Fq "$HOME/.cache" "$SANDBOX/disk-usage.out" || return 1
  find "$SANDBOX/reports" -name xem-thu-muc-lon.txt -exec grep -Fq "$HOME/controlname" {} + || return 1
  grep -Fq "$unreadable" "$SANDBOX/disk-usage.out" || return 1
  grep -Fq 'Một số thư mục không đọc được vì chưa đủ quyền, nên dung lượng có thể thấp hơn thực tế.' "$SANDBOX/disk-usage.out" || return 1
  [ -f "$marker" ] || return 1
  printf '2\n\n12\n' | "$APP_COPY/cleanup.sh" > "$SANDBOX/menu-nine.out" 2>&1 || return 1
  grep -Fq 'Đang phân tích dung lượng thư mục' "$SANDBOX/menu-nine.out" || return 1
  grep -Fq 'Đã phân tích xong dung lượng thư mục' "$SANDBOX/menu-nine.out" || return 1
  grep -Fq "$HOME/.cache" "$SANDBOX/menu-nine.out" || return 1
  [ -f "$marker" ]
}

test_menu_three_sandbox_excludes_special_paths() {
  local copy="$SANDBOX/menu3-copy"
  mkdir -p "$copy/sh"
  cp "$ROOT/cleanup.sh" "$copy/cleanup.sh"
  cp -R "$ROOT/sh/"* "$copy/sh/"
  chmod +x "$copy/cleanup.sh"
  local temp="$TMPDIR/old-temp-file"
  local browser="$HOME/.cache/google-chrome/Default/Cache"
  local large="$HOME/.cache/puppeteer"
  local project="$HOME/.Trash/project-package"
  printf x > "$temp"
  set_mtime_hours_ago "$temp" 169 || return 1
  mkdir -p "$browser" "$large" "$project/.git"
  printf x > "$browser/cookie-cache"
  printf x > "$large/large.bin"
  printf x > "$project/.git/HEAD"
  awk -v temp="$temp" '
    /^while :; do$/ {
      print "_gs_scan_temp_current() {"
      print "  manifest_add 2 file \"" temp "\""
      print "}"
      print "_gt_volume_roots() {"
      print "  return 0"
      print "}"
    }
    { print }
  ' "$copy/cleanup.sh" > "$copy/cleanup.sh.new"
  mv "$copy/cleanup.sh.new" "$copy/cleanup.sh"
  chmod +x "$copy/cleanup.sh"
  local output="$SANDBOX/menu-three.out"
  printf '3\ny\n\n12\n' | "$copy/cleanup.sh" > "$output" 2>&1 || return 1
  if [ -e "$temp" ]; then
    cat "$output" >&2
    return 1
  fi
  [ -d "$browser" ] || return 1
  [ -d "$large" ] || return 1
  [ -d "$project" ] || return 1
  grep -Fq 'Xóa vĩnh viễn ' "$output" || return 1
  grep -Fq 'thư mục dự án' "$output" && grep -Fq 'Muốn xóa, hãy vào mục 8.' "$output" || return 1
  return 0
}

test_spinner_does_not_repeat_label_on_narrow_tty() {
  if ! command -v python3 >/dev/null 2>&1; then
    printf 'SKIP: python3 not available for narrow-TTY spinner test\n'
    return 0
  fi
  local script="$SANDBOX/spinner-test.sh"
  {
    printf '_SPIN_PID=""\n'
    awk '
      /^_spin_start\(\) \{/ || /^_spin_stop\(\) \{/ { in_fn=1 }
      in_fn { print }
      in_fn && /^\}$/ { in_fn=0; print "" }
    ' "$ROOT/sh/lib/common.sh"
    awk '
      /^_group_name\(\) \{/ || /^_scan_group_ui\(\) \{/ { in_fn=1 }
      in_fn { print }
      in_fn && /^\}$/ { in_fn=0; print "" }
    ' "$ROOT/cleanup.sh"
    printf '_scan_group() { sleep 1; }\n'
    printf '_scan_group_ui 3 2 5\n'
  } > "$script" || return 1

  python3 - "$script" <<'PY'
import errno
import fcntl
import os
import pty
import select
import struct
import sys
import termios

script = sys.argv[1]
master, slave = pty.openpty()
fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 60, 0, 0))

pid = os.fork()
if pid == 0:
    os.setsid()
    fcntl.ioctl(slave, termios.TIOCSCTTY, 0)
    os.dup2(slave, 0)
    os.dup2(slave, 1)
    os.dup2(slave, 2)
    os.close(master)
    os.close(slave)
    os.execvp("bash", ["bash", script])

os.close(slave)
chunks = []
while True:
    r, _, _ = select.select([master], [], [], 5.0)
    if not r:
        break
    try:
        data = os.read(master, 4096)
    except OSError as exc:
        if exc.errno == errno.EIO:
            break
        raise
    if not data:
        break
    chunks.append(data)

os.close(master)
_, status = os.waitpid(pid, 0)
if not os.WIFEXITED(status) or os.WEXITSTATUS(status) != 0:
    sys.stderr.write(f"spinner child exited with status {status}\n")
    sys.exit(1)

output = b"".join(chunks).decode("utf-8", errors="replace")
scan_count = output.count("Đang tìm 2/5")
done_count = output.count("[✓] Đã tìm xong 2/5")
frame_count = sum(output.count(f"\r  [{ch}") for ch in ("|", "/", "-", "\\"))
distinct_glyphs = sum(1 for ch in ("|", "/", "-", "\\") if f"\r  [{ch}" in output)

if scan_count != 1:
    sys.stderr.write(f"expected 'Đang tìm 2/5' once, got {scan_count}\n")
    sys.exit(1)
if frame_count < 3 or distinct_glyphs < 2:
    sys.stderr.write(
        f"expected several glyph frames, got {frame_count} frames across {distinct_glyphs} glyphs\n"
    )
    sys.exit(1)
if done_count != 1:
    sys.stderr.write(f"expected '[✓] Đã tìm xong 2/5' once, got {done_count}\n")
    sys.exit(1)
PY
}

test_menu_two_spinner_stops_before_results() {
  if ! command -v python3 >/dev/null 2>&1; then
    printf 'SKIP: python3 not available for menu 2 pty spinner test\n'
    return 0
  fi
  local script="$SANDBOX/menu-two-pty-test.sh"
  {
    printf '#!/usr/bin/env bash\n'
    printf 'printf "2\\n\\n12\\n" | bash "%s"\n' "$APP_COPY/cleanup.sh"
  } > "$script" || return 1
  chmod +x "$script"

  python3 - "$script" <<'PY'
import errno
import fcntl
import os
import pty
import select
import struct
import sys
import termios

script = sys.argv[1]
master, slave = pty.openpty()
fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))

pid = os.fork()
if pid == 0:
    os.setsid()
    fcntl.ioctl(slave, termios.TIOCSCTTY, 0)
    os.dup2(slave, 0)
    os.dup2(slave, 1)
    os.dup2(slave, 2)
    os.close(master)
    os.close(slave)
    os.execvp("bash", ["bash", script])

os.close(slave)
chunks = []
while True:
    r, _, _ = select.select([master], [], [], 10.0)
    if not r:
        break
    try:
        data = os.read(master, 4096)
    except OSError as exc:
        if exc.errno == errno.EIO:
            break
        raise
    if not data:
        break
    chunks.append(data)

os.close(master)
_, status = os.waitpid(pid, 0)
if not os.WIFEXITED(status) or os.WEXITSTATUS(status) != 0:
    sys.stderr.write(f"menu 2 child exited with status {status}\n")
    sys.exit(1)

output = b"".join(chunks).decode("utf-8", errors="replace")
done_marker = "[✓] Đã phân tích xong dung lượng thư mục"
result_marker = "[" + os.environ["HOME"] + "]"
done_idx = output.find(done_marker)
result_idx = output.find(result_marker)
if done_idx < 0:
    sys.stderr.write("missing done line for menu 2 spinner\n")
    sys.exit(1)
if result_idx < 0:
    sys.stderr.write("missing disk usage result header\n")
    sys.exit(1)
if done_idx > result_idx:
    sys.stderr.write("done line must appear before the first result line\n")
    sys.exit(1)
for raw_line in output.split("\n"):
    line = raw_line[:-1] if raw_line.endswith("\r") else raw_line
    logical = line.split("\r")[-1]
    if result_marker in logical:
        if not logical.startswith(result_marker):
            sys.stderr.write(f"result text shares the spinner line: {logical!r}\n")
            sys.exit(1)
        break
else:
    sys.stderr.write("missing logical result line\n")
    sys.exit(1)
PY
}

common_init || exit 1

sparse="$SANDBOX/sparse-file"
FAILURES=0
run_case 'group 4 uses a 24-hour age threshold and excludes non-empty files' test_group_zero_age_and_size
run_case 'manifest file sizes use sparse-file allocated blocks' test_sparse_file_uses_allocated_bytes
run_case 'group 8 lists only allowlisted non-symlink items' test_large_allowlist_safety
run_case 'Chrome model is allowed under .config and a home named author' test_chrome_model_allowlist_and_home_name
run_case 'group 8 rejects malformed, out-of-range, and glob input' test_large_rejects_bad_inputs
run_case 'group 8 cancels on y and deletes only the selected item on XOA' test_large_cancel_and_delete_selected
run_case 'group 8 rechecks the running-app guard before deletion' test_large_rechecks_running_guard
run_case 'running-app guards match only the owning applications' test_running_app_patterns_are_specific
run_case 'menu 3 never lists group 8 data' test_menu_three_never_lists_large_data
run_case 'menu 0 and 5 headings use positional numbering' test_group_headings_numbered_by_position
run_case 'menu 9 reports usage without deleting data' test_analysis_does_not_delete
run_case 'menu 3 sandbox deletes only safe temp and excludes special paths' test_menu_three_sandbox_excludes_special_paths
run_case 'spinner prints label once on a 60-column tty' test_spinner_does_not_repeat_label_on_narrow_tty
run_case 'menu 2 spinner stops before results on a tty' test_menu_two_spinner_stops_before_results

if [ "$FAILURES" -ne 0 ]; then
  printf 'FAIL: %s test case(s)\n' "$FAILURES"
  exit 1
fi
printf 'All core Unix tests passed.\n'
