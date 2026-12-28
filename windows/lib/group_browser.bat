@echo off
rem group_browser.bat - menu 9 (id 9): cache trình duyệt, chỉ user hiện tại (Windows)

if not defined CLEANUP_COMMON set "CLEANUP_COMMON=%~dp0common.bat"
set "_A=%~1"
if "%_A:~0,1%"==":" set "_A=%_A:~1%"
if /i "%_A%"=="scan" goto :scan
if /i "%_A%"=="is_running" goto :is_running
if /i "%_A%"=="build_report" goto :build_report
if /i "%_A%"=="preview" goto :preview
if /i "%_A%"=="menu" goto :menu
echo Cách dùng: call "%~f0" scan hoặc is_running hoặc build_report hoặc preview hoặc menu
exit /b 2

:scan
if not defined CLEANUP_DIR goto :scan_noinit
where powershell >nul 2>nul
if errorlevel 1 goto :scan_nops
set "CLEANUP_BROWSER_LIST=%CLEANUP_DIR%\browser_list.tsv"
set "CLEANUP_BROWSER_LEAVES_SCAN=%CLEANUP_DIR%\browser_leaves_scan.tsv"
if exist "%CLEANUP_BROWSER_LIST%" del /f /q "%CLEANUP_BROWSER_LIST%" >nul 2>nul
if exist "%CLEANUP_BROWSER_LEAVES_SCAN%" del /f /q "%CLEANUP_BROWSER_LEAVES_SCAN%" >nul 2>nul
powershell -NoProfile -NonInteractive -Command "$out=$env:CLEANUP_BROWSER_LIST; $lout=$env:CLEANUP_BROWSER_LEAVES_SCAN; $enc=New-Object System.Text.UTF8Encoding($false); $h=$env:USERPROFILE; if([string]::IsNullOrEmpty($h)){exit 0}; $L=$env:LOCALAPPDATA; if([string]::IsNullOrEmpty($L)){ $L=Join-Path $h 'AppData\Local' }; function NoRep($x){ $full=[IO.Path]::GetFullPath($x); $cur=[IO.Path]::GetPathRoot($full); if($cur -ieq $full){return $true}; $rel=$full.Substring($cur.Length); while($rel.StartsWith([char]92)){$rel=$rel.Substring(1)}; $c=$cur; foreach($seg in ($rel -split '\\')){ if($seg -eq ''){continue}; $c=Join-Path $c $seg; $it=Get-Item -Force -LiteralPath $c -ErrorAction SilentlyContinue; if($null -eq $it){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false} }; return $true }; function DirSize($p){ [long]$s=0; $st=New-Object System.Collections.Stack; $st.Push($p); while($st.Count -gt 0){ $d=$st.Pop(); foreach($c in (Get-ChildItem -Force -LiteralPath $d -ErrorAction SilentlyContinue)){ if(($c.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; if($c.PSIsContainer){ $st.Push($c.FullName) } else { $s=$s+$c.Length } } }; return $s }; $procs=$null; $procErr=$false; try { $procs=@(Get-Process -ErrorAction Stop | ForEach-Object { $_.ProcessName.ToLowerInvariant() }) } catch { $procErr=$true }; function IsRun($names){ if($procErr){return $true}; foreach($n in $names){ if($procs -contains $n.ToLowerInvariant()){return $true} }; return $false }; function ChromLeaves($base){ $res=New-Object System.Collections.ArrayList; $bi=Get-Item -Force -LiteralPath $base -ErrorAction SilentlyContinue; if($null -eq $bi -or (-not $bi.PSIsContainer) -or (-not (NoRep $bi.FullName))){ return $res }; foreach($pd in (Get-ChildItem -Force -Directory -LiteralPath $base -ErrorAction SilentlyContinue)){ if(-not (NoRep $pd.FullName)){continue}; foreach($n in @('Cache','Code Cache','GPUCache')){ $lp=Join-Path $pd.FullName $n; $li=Get-Item -Force -LiteralPath $lp -ErrorAction SilentlyContinue; if($null -ne $li -and $li.PSIsContainer -and (NoRep $li.FullName)){ [void]$res.Add($li.FullName) } } }; return $res }; function FfLeaves($base){ $res=New-Object System.Collections.ArrayList; $bi=Get-Item -Force -LiteralPath $base -ErrorAction SilentlyContinue; if($null -eq $bi -or (-not $bi.PSIsContainer) -or (-not (NoRep $bi.FullName))){ return $res }; foreach($pd in (Get-ChildItem -Force -Directory -LiteralPath $base -ErrorAction SilentlyContinue)){ if(-not (NoRep $pd.FullName)){continue}; $lp=Join-Path $pd.FullName 'cache2'; $li=Get-Item -Force -LiteralPath $lp -ErrorAction SilentlyContinue; if($null -ne $li -and $li.PSIsContainer -and (NoRep $li.FullName)){ [void]$res.Add($li.FullName) } }; return $res }; $defs=@(@{Id='chrome';Name='Google Chrome';Procs=@('chrome');Kind='chrom';Base=(Join-Path $L 'Google\Chrome\User Data')},@{Id='edge';Name='Microsoft Edge';Procs=@('msedge');Kind='chrom';Base=(Join-Path $L 'Microsoft\Edge\User Data')},@{Id='brave';Name='Brave';Procs=@('brave');Kind='chrom';Base=(Join-Path $L 'BraveSoftware\Brave-Browser\User Data')},@{Id='chromium';Name='Chromium';Procs=@('chromium');Kind='chrom';Base=(Join-Path $L 'Chromium\User Data')},@{Id='firefox';Name='Firefox';Procs=@('firefox');Kind='ff';Base=(Join-Path $L 'Mozilla\Firefox\Profiles')}); $crlf=[string]([char]13)+[string]([char]10); $tab=[string]([char]9); $sb=New-Object System.Text.StringBuilder; $lsb=New-Object System.Text.StringBuilder; $idx=0; foreach($b in $defs){ $leaves=if($b.Kind -eq 'chrom'){ ChromLeaves $b.Base } else { FfLeaves $b.Base }; [long]$sz=0; $lItems=New-Object System.Collections.ArrayList; foreach($lf in $leaves){ $lsz=DirSize $lf; $sz=$sz+$lsz; [void]$lItems.Add(@($lsz,$lf)) }; if($sz -gt 0){ $idx++; $run='0'; if(IsRun $b.Procs){ $run='1' }; [void]$sb.Append($idx.ToString()+$tab+$sz.ToString([Globalization.CultureInfo]::InvariantCulture)+$tab+$b.Id+$tab+$b.Name+$tab+$run+$crlf); foreach($li in $lItems){ [void]$lsb.Append($b.Id+$tab+$li[0].ToString([Globalization.CultureInfo]::InvariantCulture)+$tab+$li[1]+$crlf) } } }; [IO.File]::WriteAllText($out,$sb.ToString(),$enc); [IO.File]::WriteAllText($lout,$lsb.ToString(),$enc)" >nul 2>nul
if errorlevel 1 goto :scan_nops
exit /b 0
:scan_noinit
echo [LỖI] Chưa khởi tạo common.bat.
exit /b 1
:scan_nops
echo [CẢNH BÁO] Không tìm thấy PowerShell - bỏ qua quét cache trình duyệt.
exit /b 0

