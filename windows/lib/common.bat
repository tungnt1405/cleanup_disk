@echo off
rem common.bat - tiện ích dùng chung cho cleanup.bat (Windows)
rem Không thay đổi phạm vi biến vì các biến CLEANUP_* phải giữ nguyên sau khi call.

set "_CL=%~1"
set "CLEANUP_ENGINE=%~dp0clean_engine.ps1"
if /i "%_CL%"==":init" (shift & goto :init)
if /i "%_CL%"==":fix_console_font" (shift & goto :fix_console_font)
if /i "%_CL%"==":restore_console_mode" (shift & goto :restore_console_mode)
if /i "%_CL%"==":detect_elevated" (shift & goto :detect_elevated)
if /i "%_CL%"==":cleanup_session" (shift & goto :cleanup_session)
if /i "%_CL%"==":format_bytes" (shift & goto :format_bytes)
if /i "%_CL%"==":path_size_bytes" (shift & goto :path_size_bytes)
if /i "%_CL%"==":path_size_bytes_env" (shift & goto :path_size_bytes_env)
if /i "%_CL%"==":is_bad_path" (shift & goto :is_bad_path)
if /i "%_CL%"==":is_bad_path_env" (shift & goto :is_bad_path_env)
if /i "%_CL%"==":path_safe" (shift & goto :path_safe)
if /i "%_CL%"==":path_safe_env" (shift & goto :path_safe_env)
if /i "%_CL%"==":is_older_than" (shift & goto :is_older_than)
if /i "%_CL%"==":is_project_dir" (shift & goto :is_project_dir)
if /i "%_CL%"==":is_under_root" (shift & goto :is_under_root)
if /i "%_CL%"==":manifest_add" (shift & goto :manifest_add)
if /i "%_CL%"==":manifest_add_env" (shift & goto :manifest_add_env)
if /i "%_CL%"==":manifest_add_list" (shift & goto :manifest_add_list)
if /i "%_CL%"==":manifest_finalize" (shift & goto :manifest_finalize)
if /i "%_CL%"==":manifest_print_group" (shift & goto :manifest_print_group)
if /i "%_CL%"==":manifest_group_total" (shift & goto :manifest_group_total)
if /i "%_CL%"==":manifest_group_count" (shift & goto :manifest_group_count)
if /i "%_CL%"==":manifest_total" (shift & goto :manifest_total)
if /i "%_CL%"==":manifest_count" (shift & goto :manifest_count)
if /i "%_CL%"==":ask_confirm" (shift & goto :ask_confirm)
if /i "%_CL%"==":parse_selection" (shift & goto :parse_selection)
if /i "%_CL%"==":wait_enter" (shift & goto :wait_enter)
if /i "%_CL%"==":print_permission_help" (shift & goto :print_permission_help)
if /i "%_CL%"==":clean_group" (shift & goto :clean_group)
if /i "%_CL%"==":run_clean_engine" (shift & goto :run_clean_engine)
if /i "%_CL%"==":progress_init" (shift & goto :progress_init)
if /i "%_CL%"==":progress_tick" (shift & goto :progress_tick)
if /i "%_CL%"==":progress_clear" (shift & goto :progress_clear)
if /i "%_CL%"==":spin_start" (shift & goto :spin_start)
if /i "%_CL%"==":spin_stop" (shift & goto :spin_stop)
if /i "%_CL%"==":delete_record" (shift & goto :delete_record)
if /i "%_CL%"==":sum_freed" (shift & goto :sum_freed)
echo Cách dùng: call "%~f0" :label [args]
exit /b 2

:fix_console_font
set "CLEANUP_ORIG_CONSOLE_MODE="
where powershell >nul 2>nul
if errorlevel 1 exit /b 0
set "_fcf_tmp=%TEMP%\cleanup_fcf_%RANDOM%_%RANDOM%.tmp"
if not defined TEMP set "_fcf_tmp=%~dp0cleanup_fcf_%RANDOM%.tmp"
set "_fcf_warn=0"
powershell -NoProfile -NonInteractive -Command "try { $cs='using System;using System.Runtime.InteropServices;public static class Cff{[StructLayout(LayoutKind.Sequential)]public struct COORD{public short X;public short Y;}[StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)]public struct CFIEX{public uint cbSize;public uint nFont;public COORD dwFontSize;public int FontFamily;public int FontWeight;[MarshalAs(UnmanagedType.ByValTStr,SizeConst=32)]public string FaceName;}[DllImport(~kernel32.dll~,CharSet=CharSet.Unicode,SetLastError=true)]static extern IntPtr CreateFileW(string n,uint a,uint s,IntPtr sec,uint d,uint f,IntPtr t);[DllImport(~kernel32.dll~)]static extern bool CloseHandle(IntPtr h);[DllImport(~kernel32.dll~,SetLastError=true)]static extern bool GetCurrentConsoleFontEx(IntPtr h,bool max,ref CFIEX info);[DllImport(~kernel32.dll~,SetLastError=true)]static extern bool SetCurrentConsoleFontEx(IntPtr h,bool max,ref CFIEX info);[DllImport(~kernel32.dll~,SetLastError=true)]static extern bool GetConsoleMode(IntPtr h,out uint m);[DllImport(~kernel32.dll~,SetLastError=true)]static extern bool SetConsoleMode(IntPtr h,uint m);static readonly IntPtr INV=new IntPtr(-1);public static uint DisableQuickEdit(out bool ok){ok=false;IntPtr h=CreateFileW(~CONIN$~,0xC0000000u,3u,IntPtr.Zero,3u,0u,IntPtr.Zero);if(h==INV||h==IntPtr.Zero)return 0;try{uint m=0;if(!GetConsoleMode(h,out m))return 0;uint nm=(m|0x0080u)&0xFFFFFFBFu;if(!SetConsoleMode(h,nm))return 0;ok=true;return m;}finally{CloseHandle(h);}}public static int Fix(){IntPtr h=CreateFileW(~CONOUT$~,0xC0000000u,3u,IntPtr.Zero,3u,0u,IntPtr.Zero);if(h==INV||h==IntPtr.Zero)return 0;try{CFIEX cur=new CFIEX();cur.cbSize=(uint)Marshal.SizeOf(cur);if(!GetCurrentConsoleFontEx(h,false,ref cur))return 0;bool wasTT=(cur.FontFamily&4)!=0;if(wasTT&&!string.Equals(cur.FaceName,~Consolas~,StringComparison.OrdinalIgnoreCase))return 0;short hy=cur.dwFontSize.Y>16?cur.dwFontSize.Y:(short)16;string[] names=new string[]{~Cascadia Mono~,~Courier New~};for(int i=0;i<names.Length;i++){CFIEX nf=new CFIEX();nf.cbSize=(uint)Marshal.SizeOf(nf);nf.nFont=0;nf.dwFontSize.X=0;nf.dwFontSize.Y=hy;nf.FontFamily=54;nf.FontWeight=400;nf.FaceName=names[i];SetCurrentConsoleFontEx(h,false,ref nf);CFIEX chk=new CFIEX();chk.cbSize=(uint)Marshal.SizeOf(chk);if(GetCurrentConsoleFontEx(h,false,ref chk)&&(chk.FontFamily&4)!=0&&string.Equals(chk.FaceName,names[i],StringComparison.OrdinalIgnoreCase))return 0;}return wasTT?0:2;}finally{CloseHandle(h);}}}'.Replace('~',[string][char]34); Add-Type -TypeDefinition $cs -ErrorAction Stop; $ok=$false; $orig=[Cff]::DisableQuickEdit([ref]$ok); if($ok){ Write-Output ('MODE='+$orig.ToString([Globalization.CultureInfo]::InvariantCulture)) }; $rc=[Cff]::Fix(); if($rc -eq 2){ Write-Output 'WARN=2' } } catch {}; exit 0" > "%_fcf_tmp%" 2>nul
if exist "%_fcf_tmp%" (
  for /f "usebackq tokens=1,* delims==" %%A in ("%_fcf_tmp%") do (
    if /i "%%A"=="MODE" set "CLEANUP_ORIG_CONSOLE_MODE=%%B"
    if /i "%%A"=="WARN" set "_fcf_warn=%%B"
  )
  del /f /q "%_fcf_tmp%" >nul 2>nul
)
if "%_fcf_warn%"=="2" echo [!] Console font cannot display Vietnamese. Use Windows Terminal or Properties ^> Font ^> Cascadia Mono or Courier New.
exit /b 0

