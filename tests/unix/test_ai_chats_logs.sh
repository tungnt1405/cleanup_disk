#!/bin/bash
# Kiểm thử nhóm 3: SQLite logs, chat AI cũ, log > N ngày, tiến trình đang chạy và --ai-days.

set -u

REPO_DIR=$(CDPATH= cd -P "$(dirname "$0")/../.." && pwd -P)
SANDBOX=$(mktemp -d "${TMPDIR:-/tmp}/cleanup-ai-test.XXXXXX") || exit 1
SANDBOX=$(CDPATH= cd -P "$SANDBOX" && pwd -P) || exit 1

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

set_mtime_days_ago() {
  local path="$1"
  local days="$2"
  local stamp
  if stamp=$(date -v-"${days}"d '+%Y%m%d%H%M.%S' 2>/dev/null); then
    :
  else
    stamp=$(date -d "$days days ago" '+%Y%m%d%H%M.%S') || return 1
  fi
  touch -t "$stamp" "$path"
}

mk_file_age() {
  local f="$1"
  local days="$2"
  mkdir -p "$(dirname "$f")"
  printf 'payload data for testing\n' > "$f"
  set_mtime_days_ago "$f" "$days"
}

mk_dir_age() {
  local d="$1"
  local days="$2"
  mkdir -p "$d"
  set_mtime_days_ago "$d" "$days"
}

in_manifest() {
  grep -Fxq -e "$1" "$PATHS" 2>/dev/null
}

assert_in() {
  local label="$1" p="$2"
  if in_manifest "$p"; then
    pass "$label"
  else
    fail "$label (not in manifest: $p)"
  fi
}

assert_not_in() {
  local label="$1" p="$2"
  if in_manifest "$p"; then
    fail "$label (unexpectedly in manifest: $p)"
  else
    pass "$label"
  fi
}

assert_listed_and_allowed() {
  local label="$1" p="$2"
  if ! in_manifest "$p"; then
    fail "$label (not listed: $p)"
    return 1
  fi
  if ! group_ai_allowed "$p"; then
    fail "$label (not allowed: $p)"
    return 1
  fi
  pass "$label"
}

assert_neither() {
  local label="$1" p="$2"
  if in_manifest "$p"; then
    fail "$label (unexpectedly listed: $p)"
    return 1
  fi
  if group_ai_allowed "$p"; then
    fail "$label (unexpectedly allowed: $p)"
    return 1
  fi
  pass "$label"
}

# Tạo thư mục bin giả lập pgrep
make_pgrep_stub() {
  local bindir="$1"
  local body="$2"
  mkdir -p "$bindir"
  cat > "$bindir/pgrep" <<EOF
#!/bin/sh
$body
EOF
  chmod +x "$bindir/pgrep"
}

# Copy app để chạy E2E (clone mode để báo cáo vào tmp/ trong sandbox)
make_app_copy() {
  local dst="$1"
  mkdir -p "$dst/sh" "$dst/.git"
  cp "$REPO_DIR/cleanup.sh" "$dst/cleanup.sh"
  cp -R "$REPO_DIR/sh/"* "$dst/sh/"
  chmod +x "$dst/cleanup.sh"
}

ORIG_PATH="$PATH"
TEST_OS="Linux"
CLEANUP_ELEVATED=0

# Source libs
# shellcheck source=../../sh/lib/common.sh
. "$REPO_DIR/sh/lib/common.sh"
# shellcheck source=../../sh/lib/group_ai.sh
. "$REPO_DIR/sh/lib/group_ai.sh"

uname() {
  if [ "${1:-}" = "-s" ]; then
    printf '%s\n' "$TEST_OS"
  else
    command uname "$@"
  fi
}

STUB_NO_PROC="$SANDBOX/bin_none"
make_pgrep_stub "$STUB_NO_PROC" 'exit 1'

new_env() {
  local label="$1"
  HOME="$SANDBOX/home $label"
  TMPDIR="$SANDBOX/tmp $label"
  mkdir -p "$HOME" "$TMPDIR"
  export HOME TMPDIR
  XDG_CACHE_HOME=""
  XDG_DATA_HOME=""
  export XDG_CACHE_HOME XDG_DATA_HOME
  PATH="$STUB_NO_PROC:$ORIG_PATH"
  export PATH
  unset _GAI_DAYS AI_DAYS CLEANUP_AI_DAYS
  common_cleanup 2>/dev/null || true
  common_init || { fail "common_init ($label)"; exit 1; }
}

UUID1="11111111-1111-4111-8111-111111111111"
UUID2="22222222-2222-4222-8222-222222222222"
UUID3="33333333-3333-4333-8333-333333333333"
UUID4="44444444-4444-4444-8444-444444444444"

# =========================================================================
# 1. Rules 1-6 with default 7 days (Linux + spaces in HOME)
# =========================================================================
TEST_OS="Linux"
new_env "rules_default"

# Rule 1: Codex SQLite logs (no age limit)
mk_file_age "$HOME/.codex/logs_1.sqlite" 0
mk_file_age "$HOME/.codex/logs_1.sqlite-wal" 0
mk_file_age "$HOME/.codex/logs_1.sqlite-shm" 0
mk_file_age "$HOME/.codex/sqlite/logs_42.sqlite" 0
mk_file_age "$HOME/.codex/sqlite/logs_42.sqlite-wal" 0
mk_file_age "$HOME/.codex/sqlite/logs_42.sqlite-shm" 0
# Must NOT select
mk_file_age "$HOME/.codex/state_5.sqlite" 40
mk_file_age "$HOME/.codex/memories_1.sqlite" 40
mk_file_age "$HOME/.codex/goals_1.sqlite" 40
mk_file_age "$HOME/.codex/queue_1.sqlite" 40
mk_file_age "$HOME/.codex/codex-dev.db" 40
mk_file_age "$HOME/.codex/logs_abc.sqlite" 40
mk_file_age "$HOME/.codex/logs_.sqlite" 40
mk_file_age "$HOME/.codex/other.sqlite" 40
mk_file_age "$HOME/.codex/sub/logs_9.sqlite" 40

