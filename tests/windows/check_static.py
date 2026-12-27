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
- No user-visible `nhóm <digit>` output/label
- Menu lines and prompt in cleanup.bat match the 1-12 contract exactly
- Each menu key 1-12 maps to the right goto target and keys 1/2 cannot delete
- No browser cache paths left in group_system.bat or group_zero.bat
- `/ResetBase` and `takeown` appear nowhere in any batch file
- group_os_update.bat restarts services inside a PowerShell `finally` block
- No `if errorlevel` or `%errorlevel%` directly after `set /p`
- No empty tab field emitted in `group_trash.bat` (for /f delimiter safety)
- No Firefox cache path under APPDATA / `$R`
- Every caller of `:is_busy` / `:is_running` checks exact `%errorlevel% == "10"`
- No unpaired `%` on any non-comment line (after removing `%%`, argument refs, and `%VAR%` refs)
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

EXPECTED_MENU_LINES = [
    "echo   1. Xem trước dung lượng có thể dọn",
    "echo   2. Xem thư mục chiếm nhiều dung lượng",
    "echo   3. Dọn tất cả phần an toàn (mục 4 đến 8)",
    "echo   4. Dọn log hệ thống, file tạm và danh sách mở gần đây",
    "echo   5. Dọn cache, log và đoạn chat cũ của ứng dụng AI",
    "echo   6. Dọn file rỗng và thư mục trống",
    "echo   7. Dọn cache của npm, Python, Go, Rust...",
    "echo   8. Dọn thùng rác",
    "echo   9. Dọn cache trình duyệt",
    "echo   10. Tìm và dọn dữ liệu lớn",
    "echo   11. Dọn bản cập nhật hệ điều hành",
    "echo   R. Xóa báo cáo đã lưu",
    "echo   12. Thoát (Q)",
]

EXPECTED_PROMPT_SUBSTR = "Chọn [1-12, R]: "

EXPECTED_KEY_TARGETS = {
    "1": "do_preview",
    "2": "do_disk_usage",
    "3": "do_all",
    "4": "do_system",
    "5": "do_ai",
    "6": "do_zero",
    "7": "do_packages",
    "8": "do_trash",
    "9": "do_browser",
    "10": "do_large",
    "11": "do_os_update",
    "R": "do_clean_reports",
    "12": "clean_exit",
}

FORBIDDEN_GLOBAL_PATTERNS = [
    (re.compile(r"/ResetBase\b", re.IGNORECASE), "forbidden flag '/ResetBase'"),
    (re.compile(r"\btakeown\b", re.IGNORECASE), "forbidden command 'takeown'"),
]

BROWSER_PATH_RE = re.compile(
    r"(chrome|chromium|brave-browser|\bbrave\b|microsoft\\edge|\bedge\b|firefox|cache2)",
    re.IGNORECASE,
)


def _strip_bat_comment(line: str) -> str:
    stripped = line.lstrip()
    if stripped.startswith("::") or re.match(r"^rem(\s|$)", stripped, re.IGNORECASE):
        return ""
    return line


def _has_unpaired_percent(code: str) -> bool:
    """Return True if a non-comment batch line contains a leftover unpaired '%'."""
    s = code.replace("%%", "")
    # Remove argument refs: %*, %0..%9, %~1, %~dp0, %~nx1, %~$PATH:1, etc.
    s = re.sub(r"%(?:\*|~[fdpnxsatz]*(?:\$[A-Za-z_][A-Za-z0-9_]*:)?[0-9]|[0-9])", "", s, flags=re.IGNORECASE)
    # Remove variable refs: %NAME%, %NAME:~0,1%, %NAME:a=b%, etc.
    s = re.sub(r"%[A-Za-z_][A-Za-z0-9_.()\[\]-]*(?::[^%\r\n]*)?%", "", s)
    return "%" in s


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
    errs.extend(_check_ps_undefined_funcs(body))
    return errs