:restore_console_mode
if not defined CLEANUP_ORIG_CONSOLE_MODE exit /b 0
where powershell >nul 2>nul
if errorlevel 1 (
  set "CLEANUP_ORIG_CONSOLE_MODE="
  exit /b 0
)
powershell -NoProfile -NonInteractive -Command "try { [uint32]$m=0; if(-not [uint32]::TryParse($env:CLEANUP_ORIG_CONSOLE_MODE,[ref]$m)){exit 0}; $cs='using System;using System.Runtime.InteropServices;public static class Ccm{[DllImport(~kernel32.dll~,CharSet=CharSet.Unicode,SetLastError=true)]static extern IntPtr CreateFileW(string n,uint a,uint s,IntPtr sec,uint d,uint f,IntPtr t);[DllImport(~kernel32.dll~)]static extern bool CloseHandle(IntPtr h);[DllImport(~kernel32.dll~,SetLastError=true)]static extern bool SetConsoleMode(IntPtr h,uint m);static readonly IntPtr INV=new IntPtr(-1);public static void Set(uint m){IntPtr h=CreateFileW(~CONIN$~,0xC0000000u,3u,IntPtr.Zero,3u,0u,IntPtr.Zero);if(h==INV||h==IntPtr.Zero)return;try{SetConsoleMode(h,m);}finally{CloseHandle(h);}}}'.Replace('~',[string][char]34); Add-Type -TypeDefinition $cs -ErrorAction Stop; [Ccm]::Set($m) } catch {}; exit 0" >nul 2>nul
set "CLEANUP_ORIG_CONSOLE_MODE="
exit /b 0

:init
set "CLEANUP_ELEVATED=0"
if not defined TEMP if defined USERPROFILE set "TEMP=%USERPROFILE%\AppData\Local\Temp"
if not defined TEMP set "TEMP=%SystemDrive%\Temp"
set "_t=%TEMP%"
if "%_t:~-1%"=="\" set "_t=%_t:~0,-1%"
set "_cand=%_t%\cleanup_disk_%RANDOM%_%RANDOM%"
if exist "%_cand%\" set "_cand="
if not defined _cand set "_cand=%_t%\cleanup_disk_%RANDOM%_%RANDOM%"
if not defined _cand set "_cand=%_t%\cleanup_disk_%RANDOM%_%RANDOM%"
if exist "%_cand%\" goto :init_fail
mkdir "%_cand%" 2>nul
if not exist "%_cand%\" goto :init_fail
set "CLEANUP_DIR=%_cand%"
set "CLEANUP_MANIFEST=%CLEANUP_DIR%\manifest.tsv"
set "CLEANUP_PATHS=%CLEANUP_DIR%\paths.txt"
set "CLEANUP_ROOTS_FILE=%CLEANUP_DIR%\roots.txt"
set "CLEANUP_FREED_FILE=%CLEANUP_DIR%\freed.txt"
set "CLEANUP_TOTALS=%CLEANUP_DIR%\totals.tsv"
set "CLEANUP_MANIFEST_COUNT=0"
type nul > "%CLEANUP_MANIFEST%" 2>nul
type nul > "%CLEANUP_PATHS%" 2>nul
type nul > "%CLEANUP_ROOTS_FILE%" 2>nul
type nul > "%CLEANUP_FREED_FILE%" 2>nul
type nul > "%CLEANUP_TOTALS%" 2>nul
if not exist "%CLEANUP_MANIFEST%" goto :init_fail
if not exist "%CLEANUP_PATHS%" goto :init_fail
if not exist "%CLEANUP_ROOTS_FILE%" goto :init_fail
if not exist "%CLEANUP_FREED_FILE%" goto :init_fail
if not exist "%CLEANUP_TOTALS%" goto :init_fail
exit /b 0
:init_fail
echo [CẢNH BÁO] Không tạo được thư mục hoặc file tạm.
exit /b 1

:detect_elevated
set "CLEANUP_ELEVATED=0"
whoami /groups 2>nul | findstr /C:"S-1-16-12288" >nul
if not errorlevel 1 set "CLEANUP_ELEVATED=1"
exit /b 0

:cleanup_session
if not defined CLEANUP_DIR exit /b 0
if not defined TEMP exit /b 0
set "_t=%TEMP%"
if "%_t:~-1%"=="\" set "_t=%_t:~0,-1%"
set "_p="
for %%I in ("%CLEANUP_DIR%") do set "_p=%%~dpI"
if not defined _p exit /b 0
if not "%_p:~-1%"=="\" set "_p=%_p%\"
if /i not "%_p%"=="%_t%\" exit /b 0
if /i "%CLEANUP_DIR%"=="%_t%" exit /b 0
rd /s /q "%CLEANUP_DIR%" >nul 2>nul
if not exist "%CLEANUP_DIR%\" set "CLEANUP_DIR="
exit /b 0

:format_bytes
set "CLEANUP_RESULT="
if not "%~1"=="" goto :fb_have
set "CLEANUP_RESULT=0.00 B"
exit /b 0
:fb_have
where powershell >nul 2>nul
if errorlevel 1 goto :_no_ps
set "CLEANUP_PS_BYTES=%~1"
set "_out=%TEMP%\cleanup_ps_out.tmp"
if defined CLEANUP_DIR set "_out=%CLEANUP_DIR%\ps_out.tmp"
powershell -NoProfile -NonInteractive -Command "$b=[double]$env:CLEANUP_PS_BYTES; if($b -lt 0){$b=0}; $u=@('B','KB','MB','GB','TB'); $i=0; while($b -ge 1024 -and $i -lt 4){$b=$b/1024; $i++}; $s=$b.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture); Write-Output ($s + ' ' + $u[$i])" > "%_out%" 2>nul
if errorlevel 1 goto :_no_ps
set "CLEANUP_RESULT="
for /f "usebackq delims=" %%A in ("%_out%") do set "CLEANUP_RESULT=%%A"
if not defined CLEANUP_RESULT set "CLEANUP_RESULT=0.00 B"
exit /b 0