# Rule 2: Codex chats (sessions/YYYY/MM/DD/*.jsonl and archived_sessions/*.jsonl)
mk_file_age "$HOME/.codex/sessions/2026/01/05/old.jsonl" 8
mk_file_age "$HOME/.codex/sessions/2026/01/05/fresh.jsonl" 6
mk_file_age "$HOME/.codex/sessions/2026/01/05/notes.txt" 8
mk_file_age "$HOME/.codex/sessions/abcd/01/05/bad.jsonl" 8
mk_file_age "$HOME/.codex/sessions/2026/01/shallow.jsonl" 8
mk_file_age "$HOME/.codex/sessions/2026/01/05/deep/too_deep.jsonl" 8
mk_file_age "$HOME/.codex/archived_sessions/old_arch.jsonl" 8
mk_file_age "$HOME/.codex/archived_sessions/fresh_arch.jsonl" 6

# Rule 3: Copilot chats (UUID dir as one unit, everything inside > 7d)
mk_file_age "$HOME/.copilot/session-state/$UUID1/nested/events.jsonl" 8
set_mtime_days_ago "$HOME/.copilot/session-state/$UUID1/nested" 8
set_mtime_days_ago "$HOME/.copilot/session-state/$UUID1" 8
mk_file_age "$HOME/.copilot/session-state/$UUID2/nested/old.jsonl" 8
mk_file_age "$HOME/.copilot/session-state/$UUID2/nested/fresh.jsonl" 6
set_mtime_days_ago "$HOME/.copilot/session-state/$UUID2/nested" 8
set_mtime_days_ago "$HOME/.copilot/session-state/$UUID2" 8
mk_file_age "$HOME/.copilot/session-state/not-a-uuid/a.jsonl" 8
set_mtime_days_ago "$HOME/.copilot/session-state/not-a-uuid" 8
mk_file_age "$HOME/.copilot/session-state/.session-operation-locks/lock1" 8
set_mtime_days_ago "$HOME/.copilot/session-state/.session-operation-locks" 8
mk_file_age "$HOME/.copilot/session-state/session-store.db" 40

# Rule 4: Antigravity chats (3 exact roots, UUID .db/.pb + -wal/-shm, newest of .db and -wal)
for ag in antigravity antigravity-cli antigravity-ide; do
  mk_file_age "$HOME/.gemini/$ag/conversations/$UUID1.db" 8
  mk_file_age "$HOME/.gemini/$ag/conversations/$UUID1.db-wal" 8
  mk_file_age "$HOME/.gemini/$ag/conversations/$UUID1.db-shm" 8
  mk_file_age "$HOME/.gemini/$ag/conversations/$UUID2.pb" 8
  mk_file_age "$HOME/.gemini/$ag/conversations/$UUID3.db" 8
  mk_file_age "$HOME/.gemini/$ag/conversations/$UUID3.db-wal" 6
  mk_file_age "$HOME/.gemini/$ag/conversations/$UUID3.db-shm" 8
  mk_file_age "$HOME/.gemini/$ag/conversations/$UUID4.pb" 6
  mk_file_age "$HOME/.gemini/$ag/conversations/not-a-uuid.db" 8
  mk_file_age "$HOME/.gemini/$ag/conversations/conversation_summaries.db" 40
done
mk_file_age "$HOME/.gemini/$UUID1.db" 40
mk_file_age "$HOME/.gemini/tmp/file.tmp" 40
mk_file_age "$HOME/.gemini/brain/note.md" 40
mk_file_age "$HOME/.gemini/config/cfg.json" 40
mk_file_age "$HOME/.gemini/antigravity-backup/conversations/$UUID1.db" 40
mk_file_age "$HOME/.gemini/antigravity/conversations/$UUID4.db-wal" 40

# Rule 5: Claude + OpenCode
mk_file_age "$HOME/.claude/projects/proj1/old.jsonl" 8
mk_file_age "$HOME/.claude/projects/proj1/fresh.jsonl" 6
# Claude per-chat folders: <uuid>/ beside <uuid>.jsonl
mk_file_age "$HOME/.claude/projects/proj1/$UUID1.jsonl" 8
mk_file_age "$HOME/.claude/projects/proj1/$UUID1/nested/tool.txt" 8
set_mtime_days_ago "$HOME/.claude/projects/proj1/$UUID1/nested" 8
set_mtime_days_ago "$HOME/.claude/projects/proj1/$UUID1" 8
# absent jsonl -> selected
mk_file_age "$HOME/.claude/projects/proj1/$UUID2/sub/data.bin" 8
set_mtime_days_ago "$HOME/.claude/projects/proj1/$UUID2/sub" 8
set_mtime_days_ago "$HOME/.claude/projects/proj1/$UUID2" 8
# fresh sibling jsonl -> kept
mk_file_age "$HOME/.claude/projects/proj1/$UUID3.jsonl" 6
mk_file_age "$HOME/.claude/projects/proj1/$UUID3/old.txt" 8
set_mtime_days_ago "$HOME/.claude/projects/proj1/$UUID3" 8
# fresh deep file -> kept
mk_file_age "$HOME/.claude/projects/proj1/$UUID4.jsonl" 8
mk_file_age "$HOME/.claude/projects/proj1/$UUID4/deep/fresh.txt" 6
set_mtime_days_ago "$HOME/.claude/projects/proj1/$UUID4/deep" 8
set_mtime_days_ago "$HOME/.claude/projects/proj1/$UUID4" 8
# memory/ with old files -> kept
mk_file_age "$HOME/.claude/projects/proj1/memory/MEMORY.md" 40
set_mtime_days_ago "$HOME/.claude/projects/proj1/memory" 40
mk_file_age "$HOME/.claude/todos/old.json" 8
mk_file_age "$HOME/.claude/todos/fresh.json" 6
mk_file_age "$HOME/.opencode/opencode.db" 40

