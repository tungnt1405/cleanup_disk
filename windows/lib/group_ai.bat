@echo off
rem group_ai.bat - nhóm 3: cache/log/tmp ứng dụng AI và session AI cũ (Windows)

if not defined CLEANUP_COMMON set "CLEANUP_COMMON=%~dp0common.bat"
set "_A=%~1"
if "%_A:~0,1%"==":" set "_A=%_A:~1%"
if /i "%_A%"=="scan" goto :scan
if /i "%_A%"=="clean" goto :clean
if /i "%_A%"=="is_allowed" goto :is_allowed
if /i "%_A%"=="cache_roots" goto :cache_roots
echo Cách dùng: call "%~f0" scan hoặc clean hoặc is_allowed hoặc cache_roots
exit /b 2

:scan
if not defined CLEANUP_MANIFEST goto :scan_noinit
if not defined CLEANUP_DIR goto :scan_noinit
where powershell >nul 2>nul
if errorlevel 1 goto :scan_nops
set "_out=%CLEANUP_DIR%\scan_g3.txt"
if exist "%_out%" del /f /q "%_out%"
powershell -NoProfile -NonInteractive -Command "$now=Get-Date; function IsProj($p){ if(-not (Test-Path -LiteralPath $p -PathType Container)){return $false}; foreach($m in @('.git','.svn','.hg','package.json','pyproject.toml','Cargo.toml','go.mod','pom.xml','build.gradle','build.gradle.kts','composer.json')){ if(Test-Path -LiteralPath (Join-Path $p $m)){return $true} }; return $false }; function NoRep($x){ $full=[IO.Path]::GetFullPath($x); $cur=[IO.Path]::GetPathRoot($full); if($cur -ieq $full){return $true}; $rel=$full.Substring($cur.Length); while($rel.StartsWith([char]92)){$rel=$rel.Substring(1)}; $c=$cur; foreach($seg in ($rel -split '\\')){ if($seg -eq ''){continue}; $c=Join-Path $c $seg; $it=Get-Item -Force -LiteralPath $c -ErrorAction SilentlyContinue; if($null -eq $it){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false} }; return $true }; function Good($it){ if($null -eq $it){return $false}; if(-not (NoRep $it.FullName)){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false}; if($it.FullName -match '[\x00-\x1F\x7F]'){return $false}; if($it.PSIsContainer -and (IsProj $it.FullName)){return $false}; return $true }; function EmitFile($f,$old){ if(-not (Good $f)){return}; if($f.PSIsContainer){return}; $low=$f.Name.ToLowerInvariant(); if($low -like '*.db' -or $low -like '*.sqlite' -or $low -like '*.sqlite3'){return}; if($old -gt 0 -and $f.LastWriteTime -ge $now.AddDays(-$old)){return}; Write-Output ('file'+[char]9+$f.FullName) }; function ScanRoot($app,$root){ if([string]::IsNullOrEmpty($root)){return}; $ri=Get-Item -Force -LiteralPath $root -ErrorAction SilentlyContinue; if(-not (Good $ri)){return}; if(-not $ri.PSIsContainer){return}; $croot=$ri.FullName.TrimEnd([char]92); $dirs=@('cache','caches','log','logs','tmp','temp','debug','code cache','gpucache','cacheddata','cachedextensionvsixs','dawnwebgpucache','dawngraphitecache'); foreach($c in (Get-ChildItem -Force -LiteralPath $croot -ErrorAction SilentlyContinue)){ if(-not (Good $c)){continue}; $low=$c.Name.ToLowerInvariant(); if($c.PSIsContainer){ if($app -eq 'codex' -and ($low -eq 'tmp' -or $low -eq 'temp')){continue}; if($dirs -contains $low){ Write-Output ('dir'+[char]9+$c.FullName) } } else { if($low -like '*.log' -or $low -like '*.log.*'){ Write-Output ('file'+[char]9+$c.FullName) } } }; if($app -eq 'claude'){ $proj=Join-Path $croot 'projects'; $pi=Get-Item -Force -LiteralPath $proj -ErrorAction SilentlyContinue; if((Good $pi) -and $pi.PSIsContainer){ foreach($pd in (Get-ChildItem -Force -Directory -LiteralPath $proj -ErrorAction SilentlyContinue)){ if(-not (Good $pd)){continue}; foreach($f in (Get-ChildItem -Force -LiteralPath $pd.FullName -ErrorAction SilentlyContinue)){ if($f.PSIsContainer){continue}; if($f.Name.ToLowerInvariant() -like '*.jsonl'){ EmitFile $f 30 } } } }; $todos=Join-Path $croot 'todos'; $ti=Get-Item -Force -LiteralPath $todos -ErrorAction SilentlyContinue; if((Good $ti) -and $ti.PSIsContainer){ foreach($f in (Get-ChildItem -Force -LiteralPath $todos -ErrorAction SilentlyContinue)){ if($f.PSIsContainer){continue}; if($f.Name.ToLowerInvariant() -like '*.json'){ EmitFile $f 30 } } } } else { foreach($d in (Get-ChildItem -Force -Directory -LiteralPath $croot -ErrorAction SilentlyContinue)){ if(-not (Good $d)){continue}; $lowd=$d.Name.ToLowerInvariant(); if(@('sessions','session-state','history','chats','conversations') -contains $lowd){ foreach($f in (Get-ChildItem -Force -LiteralPath $d.FullName -ErrorAction SilentlyContinue)){ if($f.PSIsContainer){continue}; EmitFile $f 30 } } } } }; function HomesScan($h){ if([string]::IsNullOrEmpty($h)){return}; $L=Join-Path $h 'AppData\Local'; $R=Join-Path $h 'AppData\Roaming'; foreach($a in @('claude','antigravity','antigravity-ide','antigravity ide','copilot','opencode','hermes','codex')){ ScanRoot $a (Join-Path $h ('.'+$a)); ScanRoot $a (Join-Path $L $a); ScanRoot $a (Join-Path $R $a) } }; HomesScan $env:USERPROFILE; if($env:CLEANUP_ELEVATED -eq '1'){ $uroot=Join-Path ([IO.Path]::GetPathRoot($env:USERPROFILE)) 'Users'; $users=Get-Item -Force -LiteralPath $uroot -ErrorAction SilentlyContinue; if((Good $users) -and $users.PSIsContainer){ $me=$env:USERPROFILE.TrimEnd([char]92); foreach($u in (Get-ChildItem -Force -Directory -LiteralPath $uroot -ErrorAction SilentlyContinue)){ if(-not (Good $u)){continue}; if($u.Name -match '^(?i)(Public|Default|Default User|All Users|Shared)$'){continue}; if(($u.Attributes -band ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) -ne 0){continue}; if($u.FullName -ieq $me){continue}; HomesScan $u.FullName } } }" > "%_out%" 2>nul
if errorlevel 1 goto :scan_nops
if not exist "%_out%" exit /b 0
for /f "usebackq tokens=1,* delims=	" %%A in ("%_out%") do (
  set "CLEANUP_ADD_GROUP=3"
  set "CLEANUP_ADD_KIND=%%A"
  set "CLEANUP_ADD_PATH=%%B"
  call "%CLEANUP_COMMON%" :manifest_add_env
)
exit /b 0
:scan_noinit
echo [LỖI] Chưa khởi tạo common.bat.
exit /b 1
:scan_nops
echo [CẢNH BÁO] Không tìm thấy PowerShell - bỏ qua quét ứng dụng AI.
exit /b 0