:is_running
rem Trả về 10 nếu chắc chắn KHÔNG chạy; mọi mã khác (0, 1, lỗi) đều coi là ĐANG CHẠY.
if not defined CLEANUP_BROWSER_ID exit /b 1
where powershell >nul 2>nul
if errorlevel 1 exit /b 1
powershell -NoProfile -NonInteractive -Command "$id=$env:CLEANUP_BROWSER_ID; $map=@{'chrome'=@('chrome');'edge'=@('msedge');'brave'=@('brave');'chromium'=@('chromium');'firefox'=@('firefox')}; if(-not $map.ContainsKey($id)){ exit 1 }; try { $procs=@(Get-Process -ErrorAction Stop | ForEach-Object { $_.ProcessName.ToLowerInvariant() }); foreach($n in $map[$id]){ if($procs -contains $n){ exit 0 } }; exit 10 } catch { exit 1 }" >nul 2>nul
exit /b %errorlevel%

:build_report
set "CLEANUP_BROWSER_COUNT=0"
set "CLEANUP_BROWSER_BYTES=0"
set "CLEANUP_BROWSER_SHOW=%~1"
if not defined CLEANUP_BROWSER_SHOW set "CLEANUP_BROWSER_SHOW=0"
if not defined CLEANUP_DIR exit /b 0
if not defined CLEANUP_BROWSER_LIST exit /b 0
if not exist "%CLEANUP_BROWSER_LIST%" exit /b 0
set "CLEANUP_BROWSER_REPORT=%CLEANUP_DIR%\browser_report.tmp"
set "CLEANUP_BROWSER_META=%CLEANUP_DIR%\browser_meta.tmp"
if exist "%CLEANUP_BROWSER_REPORT%" del /f /q "%CLEANUP_BROWSER_REPORT%" >nul 2>nul
if exist "%CLEANUP_BROWSER_META%" del /f /q "%CLEANUP_BROWSER_META%" >nul 2>nul
powershell -NoProfile -NonInteractive -Command "$f=$env:CLEANUP_BROWSER_LIST; $lf=$env:CLEANUP_BROWSER_LEAVES_SCAN; $show=($env:CLEANUP_BROWSER_SHOW -eq '1'); $enc=New-Object System.Text.UTF8Encoding($false); $lines=@([IO.File]::ReadAllLines($f,[Text.Encoding]::UTF8) | Where-Object { -not [string]::IsNullOrEmpty($_) }); if($lines.Count -eq 0){ exit 3 }; $leaves=@(); if((-not [string]::IsNullOrEmpty($lf)) -and (Test-Path -LiteralPath $lf)){ $leaves=@([IO.File]::ReadAllLines($lf,[Text.Encoding]::UTF8) | Where-Object { -not [string]::IsNullOrEmpty($_) }) }; function Fmt($b){ $d=[double]$b; $u=@('B','KB','MB','GB','TB'); $i=0; while($d -ge 1024 -and $i -lt 4){$d=$d/1024; $i++}; return ($d.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture)+' '+$u[$i]) }; $body=New-Object System.Collections.ArrayList; [long]$tot=0; foreach($ln in $lines){ $fl=$ln -split '\t',5; if($fl.Count -lt 5){continue}; [long]$sz=0; [void][long]::TryParse($fl[1],[ref]$sz); $tot=$tot+$sz; $tag=''; if($fl[4] -eq '1'){ $tag=' (đang mở, sẽ được bỏ qua)' }; $outLn='  ['+$fl[0]+'] '+(Fmt $sz)+'  '+$fl[3]+$tag; if($show){ Write-Output $outLn }; [void]$body.Add($outLn); foreach($lv in $leaves){ $lf2=$lv -split '\t',3; if($lf2.Count -lt 3){continue}; if($lf2[0] -ne $fl[2]){continue}; [long]$lsz=0; [void][long]::TryParse($lf2[1],[ref]$lsz); $lp=$lf2[2] -replace '[\x00-\x1F\x7F]','?'; [void]$body.Add('      '+(Fmt $lsz)+'  '+$lp) } }; $crlf=[string]([char]13)+[string]([char]10); [IO.File]::WriteAllText($env:CLEANUP_BROWSER_REPORT,($body -join $crlf),$enc); [IO.File]::WriteAllText($env:CLEANUP_BROWSER_META,($lines.Count.ToString()+'|'+$tot.ToString([Globalization.CultureInfo]::InvariantCulture)),$enc); exit 0"
if errorlevel 3 exit /b 0
if exist "%CLEANUP_BROWSER_META%" for /f "usebackq tokens=1,2 delims=|" %%A in ("%CLEANUP_BROWSER_META%") do (
  set "CLEANUP_BROWSER_COUNT=%%A"
  set "CLEANUP_BROWSER_BYTES=%%B"
)
exit /b 0

