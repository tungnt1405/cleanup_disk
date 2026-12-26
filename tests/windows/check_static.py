#!/usr/bin/env python3
"""Static checks for Windows batch scripts (cleanup.bat and windows/lib/*.bat).

Checks:
- UTF-8 without BOM
- CRLF line endings only (no bare LF or bare CR)
- Physical line length <= 7800 characters
- Every `goto` / `call :label` target exists in the same file
- Every `call "...common.bat" :label` exists in common.bat's dispatch table
- Inside each `powershell ... -Command "..."` body:
  - No unescaped inner double quote
  - Balanced single/double quotes and balanced braces/parentheses
    (ignoring braces/parentheses inside single-quoted strings)
- Built-in self-test verifying the checker fails on deliberately broken copies
"""

from __future__ import annotations

import glob
import os
import re
import sys
import tempfile
from pathlib import Path

MAX_LINE_LEN = 7800


def _strip_bat_comment(line: str) -> str:
    stripped = line.lstrip()
    if stripped.startswith("::") or re.match(r"^rem(\s|$)", stripped, re.IGNORECASE):
        return ""
    return line


def _extract_labels(text: str) -> set[str]:
    labels: set[str] = set()
    for line in text.splitlines():
        m = re.match(r"^\s*:([A-Za-z_][A-Za-z0-9_]*)\s*$", line)
        if m:
            labels.add(m.group(1).lower())
    return labels


def _extract_common_dispatch(common_text: str) -> set[str]:
    dispatch: set[str] = set()
    for m in re.finditer(r'if\s+/i\s+"%_CL%"==":([A-Za-z_][A-Za-z0-9_]*)"', common_text, re.IGNORECASE):
        dispatch.add(m.group(1).lower())
    return dispatch


def _check_ps_body(body: str) -> list[str]:
    errs: list[str] = []
    # Check quotes and braces/parens outside single-quoted strings.
    in_single = False
    paren = 0
    brace = 0
    bracket = 0
    i = 0
    n = len(body)
    while i < n:
        ch = body[i]
        if in_single:
            if ch == "'":
                # PowerShell escapes single quote inside single-quoted string as ''
                if i + 1 < n and body[i + 1] == "'":
                    i += 2
                    continue
                in_single = False
        else:
            if ch == "'":
                in_single = True
            elif ch == "(":
                paren += 1
            elif ch == ")":
                paren -= 1
                if paren < 0:
                    errs.append("unbalanced ')' in PowerShell command")
                    paren = 0
            elif ch == "{":
                brace += 1
            elif ch == "}":
                brace -= 1
                if brace < 0:
                    errs.append("unbalanced '}' in PowerShell command")
                    brace = 0
            elif ch == "[":
                bracket += 1
            elif ch == "]":
                bracket -= 1
                if bracket < 0:
                    errs.append("unbalanced ']' in PowerShell command")
                    bracket = 0
        i += 1

    if in_single:
        errs.append("unclosed single quote in PowerShell command")
    if paren != 0:
        errs.append(f"unbalanced parentheses in PowerShell command (delta={paren})")
    if brace != 0:
        errs.append(f"unbalanced braces in PowerShell command (delta={brace})")
    if bracket != 0:
        errs.append(f"unbalanced brackets in PowerShell command (delta={bracket})")
    return errs


def _find_ps_commands(line: str) -> tuple[list[str], list[str]]:
    """Extract -Command \"...\" bodies from a batch line and report quote issues."""
    bodies: list[str] = []
    errs: list[str] = []
    for m in re.finditer(r'powershell\b[^\r\n]*?-Command\s+', line, re.IGNORECASE):
        pos = m.end()
        if pos >= len(line) or line[pos] != '"':
            errs.append("powershell -Command argument must start with '\"'")
            continue
        start = pos + 1
        end = start
        # Walk to find matching closing double quote before redirection/end of line.
        # In cmd batch, an unescaped inner double quote terminates -Command "..." early.
        found_close = False
        while end < len(line):
            if line[end] == '"':
                if end > 0 and line[end - 1] == "\\":
                    end += 1
                    continue
                # Look ahead: closing quote should be followed by whitespace, redirection
                # (including handle redirection like 2>nul), pipe/amp, or end of line.
                rest = line[end + 1 :].lstrip()
                if rest == "" or rest[0] in ">|&)" or re.match(r"^[0-9]+>", rest):
                    found_close = True
                    break
                else:
                    errs.append(f"unescaped inner double quote in PowerShell -Command near: {line[max(start, end-15):end+15]!r}")
                    found_close = False
                    break
            end += 1
        if not found_close and not errs:
            errs.append("unclosed double quote in PowerShell -Command")
        if found_close:
            bodies.append(line[start:end])
    return bodies, errs


