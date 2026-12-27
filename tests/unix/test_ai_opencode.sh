#!/bin/bash
# Kiểm thử dọn đoạn chat OpenCode cũ trong opencode.db (nhóm 3).

set -u

REPO_DIR=$(CDPATH= cd -P "$(dirname "$0")/../.." && pwd -P)
SANDBOX=$(mktemp -d "${TMPDIR:-/tmp}/cleanup-oc-test.XXXXXX") || exit 1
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

file_sha() {
  local f="$1"
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$f" | awk '{print $1}'
  else
    sha256sum "$f" | awk '{print $1}'
  fi
}

file_size() {
  local f="$1"
  if stat -f %z "$f" >/dev/null 2>&1; then
    stat -f %z "$f"
  else
    stat -c %s "$f"
  fi
}

now_ms() {
  printf '%s000\n' "$(date +%s)"
}

days_ago_ms() {
  local d="$1"
  local s
  s=$(date +%s)
  printf '%s000\n' "$(( s - d * 86400 ))"
}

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

# Tạo stub opencode thao tác trực tiếp trên OPENCODE_TEST_DB
make_opencode_stub() {
  local bindir="$1"
  local mode="${2:-ok}"
  local logf="${3:-$SANDBOX/oc.log}"
  mkdir -p "$bindir"
  cat > "$bindir/opencode" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> "$logf"
if [ "\$1" != "--standalone" ]; then
  echo "ERROR: called without --standalone!" >&2
  exit 99
fi
shift
if [ "\$1" = "session" ] && [ "\$2" = "delete" ] && [ "\$3" = "--help" ]; then
  if [ "$mode" = "no_standalone_help" ]; then
    echo "Usage: opencode session delete <id>"
    exit 0
  fi
  echo "Usage: opencode --standalone session delete <id>"
  exit 0
fi
if [ "\$1" = "session" ] && [ "\$2" = "delete" ] && [ -n "\$3" ]; then
  id="\$3"
  if [ "$mode" = "fail_id" ] && [ "\$id" = "\${OPENCODE_FAIL_ID:-}" ]; then
    echo "simulated failure for \$id" >&2
    exit 1
  fi
  if [ "$mode" = "hang_id" ] && [ "\$id" = "\${OPENCODE_HANG_ID:-}" ]; then
    sleep 30
    exit 0
  fi
  case "\$id" in
    ses_*) ;;
    *) echo "bad id" >&2; exit 2 ;;
  esac
  sqlite3 "\$OPENCODE_TEST_DB" "PRAGMA busy_timeout=5000; PRAGMA foreign_keys=ON; DELETE FROM session_v2 WHERE id='\$id' OR parent_id='\$id';"
  exit \$?
fi
echo "unexpected args: \$*" >&2
exit 2
EOF
  chmod +x "$bindir/opencode"
}