:preview
call :build_report 0
call "%CLEANUP_COMMON%" :format_bytes "%CLEANUP_BROWSER_BYTES%"
set "_bp_fmt=%CLEANUP_RESULT%"
set "_bp_wrote=0"
if "%CLEANUP_BROWSER_COUNT%"=="0" goto :_bp_print_total
if not "%CLEANUP_REPORT_ACTIVE%"=="1" goto :_bp_fallback
set "CLEANUP_PS_TITLE=CACHE TRÌNH DUYỆT"
set "CLEANUP_PS_COUNT=%CLEANUP_BROWSER_COUNT%"
set "CLEANUP_PS_TOTAL=%_bp_fmt%"
set "CLEANUP_PS_BODY_FILE=%CLEANUP_BROWSER_REPORT%"
call "%~dp0report.bat" :write_file "cache-trinh-duyet.txt"
if not errorlevel 1 set "_bp_wrote=1"
if "%_bp_wrote%"=="1" goto :_bp_print_total
:_bp_fallback
if exist "%CLEANUP_BROWSER_REPORT%" powershell -NoProfile -NonInteractive -Command "foreach($ln in [IO.File]::ReadAllLines($env:CLEANUP_BROWSER_REPORT,[Text.Encoding]::UTF8)){ Write-Output $ln }"
:_bp_print_total
echo   Có thể dọn: %_bp_fmt% (%CLEANUP_BROWSER_COUNT% mục)
if "%_bp_wrote%"=="1" echo   Chi tiết: cache-trinh-duyet.txt
exit /b 0

