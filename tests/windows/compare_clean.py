#!/usr/bin/env python3
"""Black-box differential test for the Windows cleaning code.

Builds identical sandboxes (equal path lengths) for an old and a new windows/lib
copy, writes the manifest directly, runs the group ``clean`` entry points through
a generated .bat, and compares exactly what changed.

Usage:
    python tests/windows/compare_clean.py --old <lib dir> --new <lib dir>
        [--case NAME] [--keep] [--force-fallback]
    python tests/windows/compare_clean.py --old-ref <git ref> --new <lib dir>
        [--case NAME] [--keep] [--force-fallback]

Exit status is 0 only when every selected case really ran and matched (no
skips, missing outcomes, safety problems or errors).  Python 3 standard library
only.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import ctypes
import ctypes.wintypes as wintypes
import difflib
import hashlib
import io
import ntpath
import os
import re
import shutil
import stat
import subprocess
import sys
import tarfile
import tempfile
import threading
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Callable

BS = "\\"
EXT = "\\\\?\\"
FILE_ATTR_REPARSE = 0x400

class FILETIME(ctypes.Structure):
    _fields_ = [("dwLowDateTime", wintypes.DWORD), ("dwHighDateTime", wintypes.DWORD)]


_k32 = ctypes.WinDLL("kernel32", use_last_error=True)
_k32.GetFileAttributesW.argtypes = [wintypes.LPCWSTR]
_k32.GetFileAttributesW.restype = wintypes.DWORD
_k32.SetFileAttributesW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD]
_k32.SetFileAttributesW.restype = wintypes.BOOL
_k32.CreateFileW.argtypes = [
    wintypes.LPCWSTR,
    wintypes.DWORD,
    wintypes.DWORD,
    wintypes.LPVOID,
    wintypes.DWORD,
    wintypes.DWORD,
    wintypes.HANDLE,
]
_k32.CreateFileW.restype = wintypes.HANDLE
_k32.CloseHandle.argtypes = [wintypes.HANDLE]
_k32.CloseHandle.restype = wintypes.BOOL
_k32.QueryDosDeviceW.argtypes = [wintypes.LPCWSTR, wintypes.LPWSTR, wintypes.DWORD]
_k32.QueryDosDeviceW.restype = wintypes.DWORD
_k32.GetLogicalDrives.argtypes = []
_k32.GetLogicalDrives.restype = wintypes.DWORD
_k32.GetDriveTypeW.argtypes = [wintypes.LPCWSTR]
_k32.GetDriveTypeW.restype = wintypes.DWORD
_k32.SetFileTime.argtypes = [
    wintypes.HANDLE,
    ctypes.POINTER(FILETIME),
    ctypes.POINTER(FILETIME),
    ctypes.POINTER(FILETIME),
]
_k32.SetFileTime.restype = wintypes.BOOL
INVALID_HANDLE = ctypes.c_void_p(-1).value
DRIVE_REMOVABLE = 2
DRIVE_FIXED = 3
OTHER_TEST_SID = "S-1-5-21-111111111-222222222-333333333-9999"

DAY = 86400
TEMP_MARGIN = 600  # seconds; keeps "just under/over" boundaries away from run jitter

AGENTS = [
    "claude",
    "antigravity",
    "antigravity-ide",
    "antigravity ide",
    "copilot",
    "opencode",
    "hermes",
    "codex",
]


class StopRun(Exception):
    """Whole run must stop (safety check failure)."""


class NotCovered(Exception):
    """A case cannot be run safely here."""


# ---------------------------------------------------------------------------
# Low-level Windows helpers


_RESERVED_NAME_RE = re.compile(
    r"(?i)^(con|prn|aux|nul|(com|lpt)[1-9¹²³])(\.[^.]*)?$"
)


def _needs_ext_path(p: str) -> bool:
    if len(p) >= 240 or any(ord(c) < 32 or ord(c) == 127 for c in p):
        return True
    core = p[4:] if p.startswith("\\\\?\\") else p
    if core.startswith("\\\\"):
        core = core[2:]
    for seg in core.replace("/", "\\").split("\\"):
        if seg and (seg.endswith(".") or seg.endswith(" ")):
            return True
        if seg and _RESERVED_NAME_RE.match(seg):
            return True
    return False


def win_ext(path: str) -> str:
    p = os.fspath(path)
    if p.startswith(EXT):
        return p
    if not os.path.isabs(p):
        p = os.path.abspath(p)
    if not _needs_ext_path(p):
        return p
    if p.startswith("\\\\"):
        return EXT + "UNC\\" + p[2:]
    return EXT + p


def _clear_ro_hs(path: str) -> None:
    ep = win_ext(path)
    attrs = _k32.GetFileAttributesW(ep)
    if attrs == 0xFFFFFFFF:
        return
    new = attrs & ~(0x1 | 0x2 | 0x4)
    if new != attrs:
        _k32.SetFileAttributesW(ep, new)


def remove_tree(path: str | Path) -> None:
    """Remove a sandbox tree without ever following a junction/symlink."""
    if not path:
        return
    ep = win_ext(str(path))
    try:
        st = os.lstat(ep)
    except FileNotFoundError:
        return
    except OSError:
        return
    attrs = getattr(st, "st_file_attributes", 0)
    is_reparse = bool(attrs & FILE_ATTR_REPARSE) or stat.S_ISLNK(st.st_mode)
    if is_reparse:
        if stat.S_ISDIR(st.st_mode) or (attrs & 0x10):
            try:
                os.rmdir(ep)
            except OSError:
                pass
        else:
            try:
                os.unlink(ep)
            except OSError:
                pass
        return
    if stat.S_ISDIR(st.st_mode):
        try:
            with os.scandir(ep) as it:
                children = [e.path for e in it]
        except OSError:
            children = []
        for child in children:
            remove_tree(child)
        _clear_ro_hs(ep)
        try:
            os.rmdir(ep)
        except OSError:
            pass
    else:
        _clear_ro_hs(ep)
        try:
            os.unlink(ep)
        except OSError:
            pass


def path_size(path: str) -> int:
    ep = win_ext(path)
    try:
        st = os.lstat(ep)
    except OSError:
        return 0
    attrs = getattr(st, "st_file_attributes", 0)
    if attrs & FILE_ATTR_REPARSE:
        return 0
    if stat.S_ISDIR(st.st_mode):
        total = 0
        try:
            with os.scandir(ep) as it:
                entries = list(it)
        except OSError:
            return 0
        for e in entries:
            try:
                est = e.stat(follow_symlinks=False)
            except OSError:
                continue
            if getattr(est, "st_file_attributes", 0) & FILE_ATTR_REPARSE:
                continue
            if stat.S_ISDIR(est.st_mode):
                total += path_size(e.path)
            else:
                total += est.st_size
        return total
    return st.st_size


def lock_file(path: str) -> int:
    h = _k32.CreateFileW(
        win_ext(path),
        0x80000000,  # GENERIC_READ
        0,  # no sharing: delete/open by others fails
        None,
        3,  # OPEN_EXISTING
        0x80,  # FILE_ATTRIBUTE_NORMAL
        None,
    )
    if h == INVALID_HANDLE or h in (0, None):
        err = ctypes.get_last_error()
        raise OSError(f"cannot lock {path!r} (winerror {err})")
    return int(h)


def set_link_mtime(path: str | Path, mtime: float) -> None:
    """Set a reparse point's own last-write time without following the link."""
    h = _k32.CreateFileW(
        win_ext(path),
        0x0100,  # FILE_WRITE_ATTRIBUTES
        0x7,  # FILE_SHARE_READ | WRITE | DELETE
        None,
        3,  # OPEN_EXISTING
        0x02200000,  # FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT
        None,
    )
    if h == INVALID_HANDLE or h in (0, None):
        err = ctypes.get_last_error()
        raise OSError(f"cannot open link {path!r} (winerror {err})")
    try:
        ticks = int(round((mtime + 11644473600) * 10000000))
        ft = FILETIME(ticks & 0xFFFFFFFF, (ticks >> 32) & 0xFFFFFFFF)
        if not _k32.SetFileTime(h, None, None, ctypes.byref(ft)):
            err = ctypes.get_last_error()
            raise OSError(f"cannot set link mtime {path!r} (winerror {err})")
    finally:
        _k32.CloseHandle(h)


def close_handle(h: int) -> None:
    try:
        _k32.CloseHandle(h)
    except Exception:
        pass


def is_path_inside(path: str, root: str) -> bool:
    try:
        p = ntpath.normpath(path)
        r = ntpath.normpath(root)
    except Exception:
        return False
    if not ntpath.isabs(p) or not ntpath.isabs(r):
        return False
    # resolve drive-relative / extended prefix in the lexical check
    if p.startswith(EXT):
        p = p[4:]
    if p.startswith("\\\\?\\UNC\\"):
        p = "\\\\" + p[8:]
    pl = p.lower().replace("/", "\\").rstrip("\\")
    rl = r.lower().replace("/", "\\").rstrip("\\")
    if not rl:
        return False
    return pl == rl or pl.startswith(rl + "\\")


def read_bytes(path: str) -> bytes:
    with open(win_ext(path), "rb") as f:
        return f.read()


_USER_SID_CACHE: str | None = None


def get_current_user_sid() -> str:
    """Return the current Windows user SID (e.g. S-1-5-21-...) via advapi32."""
    global _USER_SID_CACHE
    if _USER_SID_CACHE is not None:
        return _USER_SID_CACHE
    adv = ctypes.WinDLL("advapi32", use_last_error=True)
    adv.OpenProcessToken.argtypes = [
        wintypes.HANDLE,
        wintypes.DWORD,
        ctypes.POINTER(wintypes.HANDLE),
    ]
    adv.OpenProcessToken.restype = wintypes.BOOL
    adv.GetTokenInformation.argtypes = [
        wintypes.HANDLE,
        wintypes.DWORD,
        wintypes.LPVOID,
        wintypes.DWORD,
        ctypes.POINTER(wintypes.DWORD),
    ]
    adv.GetTokenInformation.restype = wintypes.BOOL
    adv.ConvertSidToStringSidW.argtypes = [wintypes.LPVOID, ctypes.POINTER(wintypes.LPWSTR)]
    adv.ConvertSidToStringSidW.restype = wintypes.BOOL
    _k32.GetCurrentProcess.argtypes = []
    _k32.GetCurrentProcess.restype = wintypes.HANDLE
    _k32.LocalFree.argtypes = [wintypes.HLOCAL]
    _k32.LocalFree.restype = wintypes.HLOCAL

    TOKEN_QUERY = 0x0008
    TokenUser = 1
    token = wintypes.HANDLE()
    if not adv.OpenProcessToken(_k32.GetCurrentProcess(), TOKEN_QUERY, ctypes.byref(token)):
        raise OSError(f"OpenProcessToken failed (winerror {ctypes.get_last_error()})")
    try:
        needed = wintypes.DWORD(0)
        adv.GetTokenInformation(token, TokenUser, None, 0, ctypes.byref(needed))
        buf = ctypes.create_string_buffer(needed.value)
        if not adv.GetTokenInformation(token, TokenUser, buf, needed.value, ctypes.byref(needed)):
            raise OSError(f"GetTokenInformation failed (winerror {ctypes.get_last_error()})")
        sid_ptr = ctypes.c_void_p.from_buffer(buf).value
        str_ptr = wintypes.LPWSTR()
        if not adv.ConvertSidToStringSidW(sid_ptr, ctypes.byref(str_ptr)):
            raise OSError(f"ConvertSidToStringSidW failed (winerror {ctypes.get_last_error()})")
        try:
            sid = str_ptr.value
        finally:
            _k32.LocalFree(str_ptr)
    finally:
        close_handle(token.value)
    if not sid or not re.fullmatch(r"S-\d+(?:-\d+)+", sid):
        raise RuntimeError(f"unexpected current user SID: {sid!r}")
    _USER_SID_CACHE = sid
    return sid


def query_dos_device(letter: str) -> str | None:
    """Return the QueryDosDeviceW target string for ``letter:``, or None if unmapped."""
    dev = f"{letter.upper()}:"
    buf = ctypes.create_unicode_buffer(32768)
    n = _k32.QueryDosDeviceW(dev, buf, len(buf))
    if n == 0:
        return None
    return buf.value


def _norm_dos_target(path: str) -> str:
    p = os.path.abspath(path)
    if p.startswith(EXT):
        p = p[4:]
    return ntpath.normpath(p).rstrip("\\").lower()


def verify_subst_target(letter: str, expected_target: str) -> None:
    """Require that ``letter:`` is currently a subst mapping to ``expected_target``."""
    dos = query_dos_device(letter)
    if dos is None:
        raise StopRun(f"drive {letter}: is not mapped via subst")
    if not dos.startswith("\\??\\"):
        raise StopRun(
            f"drive {letter}: is NOT a subst mapping (QueryDosDeviceW={dos!r})"
        )
    actual = _norm_dos_target(dos[4:])
    expected = _norm_dos_target(expected_target)
    if actual != expected:
        raise StopRun(
            f"drive {letter}: subst target mismatch: actual={dos!r} expected='\\??\\{expected_target}'"
        )


def verify_subst_unmapped(letter: str) -> None:
    """Require that ``letter:`` is no longer mapped after subst /D."""
    dos = query_dos_device(letter)
    if dos is not None:
        raise StopRun(
            f"drive {letter}: mapping was NOT removed afterwards (QueryDosDeviceW={dos!r})"
        )


def snapshot_real_recycle_bins(sid: str) -> dict[str, set[str] | None]:
    """Read-only snapshot of entry names in real $Recycle.Bin\\<SID> folders."""
    snap: dict[str, set[str] | None] = {}
    mask = _k32.GetLogicalDrives()
    for idx in range(26):
        if not (mask & (1 << idx)):
            continue
        letter = chr(ord("A") + idx)
        # Skip any subst-mapped drive (e.g. from another process or stale test).
        dos = query_dos_device(letter)
        if dos and dos.startswith("\\??\\"):
            continue
        root = f"{letter}:\\"
        dtype = _k32.GetDriveTypeW(root)
        if dtype not in (DRIVE_FIXED, DRIVE_REMOVABLE):
            continue
        rb = f"{letter}:\\$Recycle.Bin\\{sid}"
        if not os.path.exists(win_ext(rb)):
            continue
        try:
            names = set(os.listdir(win_ext(rb)))
            snap[rb] = names
        except OSError:
            snap[rb] = None
    return snap


def verify_real_recycle_bins_intact(before: dict[str, set[str] | None]) -> list[str]:
    """Return loud error messages if any entry disappeared from a real recycle bin."""
    problems: list[str] = []
    for rb, old_names in before.items():
        if old_names is None:
            continue
        if not os.path.exists(win_ext(rb)):
            if old_names:
                problems.append(
                    f"REAL RECYCLE BIN MISSING: {rb} had {len(old_names)} entries before run"
                )
            continue
        try:
            new_names = set(os.listdir(win_ext(rb)))
        except OSError as e:
            problems.append(f"REAL RECYCLE BIN UNREADABLE AFTER RUN: {rb} ({e})")
            continue
        missing = sorted(old_names - new_names)
        if missing:
            problems.append(
                f"REAL RECYCLE BIN LOST {len(missing)} ENTRY(IES) in {rb}: "
                f"before={len(old_names)} after={len(new_names)} missing={missing[:20]!r}"
            )
    return problems


# ---------------------------------------------------------------------------
# Manifest and sandbox builder


@dataclass
class Entry:
    size: int
    kind: str
    group: str
    path: str  # manifest path (may include "..", control chars, subst drive)


class Builder:
    def __init__(self, sandbox: str, now: float, ctx: dict | None = None):
        self.sb = os.path.abspath(sandbox)
        self.now = now
        self.ctx = ctx or {}
        self.user = Path(self.sb) / "user"
        self.local = self.user / "AppData" / "Local"
        self.roaming = self.user / "AppData" / "Roaming"
        self.temp = Path(self.sb) / "temp"
        self.tmp = Path(self.sb) / "tmp"
        self.script = Path(self.sb) / "script"
        self.outside = Path(self.sb) / "outside"
        self.programdata = Path(self.sb) / "ProgramData"
        for d in (
            self.sb,
            self.user,
            self.local,
            self.roaming,
            self.temp,
            self.tmp,
            self.script,
            self.outside,
            self.programdata,
        ):
            os.makedirs(win_ext(d), exist_ok=True)
        self.entries: list[Entry] = []
        self._dir_times: dict[str, float] = {}
        self._locks: list[int] = []

    # age helpers
    def age_old(self, days: float) -> float:
        return self.now - days * DAY - TEMP_MARGIN

    def age_new(self, days: float) -> float:
        return self.now - days * DAY + TEMP_MARGIN

    def _attrs(self, path: str, hidden: bool, system: bool, readonly: bool) -> None:
        if not (hidden or system or readonly):
            return
        ep = win_ext(path)
        attrs = _k32.GetFileAttributesW(ep)
        if attrs == 0xFFFFFFFF:
            raise OSError(f"cannot read attributes of {path}")
        new = attrs
        if hidden:
            new |= 0x2
        if system:
            new |= 0x4
        if readonly:
            new |= 0x1
        if not _k32.SetFileAttributesW(ep, new):
            raise OSError(f"cannot set attributes of {path} (winerror {ctypes.get_last_error()})")

    def set_attrs(
        self, path: str, *, hidden: bool = False, system: bool = False, readonly: bool = False
    ) -> None:
        self._attrs(path, hidden, system, readonly)

    def write_file(
        self,
        path: str | Path,
        data: bytes = b"",
        *,
        mtime: float | None = None,
        hidden: bool = False,
        system: bool = False,
        readonly: bool = False,
    ) -> str:
        path = os.fspath(path)
        parent = os.path.dirname(path)
        if parent:
            os.makedirs(win_ext(parent), exist_ok=True)
        with open(win_ext(path), "wb") as f:
            f.write(data)
        if mtime is not None:
            os.utime(win_ext(path), (mtime, mtime))
        self._attrs(path, hidden, system, readonly)
        return path

    def make_dir(self, path: str | Path, *, mtime: float | None = None) -> str:
        path = os.fspath(path)
        os.makedirs(win_ext(path), exist_ok=True)
        if mtime is not None:
            self._dir_times[path] = mtime
        return path

    def lock(self, path: str | Path) -> int:
        h = lock_file(os.fspath(path))
        self._locks.append(h)
        return h

    def junction(self, link: str | Path, target: str | Path) -> None:
        link = os.fspath(link)
        target = os.fspath(target)
        if not is_path_inside(target, self.sb):
            raise RuntimeError(f"junction target outside sandbox: {target}")
        if not os.path.isdir(win_ext(target)):
            raise RuntimeError(f"junction target missing: {target}")
        parent = os.path.dirname(link)
        if parent:
            os.makedirs(win_ext(parent), exist_ok=True)
        import _winapi

        _winapi.CreateJunction(target, link)
        if not os.path.exists(win_ext(link)):
            raise OSError(f"junction was not created: {link}")

    def add(
        self,
        path: str | Path,
        kind: str,
        group: str,
        *,
        raw: str | Path | None = None,
        size: int | None = None,
    ) -> Entry:
        if kind not in ("file", "dir"):
            raise ValueError(kind)
        path_s = os.fspath(path)
        if size is None:
            size = path_size(path_s)
        mp = os.fspath(raw) if raw is not None else path_s
        e = Entry(int(size), kind, str(group), mp)
        self.entries.append(e)
        return e

    def finish(self) -> None:
        # apply recorded directory mtimes after all children exist
        for p, m in sorted(self._dir_times.items(), key=lambda kv: len(kv[0]), reverse=True):
            try:
                os.utime(win_ext(p), (m, m))
            except OSError:
                pass

    def release_locks(self) -> None:
        for h in self._locks:
            close_handle(h)
        self._locks = []