:path_size_bytes
set "CLEANUP_PS_PATH=%~1"
goto :path_size_bytes_do
:path_size_bytes_env
:path_size_bytes_do
set "CLEANUP_SIZE=0"
if not defined CLEANUP_PS_PATH exit /b 0
where powershell >nul 2>nul
if errorlevel 1 goto :_no_ps
set "_out=%TEMP%\cleanup_ps_out.tmp"
if defined CLEANUP_DIR set "_out=%CLEANUP_DIR%\ps_out.tmp"
powershell -NoProfile -NonInteractive -Command "$p=$env:CLEANUP_PS_PATH; if(-not (Test-Path -LiteralPath $p)){Write-Output 0; exit 0}; $it=Get-Item -Force -LiteralPath $p -ErrorAction SilentlyContinue; if($null -eq $it){Write-Output 0; exit 0}; if(-not $it.PSIsContainer){Write-Output $it.Length; exit 0}; [long]$sum=0; $stack=New-Object System.Collections.Stack; $stack.Push($p); while($stack.Count -gt 0){ $d=$stack.Pop(); $kids=Get-ChildItem -Force -LiteralPath $d -ErrorAction SilentlyContinue; foreach($c in $kids){ if(($c.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){ if($c.PSIsContainer){ $stack.Push($c.FullName) } else { $sum=$sum+$c.Length } } } }; Write-Output $sum.ToString([Globalization.CultureInfo]::InvariantCulture)" > "%_out%" 2>nul
if errorlevel 1 goto :_no_ps
for /f "usebackq delims=" %%A in ("%_out%") do set "CLEANUP_SIZE=%%A"
exit /b 0

:is_bad_path
set "CLEANUP_PS_PATH=%~1"
goto :is_bad_path_do
:is_bad_path_env
:is_bad_path_do
if not defined CLEANUP_PS_PATH exit /b 1
where powershell >nul 2>nul
if errorlevel 1 goto :_no_ps
powershell -NoProfile -NonInteractive -Command "if($env:CLEANUP_PS_PATH -match '[\x00-\x1F\x7F]'){exit 0}else{exit 1}" >nul 2>nul
exit /b %errorlevel%

:path_safe
set "CLEANUP_PS_ROOT=%~1"
set "CLEANUP_PS_PATH=%~2"
goto :path_safe_do
:path_safe_env
:path_safe_do
if not defined CLEANUP_PS_ROOT exit /b 1
if not defined CLEANUP_PS_PATH exit /b 1
where powershell >nul 2>nul
if errorlevel 1 goto :_no_ps
powershell -NoProfile -NonInteractive -Command "$r=$env:CLEANUP_PS_ROOT; $p=$env:CLEANUP_PS_PATH; if([string]::IsNullOrEmpty($r) -or [string]::IsNullOrEmpty($p)){exit 1}; if(-not [IO.Path]::IsPathRooted($p)){exit 1}; if($p -match '(^|[\\/])\.\.([\\/]|$)'){exit 1}; $r=$r -replace '\\+$',''; if($r.Length -lt 3){exit 1}; $rp=[IO.Path]::GetFullPath($r); $pp=[IO.Path]::GetFullPath($p); if(-not ($pp -ieq $rp -or $pp.StartsWith($rp+[char]92,[StringComparison]::OrdinalIgnoreCase))){exit 1}; function NoRep($x){ if([string]::IsNullOrEmpty($x)){return $false}; $full=[IO.Path]::GetFullPath($x); $cur=[IO.Path]::GetPathRoot($full); if($cur -ieq $full){return $true}; $rel=$full.Substring($cur.Length); while($rel.StartsWith([char]92)){$rel=$rel.Substring(1)}; $c=$cur; foreach($seg in ($rel -split '\\')){ if($seg -eq ''){continue}; $c=Join-Path $c $seg; $it=Get-Item -Force -LiteralPath $c -ErrorAction SilentlyContinue; if($null -eq $it){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false} }; return $true }; if(-not (NoRep $rp)){exit 1}; if(-not (NoRep $pp)){exit 1}; exit 0" >nul 2>nul
exit /b %errorlevel%

:is_older_than
set "CLEANUP_PS_PATH=%~1"
set "CLEANUP_PS_DAYS=%~2"
if not defined CLEANUP_PS_PATH exit /b 1
if not defined CLEANUP_PS_DAYS set "CLEANUP_PS_DAYS=0"
where powershell >nul 2>nul
if errorlevel 1 goto :_no_ps
powershell -NoProfile -NonInteractive -Command "$p=$env:CLEANUP_PS_PATH; $d=[double]$env:CLEANUP_PS_DAYS; $it=Get-Item -Force -LiteralPath $p -ErrorAction SilentlyContinue; if($null -eq $it){exit 1}; $cut=(Get-Date).AddSeconds(-1*$d*86400); if($it.LastWriteTime -lt $cut){exit 0}else{exit 1}" >nul 2>nul
exit /b %errorlevel%

:is_project_dir
set "_pd=%~1"
if not defined _pd exit /b 1
if not exist "%_pd%\" exit /b 1
for %%M in (.git .svn .hg package.json pyproject.toml Cargo.toml go.mod pom.xml build.gradle build.gradle.kts composer.json) do (
  if exist "%_pd%\%%M" goto :ipd_yes
)
exit /b 1
:ipd_yes
exit /b 0

:is_under_root
set "CLEANUP_PS_ROOT=%~1"
set "CLEANUP_PS_PATH=%~2"
if not defined CLEANUP_PS_ROOT exit /b 1
if not defined CLEANUP_PS_PATH exit /b 1
where powershell >nul 2>nul
if errorlevel 1 goto :_no_ps
powershell -NoProfile -NonInteractive -Command "$r=$env:CLEANUP_PS_ROOT; $p=$env:CLEANUP_PS_PATH; $r=$r -replace '\\+$',''; if($r.Length -lt 2){exit 1}; if($p -ieq $r){exit 0}; if($p.StartsWith($r+[char]92,[StringComparison]::OrdinalIgnoreCase)){exit 0}; exit 1" >nul 2>nul
exit /b %errorlevel%

:manifest_add
set "CLEANUP_ADD_GROUP=%~1"
set "CLEANUP_ADD_KIND=%~2"
set "CLEANUP_ADD_PATH=%~3"
goto :manifest_add_do
:manifest_add_env
:manifest_add_do
set "_g=%CLEANUP_ADD_GROUP%"
set "_k=%CLEANUP_ADD_KIND%"
set "_p=%CLEANUP_ADD_PATH%"
if not defined _g exit /b 1
if not defined _p exit /b 1
if not defined CLEANUP_MANIFEST exit /b 1
if not defined CLEANUP_PATHS exit /b 1
if /i not "%_k%"=="file" if /i not "%_k%"=="dir" exit /b 1
if not "%_p:~2,1%"=="\" exit /b 1
if "%_p:~0,1%"=="\" exit /b 1
set "CLEANUP_PS_PATH=%_p%"
call :is_bad_path_env
if not errorlevel 1 exit /b 1
if /i "%_k%"=="dir" goto :ma_chk_dir
if not exist "%_p%" exit /b 1
if exist "%_p%\" exit /b 1
goto :ma_chk_ok
:ma_chk_dir
if not exist "%_p%\" exit /b 1
:ma_chk_ok
set "_dup=0"
if not exist "%CLEANUP_PATHS%" goto :ma_not_dup
for /f "usebackq delims=" %%A in ("%CLEANUP_PATHS%") do (
  if /i "%%~A"=="%_p%" set "_dup=1"
)
:ma_not_dup
if "%_dup%"=="1" exit /b 1
set "CLEANUP_PS_PATH=%_p%"
call :path_size_bytes_env
if errorlevel 1 exit /b 1
set "_sz=%CLEANUP_SIZE%"
if not defined _sz exit /b 1
for /f "delims=0123456789" %%X in ("%_sz%") do exit /b 1
where powershell >nul 2>nul
if errorlevel 1 goto :_no_ps
set "CLEANUP_PS_KIND=%_k%"
set "CLEANUP_PS_GROUP=%_g%"
set "CLEANUP_PS_PATH=%_p%"
set "CLEANUP_PS_SIZE=%_sz%"
powershell -NoProfile -NonInteractive -Command "$enc=New-Object System.Text.UTF8Encoding($false); $crlf=[string]([char]13)+[string]([char]10); $tab=[string]([char]9); $line=$env:CLEANUP_PS_SIZE+$tab+$env:CLEANUP_PS_KIND+$tab+$env:CLEANUP_PS_GROUP+$tab+$env:CLEANUP_PS_PATH; [IO.File]::AppendAllText($env:CLEANUP_MANIFEST,$line+$crlf,$enc); [IO.File]::AppendAllText($env:CLEANUP_PATHS,$env:CLEANUP_PS_PATH+$crlf,$enc)" >nul 2>nul
if errorlevel 1 exit /b 1
set /a "CLEANUP_MANIFEST_COUNT+=1" >nul
exit /b 0