:menu
call "%~dp0report.bat" :reset
echo [1/1] Cache trình duyệt
set "CLEANUP_SPIN_LABEL=Đang tìm 1/1: Cache trình duyệt"
set "CLEANUP_SPIN_DONE_LABEL=Đã tìm xong 1/1: Cache trình duyệt"
call "%~dp0common.bat" :spin_start
call :scan
set "_bm_scan_rc=%errorlevel%"
call "%~dp0common.bat" :spin_stop
if not "%_bm_scan_rc%"=="0" exit /b %_bm_scan_rc%
if not defined CLEANUP_BROWSER_LIST exit /b 0
if not exist "%CLEANUP_BROWSER_LIST%" goto :bm_empty
call :build_report 1
if "%CLEANUP_BROWSER_COUNT%"=="0" goto :bm_empty
set "_bm_cnt=%CLEANUP_BROWSER_COUNT%"
set "_bm_bytes=%CLEANUP_BROWSER_BYTES%"
call "%~dp0report.bat" :begin
if errorlevel 1 goto :bm_after_report
call "%CLEANUP_COMMON%" :format_bytes "%_bm_bytes%"
set "CLEANUP_PS_TITLE=CACHE TRÌNH DUYỆT"
set "CLEANUP_PS_COUNT=%_bm_cnt%"
set "CLEANUP_PS_TOTAL=%CLEANUP_RESULT%"
set "CLEANUP_PS_BODY_FILE=%CLEANUP_BROWSER_REPORT%"
call "%~dp0report.bat" :write_file "cache-trinh-duyet.txt"
if not errorlevel 1 echo Danh sách chi tiết đã lưu tại: "%CLEANUP_REPORT_RUN_DIR%"
goto :bm_after_report
:bm_empty
echo Không tìm thấy cache trình duyệt nào.
exit /b 0
:bm_after_report
echo CẢNH BÁO: xóa cache trình duyệt ảnh hưởng đến việc bạn đang dùng:
echo   - Trang web mở lần đầu sẽ chậm hơn và tốn mạng vì phải tải lại dữ liệu.
echo   - Hãy lưu việc đang làm rồi thoát hẳn trình duyệt trước khi dọn.
echo   - Không xóa mật khẩu, cookie, lịch sử, dấu trang hay tiện ích.
echo   - Cache sẽ đầy lại khi bạn dùng tiếp, nên chỉ dọn khi thật cần dung lượng.
set "CLEANUP_SEL_RAW="
set /p "CLEANUP_SEL_RAW=Nhập số mục cần xóa, cách nhau bằng dấu cách (Enter để hủy): "
if not defined CLEANUP_SEL_RAW (
  echo Đã hủy xóa.
  exit /b 0
)
set "CLEANUP_SEL_LIST=%CLEANUP_BROWSER_LIST%"
set "CLEANUP_SEL_OUT=%CLEANUP_DIR%\browser_selected.tsv"
call "%CLEANUP_COMMON%" :parse_selection
if errorlevel 3 (
  echo Lựa chọn không hợp lệ.
  exit /b 0
)
if errorlevel 2 (
  echo Đã hủy xóa.
  exit /b 0
)
if errorlevel 1 (
  echo Lựa chọn không hợp lệ.
  exit /b 0
)
echo CẢNH BÁO: dữ liệu bị xóa vĩnh viễn, không vào thùng rác.
set "CLEANUP_BROWSER_CONFIRM="
set /p "CLEANUP_BROWSER_CONFIRM=Gõ XOA để xác nhận: "
if not defined CLEANUP_BROWSER_CONFIRM (
  echo Đã hủy xóa.
  exit /b 0
)
powershell -NoProfile -NonInteractive -Command "if($env:CLEANUP_BROWSER_CONFIRM -ceq 'XOA'){ exit 0 }else{ exit 1 }" >nul 2>nul
if errorlevel 1 (
  echo Đã hủy xóa.
  exit /b 0
)
if defined CLEANUP_FREED_FILE type nul > "%CLEANUP_FREED_FILE%" 2>nul
set "CLEANUP_DEL_COUNT=0"
set "CLEANUP_SKIP_COUNT=0"
set "CLEANUP_ERR_COUNT=0"
call "%~dp0report.bat" :result_begin
if "%CLEANUP_RESULT_ACTIVE%"=="1" (
  set "CLEANUP_MSG_LINE=[1/1] Cache trình duyệt"
  call "%~dp0report.bat" :result_append
)
for /f "usebackq tokens=1,2,3,4,* delims=	" %%A in ("%CLEANUP_SEL_OUT%") do (
  set "CLEANUP_BROWSER_ID=%%C"
  set "CLEANUP_BROWSER_NAME=%%D"
  call :_clean_browser
)
echo   Đã xóa %CLEANUP_DEL_COUNT%, bỏ qua %CLEANUP_SKIP_COUNT%, lỗi %CLEANUP_ERR_COUNT%
call "%CLEANUP_COMMON%" :sum_freed
set "_freed=%CLEANUP_RESULT%"
call "%CLEANUP_COMMON%" :format_bytes "%_freed%"
set "_freedf=%CLEANUP_RESULT%"
echo Đã giải phóng: %_freedf%
call "%~dp0report.bat" :result_finish "%_freed%"
call "%~dp0disk_info.bat" :refresh
call "%CLEANUP_COMMON%" :format_bytes "%DISK_FREE_BYTES%"
set "_freef=%CLEANUP_RESULT%"
echo Ổ đĩa đang trống: %_freef%
exit /b 0