# Rule 6: Logs (not whole folder; direct child files > 7d; direct child dirs all inside > 7d)
mk_file_age "$HOME/.claude/logs/old.log" 8
mk_file_age "$HOME/.claude/logs/fresh.log" 6
mk_file_age "$HOME/.claude/logs/old_sub/a.log" 8
set_mtime_days_ago "$HOME/.claude/logs/old_sub" 8
mk_file_age "$HOME/.claude/logs/mixed_sub/old.log" 8
mk_file_age "$HOME/.claude/logs/mixed_sub/fresh.log" 6
set_mtime_days_ago "$HOME/.claude/logs/mixed_sub" 8
mk_file_age "$HOME/.claude/old_root.log" 8
mk_file_age "$HOME/.claude/fresh_root.log" 6
mk_file_age "$HOME/.claude/old_root.log.1" 8
mk_file_age "$HOME/.claude/fresh_root.log.1" 6
# Cache/tmp keep no age limit
mk_file_age "$HOME/.claude/cache/fresh_cache" 0
mk_file_age "$HOME/.codex/cache/fresh_cache" 0
# .codex/tmp and .codex/.tmp untouched
mk_file_age "$HOME/.codex/tmp/keep" 40
mk_file_age "$HOME/.codex/.tmp/keep" 40

# Scan silently
SCAN_OUT=$(group_ai_scan 2>&1)
if [ -z "$SCAN_OUT" ]; then
  pass "group_ai_scan prints nothing during scan"
else
  fail "group_ai_scan printed during scan: $SCAN_OUT"
fi

# Re-run scan directly in current shell to populate manifest
group_ai_scan

# Assert Rule 1
assert_listed_and_allowed "R1 codex logs_1.sqlite (fresh)" "$HOME/.codex/logs_1.sqlite"
assert_listed_and_allowed "R1 codex logs_1.sqlite-wal" "$HOME/.codex/logs_1.sqlite-wal"
assert_listed_and_allowed "R1 codex logs_1.sqlite-shm" "$HOME/.codex/logs_1.sqlite-shm"
assert_listed_and_allowed "R1 codex/sqlite logs_42.sqlite" "$HOME/.codex/sqlite/logs_42.sqlite"
assert_listed_and_allowed "R1 codex/sqlite logs_42.sqlite-wal" "$HOME/.codex/sqlite/logs_42.sqlite-wal"
assert_listed_and_allowed "R1 codex/sqlite logs_42.sqlite-shm" "$HOME/.codex/sqlite/logs_42.sqlite-shm"
assert_neither "R1 excludes state_5.sqlite" "$HOME/.codex/state_5.sqlite"
assert_neither "R1 excludes memories_1.sqlite" "$HOME/.codex/memories_1.sqlite"
assert_neither "R1 excludes goals_1.sqlite" "$HOME/.codex/goals_1.sqlite"
assert_neither "R1 excludes queue_1.sqlite" "$HOME/.codex/queue_1.sqlite"
assert_neither "R1 excludes codex-dev.db" "$HOME/.codex/codex-dev.db"
assert_neither "R1 excludes logs_abc.sqlite" "$HOME/.codex/logs_abc.sqlite"
assert_neither "R1 excludes logs_.sqlite" "$HOME/.codex/logs_.sqlite"
assert_neither "R1 excludes other.sqlite" "$HOME/.codex/other.sqlite"
assert_neither "R1 excludes sub/logs_9.sqlite" "$HOME/.codex/sub/logs_9.sqlite"

# Assert Rule 2
assert_listed_and_allowed "R2 codex sessions/YYYY/MM/DD old.jsonl (8d)" "$HOME/.codex/sessions/2026/01/05/old.jsonl"
assert_neither "R2 codex sessions/YYYY/MM/DD fresh.jsonl (6d)" "$HOME/.codex/sessions/2026/01/05/fresh.jsonl"
assert_neither "R2 codex sessions non-jsonl" "$HOME/.codex/sessions/2026/01/05/notes.txt"
assert_neither "R2 codex sessions non-numeric dir" "$HOME/.codex/sessions/abcd/01/05/bad.jsonl"
assert_neither "R2 codex sessions wrong depth shallow" "$HOME/.codex/sessions/2026/01/shallow.jsonl"
assert_neither "R2 codex sessions wrong depth deep" "$HOME/.codex/sessions/2026/01/05/deep/too_deep.jsonl"
assert_listed_and_allowed "R2 codex archived_sessions old.jsonl (8d)" "$HOME/.codex/archived_sessions/old_arch.jsonl"
assert_neither "R2 codex archived_sessions fresh.jsonl (6d)" "$HOME/.codex/archived_sessions/fresh_arch.jsonl"

# Assert Rule 3
assert_listed_and_allowed "R3 copilot old UUID dir" "$HOME/.copilot/session-state/$UUID1"
assert_neither "R3 copilot UUID dir with fresh nested file" "$HOME/.copilot/session-state/$UUID2"
assert_neither "R3 copilot non-UUID dir" "$HOME/.copilot/session-state/not-a-uuid"
assert_neither "R3 copilot .session-operation-locks" "$HOME/.copilot/session-state/.session-operation-locks"
assert_neither "R3 copilot session-store.db" "$HOME/.copilot/session-state/session-store.db"

