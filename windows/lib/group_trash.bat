@echo off
rem group_trash.bat - nhóm 6/7: thùng rác và thư mục dự án trong thùng rác (Windows)

if not defined CLEANUP_COMMON set "CLEANUP_COMMON=%~dp0common.bat"
set "_A=%~1"
if "%_A:~0,1%"==":" set "_A=%_A:~1%"
if /i "%_A%"=="scan" goto :scan
if /i "%_A%"=="clean" goto :clean
if /i "%_A%"=="is_allowed" goto :is_allowed
if /i "%_A%"=="is_allowed_project" goto :is_allowed_project
if /i "%_A%"=="projects_notice" goto :projects_notice
if /i "%_A%"=="projects_menu" goto :projects_menu
echo Cách dùng: call "%~f0" scan hoặc clean hoặc is_allowed hoặc projects_notice hoặc projects_menu
exit /b 2

:scan
if not defined CLEANUP_MANIFEST goto :scan_noinit
if not defined CLEANUP_DIR goto :scan_noinit
set "CLEANUP_TRASH_UNREADABLE=0"
where powershell >nul 2>nul
if errorlevel 1 goto :scan_nops
set "_out=%CLEANUP_DIR%\scan_g6.txt"
set "_unr=%CLEANUP_DIR%\trash_unreadable.flag"
if exist "%_out%" del /f /q "%_out%" >nul 2>nul
if exist "%_unr%" del /f /q "%_unr%" >nul 2>nul
powershell -NoProfile -NonInteractive -Command "$unrFlag=$env:CLEANUP_DIR+'\trash_unreadable.flag'; function IsProj($p){ if(-not (Test-Path -LiteralPath $p -PathType Container)){return $false}; foreach($m in @('.git','.svn','.hg','package.json','pyproject.toml','Cargo.toml','go.mod','pom.xml','build.gradle','build.gradle.kts','composer.json')){ if(Test-Path -LiteralPath (Join-Path $p $m)){return $true} }; return $false }; function NoRep($x){ $full=[IO.Path]::GetFullPath($x); $cur=[IO.Path]::GetPathRoot($full); if($cur -ieq $full){return $true}; $rel=$full.Substring($cur.Length); while($rel.StartsWith([char]92)){$rel=$rel.Substring(1)}; $c=$cur; foreach($seg in ($rel -split '\\')){ if($seg -eq ''){continue}; $c=Join-Path $c $seg; $it=Get-Item -Force -LiteralPath $c -ErrorAction SilentlyContinue; if($null -eq $it){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false} }; return $true }; function Good($it){ if($null -eq $it){return $false}; if(-not (NoRep $it.FullName)){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false}; if($it.FullName -match '[\x00-\x1F\x7F]'){return $false}; return $true }; $sids=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); $cur=[System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value; if($cur -and ($cur -match '^S-\d+(-\d+)+$')){ [void]$sids.Add($cur) }; if($env:CLEANUP_ELEVATED -eq '1'){ $up=Join-Path ([IO.Path]::GetPathRoot($env:USERPROFILE)) 'Users'; $pat=$up+'\*'; try { foreach($pf in (Get-CimInstance Win32_UserProfile -ErrorAction SilentlyContinue)){ if($pf.LocalPath -like $pat){ $s=$pf.SID; if($s -and ($s -match '^S-\d+(-\d+)+$')){ [void]$sids.Add($s) } } } } catch { } }; $drives=@(); try { $drives=@([IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady -and ($_.DriveType -eq [IO.DriveType]::Fixed -or $_.DriveType -eq [IO.DriveType]::Removable) }) } catch { }; $unr=$false; foreach($drv in $drives){ $dr=$drv.RootDirectory.FullName.TrimEnd([char]92); foreach($sid in $sids){ $root=$dr+'\$Recycle.Bin\'+$sid; if(-not (Test-Path -LiteralPath $root)){continue}; $ri=Get-Item -Force -LiteralPath $root -ErrorAction SilentlyContinue; if($null -eq $ri){ $unr=$true; continue }; if(-not $ri.PSIsContainer){continue}; if(($ri.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; try { $kids=@(Get-ChildItem -Force -LiteralPath $root -ErrorAction Stop) } catch { $unr=$true; continue }; $rMap=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); foreach($c in $kids){ if($c.Name.Length -ge 2 -and $c.Name.StartsWith('$R',[StringComparison]::OrdinalIgnoreCase)){ [void]$rMap.Add($c.Name.Substring(2)) } }; foreach($c in $kids){ if(-not (Good $c)){continue}; if($c.Name -ieq 'desktop.ini'){continue}; if($c.Name.Length -ge 2 -and $c.Name.StartsWith('$I',[StringComparison]::OrdinalIgnoreCase)){ $rest=$c.Name.Substring(2); if($rMap.Contains($rest)){ continue } }; $grp='6'; $k='file'; if($c.PSIsContainer){ $k='dir'; if(IsProj $c.FullName){ $grp='7' } }; Write-Output ($grp+[char]9+$k+[char]9+$c.FullName) } } }; if($unr){ [IO.File]::WriteAllText($unrFlag,'1') }" > "%_out%"
if errorlevel 1 goto :scan_nops
if exist "%_unr%" set "CLEANUP_TRASH_UNREADABLE=1"
if not exist "%_out%" exit /b 0
call "%CLEANUP_COMMON%" :manifest_add_list * "%_out%"
exit /b 0
:scan_noinit
echo [LỖI] Chưa khởi tạo common.bat.
exit /b 1
:scan_nops
echo [CẢNH BÁO] Không tìm thấy PowerShell - bỏ qua quét thùng rác.
exit /b 0