def _check_ps_undefined_funcs(body: str) -> list[str]:
    """Check that short ALL-CAPS user-style helper functions called in a PS -Command are defined in it."""
    # Strip single-quoted strings so regex/text literals are never treated as function calls.
    no_str = re.sub(r"'(?:''|[^'])*'", "''", body)
    defined = set(re.findall(r"\bfunction\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?:\(|\{)", no_str))
    # Known PowerShell keywords / operators / casts / built-ins are excluded.
    skip = {"IF", "FOR", "FOREACH", "WHILE", "SWITCH", "TRY", "CATCH", "FINALLY", "RETURN", "EXIT", "AND", "OR", "NOT"}
    errs: list[str] = []
    seen: set[str] = set()
    # Match user-style uppercase helper names (1-4 uppercase letters) used as commands (not prefixed by $, ., :, -, or [).
    for m in re.finditer(r"(?<![A-Za-z0-9_$:.\[-])([A-Z]{1,4})(?=\s+(?:\$|'|@|\(|-?\d))", no_str):
        name = m.group(1)
        if name in skip or name in defined or name in seen:
            continue
        # Must not be immediately preceded by a command-name hyphen or followed by `=` (assignment) or `-` (switch).
        start = m.start(1)
        if start > 0 and no_str[start - 1] == "-":
            continue
        after = no_str[m.end(1) :].lstrip()
        if after.startswith("=") or after.startswith(")"):
            continue
        # Only flag if at command position (start of string, or after `;`, `{`, `}`, `(`, `|`).
        before = no_str[:start].rstrip()
        if before == "" or before[-1] in ";{}|(":
            seen.add(name)
            errs.append(f"undefined PowerShell helper function '{name}' called in -Command")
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
                if rest == "" or rest[0] in ">|&)`" or re.match(r"^[0-9]+\^?>", rest):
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

    # Raw control byte check: disallow bytes < 0x20 (except TAB, CR, LF) and 0x7F
    for idx, b in enumerate(raw):
        if (b < 0x20 and b not in (0x09, 0x0A, 0x0D)) or b == 0x7F:
            errors.append(f"raw control byte 0x{b:02X} at byte offset {idx}")

    labels = _extract_labels(text)
    lines = text.splitlines()

    for lineno, line in enumerate(lines, start=1):
        if len(line) > MAX_LINE_LEN:
            errors.append(f"line {lineno}: length {len(line)} exceeds {MAX_LINE_LEN}")

        code = _strip_bat_comment(line)
        for pat, desc in FORBIDDEN_GLOBAL_PATTERNS:
            if pat.search(line):
                errors.append(f"line {lineno}: {desc} is not allowed anywhere")
        if not code:
            continue

        # No browser paths allowed in group_system.bat or group_zero.bat
        if path.name.lower() in {"group_system.bat", "group_zero.bat"}:
            if BROWSER_PATH_RE.search(code):
                errors.append(f"line {lineno}: browser path/name must not appear in {path.name}")

        # Disallow user-visible "nhóm <digit>" (or variable interpolation after "nhóm ")
        if re.search(r"(\becho\b|Write-Output\b|\[Console\]::Write|\bset\s+\"[^\"]*LABEL=)", code, re.IGNORECASE):
            if re.search(r"nhóm\s+(?:\d|%|'\s*\+)", code, re.IGNORECASE):
                errors.append(f"line {lineno}: user-visible output/label contains 'nhóm' followed by a group number")

        # No unpaired '%' on a non-comment line
        if _has_unpaired_percent(code):
            errors.append(f"line {lineno}: unpaired '%' (escape literal '%' as '%%' in batch files)")

        # Check PowerShell commands before stripping quotes/comments further
        if re.search(r"\bpowershell\b", code, re.IGNORECASE) and re.search(r"-Command\b", code, re.IGNORECASE):
            bodies, ps_errs = _find_ps_commands(code)
            for e in ps_errs:
                errors.append(f"line {lineno}: {e}")
            for body in bodies:
                for e in _check_ps_body(body):
                    errors.append(f"line {lineno}: {e}")

        # No Firefox cache under APPDATA / $R (must use LOCALAPPDATA / $L)
        if re.search(r"Join-Path\s+(?:\$R|\$env:APPDATA)\s+['\"]Mozilla\\Firefox|\bAppData\\Roaming\\Mozilla\\Firefox", code, re.IGNORECASE):
            errors.append(f"line {lineno}: Firefox disk cache must use LOCALAPPDATA ($L), not APPDATA ($R)")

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

    if path.name.lower() == "cleanup.bat":
        errors.extend(_check_cleanup_menu(text))

    if path.name.lower() == "common.bat" and path.parent.name.lower() == "lib":
        for needle in (
            'set "CLEANUP_PPH_PURPOSE=xem đầy đủ"',
            "Cách chạy với quyền Administrator để '+$env:CLEANUP_PPH_PURPOSE+':",
            "echo Cách chạy với quyền Administrator để %CLEANUP_PPH_PURPOSE%:",
            "Run as administrator",
            "Một số thư mục được hệ điều hành bảo vệ nên không đọc được, kể cả khi có quyền cao nhất.",
        ):
            if needle not in text:
                errors.append(f"common.bat missing expected permission help text: {needle!r}")

    if path.name.lower() == "group_os_update.bat":
        errors.extend(_check_os_update_finally(text))
        if path.parent.name.lower() == "lib" and ":print_permission_help dọn" not in text:
            errors.append("group_os_update.bat must call ':print_permission_help dọn' when not elevated")

    if path.name.lower() == "report.bat":
        for lineno, line in enumerate(lines, start=1):
            code = _strip_bat_comment(line)
            if not code:
                continue
            if re.search(r"\b(?:rd|rmdir)\s+/s\b", code, re.IGNORECASE):
                errors.append(f"line {lineno}: report.bat must never use recursive rd/rmdir /s")
            if re.search(r"Remove-Item\b.*-Recurse\b", code, re.IGNORECASE):
                errors.append(f"line {lineno}: report.bat must never use Remove-Item -Recurse")
        # Only enforce exact-name list completeness on the real repo report.bat
        if path.parent.name.lower() == "lib":
            for fname in (
                "xem-thu-muc-lon.txt",
                "cache-trinh-duyet.txt",
                "du-lieu-lon.txt",
                "cap-nhat-he-dieu-hanh.txt",
                "du-an-trong-thung-rac.txt",
            ):
                cnt = text.count(f"'{fname}'")
                if cnt != 2:
                    errors.append(f"report.bat must list '{fname}' in both $known arrays (found {cnt})")
            errors.extend(_check_report_trash_unreadable(text))

    errors.extend(_check_set_p_errorlevel(text))
    errors.extend(_check_busy_running_callers(text))
    errors.extend(_check_echo_paren_in_block(text))
    if path.name.lower() == "group_trash.bat":
        errors.extend(_check_no_empty_tab_field(text))

    return errors