:manifest_add_list
set "CLEANUP_PS_GROUP=%~1"
set "CLEANUP_PS_LIST=%~2"
if not defined CLEANUP_PS_GROUP exit /b 1
if not defined CLEANUP_PS_LIST exit /b 1
if not defined CLEANUP_MANIFEST exit /b 1
if not defined CLEANUP_PATHS exit /b 1
if not exist "%CLEANUP_PS_LIST%" exit /b 0
where powershell >nul 2>nul
if errorlevel 1 goto :_no_ps
set "_out=%TEMP%\cleanup_ps_out.tmp"
if defined CLEANUP_DIR set "_out=%CLEANUP_DIR%\ps_out.tmp"
powershell -NoProfile -NonInteractive -Command "$enc=New-Object System.Text.UTF8Encoding($false); $crlf=[string]([char]13)+[string]([char]10); $tab=[string]([char]9); $grpArg=$env:CLEANUP_PS_GROUP; $listFile=$env:CLEANUP_PS_LIST; $man=$env:CLEANUP_MANIFEST; $pf=$env:CLEANUP_PATHS; if(-not (Test-Path -LiteralPath $listFile)){ Write-Output 0; exit 0 }; $seen=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); if(Test-Path -LiteralPath $pf){ foreach($ep in [IO.File]::ReadAllLines($pf,[Text.Encoding]::UTF8)){ if(-not [string]::IsNullOrEmpty($ep)){ [void]$seen.Add($ep) } } }; $mSb=New-Object System.Text.StringBuilder; $pSb=New-Object System.Text.StringBuilder; $added=0; $hasGrp=($grpArg -eq '*'); foreach($ln in [IO.File]::ReadAllLines($listFile,[Text.Encoding]::UTF8)){ try{ if([string]::IsNullOrEmpty($ln)){ continue }; if($ln.StartsWith(';')){ continue }; if($hasGrp){ $f=$ln -split '\t',3; if($f.Count -lt 3){ continue }; $g=$f[0]; $k=$f[1]; $p=$f[2] } else { $f=$ln -split '\t',2; if($f.Count -lt 2){ continue }; $g=$grpArg; $k=$f[0]; $p=$f[1] }; if([string]::IsNullOrEmpty($g) -or [string]::IsNullOrEmpty($p)){ continue }; if($k -ine 'file' -and $k -ine 'dir'){ continue }; if($p.Length -lt 3 -or $p[2] -ne '\' -or $p[0] -eq '\'){ continue }; if($p -match '[\x00-\x1F\x7F]'){ continue }; $it=Get-Item -Force -LiteralPath $p -ErrorAction SilentlyContinue; if($null -eq $it){ continue }; if($k -ieq 'dir'){ if(-not $it.PSIsContainer){ continue } } else { if($it.PSIsContainer){ continue } }; if($seen.Contains($p)){ continue }; [long]$sum=0; if(-not $it.PSIsContainer){ $sum=[long]$it.Length } else { $stack=New-Object System.Collections.Stack; $stack.Push($p); while($stack.Count -gt 0){ $d=$stack.Pop(); $kids=Get-ChildItem -Force -LiteralPath $d -ErrorAction SilentlyContinue; foreach($c in $kids){ if(($c.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){ if($c.PSIsContainer){ $stack.Push($c.FullName) } else { $sum=$sum+$c.Length } } } } }; $sz=$sum.ToString([Globalization.CultureInfo]::InvariantCulture); [void]$seen.Add($p); [void]$mSb.Append($sz+$tab+$k+$tab+$g+$tab+$p+$crlf); [void]$pSb.Append($p+$crlf); $added++ }catch{ continue } }; if($added -gt 0){ [IO.File]::AppendAllText($man,$mSb.ToString(),$enc); [IO.File]::AppendAllText($pf,$pSb.ToString(),$enc) }; Write-Output $added.ToString([Globalization.CultureInfo]::InvariantCulture)" > "%_out%" 2>nul
if errorlevel 1 exit /b 1
set "_added=0"
for /f "usebackq delims=" %%A in ("%_out%") do set "_added=%%A"
set /a "CLEANUP_MANIFEST_COUNT+=%_added%" >nul
exit /b 0

:manifest_finalize
where powershell >nul 2>nul
if errorlevel 1 goto :_no_ps
if not defined CLEANUP_MANIFEST exit /b 1
if not defined CLEANUP_TOTALS exit /b 1
set "_out=%TEMP%\cleanup_ps_out.tmp"
if defined CLEANUP_DIR set "_out=%CLEANUP_DIR%\ps_out.tmp"
powershell -NoProfile -NonInteractive -Command "$enc=New-Object System.Text.UTF8Encoding($false); $man=$env:CLEANUP_MANIFEST; $tot=$env:CLEANUP_TOTALS; $seen=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); $groups=@{}; $lines=New-Object System.Collections.ArrayList; if(Test-Path -LiteralPath $man){ $text=[IO.File]::ReadAllText($man,[Text.Encoding]::UTF8); foreach($ln in ($text -split '\r?\n')){ if([string]::IsNullOrEmpty($ln)){continue}; $f=$ln -split '\t',4; if($f.Count -lt 4){continue}; [long]$sz=0; [void][long]::TryParse($f[0],[ref]$sz); $kind=$f[1]; $grp=$f[2]; $path=$f[3]; if(-not $seen.Add($path)){continue}; [void]$lines.Add($sz.ToString([Globalization.CultureInfo]::InvariantCulture)+[char]9+$kind+[char]9+$grp+[char]9+$path); if(-not $groups.ContainsKey($grp)){ $groups[$grp]=@([long]0,0) }; $g=$groups[$grp]; $groups[$grp]=@(([long]$g[0]+$sz),([int]$g[1]+1)) } }; $crlf=[string]([char]13)+[string]([char]10); $content=''; if($lines.Count -gt 0){ $content=($lines -join $crlf)+$crlf }; [IO.File]::WriteAllText($man,$content,$enc); $out=New-Object System.Collections.ArrayList; $totalBytes=[long]0; $totalCount=[int]0; foreach($grp in @('2','3','4','5','6')){ if($groups.ContainsKey($grp)){ $g=$groups[$grp]; [void]$out.Add($grp+[char]9+$g[0]+[char]9+$g[1]); $totalBytes=$totalBytes+[long]$g[0]; $totalCount=$totalCount+[int]$g[1] } else { [void]$out.Add($grp+[char]9+'0'+[char]9+'0') } }; foreach($grp in $groups.Keys){ if($grp -notmatch '^[23456]$'){ $g=$groups[$grp]; [void]$out.Add($grp+[char]9+$g[0]+[char]9+$g[1]); if($grp -notmatch '^(7|9|10)$'){ $totalBytes=$totalBytes+[long]$g[0]; $totalCount=$totalCount+[int]$g[1] } } }; [void]$out.Add('0'+[char]9+$totalBytes.ToString([Globalization.CultureInfo]::InvariantCulture)+[char]9+$totalCount.ToString([Globalization.CultureInfo]::InvariantCulture)); [IO.File]::WriteAllText($tot,(($out -join $crlf)+$crlf),$enc); Write-Output $totalCount.ToString([Globalization.CultureInfo]::InvariantCulture)" > "%_out%" 2>nul
if errorlevel 1 goto :_no_ps
set "CLEANUP_MANIFEST_COUNT=0"
for /f "usebackq delims=" %%A in ("%_out%") do set "CLEANUP_MANIFEST_COUNT=%%A"
exit /b 0

