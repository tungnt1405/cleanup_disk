@echo off
rem group_zero.bat - nhóm 4: file 0KB và thư mục rỗng cũ hơn 24 giờ (Windows)

if not defined CLEANUP_COMMON set "CLEANUP_COMMON=%~dp0common.bat"
set "_A=%~1"
if "%_A:~0,1%"==":" set "_A=%_A:~1%"
if /i "%_A%"=="scan" goto :scan
if /i "%_A%"=="clean" goto :clean
if /i "%_A%"=="is_allowed" goto :is_allowed
echo Cách dùng: call "%~f0" scan hoặc clean hoặc is_allowed
exit /b 2

:scan
if not defined CLEANUP_MANIFEST goto :scan_noinit
if not defined CLEANUP_ROOTS_FILE goto :scan_noinit
if not defined CLEANUP_DIR goto :scan_noinit
type nul > "%CLEANUP_ROOTS_FILE%" 2>nul
if not exist "%~dp0group_system.bat" goto :scan_noinit
if not exist "%~dp0group_ai.bat" goto :scan_noinit
if not exist "%~dp0group_packages.bat" goto :scan_noinit
call "%~dp0group_system.bat" cache_roots
call "%~dp0group_ai.bat" cache_roots
call "%~dp0group_packages.bat" cache_roots
where powershell >nul 2>nul
if errorlevel 1 goto :scan_nops
set "_out=%CLEANUP_DIR%\scan_g4.txt"
if exist "%_out%" del /f /q "%_out%"
powershell -NoProfile -NonInteractive -Command "$now=Get-Date; $rf=$env:CLEANUP_ROOTS_FILE; if(-not (Test-Path -LiteralPath $rf)){exit 0}; function IsProj($p){ if(-not (Test-Path -LiteralPath $p -PathType Container)){return $false}; foreach($m in @('.git','.svn','.hg','package.json','pyproject.toml','Cargo.toml','go.mod','pom.xml','build.gradle','build.gradle.kts','composer.json')){ if(Test-Path -LiteralPath (Join-Path $p $m)){return $true} }; return $false }; function BadName($n){ if($n -ieq 'lock' -or $n -like '*.lock' -or $n -like '*.lck' -or $n -ieq '_locks'){return $true}; return $false }; $seen=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); $files=New-Object System.Collections.ArrayList; $dirs=New-Object System.Collections.ArrayList; foreach($root in [IO.File]::ReadAllLines($rf,[Text.Encoding]::UTF8)){ if([string]::IsNullOrEmpty($root)){continue}; $root=$root.Trim(); if(-not ($root -match '^[A-Za-z]:\\')){continue}; $ri=Get-Item -Force -LiteralPath $root -ErrorAction SilentlyContinue; if($null -eq $ri){continue}; if(-not $ri.PSIsContainer){continue}; if(($ri.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; $full=$ri.FullName.TrimEnd([char]92); if($full -ieq [IO.Path]::GetPathRoot($full)){continue}; if(-not $seen.Add($full)){continue}; if(IsProj $full){continue}; foreach($c in (Get-ChildItem -Force -LiteralPath $full -ErrorAction SilentlyContinue)){ if(($c.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; if($c.FullName -match '[\x00-\x1F\x7F]'){continue}; if(($c.Attributes -band ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) -ne 0){continue}; if($c.Name -like '.*'){continue}; if(BadName $c.Name){continue}; if($c.PSIsContainer){ if(IsProj $c.FullName){continue}; if($c.LastWriteTime -lt $now.AddHours(-24)){ try { $kids=@(Get-ChildItem -Force -LiteralPath $c.FullName -ErrorAction Stop); if($kids.Count -eq 0){ [void]$dirs.Add($c.FullName) } } catch { } } } else { if($c.Length -eq 0 -and $c.LastWriteTime -lt $now.AddHours(-24)){ [void]$files.Add($c.FullName) } } } }; foreach($f in $files){ Write-Output ('file'+[char]9+$f) }; foreach($d in $dirs){ Write-Output ('dir'+[char]9+$d) }" > "%_out%" 2>nul
if errorlevel 1 goto :scan_nops
if not exist "%_out%" exit /b 0
for /f "usebackq tokens=1,* delims=	" %%A in ("%_out%") do (
  set "CLEANUP_ADD_GROUP=4"
  set "CLEANUP_ADD_KIND=%%A"
  set "CLEANUP_ADD_PATH=%%B"
  call "%CLEANUP_COMMON%" :manifest_add_env
)
exit /b 0
:scan_noinit
echo [LỖI] Chưa khởi tạo common.bat.
exit /b 1
:scan_nops
echo [CẢNH BÁO] Không tìm thấy PowerShell - bỏ qua quét file và thư mục thừa 0 KB.
exit /b 0