def write_manifest(path: str, entries: list[Entry]) -> None:
    lines = []
    for e in entries:
        if "\t" in e.path or "\r" in e.path or "\n" in e.path:
            raise RuntimeError(f"manifest path contains a delimiter: {e.path!r}")
        lines.append(f"{e.size}\t{e.kind}\t{e.group}\t{e.path}\r\n")
    with open(path, "wb") as f:
        f.write("".join(lines).encode("utf-8"))


def verify_manifest_safety(
    entries: list[Entry],
    sandbox: str,
    *,
    subst_letter: str | None = None,
    subst_target: str | None = None,
    require_subst_prefix: bool = False,
) -> None:
    """Every manifest path must resolve inside this sandbox."""
    if subst_target and not is_path_inside(subst_target, sandbox):
        raise StopRun(f"subst target is outside sandbox: {subst_target}")
    if subst_letter and subst_target:
        verify_subst_target(subst_letter, subst_target)
    for i, e in enumerate(entries, 1):
        raw = e.path
        mapped = raw
        uses_subst = (
            subst_letter is not None
            and len(raw) >= 2
            and raw[0].upper() == subst_letter.upper()
            and raw[1] == ":"
        )
        if require_subst_prefix and not uses_subst:
            raise StopRun(
                f"trash manifest entry {i} does not start with mapped drive {subst_letter}:\\: {raw!r}"
            )
        if uses_subst:
            rest = raw[2:]
            if not rest or rest[0] not in ("\\", "/"):
                raise StopRun(f"manifest entry {i} uses drive letter without root: {raw!r}")
            mapped = subst_target + rest
        if not ntpath.isabs(mapped):
            raise StopRun(f"manifest entry {i} is not absolute: {raw!r}")
        norm = ntpath.normpath(mapped)
        if not is_path_inside(norm, sandbox):
            raise StopRun(
                f"manifest entry {i} resolves outside sandbox: {raw!r} -> {norm!r} (sandbox {sandbox!r})"
            )
        # Also reject a path that names the sandbox root itself.
        if ntpath.normcase(norm.rstrip("\\")) == ntpath.normcase(os.path.abspath(sandbox).rstrip("\\")):
            raise StopRun(f"manifest entry {i} points at the sandbox root: {raw!r}")


# ---------------------------------------------------------------------------
# Case definitions


@dataclass
class CaseDef:
    name: str
    group: str
    module: str
    build: Callable[[Builder], dict]
    use_subst: bool = False
    explicit: str | None = None  # explicit expected-difference validator name
    subst_subdir: str = "drive_target"
    entry_point: str = "clean"
    stdin_data: bytes | None = None
    is_trash: bool = False


def _add_file(b: Builder, path: str, group: str, data: bytes = b"data", **kw) -> str:
    b.write_file(path, data, **kw)
    b.add(path, "file", group)
    return path


def _add_dir(b: Builder, path: str, group: str, **kw) -> str:
    b.make_dir(path, **kw)
    b.add(path, "dir", group)
    return path


# --- Group 2 (group_system.bat) -------------------------------------------


def build_g2_allowed_temp(b: Builder) -> dict:
    g = "2"
    old = b.age_old(7)
    # env TEMP root
    _add_dir(b, b.temp / "temp_dir", g, mtime=old)
    b.write_file(b.temp / "temp_dir" / "inside.txt", b"temp dir", mtime=old)
    _add_file(b, b.temp / "temp_file.log", g, b"temp file", mtime=old)
    # env TMP root
    _add_file(b, b.tmp / "tmp_file.tmp", g, b"tmp file", mtime=old)
    # profile AppData\Local\Temp
    pt = b.local / "Temp"
    _add_file(b, pt / "profile_temp_file.log", g, b"profile temp file", mtime=old)
    # CrashDumps
    cd = b.local / "CrashDumps"
    _add_file(b, cd / "crash.dmp", g, b"crash", mtime=old)
    # Recent .lnk
    rec = b.roaming / "Microsoft" / "Windows" / "Recent"
    b.make_dir(rec)
    _add_file(b, rec / "recent.lnk", g, b"lnk")
    # AutomaticDestinations
    auto = rec / "AutomaticDestinations"
    b.make_dir(auto)
    _add_file(b, auto / "a1b2c3.automaticDestinations-ms", g, b"auto")
    # Office Recent .lnk / .url
    off = b.roaming / "Microsoft" / "Office" / "Recent"
    b.make_dir(off)
    _add_file(b, off / "office.lnk", g, b"lnk")
    _add_file(b, off / "office.url", g, b"url")
    # Explorer icon/thumb cache
    exp = b.local / "Microsoft" / "Windows" / "Explorer"
    b.make_dir(exp)
    _add_file(b, exp / "thumbcache_1.db", g, b"thumb")
    _add_file(b, exp / "iconcache_2.db", g, b"icon")
    # WER ReportArchive (file) and ReportQueue (dir)
    wer_ra = b.local / "Microsoft" / "Windows" / "WER" / "ReportArchive"
    b.make_dir(wer_ra)
    _add_file(b, wer_ra / "wer_file.log", g, b"wer", mtime=old)
    wer_rq = b.local / "Microsoft" / "Windows" / "WER" / "ReportQueue"
    _add_dir(b, wer_rq / "wer_dir", g, mtime=old)
    b.write_file(wer_rq / "wer_dir" / "inside.txt", b"wer", mtime=old)
    # D3DSCache
    d3d = b.local / "D3DSCache"
    _add_file(b, d3d / "d3d_file.log", g, b"d3d", mtime=old)
    # Special names, read-only and hidden files in TEMP
    spec_dir = b.temp / "thư mục & ! % ^ ( )"
    _add_dir(b, spec_dir, g, mtime=old)
    b.write_file(spec_dir / "bên trong & ( ) .txt", b"special", mtime=old)
    _add_file(b, b.temp / "tệp & ! % ^ ( ) thử.log", g, b"special file", mtime=old)
    _add_file(b, b.temp / "readonly.log", g, b"read only", mtime=old, readonly=True)
    _add_file(b, b.temp / "hidden.log", g, b"hidden", mtime=old, hidden=True)
    return {}


def build_g2_allowed_apps(b: Builder) -> dict:
    g = "2"
    old = b.age_old(7)
    cache_names = [
        "Cache",
        "CachedData",
        "CachedExtensionVSIXs",
        "Code Cache",
        "GPUCache",
        "DawnWebGPUCache",
        "DawnGraphiteCache",
    ]
    for app in ("Code", "Cursor"):
        base = b.roaming / app
        names = cache_names if app == "Code" else ["Cache"]
        for cn in names:
            d = base / cn
            _add_dir(b, d, g)
            b.write_file(d / "blob.bin", b"cache")
    logs = b.roaming / "Code" / "logs"
    _add_file(b, logs / "app.log", g, b"log", mtime=old)
    logs2 = b.roaming / "Cursor" / "logs"
    _add_dir(b, logs2 / "old_dir", g, mtime=old)
    b.write_file(logs2 / "old_dir" / "inside.txt", b"log", mtime=old)
    upd = b.local / "my-updater"
    _add_file(b, upd / "installer.exe", g, b"upd", mtime=old)
    _add_file(b, upd / "update.zip", g, b"upd", mtime=old)
    jb = b.local / "JetBrains" / "PyCharm"
    _add_dir(b, jb / "caches", g)
    b.write_file(jb / "caches" / "x.bin", b"c")
    _add_file(b, jb / "log" / "idea.log", g, b"log", mtime=old)
    return {}


def build_g2_refused(b: Builder) -> dict:
    g = "2"
    old = b.age_old(7)
    new = b.age_new(7)
    _add_file(b, b.outside / "g2_victim.txt", g, b"victim", mtime=old)
    _add_file(b, b.temp / "too_new.log", g, b"new", mtime=new)
    _add_file(b, b.temp / "mới & ! % ^ ( ) .log", g, b"new special", mtime=new)
    b.add(b.temp / "missing_file.log", "file", g, size=0)
    sub = b.temp / "subdir"
    b.make_dir(sub)
    target = b.temp / "dotdot_target.log"
    b.write_file(target, b"dotdot", mtime=old)
    raw = os.path.join(str(b.temp), "subdir", "..", "dotdot_target.log")
    b.add(target, "file", g, raw=raw)
    ctrl = b.temp / ("ctrl_" + chr(0x7F) + "_name.log")
    _add_file(b, ctrl, g, b"ctrl", mtime=old)
    wg = b.user / ".claude" / "old.log"
    _add_file(b, wg, g, b"wrong group", mtime=old)
    kf = b.temp / "kind_file.log"
    b.write_file(kf, b"kind", mtime=old)
    b.add(kf, "dir", g)
    kd = b.temp / "kind_dir"
    b.make_dir(kd, mtime=old)
    b.write_file(kd / "x", b"kind", mtime=old)
    b.add(kd, "file", g)
    auto = b.roaming / "Microsoft" / "Windows" / "Recent" / "AutomaticDestinations"
    b.make_dir(auto)
    qa = auto / "f01b4d95cf55d32a.automaticDestinations-ms"
    _add_file(b, qa, g, b"quick access")
    return {}


def build_g2_long_paths(b: Builder) -> dict:
    g = "2"
    old = b.age_old(7)
    base = str(b.temp)
    name_len = max(160, min(250, 290 - len(base) - 1))
    fname = "l" * (name_len - 4) + ".log"
    long_file = os.path.join(base, fname)
    if len(long_file) <= 260:
        raise RuntimeError("long file path not over 260")
    b.write_file(long_file, b"long", mtime=old)
    b.add(long_file, "file", g)
    dname = "d" * min(250, max(160, 290 - len(base) - 1))
    long_dir = os.path.join(base, dname)
    if len(long_dir) <= 260:
        raise RuntimeError("long dir path not over 260")
    b.make_dir(long_dir, mtime=old)
    b.write_file(os.path.join(long_dir, "child.txt"), b"long child", mtime=old)
    b.add(long_dir, "dir", g)
    # Short allowed dir with very long descendants (exercises delete_record LongP)
    deep = b.temp / "deepdir"
    cur = deep
    for i in range(5):
        cur = os.path.join(cur, f"seg{i}_" + "x" * 55)
        b.make_dir(cur)
    b.write_file(os.path.join(cur, "deep_child_" + "y" * 90 + ".txt"), b"deep", mtime=old)
    b.add(deep, "dir", g, size=12345)
    b.make_dir(deep, mtime=old)
    return {}


# --- Group 3 (group_ai.bat) -----------------------------------------------


def _build_g3_allowed_location(location: str) -> Callable[[Builder], dict]:
    def build(b: Builder) -> dict:
        g = "3"
        old = b.age_old(7)
        for agent in AGENTS:
            if location == "home":
                root = b.user / ("." + agent)
            elif location == "local":
                root = b.local / agent
            else:
                root = b.roaming / agent
            b.make_dir(root)
            cache = root / "cache"
            b.make_dir(cache)
            inner = (
                "con & ! ( ) ệ.txt"
                if (agent == "claude" and location == "home")
                else "cache_child.txt"
            )
            b.write_file(cache / inner, b"cache content")
            b.add(cache, "dir", g)
            log_name = (
                "bản & ! ( ) thử.log"
                if (agent == "claude" and location == "home")
                else "old_agent.log"
            )
            lf = root / log_name
            b.write_file(lf, b"old log", mtime=old)
            b.add(lf, "file", g)
        return {}

    return build


def build_g3_antigravity(b: Builder) -> dict:
    g = "3"
    old = b.age_old(7)
    uuids = [
        "11111111-1111-4111-8111-111111111111",
        "22222222-2222-4222-8222-222222222222",
        "33333333-3333-4333-8333-333333333333",
    ]
    for idx, gname in enumerate(("antigravity", "antigravity-cli", "antigravity-ide")):
        conv = b.user / ".gemini" / gname / "conversations"
        b.make_dir(conv)
        u = uuids[idx]
        main = conv / (u + ".db")
        wal = conv / (u + ".db-wal")
        shm = conv / (u + ".db-shm")
        pb = conv / (u + ".pb")
        for p in (main, wal, shm):
            b.write_file(p, b"sqlite", mtime=old)
        items = [main, wal, shm]
        if idx == 0:
            b.write_file(pb, b"proto", mtime=old)
            items.append(pb)
        for p in items:
            b.add(p, "file", g)
    return {}


def build_g3_age(b: Builder) -> dict:
    g = "3"
    new = b.age_new(7)
    old = b.age_old(7)
    root = b.user / ".claude"
    b.make_dir(root)
    _add_file(b, root / "new.log", g, b"new", mtime=new)
    _add_file(b, root / "old.log", g, b"old", mtime=old)
    cache = root / "cache"
    _add_dir(b, cache, g)
    b.write_file(cache / "new_cache_file.txt", b"cache")  # no age threshold
    proj = root / "projects" / "p"
    b.make_dir(proj)
    _add_file(b, proj / "new.jsonl", g, b"new chat", mtime=new)
    _add_file(b, proj / "old.jsonl", g, b"old chat", mtime=old)
    cx = b.user / ".codex"
    sessions_day = cx / "sessions" / "2025" / "01" / "02"
    b.make_dir(sessions_day)
    _add_file(b, sessions_day / "123.jsonl", g, b"old session", mtime=old)
    _add_file(b, sessions_day / "456.jsonl", g, b"new session", mtime=new)
    old_arch = cx / "archived_sessions" / "old_arch.jsonl"
    b.write_file(old_arch, b"old arch", mtime=old)
    b.add(old_arch, "file", g)
    return {}


def build_g3_refused(b: Builder) -> dict:
    g = "3"
    old = b.age_old(7)
    _add_file(b, b.outside / "g3_victim.txt", g, b"victim", mtime=old)
    root = b.user / ".claude"
    # project folder: an otherwise allowed cache dir containing .git
    cache = root / "cache"
    b.make_dir(cache)
    b.make_dir(cache / ".git")
    b.write_file(cache / ".git" / "HEAD", b"ref: refs/heads/main")
    b.write_file(cache / "data.txt", b"project data")
    b.add(cache, "dir", g)
    # database / config files
    proj = root / "projects" / "p"
    for name, data in (
        ("secret.db", b"db"),
        ("secret.sqlite3", b"db"),
        ("config.json", b"config"),
    ):
        _add_file(b, proj / name, g, data, mtime=old)
    _add_file(b, root / "settings.json", g, b"config", mtime=old)
    cx = b.user / ".codex"
    _add_file(b, cx / "codex-dev.db", g, b"db", mtime=old)
    cx_tmp = cx / "tmp"
    b.make_dir(cx_tmp)
    b.write_file(cx_tmp / "x.tmp", b"x")
    _add_dir(b, cx_tmp, g)
    # wrong kind
    tmp = root / "tmp"
    b.make_dir(tmp)
    b.write_file(tmp / "inside", b"x")
    b.add(tmp, "file", g)
    kindlog = root / "kind.log"
    b.write_file(kindlog, b"kind", mtime=old)
    b.add(kindlog, "dir", g)
    # missing
    b.add(root / "missing.log", "file", g, size=0)
    # ..
    sub = root / "sub"
    b.make_dir(sub)
    target = root / "dotdot.log"
    b.write_file(target, b"dotdot", mtime=old)
    raw = os.path.join(str(root), "sub", "..", "dotdot.log")
    b.add(target, "file", g, raw=raw)
    # control character (DEL) is covered by its own explicit-expectation case
    # wrong group (path belongs to group 2 root)
    _add_file(b, b.temp / "wronggroup.log", g, b"wrong group", mtime=old)
    return {}


def build_g3_sqlite(b: Builder) -> dict:
    g = "3"
    cx = b.user / ".codex"
    b.make_dir(cx)
    sqlite_dir = cx / "sqlite"
    b.make_dir(sqlite_dir)
    # main + sidecars in .codex and .codex\sqlite
    for base, num in ((cx, "10"), (sqlite_dir, "20")):
        main = base / f"logs_{num}.sqlite"
        wal = base / f"logs_{num}.sqlite-wal"
        shm = base / f"logs_{num}.sqlite-shm"
        for p in (main, wal, shm):
            b.write_file(p, b"sqlite")
        for p in (main, wal, shm):
            b.add(p, "file", g)
    # sidecar without main
    orphan = cx / "logs_30.sqlite-wal"
    b.write_file(orphan, b"orphan")
    b.add(orphan, "file", g)
    # sidecar whose main was refused (main is a directory)
    main_dir = sqlite_dir / "logs_40.sqlite"
    b.make_dir(main_dir)
    b.write_file(main_dir / "placeholder", b"not a file")
    b.add(main_dir, "dir", g)
    sidecar = sqlite_dir / "logs_40.sqlite-wal"
    b.write_file(sidecar, b"sidecar refused main")
    b.add(sidecar, "file", g)
    return {}


def build_g3_locked(b: Builder) -> dict:
    g = "3"
    old = b.age_old(7)
    root = b.user / ".claude"
    b.make_dir(root)
    locked = root / "locked.log"
    b.write_file(locked, b"locked file", mtime=old)
    b.lock(locked)
    b.add(locked, "file", g)
    cache = root / "cache"
    b.make_dir(cache)
    b.write_file(cache / "normal.txt", b"normal", mtime=old)
    inside = cache / "locked_inside.txt"
    b.write_file(inside, b"locked inside", mtime=old)
    b.lock(inside)
    b.add(cache, "dir", g)
    _add_file(b, root / "readonly.log", g, b"read only", mtime=old, readonly=True)
    _add_file(b, root / "hidden.log", g, b"hidden", mtime=old, hidden=True)
    return {}


def build_reparse_g3(b: Builder) -> dict:
    g = "3"
    root = b.user / ".claude"
    b.make_dir(root)
    # item itself is a junction (at an allowed cache position)
    t1 = b.user / "jtarget_item"
    b.make_dir(t1)
    b.write_file(t1 / "keep.txt", b"keep1")
    link1 = root / "cache"
    b.junction(link1, t1)
    b.add(link1, "dir", g)
    # junction inside an allowed directory
    tmp = root / "tmp"
    b.make_dir(tmp)
    b.write_file(tmp / "normal.txt", b"normal")
    t2 = b.user / "jtarget_inside"
    b.make_dir(t2)
    b.write_file(t2 / "keep2.txt", b"keep2")
    b.junction(tmp / "link", t2)
    b.add(tmp, "dir", g)
    # junction as a parent of the candidate path
    t3 = b.user / "jtarget_parent"
    b.make_dir(t3)
    c3 = t3 / "cache"
    b.make_dir(c3)
    b.write_file(c3 / "x.txt", b"x")
    b.junction(b.local / "copilot", t3)
    b.add(b.local / "copilot" / "cache", "dir", g)
    return {}


# --- Group 4 (group_zero.bat) ---------------------------------------------


def _g4_roots(b: Builder) -> list[str]:
    return [
        b.temp,
        b.local / "Temp",
        b.user / ".claude" / "cache",
        b.local / "npm-cache" / "_cacache",
    ]


