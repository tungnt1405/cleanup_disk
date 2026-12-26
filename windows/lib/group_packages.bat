@echo off
rem group_packages.bat - nhóm 5: package cache (Windows)

if not defined CLEANUP_COMMON set "CLEANUP_COMMON=%~dp0common.bat"
set "_A=%~1"
if "%_A:~0,1%"==":" set "_A=%_A:~1%"
if /i "%_A%"=="scan" goto :scan
if /i "%_A%"=="clean" goto :clean
if /i "%_A%"=="is_allowed" goto :is_allowed
if /i "%_A%"=="cache_roots" goto :cache_roots
echo Cách dùng: call "%~f0" scan hoặc clean hoặc is_allowed hoặc cache_roots
exit /b 2

:_build_roots
if not defined CLEANUP_DIR exit /b 1
set "CLEANUP_PKG_ROOTS=%CLEANUP_DIR%\pkg_roots.txt"
where powershell >nul 2>nul
if errorlevel 1 goto :roots_nops
powershell -NoProfile -NonInteractive -Command "$out=$env:CLEANUP_PKG_ROOTS; $enc=New-Object System.Text.UTF8Encoding($false); $seen=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); $lines=New-Object System.Collections.ArrayList; function NoRep($x){ $full=[IO.Path]::GetFullPath($x); $cur=[IO.Path]::GetPathRoot($full); if($cur -ieq $full){return $true}; $rel=$full.Substring($cur.Length); while($rel.StartsWith([char]92)){$rel=$rel.Substring(1)}; $c=$cur; foreach($seg in ($rel -split '\\')){ if($seg -eq ''){continue}; $c=Join-Path $c $seg; $it=Get-Item -Force -LiteralPath $c -ErrorAction SilentlyContinue; if($null -eq $it){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false} }; return $true }; function IsProj($p){ if(-not (Test-Path -LiteralPath $p -PathType Container)){return $false}; foreach($m in @('.git','.svn','.hg','package.json','pyproject.toml','Cargo.toml','go.mod','pom.xml','build.gradle','build.gradle.kts','composer.json')){ if(Test-Path -LiteralPath (Join-Path $p $m)){return $true} }; return $false }; function AddRoot($r){ if([string]::IsNullOrEmpty($r)){return}; if($r -notmatch '^[A-Za-z]:\\'){return}; $it=Get-Item -Force -LiteralPath $r -ErrorAction SilentlyContinue; if($null -eq $it){return}; if(-not $it.PSIsContainer){return}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return}; if($it.FullName -match '[\x00-\x1F\x7F]'){return}; if(-not (NoRep $it.FullName)){return}; if(IsProj $it.FullName){return}; $full=$it.FullName.TrimEnd([char]92); if($full -ieq [IO.Path]::GetPathRoot($full)){return}; if($seen.Add($full)){ [void]$lines.Add($full) } }; $go=Get-Command go -ErrorAction SilentlyContinue; function PRoots($h,$isCur){ if([string]::IsNullOrEmpty($h)){return}; $L=Join-Path $h 'AppData\Local'; $R=Join-Path $h 'AppData\Roaming'; AddRoot (Join-Path $L 'npm-cache\_cacache'); AddRoot (Join-Path $R 'npm-cache'); AddRoot (Join-Path $L 'pnpm\store'); AddRoot (Join-Path $L 'pnpm-cache'); AddRoot (Join-Path $L 'Microsoft\TypeScript'); AddRoot (Join-Path $L 'node-gyp\Cache'); AddRoot (Join-Path $L 'Yarn\Cache'); AddRoot (Join-Path $h '.bun\install\cache'); AddRoot (Join-Path $L 'pip\Cache'); AddRoot (Join-Path $L 'uv\cache'); AddRoot (Join-Path $L 'pypoetry\Cache'); if($isCur -and ($null -ne $go)){ $gc=[string](& go env GOCACHE 2>$null); $gc=$gc.Trim(); $gm=[string](& go env GOMODCACHE 2>$null); $gm=$gm.Trim(); if($gc -match '^[A-Za-z]:\\'){ AddRoot $gc } else { AddRoot (Join-Path $L 'go-build') }; if($gm -match '^[A-Za-z]:\\'){ AddRoot (Join-Path $gm 'cache') } else { AddRoot (Join-Path $h 'go\pkg\mod\cache') } } else { AddRoot (Join-Path $L 'go-build'); AddRoot (Join-Path $h 'go\pkg\mod\cache') }; AddRoot (Join-Path $h '.cargo\registry\cache'); AddRoot (Join-Path $h '.cargo\registry\src'); AddRoot (Join-Path $h '.cargo\git\db'); AddRoot (Join-Path $h '.cargo\git\checkouts'); AddRoot (Join-Path $h '.gradle\caches'); AddRoot (Join-Path $h '.gradle\daemon'); AddRoot (Join-Path $L 'Composer\cache'); AddRoot (Join-Path $L 'NuGet\v3-cache') }; PRoots $env:USERPROFILE 1; if($env:CLEANUP_ELEVATED -eq '1'){ $uroot=Join-Path ([IO.Path]::GetPathRoot($env:USERPROFILE)) 'Users'; $users=Get-Item -Force -LiteralPath $uroot -ErrorAction SilentlyContinue; if($null -ne $users){ $me=$env:USERPROFILE.TrimEnd([char]92); foreach($u in (Get-ChildItem -Force -Directory -LiteralPath $uroot -ErrorAction SilentlyContinue)){ if(($u.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; if(($u.Attributes -band ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) -ne 0){continue}; if($u.Name -match '^(?i)(Public|Default|Default User|All Users|Shared)$'){continue}; if($u.FullName -ieq $me){continue}; PRoots $u.FullName 0 } } }; $crlf=[string]([char]13)+[string]([char]10); $content=''; if($lines.Count -gt 0){ $content=($lines -join $crlf)+$crlf }; [IO.File]::WriteAllText($out,$content,$enc)" >nul 2>nul
if errorlevel 1 goto :roots_nops
exit /b 0