def _check_echo_paren_in_block(text: str) -> list[str]:
    errs: list[str] = []
    depth = 0
    for lineno, line in enumerate(text.splitlines(), start=1):
        s = re.sub(r"\^.", "", re.sub(r'"[^"]*"', '""', line)).strip()
        if not s or s.lower().startswith("rem") or s.startswith(":"):
            continue
        m = re.search(r"(?:^|[\s(&])echo\b(.*)$", s, re.IGNORECASE)
        head, arg = (s[: m.start(1)], m.group(1)) if m else (s, "")
        head = re.sub(r"echo\($", "echo", head, flags=re.IGNORECASE)
        if arg.startswith("("):
            arg = arg[1:]
        depth += head.count("(") - head.count(")")
        if depth > 0 and ")" in arg:
            errs.append(f"line {lineno}: unescaped ')' in echo text inside parenthesized block (depth={depth})")
        if depth < 0:
            depth = 0
    return errs


def _check_set_p_errorlevel(text: str) -> list[str]:
    errs: list[str] = []
    lines = text.splitlines()
    for idx, line in enumerate(lines):
        code = _strip_bat_comment(line)
        if not re.search(r"\bset\s+/p\b", code, re.IGNORECASE):
            continue
        # Find the next non-empty, non-comment line
        for j in range(idx + 1, len(lines)):
            nxt = _strip_bat_comment(lines[j]).strip()
            if not nxt:
                continue
            if re.search(r"\b(if\s+(?:not\s+)?errorlevel\b|%errorlevel%)", nxt, re.IGNORECASE):
                errs.append(f"line {j + 1}: must not check errorlevel directly after 'set /p' (use 'if not defined VAR')")
            break
    return errs