:manifest_print_group
set "CLEANUP_PS_GROUP=%~1"
if not defined CLEANUP_PS_GROUP exit /b 1
if not defined CLEANUP_MANIFEST exit /b 1
where powershell >nul 2>nul
if errorlevel 1 goto :_no_ps
powershell -NoProfile -NonInteractive -Command "$man=$env:CLEANUP_MANIFEST; $grp=$env:CLEANUP_PS_GROUP; if(-not (Test-Path -LiteralPath $man)){exit 0}; $text=[IO.File]::ReadAllText($man,[Text.Encoding]::UTF8); foreach($ln in ($text -split '\r?\n')){ if([string]::IsNullOrEmpty($ln)){continue}; $f=$ln -split '\t',4; if($f.Count -lt 4){continue}; if($f[2] -ne $grp){continue}; $b=[double]$f[0]; $u=@('B','KB','MB','GB','TB'); $i=0; while($b -ge 1024 -and $i -lt 4){$b=$b/1024; $i++}; $s=$b.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture); $p=$f[3] -replace '[\x00-\x1F\x7F]','?'; Write-Output ('  '+$s+' '+$u[$i]+'  '+$p) }" 2>nul
exit /b %errorlevel%

:manifest_group_total
set "CLEANUP_RESULT=0"
if not defined CLEANUP_TOTALS exit /b 0
if not exist "%CLEANUP_TOTALS%" exit /b 0
for /f "usebackq tokens=1,2" %%A in ("%CLEANUP_TOTALS%") do (
  if "%%A"=="%~1" set "CLEANUP_RESULT=%%B"
)
exit /b 0

:manifest_group_count
set "CLEANUP_COUNT=0"
if not defined CLEANUP_TOTALS exit /b 0
if not exist "%CLEANUP_TOTALS%" exit /b 0
for /f "usebackq tokens=1,3" %%A in ("%CLEANUP_TOTALS%") do (
  if "%%A"=="%~1" set "CLEANUP_COUNT=%%B"
)
exit /b 0

:manifest_total
set "CLEANUP_RESULT=0"
if not defined CLEANUP_TOTALS exit /b 0
if not exist "%CLEANUP_TOTALS%" exit /b 0
for /f "usebackq tokens=1,2" %%A in ("%CLEANUP_TOTALS%") do (
  if "%%A"=="0" set "CLEANUP_RESULT=%%B"
)
exit /b 0

:manifest_count
set "CLEANUP_COUNT=0"
if not defined CLEANUP_TOTALS exit /b 0
if not exist "%CLEANUP_TOTALS%" exit /b 0
for /f "usebackq tokens=1,3" %%A in ("%CLEANUP_TOTALS%") do (
  if "%%A"=="0" set "CLEANUP_COUNT=%%B"
)
exit /b 0

:ask_confirm
set "CLEANUP_CONFIRMED=0"
set "CLEANUP_INPUT="
set /p "CLEANUP_INPUT=%~1"
if not defined CLEANUP_INPUT exit /b 0
where powershell >nul 2>nul
if errorlevel 1 goto :_no_ps
powershell -NoProfile -NonInteractive -Command "if($env:CLEANUP_INPUT -imatch '^y$'){ exit 0 }else{ exit 1 }" >nul 2>nul
if not errorlevel 1 set "CLEANUP_CONFIRMED=1"
exit /b 0

:parse_selection
if not defined CLEANUP_SEL_LIST exit /b 3
if not defined CLEANUP_SEL_OUT exit /b 3
where powershell >nul 2>nul
if errorlevel 1 exit /b 3
if exist "%CLEANUP_SEL_OUT%" del /f /q "%CLEANUP_SEL_OUT%" >nul 2>nul
powershell -NoProfile -NonInteractive -Command "$f=$env:CLEANUP_SEL_LIST; $selOut=$env:CLEANUP_SEL_OUT; $enc=New-Object System.Text.UTF8Encoding($false); $raw=$env:CLEANUP_SEL_RAW; if([string]::IsNullOrWhiteSpace($raw)){ exit 2 }; $lines=@([IO.File]::ReadAllLines($f,[Text.Encoding]::UTF8) | Where-Object { -not [string]::IsNullOrEmpty($_) }); $map=@{}; foreach($ln in $lines){ $fl=$ln -split '\t',5; if($fl.Count -ge 4){ $map[$fl[0]]=$fl } }; $max=$lines.Count; if($max -le 0){ exit 3 }; $tokens=$raw.Trim() -split '\s+'; $seen=New-Object 'System.Collections.Generic.HashSet[int]'; $picked=New-Object System.Collections.ArrayList; foreach($t in $tokens){ if($t -notmatch '^\d+$'){ exit 3 }; [int]$num=0; if(-not [int]::TryParse($t,[ref]$num)){ exit 3 }; if($num -lt 1 -or $num -gt $max){ exit 3 }; if($seen.Add($num)){ $key=$num.ToString(); if(-not $map.ContainsKey($key)){ exit 3 }; [void]$picked.Add($map[$key]) } }; function Fmt($b){ if($b -eq -1){ return 'chưa rõ' }; if($b -eq -2){ return 'không đọc được' }; $d=[double]$b; if($d -lt 0){ $d=0 }; $u=@('B','KB','MB','GB','TB'); $i=0; while($d -ge 1024 -and $i -lt 4){$d=$d/1024; $i++}; return ($d.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture)+' '+$u[$i]) }; [long]$tot=0; $hasUnk=$false; $crlf=[string]([char]13)+[string]([char]10); $tab=[string]([char]9); $sb=New-Object System.Text.StringBuilder; Write-Output 'Các mục đã chọn:'; foreach($fl in $picked){ [long]$sz=0; [void][long]::TryParse($fl[1],[ref]$sz); if($sz -ge 0){ $tot=$tot+$sz } else { $hasUnk=$true }; $label=$fl[3]; $safeL=$label -replace '[\x00-\x1F\x7F]','?'; Write-Output ('  ['+$fl[0]+'] '+(Fmt $sz)+'  '+$safeL); [void]$sb.Append(($fl -join $tab)+$crlf) }; $totStr=Fmt $tot; if($hasUnk -and $tot -eq 0){ $totStr='chưa rõ' } elseif($hasUnk){ $totStr=$totStr+'+' }; Write-Output ('Tổng cộng: '+$totStr); [IO.File]::WriteAllText($selOut,$sb.ToString(),$enc); exit 0"
exit /b %errorlevel%

