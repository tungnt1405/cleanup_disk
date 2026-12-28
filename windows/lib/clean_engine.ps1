# clean_engine.ps1 - Fast single-process cleaning engine for groups 2, 3, 4, 5, 6 and 7 (Windows PowerShell 5.1)
# Invoke from a .bat file with this exact line (reads UTF-8 without BOM and avoids -File execution policy issues):
#   powershell -NoProfile -NonInteractive -Command "& ([ScriptBlock]::Create([IO.File]::ReadAllText($env:CLEANUP_ENGINE,[Text.Encoding]::UTF8)))"
#
# Input environment variables:
#   CLEANUP_PS_GROUP              2, 3, 4, 5, 6 or 7
#   CLEANUP_TRASH_PROJ_CONFIRMED  Must be '1' for group 7 (set only by group_trash.bat :projects_menu after typing XOA)
#   CLEANUP_MANIFEST       Path to manifest.tsv (size<TAB>kind<TAB>group<TAB>path)
#   CLEANUP_DIR            Session temp directory (writes clean_counts.txt and group 3 ai_deleted_mains.txt)
#   CLEANUP_FREED_FILE     Path to append freed byte sizes for deleted items
#   CLEANUP_RESULT_ACTIVE  '1' to append result lines to CLEANUP_RESULT_FILE, otherwise stdout
#   CLEANUP_RESULT_FILE    Path to ket-qua-xoa.txt
#   CLEANUP_AI_DAYS        Integer 1..3650 (default 7), re-read per item at delete time
#   CLEANUP_ELEVATED       '1' when running with administrator privileges
#   CLEANUP_ROOTS_FILE     Path to roots.txt (group 4)
#   USERPROFILE, TEMP, TMP, SystemRoot, ProgramData
#
# Exit codes:
#   0  Group processed (even if items were skipped or failed to delete)
#   2  Missing or invalid environment configuration (nothing was deleted)
#   3  Failed to read manifest or initialize output files (nothing was deleted)
#   4  Stopped midway after item processing began (do NOT run fallback)

$ErrorActionPreference = 'Stop'