:_clean_browser
call :is_running
if not "%errorlevel%"=="10" (
  set /a "CLEANUP_SKIP_COUNT+=1" >nul
  set "CLEANUP_MSG_PREFIX=  [BỎ QUA - ĐANG CHẠY] "
  set "CLEANUP_MSG_PATH=%CLEANUP_BROWSER_NAME%"
  call :_print_msg
  exit /b 0
)
set "_lout=%CLEANUP_DIR%\browser_leaves.txt"
if exist "%_lout%" del /f /q "%_lout%" >nul 2>nul
powershell -NoProfile -NonInteractive -Command "$id=$env:CLEANUP_BROWSER_ID; $h=$env:USERPROFILE; if([string]::IsNullOrEmpty($h)){exit 0}; $L=$env:LOCALAPPDATA; if([string]::IsNullOrEmpty($L)){ $L=Join-Path $h 'AppData\Local' }; function NoRep($x){ $full=[IO.Path]::GetFullPath($x); $cur=[IO.Path]::GetPathRoot($full); if($cur -ieq $full){return $true}; $rel=$full.Substring($cur.Length); while($rel.StartsWith([char]92)){$rel=$rel.Substring(1)}; $c=$cur; foreach($seg in ($rel -split '\\')){ if($seg -eq ''){continue}; $c=Join-Path $c $seg; $it=Get-Item -Force -LiteralPath $c -ErrorAction SilentlyContinue; if($null -eq $it){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false} }; return $true }; function DirSize($p){ [long]$s=0; $st=New-Object System.Collections.Stack; $st.Push($p); while($st.Count -gt 0){ $d=$st.Pop(); foreach($c in (Get-ChildItem -Force -LiteralPath $d -ErrorAction SilentlyContinue)){ if(($c.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; if($c.PSIsContainer){ $st.Push($c.FullName) } else { $s=$s+$c.Length } } }; return $s }; $bases=@{'chrome'=(Join-Path $L 'Google\Chrome\User Data');'edge'=(Join-Path $L 'Microsoft\Edge\User Data');'brave'=(Join-Path $L 'BraveSoftware\Brave-Browser\User Data');'chromium'=(Join-Path $L 'Chromium\User Data');'firefox'=(Join-Path $L 'Mozilla\Firefox\Profiles')}; if(-not $bases.ContainsKey($id)){exit 0}; $base=$bases[$id]; $bi=Get-Item -Force -LiteralPath $base -ErrorAction SilentlyContinue; if($null -eq $bi -or (-not $bi.PSIsContainer) -or (-not (NoRep $bi.FullName))){exit 0}; $names=if($id -eq 'firefox'){ @('cache2') } else { @('Cache','Code Cache','GPUCache') }; foreach($pd in (Get-ChildItem -Force -Directory -LiteralPath $base -ErrorAction SilentlyContinue)){ if(-not (NoRep $pd.FullName)){continue}; foreach($n in $names){ $lp=Join-Path $pd.FullName $n; $li=Get-Item -Force -LiteralPath $lp -ErrorAction SilentlyContinue; if($null -ne $li -and $li.PSIsContainer -and (NoRep $li.FullName)){ $sz=DirSize $li.FullName; Write-Output ($sz.ToString([Globalization.CultureInfo]::InvariantCulture)+[char]9+$base+[char]9+$li.FullName) } } }" > "%_lout%" 2>nul
if errorlevel 1 exit /b 0
if not exist "%_lout%" exit /b 0
set "CLEANUP_PS_GROUP=9"
for /f "usebackq tokens=1,2,* delims=	" %%X in ("%_lout%") do (
  set "CLEANUP_B_SZ=%%X"
  set "CLEANUP_PS_ROOT=%%Y"
  set "CLEANUP_PS_PATH=%%Z"
  set "CLEANUP_CANDIDATE=%%Z"
  call :_clean_browser_leaf
)
exit /b 0