:clean
if not defined CLEANUP_COMMON set "CLEANUP_COMMON=%~dp0common.bat"
call "%CLEANUP_COMMON%" :clean_group 3 "%~f0"
exit /b %errorlevel%

:is_allowed
if not defined CLEANUP_CANDIDATE exit /b 1
if not defined CLEANUP_DIR exit /b 1
where powershell >nul 2>nul
if errorlevel 1 goto :allow_nops
set "_out=%CLEANUP_DIR%\allow_g3.txt"
if exist "%_out%" del /f /q "%_out%"
powershell -NoProfile -NonInteractive -Command "$p=$env:CLEANUP_CANDIDATE; if([string]::IsNullOrEmpty($p)){exit 1}; if($p -match '[\x00-\x1F\x7F]'){exit 1}; if($p -match '(^|[\\/])\.\.([\\/]|$)'){exit 1}; $p=$p -replace '\\+$',''; if(-not [IO.Path]::IsPathRooted($p)){exit 1}; $it=Get-Item -Force -LiteralPath $p -ErrorAction SilentlyContinue; if($null -eq $it){exit 1}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){exit 1}; $isDir=$it.PSIsContainer; function IsProj($x){ if(-not (Test-Path -LiteralPath $x -PathType Container)){return $false}; foreach($m in @('.git','.svn','.hg','package.json','pyproject.toml','Cargo.toml','go.mod','pom.xml','build.gradle','build.gradle.kts','composer.json')){ if(Test-Path -LiteralPath (Join-Path $x $m)){return $true} }; return $false }; if($isDir -and (IsProj $p)){exit 1}; $parent=[IO.Path]::GetDirectoryName($p); $name=[IO.Path]::GetFileName($p); $low=$name.ToLowerInvariant(); $dirs=@('cache','caches','log','logs','tmp','temp','debug','code cache','gpucache','cacheddata','cachedextensionvsixs','dawnwebgpucache','dawngraphitecache'); function Emit($r){ Write-Output $r; exit 0 }; function CheckRoot($app,$root){ if([string]::IsNullOrEmpty($root)){return}; $ri=Get-Item -Force -LiteralPath $root -ErrorAction SilentlyContinue; if($null -eq $ri){return}; if(($ri.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return}; if(-not $ri.PSIsContainer){return}; if(IsProj $ri.FullName){return}; $c=$ri.FullName.TrimEnd([char]92); if($parent -ieq $c){ if($isDir){ if($app -eq 'codex' -and ($low -eq 'tmp' -or $low -eq 'temp')){return}; if($dirs -contains $low){ Emit $c } } else { if($low -like '*.log' -or $low -like '*.log.*'){ Emit $c } } }; if($app -eq 'claude'){ if(-not $isDir){ $td=Join-Path $c 'todos'; if($parent -ieq $td -and $low -like '*.json'){ if((-not (IsProj $td)) -and ($it.LastWriteTime -lt (Get-Date).AddDays(-30))){ Emit $c } }; $pr=Join-Path $c 'projects'; $gp=[IO.Path]::GetDirectoryName($parent); if($gp -ieq $pr -and $low -like '*.jsonl'){ if((-not (IsProj $pr)) -and ($it.LastWriteTime -lt (Get-Date).AddDays(-30)) -and (Test-Path -LiteralPath $parent -PathType Container) -and (-not (IsProj $parent))){ Emit $c } } } } else { if(-not $isDir){ if((@('sessions','session-state','history','chats','conversations') -contains ([IO.Path]::GetFileName($parent).ToLowerInvariant())) -and ([IO.Path]::GetDirectoryName($parent) -ieq $c)){ if($low -notlike '*.db' -and $low -notlike '*.sqlite' -and $low -notlike '*.sqlite3'){ if(($it.LastWriteTime -lt (Get-Date).AddDays(-30)) -and (-not (IsProj $parent))){ Emit $c } } } } } }; function CheckHome($h){ if([string]::IsNullOrEmpty($h)){return}; $L=Join-Path $h 'AppData\Local'; $R=Join-Path $h 'AppData\Roaming'; foreach($a in @('claude','antigravity','antigravity-ide','antigravity ide','copilot','opencode','hermes','codex')){ CheckRoot $a (Join-Path $h ('.'+$a)); CheckRoot $a (Join-Path $L $a); CheckRoot $a (Join-Path $R $a) } }; CheckHome $env:USERPROFILE; if($env:CLEANUP_ELEVATED -eq '1'){ $uroot=Join-Path ([IO.Path]::GetPathRoot($env:USERPROFILE)) 'Users'; $users=Get-Item -Force -LiteralPath $uroot -ErrorAction SilentlyContinue; if($null -ne $users){ $me=$env:USERPROFILE.TrimEnd([char]92); foreach($u in (Get-ChildItem -Force -Directory -LiteralPath $uroot -ErrorAction SilentlyContinue)){ if(($u.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; if(($u.Attributes -band ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) -ne 0){continue}; if($u.Name -match '^(?i)(Public|Default|Default User|All Users|Shared)$'){continue}; if($u.FullName -ieq $me){continue}; CheckHome $u.FullName } } }; exit 1" > "%_out%" 2>nul
if errorlevel 1 exit /b 1
set "_root="
if exist "%_out%" for /f "usebackq delims=" %%A in ("%_out%") do set "_root=%%A"
if not defined _root exit /b 1
set "CLEANUP_PS_ROOT=%_root%"
set "CLEANUP_PS_PATH=%CLEANUP_CANDIDATE%"
call "%CLEANUP_COMMON%" :path_safe_env
exit /b %errorlevel%
:allow_nops
echo [CẢNH BÁO] Không tìm thấy PowerShell - từ chối kiểm tra allowlist.
exit /b 1