# Assert Rule 4
for ag in antigravity antigravity-cli antigravity-ide; do
  assert_listed_and_allowed "R4 $ag old .db (8d)" "$HOME/.gemini/$ag/conversations/$UUID1.db"
  assert_listed_and_allowed "R4 $ag old .db-wal (8d)" "$HOME/.gemini/$ag/conversations/$UUID1.db-wal"
  assert_listed_and_allowed "R4 $ag old .db-shm (8d)" "$HOME/.gemini/$ag/conversations/$UUID1.db-shm"
  assert_listed_and_allowed "R4 $ag old .pb (8d)" "$HOME/.gemini/$ag/conversations/$UUID2.pb"
  assert_neither "R4 $ag old .db with fresh -wal" "$HOME/.gemini/$ag/conversations/$UUID3.db"
  assert_neither "R4 $ag fresh -wal beside old .db" "$HOME/.gemini/$ag/conversations/$UUID3.db-wal"
  assert_neither "R4 $ag -shm of db with fresh -wal" "$HOME/.gemini/$ag/conversations/$UUID3.db-shm"
  assert_neither "R4 $ag fresh .pb (6d)" "$HOME/.gemini/$ag/conversations/$UUID4.pb"
  assert_neither "R4 $ag non-UUID .db" "$HOME/.gemini/$ag/conversations/not-a-uuid.db"
  assert_neither "R4 $ag conversation_summaries.db" "$HOME/.gemini/$ag/conversations/conversation_summaries.db"
done
assert_neither "R4 excludes .gemini/tmp" "$HOME/.gemini/tmp/file.tmp"
assert_neither "R4 excludes .gemini/brain" "$HOME/.gemini/brain/note.md"
assert_neither "R4 excludes .gemini/config" "$HOME/.gemini/config/cfg.json"
assert_neither "R4 excludes .gemini/antigravity-backup" "$HOME/.gemini/antigravity-backup/conversations/$UUID1.db"
assert_neither "R4 excludes orphan .db-wal" "$HOME/.gemini/antigravity/conversations/$UUID4.db-wal"

# Assert Rule 5
assert_listed_and_allowed "R5 claude projects old.jsonl (8d)" "$HOME/.claude/projects/proj1/old.jsonl"
assert_neither "R5 claude projects fresh.jsonl (6d)" "$HOME/.claude/projects/proj1/fresh.jsonl"
assert_listed_and_allowed "R5 claude old uuid dir with old jsonl" "$HOME/.claude/projects/proj1/$UUID1"
assert_listed_and_allowed "R5 claude old uuid dir with absent jsonl" "$HOME/.claude/projects/proj1/$UUID2"
assert_neither "R5 claude uuid dir kept when sibling jsonl fresh" "$HOME/.claude/projects/proj1/$UUID3"
assert_neither "R5 claude uuid dir kept when deep file fresh" "$HOME/.claude/projects/proj1/$UUID4"
assert_neither "R5 claude memory/ with old files kept" "$HOME/.claude/projects/proj1/memory"
assert_listed_and_allowed "R5 claude todos old.json (8d)" "$HOME/.claude/todos/old.json"
assert_neither "R5 claude todos fresh.json (6d)" "$HOME/.claude/todos/fresh.json"
assert_neither "R5 opencode.db" "$HOME/.opencode/opencode.db"

# Assert Rule 6
assert_neither "R6 logs dir NOT selected whole" "$HOME/.claude/logs"
assert_listed_and_allowed "R6 logs/old.log (8d)" "$HOME/.claude/logs/old.log"
assert_neither "R6 logs/fresh.log (6d)" "$HOME/.claude/logs/fresh.log"
assert_listed_and_allowed "R6 logs/old_sub (all 8d)" "$HOME/.claude/logs/old_sub"
assert_neither "R6 logs/mixed_sub (has 6d file)" "$HOME/.claude/logs/mixed_sub"
assert_listed_and_allowed "R6 root old_root.log (8d)" "$HOME/.claude/old_root.log"
assert_neither "R6 root fresh_root.log (6d)" "$HOME/.claude/fresh_root.log"
assert_listed_and_allowed "R6 root old_root.log.1 (8d)" "$HOME/.claude/old_root.log.1"
assert_neither "R6 root fresh_root.log.1 (6d)" "$HOME/.claude/fresh_root.log.1"
assert_listed_and_allowed "R6 claude cache dir (0d)" "$HOME/.claude/cache"
assert_neither "R6 codex/tmp untouched" "$HOME/.codex/tmp"
assert_neither "R6 codex/.tmp untouched" "$HOME/.codex/.tmp"

# Main file before sidecar order check
LINE_MAIN=$(grep -n -F "$HOME/.codex/logs_1.sqlite" "$PATHS" | grep -v -- '-wal' | grep -v -- '-shm' | head -n 1 | cut -d: -f1)
LINE_WAL=$(grep -n -F "$HOME/.codex/logs_1.sqlite-wal" "$PATHS" | head -n 1 | cut -d: -f1)
if [ -n "$LINE_MAIN" ] && [ -n "$LINE_WAL" ] && [ "$LINE_MAIN" -lt "$LINE_WAL" ]; then
  pass "R1 main sqlite listed before -wal"
else
  fail "R1 main sqlite not before -wal (main=$LINE_MAIN wal=$LINE_WAL)"
fi

# Real clean in sandbox: verify protected DBs/dirs survive
group_ai_clean >/dev/null 2>&1
for keep in \
  "$HOME/.codex/state_5.sqlite" \
  "$HOME/.opencode/opencode.db" \
  "$HOME/.copilot/session-state/session-store.db" \
  "$HOME/.gemini/antigravity/conversations/conversation_summaries.db" \
  "$HOME/.gemini/antigravity-backup/conversations/$UUID1.db" \
  "$HOME/.codex/.tmp/keep" \
  "$HOME/.codex/tmp/keep" \
  "$HOME/.gemini/antigravity/conversations/$UUID3.db" \
  "$HOME/.gemini/antigravity/conversations/$UUID3.db-wal" \
  "$HOME/.copilot/session-state/$UUID2/nested/fresh.jsonl"; do
  if [ -e "$keep" ]; then
    pass "real clean preserves $(basename "$keep")"
  else
    fail "real clean DELETED protected path: $keep"
  fi
done
if [ ! -e "$HOME/.codex/logs_1.sqlite" ] && [ ! -e "$HOME/.codex/logs_1.sqlite-wal" ] && [ ! -e "$HOME/.codex/logs_1.sqlite-shm" ]; then
  pass "real clean deleted codex logs_1.sqlite and sidecars"
else
  fail "real clean left codex logs_1.sqlite or sidecars behind"
fi