def _check_no_empty_tab_field(text: str) -> list[str]:
    errs: list[str] = []
    for lineno, line in enumerate(text.splitlines(), start=1):
        code = _strip_bat_comment(line)
        if not code:
            continue
        if re.search(r"\[char\]9\s*\+\s*\[char\]9|\\t\\t|Write-Output\s*\([^)]*\[char\]9\s*\+\s*\$mode\s*\+\s*\[char\]9", code, re.IGNORECASE):
            errs.append(f"line {lineno}: empty tab field emitted for 'for /f' reader")
        if re.search(r"\$mode\s*=\s*''", code, re.IGNORECASE) and "Write-Output" in code:
            errs.append(f"line {lineno}: potentially empty $mode field emitted for 'for /f' reader")
    return errs


def _check_busy_running_callers(text: str) -> list[str]:
    errs: list[str] = []
    lines = text.splitlines()
    for idx, line in enumerate(lines):
        code = _strip_bat_comment(line)
        if not re.search(r"\bcall\s+:(is_busy|is_running)\b", code, re.IGNORECASE):
            continue
        for j in range(idx + 1, len(lines)):
            nxt = _strip_bat_comment(lines[j]).strip()
            if not nxt:
                continue
            if not re.match(r'^if\s+not\s+"%errorlevel%"=="10"(?:\s|$)', nxt, re.IGNORECASE):
                errs.append(f"line {j + 1}: caller of is_busy/is_running must check exact 'if not \"%errorlevel%\"==\"10\"'")
            break
    return errs


def _extract_label_block(text: str, label: str) -> str:
    lines = text.splitlines()
    collecting = False
    collected: list[str] = []
    target_re = re.compile(rf"^\s*:{re.escape(label)}\s*$", re.IGNORECASE)
    any_label_re = re.compile(r"^\s*:[A-Za-z_][A-Za-z0-9_]*\s*$")
    for line in lines:
        if collecting:
            if any_label_re.match(line):
                break
            collected.append(line)
        elif target_re.match(line):
            collecting = True
    return "\n".join(collected)