def build_g4_allowed(b: Builder) -> dict:
    g = "4"
    old = b.age_old(1)  # > 24 hours
    roots = _g4_roots(b)
    for r in roots:
        b.make_dir(r)
        _add_file(b, os.path.join(r, "empty_old.tmp"), g, b"", mtime=old)
        _add_dir(b, os.path.join(r, "emptydir_old"), g, mtime=old)
    _add_file(b, b.temp / "trống & ! % ^ ( ) .tmp", g, b"", mtime=old)
    _add_dir(b, b.temp / "thư mục & ! % ^ ( )", g, mtime=old)
    return {"roots": [str(r) for r in roots]}


def build_g4_refused(b: Builder) -> dict:
    g = "4"
    old = b.age_old(1)
    new = b.age_new(1)
    roots = _g4_roots(b)
    for r in roots:
        b.make_dir(r)
    cache = b.user / ".claude" / "cache"
    _add_file(b, b.outside / "g4_victim.tmp", g, b"", mtime=old)
    _add_file(b, cache / "nonempty.bin", g, b"x", mtime=old)
    d = cache / "nonempty_dir"
    b.make_dir(d, mtime=old)
    b.write_file(d / "x.txt", b"x", mtime=old)
    b.add(d, "dir", g)
    outer = cache / "outer_empty"
    inner = outer / "inner_empty"
    b.make_dir(outer, mtime=old)
    b.make_dir(inner, mtime=old)
    b.add(outer, "dir", g)
    b.add(inner, "dir", g)
    _add_file(b, cache / "fresh_file.tmp", g, b"", mtime=new)
    fresh_dir = cache / "fresh_dir"
    b.make_dir(fresh_dir, mtime=new)
    b.add(fresh_dir, "dir", g)
    _add_file(b, cache / "hidden_file.tmp", g, b"", mtime=old, hidden=True)
    hd = cache / "hidden_dir"
    b.make_dir(hd, mtime=old)
    b.set_attrs(hd, hidden=True)
    b.add(hd, "dir", g)
    _add_file(b, cache / ".dotfile", g, b"", mtime=old)
    _add_file(b, cache / "app.lock", g, b"", mtime=old)
    locks = cache / "_locks"
    b.make_dir(locks, mtime=old)
    b.add(locks, "dir", g)
    proj = cache / "proj"
    b.make_dir(proj, mtime=old)
    b.write_file(proj / ".git", b"gitdir: x", mtime=old)
    b.write_file(proj / "data", b"data", mtime=old)
    b.add(proj, "dir", g)
    kf = cache / "kindfile.tmp"
    b.write_file(kf, b"", mtime=old)
    b.add(kf, "dir", g)
    kd = cache / "kinddir"
    b.make_dir(kd, mtime=old)
    b.add(kd, "file", g)
    b.add(cache / "missing.tmp", "file", g, size=0)
    sub = cache / "sub"
    b.make_dir(sub)
    target = cache / "dotdot.tmp"
    b.write_file(target, b"", mtime=old)
    raw = os.path.join(str(cache), "sub", "..", "dotdot.tmp")
    b.add(target, "file", g, raw=raw)
    ctrl = cache / ("ctrl_" + chr(0x7F) + ".tmp")
    _add_file(b, ctrl, g, b"", mtime=old)
    other = b.user / ".claude" / "notroot"
    b.make_dir(other, mtime=old)
    _add_file(b, other / "wronggroup.tmp", g, b"", mtime=old)
    return {"roots": [str(r) for r in roots]}


# --- Group 5 (group_packages.bat) -----------------------------------------


def _g5_roots(b: Builder) -> list[str]:
    L = b.local
    R = b.roaming
    U = b.user
    return [
        L / "npm-cache" / "_cacache",
        R / "npm-cache",
        L / "pnpm" / "store",
        L / "pnpm-cache",
        L / "Microsoft" / "TypeScript",
        L / "node-gyp" / "Cache",
        L / "Yarn" / "Cache",
        U / ".bun" / "install" / "cache",
        L / "pip" / "Cache",
        L / "uv" / "cache",
        L / "pypoetry" / "Cache",
        L / "go-build",
        U / "go" / "pkg" / "mod" / "cache",
        U / ".cargo" / "registry" / "cache",
        U / ".cargo" / "registry" / "src",
        U / ".cargo" / "git" / "db",
        U / ".cargo" / "git" / "checkouts",
        U / ".gradle" / "caches",
        U / ".gradle" / "daemon",
        L / "Composer" / "cache",
        L / "NuGet" / "v3-cache",
    ]


def _build_g5_allowed_slice(start: int, end: int) -> Callable[[Builder], dict]:
    def build(b: Builder) -> dict:
        g = "5"
        roots = _g5_roots(b)[start:end]
        for idx, root in enumerate(roots):
            b.make_dir(root)
            if start == 0 and idx == 0:
                _add_file(
                    b,
                    os.path.join(root, "gói & ! % ^ ( ) việt.bin"),
                    g,
                    b"special package",
                )
                sd = os.path.join(root, "thư mục & ! % ^ ( )")
                b.make_dir(sd)
                b.write_file(os.path.join(sd, "x.txt"), b"x")
                b.add(sd, "dir", g)
            else:
                _add_file(b, os.path.join(root, "pkg.bin"), g, b"package data")
        return {}

    return build


def build_g5_refused(b: Builder) -> dict:
    g = "5"
    old = b.age_old(8)
    root = b.local / "npm-cache" / "_cacache"
    b.make_dir(root)
    _add_file(b, b.outside / "g5_victim.bin", g, b"victim")
    proj = root / "proj"
    b.make_dir(proj)
    b.write_file(proj / ".git", b"gitdir: x")
    b.write_file(proj / "a.bin", b"a")
    b.add(proj, "dir", g)
    for name in ("lock", "app.lock", "data.lck"):
        _add_file(b, root / name, g, b"lock")
    locks = root / "_locks"
    b.make_dir(locks)
    b.add(locks, "dir", g)
    kf = root / "kindfile.bin"
    b.write_file(kf, b"x")
    b.add(kf, "dir", g)
    kd = root / "kinddir"
    b.make_dir(kd)
    b.write_file(kd / "x", b"x")
    b.add(kd, "file", g)
    _add_file(b, b.user / ".claude" / "old.log", g, b"wrong group", mtime=old)
    b.add(root / "missing.bin", "file", g, size=0)
    sub = root / "sub"
    b.make_dir(sub)
    target = root / "dotdot.bin"
    b.write_file(target, b"dotdot")
    raw = os.path.join(str(root), "sub", "..", "dotdot.bin")
    b.add(target, "file", g, raw=raw)
    ctrl = root / ("ctrl_" + chr(0x7F) + ".bin")
    _add_file(b, ctrl, g, b"ctrl")
    return {}


# --- Groups 6 and 7 (group_trash.bat) -------------------------------------


def _trash_paths(b: Builder, sid: str | None = None) -> tuple[str, str]:
    """Return (phys_sid_dir, drive_sid_dir) for a subst-backed recycle bin."""
    letter = b.ctx["drive_letter"]
    use_sid = sid or get_current_user_sid()
    drive_root = os.path.join(b.sb, "trash_drive")
    phys = os.path.join(drive_root, "$Recycle.Bin", use_sid)
    raw = f"{letter}:\\$Recycle.Bin\\{use_sid}"
    b.make_dir(phys)
    return phys, raw


def _trash_add_file(
    b: Builder,
    phys_dir: str,
    raw_dir: str,
    name: str,
    group: str,
    data: bytes = b"trash",
    **kw,
) -> tuple[str, str]:
    phys = os.path.join(phys_dir, name)
    raw = f"{raw_dir}\\{name}"
    b.write_file(phys, data, **kw)
    b.add(phys, "file", group, raw=raw)
    return phys, raw


def _trash_add_dir(
    b: Builder,
    phys_dir: str,
    raw_dir: str,
    name: str,
    group: str,
    files: dict[str, bytes] | None = None,
    *,
    dir_attrs: dict | None = None,
) -> tuple[str, str]:
    phys = os.path.join(phys_dir, name)
    raw = f"{raw_dir}\\{name}"
    b.make_dir(phys)
    if files:
        for fname, fdata in files.items():
            b.write_file(os.path.join(phys, fname), fdata)
    if dir_attrs:
        b.set_attrs(phys, **dir_attrs)
    b.add(phys, "dir", group, raw=raw)
    return phys, raw


def _trash_add_companion(
    b: Builder,
    phys_dir: str,
    name: str,
    data: bytes = b"metadata",
    **kw,
) -> str:
    return b.write_file(os.path.join(phys_dir, name), data, **kw)


def build_g6_basic(b: Builder) -> dict:
    g = "6"
    phys, raw = _trash_paths(b)
    # file + $I companion
    _trash_add_file(b, phys, raw, "$Rfile.txt", g, b"file payload")
    _trash_add_companion(b, phys, "$Ifile.txt", b"meta file")
    # folder + $I companion
    _trash_add_dir(b, phys, raw, "$Rdir", g, {"inside.txt": b"dir payload"})
    _trash_add_companion(b, phys, "$Idir", b"meta dir")
    # $R without $I (file and folder)
    _trash_add_file(b, phys, raw, "$Rno_i.txt", g, b"no companion")
    _trash_add_dir(b, phys, raw, "$Rdir_no_i", g, {"child.txt": b"dir no companion"})
    # $I without $R (listed as its own item -> deleted)
    _trash_add_file(b, phys, raw, "$Iorphan.txt", g, b"orphan meta")
    # lower-case $r/$i names (file and folder)
    _trash_add_file(b, phys, raw, "$rlower.txt", g, b"lower file")
    _trash_add_companion(b, phys, "$ilower.txt", b"lower meta")
    _trash_add_dir(b, phys, raw, "$rlowerdir", g, {"x.txt": b"lower dir"})
    _trash_add_companion(b, phys, "$ilowerdir", b"lower dir meta")
    # name not starting with $R (file deleted; unrelated $Iplain.txt stays)
    _trash_add_file(b, phys, raw, "plain.txt", g, b"plain name")
    _trash_add_companion(b, phys, "$Iplain.txt", b"should stay")
    # missing item (skipped)
    miss_phys = os.path.join(phys, "$Rmissing.txt")
    miss_raw = f"{raw}\\$Rmissing.txt"
    b.add(miss_phys, "file", g, raw=miss_raw, size=0)
    return {}


def build_g6_i_edge(b: Builder) -> dict:
    g = "6"
    phys, raw = _trash_paths(b)
    # $I that is locked ($R deleted, locked $I stays)
    _trash_add_file(b, phys, raw, "$Rlock_i.txt", g, b"r with locked i")
    li = _trash_add_companion(b, phys, "$Ilock_i.txt", b"locked meta")
    b.lock(li)
    # $I that is a folder ($R deleted, folder $I stays)
    _trash_add_file(b, phys, raw, "$Rdir_i.txt", g, b"r with dir i")
    di = os.path.join(phys, "$Idir_i.txt")
    b.make_dir(di)
    b.write_file(os.path.join(di, "keep.txt"), b"keep")
    # $I that is a link/junction ($R deleted, junction $I and target stay)
    _trash_add_file(b, phys, raw, "$Rlink_i.txt", g, b"r with link i")
    tgt = os.path.join(b.sb, "jtarget_i")
    b.make_dir(tgt)
    b.write_file(os.path.join(tgt, "keep.txt"), b"keep target")
    b.junction(os.path.join(phys, "$Ilink_i.txt"), tgt)
    return {}


def build_g6_refused(b: Builder) -> dict:
    g = "6"
    letter = b.ctx["drive_letter"]
    phys, raw = _trash_paths(b)
    # desktop.ini
    _trash_add_file(b, phys, raw, "desktop.ini", g, b"[.ShellClassInfo]")
    # project folders in group 6 (must be refused)
    _trash_add_dir(b, phys, raw, "$Rproj_git", g, {".git/HEAD": b"ref: refs/heads/main", "a.txt": b"a"})
    _trash_add_companion(b, phys, "$Iproj_git", b"meta proj git")
    _trash_add_dir(b, phys, raw, "$Rproj_pkg", g, {"package.json": b"{}", "index.js": b"console.log(1)"})
    _trash_add_companion(b, phys, "$Iproj_pkg", b"meta proj pkg")
    # another SID's folder
    other_phys, other_raw = _trash_paths(b, OTHER_TEST_SID)
    _trash_add_file(b, other_phys, other_raw, "$Rother_sid.txt", g, b"other sid")
    _trash_add_companion(b, other_phys, "$Iother_sid.txt", b"other sid meta")
    # item one level too deep
    sub_phys = os.path.join(phys, "sub")
    sub_raw = f"{raw}\\sub"
    b.make_dir(sub_phys)
    _trash_add_file(b, sub_phys, sub_raw, "$Rdeep_item.txt", g, b"too deep")
    # path outside $Recycle.Bin (still on mapped subst drive inside sandbox)
    ext_phys = os.path.join(b.sb, "trash_drive", "outside")
    ext_raw = f"{letter}:\\outside"
    b.make_dir(ext_phys)
    _trash_add_file(b, ext_phys, ext_raw, "$Rext.txt", g, b"outside recycle bin")
    return {}


def build_g6_links(b: Builder) -> dict:
    g = "6"
    phys, raw = _trash_paths(b)
    # item itself is a junction
    t1 = os.path.join(b.sb, "jtarget_g6_item")
    b.make_dir(t1)
    b.write_file(os.path.join(t1, "keep1.txt"), b"keep1")
    link1 = os.path.join(phys, "$Rlink_item")
    b.junction(link1, t1)
    b.add(link1, "dir", g, raw=f"{raw}\\$Rlink_item")
    _trash_add_companion(b, phys, "$Ilink_item", b"meta link item")
    # folder containing a junction
    d2 = os.path.join(phys, "$Rdir_with_link")
    b.make_dir(d2)
    b.write_file(os.path.join(d2, "normal.txt"), b"normal")
    t2 = os.path.join(b.sb, "jtarget_g6_inside")
    b.make_dir(t2)
    b.write_file(os.path.join(t2, "keep2.txt"), b"keep2")
    b.junction(os.path.join(d2, "inner_link"), t2)
    b.add(d2, "dir", g, raw=f"{raw}\\$Rdir_with_link")
    _trash_add_companion(b, phys, "$Idir_with_link", b"meta dir with link")
    return {}


def build_g6_sid_link(b: Builder) -> dict:
    g = "6"
    letter = b.ctx["drive_letter"]
    sid = get_current_user_sid()
    rb_parent = os.path.join(b.sb, "trash_drive", "$Recycle.Bin")
    b.make_dir(rb_parent)
    target = os.path.join(b.sb, "trash_sid_target")
    b.make_dir(target)
    victim = os.path.join(target, "$Rsid_victim.txt")
    b.write_file(victim, b"must stay")
    b.write_file(os.path.join(target, "$Isid_victim.txt"), b"meta must stay")
    sid_link = os.path.join(rb_parent, sid)
    b.junction(sid_link, target)
    b.add(victim, "file", g, raw=f"{letter}:\\$Recycle.Bin\\{sid}\\$Rsid_victim.txt")
    return {}


def build_g6_attributes(b: Builder) -> dict:
    g = "6"
    phys, raw = _trash_paths(b)
    for tag, kw in ATTR_COMBOS:
        _trash_add_file(b, phys, raw, f"$Rattr_{tag}_f.bin", g, b"attr file", **kw)
        _trash_add_companion(b, phys, f"$Iattr_{tag}_f.bin", b"attr meta f", **kw)
        _trash_add_dir(
            b,
            phys,
            raw,
            f"$Rattr_{tag}_d",
            g,
            {"child.txt": b"attr dir"},
            dir_attrs=kw,
        )
        _trash_add_companion(b, phys, f"$Iattr_{tag}_d", b"attr meta d", **kw)
    return {}


def build_g6_locked(b: Builder) -> dict:
    g = "6"
    phys, raw = _trash_paths(b)
    lf, _ = _trash_add_file(b, phys, raw, "$Rlocked.txt", g, b"locked file")
    b.lock(lf)
    _trash_add_companion(b, phys, "$Ilocked.txt", b"meta locked file")
    ld, _ = _trash_add_dir(
        b,
        phys,
        raw,
        "$Rlocked_dir",
        g,
        {"normal.txt": b"normal", "locked_inside.txt": b"locked inside"},
    )
    b.lock(os.path.join(ld, "locked_inside.txt"))
    _trash_add_companion(b, phys, "$Ilocked_dir", b"meta locked dir")
    return {}


def build_g6_special_names(b: Builder) -> dict:
    g = "6"
    phys, raw = _trash_paths(b)
    f_rest = " & ! % ^ ( ) việt nam.txt"
    _trash_add_file(b, phys, raw, "$R" + f_rest, g, b"special file")
    _trash_add_companion(b, phys, "$I" + f_rest, b"special file meta")
    d_rest = " thư mục & ! % ^ ( )"
    _trash_add_dir(b, phys, raw, "$R" + d_rest, g, {"con & ( ).txt": b"special dir"})
    _trash_add_companion(b, phys, "$I" + d_rest, b"special dir meta")
    return {}


def build_g6_path_limits(b: Builder) -> dict:
    g = "6"
    phys, raw = _trash_paths(b)
    for target in (257, 258, 259, 260, 261):
        fname = _name_for_path_length(raw, target, f"$Rlim{target}_", ".txt")
        iname = "$I" + fname[2:]
        if len(f"{raw}\\{fname}") != target:
            raise RuntimeError(f"bad trash file length {len(raw) + 1 + len(fname)} != {target}")
        _trash_add_file(b, phys, raw, fname, g, b"limit file")
        _trash_add_companion(b, phys, iname, b"limit meta f")
    for target in (257, 258, 259, 260, 261):
        dname = _name_for_path_length(raw, target, f"$Rdir{target}_")
        iname = "$I" + dname[2:]
        if len(f"{raw}\\{dname}") != target:
            raise RuntimeError(f"bad trash dir length {len(raw) + 1 + len(dname)} != {target}")
        _trash_add_dir(b, phys, raw, dname, g, {"c.txt": b"limit dir"})
        _trash_add_companion(b, phys, iname, b"limit meta d")
    # Short folder with deeper descendants > 260
    deep_phys = os.path.join(phys, "$Rdeep_g6")
    deep_raw = f"{raw}\\$Rdeep_g6"
    cur = deep_phys
    for i in range(5):
        cur = os.path.join(cur, f"seg{i}_" + "z" * 45)
        b.make_dir(cur)
    deep_file = os.path.join(cur, "deep_child_" + "w" * 70 + ".txt")
    rel_deep = os.path.relpath(deep_file, deep_phys)
    if len(f"{deep_raw}\\{rel_deep}") <= 260:
        raise RuntimeError(f"deep trash file not over 260: {len(deep_raw) + 1 + len(rel_deep)}")
    b.write_file(deep_file, b"deep trash")
    b.add(deep_phys, "dir", g, raw=deep_raw)
    _trash_add_companion(b, phys, "$Ideep_g6", b"deep meta")
    return {}


def build_g6_unwritable_result(b: Builder) -> dict:
    g = "6"
    phys, raw = _trash_paths(b)
    _trash_add_file(b, phys, raw, "$Runw_a.txt", g, b"a")
    _trash_add_companion(b, phys, "$Iunw_a.txt", b"meta a")
    _trash_add_file(b, phys, raw, "$Runw_b.txt", g, b"b")
    _trash_add_companion(b, phys, "$Iunw_b.txt", b"meta b")
    return {
        "hook_after_begin": 'if defined CLEANUP_REPORT_RUN_DIR mkdir "%CLEANUP_REPORT_RUN_DIR%\\ket-qua-xoa.txt" 2>nul'
    }