:_clean_browser_leaf
call :is_running
if not "%errorlevel%"=="10" (
  set /a "CLEANUP_SKIP_COUNT+=1" >nul
  set "CLEANUP_MSG_PREFIX=  [BỎ QUA - ĐANG CHẠY] "
  set "CLEANUP_MSG_PATH=%CLEANUP_BROWSER_NAME%"
  call :_print_msg
  exit /b 0
)
call "%CLEANUP_COMMON%" :path_safe_env
if errorlevel 1 (
  set /a "CLEANUP_SKIP_COUNT+=1" >nul
  set "CLEANUP_MSG_PREFIX=  [BỎ QUA] "
  set "CLEANUP_MSG_PATH=%CLEANUP_CANDIDATE%"
  call :_print_msg
  exit /b 0
)
set "CLEANUP_DELETE_KIND=dir"
call "%CLEANUP_COMMON%" :delete_record
if errorlevel 1 (
  set /a "CLEANUP_ERR_COUNT+=1" >nul
  set "CLEANUP_MSG_PREFIX=  [LỖI] "
  set "CLEANUP_MSG_PATH=%CLEANUP_CANDIDATE%"
  call :_print_msg
  exit /b 0
)
>>"%CLEANUP_FREED_FILE%" echo(%CLEANUP_B_SZ%
set /a "CLEANUP_DEL_COUNT+=1" >nul
set "CLEANUP_MSG_PREFIX=  [ĐÃ XÓA] "
set "CLEANUP_MSG_PATH=%CLEANUP_CANDIDATE%"
call :_print_msg
exit /b 0

:_print_msg
set "CLEANUP_PS_PREFIX=%CLEANUP_MSG_PREFIX%"
set "CLEANUP_PS_PATH=%CLEANUP_MSG_PATH%"
where powershell >nul 2>nul
if errorlevel 1 (
  echo %CLEANUP_MSG_PREFIX%
  exit /b 0
)
if not "%CLEANUP_RESULT_ACTIVE%"=="1" goto :_pm_screen
if not defined CLEANUP_RESULT_FILE goto :_pm_screen
set "CLEANUP_PS_FPATH=%CLEANUP_RESULT_FILE%"
powershell -NoProfile -NonInteractive -Command "$enc=New-Object System.Text.UTF8Encoding($false); $crlf=[string]([char]13)+[string]([char]10); $ln=$env:CLEANUP_PS_PREFIX + ($env:CLEANUP_PS_PATH -replace '[\x00-\x1F\x7F]','?'); [IO.File]::AppendAllText($env:CLEANUP_PS_FPATH,$ln+$crlf,$enc); exit 0" >nul 2>nul
if not errorlevel 1 exit /b 0
set "CLEANUP_RESULT_ACTIVE=0"
set "CLEANUP_RESULT_INCOMPLETE=1"
if "%CLEANUP_RESULT_WARNED%"=="1" goto :_pm_screen
set "CLEANUP_RESULT_WARNED=1"
echo Cảnh báo: không ghi được file kết quả xóa "%CLEANUP_RESULT_FILE%"; các dòng còn lại sẽ in trực tiếp trên màn hình. 1>&2
:_pm_screen
powershell -NoProfile -NonInteractive -Command "Write-Output ($env:CLEANUP_PS_PREFIX + ($env:CLEANUP_PS_PATH -replace '[\x00-\x1F\x7F]','?'))" 2>nul
exit /b 0