def _check_cleanup_menu(text: str) -> list[str]:
    errs: list[str] = []
    code_lines = [_strip_bat_comment(ln).strip() for ln in text.splitlines()]

    # Verify exact menu lines in exact order
    positions: list[int] = []
    for expected in EXPECTED_MENU_LINES:
        try:
            idx = code_lines.index(expected)
            positions.append(idx)
        except ValueError:
            errs.append(f"menu line missing or mismatched: {expected!r}")
    if len(positions) == len(EXPECTED_MENU_LINES) and positions != sorted(positions):
        errs.append("menu lines are out of order")

    # Verify prompt
    if not any(re.search(r'set\s+/p\s+"[^"]*=' + re.escape(EXPECTED_PROMPT_SUBSTR) + r'"', ln, re.IGNORECASE) for ln in code_lines):
        errs.append(f"menu prompt missing or mismatched: expected {EXPECTED_PROMPT_SUBSTR!r}")

    # Verify each key's goto target
    for key, target in EXPECTED_KEY_TARGETS.items():
        pat = re.compile(
            rf'if\s+(?:/i\s+)?"(?:%_ch%|%CHOICE%)"=="{re.escape(key)}"\s+goto\s+:{re.escape(target)}\b',
            re.IGNORECASE,
        )
        if not any(pat.search(ln) for ln in code_lines):
            errs.append(f"menu key '{key}' missing expected dispatch to ':{target}'")

    # Ensure keys 1 (do_preview) and 2 (do_disk_usage) never reach confirm, clean, or menu labels
    for safe_lbl in ("do_preview", "do_disk_usage"):
        block = _extract_label_block(text, safe_lbl)
        if re.search(r"(:_confirm_|delete_record|clean_group|\bclean\b|\bcall\b[^\r\n]*\bmenu\b|del\s+/|rd\s+/)", block, re.IGNORECASE):
            errs.append(f"label ':{safe_lbl}' must not invoke confirm, clean, or menu actions")

    # Follow local `call :label` edges from :do_preview (excluding :menu goto)
    visited: set[str] = set()
    queue = ["do_preview"]
    while queue:
        cur = queue.pop(0)
        if cur in visited:
            continue
        visited.add(cur)
        block = _extract_label_block(text, cur)
        for line in block.splitlines():
            code = _strip_bat_comment(line)
            if not code:
                continue
            if re.search(r'call\s+"[^"]*"\s+(?::)?(?:clean|menu)\b', code, re.IGNORECASE):
                errs.append(f"menu 1 path (:{cur}) must not call external clean/menu action: {code.strip()}")
            if re.search(r'call\s+:(?:_confirm_|_do_clean_)', code, re.IGNORECASE):
                errs.append(f"menu 1 path (:{cur}) must not call confirm/clean label: {code.strip()}")
            for m in re.finditer(r"\bcall\s+:([A-Za-z_][A-Za-z0-9_]*)\b", code, re.IGNORECASE):
                nxt = m.group(1).lower()
                if nxt not in visited:
                    queue.append(nxt)

    return errs


def _check_report_trash_unreadable(text: str) -> list[str]:
    errs: list[str] = []
    wg = _extract_label_block(text, "write_group")
    ws = _extract_label_block(text, "write_summary")
    if "CLEANUP_TRASH_UNREADABLE" not in wg or "Không đọc được thùng rác; có thể vẫn còn dữ liệu bên trong." not in wg:
        errs.append("report.bat :write_group must handle CLEANUP_TRASH_UNREADABLE for unreadable trash")
    if "Có thùng rác không đọc được; danh sách có thể thiếu." not in wg:
        errs.append("report.bat :write_group must include partial unreadable warning")
    if "CLEANUP_TRASH_UNREADABLE" not in ws or ": không đọc được" not in ws or ", có phần không đọc được" not in ws:
        errs.append("report.bat :write_summary must handle CLEANUP_TRASH_UNREADABLE for unreadable and partial trash")
    return errs