# Tạo DB fixture với đầy đủ bảng session_v2, session, bảng con và bảng nhạy cảm
create_fixture_db() {
  local db="$1"
  local pad_len="${2:-50000}"
  mkdir -p "$(dirname "$db")"
  rm -f -- "$db" "${db}-wal" "${db}-shm"
  local old10 old40 recent2
  old10=$(days_ago_ms 10)
  old40=$(days_ago_ms 40)
  recent2=$(days_ago_ms 2)

  sqlite3 "$db" <<SQL
PRAGMA journal_mode=WAL;
PRAGMA auto_vacuum=0;
PRAGMA foreign_keys=ON;

CREATE TABLE credentials (id TEXT PRIMARY KEY, secret TEXT);
INSERT INTO credentials VALUES ('cred_1', 'do-not-touch-secret');
CREATE TABLE accounts (id TEXT PRIMARY KEY, email TEXT);
INSERT INTO accounts VALUES ('acc_1', 'user@example.com');
CREATE TABLE projects (id TEXT PRIMARY KEY, path TEXT);
INSERT INTO projects VALUES ('proj_1', '/work/myproj');

CREATE TABLE session_v2 (
  id TEXT PRIMARY KEY,
  parent_id TEXT,
  time_updated INTEGER
);
CREATE TABLE session_message (
  id TEXT PRIMARY KEY,
  session_id TEXT NOT NULL,
  data TEXT,
  FOREIGN KEY (session_id) REFERENCES session_v2(id) ON DELETE CASCADE
);
CREATE TABLE session_part (
  message_id TEXT NOT NULL,
  session_id TEXT NOT NULL,
  data TEXT,
  FOREIGN KEY (session_id) REFERENCES session_v2(id) ON DELETE CASCADE
);

CREATE TABLE session (
  id TEXT PRIMARY KEY,
  parent_id TEXT,
  time_updated INTEGER
);
CREATE TABLE message (
  id TEXT PRIMARY KEY,
  session_id TEXT NOT NULL,
  data TEXT,
  FOREIGN KEY (session_id) REFERENCES session(id) ON DELETE CASCADE
);
CREATE TABLE part (
  id TEXT PRIMARY KEY,
  message_id TEXT NOT NULL,
  session_id TEXT NOT NULL,
  data TEXT,
  FOREIGN KEY (session_id) REFERENCES session(id) ON DELETE CASCADE
);
CREATE TABLE todo (
  session_id TEXT NOT NULL,
  content TEXT,
  FOREIGN KEY (session_id) REFERENCES session(id) ON DELETE CASCADE
);

-- old root (10d) with old child (10d): should be deleted (with --ai-days 7)
INSERT INTO session_v2 VALUES ('ses_oldroot1', NULL, $old10);
INSERT INTO session_v2 VALUES ('ses_oldchild1', 'ses_oldroot1', $old10);
INSERT INTO session_message VALUES ('m_o1', 'ses_oldroot1', printf('%0${pad_len}d', 0));
INSERT INTO session_part VALUES ('m_o1', 'ses_oldroot1', printf('%0${pad_len}d', 0));
INSERT INTO session_message VALUES ('m_oc1', 'ses_oldchild1', printf('%0${pad_len}d', 0));

-- old root (40d) in both session_v2 and legacy session: both deleted
INSERT INTO session_v2 VALUES ('ses_oldboth1', NULL, $old40);
INSERT INTO session_message VALUES ('m_ob1', 'ses_oldboth1', printf('%0${pad_len}d', 0));
INSERT INTO session VALUES ('ses_oldboth1', NULL, $old40);
INSERT INTO message VALUES ('lm_ob1', 'ses_oldboth1', printf('%0${pad_len}d', 0));
INSERT INTO part VALUES ('lp_ob1', 'lm_ob1', 'ses_oldboth1', printf('%0${pad_len}d', 0));
INSERT INTO todo VALUES ('ses_oldboth1', 'old todo');

-- old root (40d) with recent child (2d): ENTIRE TREE KEPT
INSERT INTO session_v2 VALUES ('ses_mixroot1', NULL, $old40);
INSERT INTO session_v2 VALUES ('ses_mixchild1', 'ses_mixroot1', $recent2);
INSERT INTO session_message VALUES ('m_mr1', 'ses_mixroot1', 'keep-parent');
INSERT INTO session_message VALUES ('m_mc1', 'ses_mixchild1', 'keep-child');

-- recent root (2d): KEPT
INSERT INTO session_v2 VALUES ('ses_recent1', NULL, $recent2);
INSERT INTO session_message VALUES ('m_r1', 'ses_recent1', 'keep-recent');

-- legacy-only old row (10d): deleted + cascaded
INSERT INTO session VALUES ('ses_legonly1', NULL, $old10);
INSERT INTO message VALUES ('lm_lo1', 'ses_legonly1', printf('%0${pad_len}d', 0));
INSERT INTO part VALUES ('lp_lo1', 'lm_lo1', 'ses_legonly1', printf('%0${pad_len}d', 0));
INSERT INTO todo VALUES ('ses_legonly1', 'legacy todo');

-- legacy row (40d) belonging to a KEPT session_v2 chat (ses_recent1): KEPT
INSERT INTO session VALUES ('ses_recent1', NULL, $old40);
INSERT INTO message VALUES ('lm_keep1', 'ses_recent1', 'keep-legacy-of-kept-v2');

-- malicious / invalid ids: NEVER passed to opencode or SQL
INSERT INTO session_v2 VALUES ('ses_bad''; DROP TABLE credentials; --', NULL, $old40);
INSERT INTO session_v2 VALUES ('not_ses_prefix', NULL, $old40);
INSERT INTO session VALUES ('ses_legbad''; DROP TABLE accounts; --', NULL, $old40);
SQL
  sqlite3 "$db" "PRAGMA wal_checkpoint(TRUNCATE);" >/dev/null 2>&1
}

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

if ! command -v sqlite3 >/dev/null 2>&1; then
  printf 'SKIP: sqlite3 not available\n'
  exit 0
fi

# Helpers to source libs in isolated home
load_libs() {
  local home="$1"
  local bindir="$2"
  export HOME="$home"
  export XDG_DATA_HOME=""
  export XDG_CACHE_HOME=""
  export PATH="$bindir:$ORIG_PATH"
  export CLEANUP_OS="$TEST_OS"
  export CLEANUP_ELEVATED=0
  SCRIPT_DIR="$REPO_DIR"
  . "$REPO_DIR/sh/lib/common.sh"
  . "$REPO_DIR/sh/lib/disk_info.sh"
  . "$REPO_DIR/sh/lib/group_ai.sh"
  . "$REPO_DIR/sh/lib/report.sh"
  common_init
}