# =========================================================================
# 2. Main delete failure keeps sidecars
# =========================================================================
new_env "main_fail"
mk_file_age "$HOME/.codex/logs_7.sqlite" 0
mk_file_age "$HOME/.codex/logs_7.sqlite-wal" 0
mk_file_age "$HOME/.codex/logs_7.sqlite-shm" 0
mk_file_age "$HOME/.gemini/antigravity/conversations/$UUID1.db" 10
mk_file_age "$HOME/.gemini/antigravity/conversations/$UUID1.db-wal" 10
mk_file_age "$HOME/.gemini/antigravity/conversations/$UUID1.db-shm" 10
group_ai_scan

_orig_safe_delete=$(declare -f safe_delete | sed '1s/^safe_delete /_real_safe_delete /')
eval "$_orig_safe_delete"
safe_delete() {
  case "${1:-}" in
    */logs_7.sqlite|*/"$UUID1.db") return 1 ;;
  esac
  _real_safe_delete "$@"
}
group_ai_clean >/dev/null 2>&1
eval "$(declare -f _real_safe_delete | sed '1s/^_real_safe_delete /safe_delete /')"
unset -f _real_safe_delete

if [ -f "$HOME/.codex/logs_7.sqlite" ] && [ -f "$HOME/.codex/logs_7.sqlite-wal" ] && [ -f "$HOME/.codex/logs_7.sqlite-shm" ]; then
  pass "codex main delete failure keeps -wal and -shm"
else
  fail "codex main delete failure removed sidecar"
fi
if [ -f "$HOME/.gemini/antigravity/conversations/$UUID1.db" ] && [ -f "$HOME/.gemini/antigravity/conversations/$UUID1.db-wal" ] && [ -f "$HOME/.gemini/antigravity/conversations/$UUID1.db-shm" ]; then
  pass "antigravity main delete failure keeps -wal and -shm"
else
  fail "antigravity main delete failure removed sidecar"
fi

# =========================================================================
# 3. Symlinked conversations dir must NOT be selected
# =========================================================================
new_env "symlink"
EXT_CONV="$SANDBOX/ext_conv"
mk_file_age "$EXT_CONV/$UUID1.db" 40
mkdir -p "$HOME/.gemini/antigravity"
ln -s "$EXT_CONV" "$HOME/.gemini/antigravity/conversations"
group_ai_scan
assert_neither "symlinked conversations dir excluded" "$HOME/.gemini/antigravity/conversations/$UUID1.db"

# =========================================================================
# 4. Running agents: scan skip, pgrep missing, Darwin -a vs Linux, node CLI
# =========================================================================
PGREP_LOG="$SANDBOX/pgrep.log"

# Darwin uses -a, Linux does not
new_env "pgrep_flags"
mk_file_age "$HOME/.codex/logs_1.sqlite" 0
: > "$PGREP_LOG"
STUB_LOG="$SANDBOX/bin_log"
make_pgrep_stub "$STUB_LOG" "printf '%s\n' \"\$*\" >> \"$PGREP_LOG\"; exit 1"
PATH="$STUB_LOG:$ORIG_PATH"
export PATH

TEST_OS="Darwin"
: > "$PGREP_LOG"
group_ai_scan
if grep -q -- '-a' "$PGREP_LOG"; then
  pass "Darwin calls pgrep with -a"
else
  fail "Darwin did not call pgrep with -a (log: $(cat "$PGREP_LOG"))"
fi

TEST_OS="Linux"
: > "$PGREP_LOG"
common_init >/dev/null 2>&1
group_ai_scan
if ! grep -q -- '-a' "$PGREP_LOG"; then
  pass "Linux calls pgrep without -a"
else
  fail "Linux wrongly called pgrep with -a (log: $(cat "$PGREP_LOG"))"
fi