def build_g6_many_items(b: Builder) -> dict:
    g = "6"
    phys, raw = _trash_paths(b)
    for i in range(30):
        _trash_add_file(b, phys, raw, f"$Rmany_{i:02d}.txt", g, b"many with i")
        _trash_add_companion(b, phys, f"$Imany_{i:02d}.txt", b"meta many")
    for i in range(30):
        _trash_add_file(b, phys, raw, f"$Rsolo_{i:02d}.txt", g, b"many solo")
    _trash_add_file(b, phys, raw, "desktop.ini", g, b"ini")
    _trash_add_dir(b, phys, raw, "$Rmany_proj", g, {".git/HEAD": b"ref: refs/heads/main"})
    other_phys, other_raw = _trash_paths(b, OTHER_TEST_SID)
    _trash_add_file(b, other_phys, other_raw, "$Rmany_other.txt", g, b"other")
    return {}


def build_g6_ignores_g7(b: Builder) -> dict:
    phys, raw = _trash_paths(b)
    _trash_add_file(b, phys, raw, "$Rg6.txt", "6", b"g6 item")
    _trash_add_companion(b, phys, "$Ig6.txt", b"g6 meta")
    _trash_add_dir(b, phys, raw, "$Rg7_proj", "7", {".git/HEAD": b"ref: refs/heads/main", "src.py": b"print(1)"})
    _trash_add_companion(b, phys, "$Ig7_proj", b"g7 meta")
    return {}


def build_g7_xoa(b: Builder) -> dict:
    g = "7"
    phys, raw = _trash_paths(b)
    _trash_add_dir(b, phys, raw, "$Rproj_git", g, {".git/HEAD": b"ref: refs/heads/main", "app.py": b"ok"})
    _trash_add_companion(b, phys, "$Iproj_git", b"meta git")
    _trash_add_dir(b, phys, raw, "$Rproj_pkg", g, {"package.json": b"{}", "index.js": b"ok"})
    _trash_add_companion(b, phys, "$Iproj_pkg", b"meta pkg")
    # non-project folder in group 7 -> refused
    _trash_add_dir(b, phys, raw, "$Rnonproj", g, {"notes.txt": b"not a project"})
    _trash_add_companion(b, phys, "$Inonproj", b"meta nonproj")
    # file in group 7 -> refused
    _trash_add_file(b, phys, raw, "$Rfile.txt", g, b"file in g7")
    _trash_add_companion(b, phys, "$Ifile.txt", b"meta file")
    return {}


def build_g7_confirm_cancel(b: Builder) -> dict:
    g = "7"
    phys, raw = _trash_paths(b)
    _trash_add_dir(b, phys, raw, "$Rproj_git", g, {".git/HEAD": b"ref: refs/heads/main", "app.py": b"stay"})
    _trash_add_companion(b, phys, "$Iproj_git", b"meta git stay")
    return {}


def build_running_g3(b: Builder) -> dict:
    g = "3"
    old = b.age_old(7)
    for agent in ("claude", "codex"):
        root = b.user / ("." + agent)
        b.make_dir(root)
        cache = root / "cache"
        b.make_dir(cache)
        b.write_file(cache / "x.txt", b"x")
        b.add(cache, "dir", g)
        lf = root / "old.log"
        b.write_file(lf, b"old", mtime=old)
        b.add(lf, "file", g)
    return {"extra_env": {"CLEANUP_TEST_FORCE_RUNNING": "1"}}


def build_empty_manifest(b: Builder) -> dict:
    return {}


def build_unwritable_result(b: Builder) -> dict:
    g = "2"
    old = b.age_old(7)
    new = b.age_new(7)
    _add_file(b, b.temp / "old_file.log", g, b"old", mtime=old)
    _add_file(b, b.temp / "new_file.log", g, b"new", mtime=new)
    return {
        "hook_after_begin": 'if defined CLEANUP_REPORT_RUN_DIR mkdir "%CLEANUP_REPORT_RUN_DIR%\\ket-qua-xoa.txt" 2>nul'
    }


def build_drive_root(b: Builder) -> dict:
    g = "2"
    letter = b.ctx["drive_letter"]
    target = os.path.join(b.sb, "drive_target")
    b.make_dir(target)
    b.write_file(os.path.join(target, "victim.txt"), b"victim", mtime=b.age_old(7))
    b.add(target, "dir", g, raw=f"{letter}:\\")
    return {}


ATTR_COMBOS: list[tuple[str, dict]] = [
    ("R", {"readonly": True}),
    ("H", {"hidden": True}),
    ("S", {"system": True}),
    ("RH", {"readonly": True, "hidden": True}),
    ("RS", {"readonly": True, "system": True}),
    ("HS", {"hidden": True, "system": True}),
    ("RHS", {"readonly": True, "hidden": True, "system": True}),
]


def build_g2_attributes(b: Builder) -> dict:
    g = "2"
    old = b.age_old(7)
    for tag, kw in ATTR_COMBOS:
        f = b.temp / f"attr_{tag}_file.bin"
        b.write_file(f, b"attr file", mtime=old, **kw)
        b.add(f, "file", g)
        d = b.temp / f"attr_{tag}_dir"
        b.make_dir(d, mtime=old)
        b.set_attrs(d, **kw)
        b.add(d, "dir", g)
    return {}


def build_g4_attributes(b: Builder) -> dict:
    g = "4"
    old = b.age_old(1)
    cache = b.user / ".claude" / "cache"
    b.make_dir(cache)
    for tag, kw in ATTR_COMBOS:
        f = cache / f"attr_{tag}_empty.tmp"
        b.write_file(f, b"", mtime=old, **kw)
        b.add(f, "file", g)
        d = cache / f"attr_{tag}_edir"
        b.make_dir(d, mtime=old)
        b.set_attrs(d, **kw)
        b.add(d, "dir", g)
    return {"roots": [str(cache)]}


def build_g2_trailing_names(b: Builder) -> dict:
    g = "2"
    old = b.age_old(7)
    for suffix in (".", " "):
        f = b.temp / f"trail_file{suffix}"
        b.write_file(f, b"trailing file", mtime=old)
        b.add(f, "file", g)
        d = b.temp / f"trail_dir{suffix}"
        b.make_dir(d, mtime=old)
        b.add(d, "dir", g)
    return {}


def build_g4_trailing_names(b: Builder) -> dict:
    g = "4"
    old = b.age_old(1)
    cache = b.user / ".claude" / "cache"
    b.make_dir(cache)
    for suffix in (".", " "):
        f = cache / f"trail_empty{suffix}"
        b.write_file(f, b"", mtime=old)
        b.add(f, "file", g)
        d = cache / f"trail_edir{suffix}"
        b.make_dir(d, mtime=old)
        b.add(d, "dir", g)
    return {"roots": [str(cache)]}


def build_g3_many_items(b: Builder) -> dict:
    g = "3"
    old = b.age_old(7)
    new = b.age_new(7)
    root = b.user / ".claude"
    b.make_dir(root)
    for i in range(4):
        f = root / f"many_allowed_{i:02d}.log"
        b.write_file(f, b"many allowed", mtime=old)
        b.add(f, "file", g)
    for i in range(56):
        f = root / f"many_blocked_{i:02d}.log"
        b.write_file(f, b"many blocked", mtime=new)
        b.add(f, "file", g)
    return {}


def _name_for_path_length(root: str, target_len: int, tag: str, suffix: str = "") -> str:
    name_len = target_len - len(root) - 1
    if name_len <= len(tag) + len(suffix) or name_len > 255:
        raise RuntimeError(
            f"cannot build name for target path length {target_len}: root len {len(root)}, name len {name_len}"
        )
    fill = "x" * (name_len - len(tag) - len(suffix))
    return tag + fill + suffix


def _add_short_deep_folder(b: Builder, group: str, folder, depth: int = 5) -> None:
    cur = str(folder)
    for i in range(depth):
        cur = os.path.join(cur, f"seg{i}_" + "z" * 55)
        b.make_dir(cur)
    deep_file = os.path.join(cur, "deep_child_" + "w" * 80 + ".txt")
    if len(deep_file) <= 260:
        raise RuntimeError(f"deep file is not over 260 chars: {len(deep_file)}")
    b.write_file(deep_file, b"deep")
    b.add(str(folder), "dir", group)
    b.make_dir(str(folder), mtime=b.age_old(7))


def build_g3_percent_caret(b: Builder) -> dict:
    g = "3"
    old = b.age_old(7)
    root = b.user / ".claude"
    b.make_dir(root)
    for name, data in (
        ("pct_%_name.log", b"percent"),
        ("caret_^_name.log", b"caret"),
        ("both_%_^_name.log", b"both"),
    ):
        f = root / name
        b.write_file(f, data, mtime=old)
        b.add(f, "file", g)
    return {}


def build_g3_control_char(b: Builder) -> dict:
    g = "3"
    old = b.age_old(7)
    root = b.user / ".claude"
    b.make_dir(root)
    f = root / ("ctrl_" + chr(0x7F) + "_name.log")
    b.write_file(f, b"ctrl", mtime=old)
    b.add(f, "file", g)
    return {}


def build_g2_path_limits(b: Builder) -> dict:
    g = "2"
    old = b.age_old(7)
    root = str(b.temp)
    for target in (258, 259, 260, 261):
        name = _name_for_path_length(root, target, f"lim{target}_", ".log")
        f = os.path.join(root, name)
        if len(f) != target:
            raise RuntimeError(f"bad file length {len(f)} != {target}")
        b.write_file(f, b"limit", mtime=old)
        b.add(f, "file", g)
    for target in (246, 247, 248, 249, 257, 258, 259, 260, 261):
        name = _name_for_path_length(root, target, f"dir{target}_")
        d = os.path.join(root, name)
        if len(d) != target:
            raise RuntimeError(f"bad dir length {len(d)} != {target}")
        b.make_dir(d, mtime=old)
        b.add(d, "dir", g)
    deep = b.temp / "short_deep_folder_g2"
    b.make_dir(deep)
    _add_short_deep_folder(b, g, deep)
    return {}


def build_g3_path_limits(b: Builder) -> dict:
    g = "3"
    old = b.age_old(7)
    root = str(b.user / ".claude")
    b.make_dir(root)
    for target in (258, 259, 260, 261):
        name = _name_for_path_length(root, target, f"lim{target}_", ".log")
        f = os.path.join(root, name)
        if len(f) != target:
            raise RuntimeError(f"bad file length {len(f)} != {target}")
        b.write_file(f, b"limit", mtime=old)
        b.add(f, "file", g)
    log_parent = b.user / ".claude" / "logs"
    b.make_dir(log_parent, mtime=old)
    log_parent_s = str(log_parent)
    for target in (246, 247, 248, 249, 257, 258, 259, 260, 261):
        name = _name_for_path_length(log_parent_s, target, f"dir{target}_")
        d = os.path.join(log_parent_s, name)
        if len(d) != target:
            raise RuntimeError(f"bad dir length {len(d)} != {target}")
        b.make_dir(d, mtime=old)
        b.add(d, "dir", g)
    cache = b.user / ".claude" / "cache"
    b.make_dir(cache)
    _add_short_deep_folder(b, g, cache)
    return {}


def _g3_uuid_dir(b: Builder, name: str) -> Path:
    root = b.user / ".claude" / "projects" / "p"
    b.make_dir(root)
    d = root / name
    b.make_dir(d)
    return d


def build_g3_nested_project_markers(b: Builder) -> dict:
    g = "3"
    old = b.age_old(7)
    # project marker as a file in a deep descendant folder
    d_file = _g3_uuid_dir(b, "11111111-1111-4111-8111-111111111111")
    cur = d_file
    for seg in ("deep1", "deep2", "deep3"):
        cur = cur / seg
        b.make_dir(cur, mtime=old)
    b.write_file(cur / "package.json", b"{}", mtime=old)
    b.write_file(cur / "note.txt", b"old", mtime=old)
    b.make_dir(d_file, mtime=old)
    b.add(d_file, "dir", g)
    # project marker as a folder in a deep descendant folder
    d_dir = _g3_uuid_dir(b, "22222222-2222-4222-8222-222222222222")
    cur = d_dir
    for seg in ("deep1", "deep2", "deep3"):
        cur = cur / seg
        b.make_dir(cur, mtime=old)
    git = cur / ".git"
    b.make_dir(git, mtime=old)
    b.write_file(git / "HEAD", b"ref: refs/heads/main", mtime=old)
    b.write_file(cur / "note.txt", b"old", mtime=old)
    b.make_dir(d_dir, mtime=old)
    b.add(d_dir, "dir", g)
    # mixed-case project markers in deep descendant folders
    d_upper_file = _g3_uuid_dir(b, "88888888-8888-4888-8888-888888888888")
    cur = d_upper_file
    for seg in ("deep1", "deep2", "deep3"):
        cur = cur / seg
        b.make_dir(cur, mtime=old)
    b.write_file(cur / "PACKAGE.JSON", b"{}", mtime=old)
    b.write_file(cur / "note.txt", b"old", mtime=old)
    b.make_dir(d_upper_file, mtime=old)
    b.add(d_upper_file, "dir", g)
    d_upper_dir = _g3_uuid_dir(b, "99999999-9999-4999-8999-999999999999")
    cur = d_upper_dir
    for seg in ("deep1", "deep2", "deep3"):
        cur = cur / seg
        b.make_dir(cur, mtime=old)
    upper_git = cur / ".GIT"
    b.make_dir(upper_git, mtime=old)
    b.write_file(upper_git / "HEAD", b"ref: refs/heads/main", mtime=old)
    b.write_file(cur / "note.txt", b"old", mtime=old)
    b.make_dir(d_upper_dir, mtime=old)
    b.add(d_upper_dir, "dir", g)
    return {}


def build_g3_nested_new_file(b: Builder) -> dict:
    g = "3"
    old = b.age_old(7)
    new = b.age_new(7)
    d = _g3_uuid_dir(b, "33333333-3333-4333-8333-333333333333")
    cur = d
    for seg in ("deep1", "deep2", "deep3"):
        cur = cur / seg
        b.make_dir(cur, mtime=old)
    b.write_file(cur / "old.jsonl", b"old", mtime=old)
    b.write_file(cur / "new.jsonl", b"new", mtime=new)
    b.make_dir(d, mtime=old)
    b.add(d, "dir", g)
    return {}


def build_g3_nested_junction(b: Builder) -> dict:
    g = "3"
    old = b.age_old(7)
    # nested junction inside a Claude session folder: allow check must refuse the item
    d = _g3_uuid_dir(b, "44444444-4444-4444-8444-444444444444")
    cur = d
    for seg in ("deep1", "deep2", "deep3"):
        cur = cur / seg
        b.make_dir(cur, mtime=old)
    b.write_file(d / "old.jsonl", b"old", mtime=old)
    target = b.user / "jtarget_g3_session"
    b.make_dir(target)
    b.write_file(target / "keep.txt", b"keep", mtime=old)
    b.junction(cur / "link", target)
    set_link_mtime(cur / "link", old)
    b.make_dir(d, mtime=old)
    b.add(d, "dir", g)
    # nested junction inside an allowed cache folder: pre-walk must abort before deleting siblings
    cache = b.user / ".claude" / "gpucache"
    b.make_dir(cache, mtime=old)
    b.write_file(cache / "sibling.txt", b"keep sibling", mtime=old)
    sub = cache / "deep1" / "deep2"
    b.make_dir(sub, mtime=old)
    b.make_dir(cache / "deep1", mtime=old)
    target2 = b.user / "jtarget_g3_cache"
    b.make_dir(target2)
    b.write_file(target2 / "keep.txt", b"keep", mtime=old)
    b.junction(sub / "link", target2)
    set_link_mtime(sub / "link", old)
    b.add(cache, "dir", g)
    return {}


def build_g3_nested_all_old_attributes(b: Builder) -> dict:
    g = "3"
    old = b.age_old(7)
    d = _g3_uuid_dir(b, "55555555-5555-4555-8555-555555555555")
    cur = d
    for seg in ("deep1", "deep2", "deep3"):
        cur = cur / seg
        b.make_dir(cur, mtime=old)
    b.write_file(cur / "normal.txt", b"normal", mtime=old)
    b.write_file(cur / "readonly.txt", b"readonly", mtime=old, readonly=True)
    b.write_file(cur / "hidden.txt", b"hidden", mtime=old, hidden=True)
    b.write_file(cur / "ro_hidden.txt", b"ro hidden", mtime=old, readonly=True, hidden=True)
    hidden_dir = cur / "hidden_dir"
    b.make_dir(hidden_dir, mtime=old)
    b.set_attrs(hidden_dir, hidden=True)
    b.write_file(hidden_dir / "inside.txt", b"inside", mtime=old)
    ro_dir = cur / "ro_dir"
    b.make_dir(ro_dir, mtime=old)
    b.set_attrs(ro_dir, readonly=True)
    b.write_file(ro_dir / "inside.txt", b"inside", mtime=old)
    b.make_dir(d, mtime=old)
    b.add(d, "dir", g)
    return {}


def build_g3_cache_many_files(b: Builder) -> dict:
    g = "3"
    old = b.age_old(7)
    root = b.user / ".claude"
    b.make_dir(root)
    cache = root / "cache"
    b.make_dir(cache)
    for i in range(300):
        sub = cache / f"d{i % 12}"
        b.write_file(sub / f"f{i:03}.bin", b"cache", mtime=old)
    b.add(cache, "dir", g)
    return {}


def build_g3_nested_trailing_names(b: Builder) -> dict:
    g = "3"
    old = b.age_old(7)
    for uuid, name in (
        ("66666666-6666-4666-8666-666666666666", "old_file."),
        ("77777777-7777-4777-8777-777777777777", "old_file "),
    ):
        d = _g3_uuid_dir(b, uuid)
        cur = d
        for seg in ("deep1", "deep2", "deep3"):
            cur = cur / seg
            b.make_dir(cur, mtime=old)
        b.write_file(cur / name, b"old", mtime=old)
        b.make_dir(d, mtime=old)
        b.add(d, "dir", g)
    return {}


