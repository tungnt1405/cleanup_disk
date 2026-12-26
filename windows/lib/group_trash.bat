@echo off
rem group_trash.bat - nhóm 6: thùng rác (Windows)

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
if not defined CLEANUP_DIR goto :scan_noinit
where powershell >nul 2>nul
if errorlevel 1 goto :scan_nops
set "_out=%CLEANUP_DIR%\scan_g6.txt"
if exist "%_out%" del /f /q "%_out%"
powershell -NoProfile -NonInteractive -Command "$now=Get-Date; function IsProj($p){ if(-not (Test-Path -LiteralPath $p -PathType Container)){return $false}; foreach($m in @('.git','.svn','.hg','package.json','pyproject.toml','Cargo.toml','go.mod','pom.xml','build.gradle','build.gradle.kts','composer.json')){ if(Test-Path -LiteralPath (Join-Path $p $m)){return $true} }; return $false }; function NoRep($x){ $full=[IO.Path]::GetFullPath($x); $cur=[IO.Path]::GetPathRoot($full); if($cur -ieq $full){return $true}; $rel=$full.Substring($cur.Length); while($rel.StartsWith([char]92)){$rel=$rel.Substring(1)}; $c=$cur; foreach($seg in ($rel -split '\\')){ if($seg -eq ''){continue}; $c=Join-Path $c $seg; $it=Get-Item -Force -LiteralPath $c -ErrorAction SilentlyContinue; if($null -eq $it){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false} }; return $true }; function Good($it){ if($null -eq $it){return $false}; if(-not (NoRep $it.FullName)){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false}; if($it.FullName -match '[\x00-\x1F\x7F]'){return $false}; if($it.PSIsContainer -and (IsProj $it.FullName)){return $false}; return $true }; $sids=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); $cur=[System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value; if($cur -and ($cur -match '^S-\d+(-\d+)+$')){ [void]$sids.Add($cur) }; if($env:CLEANUP_ELEVATED -eq '1'){ $up=Join-Path ([IO.Path]::GetPathRoot($env:USERPROFILE)) 'Users'; $pat=$up+'\*'; try { foreach($pf in (Get-CimInstance Win32_UserProfile -ErrorAction SilentlyContinue)){ if($pf.LocalPath -like $pat){ $s=$pf.SID; if($s -and ($s -match '^S-\d+(-\d+)+$')){ [void]$sids.Add($s) } } } } catch { } }; foreach($sid in $sids){ $root=$env:SystemDrive+'\$Recycle.Bin\'+$sid; $ri=Get-Item -Force -LiteralPath $root -ErrorAction SilentlyContinue; if($null -eq $ri){continue}; if(-not $ri.PSIsContainer){continue}; if(($ri.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; foreach($c in (Get-ChildItem -Force -LiteralPath $root -ErrorAction SilentlyContinue)){ if(-not (Good $c)){continue}; if($c.Name -ieq 'desktop.ini'){continue}; $k='file'; if($c.PSIsContainer){$k='dir'}; Write-Output ($k+[char]9+$c.FullName) } }" > "%_out%" 2>nul
if errorlevel 1 goto :scan_nops
if not exist "%_out%" exit /b 0
for /f "usebackq tokens=1,* delims=	" %%A in ("%_out%") do (
  set "CLEANUP_ADD_GROUP=6"
  set "CLEANUP_ADD_KIND=%%A"
  set "CLEANUP_ADD_PATH=%%B"
  call "%CLEANUP_COMMON%" :manifest_add_env
)
exit /b 0
:scan_noinit
echo [LỖI] Chưa khởi tạo common.bat.
exit /b 1
:scan_nops
echo [CẢNH BÁO] Không tìm thấy PowerShell - bỏ qua quét thùng rác.
exit /b 0

:clean
if not defined CLEANUP_COMMON set "CLEANUP_COMMON=%~dp0common.bat"
call "%CLEANUP_COMMON%" :clean_group 6 "%~f0"
exit /b %errorlevel%

:is_allowed
if not defined CLEANUP_CANDIDATE exit /b 1
if not defined CLEANUP_DIR exit /b 1
where powershell >nul 2>nul
if errorlevel 1 goto :allow_nops
set "_out=%CLEANUP_DIR%\allow_g6.txt"
if exist "%_out%" del /f /q "%_out%"
powershell -NoProfile -NonInteractive -Command "$p=$env:CLEANUP_CANDIDATE; if([string]::IsNullOrEmpty($p)){exit 1}; if($p -match '[\x00-\x1F\x7F]'){exit 1}; if($p -match '(^|[\\/])\.\.([\\/]|$)'){exit 1}; $p=$p -replace '\\+$',''; if(-not [IO.Path]::IsPathRooted($p)){exit 1}; $it=Get-Item -Force -LiteralPath $p -ErrorAction SilentlyContinue; if($null -eq $it){exit 1}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){exit 1}; function IsProj($x){ if(-not (Test-Path -LiteralPath $x -PathType Container)){return $false}; foreach($m in @('.git','.svn','.hg','package.json','pyproject.toml','Cargo.toml','go.mod','pom.xml','build.gradle','build.gradle.kts','composer.json')){ if(Test-Path -LiteralPath (Join-Path $x $m)){return $true} }; return $false }; if($it.PSIsContainer -and (IsProj $p)){exit 1}; $name=[IO.Path]::GetFileName($p); if($name -ieq 'desktop.ini'){exit 1}; $sids=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); $cur=[System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value; if($cur -and ($cur -match '^S-\d+(-\d+)+$')){ [void]$sids.Add($cur) }; if($env:CLEANUP_ELEVATED -eq '1'){ $up=Join-Path ([IO.Path]::GetPathRoot($env:USERPROFILE)) 'Users'; $pat=$up+'\*'; try { foreach($pf in (Get-CimInstance Win32_UserProfile -ErrorAction SilentlyContinue)){ if($pf.LocalPath -like $pat){ $s=$pf.SID; if($s -and ($s -match '^S-\d+(-\d+)+$')){ [void]$sids.Add($s) } } } } catch { } }; $parent=[IO.Path]::GetDirectoryName($p); foreach($sid in $sids){ $root=$env:SystemDrive+'\$Recycle.Bin\'+$sid; $ri=Get-Item -Force -LiteralPath $root -ErrorAction SilentlyContinue; if($null -eq $ri){continue}; if(-not $ri.PSIsContainer){continue}; if(($ri.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; $full=$ri.FullName.TrimEnd([char]92); if($parent -ieq $full){ Write-Output $full; exit 0 } }; exit 1" > "%_out%" 2>nul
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