:scan
if not defined CLEANUP_MANIFEST goto :scan_noinit
call :_build_roots
if errorlevel 1 goto :scan_nops
set "_out=%CLEANUP_DIR%\scan_g5.txt"
if exist "%_out%" del /f /q "%_out%"
powershell -NoProfile -NonInteractive -Command "$rf=$env:CLEANUP_PKG_ROOTS; if(-not (Test-Path -LiteralPath $rf)){exit 0}; function NoRep($x){ $full=[IO.Path]::GetFullPath($x); $cur=[IO.Path]::GetPathRoot($full); if($cur -ieq $full){return $true}; $rel=$full.Substring($cur.Length); while($rel.StartsWith([char]92)){$rel=$rel.Substring(1)}; $c=$cur; foreach($seg in ($rel -split '\\')){ if($seg -eq ''){continue}; $c=Join-Path $c $seg; $it=Get-Item -Force -LiteralPath $c -ErrorAction SilentlyContinue; if($null -eq $it){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false} }; return $true }; function IsProj($p){ if(-not (Test-Path -LiteralPath $p -PathType Container)){return $false}; foreach($m in @('.git','.svn','.hg','package.json','pyproject.toml','Cargo.toml','go.mod','pom.xml','build.gradle','build.gradle.kts','composer.json')){ if(Test-Path -LiteralPath (Join-Path $p $m)){return $true} }; return $false }; function BadName($n){ if($n -ieq 'lock' -or $n -like '*.lock' -or $n -like '*.lck' -or $n -ieq '_locks'){return $true}; return $false }; foreach($root in [IO.File]::ReadAllLines($rf,[Text.Encoding]::UTF8)){ if([string]::IsNullOrEmpty($root)){continue}; $ri=Get-Item -Force -LiteralPath $root -ErrorAction SilentlyContinue; if($null -eq $ri){continue}; if(-not $ri.PSIsContainer){continue}; if(($ri.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; if(-not (NoRep $ri.FullName)){continue}; foreach($c in (Get-ChildItem -Force -LiteralPath $root -ErrorAction SilentlyContinue)){ if(($c.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; if($c.FullName -match '[\x00-\x1F\x7F]'){continue}; if(BadName $c.Name){continue}; if($c.PSIsContainer){ if(IsProj $c.FullName){continue}; $k='dir' } else { $k='file' }; Write-Output ($k+[char]9+$c.FullName) } }" > "%_out%" 2>nul
if errorlevel 1 goto :scan_nops
if not exist "%_out%" exit /b 0
for /f "usebackq tokens=1,* delims=	" %%A in ("%_out%") do (
  set "CLEANUP_ADD_GROUP=5"
  set "CLEANUP_ADD_KIND=%%A"
  set "CLEANUP_ADD_PATH=%%B"
  call "%CLEANUP_COMMON%" :manifest_add_env
)
exit /b 0
:scan_noinit
echo [LỖI] Chưa khởi tạo common.bat.
exit /b 1
:scan_nops
echo [CẢNH BÁO] Không tìm thấy PowerShell - bỏ qua quét package cache.
exit /b 0