def check_file(path: Path, common_dispatch: set[str]) -> list[str]:
    errors: list[str] = []
    raw = path.read_bytes()

    if raw.startswith(b"\xef\xbb\xbf"):
        errors.append("file has UTF-8 BOM")

    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError as exc:
        errors.append(f"invalid UTF-8: {exc}")
        return errors

    # CRLF check: remove valid \r\n pairs, then check for stray \r or \n
    stripped_crlf = raw.replace(b"\r\n", b"")
    if b"\n" in stripped_crlf:
        errors.append("contains bare LF line ending(s); must be CRLF only")
    if b"\r" in stripped_crlf:
        errors.append("contains bare CR line ending(s); must be CRLF only")

    labels = _extract_labels(text)
    lines = text.splitlines()

    for lineno, line in enumerate(lines, start=1):
        if len(line) > MAX_LINE_LEN:
            errors.append(f"line {lineno}: length {len(line)} exceeds {MAX_LINE_LEN}")

        code = _strip_bat_comment(line)
        if not code:
            continue

        # Disallow user-visible "nhóm <digit>" (or variable interpolation after "nhóm ")
        if re.search(r"(\becho\b|Write-Output\b|\[Console\]::Write|\bset\s+\"[^\"]*LABEL=)", code, re.IGNORECASE):
            if re.search(r"nhóm\s+(?:\d|%|'\s*\+)", code, re.IGNORECASE):
                errors.append(f"line {lineno}: user-visible output/label contains 'nhóm' followed by a group number")

        # Check PowerShell commands before stripping quotes/comments further
        if re.search(r"\bpowershell\b", code, re.IGNORECASE) and re.search(r"-Command\b", code, re.IGNORECASE):
            bodies, ps_errs = _find_ps_commands(code)
            for e in ps_errs:
                errors.append(f"line {lineno}: {e}")
            for body in bodies:
                for e in _check_ps_body(body):
                    errors.append(f"line {lineno}: {e}")

        # Check goto targets (ignore goto inside powershell -Command)
        if not re.search(r"\bpowershell\b.*-Command\b", code, re.IGNORECASE):
            for m in re.finditer(r"\bgoto\s+:?([A-Za-z_][A-Za-z0-9_]*)\b", code, re.IGNORECASE):
                target = m.group(1).lower()
                if target == "eof":
                    continue
                if target not in labels:
                    errors.append(f"line {lineno}: goto target ':{m.group(1)}' not found")

            # Check local call :label targets
            for m in re.finditer(r"\bcall\s+:([A-Za-z_][A-Za-z0-9_]*)\b", code, re.IGNORECASE):
                target = m.group(1).lower()
                if target not in labels:
                    errors.append(f"line {lineno}: call target ':{m.group(1)}' not found")

            # Check call "...common.bat" :label
            for m in re.finditer(
                r'\bcall\s+"[^"]*common\.bat"\s+:([A-Za-z_][A-Za-z0-9_]*)',
                code,
                re.IGNORECASE,
            ):
                target = m.group(1).lower()
                if target not in common_dispatch:
                    errors.append(f"line {lineno}: common.bat dispatch target ':{m.group(1)}' not found")

    return errors


def run_self_test() -> list[str]:
    failures: list[str] = []
    common_dispatch = {"init"}

    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)

        cases: list[tuple[str, bytes, str]] = [
            ("bom", b"\xef\xbb\xbf@echo off\r\n", "BOM"),
            ("lf_only", b"@echo off\necho hi\n", "LF"),
            ("long_line", ("@echo off\r\nrem " + "a" * (MAX_LINE_LEN + 10) + "\r\n").encode("utf-8"), "exceeds"),
            ("bad_goto", b"@echo off\r\ngoto :missing_label\r\n", "goto target"),
            ("bad_common", b'@echo off\r\ncall "%LIB%\\common.bat" :no_such_fn\r\n', "common.bat dispatch"),
            (
                "ps_unbalanced_brace",
                b'@echo off\r\npowershell -NoProfile -Command "if($true){ Write-Output 1"\r\n',
                "unbalanced braces",
            ),
            (
                "ps_inner_quote",
                b'@echo off\r\npowershell -NoProfile -Command "Write-Output "oops""\r\n',
                "inner double quote",
            ),
            (
                "echo_nhom_digit",
                "@echo off\r\necho [NHÓM 8] Dữ liệu lớn\r\n".encode("utf-8"),
                "nhóm",
            ),
            (
                "ps_write_nhom_digit",
                '@echo off\r\npowershell -NoProfile -Command "Write-Output \'Nhóm 2\'"\r\n'.encode("utf-8"),
                "nhóm",
            ),
            (
                "label_nhom_digit",
                '@echo off\r\nset "CLEANUP_SPIN_LABEL=Đang quét nhóm 5"\r\n'.encode("utf-8"),
                "nhóm",
            ),
        ]

        for name, content, expected_substr in cases:
            f = tmp_path / f"{name}.bat"
            f.write_bytes(content)
            errs = check_file(f, common_dispatch)
            if not errs:
                failures.append(f"self-test '{name}' unexpectedly passed")
            elif not any(expected_substr.lower() in e.lower() for e in errs):
                failures.append(f"self-test '{name}' expected error containing {expected_substr!r}, got {errs}")

    return failures


def main() -> int:
    repo_root = Path(__file__).resolve().parents[2]
    common_path = repo_root / "windows" / "lib" / "common.bat"
    if not common_path.is_file():
        print(f"FAIL: missing {common_path}", file=sys.stderr)
        return 1

    common_dispatch = _extract_common_dispatch(common_path.read_bytes().decode("utf-8"))
    if not common_dispatch:
        print("FAIL: could not parse common.bat dispatch table", file=sys.stderr)
        return 1

    targets = [repo_root / "cleanup.bat"]
    targets.extend(sorted(Path(p) for p in glob.glob(str(repo_root / "windows" / "lib" / "*.bat"))))

    all_errors: list[str] = []

    print("Running self-tests...")
    st_failures = run_self_test()
    if st_failures:
        for msg in st_failures:
            print(f"FAIL: {msg}")
        all_errors.extend(st_failures)
    else:
        print("PASS: self-tests (10/10 negative cases caught)")

    print(f"Checking {len(targets)} batch file(s)...")
    for target in targets:
        rel = target.relative_to(repo_root)
        errs = check_file(target, common_dispatch)
        if errs:
            print(f"FAIL: {rel}")
            for e in errs:
                print(f"  - {e}")
            all_errors.extend(f"{rel}: {e}" for e in errs)
        else:
            print(f"PASS: {rel}")

    if all_errors:
        print(f"\nFAILED with {len(all_errors)} issue(s).")
        return 1

    print(f"\nALL CHECKS PASSED ({len(targets)} files + self-tests).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