:clean
if not defined CLEANUP_COMMON set "CLEANUP_COMMON=%~dp0common.bat"
if not defined CLEANUP_MANIFEST exit /b 1
if not defined CLEANUP_FREED_FILE exit /b 1
if not exist "%CLEANUP_MANIFEST%" exit /b 0
set "CLEANUP_PS_GROUP=6"
set "CLEANUP_TRASH_PROJ_CONFIRMED="
call "%CLEANUP_COMMON%" :run_clean_engine
if not "%CLEANUP_ENGINE_FALLBACK%"=="1" exit /b 0
call "%CLEANUP_COMMON%" :progress_init 6
for /f "usebackq tokens=1,2,3,* delims=	" %%A in ("%CLEANUP_MANIFEST%") do (
  if "%%C"=="6" (
    call "%CLEANUP_COMMON%" :progress_tick
    set "CLEANUP_CANDIDATE=%%D"
    set "CLEANUP_TRASH_SIZE=%%A"
    set "CLEANUP_DELETE_KIND=%%B"
    call :_clean_one_trash_item
  )
)
call "%CLEANUP_COMMON%" :progress_clear
exit /b 0

:_clean_one_trash_item
if "%CLEANUP_PS_GROUP%"=="7" (
  call :is_allowed_project
) else (
  call :is_allowed
)
if errorlevel 1 (
  set /a "CLEANUP_SKIP_COUNT+=1" >nul
  set "CLEANUP_MSG_PREFIX=  [BỎ QUA] "
  set "CLEANUP_MSG_PATH=%CLEANUP_CANDIDATE%"
  call :_print_msg
  exit /b 0
)
call "%CLEANUP_COMMON%" :delete_record
if errorlevel 1 (
  set /a "CLEANUP_ERR_COUNT+=1" >nul
  set "CLEANUP_MSG_PREFIX=  [LỖI] "
  set "CLEANUP_MSG_PATH=%CLEANUP_CANDIDATE%"
  call :_print_msg
  exit /b 0
)
>>"%CLEANUP_FREED_FILE%" echo(%CLEANUP_TRASH_SIZE%
set /a "CLEANUP_DEL_COUNT+=1" >nul
set "CLEANUP_MSG_PREFIX=  [ĐÃ XÓA] "
set "CLEANUP_MSG_PATH=%CLEANUP_CANDIDATE%"
call :_print_msg
call :_delete_companion_i
exit /b 0

:_delete_companion_i
if not defined CLEANUP_CANDIDATE exit /b 0
if not defined CLEANUP_DIR exit /b 0
where powershell >nul 2>nul
if errorlevel 1 exit /b 0
set "_cout=%CLEANUP_DIR%\trash_comp.txt"
if exist "%_cout%" del /f /q "%_cout%" >nul 2>nul
powershell -NoProfile -NonInteractive -Command "$p=$env:CLEANUP_CANDIDATE; if([string]::IsNullOrEmpty($p)){exit 1}; $name=[IO.Path]::GetFileName($p); if($name.Length -lt 2 -or (-not $name.StartsWith('$R',[StringComparison]::OrdinalIgnoreCase))){exit 1}; $dir=[IO.Path]::GetDirectoryName($p); $comp=Join-Path $dir ('$I'+$name.Substring(2)); $ci=Get-Item -Force -LiteralPath $comp -ErrorAction SilentlyContinue; if($null -eq $ci){exit 1}; if($ci.PSIsContainer){exit 1}; if(($ci.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){exit 1}; Write-Output ($dir+[char]9+$comp)" > "%_cout%" 2>nul
if errorlevel 1 exit /b 0
set "_croot="
set "_cpath="
if exist "%_cout%" for /f "usebackq tokens=1,* delims=	" %%X in ("%_cout%") do (
  set "_croot=%%X"
  set "_cpath=%%Y"
)
if not defined _cpath exit /b 0
set "CLEANUP_PS_ROOT=%_croot%"
set "CLEANUP_PS_PATH=%_cpath%"
call "%CLEANUP_COMMON%" :path_safe_env
if errorlevel 1 exit /b 0
set "CLEANUP_CANDIDATE=%_cpath%"
set "CLEANUP_DELETE_KIND=file"
call "%CLEANUP_COMMON%" :delete_record
exit /b 0

:_print_msg
set "CLEANUP_PS_PREFIX=%CLEANUP_MSG_PREFIX%"
set "CLEANUP_PS_PATH=%CLEANUP_MSG_PATH%"
where powershell >nul 2>nul
if errorlevel 1 (
  echo %CLEANUP_MSG_PREFIX%
  exit /b 0
)
if "%CLEANUP_RESULT_ACTIVE%"=="1" if defined CLEANUP_RESULT_FILE (
  set "CLEANUP_PS_FPATH=%CLEANUP_RESULT_FILE%"
  powershell -NoProfile -NonInteractive -Command "$enc=New-Object System.Text.UTF8Encoding($false); $crlf=[string]([char]13)+[string]([char]10); $ln=$env:CLEANUP_PS_PREFIX + ($env:CLEANUP_PS_PATH -replace '[\x00-\x1F\x7F]','?'); [IO.File]::AppendAllText($env:CLEANUP_PS_FPATH,$ln+$crlf,$enc); exit 0" >nul 2>nul
  if not errorlevel 1 exit /b 0
  set "CLEANUP_RESULT_ACTIVE=0"
  set "CLEANUP_RESULT_INCOMPLETE=1"
  if not "%CLEANUP_RESULT_WARNED%"=="1" (
    set "CLEANUP_RESULT_WARNED=1"
    echo Cảnh báo: không ghi được file kết quả xóa "%CLEANUP_RESULT_FILE%"; các dòng còn lại sẽ in trực tiếp trên màn hình. 1>&2
  )
)
powershell -NoProfile -NonInteractive -Command "Write-Output ($env:CLEANUP_PS_PREFIX + ($env:CLEANUP_PS_PATH -replace '[\x00-\x1F\x7F]','?'))" 2>nul
exit /b 0

:is_allowed
set "CLEANUP_TRASH_ALLOW_PROJ=0"
goto :_is_allowed_core

:is_allowed_project
set "CLEANUP_TRASH_ALLOW_PROJ=1"
goto :_is_allowed_core

:_is_allowed_core
if not defined CLEANUP_CANDIDATE exit /b 1
if not defined CLEANUP_DIR exit /b 1
where powershell >nul 2>nul
if errorlevel 1 goto :allow_nops
set "_out=%CLEANUP_DIR%\allow_g6.txt"
if exist "%_out%" del /f /q "%_out%" >nul 2>nul
powershell -NoProfile -NonInteractive -Command "$p=$env:CLEANUP_CANDIDATE; $allowProj=($env:CLEANUP_TRASH_ALLOW_PROJ -eq '1'); if([string]::IsNullOrEmpty($p)){exit 1}; if($p -match '[\x00-\x1F\x7F]'){exit 1}; if($p -match '(^|[\\/])\.\.([\\/]|$)'){exit 1}; $p=$p -replace '\\+$',''; if(-not [IO.Path]::IsPathRooted($p)){exit 1}; $it=Get-Item -Force -LiteralPath $p -ErrorAction SilentlyContinue; if($null -eq $it){exit 1}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){exit 1}; function IsProj($x){ if(-not (Test-Path -LiteralPath $x -PathType Container)){return $false}; foreach($m in @('.git','.svn','.hg','package.json','pyproject.toml','Cargo.toml','go.mod','pom.xml','build.gradle','build.gradle.kts','composer.json')){ if(Test-Path -LiteralPath (Join-Path $x $m)){return $true} }; return $false }; $isProjDir=($it.PSIsContainer -and (IsProj $p)); if($isProjDir -and (-not $allowProj)){exit 1}; if($allowProj -and (-not $isProjDir)){exit 1}; $name=[IO.Path]::GetFileName($p); if($name -ieq 'desktop.ini'){exit 1}; $sids=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); $cur=[System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value; if($cur -and ($cur -match '^S-\d+(-\d+)+$')){ [void]$sids.Add($cur) }; if($env:CLEANUP_ELEVATED -eq '1'){ $up=Join-Path ([IO.Path]::GetPathRoot($env:USERPROFILE)) 'Users'; $pat=$up+'\*'; try { foreach($pf in (Get-CimInstance Win32_UserProfile -ErrorAction SilentlyContinue)){ if($pf.LocalPath -like $pat){ $s=$pf.SID; if($s -and ($s -match '^S-\d+(-\d+)+$')){ [void]$sids.Add($s) } } } } catch { } }; $drives=@(); try { $drives=@([IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady -and ($_.DriveType -eq [IO.DriveType]::Fixed -or $_.DriveType -eq [IO.DriveType]::Removable) }) } catch { }; $parent=[IO.Path]::GetDirectoryName($p); foreach($drv in $drives){ $dr=$drv.RootDirectory.FullName.TrimEnd([char]92); foreach($sid in $sids){ $root=$dr+'\$Recycle.Bin\'+$sid; $ri=Get-Item -Force -LiteralPath $root -ErrorAction SilentlyContinue; if($null -eq $ri){continue}; if(-not $ri.PSIsContainer){continue}; if(($ri.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; $full=$ri.FullName.TrimEnd([char]92); if($parent -ieq $full){ Write-Output $full; exit 0 } } }; exit 1" > "%_out%" 2>nul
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

:projects_notice
call "%CLEANUP_COMMON%" :manifest_group_count 7
set "_pcnt=%CLEANUP_COUNT%"
if not defined _pcnt exit /b 0
if "%_pcnt%"=="0" exit /b 0
call "%CLEANUP_COMMON%" :manifest_group_total 7
set "_psz=%CLEANUP_RESULT%"
call "%CLEANUP_COMMON%" :format_bytes "%_psz%"
set "_pszf=%CLEANUP_RESULT%"
echo   Có %_pcnt% thư mục dự án trong thùng rác (%_pszf%). Muốn xóa, hãy vào mục 8.
exit /b 0

:projects_menu
call "%CLEANUP_COMMON%" :manifest_group_count 7
set "_pcnt=%CLEANUP_COUNT%"
if not defined _pcnt exit /b 0
if "%_pcnt%"=="0" exit /b 0
call "%CLEANUP_COMMON%" :manifest_group_total 7
set "_psz=%CLEANUP_RESULT%"
call "%CLEANUP_COMMON%" :format_bytes "%_psz%"
set "_pszf=%CLEANUP_RESULT%"
echo.
call :projects_notice
call "%CLEANUP_COMMON%" :manifest_print_group 7
if not "%CLEANUP_REPORT_ACTIVE%"=="1" goto :pm_after_report
set "CLEANUP_TP_BODY=%CLEANUP_DIR%\trash_projects_body.tmp"
if exist "%CLEANUP_TP_BODY%" del /f /q "%CLEANUP_TP_BODY%" >nul 2>nul
powershell -NoProfile -NonInteractive -Command "$man=$env:CLEANUP_MANIFEST; $enc=New-Object System.Text.UTF8Encoding($false); $crlf=[string]([char]13)+[string]([char]10); $sb=New-Object System.Text.StringBuilder; if(Test-Path -LiteralPath $man){ foreach($ln in [IO.File]::ReadAllLines($man,[Text.Encoding]::UTF8)){ if([string]::IsNullOrEmpty($ln)){continue}; $f=$ln -split '\t',4; if($f.Count -lt 4){continue}; if($f[2] -ne '7'){continue}; [long]$sz=0; [void][long]::TryParse($f[0],[ref]$sz); $b=[double]$sz; $u=@('B','KB','MB','GB','TB'); $i=0; while($b -ge 1024 -and $i -lt 4){$b=$b/1024; $i++}; $s=$b.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture); $p=$f[3] -replace '[\x00-\x1F\x7F]','?'; [void]$sb.Append('  '+$s+' '+$u[$i]+'  '+$p+$crlf) } }; [IO.File]::WriteAllText($env:CLEANUP_TP_BODY,$sb.ToString(),$enc); exit 0" >nul 2>nul
set "CLEANUP_PS_TITLE=THƯ MỤC DỰ ÁN TRONG THÙNG RÁC"
set "CLEANUP_PS_COUNT=%_pcnt%"
set "CLEANUP_PS_TOTAL=%_pszf%"
set "CLEANUP_PS_BODY_FILE=%CLEANUP_TP_BODY%"
call "%~dp0report.bat" :write_file "du-an-trong-thung-rac.txt"
if not errorlevel 1 echo   Chi tiết: du-an-trong-thung-rac.txt
:pm_after_report
echo CẢNH BÁO: đây là thư mục dự án (mã nguồn), xóa là mất vĩnh viễn.
set "CLEANUP_TRASH_CONFIRM="
set /p "CLEANUP_TRASH_CONFIRM=Gõ XOA để xóa các thư mục dự án này: "
if not defined CLEANUP_TRASH_CONFIRM (
  echo Đã hủy xóa thư mục dự án.
  exit /b 0
)
powershell -NoProfile -NonInteractive -Command "if($env:CLEANUP_TRASH_CONFIRM -ceq 'XOA'){ exit 0 }else{ exit 1 }" >nul 2>nul
if errorlevel 1 (
  echo Đã hủy xóa thư mục dự án.
  exit /b 0
)
if defined CLEANUP_FREED_FILE type nul > "%CLEANUP_FREED_FILE%" 2>nul
set "CLEANUP_DEL_COUNT=0"
set "CLEANUP_SKIP_COUNT=0"
set "CLEANUP_ERR_COUNT=0"
call "%~dp0report.bat" :result_begin append
if "%CLEANUP_RESULT_ACTIVE%"=="1" (
  set "CLEANUP_MSG_LINE=Thư mục dự án trong thùng rác"
  call "%~dp0report.bat" :result_append
)
set "CLEANUP_PS_GROUP=7"
set "CLEANUP_TRASH_PROJ_CONFIRMED=1"
call "%CLEANUP_COMMON%" :run_clean_engine
set "CLEANUP_TRASH_PROJ_CONFIRMED="
if not "%CLEANUP_ENGINE_FALLBACK%"=="1" goto :pm_after_clean
call "%CLEANUP_COMMON%" :progress_init 7
for /f "usebackq tokens=1,2,3,* delims=	" %%A in ("%CLEANUP_MANIFEST%") do (
  if "%%C"=="7" (
    call "%CLEANUP_COMMON%" :progress_tick
    set "CLEANUP_CANDIDATE=%%D"
    set "CLEANUP_TRASH_SIZE=%%A"
    set "CLEANUP_DELETE_KIND=%%B"
    call :_clean_one_trash_item
  )
)
call "%CLEANUP_COMMON%" :progress_clear
:pm_after_clean
echo   Đã xóa %CLEANUP_DEL_COUNT%, bỏ qua %CLEANUP_SKIP_COUNT%, lỗi %CLEANUP_ERR_COUNT%
call "%CLEANUP_COMMON%" :sum_freed
set "_freed=%CLEANUP_RESULT%"
call "%CLEANUP_COMMON%" :format_bytes "%_freed%"
set "_freedf=%CLEANUP_RESULT%"
echo Đã giải phóng (dự án trong thùng rác): %_freedf%
call "%~dp0report.bat" :result_finish "%_freed%"
call "%~dp0disk_info.bat" :refresh
call "%CLEANUP_COMMON%" :format_bytes "%DISK_FREE_BYTES%"
set "_freef=%CLEANUP_RESULT%"
echo Ổ đĩa đang trống: %_freef%
exit /b 0