# pgrep missing -> fail-closed (all agents treated as running)
new_env "pgrep_missing"
mk_file_age "$HOME/.codex/logs_1.sqlite" 0
NO_PGREP_BIN="$SANDBOX/no_pgrep_bin"
mkdir -p "$NO_PGREP_BIN"
# Tạo stub pgrep mô phỏng không tồn tại? Thay vào đó symlink mọi tool cần thiết trừ pgrep.
for _dir in /bin /usr/bin; do
  [ -d "$_dir" ] || continue
  for _tool in "$_dir"/*; do
    [ -e "$_tool" ] || continue
    _name=$(basename "$_tool")
    [ "$_name" = "pgrep" ] && continue
    [ -e "$NO_PGREP_BIN/$_name" ] || ln -s "$_tool" "$NO_PGREP_BIN/$_name" 2>/dev/null || true
  done
done
PATH="$NO_PGREP_BIN"
hash -r
export PATH
group_ai_scan
PATH="$STUB_NO_PROC:$ORIG_PATH"
hash -r
export PATH
assert_not_in "pgrep missing skips codex data" "$HOME/.codex/logs_1.sqlite"
if group_ai_skipped_agents | grep -Fq "Codex [ĐANG CHẠY - sẽ bỏ qua]"; then
  pass "pgrep missing records skipped agent line"
else
  fail "pgrep missing did not record skipped agent line"
fi

# Agent running at scan (agy blocks all Antigravity variants; checked once per scan)
new_env "agent_running"
mk_file_age "$HOME/.gemini/antigravity/conversations/$UUID1.db" 10
mk_file_age "$HOME/.gemini/antigravity-cli/conversations/$UUID1.db" 10
mk_file_age "$HOME/.gemini/antigravity-ide/conversations/$UUID1.db" 10
mk_file_age "$HOME/.codex/logs_1.sqlite" 0
AGY_COUNT_FILE="$SANDBOX/agy_checks"
: > "$AGY_COUNT_FILE"
STUB_AGY="$SANDBOX/bin_agy"
make_pgrep_stub "$STUB_AGY" "case \"\$*\" in *agy*) printf '1\n' >> \"$AGY_COUNT_FILE\"; exit 0 ;; *) exit 1 ;; esac"
PATH="$STUB_AGY:$ORIG_PATH"
export PATH
group_ai_scan
assert_not_in "agy running skips antigravity" "$HOME/.gemini/antigravity/conversations/$UUID1.db"
assert_not_in "agy running skips antigravity-cli" "$HOME/.gemini/antigravity-cli/conversations/$UUID1.db"
assert_not_in "agy running skips antigravity-ide" "$HOME/.gemini/antigravity-ide/conversations/$UUID1.db"
assert_in "agy running still allows codex" "$HOME/.codex/logs_1.sqlite"
AGY_CHECKS=$(wc -l < "$AGY_COUNT_FILE" | tr -d ' ')
if [ "$AGY_CHECKS" = "1" ]; then
  pass "antigravity state checked once per scan"
else
  fail "antigravity state checked $AGY_CHECKS times (expected 1)"
fi

# Agent starting between scan and delete -> [BỎ QUA - ĐANG CHẠY]
new_env "start_between"
mk_file_age "$HOME/.codex/logs_1.sqlite" 0
group_ai_scan
assert_in "codex listed before agent starts" "$HOME/.codex/logs_1.sqlite"
STUB_CODEX="$SANDBOX/bin_codex"
make_pgrep_stub "$STUB_CODEX" 'case "$*" in *codex*) exit 0 ;; *) exit 1 ;; esac'
PATH="$STUB_CODEX:$ORIG_PATH"
export PATH
CLEAN_OUT=$(group_ai_clean 2>&1)
if contains "$CLEAN_OUT" "[BỎ QUA - ĐANG CHẠY]" && [ -f "$HOME/.codex/logs_1.sqlite" ]; then
  pass "agent started between scan and delete prints [BỎ QUA - ĐANG CHẠY] and keeps file"
else
  fail "agent started between scan and delete mishandled (out: $CLEAN_OUT)"
fi

# Node CLI pattern match vs unrelated command line (table test for all agents)
PATH="$STUB_NO_PROC:$ORIG_PATH"
export PATH
if declare -f _gai_agent_pattern >/dev/null 2>&1; then
  check_pat() {
    local ag="$1" want="$2" cmdline="$3" pat
    pat=$(_gai_agent_pattern "$ag")
    if printf '%s\n' "$cmdline" | grep -Eq "$pat"; then
      if [ "$want" = "match" ]; then
        pass "pattern $ag matches: $cmdline"
      else
        fail "pattern $ag FALSE match: $cmdline"
      fi
    else
      if [ "$want" = "miss" ]; then
        pass "pattern $ag ignores: $cmdline"
      else
        fail "pattern $ag MISSED: $cmdline"
      fi
    fi
  }
  check_pat codex match 'codex exec --help'
  check_pat codex match '/opt/homebrew/bin/codex'
  check_pat codex match 'node /opt/homebrew/lib/node_modules/@openai/codex/bin/codex.js'
  check_pat codex match '/Applications/Codex.app/Contents/MacOS/Codex'
  check_pat codex miss 'vim /Users/x/work/codex'
  check_pat codex miss 'vim /Users/u/.codex/config.toml'
  check_pat codex miss 'grep codex README.md'

  check_pat claude match 'claude --resume'
  check_pat claude match 'node /usr/lib/node_modules/@anthropic-ai/claude-code/cli.js'
  check_pat claude match '/Applications/Claude.app/Contents/MacOS/Claude'
  check_pat claude miss 'tail -f /Users/x/projects/claude notes'
  check_pat claude miss 'vim /Users/u/.claude/settings.json'

  check_pat opencode match '/usr/local/lib/node_modules/opencode-ai/bin/opencode.exe serve'
  check_pat opencode match '/Users/x/bin/.opencode'
  check_pat opencode match '/Applications/OpenCode.app/Contents/MacOS/OpenCode'
  check_pat opencode match 'node /usr/local/lib/node_modules/opencode-ai/bin/opencode.js'
  check_pat opencode miss 'vim /Users/x/work/opencode'

  check_pat copilot match 'copilot'
  check_pat copilot match 'node /usr/lib/node_modules/@github/copilot/index.js'
  check_pat copilot miss 'grep copilot notes.txt'

  check_pat hermes match 'hermes-agent'
  check_pat hermes match 'python3 /opt/hermes/hermes.py'
  check_pat hermes miss 'cat /Users/x/docs/hermes'

  check_pat antigravity match 'agy'
  check_pat antigravity match '/usr/local/bin/antigravity-cli'
  check_pat antigravity match '/Applications/Antigravity.app/Contents/MacOS/Antigravity'
  check_pat antigravity match '/Applications/Antigravity IDE.app/Contents/MacOS/Electron'
  check_pat antigravity miss 'vim /Users/x/work/antigravity'
else
  fail "_gai_agent_pattern not defined"
fi

# pgrep -x called for exact process name
new_env "pgrep_exact"
mk_file_age "$HOME/.codex/logs_1.sqlite" 0
: > "$PGREP_LOG"
PATH="$STUB_LOG:$ORIG_PATH"
export PATH
TEST_OS="Linux"
group_ai_scan
if grep -q -- '-x' "$PGREP_LOG"; then
  pass "pgrep -x called for exact process name"
else
  fail "pgrep -x NOT called (log: $(cat "$PGREP_LOG"))"
fi
PATH="$STUB_NO_PROC:$ORIG_PATH"
export PATH

# Menu 6 regression: group_ai_zero_roots must include log/logs/debug
new_env "zero_roots_logs"
mkdir -p "$HOME/.claude/logs" "$HOME/.claude/log" "$HOME/.claude/debug" "$HOME/.claude/cache"
ZERO_ROOTS_OUT=$(group_ai_zero_roots)
for zr in "$HOME/.claude/logs" "$HOME/.claude/log" "$HOME/.claude/debug" "$HOME/.claude/cache"; do
  if printf '%s\n' "$ZERO_ROOTS_OUT" | grep -Fxq "$zr"; then
    pass "group_ai_zero_roots includes $zr"
  else
    fail "group_ai_zero_roots missing $zr"
  fi
done

# =========================================================================
# 5. End-to-end: --ai-days, invalid args, env preset ignored, menu 1/3/5, note
# =========================================================================
APP="$SANDBOX/e2e app"
make_app_copy "$APP"
E2E_HOME="$SANDBOX/e2e home"
E2E_TMP="$SANDBOX/e2e tmp"
mkdir -p "$E2E_HOME" "$E2E_TMP"

# Invalid --ai-days forms must exit 2 with error + usage on stderr, no menu, no scan
for bad_args in \
  "--ai-days 0" \
  "--ai-days=-1" \
  "--ai-days=" \
  "--ai-days" \
  "--ai-days abc" \
  "--ai-days 3651" \
  "--ai-days 7 --ai-days 10"; do
  ERR_F="$SANDBOX/bad_err"
  # shellcheck disable=SC2086
  OUT=$(HOME="$E2E_HOME" TMPDIR="$E2E_TMP" PATH="$STUB_NO_PROC:$ORIG_PATH" "$APP/cleanup.sh" $bad_args </dev/null 2>"$ERR_F")
  RC=$?
  if [ "$RC" -eq 2 ] && [ -s "$ERR_F" ] && not_contains "$OUT" "MENU CHÍNH"; then
    pass "invalid flag '$bad_args' exits 2 with stderr and no menu"
  else
    fail "invalid flag '$bad_args' got rc=$RC out='$OUT' err='$(cat "$ERR_F")'"
  fi
done

# Leading zero 08 must work (not octal error)
OUT_08=$(printf '12\n' | HOME="$E2E_HOME" TMPDIR="$E2E_TMP" PATH="$STUB_NO_PROC:$ORIG_PATH" "$APP/cleanup.sh" --ai-days 08 2>&1)
RC_08=$?
if [ "$RC_08" -eq 0 ] && contains "$OUT_08" "8 ngày"; then
  pass "--ai-days 08 accepted as 8 days"
else
  fail "--ai-days 08 failed (rc=$RC_08)"
fi

# Env preset ignored
OUT_ENV=$(printf '12\n' | HOME="$E2E_HOME" TMPDIR="$E2E_TMP" PATH="$STUB_NO_PROC:$ORIG_PATH" AI_DAYS=999 CLEANUP_AI_DAYS=999 _GAI_DAYS=999 "$APP/cleanup.sh" 2>&1)
if contains "$OUT_ENV" "7 ngày" && not_contains "$OUT_ENV" "999 ngày"; then
  pass "environment preset for ai-days is ignored (stays 7)"
else
  fail "environment preset leaked into menu text"
fi

# Menu 1 deletes nothing, shows note with N=7 when chats exist
rm -rf -- "$E2E_HOME/.codex" "$APP/tmp"
mk_file_age "$E2E_HOME/.codex/sessions/2026/01/05/chat31.jsonl" 31
mk_file_age "$E2E_HOME/.codex/sessions/2026/01/05/chat29.jsonl" 29
mk_file_age "$E2E_HOME/.codex/sessions/2026/01/05/chat8.jsonl" 8
mk_file_age "$E2E_HOME/.codex/sessions/2026/01/05/chat6.jsonl" 6
OUT_M1=$(printf '1\n\n12\n' | HOME="$E2E_HOME" TMPDIR="$E2E_TMP" PATH="$STUB_NO_PROC:$ORIG_PATH" "$APP/cleanup.sh" 2>&1)
if contains "$OUT_M1" "  Lưu ý: gồm đoạn chat AI cũ hơn 7 ngày, xóa là không khôi phục được."; then
  pass "menu 1 shows 7-day chat note when chats selected"
else
  fail "menu 1 missing 7-day chat note"
fi
if [ -f "$E2E_HOME/.codex/sessions/2026/01/05/chat31.jsonl" ] && [ -f "$E2E_HOME/.codex/sessions/2026/01/05/chat8.jsonl" ]; then
  pass "menu 1 deletes nothing"
else
  fail "menu 1 deleted files!"
fi
RUN_M1=$(find "$APP/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
if [ -n "$RUN_M1" ] && grep -Fq "chat8.jsonl" "$RUN_M1/2-ung-dung-ai.txt" && ! grep -Fq "chat6.jsonl" "$RUN_M1/2-ung-dung-ai.txt"; then
  pass "menu 1 report file has 8d chat and excludes 6d chat"
else
  fail "menu 1 report file content mismatch"
fi

# --ai-days 30 and --ai-days=30 (29 vs 31)
rm -rf -- "$APP/tmp"
OUT_30=$(printf '1\n\n12\n' | HOME="$E2E_HOME" TMPDIR="$E2E_TMP" PATH="$STUB_NO_PROC:$ORIG_PATH" "$APP/cleanup.sh" --ai-days 30 2>&1)
RUN_30=$(find "$APP/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
if contains "$OUT_30" "  Lưu ý: gồm đoạn chat AI cũ hơn 30 ngày, xóa là không khôi phục được." \
  && [ -n "$RUN_30" ] \
  && grep -Fq "chat31.jsonl" "$RUN_30/2-ung-dung-ai.txt" \
  && ! grep -Fq "chat29.jsonl" "$RUN_30/2-ung-dung-ai.txt"; then
  pass "--ai-days 30 selects 31d, skips 29d, note shows 30"
else
  fail "--ai-days 30 failed"
fi

rm -rf -- "$APP/tmp"
OUT_30EQ=$(printf '5\ny\n\n12\n' | HOME="$E2E_HOME" TMPDIR="$E2E_TMP" PATH="$STUB_NO_PROC:$ORIG_PATH" "$APP/cleanup.sh" --ai-days=30 2>&1)
if contains "$OUT_30EQ" "  Lưu ý: gồm đoạn chat AI cũ hơn 30 ngày, xóa là không khôi phục được." \
  && [ ! -e "$E2E_HOME/.codex/sessions/2026/01/05/chat31.jsonl" ] \
  && [ -f "$E2E_HOME/.codex/sessions/2026/01/05/chat29.jsonl" ]; then
  pass "--ai-days=30 menu 5 y deletes 31d and keeps 29d"
else
  fail "--ai-days=30 menu 5 y failed"
fi

# --ai-days 1
rm -rf -- "$E2E_HOME/.codex" "$APP/tmp"
mk_file_age "$E2E_HOME/.codex/sessions/2026/01/05/chat2.jsonl" 2
mk_file_age "$E2E_HOME/.codex/sessions/2026/01/05/chat0.jsonl" 0
OUT_1=$(printf '5\nn\n\n12\n' | HOME="$E2E_HOME" TMPDIR="$E2E_TMP" PATH="$STUB_NO_PROC:$ORIG_PATH" "$APP/cleanup.sh" --ai-days 1 2>&1)
RUN_1=$(find "$APP/tmp" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | head -n 1)
if contains "$OUT_1" "  Lưu ý: gồm đoạn chat AI cũ hơn 1 ngày, xóa là không khôi phục được." \
  && [ -n "$RUN_1" ] \
  && grep -Fq "chat2.jsonl" "$RUN_1/2-ung-dung-ai.txt" \
  && ! grep -Fq "chat0.jsonl" "$RUN_1/2-ung-dung-ai.txt" \
  && [ -f "$E2E_HOME/.codex/sessions/2026/01/05/chat2.jsonl" ]; then
  pass "--ai-days 1 menu 5 N selects 2d, skips 0d, deletes nothing"
else
  fail "--ai-days 1 menu 5 N failed"
fi

# Menu 3 Enter deletes nothing, y deletes
rm -rf -- "$APP/tmp"
printf '3\n\n\n12\n' | HOME="$E2E_HOME" TMPDIR="$E2E_TMP" PATH="$STUB_NO_PROC:$ORIG_PATH" "$APP/cleanup.sh" --ai-days 1 >/dev/null 2>&1
if [ -f "$E2E_HOME/.codex/sessions/2026/01/05/chat2.jsonl" ]; then
  pass "menu 3 Enter deletes nothing"
else
  fail "menu 3 Enter deleted files!"
fi
printf '3\ny\n\n12\n' | HOME="$E2E_HOME" TMPDIR="$E2E_TMP" PATH="$STUB_NO_PROC:$ORIG_PATH" "$APP/cleanup.sh" --ai-days 1 >/dev/null 2>&1
if [ ! -e "$E2E_HOME/.codex/sessions/2026/01/05/chat2.jsonl" ] && [ -f "$E2E_HOME/.codex/sessions/2026/01/05/chat0.jsonl" ]; then
  pass "menu 3 y deletes 2d and keeps 0d"
else
  fail "menu 3 y did not behave as expected"
fi

# Note absent when NO chats selected (only cache dir)
rm -rf -- "$E2E_HOME/.codex" "$E2E_HOME/.claude" "$APP/tmp"
mk_file_age "$E2E_HOME/.claude/cache/c1" 0
OUT_NOCHAT=$(printf '5\nn\n\n12\n' | HOME="$E2E_HOME" TMPDIR="$E2E_TMP" PATH="$STUB_NO_PROC:$ORIG_PATH" "$APP/cleanup.sh" 2>&1)
if not_contains "$OUT_NOCHAT" "Lưu ý: gồm đoạn chat AI cũ hơn"; then
  pass "note absent when no chats selected"
else
  fail "note unexpectedly shown when no chats selected"
fi

# Antigravity sidecars full real clean via menu 5 + y (including 1-day-old -shm)
rm -rf -- "$E2E_HOME/.gemini" "$E2E_HOME/.claude" "$E2E_HOME/.codex" "$APP/tmp"
AG_CV="$E2E_HOME/.gemini/antigravity/conversations"
mk_file_age "$AG_CV/$UUID1.db" 8
mk_file_age "$AG_CV/$UUID1.db-wal" 8
mk_file_age "$AG_CV/$UUID1.db-shm" 1
OUT_AG_CLEAN=$(printf '5\ny\n\n12\n' | HOME="$E2E_HOME" TMPDIR="$E2E_TMP" PATH="$STUB_NO_PROC:$ORIG_PATH" "$APP/cleanup.sh" 2>&1)
if [ ! -e "$AG_CV/$UUID1.db" ] && [ ! -e "$AG_CV/$UUID1.db-wal" ] && [ ! -e "$AG_CV/$UUID1.db-shm" ] && contains "$OUT_AG_CLEAN" "bỏ qua 0"; then
  pass "antigravity menu 5 y deletes .db, -wal and 1d -shm with skip 0"
else
  fail "antigravity menu 5 y failed (db=$([ -e "$AG_CV/$UUID1.db" ] && echo left || echo gone) wal=$([ -e "$AG_CV/$UUID1.db-wal" ] && echo left || echo gone) shm=$([ -e "$AG_CV/$UUID1.db-shm" ] && echo left || echo gone) out=$(printf '%s' "$OUT_AG_CLEAN" | grep 'bỏ qua' | tail -n 1))"
fi

# Orphan Antigravity sidecar stays excluded on real clean
mk_file_age "$AG_CV/$UUID2.db-wal" 40
mk_file_age "$AG_CV/$UUID2.db-shm" 40
printf '5\ny\n\n12\n' | HOME="$E2E_HOME" TMPDIR="$E2E_TMP" PATH="$STUB_NO_PROC:$ORIG_PATH" "$APP/cleanup.sh" >/dev/null 2>&1
if [ -f "$AG_CV/$UUID2.db-wal" ] && [ -f "$AG_CV/$UUID2.db-shm" ]; then
  pass "orphan antigravity sidecars kept on real clean"
else
  fail "orphan antigravity sidecars deleted!"
fi

printf '\nSummary: %d passed, %d failed, %d skipped\n' "$PASS_COUNT" "$FAIL_COUNT" "$SKIP_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