:clean
if not defined CLEANUP_COMMON set "CLEANUP_COMMON=%~dp0common.bat"
call "%CLEANUP_COMMON%" :clean_group 4 "%~f0"
exit /b %errorlevel%

:is_allowed
if not defined CLEANUP_CANDIDATE exit /b 1
if not defined CLEANUP_ROOTS_FILE exit /b 1
if not defined CLEANUP_DIR exit /b 1
if not exist "%CLEANUP_ROOTS_FILE%" exit /b 1
where powershell >nul 2>nul
if errorlevel 1 goto :allow_nops
set "_out=%CLEANUP_DIR%\allow_g4.txt"
if exist "%_out%" del /f /q "%_out%"
powershell -NoProfile -NonInteractive -Command "$p=$env:CLEANUP_CANDIDATE; if([string]::IsNullOrEmpty($p)){exit 1}; if($p -match '[\x00-\x1F\x7F]'){exit 1}; if($p -match '(^|[\\/])\.\.([\\/]|$)'){exit 1}; $p=$p -replace '\\+$',''; if(-not [IO.Path]::IsPathRooted($p)){exit 1}; $it=Get-Item -Force -LiteralPath $p -ErrorAction SilentlyContinue; if($null -eq $it){exit 1}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){exit 1}; $now=Get-Date; if($it.PSIsContainer){ try { $kids=@(Get-ChildItem -Force -LiteralPath $p -ErrorAction Stop); if($kids.Count -ne 0){exit 1} } catch { exit 1 }; if($it.LastWriteTime -ge $now.AddHours(-24)){exit 1} } else { if($it.Length -ne 0){exit 1}; if($it.LastWriteTime -ge $now.AddHours(-24)){exit 1} }; function IsProj($x){ if(-not (Test-Path -LiteralPath $x -PathType Container)){return $false}; foreach($m in @('.git','.svn','.hg','package.json','pyproject.toml','Cargo.toml','go.mod','pom.xml','build.gradle','build.gradle.kts','composer.json')){ if(Test-Path -LiteralPath (Join-Path $x $m)){return $true} }; return $false }; if($it.PSIsContainer -and (IsProj $p)){exit 1}; if(($it.Attributes -band ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) -ne 0){exit 1}; $name=[IO.Path]::GetFileName($p); if($name -like '.*'){exit 1}; if($name -ieq 'lock' -or $name -like '*.lock' -or $name -like '*.lck' -or $name -ieq '_locks'){exit 1}; $parent=[IO.Path]::GetDirectoryName($p); $rf=$env:CLEANUP_ROOTS_FILE; if(-not (Test-Path -LiteralPath $rf)){exit 1}; foreach($root in [IO.File]::ReadAllLines($rf,[Text.Encoding]::UTF8)){ if([string]::IsNullOrEmpty($root)){continue}; $root=$root.Trim(); if(-not ($root -match '^[A-Za-z]:\\')){continue}; $ri=Get-Item -Force -LiteralPath $root -ErrorAction SilentlyContinue; if($null -eq $ri){continue}; if(-not $ri.PSIsContainer){continue}; if(($ri.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; $full=$ri.FullName.TrimEnd([char]92); if($full -ieq [IO.Path]::GetPathRoot($full)){continue}; if($parent -ieq $full){ Write-Output $full; exit 0 } }; exit 1" > "%_out%" 2>nul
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