# =========================================================================
# Test 1: Menu 1 preview leaves DB untouched and never invokes opencode
# =========================================================================
T1="$SANDBOX/t1"
APP1="$SANDBOX/app1"
BIN1="$SANDBOX/bin1"
LOG1="$SANDBOX/oc1.log"
DB1="$T1/.local/share/opencode/opencode.db"
mkdir -p "$T1"
make_app_copy "$APP1"
make_pgrep_stub "$BIN1" "exit 1"
make_opencode_stub "$BIN1" "ok" "$LOG1"
create_fixture_db "$DB1"
SHA_BEFORE=$(file_sha "$DB1")

OUT1=$(HOME="$T1" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$BIN1:$ORIG_PATH" OPENCODE_TEST_DB="$DB1" \
  bash "$APP1/cleanup.sh" <<< $'1\n\n12\n' 2>&1)
SHA_AFTER=$(file_sha "$DB1")

if [ "$SHA_BEFORE" = "$SHA_AFTER" ]; then
  pass "T1 menu 1 leaves opencode.db checksum unchanged"
else
  fail "T1 menu 1 modified opencode.db"
fi
if [ ! -s "$LOG1" ]; then
  pass "T1 menu 1 never invokes opencode"
else
  fail "T1 menu 1 unexpectedly invoked opencode: $(cat "$LOG1")"
fi
if contains "$OUT1" "OpenCode: 3 đoạn chat cũ hơn 7 ngày, ước tính giải phóng"; then
  pass "T1 preview line reports 3 old chat trees with estimate"
else
  fail "T1 preview line missing or wrong count: $OUT1"
fi
if contains "$OUT1" "Lưu ý: các đoạn chat cũ hơn 7 ngày sẽ bị xóa vĩnh viễn."; then
  pass "T1 preview includes unrecoverable-chat note"
else
  fail "T1 preview missing unrecoverable-chat note"
fi
if contains "$OUT1" "Đoạn chat OpenCode cũ: ước tính thêm "; then
  pass "T1 menu 1 screen shows OpenCode estimate total note"
else
  fail "T1 menu 1 screen missing OpenCode estimate total note"
fi
TK1=$(find "$APP1/tmp" -name 'tong-ket.txt' -type f 2>/dev/null | sort | tail -n 1)
if [ -n "$TK1" ] && grep -q "Đoạn chat OpenCode cũ: ước tính thêm " "$TK1"; then
  pass "T1 menu 1 tong-ket.txt shows OpenCode estimate total note"
else
  fail "T1 menu 1 tong-ket.txt missing OpenCode estimate total note"
fi

# =========================================================================
# Test 2: Menu 5 with N/Enter leaves DB unchanged
# =========================================================================
OUT2=$(HOME="$T1" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$BIN1:$ORIG_PATH" OPENCODE_TEST_DB="$DB1" \
  bash "$APP1/cleanup.sh" <<< $'5\n\n\n12\n' 2>&1)
SHA_AFTER2=$(file_sha "$DB1")
if [ "$SHA_BEFORE" = "$SHA_AFTER2" ]; then
  pass "T2 menu 5 Enter/N leaves opencode.db unchanged"
else
  fail "T2 menu 5 Enter/N modified opencode.db"
fi
if contains "$OUT2" "Xóa vĩnh viễn các đoạn chat OpenCode cũ" || contains "$OUT2" "OpenCode"; then
  pass "T2 menu 5 prompts mentioning OpenCode even with 0 manifest items"
else
  fail "T2 menu 5 prompt missing OpenCode mention: $OUT2"
fi
if contains "$OUT2" "Đoạn chat OpenCode cũ: ước tính thêm "; then
  pass "T2 menu 5 screen shows OpenCode estimate total note with 0 manifest items"
else
  fail "T2 menu 5 screen missing OpenCode estimate total note"
fi
TK2=$(find "$APP1/tmp" -name 'tong-ket.txt' -type f 2>/dev/null | sort | tail -n 1)
if [ -n "$TK2" ] && grep -q "Đoạn chat OpenCode cũ: ước tính thêm " "$TK2"; then
  pass "T2 menu 5 tong-ket.txt shows OpenCode estimate total note with 0 manifest items"
else
  fail "T2 menu 5 tong-ket.txt missing OpenCode estimate total note"
fi

# =========================================================================
# Test 3: --ai-days 30 selects only >= 30d old trees (ses_oldboth1 only)
# =========================================================================
OUT3=$(HOME="$T1" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$BIN1:$ORIG_PATH" OPENCODE_TEST_DB="$DB1" \
  bash "$APP1/cleanup.sh" --ai-days 30 <<< $'1\n\n12\n' 2>&1)
if contains "$OUT3" "OpenCode: 1 đoạn chat cũ hơn 30 ngày, ước tính giải phóng"; then
  pass "T3 --ai-days 30 selects exactly 1 old tree"
else
  fail "T3 --ai-days 30 wrong count: $OUT3"
fi

# =========================================================================
# Test 4: Menu 5 with 'y' cleans old trees, keeps recent/mixed/kept-legacy/creds, shrinks & integrity ok
# =========================================================================
SIZE_BEFORE=$(file_size "$DB1")
OUT4=$(HOME="$T1" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$BIN1:$ORIG_PATH" OPENCODE_TEST_DB="$DB1" \
  bash "$APP1/cleanup.sh" <<< $'5\ny\n\n12\n' 2>&1)
SIZE_AFTER=$(file_size "$DB1")
IC4=$(sqlite3 "$DB1" "PRAGMA integrity_check;")

if [ "$IC4" = "ok" ]; then
  pass "T4 integrity_check ok after clean"
else
  fail "T4 integrity_check failed: $IC4"
fi
if [ "$SIZE_AFTER" -lt "$SIZE_BEFORE" ]; then
  pass "T4 DB file shrank ($SIZE_BEFORE -> $SIZE_AFTER)"
else
  fail "T4 DB file did not shrink ($SIZE_BEFORE -> $SIZE_AFTER)"
fi
V2_IDS=$(sqlite3 "$DB1" "SELECT id FROM session_v2 ORDER BY id;")
if not_contains "$V2_IDS" "ses_oldroot1" && not_contains "$V2_IDS" "ses_oldchild1" && not_contains "$V2_IDS" "ses_oldboth1"; then
  pass "T4 old session_v2 trees deleted"
else
  fail "T4 old session_v2 rows remain: $V2_IDS"
fi
if contains "$V2_IDS" "ses_mixroot1" && contains "$V2_IDS" "ses_mixchild1" && contains "$V2_IDS" "ses_recent1"; then
  pass "T4 recent and mixed tree kept in session_v2"
else
  fail "T4 kept session_v2 rows missing: $V2_IDS"
fi
LEG_IDS=$(sqlite3 "$DB1" "SELECT id FROM session ORDER BY id;")
if not_contains "$LEG_IDS" "ses_legonly1" && not_contains "$LEG_IDS" "ses_oldboth1"; then
  pass "T4 old legacy rows deleted"
else
  fail "T4 old legacy rows remain: $LEG_IDS"
fi
if contains "$LEG_IDS" "ses_recent1"; then
  pass "T4 legacy row of kept session_v2 chat preserved"
else
  fail "T4 legacy row of kept session_v2 chat was deleted"
fi
LEG_TODO=$(sqlite3 "$DB1" "SELECT count(*) FROM todo WHERE session_id IN ('ses_legonly1','ses_oldboth1');")
if [ "$LEG_TODO" = "0" ]; then
  pass "T4 legacy child rows cascaded with foreign_keys=ON"
else
  fail "T4 legacy todo rows remained: $LEG_TODO"
fi
CRED=$(sqlite3 "$DB1" "SELECT secret FROM credentials WHERE id='cred_1';")
ACC=$(sqlite3 "$DB1" "SELECT email FROM accounts WHERE id='acc_1';")
PROJ=$(sqlite3 "$DB1" "SELECT path FROM projects WHERE id='proj_1';")
if [ "$CRED" = "do-not-touch-secret" ] && [ "$ACC" = "user@example.com" ] && [ "$PROJ" = "/work/myproj" ]; then
  pass "T4 credentials/accounts/projects unchanged"
else
  fail "T4 sensitive tables changed"
fi
if contains "$V2_IDS" "ses_bad" && contains "$V2_IDS" "not_ses_prefix" && contains "$LEG_IDS" "ses_legbad"; then
  pass "T4 malicious and invalid ids untouched"
else
  fail "T4 malicious/invalid ids unexpectedly modified"
fi
if [ -f "$LOG1" ] && (grep -q "ses_bad" "$LOG1" || grep -q "not_ses_prefix" "$LOG1"); then
  fail "T4 malicious/invalid id was passed to opencode"
else
  pass "T4 malicious/invalid ids never passed to opencode"
fi
if [ -s "$LOG1" ] && ! grep -qv "^--standalone " "$LOG1"; then
  pass "T4 every opencode invocation used --standalone"
else
  fail "T4 opencode invoked without --standalone or log missing"
fi

# =========================================================================
# Test 5: Failed official delete leaves chat's legacy row alone & continues
# =========================================================================
T5="$SANDBOX/t5"
BIN5="$SANDBOX/bin5"
LOG5="$SANDBOX/oc5.log"
DB5="$T5/.local/share/opencode/opencode.db"
make_pgrep_stub "$BIN5" "exit 1"
make_opencode_stub "$BIN5" "fail_id" "$LOG5"
create_fixture_db "$DB5"

OUT5=$(HOME="$T5" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$BIN5:$ORIG_PATH" \
  OPENCODE_TEST_DB="$DB5" OPENCODE_FAIL_ID="ses_oldboth1" \
  bash "$APP1/cleanup.sh" <<< $'5\ny\n\n12\n' 2>&1)
V2_5=$(sqlite3 "$DB5" "SELECT id FROM session_v2 ORDER BY id;")
LEG_5=$(sqlite3 "$DB5" "SELECT id FROM session ORDER BY id;")
if contains "$V2_5" "ses_oldboth1" && contains "$LEG_5" "ses_oldboth1"; then
  pass "T5 failed official delete leaves both session_v2 and legacy row intact"
else
  fail "T5 failed delete modified ses_oldboth1 (v2=$V2_5 leg=$LEG_5)"
fi
if not_contains "$V2_5" "ses_oldroot1" && not_contains "$LEG_5" "ses_legonly1"; then
  pass "T5 other chats still deleted after one failed official delete"
else
  fail "T5 did not continue deleting other chats"
fi

# =========================================================================
# Test 6: Menu 3 with 0 manifest items still prompts & cleans OpenCode
# =========================================================================
T6="$SANDBOX/t6"
BIN6="$SANDBOX/bin6"
LOG6="$SANDBOX/oc6.log"
DB6="$T6/.local/share/opencode/opencode.db"
make_pgrep_stub "$BIN6" "exit 1"
make_opencode_stub "$BIN6" "ok" "$LOG6"
create_fixture_db "$DB6"

OUT6=$(HOME="$T6" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$BIN6:$ORIG_PATH" \
  OPENCODE_TEST_DB="$DB6" \
  bash "$APP1/cleanup.sh" <<< $'3\ny\n\n12\n' 2>&1)
V2_6=$(sqlite3 "$DB6" "SELECT id FROM session_v2 ORDER BY id;")
if not_contains "$V2_6" "ses_oldroot1" && contains "$OUT6" "OpenCode"; then
  pass "T6 menu 3 prompts and cleans OpenCode when manifest has 0 items"
else
  fail "T6 menu 3 failed to clean OpenCode with 0 manifest items"
fi
if contains "$OUT6" "Đoạn chat OpenCode cũ: ước tính thêm "; then
  pass "T6 menu 3 screen shows OpenCode estimate total note with 0 manifest items"
else
  fail "T6 menu 3 screen missing OpenCode estimate total note"
fi
TK6=$(find "$APP1/tmp" -name 'tong-ket.txt' -type f 2>/dev/null | sort | tail -n 1)
if [ -n "$TK6" ] && grep -q "Đoạn chat OpenCode cũ: ước tính thêm " "$TK6"; then
  pass "T6 menu 3 tong-ket.txt shows OpenCode estimate total note with 0 manifest items"
else
  fail "T6 menu 3 tong-ket.txt missing OpenCode estimate total note"
fi

# =========================================================================
# Test 7: Compaction-only when nothing old but free pages >= 20 MB
# =========================================================================
T7="$SANDBOX/t7"
BIN7="$SANDBOX/bin7"
LOG7="$SANDBOX/oc7.log"
DB7="$T7/.local/share/opencode/opencode.db"
mkdir -p "$(dirname "$DB7")"
make_pgrep_stub "$BIN7" "exit 1"
make_opencode_stub "$BIN7" "ok" "$LOG7"
recent2=$(days_ago_ms 2)
sqlite3 "$DB7" <<SQL
PRAGMA journal_mode=WAL;
PRAGMA auto_vacuum=0;
CREATE TABLE session_v2 (id TEXT PRIMARY KEY, parent_id TEXT, time_updated INTEGER);
INSERT INTO session_v2 VALUES ('ses_recentonly1', NULL, $recent2);
CREATE TABLE bigpad (x BLOB);
INSERT INTO bigpad VALUES (zeroblob(24 * 1024 * 1024));
DELETE FROM bigpad;
DROP TABLE bigpad;
SQL
sqlite3 "$DB7" "PRAGMA wal_checkpoint(TRUNCATE);" >/dev/null
SZ7_BEFORE=$(file_size "$DB7")
OUT7=$(HOME="$T7" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$BIN7:$ORIG_PATH" \
  OPENCODE_TEST_DB="$DB7" \
  bash "$APP1/cleanup.sh" <<< $'5\ny\n\n12\n' 2>&1)
SZ7_AFTER=$(file_size "$DB7")
if contains "$OUT7" "có thể nén dữ liệu để giải phóng khoảng"; then
  pass "T7 compaction-only message shown for >= 20 MB free pages"
else
  fail "T7 compaction-only message missing: $OUT7"
fi
if [ "$SZ7_AFTER" -lt "$SZ7_BEFORE" ] && [ "$(sqlite3 "$DB7" 'PRAGMA integrity_check;')" = "ok" ]; then
  pass "T7 compaction-only shrinks DB and passes integrity_check"
else
  fail "T7 compaction-only did not shrink ($SZ7_BEFORE -> $SZ7_AFTER)"
fi

# =========================================================================
# Test 8: Skip reasons
# =========================================================================
# 8a: OpenCode running
T8A="$SANDBOX/t8a"
BIN8A="$SANDBOX/bin8a"
DB8A="$T8A/.local/share/opencode/opencode.db"
make_pgrep_stub "$BIN8A" 'case "$*" in *opencode*) exit 0;; esac; exit 1'
make_opencode_stub "$BIN8A" "ok" "$SANDBOX/oc8a.log"
create_fixture_db "$DB8A" 1024
OUT8A=$(HOME="$T8A" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$BIN8A:$ORIG_PATH" \
  bash "$APP1/cleanup.sh" <<< $'1\n\n12\n' 2>&1)
if contains "$OUT8A" "OpenCode đang mở, sẽ được bỏ qua"; then
  pass "T8a skip when OpenCode is running"
else
  fail "T8a missing running skip line: $OUT8A"
fi
TK8A=$(find "$APP1/tmp" -name 'tong-ket.txt' -type f 2>/dev/null | sort | tail -n 1)
if not_contains "$OUT8A" "Đoạn chat OpenCode cũ: ước tính thêm " && [ -n "$TK8A" ] && ! grep -q "Đoạn chat OpenCode cũ: ước tính thêm " "$TK8A"; then
  pass "T8a OpenCode estimate total note absent on screen and tong-ket.txt when skipped"
else
  fail "T8a OpenCode estimate total note unexpectedly present when skipped"
fi

# 8b: sqlite3 missing
T8B="$SANDBOX/t8b"
BIN8B="$SANDBOX/bin8b"
DB8B="$T8B/.local/share/opencode/opencode.db"
make_pgrep_stub "$BIN8B" "exit 1"
make_opencode_stub "$BIN8B" "ok" "$SANDBOX/oc8b.log"
create_fixture_db "$DB8B" 1024
# Copy standard utils except sqlite3 into a minimal bin
MINBIN_SQ="$SANDBOX/minbin_sq"
mkdir -p "$MINBIN_SQ"
for cmd in bash sh env uname ls cat tr sed awk grep cut head tail wc basename dirname stat df id date sleep rm mv cp mktemp mkdir rmdir touch find du chmod chown pwd readlink kill wait printf test; do
  p=$(command -v "$cmd" 2>/dev/null || true)
  [ -n "$p" ] && [ -x "$p" ] && ln -sf "$p" "$MINBIN_SQ/$cmd" 2>/dev/null || true
done
ln -sf "$BIN8B/pgrep" "$MINBIN_SQ/pgrep"
ln -sf "$BIN8B/opencode" "$MINBIN_SQ/opencode"
OUT8B=$(HOME="$T8B" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$MINBIN_SQ" \
  bash "$APP1/cleanup.sh" <<< $'1\n\n12\n' 2>&1)
if contains "$OUT8B" "OpenCode" && contains "$OUT8B" "sqlite3"; then
  pass "T8b skip when sqlite3 is missing"
else
  fail "T8b missing sqlite3 skip line: $OUT8B"
fi

# 8c: opencode missing
MINBIN_OC="$SANDBOX/minbin_oc"
mkdir -p "$MINBIN_OC"
for cmd in bash sh env uname ls cat tr sed awk grep cut head tail wc basename dirname stat df id date sleep rm mv cp mktemp mkdir rmdir touch find du chmod chown pwd readlink kill wait printf test sqlite3; do
  p=$(command -v "$cmd" 2>/dev/null || true)
  [ -n "$p" ] && [ -x "$p" ] && ln -sf "$p" "$MINBIN_OC/$cmd" 2>/dev/null || true
done
ln -sf "$BIN8B/pgrep" "$MINBIN_OC/pgrep"
OUT8C=$(HOME="$T8B" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$MINBIN_OC" \
  bash "$APP1/cleanup.sh" <<< $'1\n\n12\n' 2>&1)
if contains "$OUT8C" "OpenCode" && contains "$OUT8C" "opencode"; then
  pass "T8c skip when opencode is missing"
else
  fail "T8c missing opencode skip line: $OUT8C"
fi

# 8d: session delete --help lacks --standalone (checked at clean time only)
T8D="$SANDBOX/t8d"
BIN8D="$SANDBOX/bin8d"
LOG8D="$SANDBOX/oc8d.log"
DB8D="$T8D/.local/share/opencode/opencode.db"
make_pgrep_stub "$BIN8D" "exit 1"
make_opencode_stub "$BIN8D" "no_standalone_help" "$LOG8D"
create_fixture_db "$DB8D" 1024
OUT8D_PREV=$(HOME="$T8D" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$BIN8D:$ORIG_PATH" \
  OPENCODE_TEST_DB="$DB8D" bash "$APP1/cleanup.sh" <<< $'1\n\n12\n' 2>&1)
if [ ! -s "$LOG8D" ]; then
  pass "T8d preview does not call opencode --help"
else
  fail "T8d preview unexpectedly called opencode: $(cat "$LOG8D")"
fi
SHA8D_BEFORE=$(file_sha "$DB8D")
OUT8D_CLEAN=$(HOME="$T8D" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$BIN8D:$ORIG_PATH" \
  OPENCODE_TEST_DB="$DB8D" bash "$APP1/cleanup.sh" <<< $'5\ny\n\n12\n' 2>&1)
SHA8D_AFTER=$(file_sha "$DB8D")
if [ "$SHA8D_BEFORE" = "$SHA8D_AFTER" ] && contains "$OUT8D_CLEAN" "cần cập nhật OpenCode"; then
  pass "T8d clean skips when --help lacks --standalone"
else
  fail "T8d clean did not skip properly: $OUT8D_CLEAN"
fi

# 8e: missing expected tables / columns
T8E="$SANDBOX/t8e"
DB8E="$T8E/.local/share/opencode/opencode.db"
mkdir -p "$(dirname "$DB8E")"
sqlite3 "$DB8E" "CREATE TABLE other (id TEXT);"
OUT8E=$(HOME="$T8E" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$BIN1:$ORIG_PATH" \
  bash "$APP1/cleanup.sh" <<< $'1\n\n12\n' 2>&1)
if contains "$OUT8E" "OpenCode" && contains "$OUT8E" "phiên bản OpenCode này chưa được hỗ trợ"; then
  pass "T8e skip when session_v2 table is missing"
else
  fail "T8e missing unknown-structure skip line: $OUT8E"
fi

T8E2="$SANDBOX/t8e2"
DB8E2="$T8E2/.local/share/opencode/opencode.db"
mkdir -p "$(dirname "$DB8E2")"
sqlite3 "$DB8E2" "CREATE TABLE session_v2 (id TEXT PRIMARY KEY, time_updated INTEGER);"
OUT8E2=$(HOME="$T8E2" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$BIN1:$ORIG_PATH" \
  bash "$APP1/cleanup.sh" <<< $'1\n\n12\n' 2>&1)
if contains "$OUT8E2" "OpenCode" && contains "$OUT8E2" "phiên bản OpenCode này chưa được hỗ trợ"; then
  pass "T8e2 skip when session_v2 lacks parent_id"
else
  fail "T8e2 missing unknown-structure skip line: $OUT8E2"
fi

T8E3="$SANDBOX/t8e3"
DB8E3="$T8E3/.local/share/opencode/opencode.db"
mkdir -p "$(dirname "$DB8E3")"
sqlite3 "$DB8E3" "CREATE TABLE session_v2 (id TEXT PRIMARY KEY, parent_id TEXT, time_updated INTEGER); CREATE TABLE session (id TEXT PRIMARY KEY, time_updated INTEGER);"
OUT8E3=$(HOME="$T8E3" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$BIN1:$ORIG_PATH" \
  bash "$APP1/cleanup.sh" <<< $'1\n\n12\n' 2>&1)
if contains "$OUT8E3" "OpenCode" && contains "$OUT8E3" "phiên bản OpenCode này chưa được hỗ trợ"; then
  pass "T8e3 skip when legacy session table lacks parent_id"
else
  fail "T8e3 missing unknown-structure skip line: $OUT8E3"
fi

# 8e4: session_v2 only (legacy session table absent) continues normally
T8E4="$SANDBOX/t8e4"
DB8E4="$T8E4/.local/share/opencode/opencode.db"
mkdir -p "$(dirname "$DB8E4")"
old10=$(days_ago_ms 10)
sqlite3 "$DB8E4" "CREATE TABLE session_v2 (id TEXT PRIMARY KEY, parent_id TEXT, time_updated INTEGER); INSERT INTO session_v2 VALUES ('ses_v2only1', NULL, $old10);"
OUT8E4=$(HOME="$T8E4" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$BIN1:$ORIG_PATH" \
  bash "$APP1/cleanup.sh" <<< $'1\n\n12\n' 2>&1)
if contains "$OUT8E4" "OpenCode: 1 đoạn chat cũ hơn 7 ngày"; then
  pass "T8e4 continues with session_v2 alone when legacy session absent"
else
  fail "T8e4 failed when legacy session absent: $OUT8E4"
fi

# 8f: DB is a symlink
T8F="$SANDBOX/t8f"
DB8F_REAL="$SANDBOX/real_opencode.db"
DB8F="$T8F/.local/share/opencode/opencode.db"
create_fixture_db "$DB8F_REAL" 1024
mkdir -p "$(dirname "$DB8F")"
ln -s "$DB8F_REAL" "$DB8F"
OUT8F=$(HOME="$T8F" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$BIN1:$ORIG_PATH" \
  bash "$APP1/cleanup.sh" <<< $'1\n\n12\n' 2>&1)
if contains "$OUT8F" "OpenCode" && contains "$OUT8F" "liên kết"; then
  pass "T8f skip when DB is a symlink"
else
  fail "T8f missing symlink skip line: $OUT8F"
fi

# 8g: DB not owned by current user (mock stat)
T8G="$SANDBOX/t8g"
BIN8G="$SANDBOX/bin8g"
DB8G="$T8G/.local/share/opencode/opencode.db"
make_pgrep_stub "$BIN8G" "exit 1"
make_opencode_stub "$BIN8G" "ok" "$SANDBOX/oc8g.log"
create_fixture_db "$DB8G" 1024
cat > "$BIN8G/stat" <<'EOF'
#!/bin/sh
case "$*" in
  *"%u"*|*"-f %u"*) echo "99999"; exit 0 ;;
esac
exec /usr/bin/stat "$@"
EOF
chmod +x "$BIN8G/stat"
OUT8G=$(HOME="$T8G" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$BIN8G:$ORIG_PATH" \
  bash "$APP1/cleanup.sh" <<< $'1\n\n12\n' 2>&1)
if contains "$OUT8G" "OpenCode" && contains "$OUT8G" "tài khoản khác"; then
  pass "T8g skip when DB not owned by current user"
else
  fail "T8g missing owner skip line: $OUT8G"
fi

# 8h: running as root (mock id)
T8H="$SANDBOX/t8h"
BIN8H="$SANDBOX/bin8h"
DB8H="$T8H/.local/share/opencode/opencode.db"
make_pgrep_stub "$BIN8H" "exit 1"
make_opencode_stub "$BIN8H" "ok" "$SANDBOX/oc8h.log"
create_fixture_db "$DB8H" 1024
cat > "$BIN8H/id" <<'EOF'
#!/bin/sh
if [ "$1" = "-u" ]; then echo "0"; exit 0; fi
exec /usr/bin/id "$@"
EOF
chmod +x "$BIN8H/id"
OUT8H=$(HOME="$T8H" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$BIN8H:$ORIG_PATH" \
  bash "$APP1/cleanup.sh" <<< $'1\n\n12\n' 2>&1)
if contains "$OUT8H" "OpenCode" && contains "$OUT8H" "không hỗ trợ khi chạy bằng root"; then
  pass "T8h skip when running as root"
else
  fail "T8h missing root skip line: $OUT8H"
fi

# 8i: free disk space below 2x DB size (mock df)
T8I="$SANDBOX/t8i"
BIN8I="$SANDBOX/bin8i"
DB8I="$T8I/.local/share/opencode/opencode.db"
make_pgrep_stub "$BIN8I" "exit 1"
make_opencode_stub "$BIN8I" "ok" "$SANDBOX/oc8i.log"
create_fixture_db "$DB8I" 50000
cat > "$BIN8I/df" <<'EOF'
#!/bin/sh
echo "Filesystem 1024-blocks Used Available Capacity Mounted on"
echo "/dev/disk1 1000 999 1 99% /"
EOF
chmod +x "$BIN8I/df"
OUT8I=$(HOME="$T8I" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$BIN8I:$ORIG_PATH" \
  bash "$APP1/cleanup.sh" <<< $'1\n\n12\n' 2>&1)
if contains "$OUT8I" "OpenCode" && contains "$OUT8I" "ổ đĩa không đủ chỗ trống để nén"; then
  pass "T8i skip when free disk space below 2x DB size"
else
  fail "T8i missing free-space skip line: $OUT8I"
fi

# 8j: integrity_check is not ok
T8J="$SANDBOX/t8j"
DB8J="$T8J/.local/share/opencode/opencode.db"
mkdir -p "$(dirname "$DB8J")"
printf 'this is definitely not a valid sqlite database file\n' > "$DB8J"
OUT8J=$(HOME="$T8J" XDG_DATA_HOME="" XDG_CACHE_HOME="" PATH="$BIN1:$ORIG_PATH" \
  bash "$APP1/cleanup.sh" <<< $'1\n\n12\n' 2>&1)
if contains "$OUT8J" "OpenCode" && contains "$OUT8J" "dữ liệu OpenCode bị lỗi"; then
  pass "T8j skip when integrity_check is not ok"
else
  fail "T8j missing integrity skip line: $OUT8J"
fi

# =========================================================================
# Test 9: Official command timeout (bounded without external `timeout`)
# =========================================================================
T9="$SANDBOX/t9"
BIN9="$SANDBOX/bin9"
LOG9="$SANDBOX/oc9.log"
DB9="$T9/.local/share/opencode/opencode.db"
make_pgrep_stub "$BIN9" "exit 1"
make_opencode_stub "$BIN9" "hang_id" "$LOG9"
create_fixture_db "$DB9" 1024
load_libs "$T9" "$BIN9"
_GAI_OC_CMD_TIMEOUT=1
OPENCODE_TEST_DB="$DB9" OPENCODE_HANG_ID="ses_oldboth1" \
  _gai_oc_run_with_timeout 1 opencode --standalone session delete ses_oldboth1 >/dev/null 2>&1
RC9=$?
if [ "$RC9" -eq 124 ]; then
  pass "T9 timed-out opencode command terminates with rc=124"
else
  fail "T9 timed-out opencode command expected rc=124, got rc=$RC9"
fi

printf '\nSummary: PASS=%d FAIL=%d SKIP=%d\n' "$PASS_COUNT" "$FAIL_COUNT" "$SKIP_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