:cache_roots
if not defined CLEANUP_ROOTS_FILE goto :roots_noinit
if not defined CLEANUP_DIR goto :roots_noinit
where powershell >nul 2>nul
if errorlevel 1 goto :roots_nops
powershell -NoProfile -NonInteractive -Command "$rf=$env:CLEANUP_ROOTS_FILE; $enc=New-Object System.Text.UTF8Encoding($false); $existing=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); if(Test-Path -LiteralPath $rf){ foreach($ln in [IO.File]::ReadAllLines($rf,[Text.Encoding]::UTF8)){ if(-not [string]::IsNullOrEmpty($ln)){ [void]$existing.Add($ln.Trim()) } } }; function IsProj($p){ if(-not (Test-Path -LiteralPath $p -PathType Container)){return $false}; foreach($m in @('.git','.svn','.hg','package.json','pyproject.toml','Cargo.toml','go.mod','pom.xml','build.gradle','build.gradle.kts','composer.json')){ if(Test-Path -LiteralPath (Join-Path $p $m)){return $true} }; return $false }; function NoRep($x){ $full=[IO.Path]::GetFullPath($x); $cur=[IO.Path]::GetPathRoot($full); if($cur -ieq $full){return $true}; $rel=$full.Substring($cur.Length); while($rel.StartsWith([char]92)){$rel=$rel.Substring(1)}; $c=$cur; foreach($seg in ($rel -split '\\')){ if($seg -eq ''){continue}; $c=Join-Path $c $seg; $it=Get-Item -Force -LiteralPath $c -ErrorAction SilentlyContinue; if($null -eq $it){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false} }; return $true }; function Good($it){ if($null -eq $it){return $false}; if(-not (NoRep $it.FullName)){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false}; if($it.FullName -match '[\x00-\x1F\x7F]'){return $false}; if($it.PSIsContainer -and (IsProj $it.FullName)){return $false}; return $true }; $dirs=@('cache','caches','log','logs','tmp','temp','debug','code cache','gpucache','cacheddata','cachedextensionvsixs','dawnwebgpucache','dawngraphitecache'); function ScanRoot($app,$root){ if([string]::IsNullOrEmpty($root)){return}; $ri=Get-Item -Force -LiteralPath $root -ErrorAction SilentlyContinue; if(-not (Good $ri)){return}; if(-not $ri.PSIsContainer){return}; $croot=$ri.FullName.TrimEnd([char]92); foreach($c in (Get-ChildItem -Force -Directory -LiteralPath $croot -ErrorAction SilentlyContinue)){ if(-not (Good $c)){continue}; $low=$c.Name.ToLowerInvariant(); if($app -eq 'codex' -and ($low -eq 'tmp' -or $low -eq 'temp')){continue}; if($dirs -contains $low){ [void]$existing.Add($c.FullName) } } }; function HomesScan($h){ if([string]::IsNullOrEmpty($h)){return}; $L=Join-Path $h 'AppData\Local'; $R=Join-Path $h 'AppData\Roaming'; foreach($a in @('claude','antigravity','antigravity-ide','antigravity ide','copilot','opencode','hermes','codex')){ ScanRoot $a (Join-Path $h ('.'+$a)); ScanRoot $a (Join-Path $L $a); ScanRoot $a (Join-Path $R $a) } }; HomesScan $env:USERPROFILE; if($env:CLEANUP_ELEVATED -eq '1'){ $uroot=Join-Path ([IO.Path]::GetPathRoot($env:USERPROFILE)) 'Users'; $users=Get-Item -Force -LiteralPath $uroot -ErrorAction SilentlyContinue; if((Good $users) -and $users.PSIsContainer){ $me=$env:USERPROFILE.TrimEnd([char]92); foreach($u in (Get-ChildItem -Force -Directory -LiteralPath $uroot -ErrorAction SilentlyContinue)){ if(-not (Good $u)){continue}; if($u.Name -match '^(?i)(Public|Default|Default User|All Users|Shared)$'){continue}; if(($u.Attributes -band ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) -ne 0){continue}; if($u.FullName -ieq $me){continue}; HomesScan $u.FullName } } }; $crlf=[string]([char]13)+[string]([char]10); $out=New-Object System.Collections.ArrayList; foreach($x in $existing){ [void]$out.Add($x) }; $content=''; if($out.Count -gt 0){ $content=($out -join $crlf)+$crlf }; [IO.File]::WriteAllText($rf,$content,$enc)" >nul 2>nul
if errorlevel 1 goto :roots_nops
exit /b 0
:roots_noinit
echo [LỖI] Chưa khởi tạo common.bat.
exit /b 1
:roots_nops
echo [CẢNH BÁO] Không tìm thấy PowerShell - bỏ qua lấy root ứng dụng AI.
exit /b 0