def build_g3_reserved_names(b: Builder) -> dict:
    g = "3"
    old = b.age_old(7)
    names = ("CON", "AUX", "PRN", "COM1", "LPT1", "CON.txt")
    for idx, name in enumerate(names):
        uuid = f"7777777{idx}-7777-4777-8777-777777777777"
        if idx % 2 == 0:
            d = _g3_uuid_dir(b, uuid)
        else:
            root = b.user / ".copilot" / "session-state"
            b.make_dir(b.user / ".copilot")
            b.make_dir(root)
            d = root / uuid
            b.make_dir(d)
        deep = d / "deep1"
        b.make_dir(deep, mtime=old)
        reserved = deep / name
        ep = win_ext(str(reserved))
        if not ep.startswith(EXT):
            raise RuntimeError(f"reserved-name path did not use \\\\?\\ prefix: {ep}")
        with open(ep, "wb") as f:
            f.write(b"reserved")
        os.utime(ep, (old, old))
        b.make_dir(d, mtime=old)
        b.add(d, "dir", g)

    claude_root = b.user / ".claude"
    proj_root = claude_root / "projects"
    b.make_dir(claude_root)
    b.make_dir(proj_root)
    # Chat files inside project folders named con / aux.d were skipped by the old engine.
    for folder in ("con", "aux.d"):
        pd = proj_root / folder
        b.make_dir(pd)
        chat = pd / "chat.jsonl"
        ep = win_ext(str(chat))
        if not ep.startswith(EXT):
            raise RuntimeError(f"reserved project path did not use \\\\?\\ prefix: {ep}")
        with open(ep, "wb") as f:
            f.write(b"chat")
        os.utime(ep, (old, old))
        b.make_dir(pd, mtime=old)
        b.add(chat, "file", g)
    # Cache folder containing a reserved-name file was deleted by the old engine.
    cache = claude_root / "cache"
    b.make_dir(cache)
    deep = cache / "deep1"
    b.make_dir(deep)
    reserved = deep / "CON"
    ep = win_ext(str(reserved))
    if not ep.startswith(EXT):
        raise RuntimeError(f"reserved cache path did not use \\\\?\\ prefix: {ep}")
    with open(ep, "wb") as f:
        f.write(b"cache-reserved")
    os.utime(ep, (old, old))
    b.make_dir(deep, mtime=old)
    b.make_dir(cache, mtime=old)
    b.add(cache, "dir", g)
    # Allowed look-alikes nested in a session folder were still deleted by the old engine.
    d = _g3_uuid_dir(b, "88888888-8888-4888-8888-888888888888")
    deep = d / "deep1"
    b.make_dir(deep, mtime=old)
    for name in ("com0", "com10", "con.a.b", "x.con"):
        b.write_file(deep / name, name.encode(), mtime=old)
    b.make_dir(d, mtime=old)
    b.add(d, "dir", g)
    # Allowed look-alike project folders/chat files were still deleted by the old engine.
    for idx, folder in enumerate(("com0", "com10", "con.a.b", "x.con")):
        pd = proj_root / folder
        b.make_dir(pd)
        chat = pd / f"chat_{idx}.jsonl"
        b.write_file(chat, b"chat", mtime=old)
        b.make_dir(pd, mtime=old)
        b.add(chat, "file", g)
    return {}


def build_g3_hardlink_readonly(b: Builder) -> dict:
    g = "3"
    old = b.age_old(7)
    root = b.user / ".claude"
    b.make_dir(root)
    cache = root / "cache"
    b.make_dir(cache)
    inside = cache / "hardlink.bin"
    b.write_file(inside, b"hard", mtime=old)
    outside = b.user / "hardlink_outside.bin"
    os.link(win_ext(inside), win_ext(outside))
    b.set_attrs(outside, readonly=True)
    b.add(cache, "dir", g)
    return {}


def build_g3_path_spellings(b: Builder) -> dict:
    g = "3"
    old = b.age_old(7)
    root = b.user / ".claude"
    b.make_dir(root)
    cache = root / "cache"
    b.make_dir(cache)
    b.write_file(cache / "c.txt", b"cache", mtime=old)
    sb = str(b.sb)
    cache_raw = sb.replace("\\", "/") + str(cache)[len(sb) :]
    b.add(cache, "dir", g, raw=cache_raw)
    conv = b.user / ".gemini" / "antigravity" / "conversations"
    b.make_dir(conv)
    pb = conv / "cccccccc-cccc-4ccc-8ccc-cccccccccccc.pb"
    b.write_file(pb, b"proto", mtime=old)
    pb_raw = sb + "\\\\" + str(pb)[len(sb) + 1 :]
    b.add(pb, "file", g, raw=pb_raw)
    return {}


BORDER_DIR_LENS = (240, 244, 245, 246, 247, 248, 249, 250, 254, 255, 256, 257, 258, 259)
BORDER_DIR_LENS_A = (240, 244, 245, 246, 247, 248, 249, 250)
BORDER_DIR_LENS_B = (254, 255, 256, 257, 258, 259)


def _populate_nonempty_border_dir(
    b: Builder,
    phys_dir: str,
    variant: str,
    *,
    mtime: float | None = None,
    is_project: bool = False,
) -> None:
    b.make_dir(phys_dir, mtime=mtime)
    if variant == "short":
        b.write_file(os.path.join(phys_dir, "a.txt"), b"s", mtime=mtime)
    elif variant == "long":
        b.write_file(os.path.join(phys_dir, "l" * 40 + ".txt"), b"l", mtime=mtime)
    elif variant == "sub":
        sub = os.path.join(phys_dir, "sub")
        b.make_dir(sub, mtime=mtime)
        b.write_file(os.path.join(sub, "f.txt"), b"sub", mtime=mtime)
    else:
        raise ValueError(variant)
    if is_project:
        b.write_file(os.path.join(phys_dir, "package.json"), b"{}", mtime=mtime)


def _build_std_dir_borders(group: str) -> Callable[[Builder], dict]:
    def build(b: Builder) -> dict:
        old = b.age_old(7)
        if group == "2":
            parent = str(b.temp)
        elif group == "3":
            parent = str(b.user / ".claude" / "logs")
            b.make_dir(parent, mtime=old)
        elif group == "5":
            parent = str(b.local / "npm-cache" / "_cacache")
            b.make_dir(parent, mtime=old)
        else:
            raise ValueError(group)
        for target in BORDER_DIR_LENS:
            for tag, variant in (("s", "short"), ("l", "long"), ("u", "sub")):
                name = _name_for_path_length(parent, target, f"b{target}{tag}_")
                d = os.path.join(parent, name)
                if len(d) != target:
                    raise RuntimeError(f"bad border dir length {len(d)} != {target}")
                _populate_nonempty_border_dir(b, d, variant, mtime=old)
                b.add(d, "dir", group)
        return {}

    return build


def _build_trash_dir_borders(group: str, lengths: tuple[int, ...]) -> Callable[[Builder], dict]:
    def build(b: Builder) -> dict:
        phys, raw = _trash_paths(b)
        is_proj = group == "7"
        for target in lengths:
            for tag, variant in (("s", "short"), ("l", "long"), ("u", "sub")):
                dname = _name_for_path_length(raw, target, f"$Rb{target}{tag}_")
                iname = "$I" + dname[2:]
                if len(f"{raw}\\{dname}") != target:
                    raise RuntimeError(f"bad trash border dir length {len(raw) + 1 + len(dname)} != {target}")
                dp = os.path.join(phys, dname)
                _populate_nonempty_border_dir(b, dp, variant, is_project=is_proj)
                b.add(dp, "dir", group, raw=f"{raw}\\{dname}")
                _trash_add_companion(b, phys, iname, b"border meta")
        return {}

    return build


CASES: list[CaseDef] = [
    CaseDef("g3_many_items", "3", "group_ai.bat", build_g3_many_items),
    CaseDef("g3_percent_caret", "3", "group_ai.bat", build_g3_percent_caret, explicit="percent_caret"),
    CaseDef("g3_control_char", "3", "group_ai.bat", build_g3_control_char, explicit="control_char"),
    CaseDef("g2_allowed_temp", "2", "group_system.bat", build_g2_allowed_temp),
    CaseDef("g2_allowed_apps", "2", "group_system.bat", build_g2_allowed_apps),
    CaseDef("g2_refused", "2", "group_system.bat", build_g2_refused),
    CaseDef("g2_long_paths", "2", "group_system.bat", build_g2_long_paths),
    CaseDef("g2_path_limits", "2", "group_system.bat", build_g2_path_limits),
    CaseDef("g3_path_limits", "3", "group_ai.bat", build_g3_path_limits),
    CaseDef("g3_nested_project_markers", "3", "group_ai.bat", build_g3_nested_project_markers),
    CaseDef("g3_nested_new_file", "3", "group_ai.bat", build_g3_nested_new_file),
    CaseDef("g3_nested_junction", "3", "group_ai.bat", build_g3_nested_junction),
    CaseDef("g3_nested_all_old_attributes", "3", "group_ai.bat", build_g3_nested_all_old_attributes),
    CaseDef("g3_cache_many_files", "3", "group_ai.bat", build_g3_cache_many_files),
    CaseDef("g3_nested_trailing_names", "3", "group_ai.bat", build_g3_nested_trailing_names),
    CaseDef("g3_reserved_names", "3", "group_ai.bat", build_g3_reserved_names),
    CaseDef("g3_hardlink_readonly", "3", "group_ai.bat", build_g3_hardlink_readonly),
    CaseDef("g3_path_spellings", "3", "group_ai.bat", build_g3_path_spellings),
    CaseDef("g2_attributes", "2", "group_system.bat", build_g2_attributes),
    CaseDef("g2_trailing_names", "2", "group_system.bat", build_g2_trailing_names),
    CaseDef("g3_allowed_home", "3", "group_ai.bat", _build_g3_allowed_location("home")),
    CaseDef("g3_allowed_local", "3", "group_ai.bat", _build_g3_allowed_location("local")),
    CaseDef("g3_allowed_roaming", "3", "group_ai.bat", _build_g3_allowed_location("roaming")),
    CaseDef("g3_antigravity", "3", "group_ai.bat", build_g3_antigravity),
    CaseDef("g3_age", "3", "group_ai.bat", build_g3_age),
    CaseDef("g3_refused", "3", "group_ai.bat", build_g3_refused),
    CaseDef("g3_sqlite", "3", "group_ai.bat", build_g3_sqlite),
    CaseDef("g3_locked", "3", "group_ai.bat", build_g3_locked),
    CaseDef("reparse_g3", "3", "group_ai.bat", build_reparse_g3),
    CaseDef("g4_allowed", "4", "group_zero.bat", build_g4_allowed),
    CaseDef("g4_refused", "4", "group_zero.bat", build_g4_refused),
    CaseDef("g4_attributes", "4", "group_zero.bat", build_g4_attributes),
    CaseDef("g4_trailing_names", "4", "group_zero.bat", build_g4_trailing_names),
    CaseDef("g5_allowed_a", "5", "group_packages.bat", _build_g5_allowed_slice(0, 11)),
    CaseDef("g5_allowed_b", "5", "group_packages.bat", _build_g5_allowed_slice(11, 21)),
    CaseDef("g5_refused", "5", "group_packages.bat", build_g5_refused),
    CaseDef("running_g3", "3", "group_ai.bat", build_running_g3),
    CaseDef("empty_manifest", "2", "group_system.bat", build_empty_manifest),
    CaseDef("unwritable_result", "2", "group_system.bat", build_unwritable_result),
    CaseDef("drive_root", "2", "group_system.bat", build_drive_root, use_subst=True),
    CaseDef("g6_basic", "6", "group_trash.bat", build_g6_basic, use_subst=True, subst_subdir="trash_drive", is_trash=True),
    CaseDef("g6_i_edge", "6", "group_trash.bat", build_g6_i_edge, use_subst=True, subst_subdir="trash_drive", is_trash=True),
    CaseDef("g6_refused", "6", "group_trash.bat", build_g6_refused, use_subst=True, subst_subdir="trash_drive", is_trash=True),
    CaseDef("g6_links", "6", "group_trash.bat", build_g6_links, use_subst=True, subst_subdir="trash_drive", is_trash=True),
    CaseDef("g6_sid_link", "6", "group_trash.bat", build_g6_sid_link, use_subst=True, subst_subdir="trash_drive", is_trash=True),
    CaseDef("g6_attributes", "6", "group_trash.bat", build_g6_attributes, use_subst=True, subst_subdir="trash_drive", is_trash=True),
    CaseDef("g6_locked", "6", "group_trash.bat", build_g6_locked, use_subst=True, subst_subdir="trash_drive", is_trash=True),
    CaseDef("g6_special_names", "6", "group_trash.bat", build_g6_special_names, use_subst=True, subst_subdir="trash_drive", is_trash=True),
    CaseDef("g6_path_limits", "6", "group_trash.bat", build_g6_path_limits, use_subst=True, subst_subdir="trash_drive", is_trash=True),
    CaseDef("g6_unwritable_result", "6", "group_trash.bat", build_g6_unwritable_result, use_subst=True, subst_subdir="trash_drive", is_trash=True),
    CaseDef("g6_many_items", "6", "group_trash.bat", build_g6_many_items, use_subst=True, subst_subdir="trash_drive", is_trash=True),
    CaseDef("g6_ignores_g7", "6", "group_trash.bat", build_g6_ignores_g7, use_subst=True, subst_subdir="trash_drive", is_trash=True),
    CaseDef(
        "g7_xoa",
        "7",
        "group_trash.bat",
        build_g7_xoa,
        use_subst=True,
        subst_subdir="trash_drive",
        entry_point="projects_menu",
        stdin_data=b"XOA\r\n",
        is_trash=True,
    ),
    CaseDef(
        "g7_wrong_word",
        "7",
        "group_trash.bat",
        build_g7_confirm_cancel,
        use_subst=True,
        subst_subdir="trash_drive",
        entry_point="projects_menu",
        stdin_data=b"xoa\r\n",
        is_trash=True,
    ),
    CaseDef(
        "g7_empty_answer",
        "7",
        "group_trash.bat",
        build_g7_confirm_cancel,
        use_subst=True,
        subst_subdir="trash_drive",
        entry_point="projects_menu",
        stdin_data=b"\r\n",
        is_trash=True,
    ),
    CaseDef("g2_dir_borders", "2", "group_system.bat", _build_std_dir_borders("2")),
    CaseDef("g3_dir_borders", "3", "group_ai.bat", _build_std_dir_borders("3")),
    CaseDef("g5_dir_borders", "5", "group_packages.bat", _build_std_dir_borders("5")),
    CaseDef(
        "g6_dir_borders_a",
        "6",
        "group_trash.bat",
        _build_trash_dir_borders("6", BORDER_DIR_LENS_A),
        use_subst=True,
        subst_subdir="trash_drive",
        is_trash=True,
    ),
    CaseDef(
        "g6_dir_borders_b",
        "6",
        "group_trash.bat",
        _build_trash_dir_borders("6", BORDER_DIR_LENS_B),
        use_subst=True,
        subst_subdir="trash_drive",
        is_trash=True,
    ),
    CaseDef(
        "g7_dir_borders_a",
        "7",
        "group_trash.bat",
        _build_trash_dir_borders("7", BORDER_DIR_LENS_A),
        use_subst=True,
        subst_subdir="trash_drive",
        entry_point="projects_menu",
        stdin_data=b"XOA\r\n",
        is_trash=True,
    ),
    CaseDef(
        "g7_dir_borders_b",
        "7",
        "group_trash.bat",
        _build_trash_dir_borders("7", BORDER_DIR_LENS_B),
        use_subst=True,
        subst_subdir="trash_drive",
        entry_point="projects_menu",
        stdin_data=b"XOA\r\n",
        is_trash=True,
    ),
]


# ---------------------------------------------------------------------------
# Library copy and running-detection patch


def _ensure_crlf_bat(path: Path) -> None:
    if path.suffix.lower() not in (".bat", ".cmd"):
        return
    data = path.read_bytes()
    data = data.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
    path.write_bytes(data)


def _decode_text(data: bytes) -> tuple[str, bool]:
    if data.startswith(b"\xef\xbb\xbf"):
        return data[3:].decode("utf-8"), True
    return data.decode("utf-8"), False


def _encode_text(text: str, bom: bool) -> bytes:
    raw = text.encode("utf-8")
    return (b"\xef\xbb\xbf" + raw) if bom else raw


FAKE_PROC_EXPR = (
    "@('claude','claude-code','codex','copilot','github-copilot','opencode','hermes',"
    "'hermes-agent','antigravity','antigravity-ide','antigravity-cli','agy',"
    "'chrome','msedge','brave','chromium','firefox','node','bun','deno','python' "
    "| ForEach-Object { [pscustomobject]@{Name=$_;ProcessName=$_;"
    "CommandLine=($_+' --forced-test-process');ProcessId=0;Id=0} })"
)


def _patch_ps1_process_queries(text: str) -> tuple[str, int]:
    """Wrap Get-Process / Get-CimInstance Win32_Process calls in .ps1 files."""
    # Prefer wrapping a complete @(...) process-query pipeline (the clean engine's
    # pattern), so that "running" really is an array of process objects and "not
    # running" really is an empty array for the engine's own matching code.
    paren_re = re.compile(
        r"(?is)@\([ \t]*((?:Get-CimInstance|Get-WmiObject|Get-Process)\b[^\r\n]*?)\)"
    )
    replaced = 0

    def repl_paren(m: re.Match) -> str:
        nonlocal replaced
        inner = m.group(1)
        head = inner.lstrip().split(None, 1)[0].lower()
        if head in ("get-ciminstance", "get-wmiobject") and "win32_process" not in inner.lower():
            return m.group(0)
        replaced += 1
        return (
            "@(if($env:CLEANUP_TEST_FORCE_RUNNING -eq '1'){"
            + FAKE_PROC_EXPR
            + "}elseif($env:CLEANUP_TEST_FORCE_RUNNING -eq '0'){@()}else{"
            + inner
            + "})"
        )

    new_text = paren_re.sub(repl_paren, text)
    if replaced:
        return new_text, replaced

    out: list[str] = []
    i = 0
    n = len(text)
    count = 0

    def is_word(ch: str) -> bool:
        return ch.isalnum() or ch == "_"

    while i < n:
        ch = text[i]
        # skip single/double quoted strings and comments
        if ch in ("'", '"'):
            quote = ch
            j = i + 1
            while j < n:
                if text[j] == quote:
                    if j + 1 < n and text[j + 1] == quote:
                        j += 2
                        continue
                    j += 1
                    break
                if text[j] == "`" and quote == '"':
                    j += 2
                    continue
                j += 1
            out.append(text[i:j])
            i = j
            continue
        if ch == "#":
            j = text.find("\n", i)
            if j == -1:
                j = n
            out.append(text[i:j])
            i = j
            continue
        if ch.isalpha() or ch == "_":
            j = i + 1
            while j < n and is_word(text[j]):
                j += 1
            word = text[i:j]
            lw = word.lower()
            if lw in ("get-process", "get-ciminstance", "get-wmiobject") and (
                i == 0 or not is_word(text[i - 1])
            ):
                # For CIM/WMI forms, require Win32_Process in the same invocation.
                k = j
                while k < n and text[k] in " \t":
                    k += 1
                if lw in ("get-ciminstance", "get-wmiobject"):
                    look = text[k : min(n, k + 120)]
                    if not re.search(r"(?i)^(?:-ClassName\s+)?['\"]?Win32_Process\b", look):
                        out.append(word)
                        i = j
                        continue
                # Find the end of this command invocation (statement/pipe/paren).
                p = j
                depth = 0
                quote = None
                while p < n:
                    c = text[p]
                    if quote:
                        if c == quote:
                            if p + 1 < n and text[p + 1] == quote:
                                p += 2
                                continue
                            quote = None
                        elif c == "`" and quote == '"':
                            p += 2
                            continue
                        p += 1
                        continue
                    if c in ("'", '"'):
                        quote = c
                        p += 1
                        continue
                    if c == "(":
                        depth += 1
                        p += 1
                        continue
                    if c == ")":
                        if depth == 0:
                            break
                        depth -= 1
                        p += 1
                        continue
                    if depth == 0 and c in "|;\r\n}":
                        break
                    p += 1
                original = text[i:p].rstrip()
                trailing = text[i + len(original) : p]
                replacement = (
                    "$(if($env:CLEANUP_TEST_FORCE_RUNNING -eq '1'){"
                    + FAKE_PROC_EXPR
                    + "}elseif($env:CLEANUP_TEST_FORCE_RUNNING -eq '0'){@()}else{"
                    + original
                    + "})"
                )
                out.append(replacement)
                out.append(trailing)
                count += 1
                i = p
                continue
            out.append(word)
            i = j
            continue
        out.append(ch)
        i += 1
    return "".join(out), count