:clean
if not defined CLEANUP_COMMON set "CLEANUP_COMMON=%~dp0common.bat"
call "%CLEANUP_COMMON%" :clean_group 5 "%~f0"
exit /b %errorlevel%

:is_allowed
if not defined CLEANUP_CANDIDATE exit /b 1
if not defined CLEANUP_DIR exit /b 1
call :_build_roots
if errorlevel 1 goto :allow_nops
set "_out=%CLEANUP_DIR%\allow_g5.txt"
if exist "%_out%" del /f /q "%_out%"
powershell -NoProfile -NonInteractive -Command "$p=$env:CLEANUP_CANDIDATE; if([string]::IsNullOrEmpty($p)){exit 1}; if($p -match '[\x00-\x1F\x7F]'){exit 1}; if($p -match '(^|[\\/])\.\.([\\/]|$)'){exit 1}; $p=$p -replace '\\+$',''; if(-not [IO.Path]::IsPathRooted($p)){exit 1}; $it=Get-Item -Force -LiteralPath $p -ErrorAction SilentlyContinue; if($null -eq $it){exit 1}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){exit 1}; function IsProj($x){ if(-not (Test-Path -LiteralPath $x -PathType Container)){return $false}; foreach($m in @('.git','.svn','.hg','package.json','pyproject.toml','Cargo.toml','go.mod','pom.xml','build.gradle','build.gradle.kts','composer.json')){ if(Test-Path -LiteralPath (Join-Path $x $m)){return $true} }; return $false }; if($it.PSIsContainer -and (IsProj $p)){exit 1}; $parent=[IO.Path]::GetDirectoryName($p); $name=[IO.Path]::GetFileName($p); if($name -ieq 'lock' -or $name -like '*.lock' -or $name -like '*.lck' -or $name -ieq '_locks'){exit 1}; $rf=$env:CLEANUP_PKG_ROOTS; if(-not (Test-Path -LiteralPath $rf)){exit 1}; foreach($root in [IO.File]::ReadAllLines($rf,[Text.Encoding]::UTF8)){ if([string]::IsNullOrEmpty($root)){continue}; $ri=Get-Item -Force -LiteralPath $root -ErrorAction SilentlyContinue; if($null -eq $ri){continue}; if(-not $ri.PSIsContainer){continue}; if(($ri.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; if($parent -ieq $ri.FullName.TrimEnd([char]92)){ Write-Output $ri.FullName.TrimEnd([char]92); exit 0 } }; exit 1" > "%_out%" 2>nul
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
if not defined CLEANUP_ROOTS_FILE exit /b 1
call :_build_roots
if errorlevel 1 goto :cache_nops
where powershell >nul 2>nul
if errorlevel 1 goto :cache_nops
powershell -NoProfile -NonInteractive -Command "$rf=$env:CLEANUP_PKG_ROOTS; $of=$env:CLEANUP_ROOTS_FILE; $enc=New-Object System.Text.UTF8Encoding($false); $seen=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); $out=New-Object System.Collections.ArrayList; if(Test-Path -LiteralPath $of){ foreach($ln in [IO.File]::ReadAllLines($of,[Text.Encoding]::UTF8)){ if(-not [string]::IsNullOrEmpty($ln)){ $t=$ln.Trim(); if($seen.Add($t)){ [void]$out.Add($t) } } } }; if(Test-Path -LiteralPath $rf){ foreach($ln in [IO.File]::ReadAllLines($rf,[Text.Encoding]::UTF8)){ if(-not [string]::IsNullOrEmpty($ln)){ $t=$ln.Trim(); if($seen.Add($t)){ [void]$out.Add($t) } } } }; $crlf=[string]([char]13)+[string]([char]10); $content=''; if($out.Count -gt 0){ $content=($out -join $crlf)+$crlf }; [IO.File]::WriteAllText($of,$content,$enc)" >nul 2>nul
if errorlevel 1 goto :cache_nops
exit /b 0
:roots_nops
echo [CẢNH BÁO] Không tìm thấy PowerShell - bỏ qua lấy root package cache.
exit /b 1
:cache_nops
echo [CẢNH BÁO] Không tìm thấy PowerShell - bỏ qua lấy root package cache.
exit /b 0