:wait_enter
set "CLEANUP_DUMMY="
set /p "CLEANUP_DUMMY=Nhấn Enter để quay lại menu chính..."
exit /b 0

:print_permission_help
set "CLEANUP_PPH_PURPOSE=xem đầy đủ"
if not "%~1"=="" set "CLEANUP_PPH_PURPOSE=%~1"
if "%CLEANUP_ELEVATED%"=="1" (
  echo Một số thư mục được hệ điều hành bảo vệ nên không đọc được, kể cả khi có quyền cao nhất.
  exit /b 0
)
where powershell >nul 2>nul
if errorlevel 1 goto :pph_fallback
powershell -NoProfile -NonInteractive -Command "$p=$env:CLEANUP_SCRIPT_PATH; if([string]::IsNullOrEmpty($p)){ $p='cleanup.bat' }; $cmd=[char]34+$p+[char]34; [int]$d=7; if([int]::TryParse($env:CLEANUP_AI_DAYS,[ref]$d) -and $d -ge 1 -and $d -le 3650 -and $d -ne 7){ $cmd=$cmd+' --ai-days '+$d }; Write-Output ('Cách chạy với quyền Administrator để '+$env:CLEANUP_PPH_PURPOSE+':'); Write-Output '  1. Thoát công cụ (chọn 12).'; Write-Output '  2. Bấm phím Windows, gõ cmd, bấm chuột phải vào Command Prompt rồi chọn Run as administrator (Chạy với tư cách quản trị viên).'; Write-Output '  3. Bấm Yes (Có) khi Windows hỏi.'; Write-Output '  4. Trong cửa sổ mới, chạy lệnh:'; Write-Output ('     '+$cmd); Write-Output '  5. Chọn lại mục vừa chạy.'; Write-Output '  Lưu ý: khi chạy bằng quyền Administrator, công cụ quét dữ liệu của mọi tài khoản trên máy. Hãy xem kỹ danh sách trước khi xóa.'"
exit /b 0
:pph_fallback
echo Cách chạy với quyền Administrator để %CLEANUP_PPH_PURPOSE%:
echo   1. Thoát công cụ (chọn 12).
echo   2. Bấm phím Windows, gõ cmd, bấm chuột phải vào Command Prompt rồi chọn Run as administrator (Chạy với tư cách quản trị viên).
echo   3. Bấm Yes (Có) khi Windows hỏi.
echo   4. Trong cửa sổ mới, chạy lệnh:
echo      "cleanup.bat"
echo   5. Chọn lại mục vừa chạy.
echo   Lưu ý: khi chạy bằng quyền Administrator, công cụ quét dữ liệu của mọi tài khoản trên máy. Hãy xem kỹ danh sách trước khi xóa.
exit /b 0

:progress_init
set "CLEANUP_PROG_SHOW=0"
set "CLEANUP_PROG_SHOWN=0"
set "CLEANUP_PROG_IDX=0"
set "CLEANUP_PROG_TOT=0"
set "CLEANUP_PROG_CR_FILE=%TEMP%\cleanup_cr.bin"
set "CLEANUP_PROG_CLR_FILE=%TEMP%\cleanup_clr.bin"
if defined CLEANUP_DIR set "CLEANUP_PROG_CR_FILE=%CLEANUP_DIR%\cr.bin"
if defined CLEANUP_DIR set "CLEANUP_PROG_CLR_FILE=%CLEANUP_DIR%\clr.bin"
if not "%CLEANUP_RESULT_ACTIVE%"=="1" exit /b 0
if not defined CLEANUP_RESULT_FILE exit /b 0
set "_pg_grp=%~1"
if not defined _pg_grp exit /b 0
if not defined CLEANUP_MANIFEST exit /b 0
if not exist "%CLEANUP_MANIFEST%" exit /b 0
for /f "usebackq tokens=3 delims=	" %%C in ("%CLEANUP_MANIFEST%") do (
  if "%%C"=="%_pg_grp%" set /a "CLEANUP_PROG_TOT+=1" >nul
)
if %CLEANUP_PROG_TOT% LEQ 0 exit /b 0
where powershell >nul 2>nul
if errorlevel 1 exit /b 0
powershell -NoProfile -NonInteractive -Command "if(-not [Console]::IsOutputRedirected){ if($env:CLEANUP_PROG_CR_FILE){ [IO.File]::WriteAllBytes($env:CLEANUP_PROG_CR_FILE,[byte[]](13,32,32)) }; if($env:CLEANUP_PROG_CLR_FILE){ $a=[byte[]](13)+([byte[]](32)*60)+[byte[]](13); [IO.File]::WriteAllBytes($env:CLEANUP_PROG_CLR_FILE,$a) }; exit 10 }; exit 0" 2>nul
if not "%errorlevel%"=="10" exit /b 0
if not exist "%CLEANUP_PROG_CR_FILE%" exit /b 0
set "CLEANUP_PROG_SHOW=1"
exit /b 0

:progress_tick
if not "%CLEANUP_PROG_SHOW%"=="1" exit /b 0
if not "%CLEANUP_RESULT_ACTIVE%"=="1" (
  if "%CLEANUP_PROG_SHOWN%"=="1" call :progress_clear
  set "CLEANUP_PROG_SHOW=0"
  exit /b 0
)
set /a "CLEANUP_PROG_IDX+=1" >nul
type "%CLEANUP_PROG_CR_FILE%"
<nul set /p "=Đang xử lý %CLEANUP_PROG_IDX%/%CLEANUP_PROG_TOT%..."
set "CLEANUP_PROG_SHOWN=1"
exit /b 0

:progress_clear
if not "%CLEANUP_PROG_SHOWN%"=="1" exit /b 0
if exist "%CLEANUP_PROG_CLR_FILE%" type "%CLEANUP_PROG_CLR_FILE%"
set "CLEANUP_PROG_SHOWN=0"
exit /b 0