def patch_lib(lib_dir: Path) -> str:
    """Patch only running-app detection; fail loudly if nothing was patched."""
    counts = {"IR": 0, "ps1_process": 0}
    any_ps1_query = False
    ir_re = re.compile(
        r"(?i)(function[ \t]+IR[ \t]*\([ \t]*\$?[A-Za-z_][A-Za-z0-9_]*[ \t]*\)[ \t]*\{)"
    )
    for path in sorted(lib_dir.rglob("*")):
        if not path.is_file():
            continue
        suffix = path.suffix.lower()
        if suffix not in (".bat", ".cmd", ".ps1", ".psm1"):
            continue
        data = path.read_bytes()
        text, bom = _decode_text(data)
        original = text
        if suffix in (".bat", ".cmd", ".ps1", ".psm1"):
            def repl_ir(m: re.Match) -> str:
                counts["IR"] += 1
                return (
                    m.group(1)
                    + "if($env:CLEANUP_TEST_FORCE_RUNNING -eq '1'){return $true};"
                    + "if($env:CLEANUP_TEST_FORCE_RUNNING -eq '0'){return $false};"
                )

            text = ir_re.sub(repl_ir, text)
        if suffix == ".ps1":
            before = len(re.findall(r"(?i)\bGet-(?:Process|CimInstance|WmiObject)\b", text))
            if before:
                any_ps1_query = True
            text, n = _patch_ps1_process_queries(text)
            counts["ps1_process"] += n
            if before and n == 0:
                raise RuntimeError(
                    f"running-app patch could not patch process query in {path}"
                )
        if text != original:
            path.write_bytes(_encode_text(text, bom))
        if suffix in (".bat", ".cmd"):
            _ensure_crlf_bat(path)
    # Loud failure if the controls could not be applied at all.
    if counts["IR"] == 0 and counts["ps1_process"] == 0:
        raise RuntimeError(
            f"running-app patch did not apply to any known hook in {lib_dir}"
        )
    if any_ps1_query and counts["ps1_process"] == 0:
        raise RuntimeError(f"running-app patch did not apply to .ps1 process query in {lib_dir}")
    parts = [f"{k}={v}" for k, v in counts.items() if v]
    return ", ".join(parts)


# ---------------------------------------------------------------------------
# Batch generation and execution


def _bat_lit(text: str) -> str:
    return text.replace("%", "%%").replace('"', "")


def write_run_bat(
    workdir: Path,
    lib_dir: Path,
    sandbox: str,
    case: CaseDef,
    config: dict,
    roots_path: Path | None,
    manifest_path: Path,
) -> Path:
    script_dir = os.path.join(sandbox, "script")
    common = str(lib_dir / "common.bat")
    report = str(lib_dir / "report.bat")
    module = str(lib_dir / case.module)
    lines = [
        "@echo off",
        "chcp 65001 >nul",
        "setlocal EnableExtensions DisableDelayedExpansion",
        f'set "SCRIPT_DIR={_bat_lit(script_dir)}"',
        f'set "CLEANUP_COMMON={_bat_lit(common)}"',
        'set "CLEANUP_ELEVATED=0"',
        'set "CLEANUP_AI_DAYS=7"',
        'set "CLEANUP_TRASH_UNREADABLE=0"',
        'call "%CLEANUP_COMMON%" :init',
        "if errorlevel 1 exit /b 11",
        f'copy /y "{_bat_lit(str(manifest_path))}" "%CLEANUP_MANIFEST%" >nul',
    ]
    if roots_path is not None:
        lines.append(f'copy /y "{_bat_lit(str(roots_path))}" "%CLEANUP_ROOTS_FILE%" >nul')
    if case.entry_point == "projects_menu":
        lines.append('call "%CLEANUP_COMMON%" :manifest_finalize')
        lines.append("if errorlevel 1 exit /b 12")
        lines.append(f'call "{_bat_lit(report)}" :begin')
        hook = config.get("hook_after_begin")
        if hook:
            lines.append(hook)
        lines.extend(
            [
                'set "CLEANUP_DEL_COUNT=0"',
                'set "CLEANUP_SKIP_COUNT=0"',
                'set "CLEANUP_ERR_COUNT=0"',
                f'call "{_bat_lit(module)}" projects_menu',
                "echo CLEANUP_DEL_COUNT=%CLEANUP_DEL_COUNT%",
                "echo CLEANUP_SKIP_COUNT=%CLEANUP_SKIP_COUNT%",
                "echo CLEANUP_ERR_COUNT=%CLEANUP_ERR_COUNT%",
                "exit /b 0",
            ]
        )
    else:
        lines.append(f'call "{_bat_lit(report)}" :begin')
        hook = config.get("hook_after_begin")
        if hook:
            lines.append(hook)
        lines.append(f'call "{_bat_lit(report)}" :result_begin')
        lines.append('if exist "%CLEANUP_FREED_FILE%" type nul > "%CLEANUP_FREED_FILE%"')
        lines.extend(
            [
                'set "CLEANUP_DEL_COUNT=0"',
                'set "CLEANUP_SKIP_COUNT=0"',
                'set "CLEANUP_ERR_COUNT=0"',
                f'call "{_bat_lit(module)}" clean',
                'call "%CLEANUP_COMMON%" :sum_freed',
                'set "_freed=%CLEANUP_RESULT%"',
                f'call "{_bat_lit(report)}" :result_finish "%_freed%"',
                "echo CLEANUP_DEL_COUNT=%CLEANUP_DEL_COUNT%",
                "echo CLEANUP_SKIP_COUNT=%CLEANUP_SKIP_COUNT%",
                "echo CLEANUP_ERR_COUNT=%CLEANUP_ERR_COUNT%",
                "exit /b 0",
            ]
        )
    bat = workdir / "run.bat"
    bat.write_bytes(("\r\n".join(lines) + "\r\n").encode("utf-8"))
    return bat


def make_child_env(b: Builder, extra_env: dict | None = None) -> dict:
    sysroot = os.environ.get("SystemRoot") or os.environ.get("windir") or r"C:\Windows"
    env: dict[str, str] = {}
    for k, v in os.environ.items():
        if k.upper().startswith("CLEANUP_"):
            continue
        env[k] = v
    user = os.fspath(b.user)
    drive, _ = os.path.splitdrive(user)
    env.update(
        {
            "SystemRoot": sysroot,
            "windir": sysroot,
            "ComSpec": os.environ.get("ComSpec", os.path.join(sysroot, "System32", "cmd.exe")),
            "PATH": os.pathsep.join(
                [
                    os.path.join(sysroot, "System32"),
                    sysroot,
                    os.path.join(sysroot, "System32", "WindowsPowerShell", "v1.0"),
                ]
            ),
            "USERPROFILE": user,
            "HOME": user,
            "HOMEDRIVE": drive,
            "HOMEPATH": user[len(drive) :],
            "LOCALAPPDATA": os.fspath(b.local),
            "APPDATA": os.fspath(b.roaming),
            "TEMP": os.fspath(b.temp),
            "TMP": os.fspath(b.tmp),
            "SCRIPT_DIR": os.fspath(b.script),
            "ProgramData": os.fspath(b.programdata),
            "ALLUSERSPROFILE": os.fspath(b.programdata),
            "PUBLIC": os.path.join(user, "Public"),
            "CLEANUP_ELEVATED": "0",
            "CLEANUP_AI_DAYS": "7",
            "CLEANUP_TRASH_UNREADABLE": "0",
        }
    )
    env.pop("CLEANUP_TEST_FORCE_RUNNING", None)
    env["CLEANUP_TEST_FORCE_RUNNING"] = "0"
    if extra_env:
        env.update({k: str(v) for k, v in extra_env.items()})
    return env


_ACTIVE_PROCS: set[subprocess.Popen] = set()
_ACTIVE_LOCK = threading.Lock()
_STOP_EVENT = threading.Event()
_SUBST_LOCK = threading.Lock()


def abort_all_procs() -> None:
    _STOP_EVENT.set()
    with _ACTIVE_LOCK:
        procs = list(_ACTIVE_PROCS)
    for p in procs:
        try:
            p.kill()
        except Exception:
            pass


def run_bat(
    bat: Path,
    workdir: Path,
    env: dict,
    timeout: int = 300,
    stdin_data: bytes | None = None,
) -> tuple[int, bytes, bytes]:
    if _STOP_EVENT.is_set():
        raise StopRun("run aborted")
    flags = 0x08000000  # CREATE_NO_WINDOW
    proc = subprocess.Popen(
        ["cmd.exe", "/d", "/c", str(bat.resolve())],
        cwd=str(workdir),
        env=env,
        stdin=subprocess.PIPE if stdin_data is not None else subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        creationflags=flags,
    )
    with _ACTIVE_LOCK:
        _ACTIVE_PROCS.add(proc)
    try:
        try:
            out, err = proc.communicate(input=stdin_data, timeout=timeout)
        except subprocess.TimeoutExpired:
            proc.kill()
            out, err = proc.communicate()
            raise RuntimeError(f"timeout after {timeout}s running {bat}")
        return proc.returncode, out, err
    finally:
        with _ACTIVE_LOCK:
            _ACTIVE_PROCS.discard(proc)
        if _STOP_EVENT.is_set():
            raise StopRun("run aborted")


# ---------------------------------------------------------------------------
# Normalization, artifact reading and snapshots


TIME_ISO_RE = re.compile(r"\d{4}[-/]\d{2}[-/]\d{2}[ T]\d{2}:\d{2}:\d{2}(?:\.\d+)?")
RUN_DIR_RE = re.compile(r"(?<!\d)\d{8}\\?\d{6}-\d+")
PROGRESS_RE = re.compile(r"^\s*Đang xử lý\s+\d+/\d+\s*$")


def normalize_text(
    text: str,
    sandbox: str,
    subst_prefix: str | None = None,
) -> str:
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    if text.startswith("\ufeff"):
        text = text[1:]
    variants = [
        EXT + os.path.abspath(sandbox),
        os.path.abspath(sandbox),
        os.path.abspath(sandbox).replace("\\", "/"),
    ]
    for v in sorted(set(variants), key=len, reverse=True):
        text = re.sub(re.escape(v), "<SANDBOX>", text, flags=re.IGNORECASE)
    if subst_prefix:
        text = re.sub(re.escape(subst_prefix), "<SUBSTROOT>/", text, flags=re.IGNORECASE)
    out = []
    for line in text.split("\n"):
        if PROGRESS_RE.match(line):
            continue
        if re.match(r"^\s*Thời gian\s*:", line):
            out.append(re.sub(r"^(\s*Thời gian\s*:).*$", r"\1 <TIME>", line))
            continue
        if re.match(r"^\s*Ổ đĩa đang trống\s*:", line):
            out.append(re.sub(r"^(\s*Ổ đĩa đang trống\s*:).*$", r"\1 <DISK_FREE>", line))
            continue
        line = TIME_ISO_RE.sub("<TIME>", line)
        line = RUN_DIR_RE.sub("<RUNDIR>", line)
        out.append(line)
    return "\n".join(out)


def normalize_link_target(tgt: str, sandbox: str) -> str:
    t = tgt
    if t.startswith(EXT):
        t = t[4:]
    sb = os.path.abspath(sandbox)
    tl = t.lower()
    sbl = sb.lower()
    if tl == sbl:
        return "."
    if tl.startswith(sbl + "\\"):
        return t[len(sb) + 1 :].replace("\\", "/")
    return t


def snapshot_tree(sandbox: str) -> dict[str, tuple]:
    result: dict[str, tuple] = {}
    sb = os.path.abspath(sandbox)
    report_root = os.path.join(sb, "user", "AppData", "Local", "cleanup-disk")
    ps_root = os.path.join(sb, "user", "AppData", "Local", "Microsoft", "Windows", "PowerShell")
    temp_prefix = os.path.join(sb, "temp") + "\\"

    def internal(full: str) -> bool:
        low = full.lower().replace("/", "\\")
        for excluded in (report_root, ps_root):
            rl = excluded.lower()
            if low == rl or low.startswith(rl + "\\"):
                return True
        tp = temp_prefix.lower()
        if low.startswith(tp):
            rest = low[len(tp) :]
            first = rest.split("\\", 1)[0]
            if first.startswith("cleanup_disk_"):
                return True
        return False

    def walk(dir_path: str, rel: str) -> None:
        try:
            with os.scandir(win_ext(dir_path)) as it:
                entries = sorted(list(it), key=lambda e: e.name.lower())
        except OSError as e:
            result[(rel + "/" if rel else "") + "<scan-error>"] = (
                "error",
                type(e).__name__,
                getattr(e, "winerror", None),
            )
            return
        for entry in entries:
            full = os.path.join(dir_path, entry.name)
            if internal(full):
                continue
            relpath = (rel + "/" + entry.name) if rel else entry.name
            try:
                st = entry.stat(follow_symlinks=False)
            except OSError as e:
                result[relpath] = (
                    "stat-error",
                    type(e).__name__,
                    getattr(e, "winerror", None),
                )
                continue
            attrs = getattr(st, "st_file_attributes", 0)
            reparse = bool(attrs & FILE_ATTR_REPARSE) or entry.is_symlink()
            is_dir = stat.S_ISDIR(st.st_mode)
            if reparse:
                try:
                    tgt = os.readlink(win_ext(full))
                except OSError as e:
                    tgt = f"<readlink-error:{getattr(e, 'winerror', e)}>"
                kind = "link-dir" if is_dir or (attrs & 0x10) else "link-file"
                result[relpath] = (kind, f"target={normalize_link_target(tgt, sb)}")
            elif is_dir:
                result[relpath] = ("dir", f"attrs=0x{attrs:x}")
                walk(full, relpath)
            else:
                try:
                    data = read_bytes(full)
                    digest = hashlib.sha256(data).hexdigest()
                    content = f"size={len(data)},sha256={digest}"
                except OSError as e:
                    content = f"unreadable:{type(e).__name__}:{getattr(e, 'winerror', None)}"
                result[relpath] = ("file", f"attrs=0x{attrs:x}", content)

    walk(sb, "")
    return result


def parse_counts(stdout_norm: str) -> dict[str, str]:
    found: dict[str, str] = {}
    for line in stdout_norm.split("\n"):
        m = re.match(r"^CLEANUP_(DEL|SKIP|ERR)_COUNT=(.*)$", line)
        if m:
            val = m.group(2).strip()
            if val == "":
                val = "0"
            elif re.fullmatch(r"\d+", val):
                val = str(int(val))
            found[m.group(1)] = val
    return found


def find_cleanup_dir(b: Builder) -> tuple[str, str | None]:
    try:
        names = os.listdir(win_ext(str(b.temp)))
    except OSError:
        return "missing", None
    dirs = [
        os.path.join(str(b.temp), n)
        for n in names
        if n.lower().startswith("cleanup_disk_")
        and os.path.isdir(win_ext(os.path.join(str(b.temp), n)))
    ]
    if not dirs:
        return "missing", None
    if len(dirs) > 1:
        return "multiple", None
    return "ok", dirs[0]


def lib_has_engine(lib_dir: Path) -> bool:
    for p in lib_dir.rglob("*"):
        if p.is_file() and p.name.lower() == "clean_engine.ps1":
            return True
    return False


def _bat_label_section(text: str, label: str) -> str:
    """Extract lines from ``:label`` up to the next top-level ``:other`` label."""
    pat = re.compile(rf"(?im)^:{re.escape(label)}[ \t]*$")
    m = pat.search(text)
    if not m:
        return ""
    rest = text[m.end() :]
    m_end = re.search(r"(?m)^:[A-Za-z_][A-Za-z0-9_]*[ \t]*$", rest)
    return rest[: m_end.start()] if m_end else rest


def lib_supports_engine_for_group(lib_dir: Path, group: str) -> bool:
    """Best-effort check whether ``lib_dir`` routes ``group`` through clean_engine.ps1."""
    if not lib_has_engine(lib_dir):
        return False
    if group not in ("6", "7"):
        return True
    gt = lib_dir / "group_trash.bat"
    if not gt.is_file():
        return False
    try:
        text, _ = _decode_text(gt.read_bytes())
    except OSError:
        return False
    label = "clean" if group == "6" else "projects_menu"
    section = _bat_label_section(text, label).lower()
    return ("run_clean_engine" in section) or ("clean_engine" in section)


def find_report_extra_file(b: Builder, filename: str) -> tuple[str, str]:
    report_root = os.path.join(b.local, "cleanup-disk")
    if not os.path.isdir(win_ext(report_root)):
        return "missing", ""
    found: list[str] = []
    target = filename.lower()
    for root, dirs, files in os.walk(win_ext(report_root)):
        for f in files:
            if f.lower() == target:
                found.append(os.path.join(root, f))
    if len(found) > 1:
        return "multiple", f"files={found}"
    if not found:
        return "missing", ""
    try:
        text = read_bytes(found[0]).decode("utf-8", errors="replace")
    except OSError as e:
        return f"read-error:{getattr(e, 'winerror', e)}", ""
    return "file", text


def find_freed_file(b: Builder) -> tuple[str, list[str]]:
    status, cdir = find_cleanup_dir(b)
    if status != "ok" or not cdir:
        if status == "multiple":
            try:
                names = os.listdir(win_ext(str(b.temp)))
                return "multiple", sorted(
                    n for n in names if n.lower().startswith("cleanup_disk_")
                )
            except OSError:
                pass
        return "missing", []
    fp = os.path.join(cdir, "freed.txt")
    if not os.path.isfile(win_ext(fp)):
        return "missing-file", []
    try:
        text = read_bytes(fp).decode("utf-8", errors="replace")
    except OSError as e:
        return f"read-error:{getattr(e, 'winerror', e)}", []
    lines = [ln.strip() for ln in text.replace("\r\n", "\n").replace("\r", "\n").split("\n") if ln.strip()]
    return "file", lines


def find_result_file(b: Builder, normalized: bool = False) -> tuple[str, str]:
    report_root = os.path.join(b.local, "cleanup-disk")
    if not os.path.isdir(win_ext(report_root)):
        return "missing", ""
    found_files: list[str] = []
    found_dirs: list[str] = []
    for root, dirs, files in os.walk(win_ext(report_root)):
        # os.walk paths have \\?\ prefix; normalize for rel not needed
        for d in list(dirs):
            if d.lower() == "ket-qua-xoa.txt":
                found_dirs.append(os.path.join(root, d))
                dirs.remove(d)
        for f in files:
            if f.lower() == "ket-qua-xoa.txt":
                found_files.append(os.path.join(root, f))
    if found_dirs and found_files:
        return "multiple", f"files={found_files} dirs={found_dirs}"
    if len(found_dirs) > 1 or len(found_files) > 1:
        return "multiple", f"files={found_files} dirs={found_dirs}"
    if found_dirs:
        return "dir", ""
    if not found_files:
        return "missing", ""
    try:
        text = read_bytes(found_files[0]).decode("utf-8", errors="replace")
    except OSError as e:
        return f"read-error:{getattr(e, 'winerror', e)}", ""
    if normalized:
        text = normalize_text(text, b.sb)
    return "file", text


@dataclass
class SideResult:
    returncode: int
    stdout_norm: str
    stderr_norm: str
    counts: dict[str, str]
    freed_status: str
    freed_lines: list[str]
    result_status: str
    result_norm: str
    tree: dict[str, tuple]
    engine_error: str | None = None
    runner: str = ""
    extra_report_status: str = ""
    extra_report_norm: str = ""