def _check_os_update_finally(text: str) -> list[str]:
    errs: list[str] = []
    has_service_finally = False
    for line in text.splitlines():
        code = _strip_bat_comment(line)
        if not code:
            continue
        if re.search(r"finally\s*\{[^}]*Start-Service", code, re.IGNORECASE):
            has_service_finally = True
            break
    if not has_service_finally:
        errs.append("group_os_update.bat must restart stopped services with Start-Service inside a finally block")
    return errs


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
                "ps_undefined_helper",
                b'@echo off\r\npowershell -NoProfile -Command "if($true){ ADO $f $cut }"\r\n',
                "undefined PowerShell helper function 'ADO'",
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
            (
                "resetbase",
                b"@echo off\r\nDism.exe /Online /Cleanup-Image /StartComponentCleanup /ResetBase\r\n",
                "/ResetBase",
            ),
            (
                "takeown",
                b"@echo off\r\ntakeown /f C:\\Windows.old\r\n",
                "takeown",
            ),
            (
                "set_p_errorlevel",
                b'@echo off\r\nset /p "X=hi: "\r\nif errorlevel 1 goto :eof\r\n',
                "set /p",
            ),
            (
                "firefox_appdata",
                b"@echo off\r\npowershell -NoProfile -Command \"$fp=Join-Path $R 'Mozilla\\Firefox\\Profiles'\"\r\n",
                "LOCALAPPDATA",
            ),
            (
                "is_busy_bad_caller",
                b"@echo off\r\ncall :is_busy\r\nif not errorlevel 1 goto :eof\r\n:is_busy\r\nexit /b 10\r\n",
                '=="10"',
            ),
            (
                "is_running_bad_caller",
                b"@echo off\r\ncall :is_running\r\nif errorlevel 1 goto :eof\r\n:is_running\r\nexit /b 10\r\n",
                '=="10"',
            ),
            (
                "unpaired_percent",
                b'@echo off\r\npowershell -NoProfile -Command "$sp=@(\'|\',\'/\'); Write-Output $sp[$i % 4]"\r\n',
                "unpaired '%'",
            ),
            (
                "echo_paren_in_block",
                b'@echo off\r\nif "1"=="1" (\r\n  echo total (2 items)\r\n)\r\n',
                "unescaped ')'",
            ),
            (
                "raw_control_byte",
                b"@echo off\r\necho \x00\x1f\x7f\r\n",
                "raw control byte",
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

        # Named-file contract self-tests
        named_cases: list[tuple[str, bytes, str]] = [
            (
                "group_system.bat",
                b"@echo off\r\necho Google\\Chrome\\User Data\r\n",
                "browser path",
            ),
            (
                "group_zero.bat",
                b"@echo off\r\necho Mozilla\\Firefox\\Profiles\r\n",
                "browser path",
            ),
            (
                "group_trash.bat",
                b'@echo off\r\npowershell -NoProfile -Command "$mode=\'\'; Write-Output (\'6\'+[char]9+\'file\'+[char]9+$mode+[char]9+\'C:\\x\')"\r\n',
                "empty",
            ),
            (
                "group_os_update.bat",
                b"@echo off\r\npowershell -NoProfile -Command \"Stop-Service bits; Remove-Item x\"\r\n",
                "finally",
            ),
            (
                "report.bat",
                b"@echo off\r\nrd /s /q C:\\tmp\\reports\r\n",
                "recursive",
            ),
            (
                "cleanup.bat",
                (
                    "@echo off\r\n"
                    + "\r\n".join(EXPECTED_MENU_LINES[:-1])
                    + "\r\necho   12. Wrong\r\n"
                    + f'set /p "CHOICE={EXPECTED_PROMPT_SUBSTR}"\r\n'
                ).encode("utf-8"),
                "menu line missing",
            ),
        ]
        for fname, content, expected_substr in named_cases:
            sub = tmp_path / f"sub_{fname.replace('.', '_')}"
            sub.mkdir()
            f = sub / fname
            f.write_bytes(content)
            errs = check_file(f, common_dispatch)
            if not errs:
                failures.append(f"self-test '{fname}' unexpectedly passed")
            elif not any(expected_substr.lower() in e.lower() for e in errs):
                failures.append(f"self-test '{fname}' expected error containing {expected_substr!r}, got {errs}")

        # Safe key 1 reaching confirm should fail
        sub_k1 = tmp_path / "sub_k1"
        sub_k1.mkdir()
        f_k1 = sub_k1 / "cleanup.bat"
        f_k1.write_bytes(
            (
                "@echo off\r\n"
                + "\r\n".join(EXPECTED_MENU_LINES)
                + f'\r\nset /p "CLEANUP_CHOICE={EXPECTED_PROMPT_SUBSTR}"\r\n'
                + 'if "%_ch%"=="1" goto :do_preview\r\n'
                + ":do_preview\r\ncall :_confirm_all\r\n:_confirm_all\r\n"
            ).encode("utf-8")
        )
        errs_k1 = check_file(f_k1, common_dispatch)
        if not any("do_preview" in e and "confirm" in e for e in errs_k1):
            failures.append(f"self-test 'key1_delete' expected do_preview confirm error, got {errs_k1}")

        # Menu 1 helper label calling external menu/clean should fail
        sub_k1h = tmp_path / "sub_k1h"
        sub_k1h.mkdir()
        f_k1h = sub_k1h / "cleanup.bat"
        f_k1h.write_bytes(
            (
                "@echo off\r\n"
                + "\r\n".join(EXPECTED_MENU_LINES)
                + f'\r\nset /p "CLEANUP_CHOICE={EXPECTED_PROMPT_SUBSTR}"\r\n'
                + 'if "%_ch%"=="1" goto :do_preview\r\n'
                + ":do_preview\r\ncall :_helper\r\n:_helper\r\ncall \"%LIB%\\group_browser.bat\" menu\r\n"
            ).encode("utf-8")
        )
        errs_k1h = check_file(f_k1h, common_dispatch)
        if not any("menu 1 path" in e and "_helper" in e for e in errs_k1h):
            failures.append(f"self-test 'key1_helper_menu' expected menu 1 path error, got {errs_k1h}")

        # Negative self-test: report.bat missing CLEANUP_TRASH_UNREADABLE handling must fail
        sub_rtr = tmp_path / "lib"
        sub_rtr.mkdir()
        f_rtr = sub_rtr / "report.bat"
        f_rtr.write_bytes(
            (
                "@echo off\r\n"
                + ":write_group\r\necho hi\r\n"
                + ":write_summary\r\necho hi\r\n"
                + "".join(
                    f"rem '{fn}' '{fn}'\r\n"
                    for fn in (
                        "xem-thu-muc-lon.txt",
                        "cache-trinh-duyet.txt",
                        "du-lieu-lon.txt",
                        "cap-nhat-he-dieu-hanh.txt",
                        "du-an-trong-thung-rac.txt",
                    )
                )
            ).encode("utf-8")
        )
        errs_rtr = check_file(f_rtr, common_dispatch)
        if not any("CLEANUP_TRASH_UNREADABLE" in e for e in errs_rtr):
            failures.append(f"self-test 'report_trash_unreadable' expected CLEANUP_TRASH_UNREADABLE error, got {errs_rtr}")

        # Positive self-test: escaped ^) and quoted ")" inside a block must pass
        pos_paren = tmp_path / "pos_echo_paren.bat"
        pos_paren.write_bytes(
            b'@echo off\r\nif "1"=="1" (\r\n  echo total ^(2 items^)\r\n  echo path: "C:\\a (b)"\r\n)\r\n'
        )
        pos_errs = check_file(pos_paren, common_dispatch)
        if pos_errs:
            failures.append(f"positive self-test 'pos_echo_paren' unexpectedly failed: {pos_errs}")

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

    required_files = [
        repo_root / "windows" / "lib" / "group_browser.bat",
        repo_root / "windows" / "lib" / "group_os_update.bat",
        repo_root / "windows" / "lib" / "report.bat",
    ]
    all_errors: list[str] = []
    for req in required_files:
        if not req.is_file():
            rel = req.relative_to(repo_root)
            msg = f"missing required file: {rel}"
            print(f"FAIL: {msg}")
            all_errors.append(msg)

    print("Running self-tests...")
    st_failures = run_self_test()
    if st_failures:
        for msg in st_failures:
            print(f"FAIL: {msg}")
        all_errors.extend(st_failures)
    else:
        print("PASS: self-tests (27/27 negative + 1 positive case caught)")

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