:run_clean_engine
set "CLEANUP_ENGINE_FALLBACK=0"
if not defined CLEANUP_DIR goto :rce_fallback
if not defined CLEANUP_ENGINE set "CLEANUP_ENGINE=%~dp0clean_engine.ps1"
set "CLEANUP_COUNTS_FILE=%CLEANUP_DIR%\clean_counts.txt"
if exist "%CLEANUP_COUNTS_FILE%" del /f /q "%CLEANUP_COUNTS_FILE%" >nul 2>nul
if not exist "%CLEANUP_ENGINE%" goto :rce_fallback
where powershell >nul 2>nul
if errorlevel 1 goto :rce_fallback
powershell -NoProfile -NonInteractive -Command "& ([ScriptBlock]::Create([IO.File]::ReadAllText($env:CLEANUP_ENGINE,[Text.Encoding]::UTF8)))"
set "_eng_rc=%errorlevel%"
set "_eng_has_counts=0"
set "_cd=0"
set "_cs=0"
set "_ce=0"
set "_cr=0"
if not exist "%CLEANUP_COUNTS_FILE%" goto :rce_after_counts
set "_eng_has_counts=1"
for /f "usebackq tokens=1-4 delims=|" %%A in ("%CLEANUP_COUNTS_FILE%") do (
  set "_cd=%%A"
  set "_cs=%%B"
  set "_ce=%%C"
  set "_cr=%%D"
)
for /f "delims=0123456789" %%X in ("%_cd%") do set "_cd=0"
for /f "delims=0123456789" %%X in ("%_cs%") do set "_cs=0"
for /f "delims=0123456789" %%X in ("%_ce%") do set "_ce=0"
for /f "delims=0123456789" %%X in ("%_cr%") do set "_cr=0"
if not defined _cd set "_cd=0"
if not defined _cs set "_cs=0"
if not defined _ce set "_ce=0"
if not defined _cr set "_cr=0"
set /a "CLEANUP_DEL_COUNT+=_cd" >nul
set /a "CLEANUP_SKIP_COUNT+=_cs" >nul
set /a "CLEANUP_ERR_COUNT+=_ce" >nul
if "%_cr%"=="1" (
  set "CLEANUP_RESULT_ACTIVE=0"
  set "CLEANUP_RESULT_INCOMPLETE=1"
  set "CLEANUP_RESULT_WARNED=1"
)
:rce_after_counts
if "%_eng_rc%"=="0" exit /b 0
if "%_eng_rc%"=="2" goto :rce_check_clean_refusal
if "%_eng_rc%"=="3" goto :rce_check_clean_refusal
if "%_eng_has_counts%"=="0" goto :rce_fallback
:rce_midway
set /a "CLEANUP_ERR_COUNT+=1" >nul
echo   [LỖI] Việc dọn nhóm này bị dừng giữa chừng; bạn có thể chạy lại để tiếp tục.
exit /b 0
:rce_check_clean_refusal
if not "%_cd%"=="0" goto :rce_midway
if not "%_cs%"=="0" goto :rce_midway
if not "%_ce%"=="0" goto :rce_midway
:rce_fallback
set "CLEANUP_ENGINE_FALLBACK=1"
exit /b 0

