#!/usr/bin/env python3
"""Static checks for Windows batch scripts (cleanup.bat and windows/lib/*.bat).

Checks:
- UTF-8 without BOM
- CRLF line endings only (no bare LF or bare CR)
- Physical line length <= 7800 characters and expanded PowerShell command length <= 8191
- Every `goto` / `call :label` target exists in the same file
- Every `call "...common.bat" :label` exists in common.bat's dispatch table
- Inside each `powershell ... -Command "..."` body:
  - No unescaped inner double quote
  - Balanced single/double quotes and balanced braces/parentheses
    (ignoring braces/parentheses inside single-quoted strings)
  - No inline `function NAME` shadowing a built-in Windows PowerShell 5.1 alias
- No user-visible `nhóm <digit>` output/label
- Menu lines and prompt in cleanup.bat match the 1-12 contract exactly
- Each menu key 1-12 maps to the right goto target and keys 1/2 cannot delete
- No browser cache paths left in group_system.bat or group_zero.bat
- `/ResetBase` and `takeown` appear nowhere in any batch file
- group_os_update.bat restarts services inside a PowerShell `finally` block
- No `if errorlevel` or `%errorlevel%` directly after `set /p`
- No empty tab field emitted in `group_trash.bat` (for /f delimiter safety)
- No Firefox cache path under APPDATA / `$R`
- group_system.bat scan and allowlist stay aligned for recents, profile caches, WER, and elevated Prefetch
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
MAX_EXPANDED_CMD_LEN = 8191
MAX_EXPANDED_PATH_LEN = 260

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

# Built-in Windows PowerShell 5.1 aliases (lowercase) from `Get-Alias` in a clean -NoProfile session.
# PowerShell resolves aliases before functions, so `function NAME` matching any of these never runs.
PS_BUILTIN_ALIASES = frozenset({
    "%", "?", "ac", "asnp", "cat", "cd", "cfs", "chdir", "clc", "clear", "clhy",
    "cli", "clp", "cls", "clv", "cnsn", "compare", "copy", "cp", "cpi", "cpp",
    "curl", "cvpa", "dbp", "del", "diff", "dir", "dnsn", "ebp", "echo", "epal",
    "epcsv", "epsn", "erase", "etsn", "exsn", "fc", "fhx", "fl", "foreach",
    "ft", "fw", "gal", "gbp", "gc", "gci", "gcm", "gcs", "gdr", "ghy", "gi",
    "gjb", "gl", "gm", "gmo", "gp", "gps", "gpv", "group", "gsn", "gsnp", "gsv",
    "gu", "gv", "gwmi", "h", "history", "icm", "iex", "ihy", "ii", "ipal",
    "ipcsv", "ipmo", "ipsn", "irm", "ise", "iwmi", "iwr", "kill", "lp", "ls",
    "man", "md", "measure", "mi", "mount", "move", "mp", "mv", "nal", "ndr",
    "ni", "nmo", "npssc", "nsn", "nv", "ogv", "oh", "popd", "ps", "pushd",
    "pwd", "r", "rbp", "rcjb", "rcsn", "rd", "rdr", "ren", "ri", "rjb", "rm",
    "rmdir", "rmo", "rni", "rnp", "rp", "rsn", "rsnp", "rujb", "rv", "rvpa",
    "rwmi", "sajb", "sal", "saps", "sasv", "sbp", "sc", "select", "set", "shcm",
    "si", "sl", "sleep", "sls", "sort", "sp", "spjb", "spps", "spsv", "start",
    "sujb", "sv", "swmi", "tee", "trcm", "type", "wget", "where", "wjb", "write",
})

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
    errs.extend(_check_ps_alias_shadow(body))
    return errs


def _check_ps_alias_shadow(body: str) -> list[str]:
    """Fail if an inline PowerShell function name matches a built-in PS 5.1 alias (case-insensitive)."""
    no_str = re.sub(r"'(?:''|[^'])*'", "''", body)
    errs: list[str] = []
    seen: set[str] = set()
    for m in re.finditer(r"\bfunction\s+([A-Za-z_][A-Za-z0-9_-]*)\b", no_str, re.IGNORECASE):
        name = m.group(1)
        low = name.lower()
        if low in PS_BUILTIN_ALIASES and low not in seen:
            seen.add(low)
            errs.append(f"PowerShell function '{name}' shadows built-in alias '{low}'")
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

        if re.search(r"\bpowershell\b.*-Command\b", code, re.IGNORECASE):
            expanded = re.sub(
                r"%[A-Za-z_][A-Za-z0-9_.()-]*%",
                "x" * MAX_EXPANDED_PATH_LEN,
                code,
            )
            if len(expanded) > MAX_EXPANDED_CMD_LEN:
                errors.append(
                    f"line {lineno}: worst-case expanded command length {len(expanded)} "
                    f"exceeds {MAX_EXPANDED_CMD_LEN}"
                )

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
        if path.parent.name.lower() != "sub_k1" and "_scan_group_ui" in text:
            errors.extend(_check_cleanup_spinner(text))
            errors.extend(_check_cleanup_restore_mode(text))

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
        errors.extend(_check_common_long_path(text))
        errors.extend(_check_fix_console_font(text))
        errors.extend(_check_common_progress_and_batch_manifest(text))
        errors.extend(_check_common_spinner(text))

    if path.name.lower() == "disk_usage.bat" and path.parent.name.lower() == "lib":
        errors.extend(_check_menu_spinner(text, "report", "disk_usage.bat"))

    if path.name.lower() in {"group_browser.bat", "group_large.bat", "group_os_update.bat"} and path.parent.name.lower() == "lib":
        errors.extend(_check_menu_spinner(text, "menu", path.name))

    if path.name.lower() == "group_os_update.bat":
        errors.extend(_check_os_update_finally(text))
        errors.extend(_check_os_update_long_path(text))
        errors.extend(_check_os_update_real_size(text))
        if path.parent.name.lower() == "lib" and ":print_permission_help dọn" not in text:
            errors.append("group_os_update.bat must call ':print_permission_help dọn' when not elevated")

    if path.name.lower() == "group_system.bat":
        errors.extend(_check_group_system_contract(text))

    if path.name.lower() == "group_ai.bat":
        errors.extend(_check_group_ai_result_log(text))
        if path.parent.name.lower() == "lib":
            errors.extend(_check_clean_loop_progress(text, "clean", "group_ai.bat"))

    if path.name.lower() == "group_trash.bat" and path.parent.name.lower() == "lib":
        errors.extend(_check_clean_loop_progress(text, "clean", "group_trash.bat"))
        errors.extend(_check_clean_loop_progress(text, "pm_after_report", "group_trash.bat"))

    if path.name.lower() in {"group_system.bat", "group_ai.bat", "group_zero.bat", "group_packages.bat", "group_trash.bat"} and path.parent.name.lower() == "lib":
        errors.extend(_check_group_scan_uses_batch_manifest(text, path.name))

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


def _check_fix_console_font(text: str) -> list[str]:
    errs: list[str] = []
    if not re.search(r'if\s+/i\s+"%_CL%"==":fix_console_font"', text, re.IGNORECASE):
        errs.append("common.bat dispatch table missing ':fix_console_font'")
    block = _extract_label_block(text, "fix_console_font")
    if not block:
        errs.append("common.bat missing required label ':fix_console_font'")
        return errs
    for pat, desc in (
        (r"\bHKCU\b", "HKCU"),
        (r"\breg\s+add\b", "reg add"),
        (r"\bSet-ItemProperty\b", "Set-ItemProperty"),
    ):
        if re.search(pat, block, re.IGNORECASE):
            errs.append(f"common.bat :fix_console_font must not touch the registry ({desc})")
    if re.search(r"Lucida\s+Console", block, re.IGNORECASE):
        errs.append("common.bat :fix_console_font must not set Lucida Console")
    names_m = re.search(r"names\s*=\s*new\s+string\[\]\s*\{([^}]*)\}", block, re.IGNORECASE)
    if names_m:
        names_val = names_m.group(1)
        if re.search(r"\bConsolas\b", names_val, re.IGNORECASE):
            errs.append("common.bat :fix_console_font must not set Consolas")
        if re.search(r"Lucida\s+Console", names_val, re.IGNORECASE):
            errs.append("common.bat :fix_console_font must not set Lucida Console")
    if re.search(r"FaceName\s*=\s*[~'\"]?\s*Consolas\b", block, re.IGNORECASE):
        errs.append("common.bat :fix_console_font must not set Consolas")
    for line in block.splitlines():
        if re.match(r"^\s*if\b.*\becho\b", line, re.IGNORECASE) and re.search(r"\bConsolas\b", line, re.IGNORECASE):
            errs.append("common.bat :fix_console_font fallback message must not recommend Consolas")
    return errs


def _check_cleanup_spinner(text: str) -> list[str]:
    errs: list[str] = []
    block = _extract_label_block(text, "_scan_group_ui")
    if not block:
        return ["cleanup.bat missing required label ':_scan_group_ui'"]
    if re.search(r"\bpowershell\b.*-Command\b", block, re.IGNORECASE):
        errs.append("cleanup.bat :_scan_group_ui must use common.bat spinner labels, not inline PowerShell")
    for needle in (":spin_start", ":spin_stop"):
        if needle not in block:
            errs.append(f"cleanup.bat :_scan_group_ui must call '{needle}'")
    return errs


def _check_common_spinner(text: str) -> list[str]:
    errs: list[str] = []
    for lbl in ("spin_start", "spin_stop"):
        if not re.search(rf'if\s+/i\s+"%_CL%"==":{lbl}"', text, re.IGNORECASE):
            errs.append(f"common.bat dispatch table missing ':{lbl}'")
        if not _extract_label_block(text, lbl):
            errs.append(f"common.bat missing required label ':{lbl}'")
    block = _extract_label_block(text, "spin_start")
    if block:
        if re.search(r"TotalSeconds\s*-lt\s*\d+", block, re.IGNORECASE):
            errs.append("common.bat :spin_start spinner must not have a fixed time limit")
        if "HasExited" not in block:
            errs.append("common.bat :spin_start spinner must exit when parent process exits (HasExited)")
        if "Elapsed.TotalSeconds" not in block:
            errs.append("common.bat :spin_start spinner must display elapsed time")
        if "CLEANUP_SPIN_LABEL" not in block:
            errs.append("common.bat :spin_start must read running label from CLEANUP_SPIN_LABEL")
    stop = _extract_label_block(text, "spin_stop")
    if stop and "CLEANUP_SPIN_DONE_LABEL" not in stop:
        errs.append("common.bat :spin_stop must read done label from CLEANUP_SPIN_DONE_LABEL")
    return errs


def _check_menu_spinner(text: str, label: str, fname: str) -> list[str]:
    errs: list[str] = []
    block = _extract_label_block(text, label)
    if not block:
        return [f"{fname} missing label ':{label}'"]
    positions: dict[str, int] = {}
    for needle in (":spin_start", ":spin_stop"):
        m = re.search(rf'\bcall\s+"[^"]*"\s+{re.escape(needle)}\b', block, re.IGNORECASE)
        if not m:
            errs.append(f"{fname} :{label} must call '{needle}'")
        else:
            positions[needle] = m.start()
    if ":spin_start" in positions and ":spin_stop" in positions and positions[":spin_start"] > positions[":spin_stop"]:
        errs.append(f"{fname} :{label} must call ':spin_start' before ':spin_stop'")
    return errs


def _check_cleanup_restore_mode(text: str) -> list[str]:
    errs: list[str] = []
    for lbl in ("finish", "_arg_aidays_usage"):
        block = _extract_label_block(text, lbl)
        if not block:
            errs.append(f"cleanup.bat missing label ':{lbl}'")
        elif not re.search(r":restore_console_mode\b", block, re.IGNORECASE):
            errs.append(f"cleanup.bat :{lbl} must call ':restore_console_mode' before exit")
    return errs


def _check_common_progress_and_batch_manifest(text: str) -> list[str]:
    errs: list[str] = []
    for lbl in ("restore_console_mode", "manifest_add_list", "progress_init", "progress_tick", "progress_clear"):
        if not re.search(rf'if\s+/i\s+"%_CL%"==":{lbl}"', text, re.IGNORECASE):
            errs.append(f"common.bat dispatch table missing ':{lbl}'")
        if not _extract_label_block(text, lbl):
            errs.append(f"common.bat missing required label ':{lbl}'")
    fcf = _extract_label_block(text, "fix_console_font")
    for needle in ("CONIN$", "GetConsoleMode", "SetConsoleMode", "0x0080", "0xFFFFFFBF"):
        if fcf and needle not in fcf:
            errs.append(f"common.bat :fix_console_font must disable QuickEdit via {needle}")
    pt = _extract_label_block(text, "progress_tick")
    if pt and re.search(r"\bpowershell\b", pt, re.IGNORECASE):
        errs.append("common.bat :progress_tick must not launch PowerShell per item")
    pi = _extract_label_block(text, "progress_init")
    if pi:
        if "IsOutputRedirected" not in pi:
            errs.append("common.bat :progress_init must check IsOutputRedirected")
        if "CLEANUP_RESULT_ACTIVE" not in pi:
            errs.append("common.bat :progress_init must check CLEANUP_RESULT_ACTIVE")
    cg = _extract_span(text, "cg_ok", "delete_record")
    if not cg:
        cg = _extract_label_block(text, "cg_ok")
    for needle in (":progress_init", ":progress_tick", ":progress_clear"):
        if cg and needle not in cg:
            errs.append(f"common.bat :clean_group (:cg_ok) must call '{needle}'")
    return errs


def _check_clean_loop_progress(text: str, label: str, fname: str) -> list[str]:
    errs: list[str] = []
    block = _extract_label_block(text, label)
    if not block:
        return [f"{fname} missing label ':{label}'"]
    for needle in (":progress_init", ":progress_tick", ":progress_clear"):
        if needle not in block:
            errs.append(f"{fname} :{label} must call '{needle}'")
    return errs


def _check_group_scan_uses_batch_manifest(text: str, fname: str) -> list[str]:
    errs: list[str] = []
    block = _extract_label_block(text, "scan")
    if not block:
        return [f"{fname} missing label ':scan'"]
    if ":manifest_add_list" not in block:
        errs.append(f"{fname} :scan must use ':manifest_add_list'")
    if ":manifest_add_env" in block:
        errs.append(f"{fname} :scan must not call ':manifest_add_env' in a loop")
    return errs


def _check_cleanup_font_fix(text: str) -> list[str]:
    errs: list[str] = []
    call_idx: int | None = None
    menu_idx: int | None = None
    for idx, line in enumerate(text.splitlines()):
        code = _strip_bat_comment(line).strip()
        if not code:
            continue
        if call_idx is None and re.search(r'\bcall\s+"[^"]*common\.bat"\s+:fix_console_font\b|\bcall\s+"%CLEANUP_COMMON%"\s+:fix_console_font\b', code, re.IGNORECASE):
            call_idx = idx
        if menu_idx is None and (re.match(r"^:menu\s*$", code, re.IGNORECASE) or code == EXPECTED_MENU_LINES[0]):
            menu_idx = idx
    if call_idx is None:
        errs.append("cleanup.bat must call ':fix_console_font'")
    elif menu_idx is not None and call_idx >= menu_idx:
        errs.append("cleanup.bat must call ':fix_console_font' before the first menu output")
    return errs


def _check_cleanup_menu(text: str) -> list[str]:
    errs: list[str] = []
    errs.extend(_check_cleanup_font_fix(text))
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


def _check_os_update_long_path(text: str) -> list[str]:
    errs: list[str] = []
    scan_body = _powershell_body_for_label(text, "scan")
    if scan_body and ("\\\\?\\" not in scan_body or "DirSizeSafe" not in scan_body or "$lp=LongP $p" not in scan_body):
        errs.append("group_os_update.bat :scan DirSizeSafe must use the \\\\?\\ long-path prefix")
    sw_body = _powershell_body_for_label(text, "_act_swdist")
    if sw_body and ("\\\\?\\" not in sw_body or "SafeDel" not in sw_body or "$tp=LongP $target" not in sw_body):
        errs.append("group_os_update.bat :_act_swdist SafeDel must use the \\\\?\\ long-path prefix")
    return errs


def _check_os_update_real_size(text: str) -> list[str]:
    errs: list[str] = []
    scan_body = _powershell_body_for_label(text, "scan")
    if not scan_body:
        return errs
    for needle, desc in (
        ("GetCompressedFileSizeW", "Win32 GetCompressedFileSizeW"),
        ("GetFileInformationByHandle", "Win32 GetFileInformationByHandle"),
        ("Add-Type", "Add-Type native helper loader"),
        ("0xFFFFFFFF", "GetCompressedFileSizeW invalid-low check"),
        ("GetLastWin32Error", "GetCompressedFileSizeW last-error check"),
        ("$c.Length", "logical-length fallback"),
    ):
        if needle not in scan_body:
            errs.append(f"group_os_update.bat :scan must include {desc} ({needle})")
    return errs


def _check_common_long_path(text: str) -> list[str]:
    errs: list[str] = []
    dr_body = _powershell_body_for_label(text, "delete_record")
    if dr_body and ("\\\\?\\" not in dr_body or "$q.Enqueue((LongP $it.FullName))" not in dr_body):
        errs.append("common.bat :delete_record must walk directories with the \\\\?\\ long-path prefix")
    return errs


def _powershell_body_for_label(text: str, label: str) -> str:
    block = _extract_label_block(text, label)
    for line in block.splitlines():
        if re.search(r"\bpowershell\b.*-Command\b", line, re.IGNORECASE):
            bodies, _ = _find_ps_commands(line)
            if bodies:
                return bodies[0]
    return ""


def _ps_matching_brace(body: str, open_index: int) -> int | None:
    depth = 0
    in_single = False
    i = open_index
    while i < len(body):
        ch = body[i]
        if in_single:
            if ch == "'":
                if i + 1 < len(body) and body[i + 1] == "'":
                    i += 2
                    continue
                in_single = False
        elif ch == "'":
            in_single = True
        elif ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return None


def _inside_elevated_block(body: str, required: str) -> bool:
    elevated = re.compile(r"if\s*\(\s*\$env:CLEANUP_ELEVATED\s+-eq\s+'1'\s*\)\s*\{", re.IGNORECASE)
    for match in elevated.finditer(body):
        open_index = body.find("{", match.start(), match.end())
        close_index = _ps_matching_brace(body, open_index)
        if close_index is not None and re.search(required, body[open_index + 1 : close_index], re.IGNORECASE):
            return True
    return False


def _check_group_ai_result_log(text: str) -> list[str]:
    errs: list[str] = []
    tag_re = re.compile(r"\[(?:ĐÃ XÓA|BỎ QUA - ĐANG CHẠY|BỎ QUA|LỖI)\]")
    result_labels = ("_coi_do_del", "_coi_run_skip", "_coi_skip", "_coi_err")
    for lbl in result_labels:
        block = _extract_label_block(text, lbl)
        if not block:
            errs.append(f"group_ai.bat missing required result label ':{lbl}'")
            continue
        if not re.search(r'\bcall\s+"[^"]*report\.bat"\s+:result_log\b', block, re.IGNORECASE):
            errs.append(f"label ':{lbl}' must call report.bat ':result_log'")
        for line in block.splitlines():
            code = _strip_bat_comment(line)
            if not code:
                continue
            if re.search(r"\becho\b", code, re.IGNORECASE) and tag_re.search(code):
                errs.append(f"label ':{lbl}': must not print result tag with direct echo; use :result_log")
            if re.search(r"\becho\s*\(\s*%~3(?:\s|$)", code, re.IGNORECASE):
                errs.append(f"label ':{lbl}': must not use unquoted 'echo(%~3'; write CLEANUP_CANDIDATE without cmd parsing")
    for lineno, line in enumerate(text.splitlines(), start=1):
        code = _strip_bat_comment(line)
        if not code:
            continue
        if re.search(r"\becho\s*\(\s*%~3(?:\s|$)", code, re.IGNORECASE):
            msg = f"line {lineno}: unquoted 'echo(%~3' is unsafe for paths containing '&'"
            if not any("echo(%~3" in e for e in errs):
                errs.append(msg)
    return errs


def _check_group_system_contract(text: str) -> list[str]:
    errs: list[str] = []
    scan = _powershell_body_for_label(text, "scan")
    allowed = _powershell_body_for_label(text, "is_allowed")
    if not scan:
        return ["group_system.bat :scan PowerShell command is missing"]
    if not allowed:
        return ["group_system.bat :is_allowed PowerShell command is missing"]

    requirements = {
        ":scan": (
            (r"Pat\s+\$rec\s+0\s+'\*\.lnk'\s+\$true", "Recent .lnk entries"),
            (
                r"\$auto\s*=\s*Join-Path\s+\$rec\s+'AutomaticDestinations';\s*"
                r"Pat\s+\$auto\s+0\s+'\*\.automaticDestinations-ms'\s+\$true\s+"
                r"@\('f01b4d95cf55d32a\.automaticDestinations-ms','5f7b5f1e01b83767\.automaticDestinations-ms'\)",
                "AutomaticDestinations with both Quick Access exclusions",
            ),
            (
                r"\$office\s*=\s*Join-Path\s+\$R\s+'Microsoft\\Office\\Recent';\s*"
                r"Pat\s+\$office\s+0\s+'\*\.lnk'\s+\$true;\s*"
                r"Pat\s+\$office\s+0\s+'\*\.url'\s+\$true",
                "Office Recent .lnk and .url files",
            ),
            (
                r"Pat\s+\(Join-Path\s+\$L\s+'Microsoft\\Windows\\Explorer'\)\s+0\s+'iconcache_\*\.db'\s+\$true",
                "iconcache_*.db files",
            ),
            (r"Kids\s+\(Join-Path\s+\$L\s+'Microsoft\\Windows\\WER\\ReportArchive'\)\s+7", "profile WER ReportArchive"),
            (r"Kids\s+\(Join-Path\s+\$L\s+'Microsoft\\Windows\\WER\\ReportQueue'\)\s+7", "profile WER ReportQueue"),
            (r"Kids\s+\(Join-Path\s+\$L\s+'D3DSCache'\)\s+7", "profile D3DSCache"),
            (r"Pat\s+\(Join-Path\s+\$env:SystemRoot\s+'Prefetch'\)\s+7\s+'\*\.pf'\s+\$true", "Prefetch .pf files"),
        ),
        ":is_allowed": (
            (
                r"\$rec\s*=\s*Join-Path\s+\$R\s+'Microsoft\\Windows\\Recent';\s*"
                r"if\(\$parent\s+-ieq\s+\$rec\)\{\s*if\(-not\s+\$isDir\s+-and\s+\$name\s+-like\s+'\*\.lnk'\)",
                "Recent .lnk allowlist",
            ),
            (
                r"\$auto\s*=\s*Join-Path\s+\$rec\s+'AutomaticDestinations';\s*"
                r"if\(\$parent\s+-ieq\s+\$auto\)\{\s*if\(-not\s+\$isDir\s+-and\s+"
                r"\$name\s+-like\s+'\*\.automaticDestinations-ms'\s+-and\s+"
                r"-not\s+\(@\('f01b4d95cf55d32a\.automaticDestinations-ms','5f7b5f1e01b83767\.automaticDestinations-ms'\)\s+-contains\s+\$name\)\)",
                "AutomaticDestinations allowlist with both Quick Access exclusions",
            ),
            (
                r"\$office\s*=\s*Join-Path\s+\$R\s+'Microsoft\\Office\\Recent';\s*"
                r"if\(\$parent\s+-ieq\s+\$office\)\{\s*if\(-not\s+\$isDir\s+-and\s+"
                r"\(\$name\s+-like\s+'\*\.lnk'\s+-or\s+\$name\s+-like\s+'\*\.url'\)\)",
                "Office Recent .lnk and .url allowlist",
            ),
            (r"\$name\s+-like\s+'iconcache_\*\.db'", "iconcache_*.db allowlist"),
            (
                r"CheckUnder\s+\(Join-Path\s+\$L\s+'Microsoft\\Windows\\WER\\ReportArchive'\)\s+7",
                "profile WER ReportArchive allowlist",
            ),
            (
                r"CheckUnder\s+\(Join-Path\s+\$L\s+'Microsoft\\Windows\\WER\\ReportQueue'\)\s+7",
                "profile WER ReportQueue allowlist",
            ),
            (r"CheckUnder\s+\(Join-Path\s+\$L\s+'D3DSCache'\)\s+7", "profile D3DSCache allowlist"),
            (
                r"\$pf\s*=\s*Join-Path\s+\(\$env:SystemRoot\)\s+'Prefetch';\s*"
                r"if\(\$parent\s+-ieq\s+\$pf\s+-and\s+-not\s+\$isDir\s+-and\s+\$name\s+-like\s+'\*\.pf'\)\s*"
                r"\{\s*if\(AgeOk\s+7\)\{\s*Emit\s+\$pf\s*\}\s*\}",
                "Prefetch .pf allowlist",
            ),
        ),
    }
    for section, body, checks in ((":scan", scan, requirements[":scan"]), (":is_allowed", allowed, requirements[":is_allowed"])):
        for pattern, description in checks:
            if not re.search(pattern, body, re.IGNORECASE):
                errs.append(f"group_system.bat {section} missing {description}")
        if re.search(r"CustomDestinations", body, re.IGNORECASE):
            errs.append(f"group_system.bat {section} must not select CustomDestinations")

    if not _inside_elevated_block(scan, r"Pat\s+\(Join-Path\s+\$env:SystemRoot\s+'Prefetch'\)"):
        errs.append("group_system.bat :scan must scan Prefetch only inside CLEANUP_ELEVATED")
    if not _inside_elevated_block(allowed, r"\$pf\s*=\s*Join-Path\s+\(\$env:SystemRoot\)\s+'Prefetch'"):
        errs.append("group_system.bat :is_allowed must allow Prefetch only inside CLEANUP_ELEVATED")
    return errs


def _self_test_group_system_contract() -> list[str]:
    source = Path(__file__).resolve().parents[2] / "windows" / "lib" / "group_system.bat"
    if not source.is_file():
        return ["self-test 'group_system_contract' could not read group_system.bat"]
    original = source.read_text(encoding="utf-8")
    exclusions = ("f01b4d95cf55d32a.automaticDestinations-ms", "5f7b5f1e01b83767.automaticDestinations-ms")
    cases: list[tuple[str, str, str, str]] = [
        ("scan AutomaticDestinations", "$auto=Join-Path $rec 'AutomaticDestinations'", "", "AutomaticDestinations"),
        ("allow AutomaticDestinations", "$auto=Join-Path $rec 'AutomaticDestinations'", "", "AutomaticDestinations"),
        ("scan excludes Quick Access file 1", exclusions[0], "", "Quick Access exclusions"),
        ("scan excludes Quick Access file 2", exclusions[1], "", "Quick Access exclusions"),
        ("allow excludes Quick Access file 1", exclusions[0], "", "Quick Access exclusions"),
        ("allow excludes Quick Access file 2", exclusions[1], "", "Quick Access exclusions"),
        ("scan Office Recent", "$office=Join-Path $R 'Microsoft\\Office\\Recent'", "", "Office Recent"),
        ("allow Office Recent", "$office=Join-Path $R 'Microsoft\\Office\\Recent'", "", "Office Recent"),
        ("scan Office .lnk", "Pat $office 0 '*.lnk' $true", "", "Office Recent"),
        ("scan Office .url", "Pat $office 0 '*.url' $true", "", "Office Recent"),
        ("allow Office extensions", "$name -like '*.lnk' -or $name -like '*.url'", "$name -like '*.lnk'", "Office Recent"),
        ("scan iconcache", "iconcache_*.db", "", "iconcache_*.db"),
        ("allow iconcache", "iconcache_*.db", "", "iconcache_*.db"),
        ("scan profile WER ReportArchive", "Kids (Join-Path $L 'Microsoft\\Windows\\WER\\ReportArchive') 7", "", "profile WER ReportArchive"),
        ("allow profile WER ReportArchive", "CheckUnder (Join-Path $L 'Microsoft\\Windows\\WER\\ReportArchive') 7", "", "profile WER ReportArchive"),
        ("scan profile WER ReportQueue", "Kids (Join-Path $L 'Microsoft\\Windows\\WER\\ReportQueue') 7", "", "profile WER ReportQueue"),
        ("allow profile WER ReportQueue", "CheckUnder (Join-Path $L 'Microsoft\\Windows\\WER\\ReportQueue') 7", "", "profile WER ReportQueue"),
        ("scan D3DSCache", "Kids (Join-Path $L 'D3DSCache') 7", "", "profile D3DSCache"),
        ("allow D3DSCache", "CheckUnder (Join-Path $L 'D3DSCache') 7", "", "profile D3DSCache"),
        ("scan Prefetch pattern", "Pat (Join-Path $env:SystemRoot 'Prefetch') 7 '*.pf' $true", "", "Prefetch .pf files"),
        ("allow Prefetch pattern", "$name -like '*.pf'", "", "Prefetch .pf allowlist"),
        ("scan Prefetch elevation", "if($env:CLEANUP_ELEVATED -eq '1'){", "", "scan Prefetch only inside CLEANUP_ELEVATED"),
        ("allow Prefetch elevation", "if($env:CLEANUP_ELEVATED -eq '1'){", "", "allow Prefetch only inside CLEANUP_ELEVATED"),
        ("scan rejects CustomDestinations", "$auto=Join-Path $rec 'AutomaticDestinations'", "$auto=Join-Path $rec 'CustomDestinations'", "must not select CustomDestinations"),
        ("allow rejects CustomDestinations", "$auto=Join-Path $rec 'AutomaticDestinations'", "$auto=Join-Path $rec 'CustomDestinations'", "must not select CustomDestinations"),
    ]
    failures: list[str] = []
    for name, old, new, expected in cases:
        section = "is_allowed" if name.startswith("allow") else "scan"
        start_match = re.search(rf"(?im)^:{section}\s*$", original)
        end_match = re.search(rf"(?im)^:{'allow_nops' if section == 'is_allowed' else 'scan_noinit'}\s*$", original)
        if start_match is None or end_match is None:
            failures.append(f"self-test '{name}' could not locate its section in group_system.bat")
            continue
        start = start_match.end()
        end = end_match.start()
        section_text = original[start:end]
        if name.endswith("elevation") and section == "is_allowed":
            index = section_text.rfind(old)
            broken_section = section_text[:index] + new + section_text[index + len(old) :] if index >= 0 else section_text
        else:
            broken_section = section_text.replace(old, new, 1)
        broken = original[:start] + broken_section + original[end:]
        if broken == original:
            failures.append(f"self-test '{name}' could not create its deliberately broken copy")
            continue
        errors = _check_group_system_contract(broken)
        if not any(expected.lower() in error.lower() for error in errors):
            failures.append(f"self-test '{name}' expected contract error containing {expected!r}, got {errors}")
    return failures


def run_self_test() -> list[str]:
    failures: list[str] = []
    common_dispatch = {"init"}

    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)

        cases: list[tuple[str, bytes, str]] = [
            ("bom", b"\xef\xbb\xbf@echo off\r\n", "BOM"),
            ("lf_only", b"@echo off\necho hi\n", "LF"),
            ("long_line", ("@echo off\r\nrem " + "a" * (MAX_LINE_LEN + 10) + "\r\n").encode("utf-8"), "exceeds"),
            (
                "expanded_long_command",
                ('@echo off\r\npowershell -NoProfile -Command "' + "%X%" * 32 + '"\r\n').encode("utf-8"),
                "expanded command length",
            ),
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
                "ps_alias_shadow_sc",
                b'@echo off\r\npowershell -NoProfile -Command "function SC($d){ $d }; SC $x"\r\n',
                "shadows built-in alias 'sc'",
            ),
            (
                "ps_alias_shadow_cls_ci",
                b'@echo off\r\npowershell -NoProfile -Command "function cls($n){ $n }; cls $x"\r\n',
                "shadows built-in alias 'cls'",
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
                "group_ai.bat",
                (
                    "@echo off\r\n"
                    ":_coi_do_del\r\n"
                    "echo   [ĐÃ XÓA] %~3\r\n"
                    "exit /b 0\r\n"
                ).encode("utf-8"),
                "direct echo",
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

        # Negative self-test: group_ai.bat with one label missing :result_log must fail
        sub_gai = tmp_path / "sub_group_ai_nolog"
        sub_gai.mkdir()
        f_gai = sub_gai / "group_ai.bat"
        f_gai.write_bytes(
            (
                "@echo off\r\n"
                ":_coi_do_del\r\n"
                'set "CLEANUP_MSG_LINE=  [ĐÃ XÓA] %~3"\r\n'
                'call "%~dp0report.bat" :result_log\r\n'
                "exit /b 0\r\n"
                ":_coi_run_skip\r\n"
                'set "CLEANUP_MSG_LINE=  [BỎ QUA - ĐANG CHẠY] %~3"\r\n'
                'call "%~dp0report.bat" :result_log\r\n'
                "exit /b 0\r\n"
                ":_coi_skip\r\n"
                'set "CLEANUP_MSG_LINE=  [BỎ QUA] %~3"\r\n'
                "exit /b 0\r\n"
                ":_coi_err\r\n"
                'set "CLEANUP_MSG_LINE=  [LỖI] %~3"\r\n'
                'call "%~dp0report.bat" :result_log\r\n'
                "exit /b 0\r\n"
            ).encode("utf-8")
        )
        errs_gai = check_file(f_gai, common_dispatch)
        if not any("_coi_skip" in e and ":result_log" in e for e in errs_gai):
            failures.append(f"self-test 'group_ai_one_label_no_result_log' expected _coi_skip :result_log error, got {errs_gai}")

        # Negative self-test: group_ai.bat missing a required result label must fail
        sub_gai_miss = tmp_path / "sub_group_ai_missing_label"
        sub_gai_miss.mkdir()
        f_gai_miss = sub_gai_miss / "group_ai.bat"
        f_gai_miss.write_bytes(
            (
                "@echo off\r\n"
                ":_coi_do_del\r\n"
                'call "%~dp0report.bat" :result_log\r\n'
                "exit /b 0\r\n"
                ":_coi_run_skip\r\n"
                'call "%~dp0report.bat" :result_log\r\n'
                "exit /b 0\r\n"
                ":_coi_skip\r\n"
                'call "%~dp0report.bat" :result_log\r\n'
                "exit /b 0\r\n"
            ).encode("utf-8")
        )
        errs_gai_miss = check_file(f_gai_miss, common_dispatch)
        if not any("_coi_err" in e and "missing" in e for e in errs_gai_miss):
            failures.append(f"self-test 'group_ai_missing_label' expected missing _coi_err error, got {errs_gai_miss}")

        # Negative self-test: group_ai.bat using unquoted echo(%~3 must fail
        sub_gai_eq = tmp_path / "sub_group_ai_echo_unquoted"
        sub_gai_eq.mkdir()
        f_gai_eq = sub_gai_eq / "group_ai.bat"
        f_gai_eq.write_bytes(
            (
                "@echo off\r\n"
                ":_coi_do_del\r\n"
                'if /i "%_kd%"=="file" >>"%CLEANUP_AI_DEL_MAINS%" echo(%~3\r\n'
                'call "%~dp0report.bat" :result_log\r\n'
                "exit /b 0\r\n"
                ":_coi_run_skip\r\n"
                'call "%~dp0report.bat" :result_log\r\n'
                "exit /b 0\r\n"
                ":_coi_skip\r\n"
                'call "%~dp0report.bat" :result_log\r\n'
                "exit /b 0\r\n"
                ":_coi_err\r\n"
                'call "%~dp0report.bat" :result_log\r\n'
                "exit /b 0\r\n"
            ).encode("utf-8")
        )
        errs_gai_eq = check_file(f_gai_eq, common_dispatch)
        if not any("echo(%~3" in e for e in errs_gai_eq):
            failures.append(f"self-test 'group_ai_echo_unquoted' expected echo(%~3 error, got {errs_gai_eq}")

        # Negative self-test: group_os_update.bat :scan missing \\?\ prefix in DirSizeSafe must fail
        sub_osu_scan = tmp_path / "sub_osu_scan_nolp"
        sub_osu_scan.mkdir()
        f_osu_scan = sub_osu_scan / "group_os_update.bat"
        f_osu_scan.write_bytes(
            (
                "@echo off\r\n"
                ":scan\r\n"
                'powershell -NoProfile -Command "function DirSizeSafe($p){ Get-ChildItem -Force -LiteralPath $p }"\r\n'
                ":_act_swdist\r\n"
                'powershell -NoProfile -Command "try { Stop-Service bits } finally { Start-Service bits }"\r\n'
            ).encode("utf-8")
        )
        errs_osu_scan = check_file(f_osu_scan, common_dispatch)
        if not any("DirSizeSafe" in e and "\\\\?\\" in e for e in errs_osu_scan):
            failures.append(f"self-test 'osu_scan_no_longpath' expected DirSizeSafe long-path error, got {errs_osu_scan}")

        # Negative self-test: group_os_update.bat :scan missing real-size helper or fallback must fail
        for st_name, ps_body, expected in (
            (
                "osu_scan_no_gcfs",
                "function DirSizeSafe($p){ $lp=LongP $p; GetFileInformationByHandle; Add-Type; 0xFFFFFFFF; GetLastWin32Error; $c.Length; '\\\\?\\' }",
                "GetCompressedFileSizeW",
            ),
            (
                "osu_scan_no_gfih",
                "function DirSizeSafe($p){ $lp=LongP $p; GetCompressedFileSizeW; Add-Type; 0xFFFFFFFF; GetLastWin32Error; $c.Length; '\\\\?\\' }",
                "GetFileInformationByHandle",
            ),
            (
                "osu_scan_no_fallback",
                "function DirSizeSafe($p){ $lp=LongP $p; GetCompressedFileSizeW; GetFileInformationByHandle; Add-Type; 0xFFFFFFFF; GetLastWin32Error; '\\\\?\\' }",
                "$c.Length",
            ),
        ):
            sub_osu_rs = tmp_path / f"sub_{st_name}"
            sub_osu_rs.mkdir()
            f_osu_rs = sub_osu_rs / "group_os_update.bat"
            f_osu_rs.write_bytes(
                (
                    "@echo off\r\n"
                    ":scan\r\n"
                    f'powershell -NoProfile -Command "{ps_body}"\r\n'
                    ":_act_swdist\r\n"
                    'powershell -NoProfile -Command "try { Stop-Service bits } finally { Start-Service bits }"\r\n'
                ).encode("utf-8")
            )
            errs_osu_rs = check_file(f_osu_rs, common_dispatch)
            if not any(expected in e for e in errs_osu_rs):
                failures.append(f"self-test '{st_name}' expected error containing {expected!r}, got {errs_osu_rs}")

        # Negative self-test: group_os_update.bat :_act_swdist missing \\?\ prefix in SafeDel must fail
        sub_osu_sw = tmp_path / "sub_osu_sw_nolp"
        sub_osu_sw.mkdir()
        f_osu_sw = sub_osu_sw / "group_os_update.bat"
        f_osu_sw.write_bytes(
            (
                "@echo off\r\n"
                ":_act_swdist\r\n"
                'powershell -NoProfile -Command "function SafeDel($target){ [IO.File]::Delete($target) }; try { Stop-Service bits } finally { Start-Service bits }"\r\n'
            ).encode("utf-8")
        )
        errs_osu_sw = check_file(f_osu_sw, common_dispatch)
        if not any("SafeDel" in e and "\\\\?\\" in e for e in errs_osu_sw):
            failures.append(f"self-test 'osu_swdist_no_longpath' expected SafeDel long-path error, got {errs_osu_sw}")

        # Negative self-test: common.bat :delete_record missing \\?\ prefix must fail
        sub_lib_cmn = tmp_path / "cmn_nolp" / "lib"
        sub_lib_cmn.mkdir(parents=True)
        f_cmn = sub_lib_cmn / "common.bat"
        f_cmn.write_bytes(
            (
                "@echo off\r\n"
                ":delete_record\r\n"
                'powershell -NoProfile -Command "$q=New-Object System.Collections.Queue; $q.Enqueue($it.FullName); Get-ChildItem -Force -LiteralPath $d -ErrorAction Stop"\r\n'
            ).encode("utf-8")
        )
        errs_cmn = check_file(f_cmn, common_dispatch)
        if not any(":delete_record" in e and "\\\\?\\" in e for e in errs_cmn):
            failures.append(f"self-test 'common_delete_record_no_longpath' expected delete_record long-path error, got {errs_cmn}")

        # Negative self-test: common.bat missing :fix_console_font or touching registry must fail
        if not any(":fix_console_font" in e and "missing" in e for e in errs_cmn):
            failures.append(f"self-test 'common_missing_fix_console_font' expected missing label error, got {errs_cmn}")
        for st_name, bad_stmt, expected in (
            ("fcf_hkcu", "echo HKCU\\Console", "HKCU"),
            ("fcf_reg_add", "reg add HKLM\\Software\\Test", "reg add"),
            ("fcf_set_itemprop", 'powershell -NoProfile -Command "Set-ItemProperty -Path x -Name y -Value 1"', "Set-ItemProperty"),
        ):
            sub_fcf = tmp_path / st_name / "lib"
            sub_fcf.mkdir(parents=True)
            f_fcf = sub_fcf / "common.bat"
            f_fcf.write_bytes(
                (
                    "@echo off\r\n"
                    'if /i "%_CL%"==":fix_console_font" (shift & goto :fix_console_font)\r\n'
                    ":fix_console_font\r\n"
                    f"{bad_stmt}\r\n"
                    "exit /b 0\r\n"
                ).encode("utf-8")
            )
            errs_fcf = check_file(f_fcf, {"fix_console_font"})
            if not any(expected in e and "registry" in e for e in errs_fcf):
                failures.append(f"self-test '{st_name}' expected registry error containing {expected!r}, got {errs_fcf}")

        for st_name, bad_stmt, expected in (
            ("fcf_set_consolas", 'string[] names=new string[]{~Consolas~,~Courier New~};', "must not set Consolas"),
            ("fcf_set_lucida", 'string[] names=new string[]{~Cascadia Mono~,~Lucida Console~};', "must not set Lucida Console"),
            ("fcf_echo_consolas", 'if "%errorlevel%"=="2" echo Use Consolas', "must not recommend Consolas"),
        ):
            sub_fcf = tmp_path / st_name / "lib"
            sub_fcf.mkdir(parents=True)
            f_fcf = sub_fcf / "common.bat"
            f_fcf.write_bytes(
                (
                    "@echo off\r\n"
                    'if /i "%_CL%"==":fix_console_font" (shift & goto :fix_console_font)\r\n'
                    ":fix_console_font\r\n"
                    f"{bad_stmt}\r\n"
                    "exit /b 0\r\n"
                ).encode("utf-8")
            )
            errs_fcf = check_file(f_fcf, {"fix_console_font"})
            if not any(expected.lower() in e.lower() for e in errs_fcf):
                failures.append(f"self-test '{st_name}' expected error containing {expected!r}, got {errs_fcf}")

        # Negative self-test: cleanup.bat missing :fix_console_font call or calling after :menu must fail
        sub_cf_miss = tmp_path / "sub_cf_miss"
        sub_cf_miss.mkdir()
        f_cf_miss = sub_cf_miss / "cleanup.bat"
        f_cf_miss.write_bytes(
            (
                "@echo off\r\n:menu\r\n"
                + "\r\n".join(EXPECTED_MENU_LINES)
                + f'\r\nset /p "CLEANUP_CHOICE={EXPECTED_PROMPT_SUBSTR}"\r\n'
            ).encode("utf-8")
        )
        errs_cf_miss = check_file(f_cf_miss, {"fix_console_font"})
        if not any("must call ':fix_console_font'" in e for e in errs_cf_miss):
            failures.append(f"self-test 'cleanup_missing_fix_console_font' expected missing call error, got {errs_cf_miss}")

        sub_cf_late = tmp_path / "sub_cf_late"
        sub_cf_late.mkdir()
        f_cf_late = sub_cf_late / "cleanup.bat"
        f_cf_late.write_bytes(
            (
                "@echo off\r\n:menu\r\n"
                + "\r\n".join(EXPECTED_MENU_LINES)
                + '\r\ncall "%CLEANUP_COMMON%" :fix_console_font\r\n'
                + f'set /p "CLEANUP_CHOICE={EXPECTED_PROMPT_SUBSTR}"\r\n'
            ).encode("utf-8")
        )
        errs_cf_late = check_file(f_cf_late, {"fix_console_font"})
        if not any("before the first menu output" in e for e in errs_cf_late):
            failures.append(f"self-test 'cleanup_late_fix_console_font' expected order error, got {errs_cf_late}")

        # Positive self-test: escaped ^) and quoted ")" inside a block must pass
        pos_paren = tmp_path / "pos_echo_paren.bat"
        pos_paren.write_bytes(
            b'@echo off\r\nif "1"=="1" (\r\n  echo total ^(2 items^)\r\n  echo path: "C:\\a (b)"\r\n)\r\n'
        )
        pos_errs = check_file(pos_paren, common_dispatch)
        if pos_errs:
            failures.append(f"positive self-test 'pos_echo_paren' unexpectedly failed: {pos_errs}")

    failures.extend(_self_test_group_system_contract())

    # Negative self-tests for progress, spinner, batch manifest, and QuickEdit restore
    common_spinner_base = (
        'if /i "%_CL%"==":spin_start" (shift & goto :spin_start)\r\n'
        'if /i "%_CL%"==":spin_stop" (shift & goto :spin_stop)\r\n'
        ':spin_start\r\n'
        'echo CLEANUP_SPIN_LABEL\r\n'
        ':spin_stop\r\n'
        'echo CLEANUP_SPIN_DONE_LABEL\r\n'
    )
    if not any("fixed time limit" in e for e in _check_common_spinner(
        common_spinner_base.replace(
            ':spin_start\r\n',
            ':spin_start\r\nwhile($true -and ((Get-Date)-$t0).TotalSeconds -lt 600){ $parent.HasExited; $sw.Elapsed.TotalSeconds }\r\n',
        )
    )):
        failures.append("self-test 'spinner_limit' expected fixed time limit error")
    if not any("HasExited" in e for e in _check_common_spinner(
        common_spinner_base.replace(':spin_start\r\n', ':spin_start\r\n$sw.Elapsed.TotalSeconds\r\n')
    )):
        failures.append("self-test 'spinner_parent' expected HasExited error")
    if not any("display elapsed time" in e for e in _check_common_spinner(
        common_spinner_base.replace(':spin_start\r\n', ':spin_start\r\nwhile($true){ $parent.HasExited }\r\n')
    )):
        failures.append("self-test 'spinner_elapsed' expected elapsed time error")
    for fname, label in (
        ("disk_usage.bat", "report"),
        ("group_browser.bat", "menu"),
        ("group_large.bat", "menu"),
        ("group_os_update.bat", "menu"),
    ):
        good_block = (
            f':{label}\r\n'
            'call "%~dp0common.bat" :spin_start\r\n'
            'call :scan\r\n'
            'call "%~dp0common.bat" :spin_stop\r\n'
        )
        if _check_menu_spinner(good_block, label, fname):
            failures.append(f"self-test 'menu_spinner_{fname}' positive case unexpectedly failed: {_check_menu_spinner(good_block, label, fname)}")
        for missing in (":spin_start", ":spin_stop"):
            bad_block = good_block.replace(f'call "%~dp0common.bat" {missing}', "rem removed")
            errs = _check_menu_spinner(bad_block, label, fname)
            if not any(missing in e for e in errs):
                failures.append(f"self-test 'menu_spinner_{fname}_{missing}' expected missing {missing} error, got {errs}")
    if not any(":spin_start" in e for e in _check_cleanup_spinner(":_scan_group_ui\ncall :_helper\n:other\n")):
        failures.append("self-test 'scan_group_spinner' expected missing :spin_start error")
    if not any(":restore_console_mode" in e for e in _check_cleanup_restore_mode(":finish\nexit /b 0\n:_arg_aidays_usage\nexit /b 2\n")):
        failures.append("self-test 'restore_console_mode' expected restore error")
    if not any("must use ':manifest_add_list'" in e for e in _check_group_scan_uses_batch_manifest(":scan\ncall x :manifest_add_env\n:other\n", "group_x.bat")):
        failures.append("self-test 'batch_manifest' expected manifest_add_list error")
    if not any("progress_tick" in e for e in _check_clean_loop_progress(":clean\ncall :progress_init 3\ncall :progress_clear\n:other\n", "clean", "group_ai.bat")):
        failures.append("self-test 'clean_progress' expected progress_tick error")
    if not any("must not launch PowerShell" in e for e in _check_common_progress_and_batch_manifest(
        'if /i "%_CL%"==":restore_console_mode"\r\n'
        'if /i "%_CL%"==":manifest_add_list"\r\n'
        'if /i "%_CL%"==":progress_init"\r\n'
        'if /i "%_CL%"==":progress_tick"\r\n'
        'if /i "%_CL%"==":progress_clear"\r\n'
        ":restore_console_mode\r\nexit /b 0\r\n"
        ":manifest_add_list\r\nexit /b 0\r\n"
        ":progress_init\r\nIsOutputRedirected CLEANUP_RESULT_ACTIVE\r\n"
        ":progress_tick\r\npowershell -Command 1\r\n"
        ":progress_clear\r\nexit /b 0\r\n"
        ":fix_console_font\r\nCONIN$ GetConsoleMode SetConsoleMode 0x0080 0xFFFFFFBF\r\n"
        ":clean_group\r\n:cg_ok\r\n:progress_init :progress_tick :progress_clear\r\n"
    )):
        failures.append("self-test 'progress_tick_no_ps' expected no-powershell error")

    # Negative self-tests for clean_engine.ps1 and engine wiring
    with tempfile.TemporaryDirectory() as eng_tmp:
        et = Path(eng_tmp)
        f_bom = et / "bom.ps1"
        f_bom.write_bytes(b"\xef\xbb\xbf# ok\r\nexit 4\r\n")
        if not any("BOM" in e for e in _check_clean_engine(f_bom)):
            failures.append("self-test 'engine_bom' expected BOM error")

        f_alias = et / "alias.ps1"
        f_alias.write_bytes(b"function sc { }\r\nexit 4\r\n")
        if not any("alias" in e.lower() for e in _check_clean_engine(f_alias)):
            failures.append("self-test 'engine_alias' expected alias shadow error")

        f_ri = et / "ri.ps1"
        f_ri.write_bytes(b"Remove-Item -LiteralPath x -Recurse\r\nexit 4\r\n")
        if not any("Remove-Item -Recurse" in e for e in _check_clean_engine(f_ri)):
            failures.append("self-test 'engine_remove_recurse' expected Remove-Item -Recurse error")

        f_miss = et / "missing.ps1"
        if not any("missing" in e.lower() for e in _check_clean_engine(f_miss)):
            failures.append("self-test 'engine_missing' expected missing file error")

        f_no4 = et / "no4.ps1"
        f_no4.write_bytes(b"# no exit 4\r\nexit 0\r\n")
        if not any("exit 4" in e for e in _check_clean_engine(f_no4)):
            failures.append("self-test 'engine_exit4' expected exit 4 error")

        f_mix = et / "mixed_eol.ps1"
        f_mix.write_bytes(b"# line1\r\n# line2\nexit 4\r\n")
        if not any("mixed" in e.lower() for e in _check_clean_engine(f_mix)):
            failures.append("self-test 'engine_mixed_eol' expected mixed line ending error")

        f_lf = et / "lf_only.ps1"
        f_lf.write_bytes(b"# line1\nif ($group -eq '7' -and $env:CLEANUP_TRASH_PROJ_CONFIRMED -ne '1') { exit 2 }\nexit 4\n")
        if _check_clean_engine(f_lf):
            failures.append(f"positive self-test 'engine_lf_only' unexpectedly failed: {_check_clean_engine(f_lf)}")

        f_noguard = et / "noguard.ps1"
        f_noguard.write_bytes(b"# missing group 7 guard\r\nexit 4\r\n")
        if not any("CLEANUP_TRASH_PROJ_CONFIRMED" in e for e in _check_clean_engine(f_noguard)):
            failures.append("self-test 'engine_no_g7_guard' expected CLEANUP_TRASH_PROJ_CONFIRMED error")

    bad_common = (
        'if /i "%_CL%"==":run_clean_engine"\r\n'
        ":run_clean_engine\r\nexit /b 0\r\n"
        ":clean_group\r\ncall :progress_init 2\r\nexit /b 0\r\n"
    )
    bad_ai = ":clean\r\ncall :progress_init 3\r\nexit /b 0\r\n"
    bad_trash = (
        ":clean\r\ncall :progress_init 6\r\nexit /b 0\r\n"
        ":_clean_one_trash_item\r\nexit /b 0\r\n"
        ":pm_after_report\r\n"
        'set "CLEANUP_TRASH_PROJ_CONFIRMED=1"\r\n'
        "powershell -Command \"if($env:CLEANUP_TRASH_CONFIRM -ceq 'XOA'){ exit 0 }else{ exit 1 }\"\r\n"
        'set "CLEANUP_PS_GROUP=7"\r\n'
        'call "%CLEANUP_COMMON%" :progress_init 7\r\n'
    )
    wiring_errs = _check_engine_wiring(bad_common, bad_ai, bad_trash)
    for needle in (
        "stale clean_counts.txt",
        "clean_engine.ps1",
        "CLEANUP_ENGINE_FALLBACK",
        "group_ai.bat :clean",
        "group_trash.bat :clean",
        "group_trash.bat :projects_menu must call :run_clean_engine",
        "must clear CLEANUP_TRASH_PROJ_CONFIRMED",
        "only after the XOA confirmation",
    ):
        if not any(needle.lower() in e.lower() for e in wiring_errs):
            failures.append(f"self-test 'engine_wiring' expected error containing {needle!r}, got {wiring_errs}")

    return failures


def _extract_span(text: str, start_label: str, end_label: str) -> str:
    sm = re.search(rf"(?im)^\s*:{re.escape(start_label)}\s*$", text)
    if sm is None:
        return ""
    em = re.search(rf"(?im)^\s*:{re.escape(end_label)}\s*$", text[sm.end():])
    if em is None:
        return text[sm.end():]
    return text[sm.end() : sm.end() + em.start()]


def _check_clean_engine(engine_path: Path) -> list[str]:
    errs: list[str] = []
    if not engine_path.is_file():
        return [f"missing required engine file: {engine_path.name}"]
    raw = engine_path.read_bytes()
    if raw.startswith(b"\xef\xbb\xbf"):
        errs.append(f"{engine_path.name}: file has UTF-8 BOM")
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError as exc:
        errs.append(f"{engine_path.name}: invalid UTF-8: {exc}")
        return errs
    crlf_count = raw.count(b"\r\n")
    no_crlf = raw.replace(b"\r\n", b"")
    lf_count = no_crlf.count(b"\n")
    bare_cr = b"\r" in no_crlf
    if bare_cr or (crlf_count > 0 and lf_count > 0):
        errs.append(f"{engine_path.name}: must use consistent LF or CRLF line endings (not mixed)")
    if re.search(r"Remove-Item\b[^\r\n]*-Recurse\b", text, re.IGNORECASE):
        errs.append(f"{engine_path.name}: must never use Remove-Item -Recurse")
    no_comments = "\n".join(ln for ln in text.splitlines() if not ln.lstrip().startswith("#"))
    if not re.search(r"\bexit\s+4\b", no_comments, re.IGNORECASE):
        errs.append(f"{engine_path.name}: must use distinct exit 4 when stopped midway")
    if not re.search(
        r"if\s*\(\s*\$group\s+-eq\s+'7'\s+-and\s+\$env:CLEANUP_TRASH_PROJ_CONFIRMED\s+-ne\s+'1'\s*\)\s*\{\s*exit\s+2\s*\}",
        no_comments,
        re.IGNORECASE,
    ):
        errs.append(f"{engine_path.name}: must refuse group 7 unless CLEANUP_TRASH_PROJ_CONFIRMED is '1' (exit 2)")
    no_str = re.sub(r"'(?:''|[^'])*'", "''", no_comments)
    seen: set[str] = set()
    for m in re.finditer(r"\bfunction\s+([A-Za-z_][A-Za-z0-9_-]*)\b", no_str, re.IGNORECASE):
        name = m.group(1)
        low = name.lower()
        if low in PS_BUILTIN_ALIASES and low not in seen:
            seen.add(low)
            errs.append(f"{engine_path.name}: function '{name}' shadows built-in PS 5.1 alias '{low}'")
    return errs


def _check_engine_wiring(common_text: str, group_ai_text: str, group_trash_text: str | None = None) -> list[str]:
    errs: list[str] = []
    if not re.search(r'if\s+/i\s+"%_CL%"==":run_clean_engine"', common_text, re.IGNORECASE):
        errs.append("common.bat dispatch table missing ':run_clean_engine'")
    rce = _extract_span(common_text, "run_clean_engine", "clean_group")
    if not rce:
        errs.append("common.bat missing label ':run_clean_engine'")
    else:
        if "del /f /q" not in rce.lower() or "CLEANUP_COUNTS_FILE" not in rce:
            errs.append("common.bat :run_clean_engine must delete stale clean_counts.txt before start")
        if "clean_engine.ps1" not in rce or "ScriptBlock" not in rce:
            errs.append("common.bat :run_clean_engine must invoke clean_engine.ps1 via ScriptBlock")
        if '"%_eng_rc%"=="2"' not in rce or '"%_eng_rc%"=="3"' not in rce:
            errs.append("common.bat :run_clean_engine must limit fallback refusal check to exit codes 2 and 3")
        if "CLEANUP_RESULT_INCOMPLETE=1" not in rce or "CLEANUP_RESULT_WARNED=1" not in rce or "CLEANUP_RESULT_ACTIVE=0" not in rce:
            errs.append("common.bat :run_clean_engine must propagate result_file_failed flags")
        if "bị dừng giữa chừng" not in rce:
            errs.append("common.bat :run_clean_engine must print stopped-early Vietnamese message when stopped midway")

    cg = _extract_span(common_text, "clean_group", "delete_record")
    if cg:
        if "call :run_clean_engine" not in cg.lower() or 'if not "%CLEANUP_ENGINE_FALLBACK%"=="1" exit /b 0' not in cg:
            errs.append("common.bat :clean_group must call :run_clean_engine and skip fallback unless CLEANUP_ENGINE_FALLBACK==1")
        if cg.lower().find("call :run_clean_engine") > cg.lower().find("call :progress_init"):
            errs.append("common.bat :clean_group must call :run_clean_engine before :progress_init")

    ai_clean = _extract_span(group_ai_text, "clean", "_clean_one_item")
    if ai_clean:
        if 'call "%CLEANUP_COMMON%" :run_clean_engine'.lower() not in ai_clean.lower() or 'if not "%CLEANUP_ENGINE_FALLBACK%"=="1" exit /b 0' not in ai_clean:
            errs.append("group_ai.bat :clean must call :run_clean_engine and skip fallback unless CLEANUP_ENGINE_FALLBACK==1")
        if ai_clean.lower().find(":run_clean_engine") > ai_clean.lower().find(":progress_init"):
            errs.append("group_ai.bat :clean must call :run_clean_engine before :progress_init")

    if group_trash_text is not None:
        tr_clean = _extract_span(group_trash_text, "clean", "_clean_one_trash_item")
        if tr_clean:
            if 'call "%CLEANUP_COMMON%" :run_clean_engine'.lower() not in tr_clean.lower() or 'if not "%CLEANUP_ENGINE_FALLBACK%"=="1" exit /b 0' not in tr_clean:
                errs.append("group_trash.bat :clean must call :run_clean_engine and skip fallback unless CLEANUP_ENGINE_FALLBACK==1")
            if tr_clean.lower().find(":run_clean_engine") > tr_clean.lower().find(":progress_init"):
                errs.append("group_trash.bat :clean must call :run_clean_engine before :progress_init")
            if 'set "CLEANUP_TRASH_PROJ_CONFIRMED=1"' in tr_clean:
                errs.append("group_trash.bat :clean must not set CLEANUP_TRASH_PROJ_CONFIRMED=1")

        tr_pm = _extract_span(group_trash_text, "pm_after_report", "__no_such_end_label__")
        if tr_pm:
            set_idx = tr_pm.find('set "CLEANUP_TRASH_PROJ_CONFIRMED=1"')
            xoa_idx = tr_pm.find("-ceq 'XOA'")
            run_idx = tr_pm.lower().find('call "%cleanup_common%" :run_clean_engine')
            clr_idx = tr_pm.find('set "CLEANUP_TRASH_PROJ_CONFIRMED="')
            prog_idx = tr_pm.lower().find(":progress_init")
            if run_idx < 0 or 'if not "%CLEANUP_ENGINE_FALLBACK%"=="1" goto :pm_after_clean' not in tr_pm:
                errs.append("group_trash.bat :projects_menu must call :run_clean_engine and skip fallback to :pm_after_clean unless CLEANUP_ENGINE_FALLBACK==1")
            if prog_idx >= 0 and run_idx >= 0 and run_idx > prog_idx:
                errs.append("group_trash.bat :projects_menu must call :run_clean_engine before :progress_init")
            if set_idx < 0 or xoa_idx < 0 or set_idx < xoa_idx:
                errs.append("group_trash.bat :projects_menu must set CLEANUP_TRASH_PROJ_CONFIRMED=1 only after the XOA confirmation")
            if clr_idx < 0 or (run_idx >= 0 and clr_idx < run_idx):
                errs.append("group_trash.bat :projects_menu must clear CLEANUP_TRASH_PROJ_CONFIRMED after :run_clean_engine")
        if group_trash_text.count('CLEANUP_TRASH_PROJ_CONFIRMED=1') != 1:
            errs.append("group_trash.bat must set CLEANUP_TRASH_PROJ_CONFIRMED=1 in exactly one place (:projects_menu)")

    return errs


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
        print("PASS: self-tests (negative cases rejected; positive case accepted)")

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

    engine_path = repo_root / "windows" / "lib" / "clean_engine.ps1"
    eng_errs = _check_clean_engine(engine_path)
    if eng_errs:
        print("FAIL: windows/lib/clean_engine.ps1")
        for e in eng_errs:
            print(f"  - {e}")
        all_errors.extend(eng_errs)
    else:
        print("PASS: windows/lib/clean_engine.ps1")

    group_ai_path = repo_root / "windows" / "lib" / "group_ai.bat"
    group_trash_path = repo_root / "windows" / "lib" / "group_trash.bat"
    wiring_errs = _check_engine_wiring(
        common_path.read_bytes().decode("utf-8"),
        group_ai_path.read_bytes().decode("utf-8"),
        group_trash_path.read_bytes().decode("utf-8"),
    )
    if wiring_errs:
        print("FAIL: engine wiring")
        for e in wiring_errs:
            print(f"  - {e}")
        all_errors.extend(wiring_errs)
    else:
        print("PASS: engine wiring")

    if all_errors:
        print(f"\nFAILED with {len(all_errors)} issue(s).")
        return 1

    print(f"\nALL CHECKS PASSED ({len(targets)} files + self-tests).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