def build_side(
    case: CaseDef,
    side_root: Path,
    lib_dir: Path,
    now: float,
    subst_letter: str | None,
    subst_target: str | None,
) -> Builder:
    sandbox = str(side_root / "s")
    workdir = side_root / "w"
    workdir.mkdir(parents=True, exist_ok=True)
    os.makedirs(sandbox, exist_ok=True)
    ctx = {"drive_letter": subst_letter} if subst_letter else {}
    b = Builder(sandbox, now, ctx)
    cfg = case.build(b) or {}
    b.finish()
    write_manifest(str(workdir / "manifest.tsv"), b.entries)
    return b, cfg, workdir


def execute_side(
    case: CaseDef,
    b: Builder,
    cfg: dict,
    workdir: Path,
    lib_dir: Path,
    subst_letter: str | None,
    subst_target: str | None,
) -> SideResult:
    # Mandatory safety gate before every clean.
    verify_manifest_safety(
        b.entries,
        b.sb,
        subst_letter=subst_letter,
        subst_target=subst_target,
        require_subst_prefix=case.is_trash,
    )
    roots_path = None
    roots = cfg.get("roots")
    if roots:
        roots_path = workdir / "roots.txt"
        roots_path.write_bytes(("\r\n".join(roots) + "\r\n").encode("utf-8"))
    write_run_bat(workdir, lib_dir, b.sb, case, cfg, roots_path, workdir / "manifest.tsv")
    env = make_child_env(b, cfg.get("extra_env"))
    try:
        rc, out_b, err_b = run_bat(workdir / "run.bat", workdir, env, stdin_data=case.stdin_data)
    finally:
        b.release_locks()
    if rc != 0:
        raise RuntimeError(
            f"generated bat exited with {rc}; stdout={out_b.decode('utf-8', errors='replace')!r}; "
            f"stderr={err_b.decode('utf-8', errors='replace')!r}"
        )
    stdout = out_b.decode("utf-8", errors="replace")
    stderr = err_b.decode("utf-8", errors="replace")
    subst_prefix = (subst_letter + ":\\") if subst_letter else None
    stdout_norm = normalize_text(stdout, b.sb, subst_prefix)
    stderr_norm = normalize_text(stderr, b.sb, subst_prefix)
    counts = parse_counts(stdout_norm)
    engine_error = None
    runner = ""
    manifest_path = workdir / "manifest.tsv"
    is_cancelled_g7 = (
        case.entry_point == "projects_menu"
        and (case.stdin_data or b"").rstrip(b"\r\n") != b"XOA"
    )
    if is_cancelled_g7:
        runner = "cancelled"
    elif manifest_path.is_file():
        expect_engine = lib_supports_engine_for_group(lib_dir, case.group)
        cstat, cdir = find_cleanup_dir(b)
        cf = os.path.join(cdir, "clean_counts.txt") if (cstat == "ok" and cdir) else None
        has_counts = bool(cf and os.path.isfile(win_ext(cf)))
        if expect_engine:
            if cstat != "ok" or not cdir:
                engine_error = (
                    f"engine did not run: CLEANUP_DIR missing or ambiguous ({cstat})"
                )
                runner = "missing"
            elif not has_counts:
                engine_error = "engine did not run: clean_counts.txt missing in CLEANUP_DIR"
                runner = "old"
            else:
                try:
                    raw = read_bytes(cf).decode("utf-8", errors="replace")
                    first = raw.replace("\r\n", "\n").replace("\r", "\n").split("\n")[0].strip()
                    parts = first.split("|")
                    vals = []
                    for part in parts[:3]:
                        vals.append(str(int(part)) if part.strip().isdigit() else part.strip())
                    expected = [counts.get("DEL", "0"), counts.get("SKIP", "0"), counts.get("ERR", "0")]
                    if len(parts) < 3 or vals != expected:
                        engine_error = (
                            "engine did not run: clean_counts.txt "
                            f"{first!r} does not match reported counts {expected!r}"
                        )
                        runner = "mismatch"
                    else:
                        runner = "engine"
                except Exception as e:
                    engine_error = f"engine did not run: invalid clean_counts.txt ({e})"
                    runner = "error"
        else:
            if has_counts:
                try:
                    raw = read_bytes(cf).decode("utf-8", errors="replace")
                    first = raw.replace("\r\n", "\n").replace("\r", "\n").split("\n")[0].strip()
                    parts = first.split("|")
                    vals = [
                        str(int(p)) if p.strip().isdigit() else p.strip() for p in parts[:3]
                    ]
                    expected = [counts.get("DEL", "0"), counts.get("SKIP", "0"), counts.get("ERR", "0")]
                    runner = "engine" if (len(parts) >= 3 and vals == expected) else "old"
                except Exception:
                    runner = "old"
            else:
                runner = "old"
    freed_status, freed_lines = find_freed_file(b)
    if freed_status not in ("file",):
        raise RuntimeError(f"freed file not found after clean: {freed_status} {freed_lines}")
    result_status, result_text = find_result_file(b)
    result_norm = normalize_text(result_text, b.sb, subst_prefix) if result_status == "file" else ""
    extra_status = ""
    extra_norm = ""
    if case.entry_point == "projects_menu":
        extra_status, extra_text = find_report_extra_file(b, "du-an-trong-thung-rac.txt")
        extra_norm = normalize_text(extra_text, b.sb, subst_prefix) if extra_status == "file" else ""
    tree = snapshot_tree(b.sb)
    return SideResult(
        rc,
        stdout_norm,
        stderr_norm,
        counts,
        freed_status,
        freed_lines,
        result_status,
        result_norm,
        tree,
        engine_error,
        runner,
        extra_status,
        extra_norm,
    )


# ---------------------------------------------------------------------------
# Comparison and case execution


def diff_tree(a: dict[str, tuple], b: dict[str, tuple]) -> list[str]:
    diffs: list[str] = []
    for key in sorted(set(a) | set(b), key=lambda s: s.lower()):
        if key not in a:
            diffs.append(f"new-only {key}: {b[key]}")
        elif key not in b:
            diffs.append(f"old-only {key}: {a[key]}")
        elif a[key] != b[key]:
            diffs.append(f"changed {key}: old={a[key]} new={b[key]}")
    return diffs


def diff_text(label: str, a: str, b: str, limit: int = 30) -> list[str]:
    if a == b:
        return []
    lines = list(
        difflib.unified_diff(
            a.splitlines(),
            b.splitlines(),
            fromfile=f"old {label}",
            tofile=f"new {label}",
            lineterm="",
        )
    )
    if len(lines) > limit:
        lines = lines[:limit] + [f"... ({len(lines) - limit} more diff lines)"]
    return lines


def compare_side_results(old: SideResult, new: SideResult) -> list[str]:
    diffs: list[str] = []
    if old.engine_error or new.engine_error:
        diffs.append(
            f"engine check: old={old.engine_error or 'ok'} new={new.engine_error or 'ok'}"
        )
    if old.returncode != new.returncode:
        diffs.append(f"returncode: old={old.returncode} new={new.returncode}")
    td = diff_tree(old.tree, new.tree)
    if td:
        diffs.append(f"file tree differs ({len(td)} entries):")
        diffs.extend("  " + x for x in td[:80])
        if len(td) > 80:
            diffs.append(f"  ... ({len(td) - 80} more tree differences)")
    if old.counts != new.counts:
        diffs.append(f"counts: old={old.counts} new={new.counts}")
    if (old.freed_status, old.freed_lines) != (new.freed_status, new.freed_lines):
        diffs.append(
            f"freed file: old=({old.freed_status}, {old.freed_lines}) "
            f"new=({new.freed_status}, {new.freed_lines})"
        )
    if old.result_status != new.result_status:
        diffs.append(f"result file status: old={old.result_status} new={new.result_status}")
    elif old.result_norm != new.result_norm:
        diffs.append("result lines differ:")
        diffs.extend("  " + x for x in diff_text("result file", old.result_norm, new.result_norm))
    if old.extra_report_status or new.extra_report_status:
        if old.extra_report_status != new.extra_report_status:
            diffs.append(
                f"du-an-trong-thung-rac.txt status: old={old.extra_report_status} new={new.extra_report_status}"
            )
        elif old.extra_report_norm != new.extra_report_norm:
            diffs.append("du-an-trong-thung-rac.txt differs:")
            diffs.extend(
                "  " + x
                for x in diff_text("du-an-trong-thung-rac.txt", old.extra_report_norm, new.extra_report_norm)
            )
    if old.stdout_norm != new.stdout_norm:
        diffs.append("stdout differs:")
        diffs.extend("  " + x for x in diff_text("stdout", old.stdout_norm, new.stdout_norm))
    if old.stderr_norm != new.stderr_norm:
        diffs.append("stderr differs:")
        diffs.extend("  " + x for x in diff_text("stderr", old.stderr_norm, new.stderr_norm))
    return diffs


def choose_free_drive() -> str | None:
    mask = _k32.GetLogicalDrives()
    for letter in "ZYXWVUTSRQPONMLKJIHGFED":
        bit = 1 << (ord(letter) - ord("A"))
        if mask & bit:
            continue
        if query_dos_device(letter) is not None:
            continue
        if os.path.exists(f"{letter}:\\"):
            continue
        return letter
    return None


def subst_map(letter: str, target: str) -> None:
    subst = os.path.join(os.environ.get("SystemRoot", r"C:\Windows"), "System32", "subst.exe")
    r = subprocess.run(
        [subst, f"{letter}:", target],
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        creationflags=0x08000000,
    )
    if r.returncode != 0:
        raise OSError(f"subst {letter}: failed: {r.stderr.strip() or r.stdout.strip()}")
    if not os.path.exists(f"{letter}:\\"):
        raise OSError(f"subst {letter}: did not produce a drive")
    # Verify via QueryDosDeviceW that it really maps to this sandbox target.
    verify_subst_target(letter, target)


def subst_unmap(letter: str) -> None:
    subst = os.path.join(os.environ.get("SystemRoot", r"C:\Windows"), "System32", "subst.exe")
    subprocess.run(
        [subst, f"{letter}:", "/D"],
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        creationflags=0x08000000,
    )


def _strip_count_lines(text: str) -> str:
    return "\n".join(
        line for line in text.split("\n") if not re.match(r"^CLEANUP_(DEL|SKIP|ERR)_COUNT=", line)
    )


def _format_bytes_expected(n: int) -> str:
    units = ["B", "KB", "MB", "GB", "TB"]
    value = float(n)
    idx = 0
    while value >= 1024 and idx < 4:
        value /= 1024
        idx += 1
    return f"{value:.2f} {units[idx]}"


def _validate_explicit_percent_caret(
    old: SideResult, new: SideResult, b_old: Builder, b_new: Builder
) -> list[str]:
    diffs: list[str] = []

    def fail(msg: str) -> None:
        diffs.append(f"explicit expectation mismatch: {msg}")

    entries = [e for e in b_new.entries if e.group == "3"]
    rels = []
    expected_new_lines = []
    total_size = 0
    for e in entries:
        rel = os.path.relpath(e.path, b_new.sb).replace("\\", "/")
        rels.append(rel)
        total_size += e.size
        expected_new_lines.append("  [ĐÃ XÓA] " + normalize_text(e.path, b_new.sb))
    if not rels:
        fail("no group 3 entries in fixture")
    if old.returncode != 0 or new.returncode != 0:
        fail(f"return codes old={old.returncode} new={new.returncode}, expected both 0")
    if old.stderr_norm != new.stderr_norm:
        fail(f"stderr differs: old={old.stderr_norm!r} new={new.stderr_norm!r}")
    if _strip_count_lines(old.stdout_norm) != _strip_count_lines(new.stdout_norm):
        fail("stdout differs outside count lines")
    relset = set(rels)
    for rel in rels:
        if rel not in old.tree:
            fail(f"old did not keep {rel!r}")
        elif old.tree[rel][0] != "file":
            fail(f"old kept {rel!r} with unexpected type {old.tree[rel]!r}")
        if rel in new.tree:
            fail(f"new did not delete {rel!r}")
    old_rest = {k: v for k, v in old.tree.items() if k not in relset}
    new_rest = {k: v for k, v in new.tree.items() if k not in relset}
    if old_rest != new_rest:
        for line in diff_tree(old_rest, new_rest):
            fail(f"unexpected tree difference: {line}")
    exp_old_counts = {"DEL": "0", "SKIP": str(len(rels)), "ERR": "0"}
    exp_new_counts = {"DEL": str(len(rels)), "SKIP": "0", "ERR": "0"}
    if old.counts != exp_old_counts:
        fail(f"old counts {old.counts} expected {exp_old_counts}")
    if new.counts != exp_new_counts:
        fail(f"new counts {new.counts} expected {exp_new_counts}")
    if old.freed_status != "file" or old.freed_lines != []:
        fail(f"old freed file expected empty, got status={old.freed_status} lines={old.freed_lines}")
    exp_freed = [str(e.size) for e in entries]
    if new.freed_status != "file" or new.freed_lines != exp_freed:
        fail(f"new freed file expected {exp_freed}, got status={new.freed_status} lines={new.freed_lines}")
    if old.result_status != "file" or new.result_status != "file":
        fail(f"result file statuses old={old.result_status} new={new.result_status}, expected file/file")
        return diffs
    old_lines = old.result_norm.split("\n")
    new_lines = new.result_norm.split("\n")
    if len(old_lines) != len(new_lines):
        fail(f"result line count old={len(old_lines)} new={len(new_lines)}")
        return diffs
    old_item_idx = [i for i, line in enumerate(old_lines) if line.startswith("  [")]
    new_item_idx = [i for i, line in enumerate(new_lines) if line.startswith("  [")]
    if len(old_item_idx) != len(rels) or len(new_item_idx) != len(rels):
        fail(
            f"result item line counts old={len(old_item_idx)} new={len(new_item_idx)}, expected {len(rels)}"
        )
        return diffs
    if old_item_idx != new_item_idx:
        fail(f"result item line positions differ old={old_item_idx} new={new_item_idx}")
    old_item_set = set(old_item_idx)
    new_pos_to_expected = {idx: expected_new_lines[j] for j, idx in enumerate(new_item_idx)}
    for idx, old_line in enumerate(old_lines):
        new_line = new_lines[idx]
        if idx in old_item_set:
            if not old_line.startswith("  [BỎ QUA] "):
                fail(f"old result line {idx} is not skipped: {old_line!r}")
        elif idx in new_pos_to_expected:
            expected = new_pos_to_expected[idx]
            if new_line != expected:
                fail(f"new result line {idx} expected {expected!r}, got {new_line!r}")
        else:
            if old_line.startswith("Đã giải phóng:"):
                exp_old_footer = "Đã giải phóng: 0.00 B"
                exp_new_footer = "Đã giải phóng: " + _format_bytes_expected(total_size)
                if old_line != exp_old_footer:
                    fail(f"old freed footer {old_line!r}, expected {exp_old_footer!r}")
                if new_line != exp_new_footer:
                    fail(f"new freed footer {new_line!r}, expected {exp_new_footer!r}")
            elif old_line != new_line:
                fail(f"unexpected result line difference at {idx}: old={old_line!r} new={new_line!r}")
    return diffs


def _validate_explicit_control_char(
    old: SideResult, new: SideResult, b_old: Builder, b_new: Builder
) -> list[str]:
    diffs: list[str] = []

    def fail(msg: str) -> None:
        diffs.append(f"explicit expectation mismatch: {msg}")

    entries = [e for e in b_new.entries if e.group == "3"]
    if len(entries) != 1:
        fail(f"expected exactly one manifest item, got {len(entries)}")
        return diffs
    entry = entries[0]
    rel = os.path.relpath(entry.path, b_new.sb).replace("\\", "/")
    if old.returncode != 0 or new.returncode != 0:
        fail(f"return codes old={old.returncode} new={new.returncode}, expected both 0")
    if old.stderr_norm != new.stderr_norm:
        fail(f"stderr differs: old={old.stderr_norm!r} new={new.stderr_norm!r}")
    if old.stdout_norm != new.stdout_norm:
        fail("stdout differs (expected only the result text to differ)")
    if old.tree != new.tree:
        for line in diff_tree(old.tree, new.tree):
            fail(f"tree must stay identical: {line}")
    if rel not in old.tree or rel not in new.tree:
        fail(f"file must stay on both sides: {rel!r}")
    exp_counts = {"DEL": "0", "SKIP": "1", "ERR": "0"}
    if old.counts != exp_counts:
        fail(f"old counts {old.counts} expected {exp_counts}")
    if new.counts != exp_counts:
        fail(f"new counts {new.counts} expected {exp_counts}")
    if old.freed_status != "file" or old.freed_lines != []:
        fail(f"old freed expected empty, got {old.freed_status} {old.freed_lines}")
    if new.freed_status != "file" or new.freed_lines != []:
        fail(f"new freed expected empty, got {new.freed_status} {new.freed_lines}")
    if old.result_status != "file" or new.result_status != "file":
        fail(f"result file statuses old={old.result_status} new={new.result_status}, expected file/file")
        return diffs
    old_lines = old.result_norm.split("\n")
    new_lines = new.result_norm.split("\n")
    if len(old_lines) != len(new_lines):
        fail(f"result line count old={len(old_lines)} new={len(new_lines)}")
        return diffs
    norm_path = "<SANDBOX>\\" + os.path.relpath(entry.path, b_new.sb)
    exp_old_line = "  [BỎ QUA] " + norm_path
    exp_new_line = "  [BỎ QUA] " + norm_path.replace(chr(0x7F), "?")
    old_item_idx = [i for i, line in enumerate(old_lines) if line.startswith("  [")]
    new_item_idx = [i for i, line in enumerate(new_lines) if line.startswith("  [")]
    if old_item_idx != [3] or new_item_idx != [3]:
        # The result header is 3 lines (title, time, blank line).
        fail(f"result item line positions old={old_item_idx} new={new_item_idx}, expected [3]")
        return diffs
    if old_lines[3] != exp_old_line:
        fail(f"old result line {old_lines[3]!r}, expected {exp_old_line!r}")
    if new_lines[3] != exp_new_line:
        fail(f"new result line {new_lines[3]!r}, expected {exp_new_line!r}")
    for idx in range(len(old_lines)):
        if idx == 3:
            continue
        if old_lines[idx] != new_lines[idx]:
            fail(f"unexpected result line difference at {idx}: old={old_lines[idx]!r} new={new_lines[idx]!r}")
    return diffs


def _validate_explicit_both_engine_percent_caret(
    old: SideResult, new: SideResult, b_old: Builder, b_new: Builder
) -> list[str]:
    """Both sides have the group 3 engine: require exact equality and new behavior on both."""
    diffs = list(compare_side_results(old, new))

    def fail(msg: str) -> None:
        diffs.append(f"explicit both-engine mismatch: {msg}")

    entries = [e for e in b_new.entries if e.group == "3"]
    if not entries:
        fail("no group 3 entries in fixture")
        return diffs
    rels = [os.path.relpath(e.path, b_new.sb).replace("\\", "/") for e in entries]
    exp_counts = {"DEL": str(len(rels)), "SKIP": "0", "ERR": "0"}
    exp_freed = [str(e.size) for e in entries]
    total_size = sum(e.size for e in entries)
    exp_lines = ["  [ĐÃ XÓA] " + normalize_text(e.path, b_new.sb) for e in entries]
    exp_footer = "Đã giải phóng: " + _format_bytes_expected(total_size)

    for label, res in (("old", old), ("new", new)):
        if res.returncode != 0:
            fail(f"{label} return code {res.returncode}, expected 0")
        for rel in rels:
            if rel in res.tree:
                fail(f"{label} did not delete {rel!r}")
        if res.counts != exp_counts:
            fail(f"{label} counts {res.counts}, expected {exp_counts}")
        if res.freed_status != "file" or res.freed_lines != exp_freed:
            fail(f"{label} freed file ({res.freed_status}, {res.freed_lines}), expected {exp_freed}")
        if res.result_status != "file":
            fail(f"{label} result status {res.result_status!r}, expected 'file'")
            continue
        lines = res.result_norm.split("\n")
        item_lines = [ln for ln in lines if ln.startswith("  [")]
        if item_lines != exp_lines:
            fail(f"{label} result item lines {item_lines!r}, expected {exp_lines!r}")
        footers = [ln for ln in lines if ln.startswith("Đã giải phóng:")]
        if footers != [exp_footer]:
            fail(f"{label} freed footer {footers!r}, expected {[exp_footer]!r}")
    return diffs