# ---- Script-level constants and state ----
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$script:CrLf = [string]([char]13) + [string]([char]10)
$script:ProjectMarkers = @(
    '.git', '.svn', '.hg', 'package.json', 'pyproject.toml', 'Cargo.toml',
    'go.mod', 'pom.xml', 'build.gradle', 'build.gradle.kts', 'composer.json'
)
$script:ProjectMarkerSet = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
foreach ($marker in $script:ProjectMarkers) { [void]$script:ProjectMarkerSet.Add($marker) }
$script:UuidRe = '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
$script:SidecarRe = '^(logs_\d+\.sqlite|[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\.db)-(wal|shm)$'
$script:AiCacheDirs = @('cache', 'caches', 'tmp', 'temp', 'code cache', 'gpucache', 'cacheddata', 'cachedextensionvsixs', 'dawnwebgpucache', 'dawngraphitecache')
$script:AiLogDirs = @('log', 'logs', 'debug')
$script:VsCodeCacheDirs = @('Cache', 'CachedData', 'CachedExtensionVSIXs', 'Code Cache', 'GPUCache', 'DawnWebGPUCache', 'DawnGraphiteCache')
$script:RecentExcluded = @('f01b4d95cf55d32a.automaticDestinations-ms', '5f7b5f1e01b83767.automaticDestinations-ms')
$script:ExcludedUserRe = '^(?i)(Public|Default|Default User|All Users|Shared)$'
$script:ReparseFlag = [int][IO.FileAttributes]::ReparsePoint
$script:HiddenOrSystemFlag = [int]([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)
# Classic Windows PowerShell 5.1 path-length limits (measured empirically without \\?\ prefix):
# - Get-Item -Force -LiteralPath: succeeds for files and folders with Length <= 259; returns $null at >= 260.
# - Get-ChildItem -Force -LiteralPath (used by group 4 empty-dir check): succeeds for Length <= 257; throws at >= 258.
# Folders whose own path is within the classic limit but contain deeper descendants > 260 are still deleted via \\?\.
$script:ClassicGetItemMaxLen = 259
$script:ClassicGetChildItemMaxLen = 257
# Folders whose own path is near MAX_PATH (235..259) are deleted via cmd.exe's real `rd /s /q` so
# near-limit and partial-delete behavior matches common.bat :delete_record by construction.
$script:ClassicRdFallbackMinLen = 235

$script:DelCount = 0
$script:SkipCount = 0
$script:ErrCount = 0
$script:ResultFileFailed = 0
$script:StartedItems = $false
$script:CountsWriteFailed = $false
$script:ResultActive = $false
$script:ResultFile = ''
$script:ResultWarned = $false
$script:CountsFile = ''
$script:FreedFile = ''
$script:AiDeletedMainsFile = ''
$script:AiDeletedMains = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
$script:ProcSnapshot = $null
$script:ProcStopwatch = $null
$script:RunningCache = @{}
$script:ProcMatchCache = @{}
# Per-item memo for Test-NoReparseChain; cleared when Test-Group3Allowed exits.
$script:ChainCache = $null
$script:LastProgressLen = 0
$script:PackageRoots = $null
$script:TrashSids = $null

# ---- Path and safety helpers ----
function ConvertTo-LongPath {
    param([string]$Path)
    if ([string]::IsNullOrEmpty($Path)) { return $Path }
    if ($Path.StartsWith('\\?\')) { return $Path }
    $full = [IO.Path]::GetFullPath($Path)
    if ($full.StartsWith('\\')) { return '\\?\UNC\' + $full.Substring(2) }
    return '\\?\' + $full
}

function Remove-LongPrefix {
    param([string]$Path)
    if ([string]::IsNullOrEmpty($Path)) { return $Path }
    if ($Path.StartsWith('\\?\UNC\', [StringComparison]::OrdinalIgnoreCase)) {
        return '\\' + $Path.Substring(8)
    }
    if ($Path.StartsWith('\\?\')) { return $Path.Substring(4) }
    return $Path
}

function Test-HasControlChar {
    param([string]$Path)
    if ([string]::IsNullOrEmpty($Path)) { return $true }
    return ($Path -match '[\x00-\x1F\x7F]')
}

function Test-HasParentRef {
    param([string]$Path)
    if ([string]::IsNullOrEmpty($Path)) { return $true }
    return ($Path -match '(^|[\\/])\.\.([\\/]|$)')
}

function Test-ClassicOwnPathTooLong {
    param([string]$Path, [switch]$IsDirForChildList)
    if ([string]::IsNullOrEmpty($Path)) { return $true }
    $clean = (Remove-LongPrefix $Path) -replace '\\+$', ''
    if ($IsDirForChildList -and $clean.Length -gt $script:ClassicGetChildItemMaxLen) { return $true }
    return ($clean.Length -gt $script:ClassicGetItemMaxLen)
}

function Get-ItemSafe {
    param([string]$Path)
    if ([string]::IsNullOrEmpty($Path)) { return $null }
    try {
        $lp = ConvertTo-LongPath $Path
        $it = Get-Item -Force -LiteralPath $lp -ErrorAction SilentlyContinue
        if ($null -ne $it) { return $it }
        return $null
    } catch {
        return $null
    }
}

function Test-ReparsePoint {
    param([string]$Path)
    if ([string]::IsNullOrEmpty($Path)) { return $true }
    try {
        $lp = ConvertTo-LongPath $Path
        $attr = [IO.File]::GetAttributes($lp)
        return (([int]$attr -band $script:ReparseFlag) -ne 0)
    } catch {
        return $true
    }
}

function Test-PathExistsSafe {
    param([string]$Path)
    if ([string]::IsNullOrEmpty($Path)) { return $false }
    try {
        $lp = ConvertTo-LongPath $Path
        if ([IO.File]::Exists($lp)) { return $true }
        if ([IO.Directory]::Exists($lp)) { return $true }
        return $false
    } catch {
        return $false
    }
}

function Test-FileExistsSafe {
    param([string]$Path)
    if ([string]::IsNullOrEmpty($Path)) { return $false }
    try {
        return [IO.File]::Exists((ConvertTo-LongPath $Path))
    } catch {
        return $false
    }
}

function Test-DirExistsSafe {
    param([string]$Path)
    if ([string]::IsNullOrEmpty($Path)) { return $false }
    try {
        return [IO.Directory]::Exists((ConvertTo-LongPath $Path))
    } catch {
        return $false
    }
}

function Get-ChildItemsSafe {
    param([string]$Path)
    $lp = ConvertTo-LongPath $Path
    return Get-ChildItem -Force -LiteralPath $lp -ErrorAction Stop
}

function Test-NoReparseChain {
    param([string]$Path)
    if ([string]::IsNullOrEmpty($Path)) { return $false }
    try {
        $clean = Remove-LongPrefix $Path
        $full = [IO.Path]::GetFullPath($clean)
        $root = [IO.Path]::GetPathRoot($full)
        if ([string]::IsNullOrEmpty($root)) { return $false }
        if ($root -ieq $full) { return $true }
        $rel = $full.Substring($root.Length).TrimStart([char]92)
        $cur = $root
        $cache = $script:ChainCache
        if ($null -ne $cache -and $cache.ContainsKey($full)) { return $cache[$full] }
        foreach ($seg in $rel.Split([char]92)) {
            if ($seg.Length -eq 0) { continue }
            if ($cur.EndsWith([char]92)) { $cur = $cur + $seg } else { $cur = $cur + [char]92 + $seg }
            if ($null -ne $cache -and $cache.ContainsKey($cur)) {
                if (-not $cache[$cur]) {
                    $cache[$full] = $false
                    return $false
                }
                continue
            }
            try {
                $attr = [IO.File]::GetAttributes((ConvertTo-LongPath $cur))
            } catch {
                if ($null -ne $cache) { $cache[$cur] = $false; $cache[$full] = $false }
                return $false
            }
            if (([int]$attr -band $script:ReparseFlag) -ne 0) {
                if ($null -ne $cache) { $cache[$cur] = $false; $cache[$full] = $false }
                return $false
            }
            if ($null -ne $cache) { $cache[$cur] = $true }
        }
        if ($null -ne $cache) { $cache[$full] = $true }
        return $true
    } catch {
        return $false
    }
}

function Test-ProjectDir {
    param([string]$Path)
    if ([string]::IsNullOrEmpty($Path)) { return $false }
    try {
        $lp = ConvertTo-LongPath $Path
        if (-not [IO.Directory]::Exists($lp)) { return $false }
        foreach ($m in $script:ProjectMarkers) {
            $mp = [IO.Path]::Combine($lp, $m)
            if ([IO.File]::Exists($mp) -or [IO.Directory]::Exists($mp)) { return $true }
        }
        return $false
    } catch {
        return $true
    }
}

function Test-GoodItem {
    param($Item)
    if ($null -eq $Item) { return $false }
    try {
        $full = Remove-LongPrefix $Item.FullName
        if ([string]::IsNullOrEmpty($full)) { return $false }
        if (-not (Test-NoReparseChain $full)) { return $false }
        if (([int]$Item.Attributes -band $script:ReparseFlag) -ne 0) { return $false }
        if (Test-HasControlChar $full) { return $false }
        $isDir = $Item.PSIsContainer
        if ($null -eq $isDir) {
            $isDir = (([int]$Item.Attributes -band [int][IO.FileAttributes]::Directory) -ne 0)
        }
        if ($isDir -and (Test-ProjectDir $full)) { return $false }
        return $true
    } catch {
        return $false
    }
}

function Test-PathSafe {
    param([string]$Root, [string]$Path)
    try {
        if ([string]::IsNullOrEmpty($Root) -or [string]::IsNullOrEmpty($Path)) { return $false }
        $cleanPath = Remove-LongPrefix $Path
        $cleanRoot = Remove-LongPrefix $Root
        if (-not [IO.Path]::IsPathRooted($cleanPath)) { return $false }
        if (Test-HasParentRef $cleanPath) { return $false }
        $cleanRoot = $cleanRoot -replace '\\+$', ''
        if ($cleanRoot.Length -lt 3) { return $false }
        $rp = [IO.Path]::GetFullPath($cleanRoot)
        $pp = [IO.Path]::GetFullPath($cleanPath)
        if (-not ($pp -ieq $rp -or $pp.StartsWith($rp + [char]92, [StringComparison]::OrdinalIgnoreCase))) {
            return $false
        }
        if (-not (Test-NoReparseChain $rp)) { return $false }
        if (-not (Test-NoReparseChain $pp)) { return $false }
        return $true
    } catch {
        return $false
    }
}

function Test-BadName {
    param([string]$Name)
    if ($Name -ieq 'lock' -or $Name -like '*.lock' -or $Name -like '*.lck' -or $Name -ieq '_locks') {
        return $true
    }
    return $false
}

function Get-AiDays {
    [int]$d = 7
    if ([int]::TryParse($env:CLEANUP_AI_DAYS, [ref]$d) -and $d -ge 1 -and $d -le 3650) {
        return $d
    }
    return 7
}

function Test-ItemOlderThan {
    param($Item, [datetime]$Cutoff)
    try {
        return ($null -ne $Item -and $Item.LastWriteTime -lt $Cutoff)
    } catch {
        return $false
    }
}

function Test-DirAllOld {
    param($DirItem, [datetime]$Cutoff)
    if (-not (Test-GoodItem $DirItem) -or -not $DirItem.PSIsContainer -or -not (Test-ItemOlderThan $DirItem $Cutoff)) {
        return $false
    }
    try {
        # Old DAO walks with plain Get-ChildItem (throws at >= 258) and validates each entry with plain Get-Item (fails at >= 260).
        $rootClean = (Remove-LongPrefix $DirItem.FullName) -replace '\\+$', ''
        if ($rootClean.Length -gt $script:ClassicGetChildItemMaxLen) { return $false }
        $q = New-Object System.Collections.Queue
        $q.Enqueue((ConvertTo-LongPath $rootClean))
        while ($q.Count -gt 0) {
            $cur = $q.Dequeue()
            foreach ($child in (New-Object IO.DirectoryInfo $cur).GetFileSystemInfos()) {
                if ($script:ProjectMarkerSet.Contains($child.Name)) { return $false }
                $attr = [int]$child.Attributes
                if (($attr -band $script:ReparseFlag) -ne 0) { return $false }
                $childClean = (Remove-LongPrefix $child.FullName) -replace '\\+$', ''
                if ([string]::IsNullOrEmpty($childClean)) { return $false }
                if ([IO.Path]::GetFullPath($childClean) -cne $childClean) {
                    if (-not (Test-GoodItem $child)) { return $false }
                }
                if (Test-HasControlChar $childClean) { return $false }
                if ($childClean.Length -gt $script:ClassicGetItemMaxLen) { return $false }
                if (-not ($child.LastWriteTime -lt $Cutoff)) { return $false }
                if (($attr -band [int][IO.FileAttributes]::Directory) -ne 0) {
                    if ($childClean.Length -gt $script:ClassicGetChildItemMaxLen) { return $false }
                    $q.Enqueue((ConvertTo-LongPath $childClean))
                }
            }
        }
        return $true
    } catch {
        return $false
    }
}

function Get-UserHomes {
    $homes = New-Object System.Collections.ArrayList
    if (-not [string]::IsNullOrEmpty($env:USERPROFILE)) {
        [void]$homes.Add($env:USERPROFILE.TrimEnd([char]92))
    }
    if ($env:CLEANUP_ELEVATED -eq '1' -and -not [string]::IsNullOrEmpty($env:USERPROFILE)) {
        try {
            $uroot = Join-Path ([IO.Path]::GetPathRoot($env:USERPROFILE)) 'Users'
            $ui = Get-ItemSafe $uroot
            if ($null -ne $ui -and $ui.PSIsContainer) {
                $me = if ($homes.Count -gt 0) { $homes[0] } else { '' }
                foreach ($u in (Get-ChildItem -Force -Directory -LiteralPath $uroot -ErrorAction SilentlyContinue)) {
                    if (([int]$u.Attributes -band $script:ReparseFlag) -ne 0) { continue }
                    if (([int]$u.Attributes -band $script:HiddenOrSystemFlag) -ne 0) { continue }
                    if ($u.Name -match $script:ExcludedUserRe) { continue }
                    if (-not [string]::IsNullOrEmpty($me) -and $u.FullName -ieq $me) { continue }
                    [void]$homes.Add($u.FullName)
                }
            }
        } catch {
            # Ignore enumeration errors; keep current user home only
        }
    }
    return $homes
}

# ---- Output, progress and counts ----
function Clear-ProgressLine {
    if ($script:LastProgressLen -gt 0 -and -not [Console]::IsOutputRedirected) {
        [Console]::Write([string][char]13 + (' ' * $script:LastProgressLen) + [string][char]13)
        $script:LastProgressLen = 0
    }
}

function Write-ProgressLine {
    param([int]$Index, [int]$Total)
    if ([Console]::IsOutputRedirected -or -not $script:ResultActive) { return }
    $msg = "  Đang xử lý $Index/$Total..."
    try {
        $w = [Console]::WindowWidth - 1
        if ($w -gt 0 -and $msg.Length -gt $w) {
            $msg = $msg.Substring(0, $w)
        }
    } catch { }
    $pad = 0
    if ($script:LastProgressLen -gt $msg.Length) {
        $pad = $script:LastProgressLen - $msg.Length
    }
    [Console]::Write([string][char]13 + $msg + (' ' * $pad))
    $script:LastProgressLen = $msg.Length
}

function Write-CountsFile {
    param([switch]$ThrowOnError)
    $line = "$($script:DelCount)|$($script:SkipCount)|$($script:ErrCount)|$($script:ResultFileFailed)$($script:CrLf)"
    try {
        [IO.File]::WriteAllText($script:CountsFile, $line, $script:Utf8NoBom)
        return $true
    } catch {
        $script:CountsWriteFailed = $true
        if ($ThrowOnError) { throw }
        return $false
    }
}

function Write-ResultLine {
    param([string]$Prefix, [string]$Path)
    $safePath = $Path -replace '[\x00-\x1F\x7F]', '?'
    $line = $Prefix + $safePath
    if ($script:ResultActive -and -not [string]::IsNullOrEmpty($script:ResultFile)) {
        try {
            [IO.File]::AppendAllText($script:ResultFile, $line + $script:CrLf, $script:Utf8NoBom)
            return
        } catch {
            $script:ResultActive = $false
            $script:ResultFileFailed = 1
            if (-not $script:ResultWarned) {
                $script:ResultWarned = $true
                Clear-ProgressLine
                [Console]::Error.WriteLine(('Cảnh báo: không ghi được file kết quả xóa "' + $script:ResultFile + '"; các dòng còn lại sẽ in trực tiếp trên màn hình.'))
            }
        }
    }
    Clear-ProgressLine
    Write-Output $line
}

# ---- Process snapshot (group 3 running-app detection) ----
function Update-ProcessSnapshot {
    $needRefresh = $false
    if ($null -eq $script:ProcStopwatch -or -not $script:ProcStopwatch.IsRunning) {
        $needRefresh = $true
    } elseif ($script:ProcStopwatch.Elapsed.TotalSeconds -ge 2.0) {
        $needRefresh = $true
    }
    if (-not $needRefresh) { return }
    $script:RunningCache = @{}
    try {
        $script:ProcSnapshot = @(Get-CimInstance -Query "SELECT ProcessId, Name, CommandLine FROM Win32_Process" -ErrorAction Stop | Where-Object { $_.ProcessId -ne $PID })
    } catch {
        $script:ProcSnapshot = $null
    }
    if ($null -eq $script:ProcStopwatch) {
        $script:ProcStopwatch = [Diagnostics.Stopwatch]::StartNew()
    } else {
        $script:ProcStopwatch.Restart()
    }
}

function Get-AiAgentFromPath {
    param([string]$Path)
    if ([string]::IsNullOrEmpty($Path)) { return '' }
    $lp = $Path.ToLowerInvariant()
    if ($lp -match '\\\.gemini\\antigravity(-cli|-ide)?(\\|$)|\\\.?antigravity([ -]ide)?(\\|$)') { return 'antigravity' }
    if ($lp -match '\\\.?claude(\\|$)') { return 'claude' }
    if ($lp -match '\\\.?codex(\\|$)') { return 'codex' }
    if ($lp -match '\\\.?copilot(\\|$)') { return 'copilot' }
    if ($lp -match '\\\.?opencode(\\|$)') { return 'opencode' }
    if ($lp -match '\\\.?hermes(\\|$)') { return 'hermes' }
    return ''
}

function Test-AiAgentRunning {
    param([string]$Agent)
    Update-ProcessSnapshot
    if ($script:RunningCache.ContainsKey($Agent)) {
        return $script:RunningCache[$Agent]
    }
    if ($null -eq $script:ProcSnapshot) {
        $script:RunningCache[$Agent] = $true
        return $true
    }
    $running = $false
    foreach ($p in $script:ProcSnapshot) {
        $n = [string]$p.Name
        $l = [string]$p.CommandLine
        $key = $Agent + [char]0 + $n + [char]0 + $l
        if ($script:ProcMatchCache.ContainsKey($key)) {
            if ($script:ProcMatchCache[$key]) { $running = $true; break }
            continue
        }
        $hit = $false
        switch ($Agent) {
            'claude' {
                $hit = ($n -imatch '^claude(-code)?(\.exe)?$' -or $l -imatch '^?([^\s]*[\/])?\.?claude(-code)?(\.exe)??(\s|$)|^?([^\s]*[\/])?(node|bun|deno)(\.exe)??\s+(-[^\s]+\s+)*?([^\s]*[\/])?(@anthropic-ai[\/]claude-code[\/][^\s]*|claude(\.(c|m)?js|\.exe)??(\s|$))|Claude\.app/Contents/MacOS/Claude')
            }
            'codex' {
                $hit = ($n -imatch '^codex(\.exe)?$' -or $l -imatch '^?([^\s]*[\/])?\.?codex(\.exe)??(\s|$)|^?([^\s]*[\/])?(node|bun|deno)(\.exe)??\s+(-[^\s]+\s+)*?([^\s]*[\/])?(@openai[\/]codex[\/][^\s]*|codex(\.(c|m)?js|\.exe)??(\s|$))|Codex\.app/Contents/MacOS/Codex')
            }
            'copilot' {
                $hit = ($n -imatch '^(copilot|github-copilot)(\.exe)?$' -or $l -imatch '^?([^\s]*[\/])?\.?(copilot|github-copilot)(\.exe)??(\s|$)|^?([^\s]*[\/])?(node|bun|deno)(\.exe)??\s+(-[^\s]+\s+)*?([^\s]*[\/])?(@github[\/]copilot[\/][^\s]*|copilot(\.(c|m)?js|\.exe)??(\s|$))')
            }
            'opencode' {
                $hit = ($n -imatch '^\.?opencode(\.exe)?$' -or $l -imatch '^?([^\s]*[\/])?\.?opencode(\.exe)??(\s|$)|^?([^\s]*[\/])?(node|bun|deno)(\.exe)??\s+(-[^\s]+\s+)*?([^\s]*[\/])?(opencode-ai[\/][^\s]*|\.?opencode(\.(c|m)?js|\.exe)??(\s|$))|OpenCode\.app/Contents/MacOS/OpenCode')
            }
            'hermes' {
                $hit = ($n -imatch '^(hermes|hermes-agent)(\.exe)?$' -or $l -imatch '^?([^\s]*[\/])?\.?(hermes|hermes-agent)(\.exe)??(\s|$)|^?([^\s]*[\/])?(node|bun|deno|python[0-9.]*)(\.exe)??\s+(-[^\s]+\s+)*?([^\s]*[\/])?hermes(-agent)?(\.(c|m)?js|\.py|\.exe)??(\s|$)')
            }
            'antigravity' {
                $hit = ($n -imatch '^(antigravity|antigravity-ide|antigravity-cli|agy)(\.exe)?$' -or $l -imatch '^?([^\s]*[\/])?\.?(antigravity|antigravity-ide|antigravity-cli|agy)(\.exe)??(\s|$)|Antigravity( IDE)?(\.exe|\.app/Contents/MacOS/)')
            }
        }
        $script:ProcMatchCache[$key] = $hit
        if ($hit) { $running = $true; break }
    }
    $script:RunningCache[$Agent] = $running
    return $running
}

# ---- Group 2 allowlist (group_system.bat :is_allowed) ----
function Test-Group2Allowed {
    param([string]$Candidate)
    try {
        if ([string]::IsNullOrEmpty($Candidate)) { return $false }
        if (Test-HasControlChar $Candidate) { return $false }
        if (Test-HasParentRef $Candidate) { return $false }
        $p = $Candidate -replace '\\+$', ''
        if (-not [IO.Path]::IsPathRooted($p)) { return $false }
        $it = Get-ItemSafe $p
        if ($null -eq $it) { return $false }
        if (([int]$it.Attributes -band $script:ReparseFlag) -ne 0) { return $false }
        $isDir = $it.PSIsContainer
        if ($isDir -and (Test-ProjectDir $p)) { return $false }
        $parent = [IO.Path]::GetDirectoryName($p)
        $name = [IO.Path]::GetFileName($p)
        $now = Get-Date

        $ageOk = {
            param([int]$Days)
            if ($Days -le 0) { return $true }
            return ($it.LastWriteTime -lt $now.AddDays(-$Days))
        }
        $checkUnder = {
            param([string]$Root, [int]$Days)
            if ([string]::IsNullOrEmpty($Root)) { return $null }
            $rp = [IO.Path]::GetFullPath($Root).TrimEnd([char]92)
            if ($parent -ieq $rp -and (& $ageOk $Days)) { return $rp }
            return $null
        }

        $matchedRoot = $null
        if (-not $matchedRoot) { $matchedRoot = & $checkUnder $env:TEMP 7 }
        if (-not $matchedRoot) { $matchedRoot = & $checkUnder $env:TMP 7 }

        if (-not $matchedRoot) {
            $homes = @(Get-UserHomes)
            foreach ($h in $homes) {
                $L = Join-Path $h 'AppData\Local'
                $R = Join-Path $h 'AppData\Roaming'
                $matchedRoot = & $checkUnder (Join-Path $L 'Temp') 7
                if ($matchedRoot) { break }
                $matchedRoot = & $checkUnder (Join-Path $L 'CrashDumps') 7
                if ($matchedRoot) { break }

                $rec = Join-Path $R 'Microsoft\Windows\Recent'
                if ($parent -ieq $rec -and -not $isDir -and $name -like '*.lnk') {
                    $matchedRoot = $rec; break
                }
                $auto = Join-Path $rec 'AutomaticDestinations'
                if ($parent -ieq $auto -and -not $isDir -and $name -like '*.automaticDestinations-ms' -and ($script:RecentExcluded -notcontains $name)) {
                    $matchedRoot = $auto; break
                }
                $office = Join-Path $R 'Microsoft\Office\Recent'
                if ($parent -ieq $office -and -not $isDir -and ($name -like '*.lnk' -or $name -like '*.url')) {
                    $matchedRoot = $office; break
                }
                $th = Join-Path $L 'Microsoft\Windows\Explorer'
                if ($parent -ieq $th -and -not $isDir -and ($name -like 'thumbcache_*.db' -or $name -like 'iconcache_*.db')) {
                    $matchedRoot = $th; break
                }
                $matchedRoot = & $checkUnder (Join-Path $L 'Microsoft\Windows\WER\ReportArchive') 7
                if ($matchedRoot) { break }
                $matchedRoot = & $checkUnder (Join-Path $L 'Microsoft\Windows\WER\ReportQueue') 7
                if ($matchedRoot) { break }
                $matchedRoot = & $checkUnder (Join-Path $L 'D3DSCache') 7
                if ($matchedRoot) { break }

                foreach ($app in @('Code', 'Cursor')) {
                    $ab = Join-Path $R $app
                    if (-not (Test-ProjectDir $ab)) {
                        if ($isDir -and ($script:VsCodeCacheDirs -contains $name) -and ($parent -ieq $ab)) {
                            $matchedRoot = $ab; break
                        }
                        $lg = Join-Path $ab 'logs'
                        if ($parent -ieq $lg -and (& $ageOk 7)) {
                            $matchedRoot = $lg; break
                        }
                    }
                }
                if ($matchedRoot) { break }

                $upName = [IO.Path]::GetFileName($parent)
                if (-not $isDir -and ([IO.Path]::GetDirectoryName($parent) -ieq $L) -and ($upName -like '*-updater') -and ($upName -ine 'pending') -and ($name -ieq 'installer.exe' -or $name -ieq 'update.zip')) {
                    if ((& $ageOk 7) -and (-not (Test-ProjectDir $parent))) {
                        $matchedRoot = $parent; break
                    }
                }

                $jb = Join-Path $L 'JetBrains'
                if ($isDir -and $name -ieq 'caches' -and ([IO.Path]::GetDirectoryName($parent) -ieq $jb)) {
                    $matchedRoot = $jb; break
                }
                $pp = [IO.Path]::GetDirectoryName($parent)
                if ([IO.Path]::GetFileName($parent) -ieq 'log' -and ([IO.Path]::GetDirectoryName($pp) -ieq $jb)) {
                    if (& $ageOk 7) {
                        $matchedRoot = $jb; break
                    }
                }
            }
        }

        if (-not $matchedRoot -and $env:CLEANUP_ELEVATED -eq '1') {
            $matchedRoot = & $checkUnder (Join-Path $env:SystemRoot 'Temp') 7
            if (-not $matchedRoot) {
                $cbs = Join-Path $env:SystemRoot 'Logs\CBS'
                if ($parent -ieq $cbs -and -not $isDir -and $name -like 'CbsPersist_*.log' -and (& $ageOk 7)) {
                    $matchedRoot = $cbs
                }
            }
            if (-not $matchedRoot) {
                $md = Join-Path $env:SystemRoot 'Minidump'
                if ($parent -ieq $md -and -not $isDir -and $name -like '*.dmp' -and (& $ageOk 7)) {
                    $matchedRoot = $md
                }
            }
            if (-not $matchedRoot) {
                $pf = Join-Path $env:SystemRoot 'Prefetch'
                if ($parent -ieq $pf -and -not $isDir -and $name -like '*.pf' -and (& $ageOk 7)) {
                    $matchedRoot = $pf
                }
            }
            if (-not $matchedRoot) { $matchedRoot = & $checkUnder (Join-Path $env:ProgramData 'Microsoft\Windows\WER\ReportArchive') 7 }
            if (-not $matchedRoot) { $matchedRoot = & $checkUnder (Join-Path $env:ProgramData 'Microsoft\Windows\WER\ReportQueue') 7 }
        }

        if ([string]::IsNullOrEmpty($matchedRoot)) { return $false }
        return (Test-PathSafe $matchedRoot $Candidate)
    } catch {
        return $false
    }
}

# ---- Group 3 allowlist and sidecar check (group_ai.bat) ----
function Test-ClaudeUuidDir {
    param($DirItem, [datetime]$Cutoff)
    if ($DirItem.Name -notmatch $script:UuidRe) { return $false }
    $full = Remove-LongPrefix $DirItem.FullName
    $s = Join-Path ([IO.Path]::GetDirectoryName($full)) ($DirItem.Name + '.jsonl')
    if (Test-PathExistsSafe $s) {
        $si = Get-ItemSafe $s
        if (-not (Test-GoodItem $si) -or $si.PSIsContainer -or -not (Test-ItemOlderThan $si $Cutoff)) {
            return $false
        }
    }
    return (Test-DirAllOld $DirItem $Cutoff)
}

function Test-AntigravityDbOld {
    param($DbItem, [datetime]$Cutoff)
    if (-not (Test-ItemOlderThan $DbItem $Cutoff)) { return $false }
    $w = (Remove-LongPrefix $DbItem.FullName) + '-wal'
    if (Test-PathExistsSafe $w) {
        $wi = Get-ItemSafe $w
        if (-not (Test-GoodItem $wi) -or $wi.PSIsContainer -or -not (Test-ItemOlderThan $wi $Cutoff)) {
            return $false
        }
    }
    return $true
}

function Test-Group3Sidecar {
    param([string]$Candidate)
    try {
        $nm = [IO.Path]::GetFileName($Candidate)
        if ($nm -notmatch $script:SidecarRe) { return 'not_sidecar' }
        $main = $Candidate.Substring(0, $Candidate.Length - 4)
        if (Test-PathExistsSafe $main) { return 'skip' }
        if (-not $script:AiDeletedMains.Contains($main)) { return 'skip' }
        $it = Get-ItemSafe $Candidate
        if (-not (Test-GoodItem $it) -or $it.PSIsContainer) { return 'skip' }
        return 'allow'
    } catch {
        return 'skip'
    }
}

function Test-Group3Allowed {
    param([string]$Candidate)
    try {
        $script:ChainCache = @{}
        if ([string]::IsNullOrEmpty($Candidate) -or (Test-HasControlChar $Candidate) -or (Test-HasParentRef $Candidate)) {
            return $false
        }
        $p = $Candidate -replace '\\+$', ''
        if (-not [IO.Path]::IsPathRooted($p)) { return $false }
        $it = Get-ItemSafe $p
        if ($null -eq $it -or (([int]$it.Attributes -band $script:ReparseFlag) -ne 0)) { return $false }
        $isDir = $it.PSIsContainer
        if ($isDir -and (Test-ProjectDir $p)) { return $false }
        $cut = (Get-Date).AddDays(-(Get-AiDays))
        $par = [IO.Path]::GetDirectoryName($p)
        $nm = [IO.Path]::GetFileName($p)
        $lw = $nm.ToLowerInvariant()
        $homes = @(Get-UserHomes)
        $matchedRoot = $null

        # Part 1: caches, logs, codex sqlite/sessions, claude projects/todos, copilot/opencode/hermes chats
        foreach ($h in $homes) {
            if ($matchedRoot) { break }
            $L = Join-Path $h 'AppData\Local'
            $R = Join-Path $h 'AppData\Roaming'
            foreach ($a in @('claude', 'antigravity', 'antigravity-ide', 'antigravity ide', 'copilot', 'opencode', 'hermes', 'codex')) {
                if ($matchedRoot) { break }
                foreach ($rt in @((Join-Path $h ('.' + $a)), (Join-Path $L $a), (Join-Path $R $a))) {
                    $rtNorm = [IO.Path]::GetFullPath($rt).TrimEnd([char]92)
                    if (-not $p.StartsWith($rtNorm + [char]92, [StringComparison]::OrdinalIgnoreCase)) { continue }
                    $ri = Get-ItemSafe $rt
                    if (-not (Test-GoodItem $ri) -or -not $ri.PSIsContainer) { continue }
                    $c = (Remove-LongPrefix $ri.FullName).TrimEnd([char]92)

                    if ($par -ieq $c) {
                        if ($isDir) {
                            if ($a -eq 'codex' -and ($lw -eq 'tmp' -or $lw -eq 'temp')) { continue }
                            if ($script:AiCacheDirs -contains $lw) { $matchedRoot = $c; break }
                        } else {
                            if (($lw -like '*.log' -or $lw -like '*.log.*') -and (Test-ItemOlderThan $it $cut)) {
                                $matchedRoot = $c; break
                            }
                        }
                    }

                    if (([IO.Path]::GetDirectoryName($par) -ieq $c) -and ($script:AiLogDirs -contains ([IO.Path]::GetFileName($par).ToLowerInvariant()))) {
                        $pi = Get-ItemSafe $par
                        if ((Test-GoodItem $pi) -and $pi.PSIsContainer) {
                            if ($isDir) {
                                if (Test-DirAllOld $it $cut) { $matchedRoot = $c; break }
                            } elseif ($lw -notlike '*.db' -and $lw -notlike '*.sqlite' -and $lw -notlike '*.sqlite3' -and (Test-ItemOlderThan $it $cut)) {
                                $matchedRoot = $c; break
                            }
                        }
                    }

                    if ($a -eq 'codex' -and [IO.Path]::GetFileName($c) -ieq '.codex' -and -not $isDir) {
                        if ($par -ieq $c -or $par -ieq (Join-Path $c 'sqlite')) {
                            if (($nm -match '^logs_\d+\.sqlite$') -or ($nm -match '^logs_\d+\.sqlite-(wal|shm)$')) {
                                $pi = Get-ItemSafe $par
                                if ((Test-GoodItem $pi) -and $pi.PSIsContainer) { $matchedRoot = $c; break }
                            }
                        }
                    }

                    if ($a -eq 'claude') {
                        $td = Join-Path $c 'todos'
                        if (-not $isDir -and $par -ieq $td -and $lw -like '*.json') {
                            if ((Test-GoodItem (Get-ItemSafe $td)) -and (Test-ItemOlderThan $it $cut)) {
                                $matchedRoot = $c; break
                            }
                        }
                        $pr = Join-Path $c 'projects'
                        if ([IO.Path]::GetDirectoryName($par) -ieq $pr) {
                            if ((Test-GoodItem (Get-ItemSafe $pr)) -and (Test-GoodItem (Get-ItemSafe $par))) {
                                if (-not $isDir -and $lw -like '*.jsonl' -and (Test-ItemOlderThan $it $cut)) {
                                    $matchedRoot = $c; break
                                }
                                if ($isDir -and (Test-ClaudeUuidDir $it $cut)) {
                                    $matchedRoot = $c; break
                                }
                            }
                        }
                    } elseif ($a -eq 'codex' -and -not $isDir -and $lw -like '*.jsonl') {
                        $ad = Join-Path $c 'archived_sessions'
                        if ($par -ieq $ad) {
                            if ((Test-GoodItem (Get-ItemSafe $ad)) -and (Test-ItemOlderThan $it $cut)) {
                                $matchedRoot = $c; break
                            }
                        }
                        $gp = [IO.Path]::GetDirectoryName($par)
                        $ggp = [IO.Path]::GetDirectoryName($gp)
                        $gggp = [IO.Path]::GetDirectoryName($ggp)
                        if ($gggp -ieq (Join-Path $c 'sessions') -and ([IO.Path]::GetFileName($ggp) -match '^\d{4}$') -and ([IO.Path]::GetFileName($gp) -match '^\d{2}$') -and ([IO.Path]::GetFileName($par) -match '^\d{2}$')) {
                            if ((Test-GoodItem (Get-ItemSafe $gggp)) -and (Test-GoodItem (Get-ItemSafe $ggp)) -and (Test-GoodItem (Get-ItemSafe $gp)) -and (Test-GoodItem (Get-ItemSafe $par)) -and (Test-ItemOlderThan $it $cut)) {
                                $matchedRoot = $c; break
                            }
                        }
                    } elseif ($a -eq 'copilot' -and $isDir -and $par -ieq (Join-Path $c 'session-state')) {
                        if ($nm -notmatch '^(?i)(\.session-operation-locks|session-store\.db)$' -and $nm -match $script:UuidRe -and (Test-GoodItem (Get-ItemSafe $par)) -and (Test-DirAllOld $it $cut)) {
                            $matchedRoot = $c; break
                        }
                    } else {
                        if (-not $isDir -and @('sessions', 'session-state', 'history', 'chats', 'conversations') -contains ([IO.Path]::GetFileName($par).ToLowerInvariant()) -and [IO.Path]::GetDirectoryName($par) -ieq $c) {
                            if ($lw -notlike '*.db' -and $lw -notlike '*.sqlite' -and $lw -notlike '*.sqlite3' -and (Test-ItemOlderThan $it $cut) -and (Test-GoodItem (Get-ItemSafe $par))) {
                                $matchedRoot = $c; break
                            }
                        }
                    }
                }
            }
        }

        # Part 2: .gemini\antigravity*\conversations (*.pb, *.db, *.db-wal, *.db-shm)
        if (-not $matchedRoot -and -not $isDir) {
            foreach ($h in $homes) {
                if ($matchedRoot) { break }
                foreach ($g in @('antigravity', 'antigravity-cli', 'antigravity-ide')) {
                    $rt = Join-Path $h ('.gemini\' + $g)
                    $rtNorm = [IO.Path]::GetFullPath($rt).TrimEnd([char]92)
                    if (-not $p.StartsWith($rtNorm + [char]92, [StringComparison]::OrdinalIgnoreCase)) { continue }
                    $ri = Get-ItemSafe $rt
                    if (-not (Test-GoodItem $ri) -or -not $ri.PSIsContainer) { continue }
                    $rf = Remove-LongPrefix $ri.FullName
                    $cv = Join-Path $rf 'conversations'
                    if ($par -ine $cv) { continue }
                    if (-not (Test-GoodItem (Get-ItemSafe $cv))) { continue }
                    if ($lw -like '*.pb' -and $nm.Substring(0, $nm.Length - 3) -match $script:UuidRe -and (Test-ItemOlderThan $it $cut)) {
                        $matchedRoot = $rf; break
                    }
                    if ($lw -like '*.db' -and $nm.Substring(0, $nm.Length - 3) -match $script:UuidRe -and (Test-AntigravityDbOld $it $cut)) {
                        $matchedRoot = $rf; break
                    }
                    if ($lw -match '\.db-(wal|shm)$') {
                        $mn = $p.Substring(0, $p.Length - 4)
                        $st = [IO.Path]::GetFileName($mn)
                        if ($st.Substring(0, $st.Length - 3) -match $script:UuidRe -and (Test-PathExistsSafe $mn)) {
                            $mi = Get-ItemSafe $mn
                            if ((Test-GoodItem $mi) -and -not $mi.PSIsContainer -and (Test-AntigravityDbOld $mi $cut)) {
                                $matchedRoot = $rf; break
                            }
                        }
                    }
                }
            }
        }

        if ([string]::IsNullOrEmpty($matchedRoot)) { return $false }
        return (Test-PathSafe $matchedRoot $Candidate)
    } catch {
        return $false
    } finally {
        $script:ChainCache = $null
    }
}

# ---- Group 4 allowlist (group_zero.bat :is_allowed) ----
function Test-Group4Allowed {
    param([string]$Candidate)
    try {
        $rf = $env:CLEANUP_ROOTS_FILE
        if ([string]::IsNullOrEmpty($rf) -or -not (Test-FileExistsSafe $rf)) { return $false }
        if ([string]::IsNullOrEmpty($Candidate) -or (Test-HasControlChar $Candidate) -or (Test-HasParentRef $Candidate)) {
            return $false
        }
        $p = $Candidate -replace '\\+$', ''
        if (-not [IO.Path]::IsPathRooted($p)) { return $false }
        $it = Get-ItemSafe $p
        if ($null -eq $it -or (([int]$it.Attributes -band $script:ReparseFlag) -ne 0)) { return $false }
        $now = Get-Date
        if ($it.PSIsContainer) {
            if (Test-ClassicOwnPathTooLong $p -IsDirForChildList) { return $false }
            $kids = @(Get-ChildItemsSafe $p)
            if ($kids.Count -ne 0) { return $false }
            if ($it.LastWriteTime -ge $now.AddHours(-24)) { return $false }
            if (Test-ProjectDir $p) { return $false }
        } else {
            if ($it.Length -ne 0) { return $false }
            if ($it.LastWriteTime -ge $now.AddHours(-24)) { return $false }
        }
        if (([int]$it.Attributes -band $script:HiddenOrSystemFlag) -ne 0) { return $false }
        $name = [IO.Path]::GetFileName($p)
        if ($name -like '.*') { return $false }
        if (Test-BadName $name) { return $false }
        $parent = [IO.Path]::GetDirectoryName($p)
        $matchedRoot = $null
        foreach ($root in [IO.File]::ReadAllLines($rf, [Text.Encoding]::UTF8)) {
            if ([string]::IsNullOrEmpty($root)) { continue }
            $rt = $root.Trim()
            if ($rt -notmatch '^[A-Za-z]:\\') { continue }
            $ri = Get-ItemSafe $rt
            if ($null -eq $ri -or -not $ri.PSIsContainer) { continue }
            if (([int]$ri.Attributes -band $script:ReparseFlag) -ne 0) { continue }
            $full = (Remove-LongPrefix $ri.FullName).TrimEnd([char]92)
            if ($full -ieq [IO.Path]::GetPathRoot($full)) { continue }
            if ($parent -ieq $full) { $matchedRoot = $full; break }
        }
        if ([string]::IsNullOrEmpty($matchedRoot)) { return $false }
        return (Test-PathSafe $matchedRoot $Candidate)
    } catch {
        return $false
    }
}

# ---- Group 5 allowlist (group_packages.bat :_build_roots + :is_allowed) ----
function Get-PackageRoots {
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $list = New-Object System.Collections.ArrayList
    $addRoot = {
        param([string]$r)
        if ([string]::IsNullOrEmpty($r)) { return }
        if ($r -notmatch '^[A-Za-z]:\\') { return }
        $it = Get-ItemSafe $r
        if ($null -eq $it -or -not $it.PSIsContainer) { return }
        if (([int]$it.Attributes -band $script:ReparseFlag) -ne 0) { return }
        $fullRaw = Remove-LongPrefix $it.FullName
        if (Test-HasControlChar $fullRaw) { return }
        if (-not (Test-NoReparseChain $fullRaw)) { return }
        if (Test-ProjectDir $fullRaw) { return }
        $full = $fullRaw.TrimEnd([char]92)
        if ($full -ieq [IO.Path]::GetPathRoot($full)) { return }
        if ($seen.Add($full)) { [void]$list.Add($full) }
    }
    $go = Get-Command go -ErrorAction SilentlyContinue
    $homes = @(Get-UserHomes)
    for ($hi = 0; $hi -lt $homes.Count; $hi++) {
        $h = $homes[$hi]
        $isCur = ($hi -eq 0)
        $L = Join-Path $h 'AppData\Local'
        $R = Join-Path $h 'AppData\Roaming'
        & $addRoot (Join-Path $L 'npm-cache\_cacache')
        & $addRoot (Join-Path $R 'npm-cache')
        & $addRoot (Join-Path $L 'pnpm\store')
        & $addRoot (Join-Path $L 'pnpm-cache')
        & $addRoot (Join-Path $L 'Microsoft\TypeScript')
        & $addRoot (Join-Path $L 'node-gyp\Cache')
        & $addRoot (Join-Path $L 'Yarn\Cache')
        & $addRoot (Join-Path $h '.bun\install\cache')
        & $addRoot (Join-Path $L 'pip\Cache')
        & $addRoot (Join-Path $L 'uv\cache')
        & $addRoot (Join-Path $L 'pypoetry\Cache')
        if ($isCur -and ($null -ne $go)) {
            $gc = [string](& go env GOCACHE 2>$null)
            $gc = $gc.Trim()
            $gm = [string](& go env GOMODCACHE 2>$null)
            $gm = $gm.Trim()
            if ($gc -match '^[A-Za-z]:\\') { & $addRoot $gc } else { & $addRoot (Join-Path $L 'go-build') }
            if ($gm -match '^[A-Za-z]:\\') { & $addRoot (Join-Path $gm 'cache') } else { & $addRoot (Join-Path $h 'go\pkg\mod\cache') }
        } else {
            & $addRoot (Join-Path $L 'go-build')
            & $addRoot (Join-Path $h 'go\pkg\mod\cache')
        }
        & $addRoot (Join-Path $h '.cargo\registry\cache')
        & $addRoot (Join-Path $h '.cargo\registry\src')
        & $addRoot (Join-Path $h '.cargo\git\db')
        & $addRoot (Join-Path $h '.cargo\git\checkouts')
        & $addRoot (Join-Path $h '.gradle\caches')
        & $addRoot (Join-Path $h '.gradle\daemon')
        & $addRoot (Join-Path $L 'Composer\cache')
        & $addRoot (Join-Path $L 'NuGet\v3-cache')
    }
    return $list
}

function Test-Group5Allowed {
    param([string]$Candidate)
    try {
        if ([string]::IsNullOrEmpty($Candidate) -or (Test-HasControlChar $Candidate) -or (Test-HasParentRef $Candidate)) {
            return $false
        }
        $p = $Candidate -replace '\\+$', ''
        if (-not [IO.Path]::IsPathRooted($p)) { return $false }
        $it = Get-ItemSafe $p
        if ($null -eq $it -or (([int]$it.Attributes -band $script:ReparseFlag) -ne 0)) { return $false }
        if ($it.PSIsContainer -and (Test-ProjectDir $p)) { return $false }
        $name = [IO.Path]::GetFileName($p)
        if (Test-BadName $name) { return $false }
        $parent = [IO.Path]::GetDirectoryName($p)
        $matchedRoot = $null
        foreach ($root in $script:PackageRoots) {
            $ri = Get-ItemSafe $root
            if ($null -eq $ri -or -not $ri.PSIsContainer) { continue }
            if (([int]$ri.Attributes -band $script:ReparseFlag) -ne 0) { continue }
            $rf = (Remove-LongPrefix $ri.FullName).TrimEnd([char]92)
            if ($parent -ieq $rf) { $matchedRoot = $rf; break }
        }
        if ([string]::IsNullOrEmpty($matchedRoot)) { return $false }
        return (Test-PathSafe $matchedRoot $Candidate)
    } catch {
        return $false
    }
}

# ---- Groups 6 and 7 allowlist and companion (group_trash.bat :_is_allowed_core, :_delete_companion_i) ----
function Get-TrashAllowedSids {
    $sids = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    try {
        $cur = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        if ($cur -and ($cur -match '^S-\d+(-\d+)+$')) { [void]$sids.Add($cur) }
    } catch { }
    if ($env:CLEANUP_ELEVATED -eq '1' -and -not [string]::IsNullOrEmpty($env:USERPROFILE)) {
        try {
            $up = Join-Path ([IO.Path]::GetPathRoot($env:USERPROFILE)) 'Users'
            $pat = $up + '\*'
            foreach ($pf in (Get-CimInstance Win32_UserProfile -ErrorAction SilentlyContinue)) {
                if ($pf.LocalPath -like $pat) {
                    $s = $pf.SID
                    if ($s -and ($s -match '^S-\d+(-\d+)+$')) { [void]$sids.Add($s) }
                }
            }
        } catch { }
    }
    return $sids
}

function Test-ProjectDirClassic {
    param([string]$Path)
    if ([string]::IsNullOrEmpty($Path)) { return $false }
    try {
        $clean = (Remove-LongPrefix $Path) -replace '\\+$', ''
        if ($clean.Length -gt $script:ClassicGetItemMaxLen) { return $false }
        $lp = ConvertTo-LongPath $clean
        if (-not [IO.Directory]::Exists($lp)) { return $false }
        foreach ($m in $script:ProjectMarkers) {
            # Windows PowerShell 5.1 plain Test-Path -LiteralPath sees both file and directory markers
            # only when the marker's full path length is <= 259 (returns $false at >= 260).
            $mpClean = [IO.Path]::Combine($clean, $m)
            if ($mpClean.Length -gt $script:ClassicGetItemMaxLen) { continue }
            $mp = [IO.Path]::Combine($lp, $m)
            if ([IO.File]::Exists($mp) -or [IO.Directory]::Exists($mp)) { return $true }
        }
        return $false
    } catch {
        return $false
    }
}

function Test-Group6Or7Allowed {
    param([string]$Candidate, [bool]$AllowProj)
    try {
        if ([string]::IsNullOrEmpty($Candidate)) { return $false }
        if (Test-HasControlChar $Candidate) { return $false }
        if (Test-HasParentRef $Candidate) { return $false }
        $p = $Candidate -replace '\\+$', ''
        if (-not [IO.Path]::IsPathRooted($p)) { return $false }
        $it = Get-ItemSafe $p
        if ($null -eq $it) { return $false }
        if (([int]$it.Attributes -band $script:ReparseFlag) -ne 0) { return $false }
        if ($AllowProj) {
            if (-not ($it.PSIsContainer -and (Test-ProjectDirClassic $p))) { return $false }
        } else {
            if ($it.PSIsContainer -and (Test-ProjectDir $p)) { return $false }
        }
        $name = [IO.Path]::GetFileName($p)
        if ($name -ieq 'desktop.ini') { return $false }
        $sids = $script:TrashSids
        if ($null -eq $sids -or $sids.Count -eq 0) { return $false }
        $drives = @()
        try {
            $drives = @([IO.DriveInfo]::GetDrives() | Where-Object {
                $_.IsReady -and ($_.DriveType -eq [IO.DriveType]::Fixed -or $_.DriveType -eq [IO.DriveType]::Removable)
            })
        } catch { }
        $parent = [IO.Path]::GetDirectoryName($p)
        $matchedRoot = $null
        foreach ($drv in $drives) {
            $dr = $drv.RootDirectory.FullName.TrimEnd([char]92)
            foreach ($sid in $sids) {
                $root = $dr + '\$Recycle.Bin\' + $sid
                $ri = Get-ItemSafe $root
                if ($null -eq $ri) { continue }
                if (-not $ri.PSIsContainer) { continue }
                if (([int]$ri.Attributes -band $script:ReparseFlag) -ne 0) { continue }
                $full = (Remove-LongPrefix $ri.FullName).TrimEnd([char]92)
                if ($parent -ieq $full) { $matchedRoot = $full; break }
            }
            if ($matchedRoot) { break }
        }
        if ([string]::IsNullOrEmpty($matchedRoot)) { return $false }
        return (Test-PathSafe $matchedRoot $Candidate)
    } catch {
        return $false
    }
}

function Remove-TrashCompanionI {
    param([string]$Candidate)
    try {
        if ([string]::IsNullOrEmpty($Candidate)) { return }
        $name = [IO.Path]::GetFileName($Candidate)
        if ($name.Length -lt 2 -or (-not $name.StartsWith('$R', [StringComparison]::OrdinalIgnoreCase))) { return }
        $dir = [IO.Path]::GetDirectoryName($Candidate)
        $comp = Join-Path $dir ('$I' + $name.Substring(2))
        if (Test-ClassicOwnPathTooLong $comp) { return }
        $ci = Get-ItemSafe $comp
        if ($null -eq $ci) { return }
        if ($ci.PSIsContainer) { return }
        if (([int]$ci.Attributes -band $script:ReparseFlag) -ne 0) { return }
        if (-not (Test-PathSafe $dir $comp)) { return }
        [void](Remove-SafeItem '6' 'file' $comp)
    } catch {
        # Companion deletion is silent; its failure changes nothing.
    }
}

# ---- Safe deletion (common.bat :delete_record) ----
function Remove-FileNoReadOnly {
    param([string]$LongPath, [switch]$AllowHidden)
    $origAttr = $null
    try {
        $origAttr = [IO.File]::GetAttributes($LongPath)
        if (([int]$origAttr -band $script:ReparseFlag) -ne 0) { return $false }
        # Standalone del /f /q deletes ReadOnly files, but refuses Hidden or System files; rd /s /q deletes all three.
        if (-not $AllowHidden -and (([int]$origAttr -band $script:HiddenOrSystemFlag) -ne 0)) {
            return $false
        }
        if (([int]$origAttr -band [int][IO.FileAttributes]::ReadOnly) -ne 0) {
            [IO.File]::SetAttributes($LongPath, ($origAttr -band (-bnot [IO.FileAttributes]::ReadOnly)))
        }
        [IO.File]::Delete($LongPath)
        return (-not [IO.File]::Exists($LongPath))
    } catch {
        if ($null -ne $origAttr -and [IO.File]::Exists($LongPath)) {
            try { [IO.File]::SetAttributes($LongPath, $origAttr) } catch { }
        }
        return $false
    }
}

function Remove-DirRecursiveSafe {
    param([string]$LongRoot)
    # Bottom-up deletion with per-entry reparse-point check (matches rd /s /q for RO/hidden/partial failure
    # while never following a link swapped in between pre-check and delete).
    $stack = New-Object System.Collections.Stack
    $dirs = New-Object System.Collections.Generic.List[string]
    $stack.Push($LongRoot)
    while ($stack.Count -gt 0) {
        $d = $stack.Pop()
        try {
            $da = [IO.File]::GetAttributes($d)
            if (([int]$da -band $script:ReparseFlag) -ne 0) { return $false }
        } catch {
            continue
        }
        $dirs.Add($d)
        try {
            $entries = (New-Object IO.DirectoryInfo $d).GetFileSystemInfos()
        } catch {
            continue
        }
        foreach ($entry in $entries) {
            try {
                $ea = [int]$entry.Attributes
                if (($ea -band $script:ReparseFlag) -ne 0) { return $false }
                if (($ea -band [int][IO.FileAttributes]::Directory) -ne 0) {
                    $stack.Push($entry.FullName)
                } else {
                    $fp = $entry.FullName
                    if (($ea -band [int][IO.FileAttributes]::ReadOnly) -ne 0) {
                        [void](Remove-FileNoReadOnly $fp -AllowHidden)
                    } else {
                        try {
                            [IO.File]::Delete($fp)
                        } catch {
                            [void](Remove-FileNoReadOnly $fp -AllowHidden)
                        }
                    }
                }
            } catch {
                # Continue attempting siblings like rd /s /q; final existence check reports [LỖI]
            }
        }
    }
    for ($i = $dirs.Count - 1; $i -ge 0; $i--) {
        $d = $dirs[$i]
        $origAttr = $null
        try {
            $origAttr = [IO.File]::GetAttributes($d)
            if (([int]$origAttr -band $script:ReparseFlag) -ne 0) { return $false }
            if (([int]$origAttr -band [int][IO.FileAttributes]::ReadOnly) -ne 0) {
                [IO.File]::SetAttributes($d, ($origAttr -band (-bnot [IO.FileAttributes]::ReadOnly)))
            }
            [IO.Directory]::Delete($d, $false)
        } catch {
            if ($null -ne $origAttr -and [IO.Directory]::Exists($d)) {
                try { [IO.File]::SetAttributes($d, $origAttr) } catch { }
            }
        }
    }
    return (-not [IO.Directory]::Exists($LongRoot))
}

function Remove-DirWithCmdRd {
    param([string]$CleanPath, [string]$LongPath)
    try {
        if ([string]::IsNullOrEmpty($CleanPath)) { return $false }
        if (Test-HasControlChar $CleanPath) { return $false }
        if ($CleanPath.Contains('"')) { return $false }
        $sysRoot = [string]$env:SystemRoot
        if ([string]::IsNullOrEmpty($sysRoot)) { return $false }
        $cmdExe = Join-Path $sysRoot 'System32\cmd.exe'
        if (-not [IO.File]::Exists($cmdExe)) { return $false }

        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $cmdExe
        $psi.Arguments = '/d /v:off /c if not exist "%CLEANUP_RD_TARGET%\" (exit /b 1) else (rd /s /q "%CLEANUP_RD_TARGET%" >nul 2>nul)'
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.EnvironmentVariables['CLEANUP_RD_TARGET'] = $CleanPath

        $proc = [Diagnostics.Process]::Start($psi)
        if ($null -eq $proc) { return $false }
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        $proc.WaitForExit()
        [void]$outTask.Result
        [void]$errTask.Result
        return ($proc.ExitCode -eq 0 -and -not [IO.Directory]::Exists($LongPath))
    } catch {
        return $false
    }
}

function Remove-SafeItem {
    param([string]$Group, [string]$Kind, [string]$Candidate)
    try {
        if ([string]::IsNullOrEmpty($Candidate)) { return $false }
        if (-not [IO.Path]::IsPathRooted($Candidate)) { return $false }
        if (Test-HasParentRef $Candidate) { return $false }
        if ($Candidate -match '^[A-Za-z]:\\$') { return $false }
        $it = Get-ItemSafe $Candidate
        if ($null -eq $it) { return $false }
        if (([int]$it.Attributes -band $script:ReparseFlag) -ne 0) { return $false }

        # Verify every ancestor directory exists and is not a reparse point
        $cur = [IO.Path]::GetDirectoryName($Candidate)
        while (-not [string]::IsNullOrEmpty($cur)) {
            try {
                $ca = [IO.File]::GetAttributes((ConvertTo-LongPath $cur))
            } catch {
                return $false
            }
            if (([int]$ca -band $script:ReparseFlag) -ne 0) { return $false }
            $next = [IO.Path]::GetDirectoryName($cur)
            if ($next -eq $cur) { break }
            $cur = $next
        }

        $lp = ConvertTo-LongPath (Remove-LongPrefix $it.FullName)

        # For containers, walk entire tree via \\?\ and abort if any reparse point or error occurs
        if ($it.PSIsContainer) {
            try {
                $q = New-Object System.Collections.Queue
                $q.Enqueue($lp)
                while ($q.Count -gt 0) {
                    $d = $q.Dequeue()
                    foreach ($ch in (New-Object IO.DirectoryInfo $d).GetFileSystemInfos()) {
                        $ca = [int]$ch.Attributes
                        if (($ca -band $script:ReparseFlag) -ne 0) { return $false }
                        if (($ca -band [int][IO.FileAttributes]::Directory) -ne 0) {
                            $q.Enqueue((ConvertTo-LongPath (Remove-LongPrefix $ch.FullName)))
                        }
                    }
                }
            } catch {
                return $false
            }
        }

        if ($Group -eq '4') {
            if ($Kind -ieq 'file') {
                if (-not [IO.File]::Exists($lp) -or [IO.Directory]::Exists($lp)) { return $false }
                $fi = Get-ItemSafe $Candidate
                if ($null -eq $fi -or $fi.PSIsContainer -or $fi.Length -ne 0) { return $false }
                return (Remove-FileNoReadOnly $lp)
            } elseif ($Kind -ieq 'dir') {
                if (-not [IO.Directory]::Exists($lp)) { return $false }
                # Non-recursive rd fails on ReadOnly empty directories (matching cmd's rd behavior).
                try {
                    $da = [IO.File]::GetAttributes($lp)
                    if (([int]$da -band $script:ReparseFlag) -ne 0) { return $false }
                    [IO.Directory]::Delete($lp, $false)
                } catch {
                    return $false
                }
                return (-not [IO.Directory]::Exists($lp))
            }
            return $false
        }

        if ($Kind -ieq 'file') {
            if (-not [IO.File]::Exists($lp) -or [IO.Directory]::Exists($lp)) { return $false }
            return (Remove-FileNoReadOnly $lp)
        } elseif ($Kind -ieq 'dir') {
            $ownClean = (Remove-LongPrefix $Candidate) -replace '\\+$', ''
            if (-not [IO.Directory]::Exists($lp)) { return $false }
            if ($ownClean.Length -ge $script:ClassicRdFallbackMinLen) {
                return (Remove-DirWithCmdRd $ownClean $lp)
            }
            return (Remove-DirRecursiveSafe $lp)
        }
        return $false
    } catch {
        return $false
    }
}

# ---- Entry point ----
try {
    try { [Console]::OutputEncoding = $script:Utf8NoBom } catch { }

    $group = [string]$env:CLEANUP_PS_GROUP
    $manifest = [string]$env:CLEANUP_MANIFEST
    $cleanupDir = [string]$env:CLEANUP_DIR
    $script:FreedFile = [string]$env:CLEANUP_FREED_FILE
    $script:ResultFile = [string]$env:CLEANUP_RESULT_FILE
    $script:ResultActive = ($env:CLEANUP_RESULT_ACTIVE -eq '1' -and -not [string]::IsNullOrEmpty($script:ResultFile))

    if (@('2', '3', '4', '5', '6', '7') -notcontains $group) { exit 2 }
    if ($group -eq '7' -and $env:CLEANUP_TRASH_PROJ_CONFIRMED -ne '1') { exit 2 }
    if ([string]::IsNullOrEmpty($manifest) -or [string]::IsNullOrEmpty($cleanupDir) -or [string]::IsNullOrEmpty($script:FreedFile)) { exit 2 }
    if (-not [IO.Directory]::Exists($cleanupDir)) { exit 2 }

    $script:CountsFile = Join-Path $cleanupDir 'clean_counts.txt'
    try {
        [void](Write-CountsFile -ThrowOnError)
    } catch {
        exit 3
    }

    if ($group -eq '3') {
        $script:AiDeletedMainsFile = Join-Path $cleanupDir 'ai_deleted_mains.txt'
        try {
            [IO.File]::WriteAllText($script:AiDeletedMainsFile, '', $script:Utf8NoBom)
        } catch {
            exit 3
        }
    }

    if (-not [IO.File]::Exists($manifest)) {
        exit 0
    }

    $items = New-Object System.Collections.Generic.List[object]
    try {
        foreach ($ln in [IO.File]::ReadAllLines($manifest, [Text.Encoding]::UTF8)) {
            if ([string]::IsNullOrEmpty($ln)) { continue }
            $f = $ln -split '\t', 4
            if ($f.Count -lt 4) { continue }
            if ($f[2] -ne $group) { continue }
            $items.Add([pscustomobject]@{
                Size = $f[0]
                Kind = $f[1]
                Path = $f[3]
            })
        }
    } catch {
        exit 3
    }

    if ($group -eq '5') {
        try {
            $script:PackageRoots = @(Get-PackageRoots)
        } catch {
            exit 3
        }
    }

    if ($group -eq '6' -or $group -eq '7') {
        try {
            $script:TrashSids = Get-TrashAllowedSids
        } catch {
            exit 3
        }
    }

    $total = $items.Count
    for ($i = 0; $i -lt $total; $i++) {
        $script:StartedItems = $true
        $item = $items[$i]
        $sz = $item.Size
        $kd = $item.Kind
        $cand = $item.Path

        try {
            Write-ProgressLine ($i + 1) $total

            if ($group -eq '3') {
                $agent = Get-AiAgentFromPath $cand
                if ([string]::IsNullOrEmpty($agent) -or (Test-AiAgentRunning $agent)) {
                    $script:SkipCount++
                    [void](Write-CountsFile)
                    Write-ResultLine '  [BỎ QUA - ĐANG CHẠY] ' $cand
                    continue
                }

                if (Test-ClassicOwnPathTooLong $cand) {
                    $script:SkipCount++
                    [void](Write-CountsFile)
                    Write-ResultLine '  [BỎ QUA] ' $cand
                    continue
                }

                $scStatus = Test-Group3Sidecar $cand
                if ($scStatus -eq 'skip') {
                    $script:SkipCount++
                    [void](Write-CountsFile)
                    Write-ResultLine '  [BỎ QUA] ' $cand
                    continue
                }
                if ($scStatus -ne 'allow') {
                    if (-not (Test-Group3Allowed $cand)) {
                        $script:SkipCount++
                        [void](Write-CountsFile)
                        Write-ResultLine '  [BỎ QUA] ' $cand
                        continue
                    }
                }

                if (-not (Remove-SafeItem $group $kd $cand)) {
                    $script:ErrCount++
                    [void](Write-CountsFile)
                    Write-ResultLine '  [LỖI] ' $cand
                    continue
                }

                if ($kd -ieq 'file') {
                    [void]$script:AiDeletedMains.Add($cand)
                    try {
                        [IO.File]::AppendAllText($script:AiDeletedMainsFile, $cand + $script:CrLf, $script:Utf8NoBom)
                    } catch { }
                }
                try {
                    [IO.File]::AppendAllText($script:FreedFile, $sz + $script:CrLf, $script:Utf8NoBom)
                } catch { }
                $script:DelCount++
                [void](Write-CountsFile)
                Write-ResultLine '  [ĐÃ XÓA] ' $cand
                continue
            }

            if (Test-ClassicOwnPathTooLong $cand) {
                $script:SkipCount++
                [void](Write-CountsFile)
                Write-ResultLine '  [BỎ QUA] ' $cand
                continue
            }

            $allowed = $false
            switch ($group) {
                '2' { $allowed = Test-Group2Allowed $cand }
                '4' { $allowed = Test-Group4Allowed $cand }
                '5' { $allowed = Test-Group5Allowed $cand }
                '6' { $allowed = Test-Group6Or7Allowed $cand $false }
                '7' { $allowed = Test-Group6Or7Allowed $cand $true }
            }
            if (-not $allowed) {
                $script:SkipCount++
                [void](Write-CountsFile)
                Write-ResultLine '  [BỎ QUA] ' $cand
                continue
            }

            if (-not (Remove-SafeItem $group $kd $cand)) {
                $script:ErrCount++
                [void](Write-CountsFile)
                Write-ResultLine '  [LỖI] ' $cand
                continue
            }

            try {
                [IO.File]::AppendAllText($script:FreedFile, $sz + $script:CrLf, $script:Utf8NoBom)
            } catch { }
            $script:DelCount++
            [void](Write-CountsFile)
            Write-ResultLine '  [ĐÃ XÓA] ' $cand
            if ($group -eq '6' -or $group -eq '7') {
                Remove-TrashCompanionI $cand
            }
        } catch {
            $script:ErrCount++
            [void](Write-CountsFile)
            try { Write-ResultLine '  [LỖI] ' $cand } catch { }
        }
    }

    Clear-ProgressLine
    if (Write-CountsFile) {
        $script:CountsWriteFailed = $false
    }
    if ($script:CountsWriteFailed) {
        [Console]::Error.WriteLine("CLEANUP_COUNTS=$($script:DelCount)|$($script:SkipCount)|$($script:ErrCount)|$($script:ResultFileFailed)")
        exit 4
    }
    exit 0
} catch {
    Clear-ProgressLine
    if ($script:StartedItems) {
        if (-not [string]::IsNullOrEmpty($script:CountsFile)) {
            [void](Write-CountsFile)
        }
        [Console]::Error.WriteLine("CLEANUP_COUNTS=$($script:DelCount)|$($script:SkipCount)|$($script:ErrCount)|$($script:ResultFileFailed)")
        exit 4
    }
    exit 3
}
