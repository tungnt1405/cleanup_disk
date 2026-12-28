#!/usr/bin/env python3
"""Differential test for group_ai.bat :scan (Windows group 3 scan).

Builds one throwaway home per case, scans the same home with an old and a new
windows/lib copy (each with its own CLEANUP_DIR and lib copy), and compares the
exact group 3 manifest lines (including order and sizes), the set of agents in
ai_skipped.txt, and whether ai_chats.flag exists.  Every case also asserts an
explicit expected set of items plus expected skipped agents/flag.

Usage:
    python tests/windows/compare_scan.py --old-ref 09ec1d3 --new windows/lib
        [--case NAME]
    python tests/windows/compare_scan.py --old <lib dir> --new <lib dir>
        [--case NAME]

Exit status is 0 only when every selected case ran and matched.
Python 3 standard library only.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import ctypes
import difflib
import os
import re
import subprocess
import sys
import tempfile
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Callable

_HERE = Path(__file__).resolve().parent
if str(_HERE) not in sys.path:
    sys.path.insert(0, str(_HERE))
import compare_clean as cc  # noqa: E402

AGENTS = list(cc.AGENTS)
CACHE_NAMES = (
    "cache",
    "caches",
    "tmp",
    "temp",
    "code cache",
    "gpucache",
    "cacheddata",
    "cachedextensionvsixs",
    "dawnwebgpucache",
    "dawngraphitecache",
)
CANONICAL_AGENTS = {"claude", "antigravity", "copilot", "opencode", "hermes", "codex"}
UUID_RE = re.compile(r"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$")


# ---------------------------------------------------------------------------
# Controlled Win32_Process replacement for the lib copies

PROC_REPLACEMENT = (
    "$(if($env:CLEANUP_SCAN_TEST_PROCS -eq 'FAIL'){"
    "throw 'forced scan process query failure'"
    "}elseif($env:CLEANUP_SCAN_TEST_PROCS){"
    "$env:CLEANUP_SCAN_TEST_PROCS -split ',' | ForEach-Object {"
    "$_n=$_.Trim();"
    "[pscustomobject]@{Name=$_n;ProcessName=$_n;"
    "CommandLine=($_n+' --forced-test-process');ProcessId=0;Id=0}"
    "}"
    "}else{@()})"
)

_PROC_WORD_RE = re.compile(r"(?i)Get-(?:CimInstance|WmiObject)\b")


def _replace_process_queries(text: str) -> tuple[str, int]:
    out: list[str] = []
    i = 0
    n = len(text)
    count = 0
    while i < n:
        m = _PROC_WORD_RE.search(text, i)
        if not m:
            out.append(text[i:])
            break
        start = m.start()
        p = m.end()
        depth = 0
        quote = None
        while p < n:
            c = text[p]
            if quote:
                if c == quote:
                    if quote == "'" and p + 1 < n and text[p + 1] == "'":
                        p += 2
                        continue
                    if quote == '"' and p + 1 < n and text[p + 1] == "`":
                        p += 2
                        continue
                    quote = None
                p += 1
                continue
            if c in ("'", '"'):
                quote = c
                p += 1
                continue
            if c in "([{":
                depth += 1
                p += 1
                continue
            if c in ")]}":
                if depth == 0:
                    break
                depth -= 1
                p += 1
                continue
            if depth == 0 and c in "|;\r\n":
                break
            p += 1
        invocation = text[start:p]
        stripped = invocation.rstrip(" \t")
        end = start + len(stripped)
        if "win32_process" in invocation.lower():
            out.append(text[i:start])
            out.append(PROC_REPLACEMENT)
            i = end
            count += 1
        else:
            out.append(text[i:p])
            i = p
    return "".join(out), count


def patch_lib_processes(lib_dir: Path) -> int:
    total = 0
    files = 0
    for path in sorted(lib_dir.rglob("*")):
        if not path.is_file():
            continue
        suffix = path.suffix.lower()
        if suffix not in (".bat", ".cmd", ".ps1", ".psm1"):
            continue
        data = path.read_bytes()
        text, bom = cc._decode_text(data)
        new_text, count = _replace_process_queries(text)
        if count:
            path.write_bytes(cc._encode_text(new_text, bom))
            if suffix in (".bat", ".cmd"):
                cc._ensure_crlf_bat(path)
            total += count
            files += 1
    if total == 0:
        raise RuntimeError(
            f"Win32_Process replacement did not happen in lib copy {lib_dir}"
        )
    return total


# ---------------------------------------------------------------------------
# Fixture helpers (reusing compare_clean.Builder for aging/attributes/junctions)

OLD_DAYS = 7


def _old(b: cc.Builder) -> float:
    return b.age_old(OLD_DAYS)


def _new(b: cc.Builder) -> float:
    return b.age_new(OLD_DAYS)


def mkd(b: cc.Builder, path: str | Path, *, old: bool = True) -> str:
    p = os.fspath(path)
    b.make_dir(p, mtime=_old(b) if old else _new(b))
    return p


def xfile(
    b: cc.Builder,
    path: str | Path,
    data: bytes = b"data",
    *,
    old: bool = True,
    expect: bool = True,
    hidden: bool = False,
    readonly: bool = False,
    system: bool = False,
) -> str:
    p = os.fspath(path)
    b.write_file(
        p,
        data,
        mtime=_old(b) if old else _new(b),
        hidden=hidden,
        readonly=readonly,
        system=system,
    )
    if expect:
        b.add(p, "file", "3")
    return p


def plain_file(b: cc.Builder, path: str | Path, data: bytes = b"data", *, old: bool = True) -> str:
    """Write a file that is only fixture-internal (counted via a parent dir)."""
    return xfile(b, path, data, old=old, expect=False)


def reserved_file(b: cc.Builder, path: str | Path, data: bytes = b"reserved") -> str:
    """Create a reserved device-name file explicitly through the \\\\?\\ prefix."""
    p = os.fspath(path)
    ep = cc.win_ext(p)
    if not ep.startswith("\\\\?\\"):
        raise RuntimeError(f"reserved-name path did not use \\\\?\\ prefix: {ep}")
    with open(ep, "wb") as f:
        f.write(data)
    t = _old(b)
    os.utime(ep, (t, t))
    os.lstat(ep)
    return p


def expect_dir(b: cc.Builder, path: str | Path) -> str:
    p = os.fspath(path)
    b.add(p, "dir", "3")
    return p


def _claude_project_dir(b: cc.Builder, uuid: str) -> Path:
    d = b.user / ".claude" / "projects" / "p" / uuid
    for p in (b.user / ".claude", b.user / ".claude" / "projects", b.user / ".claude" / "projects" / "p", d):
        mkd(b, p)
    return d


def _copilot_session_dir(b: cc.Builder, uuid: str) -> Path:
    ss = b.user / ".copilot" / "session-state"
    d = ss / uuid
    for p in (b.user / ".copilot", ss, d):
        mkd(b, p)
    return d


def _make_nested_path(base: Path, target_len: int, tag: str, suffix: str = "") -> str:
    base_s = os.fspath(base)
    name_len = target_len - len(base_s) - 1
    if name_len <= len(tag) + len(suffix) or name_len > 255:
        raise RuntimeError(
            f"cannot make path length {target_len} under {base_s!r}: name len {name_len}"
        )
    fill = "x" * (name_len - len(tag) - len(suffix))
    return os.path.join(base_s, tag + fill + suffix)


# ---------------------------------------------------------------------------
# Case fixtures


def build_all_kinds(b: cc.Builder) -> dict:
    """Every item kind scan emits, for all agents and all three locations."""
    # Generic cache/log/log-folder items for every agent at home, Local and Roaming.
    for agent in AGENTS:
        root = b.user / ("." + agent)
        mkd(b, root)
        for cn in CACHE_NAMES:
            d = root / cn
            mkd(b, d)
            plain_file(b, d / "blob.bin", b"cache" if cn != "cache" else b"cache-bytes")
            if agent == "codex" and cn in ("tmp", "temp"):
                continue  # codex tmp/temp are intentionally excluded by scan
            expect_dir(b, d)
        xfile(b, root / "old.log", b"old log", expect=True)
        xfile(b, root / "old.log.1", b"rotated", expect=True)
        xfile(b, root / "new.log", b"new log", old=False, expect=False)
        xfile(b, root / "settings.db", b"db", expect=False)
        logs = root / "logs"
        mkd(b, logs)
        old_run = logs / "old_run"
        mkd(b, old_run)
        plain_file(b, old_run / "inside.txt", b"inside")
        expect_dir(b, old_run)
        new_run = logs / "new_run"
        mkd(b, new_run, old=False)
        plain_file(b, new_run / "inside_old.txt", b"inside old", old=True)
        xfile(b, logs / "old_file.log", b"old file log", expect=True)
        xfile(b, logs / "new_file.log", b"new file log", old=False, expect=False)
        xfile(b, logs / "notes.txt", b"log folder file", expect=True)
        debug = root / "debug"
        mkd(b, debug)
        old_dbg = debug / "old_dbg"
        mkd(b, old_dbg)
        plain_file(b, old_dbg / "trace.log", b"trace")
        expect_dir(b, old_dbg)
        new_dbg = debug / "new_dbg"
        mkd(b, new_dbg, old=False)
        plain_file(b, new_dbg / "trace_old.log", b"trace old", old=True)

        loc = b.local / agent
        mkd(b, loc)
        lc = loc / "cache"
        mkd(b, lc)
        plain_file(b, lc / "child.bin", b"local cache")
        expect_dir(b, lc)
        roa = b.roaming / agent
        mkd(b, roa)
        xfile(b, roa / "old.log", b"roaming old log", expect=True)

    # Claude projects / todos / session folders (home + Local + Roaming roots).
    for idx, root in enumerate((b.user / ".claude", b.local / "claude", b.roaming / "claude")):
        projects = root / "projects"
        proj = projects / "p"
        mkd(b, projects)
        mkd(b, proj)
        tag = ("home", "local", "roaming")[idx]
        old_jsonl = proj / f"{tag}-old-chat.jsonl"
        xfile(b, old_jsonl, b"claude chat", expect=True)
        new_jsonl = proj / f"{tag}-new-chat.jsonl"
        xfile(b, new_jsonl, b"new claude chat", old=False, expect=False)
        sess = proj / f"3333333{idx + 2}-3333-4333-8333-333333333333"
        mkd(b, sess)
        plain_file(b, sess / "nested.jsonl", b"session data")
        expect_dir(b, sess)
        todos = root / "todos"
        mkd(b, todos)
        xfile(b, todos / "old-todo.json", b"todo", expect=True)
        xfile(b, todos / "new-todo.json", b"new todo", old=False, expect=False)
        xfile(b, todos / "ignore.jsonl", b"not a json", expect=False)

    # Codex sqlite (only home .codex root; root and sqlite dir), sessions and
    # archived_sessions (home + Local + Roaming roots).
    codex = b.user / ".codex"
    sqlite_dir = codex / "sqlite"
    mkd(b, codex)
    mkd(b, sqlite_dir)
    for base_dir, num in ((codex, "10"), (sqlite_dir, "20")):
        for suffix, data in (("", b"sqlite-db"), ("-wal", b"sqlite-wal"), ("-shm", b"sqlite-shm")):
            p = base_dir / f"logs_{num}.sqlite{suffix}"
            xfile(b, p, data, expect=True)
    xfile(b, codex / "logs_30.sqlite-wal", b"orphan wal", expect=False)
    for idx, root in enumerate((b.user / ".codex", b.local / "codex", b.roaming / "codex")):
        sday = root / "sessions" / "2025" / "01" / "02"
        for p in (
            root / "sessions",
            root / "sessions" / "2025",
            root / "sessions" / "2025" / "01",
            sday,
        ):
            mkd(b, p)
        xfile(b, sday / "old_session.jsonl", f"codex session {idx}".encode(), expect=True)
        xfile(
            b,
            sday / "new_session.jsonl",
            b"new codex session",
            old=False,
            expect=False,
        )
        arch = root / "archived_sessions"
        mkd(b, arch)
        xfile(b, arch / "old_arch.jsonl", b"codex archive", expect=True)
        xfile(b, arch / "new_arch.jsonl", b"new archive", old=False, expect=False)

    # Copilot session-state + chat folder (home, Local and Roaming roots).
    for idx, root in enumerate((b.user / ".copilot", b.local / "copilot", b.roaming / "copilot")):
        ss = root / "session-state"
        mkd(b, root)
        mkd(b, ss)
        csess = ss / f"4444444{idx}-4444-4444-8444-444444444444"
        mkd(b, csess)
        plain_file(b, csess / "state.txt", b"copilot state")
        expect_dir(b, csess)
        lockdir = ss / ".session-operation-locks"
        mkd(b, lockdir)
        plain_file(b, lockdir / "lock", b"lock")
        storedb = ss / "session-store.db"
        mkd(b, storedb)
        plain_file(b, storedb / "x", b"x")
        cchats = root / "chats"
        mkd(b, cchats)
        xfile(b, cchats / "old_chat.json", b"copilot chat", expect=True)
        xfile(b, cchats / "new_chat.json", b"new copilot chat", old=False, expect=False)
        xfile(b, cchats / "old.db", b"db", expect=False)

    # OpenCode / Hermes chat folders (home, Local and Roaming roots).
    for agent, dnames in (
        (
            "opencode",
            ("sessions", "session-state", "history", "chats", "conversations"),
        ),
        ("hermes", ("sessions", "chats", "conversations")),
    ):
        for root in (b.user / ("." + agent), b.local / agent, b.roaming / agent):
            for dn in dnames:
                d = root / dn
                mkd(b, d)
                xfile(b, d / f"old_{dn}.json", (agent + " " + dn).encode(), expect=True)
                xfile(b, d / f"new_{dn}.json", b"new", old=False, expect=False)
                xfile(b, d / "old.db", b"db", expect=False)

    # Antigravity .gemini conversations: pb, db, wal, shm.
    for gname in ("antigravity", "antigravity-cli", "antigravity-ide"):
        conv = b.user / ".gemini" / gname / "conversations"
        mkd(b, b.user / ".gemini")
        mkd(b, b.user / ".gemini" / gname)
        mkd(b, conv)
        if gname == "antigravity":
            xfile(b, conv / "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa.pb", b"proto", expect=True)
            base_u = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
            xfile(b, conv / (base_u + ".db"), b"ag-db", expect=True)
            xfile(b, conv / (base_u + ".db-wal"), b"ag-wal", expect=True)
            xfile(b, conv / (base_u + ".db-shm"), b"ag-shm", expect=True)
            xfile(
                b,
                conv / "cccccccc-cccc-4ccc-8ccc-cccccccccccc.pb",
                b"new proto",
                old=False,
                expect=False,
            )
            # db with a new -wal: ADO refuses it (and its sidecars)
            bad_u = "dddddddd-dddd-4ddd-8ddd-dddddddddddd"
            xfile(b, conv / (bad_u + ".db"), b"bad-db", expect=False)
            xfile(b, conv / (bad_u + ".db-wal"), b"bad-wal", old=False, expect=False)
        elif gname == "antigravity-cli":
            xfile(b, conv / "eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee.pb", b"proto-cli", expect=True)
        else:
            xfile(b, conv / "ffffffff-ffff-4fff-8fff-ffffffffffff.db", b"ag-db-ide", expect=True)
    return {}


def build_session_markers(b: cc.Builder) -> dict:
    """Claude and Copilot session folders with deep mixed-case project markers."""
    # Marker file (mixed case) in a Claude session folder.
    d = _claude_project_dir(b, "11111111-1111-4111-8111-111111111111")
    deep = d
    for seg in ("deep1", "deep2"):
        deep = deep / seg
        mkd(b, deep)
    plain_file(b, deep / "Package.Json", b"{}")
    plain_file(b, deep / "note.txt", b"old")
    # Marker folder (mixed case) in a Claude session folder.
    d2 = _claude_project_dir(b, "22222222-2222-4222-8222-222222222222")
    deep = d2
    for seg in ("deep1", "deep2"):
        deep = deep / seg
        mkd(b, deep)
    git = deep / ".GiT"
    mkd(b, git)
    plain_file(b, git / "HEAD", b"ref: refs/heads/main")
    plain_file(b, deep / "note.txt", b"old")
    # Marker file in a Copilot session-state folder.
    c1 = _copilot_session_dir(b, "33333333-3333-4333-8333-333333333333")
    deep = c1
    for seg in ("deep1", "deep2"):
        deep = deep / seg
        mkd(b, deep)
    plain_file(b, deep / "PyProject.TOML", b"")
    plain_file(b, deep / "note.txt", b"old")
    # Marker folder in a Copilot session-state folder.
    c2 = _copilot_session_dir(b, "44444444-4444-4444-8444-444444444444")
    deep = c2
    for seg in ("deep1", "deep2"):
        deep = deep / seg
        mkd(b, deep)
    svn = deep / ".SvN"
    mkd(b, svn)
    plain_file(b, svn / "entries", b"svn")
    plain_file(b, deep / "note.txt", b"old")
    # Project marker that is itself a junction, in a Claude session folder.
    for idx, (make, uuid, marker_name) in enumerate(
        (
            (_claude_project_dir, "55555551-5555-4555-8555-555555555555", ".git"),
            (_copilot_session_dir, "55555552-5555-4555-8555-555555555555", ".svn"),
        )
    ):
        dm = make(b, uuid)
        deep = dm
        for seg in ("deep1", "deep2"):
            deep = deep / seg
            mkd(b, deep)
        target = b.user / f"jtarget_marker_{idx}"
        mkd(b, target)
        plain_file(b, target / "HEAD", b"ref: refs/heads/main")
        link = deep / marker_name
        b.junction(link, target)
        cc.set_link_mtime(link, _old(b))
        plain_file(b, deep / "note.txt", b"old")
    # Hidden+System project marker file in Claude and Copilot session folders.
    for uuid, make in (
        ("66666661-6666-4666-8666-666666666666", _claude_project_dir),
        ("66666662-6666-4666-8666-666666666666", _copilot_session_dir),
    ):
        dm = make(b, uuid)
        deep = dm
        for seg in ("deep1", "deep2"):
            deep = deep / seg
            mkd(b, deep)
        b.write_file(
            deep / "package.json",
            b"{}",
            mtime=_old(b),
            hidden=True,
            system=True,
        )
        plain_file(b, deep / "note.txt", b"old")
    return {}


def build_nested_new_file(b: cc.Builder) -> dict:
    # Claude session folder (script 2) and Copilot session-state folder (script 3).
    for d in (
        _claude_project_dir(b, "33333333-3333-4333-8333-333333333333"),
        _copilot_session_dir(b, "33333334-3333-4333-8333-333333333333"),
    ):
        cur = d
        for seg in ("deep1", "deep2", "deep3"):
            cur = cur / seg
            mkd(b, cur)
        plain_file(b, cur / "old.jsonl", b"old")
        plain_file(b, cur / "new.jsonl", b"new", old=False)
    return {}


def build_nested_junction(b: cc.Builder) -> dict:
    for idx, d in enumerate(
        (
            _claude_project_dir(b, "44444444-4444-4444-8444-444444444444"),
            _copilot_session_dir(b, "44444445-4444-4444-8444-444444444444"),
        )
    ):
        nested = d / "nested"
        mkd(b, nested)
        plain_file(b, d / "old.jsonl", b"old")
        target = b.user / f"jtarget_scan_{idx}"
        mkd(b, target)
        plain_file(b, target / "keep.txt", b"keep")
        link = nested / "link"
        b.junction(link, target)
        cc.set_link_mtime(link, _old(b))
    return {}


def build_trailing_names(b: cc.Builder) -> dict:
    # Trailing dot/space files with and without an old normal sibling, plus
    # trailing dot/space folders (with old contents), in Claude and Copilot
    # session folders.
    specs = [
        ("old_file.", False),
        ("old_file ", False),
        ("old_file.", True),
        ("old_file ", True),
        ("old_dir.", False),
        ("old_dir ", False),
        ("old_dir.", True),
        ("old_dir ", True),
    ]
    for agent_idx, make in enumerate((_claude_project_dir, _copilot_session_dir)):
        for idx, (name, with_sibling) in enumerate(specs):
            uuid = f"5{agent_idx}{idx}55555-5555-4555-8555-555555555555"
            d = make(b, uuid)
            deep = d / "deep1"
            mkd(b, deep)
            target = deep / name
            if name.startswith("old_dir"):
                mkd(b, target)
                plain_file(b, target / "inside.txt", b"inside")
            else:
                plain_file(b, target, b"trail")
            if with_sibling:
                plain_file(b, deep / "normal.txt", b"normal")
    return {}


def build_trailing_junction_names(b: cc.Builder) -> dict:
    """Trailing dot/space junctions next to normal siblings keep session folders unlisted."""
    for agent_idx, make in enumerate((_claude_project_dir, _copilot_session_dir)):
        for idx, name in enumerate(("item.", "item ")):
            uuid = f"7{agent_idx}{idx}55555-5555-4555-8555-555555555555"
            d = make(b, uuid)
            deep = d / "deep1"
            mkd(b, deep)
            plain_file(b, deep / "item", b"normal")
            target = b.user / f"jtarget_trail_{agent_idx}_{idx}"
            mkd(b, target)
            plain_file(b, target / "keep.txt", b"keep")
            link = deep / name
            _trailing_junction(link, target)
            cc.set_link_mtime(link, _old(b))
    return {}


def _trailing_junction(link: Path, target: Path) -> None:
    link_s = os.fspath(link)
    parent = os.path.dirname(link_s)
    if parent:
        os.makedirs(cc.win_ext(parent), exist_ok=True)
    import _winapi

    _winapi.CreateJunction(os.fspath(target), cc.win_ext(link_s))
    st = os.lstat(cc.win_ext(link_s))
    if not (st.st_file_attributes & cc.FILE_ATTR_REPARSE):
        raise OSError(f"junction is not a reparse point: {link_s}")


def build_reserved_names(b: cc.Builder) -> dict:
    """Reserved names keep folders/files unlisted; look-alikes stay selectable."""
    names = ("CON", "AUX", "PRN", "COM1", "LPT1", "CON.txt")
    for idx, name in enumerate(names):
        uuid = f"1{idx}000000-1000-4000-8000-100000000000"
        make = _claude_project_dir if idx % 2 == 0 else _copilot_session_dir
        d = make(b, uuid)
        deep = d / "deep1"
        mkd(b, deep)
        reserved_file(b, deep / name, b"reserved")
    proj_root = b.user / ".claude" / "projects"
    mkd(b, b.user / ".claude")
    mkd(b, proj_root)
    # Chat files inside project folders named con / aux.d must be kept (not listed).
    for folder in ("con", "aux.d"):
        pd = proj_root / folder
        mkd(b, pd)
        plain_file(b, pd / "chat.jsonl", b"chat")
    # Cache folder containing a reserved-name file is still selectable.
    cache = b.user / ".claude" / "cache"
    mkd(b, cache)
    deep = cache / "deep"
    mkd(b, deep)
    reserved_file(b, deep / "CON", b"cache-reserved")
    expect_dir(b, cache)
    # Allowed look-alikes nested in a session folder stay selectable.
    d = _claude_project_dir(b, "20000000-2000-4000-8000-200000000000")
    deep = d / "deep1"
    mkd(b, deep)
    for name in ("com0", "com10", "con.a.b", "x.con"):
        plain_file(b, deep / name, name.encode())
    expect_dir(b, d)
    # Allowed look-alike project folder names and their chat files stay selectable.
    for idx, folder in enumerate(("com0", "com10", "con.a.b", "x.con")):
        pd = proj_root / folder
        mkd(b, pd)
        xfile(b, pd / f"chat_{idx}.jsonl", b"chat", expect=True)
    return {}


def build_ro_hidden(b: cc.Builder) -> dict:
    for d in (
        _claude_project_dir(b, "66666666-6666-4666-8666-666666666666"),
        _copilot_session_dir(b, "66666667-6666-4666-8666-666666666666"),
    ):
        deep = d / "deep1" / "deep2"
        mkd(b, d / "deep1")
        mkd(b, deep)
        plain_file(b, deep / "normal.txt", b"normal")
        xfile(b, deep / "readonly.txt", b"readonly", expect=False, readonly=True)
        xfile(b, deep / "hidden.txt", b"hidden", expect=False, hidden=True)
        xfile(b, deep / "both.txt", b"both", expect=False, hidden=True, readonly=True)
        expect_dir(b, d)
    return {}


def build_long_paths(b: cc.Builder) -> dict:
    # Nested files under old Claude session folders at exact path lengths 257-261.
    for idx, target in enumerate((257, 258, 259, 260, 261), start=1):
        uuid = f"0000000{idx}-0000-4000-8000-00000000000{idx}"
        d = _claude_project_dir(b, uuid)
        sub = d / "sub"
        mkd(b, sub)
        plain_file(b, sub / "old.jsonl", b"old")
        full = _make_nested_path(sub, target, f"lim{target}_", ".txt")
        if len(full) != target:
            raise RuntimeError(f"bad path length {len(full)} != {target}")
        plain_file(b, full, b"long")
        # Windows PowerShell 5.1 resolves nested paths up to 259 chars (MAX_PATH
        # includes the terminating NUL); 260/261 are not resolved by the scan's
        # Get-Item/NR check, so the old reference scan hides those folders.
        if target <= 259:
            expect_dir(b, d)
    # Marker near the limit: package.json at path length 258 inside a session folder.
    d_marker = _claude_project_dir(b, "99999999-9999-4999-8999-999999999999")
    # We need d_marker/sub path such that package.json path is 258 chars.  Use a
    # nested folder whose own path length is 245 (258 - 1 - len('package.json')).
    marker_name = "package.json"
    sub_len = 258 - 1 - len(marker_name)
    # Build with nested short dirs until we can add one last segment.
    cur = d_marker
    while len(os.fspath(cur)) < sub_len:
        remain = sub_len - len(os.fspath(cur)) - 1
        if remain <= 0:
            break
        seg_len = min(remain, 200)
        # leave room for further segments if remain > 200
        name = "m" * max(1, seg_len)
        nxt = cur / name
        if len(os.fspath(nxt)) > sub_len:
            break
        # if this exact segment overshoots, shorten; if it lands exactly, done
        mkd(b, nxt)
        cur = nxt
    if len(os.fspath(cur)) != sub_len:
        # Fall back to one final segment sized to hit sub_len exactly.
        base = d_marker
        remain = sub_len - len(os.fspath(base)) - 1
        if remain > 255 or remain <= 0:
            raise RuntimeError(f"cannot hit marker parent len {sub_len}: remain {remain}")
        cur = base / ("n" * remain)
        mkd(b, cur)
    if len(os.fspath(cur)) != sub_len:
        raise RuntimeError(f"marker parent len {len(os.fspath(cur))} != {sub_len}")
    marker = cur / marker_name
    if len(os.fspath(marker)) != 258:
        raise RuntimeError(f"marker len {len(os.fspath(marker))} != 258")
    plain_file(b, marker, b"{}")
    return {}


def build_claude_new_jsonl(b: cc.Builder) -> dict:
    proj = b.user / ".claude" / "projects" / "p"
    mkd(b, b.user / ".claude")
    mkd(b, b.user / ".claude" / "projects")
    mkd(b, proj)
    # Rejected: old session folder next to a NEW sibling .jsonl
    uuid_new = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
    d1 = proj / uuid_new
    mkd(b, d1)
    plain_file(b, d1 / "old.jsonl", b"session old")
    plain_file(b, proj / (uuid_new + ".jsonl"), b"new sibling", old=False)
    # Accepted control: old session folder with an OLD sibling .jsonl
    uuid_old = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
    d2 = proj / uuid_old
    mkd(b, d2)
    plain_file(b, d2 / "old.jsonl", b"session old")
    xfile(b, proj / (uuid_old + ".jsonl"), b"old sibling", expect=True)
    expect_dir(b, d2)
    return {}


def build_unreadable_nested(b: cc.Builder) -> dict:
    d = _claude_project_dir(b, "77777777-7777-4777-8777-777777777777")
    deep = d / "deep1"
    locked = deep / "locked"
    mkd(b, deep)
    mkd(b, locked)
    plain_file(b, locked / "secret.txt", b"secret")
    plain_file(b, d / "old.jsonl", b"old")
    return {"denied": [os.fspath(locked)]}


def build_running_agent(b: cc.Builder) -> dict:
    claude = b.user / ".claude"
    mkd(b, claude)
    cache = claude / "cache"
    mkd(b, cache)
    plain_file(b, cache / "blob.bin", b"cache")
    plain_file(b, claude / "old.log", b"claude old")
    codex = b.user / ".codex"
    mkd(b, codex)
    xfile(b, codex / "old.log", b"codex old", expect=True)
    return {}


def build_running_agent_new(b: cc.Builder) -> dict:
    claude = b.user / ".claude"
    mkd(b, claude)
    plain_file(b, claude / "new.log", b"new", old=False)
    proj = claude / "projects" / "p"
    mkd(b, claude / "projects")
    mkd(b, proj)
    plain_file(b, proj / "new.jsonl", b"new chat", old=False)
    return {}


def build_failed_query(b: cc.Builder) -> dict:
    for agent in AGENTS:
        root = b.user / ("." + agent)
        mkd(b, root)
        plain_file(b, root / "old.log", b"old")
    return {}


def build_running_antigravity_multi(b: cc.Builder) -> dict:
    # One running agent (antigravity) with data under several folder names;
    # every other agent is not running and its old logs must be emitted.
    for root in (
        b.user / ".antigravity",
        b.user / ".antigravity-ide",
        b.user / ".antigravity ide",
        b.local / "antigravity",
        b.local / "antigravity-ide",
        b.roaming / "antigravity",
        b.roaming / "antigravity ide",
    ):
        mkd(b, root)
        plain_file(b, root / "old.log", b"antigravity old log")
        cache = root / "cache"
        mkd(b, cache)
        plain_file(b, cache / "blob.bin", b"antigravity cache")
        logs = root / "logs"
        mkd(b, logs)
        old_run = logs / "old_run"
        mkd(b, old_run)
        plain_file(b, old_run / "inside.txt", b"antigravity log")
    for gi, gname in enumerate(("antigravity", "antigravity-cli", "antigravity-ide")):
        gem = b.user / ".gemini"
        mkd(b, gem)
        mkd(b, gem / gname)
        conv = gem / gname / "conversations"
        mkd(b, conv)
        plain_file(b, conv / "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa.pb", b"proto")
        if gi == 0:
            u = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
            plain_file(b, conv / (u + ".db"), b"ag-db")
            plain_file(b, conv / (u + ".db-wal"), b"ag-wal")
    for agent in ("claude", "codex", "copilot", "opencode", "hermes"):
        root = b.user / ("." + agent)
        mkd(b, root)
        xfile(b, root / "old.log", (agent + " old").encode(), expect=True)
    return {}


@dataclass
class ScanCase:
    name: str
    build: Callable[[cc.Builder], dict]
    procs: tuple[str, ...] = ()
    fail_query: bool = False
    expect_skipped: frozenset[str] = frozenset()
    expect_flag: bool = False
    description: str = ""


CASES: list[ScanCase] = [
    ScanCase(
        "all_kinds",
        build_all_kinds,
        expect_flag=True,
        description="all emitted group 3 item kinds across all agents/locations",
    ),
    ScanCase(
        "session_markers",
        build_session_markers,
        description="mixed-case, junction and Hidden+System project markers",
    ),
    ScanCase("nested_new_file", build_nested_new_file, description="nested new file blocks session folder"),
    ScanCase("nested_junction", build_nested_junction, description="nested junction with old own time"),
    ScanCase(
        "trailing_names",
        build_trailing_names,
        description="nested trailing dot/space files and folders with/without sibling",
    ),
    ScanCase(
        "trailing_junction_names",
        build_trailing_junction_names,
        description="trailing dot/space junctions next to normal siblings keep folders unlisted",
    ),
    ScanCase(
        "reserved_names",
        build_reserved_names,
        expect_flag=True,
        description="reserved names keep items unlisted; look-alikes still selected",
    ),
    ScanCase(
        "ro_hidden",
        build_ro_hidden,
        expect_flag=True,
        description="nested ReadOnly and Hidden files",
    ),
    ScanCase(
        "long_paths",
        build_long_paths,
        expect_flag=True,
        description="nested paths 257-261 and marker near limit",
    ),
    ScanCase(
        "claude_new_jsonl",
        build_claude_new_jsonl,
        expect_flag=True,
        description="Claude session folder next to new sibling .jsonl",
    ),
    ScanCase("unreadable_nested", build_unreadable_nested, description="unreadable nested folder"),
    ScanCase(
        "running_agent",
        build_running_agent,
        procs=("claude",),
        expect_skipped=frozenset({"claude"}),
        description="running agent listed in ai_skipped.txt",
    ),
    ScanCase(
        "running_agent_new",
        build_running_agent_new,
        procs=("claude",),
        description="running agent whose data is all new (not listed)",
    ),
    ScanCase(
        "failed_query",
        build_failed_query,
        fail_query=True,
        expect_skipped=frozenset(CANONICAL_AGENTS),
        description="failed process query treats all agents as running",
    ),
    ScanCase(
        "running_antigravity_multi",
        build_running_antigravity_multi,
        procs=("antigravity",),
        expect_skipped=frozenset({"antigravity"}),
        description="running antigravity across several folder names; other agents not running",
    ),
]


# ---------------------------------------------------------------------------
# ACL helpers for the unreadable nested folder case


def _sid() -> str:
    return cc.get_current_user_sid()


def _icacls(path: str, *args: str) -> subprocess.CompletedProcess:
    flags = 0x08000000  # CREATE_NO_WINDOW
    return subprocess.run(
        ["icacls", path, *args],
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        creationflags=flags,
    )


def deny_read(path: str) -> None:
    # Deny only list-directory/read-data, keeping READ_CONTROL/WRITE_DAC so the
    # cleanup can remove the deny ACE again.
    r = _icacls(path, "/deny", f"*{_sid()}:(RD)")
    if r.returncode != 0:
        raise RuntimeError(f"icacls deny failed on {path}: {r.stderr.strip() or r.stdout.strip()}")
    try:
        it = os.scandir(cc.win_ext(path))
    except OSError:
        return
    with it:
        pass
    raise RuntimeError(f"icacls deny did not make {path} unreadable")


def allow_read(path: str) -> None:
    r = _icacls(path, "/remove:d", f"*{_sid()}")
    if r.returncode != 0:
        r2 = _icacls(path, "/reset")
        if r2.returncode != 0:
            # Fallback: take ownership (works even when the deny ACE blocks
            # READ_CONTROL/WRITE_DAC), then reset the DACL.
            t = subprocess.run(
                ["takeown", "/f", path],
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                creationflags=0x08000000,
            )
            r3 = _icacls(path, "/reset")
            if t.returncode != 0 or r3.returncode != 0:
                raise RuntimeError(
                    f"icacls restore failed on {path}: "
                    f"{r.stderr.strip() or r.stdout.strip()}"
                )
    try:
        it = os.scandir(cc.win_ext(path))
    except OSError as e:
        t = subprocess.run(
            ["takeown", "/f", path],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            creationflags=0x08000000,
        )
        r2 = _icacls(path, "/reset")
        if t.returncode != 0 or r2.returncode != 0:
            raise RuntimeError(f"unreadable after restore {path}: {e}") from e
        it = os.scandir(cc.win_ext(path))
    with it:
        pass


# ---------------------------------------------------------------------------
# Scanning and comparison


@dataclass
class ScanResult:
    rc: int
    stdout: str
    stderr: str
    lines: list[str]
    items: list[tuple[str, str, str, str]]
    parse_errors: list[str]
    skipped: set[str]
    skipped_file_exists: bool
    flag: bool


@dataclass
class CaseOutcome:
    name: str
    diffs: list[str] = field(default_factory=list)
    error: str | None = None


def _rel_to_home(path: str, home: str) -> str:
    p = path.replace("/", "\\")
    if p.lower().startswith("\\\\?\\"):
        p = p[4:]
    h = home.replace("/", "\\").rstrip("\\")
    if p.lower().startswith(h.lower() + "\\"):
        return p[len(h) + 1 :].replace("\\", "/")
    return p.replace("\\", "/")


def _read_manifest(path: Path) -> list[str]:
    raw = path.read_bytes()
    text = raw.decode("utf-8", errors="replace")
    if text.startswith("\ufeff"):
        text = text[1:]
    lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    return lines


def _parse_items(
    lines: list[str], home: str
) -> tuple[list[tuple[str, str, str, str]], list[str]]:
    items: list[tuple[str, str, str, str]] = []
    errors: list[str] = []
    for idx, line in enumerate(lines, 1):
        parts = line.split("\t")
        if len(parts) != 4:
            errors.append(f"line {idx}: expected 4 tab fields, got {len(parts)}: {line!r}")
            continue
        size, kind, group, path = parts
        if not re.fullmatch(r"\d+", size):
            errors.append(f"line {idx}: non-numeric size {size!r}")
        if kind not in ("file", "dir"):
            errors.append(f"line {idx}: bad kind {kind!r}")
        if group != "3":
            errors.append(f"line {idx}: bad group {group!r}")
        items.append((size, kind, group, _rel_to_home(path, home)))
    return items, errors


def _read_skipped(workdir: Path) -> tuple[set[str], bool]:
    f = workdir / "ai_skipped.txt"
    if not f.is_file():
        return set(), False
    text = f.read_bytes().decode("utf-8-sig", errors="replace")
    vals = {ln.strip() for ln in text.replace("\r\n", "\n").replace("\r", "\n").split("\n") if ln.strip()}
    return vals, True


def _scan_side(
    b: cc.Builder,
    case: ScanCase,
    case_dir: Path,
    side: str,
    pristine_lib: Path,
) -> ScanResult:
    workdir = case_dir / f"{side}_work"
    workdir.mkdir(parents=True, exist_ok=True)
    lib_dir = case_dir / f"{side}_lib"
    cc.copy_lib(pristine_lib, lib_dir)
    patch_lib_processes(lib_dir)
    manifest = workdir / "manifest.tsv"
    manifest.write_bytes(b"")
    paths = workdir / "paths.txt"
    paths.write_bytes(b"")
    run_bat = workdir / "run_scan.bat"
    group_ai = str(lib_dir / "group_ai.bat").replace("%", "%%").replace('"', "")
    run_bat.write_bytes(
        ("@echo off\r\nchcp 65001 >nul\r\ncall \"" + group_ai + "\" scan\r\nexit /b %errorlevel%\r\n").encode(
            "utf-8"
        )
    )
    env = cc.make_child_env(b, {})
    env.pop("CLEANUP_TEST_FORCE_RUNNING", None)
    if case.fail_query:
        procs = "FAIL"
    else:
        procs = ",".join(case.procs)
    env.update(
        {
            "CLEANUP_DIR": str(workdir),
            "CLEANUP_MANIFEST": str(manifest),
            "CLEANUP_PATHS": str(paths),
            "CLEANUP_COMMON": str(lib_dir / "common.bat"),
            "CLEANUP_ELEVATED": "0",
            "CLEANUP_MANIFEST_COUNT": "0",
            "CLEANUP_SCAN_TEST_PROCS": procs,
        }
    )
    rc, out_b, err_b = cc.run_bat(run_bat, workdir, env, timeout=180)
    stdout = out_b.decode("utf-8", errors="replace")
    stderr = err_b.decode("utf-8", errors="replace")
    lines = _read_manifest(manifest) if manifest.is_file() else []
    items, parse_errors = _parse_items(lines, str(b.user))
    skipped, skipped_exists = _read_skipped(workdir)
    flag = (workdir / "ai_chats.flag").exists()
    return ScanResult(rc, stdout, stderr, lines, items, parse_errors, skipped, skipped_exists, flag)


def _expected_items(b: cc.Builder) -> list[tuple[str, str, str, str]]:
    res: list[tuple[str, str, str, str]] = []
    home = str(b.user)
    for e in b.entries:
        res.append((str(e.size), e.kind, e.group, _rel_to_home(e.path, home)))
    return res


def _diff_lines(label: str, old: list[str], new: list[str], limit: int = 40) -> list[str]:
    if old == new:
        return []
    lines = list(
        difflib.unified_diff(old, new, fromfile=f"old {label}", tofile=f"new {label}", lineterm="")
    )
    if len(lines) > limit:
        lines = lines[:limit] + [f"... ({len(lines) - limit} more diff lines)"]
    return lines


def _check_explicit(
    side: str,
    res: ScanResult,
    expected_items: list[tuple[str, str, str, str]],
    expected_skipped: frozenset[str],
    expected_flag: bool,
) -> list[str]:
    diffs: list[str] = []
    if res.rc != 0:
        diffs.append(f"{side}: return code {res.rc}, expected 0 (stderr={res.stderr[:300]!r})")
    for pe in res.parse_errors[:10]:
        diffs.append(f"{side}: manifest parse error: {pe}")
    if len(res.items) != len(expected_items):
        diffs.append(
            f"{side}: explicit item count {len(res.items)}, expected {len(expected_items)}"
        )
    actual_set = set(res.items)
    expected_set = set(expected_items)
    missing = sorted(expected_set - actual_set)
    unexpected = sorted(actual_set - expected_set)
    for m in missing[:20]:
        diffs.append(f"{side}: explicit missing item: {m}")
    if len(missing) > 20:
        diffs.append(f"{side}: ... ({len(missing) - 20} more missing items)")
    for u in unexpected[:20]:
        diffs.append(f"{side}: explicit unexpected item: {u}")
    if len(unexpected) > 20:
        diffs.append(f"{side}: ... ({len(unexpected) - 20} more unexpected items)")
    if res.skipped != set(expected_skipped):
        diffs.append(
            f"{side}: explicit skipped agents {sorted(res.skipped)}, expected {sorted(expected_skipped)}"
        )
    if res.flag != expected_flag:
        diffs.append(f"{side}: explicit ai_chats.flag={res.flag}, expected {expected_flag}")
    return diffs


def run_case(
    case: ScanCase, base: Path, pristine: dict[str, Path]
) -> CaseOutcome:
    outcome = CaseOutcome(case.name)
    case_dir = base / "c" / case.name
    case_dir.mkdir(parents=True, exist_ok=True)
    b: cc.Builder | None = None
    cfg: dict = {}
    denied: list[str] = []
    try:
        now = time.time()
        b = cc.Builder(str(case_dir / "sb"), now)
        cfg = case.build(b) or {}
        b.finish()
        denied = list(cfg.get("denied", []))
        for p in denied:
            deny_read(p)
        expected_items = _expected_items(b)
        # Detect duplicate expected paths early.
        expected_rels = [x[3] for x in expected_items]
        if len(expected_rels) != len(set(expected_rels)):
            raise RuntimeError(f"fixture {case.name} has duplicate expected item paths")
        try:
            old_res = _scan_side(b, case, case_dir, "old", pristine["old"])
            new_res = _scan_side(b, case, case_dir, "new", pristine["new"])
        finally:
            for p in denied:
                try:
                    allow_read(p)
                except Exception as e:
                    outcome.diffs.append(f"cleanup: {e}")
        diffs = outcome.diffs
        if old_res.rc != new_res.rc:
            diffs.append(f"returncode: old={old_res.rc} new={new_res.rc}")
        if old_res.lines != new_res.lines:
            diffs.append(f"manifest lines differ ({len(old_res.lines)} old, {len(new_res.lines)} new):")
            diffs.extend("  " + x for x in _diff_lines("manifest", old_res.lines, new_res.lines))
        if old_res.skipped != new_res.skipped:
            diffs.append(
                f"ai_skipped set differs: old={sorted(old_res.skipped)} new={sorted(new_res.skipped)}"
            )
        if old_res.flag != new_res.flag:
            diffs.append(f"ai_chats.flag differs: old={old_res.flag} new={new_res.flag}")
        diffs.extend(
            _check_explicit("old", old_res, expected_items, case.expect_skipped, case.expect_flag)
        )
        diffs.extend(
            _check_explicit("new", new_res, expected_items, case.expect_skipped, case.expect_flag)
        )
    except Exception as e:
        outcome.error = f"{type(e).__name__}: {e}"
    finally:
        for p in denied:
            try:
                allow_read(p)
            except Exception:
                pass
    return outcome


# ---------------------------------------------------------------------------
# CLI


def main(argv: list[str] | None = None) -> int:
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--old", help="old windows/lib directory")
    parser.add_argument("--old-ref", help="git ref to extract old windows/lib from")
    parser.add_argument("--new", required=True, help="new windows/lib directory")
    parser.add_argument("--case", action="append", help="run only this case (repeatable)")
    args = parser.parse_args(argv)
    if bool(args.old) == bool(args.old_ref):
        parser.error("provide exactly one of --old and --old-ref")

    repo_root = _HERE.parents[1]
    start = time.monotonic()
    base = Path(tempfile.mkdtemp(prefix="compare_scan_"))
    exit_code = 2
    summary = ""
    try:
        pristine = {"old": base / "pristine" / "old", "new": base / "pristine" / "new"}
        pristine["old"].parent.mkdir(parents=True, exist_ok=True)
        if args.old_ref:
            extracted = cc.extract_ref_lib(args.old_ref, base / "ref" / "old", repo_root)
            cc.copy_lib(extracted, pristine["old"])
        else:
            cc.copy_lib(Path(args.old), pristine["old"])
        cc.copy_lib(Path(args.new), pristine["new"])

        known = {c.name: c for c in CASES}
        if args.case:
            unknown = [n for n in args.case if n not in known]
            if unknown:
                print(
                    f"ERROR: unknown case {unknown!r}. Available: {', '.join(c.name for c in CASES)}",
                    file=sys.stderr,
                )
                return 2
            want = set(args.case)
            selected = [c for c in CASES if c.name in want]
        else:
            selected = list(CASES)
        if not selected:
            print("ERROR: zero selected cases", file=sys.stderr)
            return 2
        print(f"Running {len(selected)} case(s)...", flush=True)

        outcomes: dict[str, CaseOutcome] = {}
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
            futures = {ex.submit(run_case, c, base, pristine): c for c in selected}
            for fut in concurrent.futures.as_completed(futures):
                c = futures[fut]
                try:
                    outcomes[c.name] = fut.result()
                except Exception as e:
                    outcomes[c.name] = CaseOutcome(c.name, error=f"{type(e).__name__}: {e}")

        passed = 0
        failed = 0
        errored = 0
        for c in selected:
            oc = outcomes.get(c.name)
            if oc is None:
                print(f"FAIL {c.name}: missing outcome (case did not run)", flush=True)
                errored += 1
                continue
            if oc.error:
                print(f"FAIL {c.name}: ERROR {oc.error}", flush=True)
                errored += 1
            elif oc.diffs:
                print(f"FAIL {c.name}: {len(oc.diffs)} difference(s)", flush=True)
                for d in oc.diffs:
                    print(f"  {d}", flush=True)
                failed += 1
            else:
                print(f"PASS {c.name}", flush=True)
                passed += 1
        elapsed = time.monotonic() - start
        summary = (
            f"{passed} matched, {failed} failed, {errored} errored "
            f"({len(selected)} selected)"
        )
        print(f"Elapsed: {elapsed:.1f}s", flush=True)
        if passed == len(selected) and failed == 0 and errored == 0:
            print(f"RESULT: ALL {passed} EXECUTED CASES MATCHED", flush=True)
            exit_code = 0
        else:
            print(f"RESULT: FAILED - {summary}", flush=True)
            exit_code = 1 if failed else 2
    except Exception as e:
        print(f"ERROR: {type(e).__name__}: {e}", flush=True)
        exit_code = 2
    finally:
        cc.remove_tree(str(base))
    if summary:
        print(f"SUMMARY: {summary}", flush=True)
    return exit_code


if __name__ == "__main__":
    raise SystemExit(main())