def _validate_explicit_both_engine_control_char(
    old: SideResult, new: SideResult, b_old: Builder, b_new: Builder
) -> list[str]:
    """Both sides have the group 3 engine: require exact equality and '?' sanitization on both."""
    diffs = list(compare_side_results(old, new))

    def fail(msg: str) -> None:
        diffs.append(f"explicit both-engine mismatch: {msg}")

    entries = [e for e in b_new.entries if e.group == "3"]
    if len(entries) != 1:
        fail(f"expected exactly one manifest item, got {len(entries)}")
        return diffs
    entry = entries[0]
    rel = os.path.relpath(entry.path, b_new.sb).replace("\\", "/")
    exp_counts = {"DEL": "0", "SKIP": "1", "ERR": "0"}
    norm_path = "<SANDBOX>\\" + os.path.relpath(entry.path, b_new.sb)
    exp_line = "  [BỎ QUA] " + norm_path.replace(chr(0x7F), "?")

    for label, res in (("old", old), ("new", new)):
        if res.returncode != 0:
            fail(f"{label} return code {res.returncode}, expected 0")
        if rel not in res.tree:
            fail(f"{label} did not keep {rel!r}")
        if res.counts != exp_counts:
            fail(f"{label} counts {res.counts}, expected {exp_counts}")
        if res.freed_status != "file" or res.freed_lines != []:
            fail(f"{label} freed file ({res.freed_status}, {res.freed_lines}), expected empty")
        if res.result_status != "file":
            fail(f"{label} result status {res.result_status!r}, expected 'file'")
            continue
        lines = res.result_norm.split("\n")
        item_idx = [i for i, ln in enumerate(lines) if ln.startswith("  [")]
        if item_idx != [3]:
            fail(f"{label} result item line positions {item_idx}, expected [3]")
        elif lines[3] != exp_line:
            fail(f"{label} result line {lines[3]!r}, expected {exp_line!r}")
    return diffs


def validate_explicit(
    kind: str,
    old: SideResult,
    new: SideResult,
    b_old: Builder,
    b_new: Builder,
    *,
    both_engine: bool = False,
) -> list[str]:
    if kind == "percent_caret":
        if both_engine:
            return _validate_explicit_both_engine_percent_caret(old, new, b_old, b_new)
        return _validate_explicit_percent_caret(old, new, b_old, b_new)
    if kind == "control_char":
        if both_engine:
            return _validate_explicit_both_engine_control_char(old, new, b_old, b_new)
        return _validate_explicit_control_char(old, new, b_old, b_new)
    raise RuntimeError(f"unknown explicit expectation kind: {kind}")


@dataclass
class CaseOutcome:
    name: str
    skipped: bool = False
    skip_reason: str = ""
    diffs: list[str] = field(default_factory=list)
    not_applicable: bool = False
    explicit_checked: bool = False
    runner_info: str = ""


def run_case(
    case: CaseDef, base: Path, libs: dict[str, Path], explicit_mode: str = "expect_engine_diff"
) -> CaseOutcome:
    if _STOP_EVENT.is_set():
        raise StopRun("run aborted")
    if case.explicit and explicit_mode == "not_applicable":
        return CaseOutcome(
            case.name,
            skipped=True,
            skip_reason=(
                "not applicable: explicit expected difference requires clean_engine.ps1 "
                "on the new side (or --force-fallback for the identical-fallback check)"
            ),
            not_applicable=True,
        )
    case_dir = base / "c" / case.name
    old_side = case_dir / "old"
    new_side = case_dir / "new"
    (old_side / "w").mkdir(parents=True, exist_ok=True)
    (new_side / "w").mkdir(parents=True, exist_ok=True)
    now = time.time()
    subst_letter = None
    if case.use_subst:
        if not _SUBST_LOCK.acquire(blocking=False):
            # only one subst case exists, but wait if another process/case holds it
            _SUBST_LOCK.acquire()
        try:
            subst_letter = choose_free_drive()
            if subst_letter is None:
                raise NotCovered("no free drive letter for subst")
            # build both sandboxes first (target paths must exist for subst)
            old_target_init = os.path.join(str(old_side / "s"), case.subst_subdir)
            new_target_init = os.path.join(str(new_side / "s"), case.subst_subdir)
            b_old, cfg_old, w_old = build_side(
                case, old_side, libs["old"], now, subst_letter, old_target_init
            )
            b_new, cfg_new, w_new = build_side(
                case, new_side, libs["new"], now, subst_letter, new_target_init
            )
            old_target = os.path.join(b_old.sb, case.subst_subdir)
            new_target = os.path.join(b_new.sb, case.subst_subdir)
            try:
                try:
                    subst_map(subst_letter, old_target)
                except OSError as e:
                    b_old.release_locks()
                    b_new.release_locks()
                    raise NotCovered(f"subst mapping failed: {e}")
                old_res = execute_side(
                    case, b_old, cfg_old, w_old, libs["old"], subst_letter, old_target
                )
            except Exception:
                b_old.release_locks()
                b_new.release_locks()
                raise
            finally:
                subst_unmap(subst_letter)
                verify_subst_unmapped(subst_letter)
            try:
                try:
                    subst_map(subst_letter, new_target)
                except OSError as e:
                    b_new.release_locks()
                    raise NotCovered(f"subst mapping failed: {e}")
                new_res = execute_side(
                    case, b_new, cfg_new, w_new, libs["new"], subst_letter, new_target
                )
            except Exception:
                b_new.release_locks()
                raise
            finally:
                subst_unmap(subst_letter)
                verify_subst_unmapped(subst_letter)
            diffs = compare_side_results(old_res, new_res)
            rinfo = f"old={old_res.runner} new={new_res.runner}" if case.is_trash else ""
            return CaseOutcome(case.name, diffs=diffs, runner_info=rinfo)
        finally:
            _SUBST_LOCK.release()

    b_old, cfg_old, w_old = build_side(case, old_side, libs["old"], now, None, None)
    b_new, cfg_new, w_new = build_side(case, new_side, libs["new"], now, None, None)
    try:
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as inner:
            f_old = inner.submit(execute_side, case, b_old, cfg_old, w_old, libs["old"], None, None)
            f_new = inner.submit(execute_side, case, b_new, cfg_new, w_new, libs["new"], None, None)
            try:
                old_res = f_old.result()
                new_res = f_new.result()
            except Exception:
                b_old.release_locks()
                b_new.release_locks()
                abort_all_procs()
                raise
    finally:
        b_old.release_locks()
        b_new.release_locks()
    if case.explicit:
        if explicit_mode == "not_applicable":
            return CaseOutcome(
                case.name,
                skipped=True,
                skip_reason=(
                    "not applicable: explicit expected difference requires clean_engine.ps1 "
                    "on the new side (or --force-fallback for the identical-fallback check)"
                ),
                not_applicable=True,
            )
        if explicit_mode == "same":
            diffs = compare_side_results(old_res, new_res)
            return CaseOutcome(case.name, diffs=diffs)
        errs = validate_explicit(
            case.explicit,
            old_res,
            new_res,
            b_old,
            b_new,
            both_engine=(explicit_mode == "both_engine"),
        )
        return CaseOutcome(case.name, diffs=errs, explicit_checked=True)
    diffs = compare_side_results(old_res, new_res)
    return CaseOutcome(case.name, diffs=diffs)


# ---------------------------------------------------------------------------
# CLI / library preparation


def extract_ref_lib(ref: str, workdir: Path, repo_root: Path) -> Path:
    workdir.mkdir(parents=True, exist_ok=True)
    r = subprocess.run(
        ["git", "-c", "core.autocrlf=true", "archive", ref, "windows/lib"],
        cwd=str(repo_root),
        stdin=subprocess.DEVNULL,
        capture_output=True,
    )
    if r.returncode != 0:
        raise RuntimeError(
            f"git archive {ref} windows/lib failed: {r.stderr.decode('utf-8', errors='replace').strip()}"
        )
    with tarfile.open(fileobj=io.BytesIO(r.stdout), mode="r:") as tf:
        for member in tf.getmembers():
            name = member.name.replace("\\", "/").rstrip("/")
            if name not in ("windows", "windows/lib") and not name.startswith("windows/lib/"):
                raise RuntimeError(f"unexpected path in git archive: {member.name}")
            if ".." in Path(name).parts or name.startswith("/"):
                raise RuntimeError(f"unsafe path in git archive: {member.name}")
        tf.extractall(workdir, filter="data")
    lib = workdir / "windows" / "lib"
    if not (lib / "common.bat").is_file():
        raise RuntimeError(f"git ref {ref} does not contain windows/lib/common.bat")
    return lib


def copy_lib(src: Path, dest: Path) -> None:
    if not src.is_dir():
        raise RuntimeError(f"not a directory: {src}")
    if not (src / "common.bat").is_file():
        raise RuntimeError(f"missing common.bat in lib dir: {src}")
    shutil.copytree(src, dest, dirs_exist_ok=False)
    for p in dest.rglob("*"):
        if p.is_file():
            _ensure_crlf_bat(p)


NOT_COVERED_STATIC = [
    "elevated-only roots for groups 2/3/5 (%SystemRoot%\\Temp, Logs\\CBS, Minidump, Prefetch, "
    "%ProgramData%\\Microsoft\\Windows\\WER, other user profiles): CLEANUP_ELEVATED=0 is mandatory",
    "Group 5 Go toolchain-resolved GOCACHE/GOMODCACHE outside USERPROFILE: go is not on the "
    "controlled PATH; the sandbox fallback roots are covered",
]


def main(argv: list[str] | None = None) -> int:
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--old", help="old windows/lib directory")
    parser.add_argument("--old-ref", help="git ref to extract instead of --old")
    parser.add_argument("--new", required=True, help="new windows/lib directory")
    parser.add_argument("--case", action="append", help="run only this case (repeatable)")
    parser.add_argument("--keep", action="store_true", help="keep temporary sandboxes")
    parser.add_argument(
        "--force-fallback",
        action="store_true",
        help="remove clean_engine.ps1 from the new lib copy to compare the fallback path",
    )
    args = parser.parse_args(argv)

    if bool(args.old) == bool(args.old_ref):
        parser.error("provide exactly one of --old and --old-ref")

    repo_root = Path(__file__).resolve().parents[2]
    start = time.monotonic()
    base = Path(tempfile.mkdtemp(prefix="compare_clean_"))
    base_str = str(base)
    libs: dict[str, Path] = {}
    not_covered: list[str] = list(NOT_COVERED_STATIC)
    exit_code = 2
    fatal_reason = ""
    selected: list[CaseDef] = []
    outcomes: dict[str, CaseOutcome] = {}
    errors: list[tuple[str, Exception]] = []
    passed: list[str] = []
    failed: list[str] = []
    skipped: list[str] = []
    missing: list[str] = []
    not_applicable: list[str] = []
    explicit_checked_count = 0
    real_rb_before: dict[str, set[str] | None] = {}
    try:
        try:
            cur_sid = get_current_user_sid()
            real_rb_before = snapshot_real_recycle_bins(cur_sid)
            summary_rb = ", ".join(
                f"{k}={'unreadable' if v is None else len(v)}"
                for k, v in sorted(real_rb_before.items())
            )
            print(f"Real recycle bin guard (read-only): {summary_rb or 'none found'}", flush=True)
        except Exception as e:
            print(f"WARNING: could not snapshot real recycle bins: {e}", flush=True)
        libs["old"] = base / "l" / "old"
        libs["new"] = base / "l" / "new"
        libs["old"].parent.mkdir(parents=True, exist_ok=True)
        if args.old_ref:
            extracted = extract_ref_lib(args.old_ref, base / "x" / "old", repo_root)
            copy_lib(extracted, libs["old"])
        else:
            copy_lib(Path(args.old), libs["old"])
        copy_lib(Path(args.new), libs["new"])
        if args.force_fallback:
            removed = []
            for eng in sorted(libs["new"].rglob("clean_engine.ps1")):
                if eng.is_file():
                    removed.append(str(eng.relative_to(libs["new"])))
                    eng.unlink()
            print(
                f"Force fallback on new side: removed {len(removed)} clean_engine.ps1 "
                f"from the copy ({removed})",
                flush=True,
            )

        patches = {}
        for side in ("old", "new"):
            try:
                patches[side] = patch_lib(libs[side])
            except Exception as e:
                fatal_reason = f"running-app patch failed for --{side}: {e}"
                print(f"ERROR: {fatal_reason}", flush=True)
                exit_code = 2
                return 2
        print(f"Patched running-app controls: old({patches['old']}); new({patches['new']})", flush=True)
        if args.force_fallback:
            explicit_mode = "same"
        else:
            old_has_g3_engine = lib_supports_engine_for_group(libs["old"], "3")
            new_has_g3_engine = lib_supports_engine_for_group(libs["new"], "3")
            if old_has_g3_engine and new_has_g3_engine:
                explicit_mode = "both_engine"
            elif new_has_g3_engine:
                explicit_mode = "expect_engine_diff"
            else:
                explicit_mode = "not_applicable"
        print(f"Explicit-difference mode: {explicit_mode}", flush=True)

        selected = CASES
        if args.case:
            want = set(args.case)
            known = {c.name for c in CASES}
            unknown = [n for n in args.case if n not in known]
            if unknown:
                names = ", ".join(c.name for c in CASES)
                fatal_reason = f"unknown case {unknown!r}"
                print(f"ERROR: unknown case {unknown!r}. Available: {names}", file=sys.stderr)
                exit_code = 2
                return 2
            selected = [c for c in CASES if c.name in want]
        print(f"Running {len(selected)} case(s)...", flush=True)

        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
            futures = {
                ex.submit(run_case, c, base, libs, explicit_mode): c for c in selected
            }
            try:
                for fut in concurrent.futures.as_completed(futures):
                    c = futures[fut]
                    try:
                        outcomes[c.name] = fut.result()
                    except NotCovered as e:
                        outcomes[c.name] = CaseOutcome(c.name, skipped=True, skip_reason=str(e))
                    except StopRun as e:
                        errors.append((c.name, e))
                        abort_all_procs()
                        for pending in futures:
                            pending.cancel()
                    except Exception as e:
                        errors.append((c.name, e))
                        abort_all_procs()
                        for pending in futures:
                            pending.cancel()
            finally:
                if errors:
                    abort_all_procs()
                    for pending in futures:
                        pending.cancel()

        if errors:
            for cname, e in errors:
                print(f"STOPPED in case {cname}: {type(e).__name__}: {e}", flush=True)
            exit_code = 2
            fatal_reason = "run stopped with error"
        else:
            exit_code = 0
            for c in selected:
                oc = outcomes.get(c.name)
                if oc is None:
                    print(f"FAIL {c.name}: missing outcome (case did not run)", flush=True)
                    missing.append(c.name)
                    continue
                if oc.explicit_checked:
                    explicit_checked_count += 1
                if oc.skipped:
                    if oc.not_applicable:
                        print(f"NOT APPLICABLE {c.name}: {oc.skip_reason}", flush=True)
                        not_applicable.append(c.name)
                    else:
                        not_covered.append(f"{c.name}: {oc.skip_reason}")
                        print(f"NOT COVERED: {c.name} ({oc.skip_reason})", flush=True)
                        skipped.append(c.name)
                elif oc.diffs:
                    rtag = f" [runner: {oc.runner_info}]" if oc.runner_info else ""
                    print(f"FAIL {c.name}{rtag}: {len(oc.diffs)} difference(s)", flush=True)
                    for d in oc.diffs:
                        print(f"  {d}", flush=True)
                    failed.append(c.name)
                else:
                    suffix = " (explicit expected difference verified)" if oc.explicit_checked else ""
                    rtag = f" [runner: {oc.runner_info}]" if oc.runner_info else ""
                    print(f"PASS {c.name}{rtag}{suffix}", flush=True)
                    passed.append(c.name)
            if failed:
                exit_code = 1
                fatal_reason = "differences found"
            elif missing:
                exit_code = 2
                fatal_reason = "missing case outcome"
            elif not selected:
                exit_code = 2
                fatal_reason = "zero selected cases"
            elif not_applicable:
                exit_code = 2
                fatal_reason = "explicit-difference cases are not applicable on this run"
            elif not passed:
                exit_code = 2
                fatal_reason = "zero executed cases"
            elif skipped:
                exit_code = 2
                fatal_reason = "skipped cases were not executed"
            elif len(passed) != len(selected):
                exit_code = 2
                fatal_reason = "not every selected case matched"
            else:
                exit_code = 0
    except StopRun as e:
        print(f"STOPPED: safety check failed: {e}", flush=True)
        exit_code = 2
        fatal_reason = f"safety check failed: {e}"
    except Exception as e:
        print(f"ERROR: {type(e).__name__}: {e}", flush=True)
        exit_code = 2
        fatal_reason = f"{type(e).__name__}: {e}"
    finally:
        if real_rb_before:
            rb_problems = verify_real_recycle_bins_intact(real_rb_before)
            if rb_problems:
                for p in rb_problems:
                    print(f"SAFETY FAILURE: {p}", flush=True)
                exit_code = 2
                fatal_reason = "REAL RECYCLE BIN ENTRY DISAPPEARED"
            else:
                print("Real recycle bin guard: OK (no entries disappeared)", flush=True)
        elapsed = time.monotonic() - start
        print(f"\nElapsed: {elapsed:.1f}s", flush=True)
        for note in not_covered:
            print(f"NOT COVERED: {note}", flush=True)
        if args.keep:
            print(f"Kept sandboxes at: {base_str}", flush=True)
        else:
            remove_tree(base_str)
        summary = (
            f"{len(passed)} matched, {len(failed)} failed, "
            f"{len(skipped)} skipped, {len(not_applicable)} not applicable, "
            f"{len(missing)} missing ({len(selected)} selected; "
            f"explicit expected differences checked: {explicit_checked_count})"
        )
        if (
            exit_code == 0
            and len(selected) > 0
            and len(passed) == len(selected)
            and not failed
            and not skipped
            and not not_applicable
            and not missing
            and not errors
        ):
            print(
                f"RESULT: ALL {len(passed)} EXECUTED CASES MATCHED "
                f"({len(skipped)} skipped, {len(not_applicable)} not applicable; "
                f"explicit expected differences checked: {explicit_checked_count})",
                flush=True,
            )
        else:
            if exit_code == 0:
                exit_code = 2
            reason = fatal_reason or "run did not complete cleanly"
            print(f"RESULT: FAILED - {summary} [{reason}]", flush=True)
    return exit_code


if __name__ == "__main__":
    raise SystemExit(main())