:clean_group
set "CLEANUP_PS_GROUP=%~1"
set "CLEANUP_MODULE=%~2"
if not defined CLEANUP_MANIFEST exit /b 1
if not defined CLEANUP_FREED_FILE exit /b 1
if exist "%CLEANUP_MODULE%" goto :cg_ok
echo [LỖI] Không tìm thấy module.
exit /b 1
:cg_ok
if not exist "%CLEANUP_MANIFEST%" exit /b 0
if "%CLEANUP_PS_GROUP%"=="2" goto :cg_try_eng
if "%CLEANUP_PS_GROUP%"=="4" goto :cg_try_eng
if "%CLEANUP_PS_GROUP%"=="5" goto :cg_try_eng
goto :cg_fallback
:cg_try_eng
call :run_clean_engine
if not "%CLEANUP_ENGINE_FALLBACK%"=="1" exit /b 0
:cg_fallback
call :progress_init "%CLEANUP_PS_GROUP%"
for /f "usebackq tokens=1,2,3,* delims=	" %%A in ("%CLEANUP_MANIFEST%") do (
  if "%%C"=="%CLEANUP_PS_GROUP%" (
    call :progress_tick
    set "CLEANUP_CANDIDATE=%%D"
    call "%CLEANUP_MODULE%" is_allowed
    if errorlevel 1 (
      set /a "CLEANUP_SKIP_COUNT+=1" >nul
      set "CLEANUP_MSG_PREFIX=  [BỎ QUA] "
      set "CLEANUP_MSG_PATH=%%D"
      call :_print_path_msg
    ) else (
      set "CLEANUP_DELETE_KIND=%%B"
      call :delete_record
      if errorlevel 1 (
        set /a "CLEANUP_ERR_COUNT+=1" >nul
        set "CLEANUP_MSG_PREFIX=  [LỖI] "
        set "CLEANUP_MSG_PATH=%%D"
        call :_print_path_msg
      ) else (
        >>"%CLEANUP_FREED_FILE%" echo(%%A
        set /a "CLEANUP_DEL_COUNT+=1" >nul
        set "CLEANUP_MSG_PREFIX=  [ĐÃ XÓA] "
        set "CLEANUP_MSG_PATH=%%D"
        call :_print_path_msg
      )
    )
  )
)
call :progress_clear
exit /b 0

:delete_record
set "_k="
if defined CLEANUP_DELETE_KIND set "_k=%CLEANUP_DELETE_KIND%"
if not defined _k set "_k=%~1"
if not defined CLEANUP_CANDIDATE exit /b 1
where powershell >nul 2>nul
if errorlevel 1 goto :_no_ps
set "CLEANUP_PS_PATH=%CLEANUP_CANDIDATE%"
powershell -NoProfile -NonInteractive -Command "$p=$env:CLEANUP_PS_PATH; if([string]::IsNullOrEmpty($p)){exit 1}; if(-not [IO.Path]::IsPathRooted($p)){exit 1}; if($p -match '(^|[\\/])\.\.([\\/]|$)'){exit 1}; if($p -match '^[A-Za-z]:\\$'){exit 1}; function LongP($x){ if($x.StartsWith('\\?\')){ return $x }; $f=[IO.Path]::GetFullPath($x); if($f.StartsWith('\\')){ return '\\?\UNC\'+$f.Substring(2) }; return '\\?\'+$f }; $it=Get-Item -Force -LiteralPath $p -ErrorAction SilentlyContinue; if($null -eq $it){exit 1}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){exit 1}; $cur=[IO.Path]::GetDirectoryName($p); while(-not [string]::IsNullOrEmpty($cur)){ $ci=Get-Item -Force -LiteralPath $cur -ErrorAction SilentlyContinue; if($null -eq $ci){exit 1}; if(($ci.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){exit 1}; $n=[IO.Path]::GetDirectoryName($cur); if($n -eq $cur){break}; $cur=$n }; if($it.PSIsContainer){ try{ $q=New-Object System.Collections.Queue; $q.Enqueue((LongP $it.FullName)); while($q.Count -gt 0){ $d=$q.Dequeue(); foreach($ch in (Get-ChildItem -Force -LiteralPath $d -ErrorAction Stop)){ if(($ch.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){exit 1}; if($ch.PSIsContainer){$q.Enqueue((LongP $ch.FullName))} } } } catch { exit 1 } }; exit 0" >nul 2>nul
if errorlevel 1 exit /b 1
if /i "%CLEANUP_PS_GROUP%"=="4" goto :dr_g4
if /i "%_k%"=="file" goto :dr_file
if /i "%_k%"=="dir" goto :dr_dir
exit /b 1
:dr_g4
if /i "%_k%"=="file" goto :dr_g4_file
if /i "%_k%"=="dir" goto :dr_g4_dir
exit /b 1
:dr_g4_file
if not exist "%CLEANUP_CANDIDATE%" exit /b 1
if exist "%CLEANUP_CANDIDATE%\" exit /b 1
set "_fsz="
for %%F in ("%CLEANUP_CANDIDATE%") do set "_fsz=%%~zF"
if not "%_fsz%"=="0" exit /b 1
del /f /q "%CLEANUP_CANDIDATE%" >nul 2>nul
if exist "%CLEANUP_CANDIDATE%" exit /b 1
exit /b 0
:dr_g4_dir
if not exist "%CLEANUP_CANDIDATE%\" exit /b 1
rd "%CLEANUP_CANDIDATE%" >nul 2>nul
if exist "%CLEANUP_CANDIDATE%\" exit /b 1
exit /b 0
:dr_file
if not exist "%CLEANUP_CANDIDATE%" exit /b 1
if exist "%CLEANUP_CANDIDATE%\" exit /b 1
del /f /q "%CLEANUP_CANDIDATE%" >nul 2>nul
if exist "%CLEANUP_CANDIDATE%" exit /b 1
exit /b 0
:dr_dir
if not exist "%CLEANUP_CANDIDATE%\" exit /b 1
rd /s /q "%CLEANUP_CANDIDATE%" >nul 2>nul
if exist "%CLEANUP_CANDIDATE%\" exit /b 1
exit /b 0

:sum_freed
set "CLEANUP_RESULT=0"
if not defined CLEANUP_FREED_FILE exit /b 0
where powershell >nul 2>nul
if errorlevel 1 goto :_no_ps
set "_out=%TEMP%\cleanup_ps_out.tmp"
if defined CLEANUP_DIR set "_out=%CLEANUP_DIR%\ps_out.tmp"
powershell -NoProfile -NonInteractive -Command "$f=$env:CLEANUP_FREED_FILE; [long]$sum=0; if(Test-Path -LiteralPath $f){ foreach($ln in [IO.File]::ReadAllLines($f,[Text.Encoding]::UTF8)){ [long]$v=0; if([long]::TryParse($ln.Trim(),[ref]$v)){ $sum=$sum+$v } } }; Write-Output $sum.ToString([Globalization.CultureInfo]::InvariantCulture)" > "%_out%" 2>nul
if errorlevel 1 goto :_no_ps
for /f "usebackq delims=" %%A in ("%_out%") do set "CLEANUP_RESULT=%%A"
exit /b 0

:_print_path_msg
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

:spin_start
set "_sp_ell=..."
if "%CLEANUP_SPIN_LABEL:~-3%"=="..." set "_sp_ell="
set "CLEANUP_SPIN_ELL=%_sp_ell%"
set "CLEANUP_SPIN_ACTIVE=0"
if not defined CLEANUP_DIR goto :spin_start_plain
where powershell >nul 2>nul
if errorlevel 1 goto :spin_start_plain
set "CLEANUP_SPIN_DONE_FILE=%CLEANUP_DIR%\spin.done"
set "CLEANUP_SPIN_PID_FILE=%CLEANUP_DIR%\spin.pid"
if exist "%CLEANUP_SPIN_DONE_FILE%" del /f /q "%CLEANUP_SPIN_DONE_FILE%" >nul 2>nul
if exist "%CLEANUP_SPIN_PID_FILE%" del /f /q "%CLEANUP_SPIN_PID_FILE%" >nul 2>nul
set "CLEANUP_SPIN_ACTIVE=1"
start "" /b powershell -NoProfile -NonInteractive -Command "$f=$env:CLEANUP_SPIN_DONE_FILE; $pf=$env:CLEANUP_SPIN_PID_FILE; $lbl=$env:CLEANUP_SPIN_LABEL; $ell=$env:CLEANUP_SPIN_ELL; $sp=@('|','/','-','\'); $i=0; Set-Content -LiteralPath $pf -Value $PID; $ppid=0; $parent=$null; $chkP=$false; try{ $ppid=[int](Get-CimInstance Win32_Process -Filter ('ProcessId='+$PID) -ErrorAction Stop).ParentProcessId }catch{}; if($ppid -gt 0){ $chkP=$true; try{ $parent=[Diagnostics.Process]::GetProcessById($ppid) }catch{ $parent=$null } }; $sw=[Diagnostics.Stopwatch]::StartNew(); $lastSec=-1; if(-not [Console]::IsOutputRedirected){ $w=0; try{ $w=[Console]::WindowWidth - 1 }catch{}; $line='  [|] ' + $lbl + $ell; if($w -gt 0 -and $line.Length -gt $w){ $line=$line.Substring(0, $w) }; [Console]::Write([string][char]13 + $line) }; while(-not (Test-Path -LiteralPath $f)){ if($chkP -and ($null -eq $parent -or $parent.HasExited)){ break }; if(-not [Console]::IsOutputRedirected){ $el=[int][Math]::Floor($sw.Elapsed.TotalSeconds); if($el -ge 10 -and $el -ne $lastSec){ $lastSec=$el; if($el -ge 60){ $et=[string][int][Math]::Floor($el/60)+':'+($el %% 60).ToString('00') } else { $et=$el.ToString()+'s' }; $w=0; try{ $w=[Console]::WindowWidth - 1 }catch{}; $line='  [' + $sp[$i %% 4] + '] ' + $lbl + $ell + ' (' + $et + ')'; if($w -gt 0 -and $line.Length -gt $w){ $line=$line.Substring(0, $w) }; [Console]::Write([string][char]13 + $line) } else { [Console]::Write([string][char]13 + '  [' + $sp[$i %% 4]) } }; Start-Sleep -Milliseconds 150; $i++ }; Remove-Item -LiteralPath $pf -ErrorAction SilentlyContinue"
exit /b 0
:spin_start_plain
echo   [...] %CLEANUP_SPIN_LABEL%%CLEANUP_SPIN_ELL%
exit /b 0

:spin_stop
if not "%CLEANUP_SPIN_ACTIVE%"=="1" goto :spin_stop_plain
type nul > "%CLEANUP_SPIN_DONE_FILE%" 2>nul
powershell -NoProfile -NonInteractive -Command "$pf=$env:CLEANUP_SPIN_PID_FILE; $n=0; while(-not (Test-Path -LiteralPath $pf) -and $n -lt 20){ Start-Sleep -Milliseconds 100; $n++ }; if(Test-Path -LiteralPath $pf){ $spid=[int](Get-Content -LiteralPath $pf | Select-Object -First 1); try{ Wait-Process -Id $spid -Timeout 3 -ErrorAction Stop }catch{}; if(Get-Process -Id $spid -ErrorAction SilentlyContinue){ try{ Stop-Process -Id $spid -Force -ErrorAction Stop }catch{} } }; $done='  [✓] ' + $env:CLEANUP_SPIN_DONE_LABEL; $pad=[Math]::Max(0, $env:CLEANUP_SPIN_LABEL.Length + 24 - $done.Length); if(-not [Console]::IsOutputRedirected){ try{ $w=[Console]::WindowWidth - 1; if($w -gt 0){ $pad=[Math]::Min($pad, [Math]::Max(0, $w - $done.Length)) } }catch{} }; [Console]::Write([string][char]13 + $done + (' ' * $pad) + [Environment]::NewLine)" 2>nul
set "CLEANUP_SPIN_ACTIVE=0"
exit /b 0
:spin_stop_plain
echo   [✓] %CLEANUP_SPIN_DONE_LABEL%
set "CLEANUP_SPIN_ACTIVE=0"
exit /b 0

:_no_ps
echo [CẢNH BÁO] Không tìm thấy PowerShell - không thể thực hiện thao tác.
exit /b 1
