@echo off
chcp 65001 >nul
setlocal EnableExtensions DisableDelayedExpansion

set "SCRIPT_DIR=%~dp0"
set "CLEANUP_SCRIPT_PATH=%~f0"
set "LIB=%SCRIPT_DIR%windows\lib"
set "CLEANUP_COMMON=%LIB%\common.bat"
call "%CLEANUP_COMMON%" :fix_console_font
set "EXIT_CODE=0"
set "CLEANUP_TRASH_UNREADABLE=0"
set "CLEANUP_EMPTY_COUNT=0"

set "CLEANUP_AI_DAYS=7"
set "_seen_aidays=0"
:_parse_args
if "%~1"=="" goto :_args_done
set "_arg=%~1"
if /i "%_arg%"=="--ai-days" goto :_arg_aidays_next
if /i "%_arg:~0,10%"=="--ai-days=" goto :_arg_aidays_eq
shift
goto :_parse_args
:_arg_aidays_next
if "%_seen_aidays%"=="1" goto :_arg_aidays_dup
if "%~2"=="" goto :_arg_aidays_miss
set "CLEANUP_AI_DAYS_RAW=%~2"
shift
shift
goto :_arg_aidays_val
:_arg_aidays_eq
if "%_seen_aidays%"=="1" goto :_arg_aidays_dup
set "CLEANUP_AI_DAYS_RAW=%_arg:~10%"
shift
if not defined CLEANUP_AI_DAYS_RAW goto :_arg_aidays_miss
:_arg_aidays_val
where powershell >nul 2>nul
if errorlevel 1 goto :_arg_aidays_bad
set "_aid_ok="
for /f "usebackq delims=" %%D in (`powershell -NoProfile -NonInteractive -Command "$v=$env:CLEANUP_AI_DAYS_RAW; if($v -notmatch '^\d+$'){exit 1}; $s=$v.TrimStart('0'); if($s -eq ''){exit 1}; if($s.Length -gt 4){exit 1}; $n=[int]$s; if($n -lt 1 -or $n -gt 3650){exit 1}; Write-Output $n" 2^>nul`) do set "_aid_ok=%%D"
if not defined _aid_ok goto :_arg_aidays_bad
set "CLEANUP_AI_DAYS=%_aid_ok%"
set "_seen_aidays=1"
goto :_parse_args
:_arg_aidays_dup
echo Lỗi: cờ --ai-days bị lặp lại. 1>&2
goto :_arg_aidays_usage
:_arg_aidays_miss
echo Lỗi: --ai-days thiếu giá trị. 1>&2
goto :_arg_aidays_usage
:_arg_aidays_bad
echo Lỗi: giá trị --ai-days không hợp lệ ^(phải là số nguyên thập phân 1..3650^). 1>&2
:_arg_aidays_usage
echo Cách dùng: cleanup.bat [--ai-days N] 1>&2
echo   --ai-days N   Số ngày giữ lại chat và log AI ^(số nguyên 1..3650, mặc định: 7^) 1>&2
call "%CLEANUP_COMMON%" :restore_console_mode
exit /b 2
:_args_done

call "%LIB%\common.bat" :init
if errorlevel 1 goto :exit_fail
call "%LIB%\common.bat" :detect_elevated

:menu
echo ============================================================
echo   DỌN DẸP Ổ ĐĨA - DISK CLEANUP
echo ============================================================
if "%CLEANUP_ELEVATED%"=="1" echo [!] ĐANG CHẠY BẰNG QUYỀN ROOT/ADMIN: sẽ quét cả hệ thống và mọi tài khoản trên máy.
echo Hệ điều hành : Windows
echo Thư mục nhà : "%USERPROFILE%"
call "%LIB%\disk_info.bat" :refresh
call "%LIB%\disk_info.bat" :print
echo ------------------------------------------------------------
echo MENU CHÍNH
echo   1. Xem trước dung lượng có thể dọn
echo   2. Xem thư mục chiếm nhiều dung lượng
echo   3. Dọn tất cả phần an toàn (mục 4 đến 8)
echo   4. Dọn log hệ thống, file tạm và danh sách mở gần đây
echo   5. Dọn cache, log và đoạn chat cũ của ứng dụng AI
echo   6. Dọn file rỗng và thư mục trống
echo   7. Dọn cache của npm, Python, Go, Rust...
echo   8. Dọn thùng rác
echo   9. Dọn cache trình duyệt
echo   10. Tìm và dọn dữ liệu lớn
echo   11. Dọn bản cập nhật hệ điều hành
echo   R. Xóa báo cáo đã lưu
echo   12. Thoát (Q)
echo ------------------------------------------------------------
set "CLEANUP_CHOICE="
set /p "CLEANUP_CHOICE=Chọn [1-12, R]: "
if not defined CLEANUP_CHOICE goto :empty_choice
set "CLEANUP_EMPTY_COUNT=0"
where powershell >nul 2>nul
if errorlevel 1 goto :invalid
set "_ch_out=%CLEANUP_DIR%\choice.tmp"
if exist "%_ch_out%" del /f /q "%_ch_out%" >nul 2>nul
powershell -NoProfile -NonInteractive -Command "$c=$env:CLEANUP_CHOICE; if([string]::IsNullOrEmpty($c)){exit 1}; if($c -imatch '^q$'){Write-Output '12'; exit 0}; if($c -imatch '^r$'){Write-Output 'R'; exit 0}; if($c -match '^(?:[1-9]|1[0-2])$'){Write-Output $c; exit 0}; exit 1" > "%_ch_out%" 2>nul
if errorlevel 1 goto :invalid
set "_ch="
if exist "%_ch_out%" for /f "usebackq delims=" %%A in ("%_ch_out%") do set "_ch=%%A"
if not defined _ch goto :invalid
if "%_ch%"=="1" goto :do_preview
if "%_ch%"=="2" goto :do_disk_usage
if "%_ch%"=="3" goto :do_all
if "%_ch%"=="4" goto :do_system
if "%_ch%"=="5" goto :do_ai
if "%_ch%"=="6" goto :do_zero
if "%_ch%"=="7" goto :do_packages
if "%_ch%"=="8" goto :do_trash
if "%_ch%"=="9" goto :do_browser
if "%_ch%"=="10" goto :do_large
if "%_ch%"=="11" goto :do_os_update
if /i "%_ch%"=="R" goto :do_clean_reports
if "%_ch%"=="12" goto :clean_exit
goto :invalid

:empty_choice
set /a "CLEANUP_EMPTY_COUNT+=1" >nul
if %CLEANUP_EMPTY_COUNT% GEQ 5 goto :clean_exit
echo Lựa chọn không hợp lệ.
goto :menu

:invalid
set "CLEANUP_EMPTY_COUNT=0"
echo Lựa chọn không hợp lệ.
goto :menu

:do_preview
call :_reset
call :_scan_preview
call "%LIB%\report.bat" :begin
call :_print_preview_groups
call :_print_preview_summary
set "CLEANUP_PREVIEW_EXTENDED=1"
call "%LIB%\report.bat" :write_summary "2 3 4 5 6 9 8 10"
set "CLEANUP_PREVIEW_EXTENDED=0"
call :_print_report_saved
echo Để dọn, chọn mục 3 cho phần 1 đến 5, hoặc mục 9, 10, 11 cho phần 6, 7, 8.
call "%CLEANUP_COMMON%" :wait_enter
goto :menu

:do_clean_reports
call "%LIB%\report.bat" :cleanup_menu
call "%CLEANUP_COMMON%" :wait_enter
goto :menu

:do_disk_usage
call "%LIB%\group_ai.bat" reset
call "%LIB%\report.bat" :reset
call "%LIB%\disk_usage.bat" report
call "%CLEANUP_COMMON%" :wait_enter
goto :menu

:do_all
call :_reset
call :_scan_all
call "%LIB%\report.bat" :begin
call :_print_groups
call :_print_summary
call "%LIB%\report.bat" :write_summary "2 3 4 5 6"
call :_print_report_saved
call :_print_excluded
call :_confirm_all
call "%CLEANUP_COMMON%" :wait_enter
goto :menu

:do_system
set "_g=2"
goto :do_one

:do_ai
set "_g=3"
goto :do_one

:do_zero
set "_g=4"
goto :do_one

:do_packages
set "_g=5"
goto :do_one

:do_trash
call :_reset
set "_g=6"
call :_scan_one
call "%LIB%\report.bat" :begin
call :_print_group 6 1 1
call :_print_summary
call "%LIB%\report.bat" :write_summary "6"
call :_print_report_saved
call :_confirm_one 6
call "%LIB%\group_trash.bat" projects_menu
call "%CLEANUP_COMMON%" :wait_enter
goto :menu

:do_browser
call :_reset
call "%LIB%\group_browser.bat" menu
call "%CLEANUP_COMMON%" :wait_enter
goto :menu

:do_large
call :_reset
call "%LIB%\group_large.bat" menu
call "%CLEANUP_COMMON%" :wait_enter
goto :menu

:do_os_update
call :_reset
call "%LIB%\group_os_update.bat" menu
call "%CLEANUP_COMMON%" :wait_enter
goto :menu

:do_one
call :_reset
call :_scan_one
call "%LIB%\report.bat" :begin
call :_print_group "%_g%" 1 1
call :_print_summary
call "%LIB%\report.bat" :write_summary "%_g%"
call :_print_report_saved
call :_confirm_one "%_g%"
call "%CLEANUP_COMMON%" :wait_enter
goto :menu

:clean_exit
set "EXIT_CODE=0"
goto :finish

:exit_fail
set "EXIT_CODE=1"

:finish
call "%LIB%\common.bat" :cleanup_session
call "%CLEANUP_COMMON%" :restore_console_mode
exit /b %EXIT_CODE%

:_reset
if defined CLEANUP_MANIFEST type nul > "%CLEANUP_MANIFEST%" 2>nul
if defined CLEANUP_PATHS type nul > "%CLEANUP_PATHS%" 2>nul
if defined CLEANUP_FREED_FILE type nul > "%CLEANUP_FREED_FILE%" 2>nul
if defined CLEANUP_TOTALS type nul > "%CLEANUP_TOTALS%" 2>nul
set "CLEANUP_MANIFEST_COUNT=0"
set "CLEANUP_TRASH_UNREADABLE=0"
set "CLEANUP_PREVIEW_EXTENDED=0"
set "CLEANUP_PREVIEW_SAFE_BYTES=0"
set "CLEANUP_PREVIEW_OPT_BYTES=0"
set "CLEANUP_PREVIEW_TOTAL_BYTES=0"
set "CLEANUP_PREVIEW_G9_COUNT=0"
set "CLEANUP_PREVIEW_G9_BYTES=0"
set "CLEANUP_PREVIEW_G8_COUNT=0"
set "CLEANUP_PREVIEW_G8_BYTES=0"
set "CLEANUP_PREVIEW_G10_COUNT=0"
set "CLEANUP_BROWSER_COUNT=0"
set "CLEANUP_BROWSER_BYTES=0"
set "CLEANUP_LARGE_COUNT=0"
set "CLEANUP_LARGE_BYTES=0"
set "CLEANUP_OSU_COUNT=0"
set "CLEANUP_OSU_REPORT_COUNT=0"
call "%LIB%\report.bat" :reset
exit /b 0

:_scan_group_ui
set "_sg=%~1"
set "_pos=%~2"
set "_tot=%~3"
if not defined _pos set "_pos=1"
if not defined _tot set "_tot=1"
set "_g=%_sg%"
call :_group_name
set "CLEANUP_SPIN_SG=%_sg%"
set "CLEANUP_SPIN_POS=%_pos%"
set "CLEANUP_SPIN_TOT=%_tot%"
set "CLEANUP_SPIN_NM=%_nm%"
set "CLEANUP_SPIN_ELL=..."
if "%_nm:~-3%"=="..." set "CLEANUP_SPIN_ELL="
set "_has_ps=0"
if defined CLEANUP_DIR (
  where powershell >nul 2>nul
  if not errorlevel 1 set "_has_ps=1"
)
if "%_has_ps%"=="1" (
  set "CLEANUP_SPIN_DONE=%CLEANUP_DIR%\spin.done"
  set "CLEANUP_SPIN_PID=%CLEANUP_DIR%\spin.pid"
  set "CLEANUP_SPIN_LABEL=Đang tìm %_pos%/%_tot%: %_nm%"
  if exist "%CLEANUP_SPIN_DONE%" del /f /q "%CLEANUP_SPIN_DONE%" >nul 2>nul
  if exist "%CLEANUP_SPIN_PID%" del /f /q "%CLEANUP_SPIN_PID%" >nul 2>nul
  start "" /b powershell -NoProfile -NonInteractive -Command "$f=$env:CLEANUP_SPIN_DONE; $pf=$env:CLEANUP_SPIN_PID; $lbl=$env:CLEANUP_SPIN_LABEL; $ell=$env:CLEANUP_SPIN_ELL; $sp=@('|','/','-','\'); $i=0; Set-Content -LiteralPath $pf -Value $PID; $ppid=0; $parent=$null; $chkP=$false; try{ $ppid=[int](Get-CimInstance Win32_Process -Filter ('ProcessId='+$PID) -ErrorAction Stop).ParentProcessId }catch{}; if($ppid -gt 0){ $chkP=$true; try{ $parent=[Diagnostics.Process]::GetProcessById($ppid) }catch{ $parent=$null } }; $sw=[Diagnostics.Stopwatch]::StartNew(); $lastSec=-1; if(-not [Console]::IsOutputRedirected){ $w=0; try{ $w=[Console]::WindowWidth - 1 }catch{}; $line='  [|] ' + $lbl + $ell; if($w -gt 0 -and $line.Length -gt $w){ $line=$line.Substring(0, $w) }; [Console]::Write([string][char]13 + $line) }; while(-not (Test-Path -LiteralPath $f)){ if($chkP -and ($null -eq $parent -or $parent.HasExited)){ break }; if(-not [Console]::IsOutputRedirected){ $el=[int][Math]::Floor($sw.Elapsed.TotalSeconds); if($el -ge 10 -and $el -ne $lastSec){ $lastSec=$el; if($el -ge 60){ $et=[string][int][Math]::Floor($el/60)+':'+($el %% 60).ToString('00') } else { $et=$el.ToString()+'s' }; $w=0; try{ $w=[Console]::WindowWidth - 1 }catch{}; $line='  [' + $sp[$i %% 4] + '] ' + $lbl + $ell + ' (' + $et + ')'; if($w -gt 0 -and $line.Length -gt $w){ $line=$line.Substring(0, $w) }; [Console]::Write([string][char]13 + $line) } else { [Console]::Write([string][char]13 + '  [' + $sp[$i %% 4]) } }; Start-Sleep -Milliseconds 150; $i++ }; Remove-Item -LiteralPath $pf -ErrorAction SilentlyContinue"
) else (
  echo   [...] Đang tìm %_pos%/%_tot%: %_nm%%CLEANUP_SPIN_ELL%
)
if "%_sg%"=="2" call "%LIB%\group_system.bat" scan
if "%_sg%"=="3" call "%LIB%\group_ai.bat" scan
if "%_sg%"=="4" call "%LIB%\group_zero.bat" scan
if "%_sg%"=="5" call "%LIB%\group_packages.bat" scan
if "%_sg%"=="6" call "%LIB%\group_trash.bat" scan
if "%_sg%"=="8" call "%LIB%\group_large.bat" scan
if "%_sg%"=="9" call "%LIB%\group_browser.bat" scan
if "%_sg%"=="10" call "%LIB%\group_os_update.bat" scan
if "%_has_ps%"=="1" (
  type nul > "%CLEANUP_SPIN_DONE%" 2>nul
  powershell -NoProfile -NonInteractive -Command "$pf=$env:CLEANUP_SPIN_PID; $n=0; while(-not (Test-Path -LiteralPath $pf) -and $n -lt 20){ Start-Sleep -Milliseconds 100; $n++ }; if(Test-Path -LiteralPath $pf){ $spid=[int](Get-Content -LiteralPath $pf | Select-Object -First 1); try{ Wait-Process -Id $spid -Timeout 3 -ErrorAction Stop }catch{}; if(Get-Process -Id $spid -ErrorAction SilentlyContinue){ try{ Stop-Process -Id $spid -Force -ErrorAction Stop }catch{} } }; $done='  [✓] Đã tìm xong ' + $env:CLEANUP_SPIN_POS + '/' + $env:CLEANUP_SPIN_TOT + ': ' + $env:CLEANUP_SPIN_NM; $pad=[Math]::Max(0, $env:CLEANUP_SPIN_LABEL.Length + 24 - $done.Length); if(-not [Console]::IsOutputRedirected){ try{ $w=[Console]::WindowWidth - 1; if($w -gt 0){ $pad=[Math]::Min($pad, [Math]::Max(0, $w - $done.Length)) } }catch{} }; [Console]::Write([string][char]13 + $done + (' ' * $pad) + [Environment]::NewLine)" 2>nul
) else (
  echo   [✓] Đã tìm xong %_pos%/%_tot%: %_nm%
)
exit /b 0

:_scan_all
call :_scan_group_ui 2 1 5
call :_scan_group_ui 3 2 5
call :_scan_group_ui 4 3 5
call :_scan_group_ui 5 4 5
call :_scan_group_ui 6 5 5
call "%CLEANUP_COMMON%" :manifest_finalize
exit /b 0

:_scan_preview
call :_scan_group_ui 2 1 8
call :_scan_group_ui 3 2 8
call :_scan_group_ui 4 3 8
call :_scan_group_ui 5 4 8
call :_scan_group_ui 6 5 8
call :_scan_group_ui 9 6 8
call :_scan_group_ui 8 7 8
call :_scan_group_ui 10 8 8
call "%CLEANUP_COMMON%" :manifest_finalize
exit /b 0

:_scan_one
call :_scan_group_ui "%_g%" 1 1
call "%CLEANUP_COMMON%" :manifest_finalize
exit /b 0

:_group_name
if "%_g%"=="2" set "_nm=Log hệ thống, file tạm và danh sách mở gần đây"
if "%_g%"=="3" set "_nm=Ứng dụng AI: cache, log và đoạn chat cũ hơn %CLEANUP_AI_DAYS% ngày"
if "%_g%"=="4" set "_nm=File rỗng và thư mục trống"
if "%_g%"=="5" set "_nm=Cache của npm, Python, Go, Rust..."
if "%_g%"=="6" set "_nm=Thùng rác"
if "%_g%"=="8" set "_nm=Dữ liệu lớn"
if "%_g%"=="9" set "_nm=Cache trình duyệt"
if "%_g%"=="10" set "_nm=Bản cập nhật hệ điều hành"
exit /b 0

:_print_group
set "_g=%~1"
set "_pos=%~2"
set "_tot=%~3"
if not defined _pos set "_pos=1"
if not defined _tot set "_tot=1"
call :_group_name
set "_pg=%_g%"
set "_pn=%_nm%"
call "%CLEANUP_COMMON%" :manifest_group_total "%_pg%"
set "_gt=%CLEANUP_RESULT%"
call "%CLEANUP_COMMON%" :manifest_group_count "%_pg%"
set "_gc=%CLEANUP_COUNT%"
call "%CLEANUP_COMMON%" :format_bytes "%_gt%"
set "_gtf=%CLEANUP_RESULT%"
echo [%_pos%/%_tot%] %_pn%
set "_wrote_rep=0"
if not "%CLEANUP_REPORT_ACTIVE%"=="1" goto :_pg_no_write
call "%LIB%\report.bat" :write_group "%_pg%" "%_pn%"
if not errorlevel 1 set "_wrote_rep=1"
:_pg_no_write
if "%_wrote_rep%"=="0" call "%CLEANUP_COMMON%" :manifest_print_group "%_pg%"
if "%_pg%"=="6" goto :_pg_trash
echo   Có thể dọn: %_gtf% (%_gc% mục)
goto :_pg_detail
:_pg_trash
if not "%CLEANUP_TRASH_UNREADABLE%"=="1" goto :_pg_trash_ok
if "%_gt%"=="0" goto :_pg_trash_only_unr
echo   Có thể dọn: %_gtf% (%_gc% mục)
echo   Không đọc được thùng rác.
goto :_pg_trash_detail
:_pg_trash_only_unr
echo   Không đọc được thùng rác.
goto :_pg_trash_detail
:_pg_trash_ok
echo   Có thể dọn: %_gtf% (%_gc% mục)
:_pg_trash_detail
if not "%_wrote_rep%"=="1" goto :_pg_trash_notice
call "%LIB%\report.bat" :group_filename "%_pg%"
echo   Chi tiết: %CLEANUP_REPORT_FNAME%
:_pg_trash_notice
call "%LIB%\group_trash.bat" projects_notice
exit /b 0
:_pg_detail
if "%_pg%"=="3" (
  call "%LIB%\group_ai.bat" skipped_agents
  if exist "%USERPROFILE%\.local\share\opencode\opencode.db" echo   OpenCode: chưa hỗ trợ dọn chat trên Windows
  call "%LIB%\group_ai.bat" has_chats
  if not errorlevel 1 echo   Lưu ý: các đoạn chat cũ hơn %CLEANUP_AI_DAYS% ngày sẽ bị xóa vĩnh viễn.
)
if not "%_wrote_rep%"=="1" exit /b 0
call "%LIB%\report.bat" :group_filename "%_pg%"
echo   Chi tiết: %CLEANUP_REPORT_FNAME%
exit /b 0

:_print_report_saved
if not "%CLEANUP_REPORT_ANY_WRITTEN%"=="1" exit /b 0
if not defined CLEANUP_REPORT_RUN_DIR exit /b 0
echo Danh sách chi tiết đã lưu tại: "%CLEANUP_REPORT_RUN_DIR%"
exit /b 0

:_print_groups
call :_print_group 2 1 5
call :_print_group 3 2 5
call :_print_group 4 3 5
call :_print_group 5 4 5
call :_print_group 6 5 5
exit /b 0

:_print_preview_groups
call :_print_group 2 1 8
call :_print_group 3 2 8
call :_print_group 4 3 8
call :_print_group 5 4 8
call :_print_group 6 5 8
set "CLEANUP_PREVIEW_POS=6"
set "CLEANUP_PREVIEW_TOT=8"
echo [6/8] Cache trình duyệt
call "%LIB%\group_browser.bat" preview
set "CLEANUP_PREVIEW_G9_COUNT=%CLEANUP_BROWSER_COUNT%"
set "CLEANUP_PREVIEW_G9_BYTES=%CLEANUP_BROWSER_BYTES%"
set "CLEANUP_PREVIEW_POS=7"
set "CLEANUP_PREVIEW_TOT=8"
echo [7/8] Dữ liệu lớn
call "%LIB%\group_large.bat" preview
set "CLEANUP_PREVIEW_G8_COUNT=%CLEANUP_LARGE_COUNT%"
set "CLEANUP_PREVIEW_G8_BYTES=%CLEANUP_LARGE_BYTES%"
set "CLEANUP_PREVIEW_POS=8"
set "CLEANUP_PREVIEW_TOT=8"
echo [8/8] Bản cập nhật hệ điều hành
call "%LIB%\group_os_update.bat" preview
set "CLEANUP_PREVIEW_G10_COUNT=%CLEANUP_OSU_COUNT%"
exit /b 0

:_print_preview_summary
call "%CLEANUP_COMMON%" :manifest_total
set "_safe=%CLEANUP_RESULT%"
call :_add64 "%CLEANUP_PREVIEW_G9_BYTES%" "%CLEANUP_PREVIEW_G8_BYTES%"
set "_opt=%CLEANUP_RESULT%"
call :_add64 "%_safe%" "%_opt%"
set "_total=%CLEANUP_RESULT%"
set "CLEANUP_PREVIEW_SAFE_BYTES=%_safe%"
set "CLEANUP_PREVIEW_OPT_BYTES=%_opt%"
set "CLEANUP_PREVIEW_TOTAL_BYTES=%_total%"
call "%CLEANUP_COMMON%" :format_bytes "%_safe%"
set "_safef=%CLEANUP_RESULT%"
call "%CLEANUP_COMMON%" :format_bytes "%_opt%"
set "_optf=%CLEANUP_RESULT%"
call "%CLEANUP_COMMON%" :format_bytes "%_total%"
set "_totalf=%CLEANUP_RESULT%"
call "%CLEANUP_COMMON%" :format_bytes "%DISK_FREE_BYTES%"
set "_freef=%CLEANUP_RESULT%"
call :_add64 "%DISK_FREE_BYTES%" "%_total%"
set "_expected=%CLEANUP_RESULT%"
call "%CLEANUP_COMMON%" :format_bytes "%_expected%"
set "_expf=%CLEANUP_RESULT%"
echo Dọn được ở mục 3: %_safef%
echo Dọn riêng ở mục 9 và 10: %_optf%
echo Tổng dung lượng có thể giải phóng: %_totalf%
echo Ổ đĩa đang trống: %_freef%
echo Ước tính còn trống sau khi dọn: %_expf%
if "%CLEANUP_TRASH_UNREADABLE%"=="1" call "%CLEANUP_COMMON%" :print_permission_help
exit /b 0

:_print_summary
call "%CLEANUP_COMMON%" :manifest_total
set "_total=%CLEANUP_RESULT%"
call "%CLEANUP_COMMON%" :format_bytes "%_total%"
set "_totalf=%CLEANUP_RESULT%"
call "%CLEANUP_COMMON%" :format_bytes "%DISK_FREE_BYTES%"
set "_freef=%CLEANUP_RESULT%"
call :_add64 "%DISK_FREE_BYTES%" "%_total%"
set "_expected=%CLEANUP_RESULT%"
call "%CLEANUP_COMMON%" :format_bytes "%_expected%"
set "_expf=%CLEANUP_RESULT%"
echo Tổng dung lượng có thể giải phóng: %_totalf%
echo Ổ đĩa đang trống: %_freef%
echo Ước tính còn trống sau khi dọn: %_expf%
if "%CLEANUP_TRASH_UNREADABLE%"=="1" call "%CLEANUP_COMMON%" :print_permission_help
exit /b 0

:_print_excluded
echo Cache trình duyệt, dữ liệu lớn và bản cập nhật hệ điều hành được dọn riêng ở mục 9, 10, 11.
exit /b 0

:_add64
set "CLEANUP_PS_A=%~1"
set "CLEANUP_PS_B=%~2"
if not defined CLEANUP_PS_A set "CLEANUP_PS_A=0"
if not defined CLEANUP_PS_B set "CLEANUP_PS_B=0"
set "CLEANUP_RESULT=0"
if not defined CLEANUP_DIR exit /b 1
where powershell >nul 2>nul
if errorlevel 1 (
  echo [CẢNH BÁO] Không tìm thấy PowerShell - không tính được tổng 64-bit.
  exit /b 1
)
set "_out=%CLEANUP_DIR%\add64.tmp"
powershell -NoProfile -NonInteractive -Command "$a=[long]$env:CLEANUP_PS_A; $b=[long]$env:CLEANUP_PS_B; Write-Output ($a+$b).ToString([Globalization.CultureInfo]::InvariantCulture)" > "%_out%" 2>nul
if errorlevel 1 exit /b 1
for /f "usebackq delims=" %%A in ("%_out%") do set "CLEANUP_RESULT=%%A"
exit /b 0

:_confirm_all
call "%CLEANUP_COMMON%" :manifest_count
set "_cnt=%CLEANUP_COUNT%"
call "%CLEANUP_COMMON%" :manifest_total
set "_mt=%CLEANUP_RESULT%"
call "%CLEANUP_COMMON%" :format_bytes "%_mt%"
set "_mtf=%CLEANUP_RESULT%"
if "%CLEANUP_ELEVATED%"=="1" echo [!] ĐANG CHẠY BẰNG QUYỀN ROOT/ADMIN: sẽ quét cả hệ thống và mọi tài khoản trên máy.
call "%CLEANUP_COMMON%" :ask_confirm "Xóa vĩnh viễn %_cnt% mục (%_mtf%)? [y/N]: "
if "%CLEANUP_CONFIRMED%"=="1" goto :_confirm_all_yes
echo Đã hủy xóa.
exit /b 0
:_confirm_all_yes
call :_do_clean_all
exit /b 0

:_confirm_one
set "_cg=%~1"
call "%CLEANUP_COMMON%" :manifest_count
set "_cnt=%CLEANUP_COUNT%"
call "%CLEANUP_COMMON%" :manifest_total
set "_mt=%CLEANUP_RESULT%"
call "%CLEANUP_COMMON%" :format_bytes "%_mt%"
set "_mtf=%CLEANUP_RESULT%"
if "%CLEANUP_ELEVATED%"=="1" echo [!] ĐANG CHẠY BẰNG QUYỀN ROOT/ADMIN: sẽ quét cả hệ thống và mọi tài khoản trên máy.
call "%CLEANUP_COMMON%" :ask_confirm "Xóa vĩnh viễn %_cnt% mục (%_mtf%)? [y/N]: "
if "%CLEANUP_CONFIRMED%"=="1" goto :_confirm_one_yes
echo Đã hủy xóa.
exit /b 0
:_confirm_one_yes
call :_do_clean_one "%_cg%"
exit /b 0

:_do_clean_group_ui
set "_dg_ui=%~1"
set "_pos=%~2"
set "_tot=%~3"
if not defined _pos set "_pos=1"
if not defined _tot set "_tot=1"
set "_g=%_dg_ui%"
call :_group_name
set "_cell=..."
if "%_nm:~-3%"=="..." set "_cell="
echo Đang dọn %_pos%/%_tot%: %_nm%%_cell%
set "CLEANUP_DEL_COUNT=0"
set "CLEANUP_SKIP_COUNT=0"
set "CLEANUP_ERR_COUNT=0"
if "%CLEANUP_RESULT_ACTIVE%"=="1" (
  set "CLEANUP_MSG_LINE=[%_pos%/%_tot%] %_nm%"
  call "%LIB%\report.bat" :result_append
)
if "%_dg_ui%"=="2" call "%LIB%\group_system.bat" clean
if "%_dg_ui%"=="3" call "%LIB%\group_ai.bat" clean
if "%_dg_ui%"=="4" call "%LIB%\group_zero.bat" clean
if "%_dg_ui%"=="5" call "%LIB%\group_packages.bat" clean
if "%_dg_ui%"=="6" call "%LIB%\group_trash.bat" clean
echo   Đã xóa %CLEANUP_DEL_COUNT%, bỏ qua %CLEANUP_SKIP_COUNT%, lỗi %CLEANUP_ERR_COUNT%
exit /b 0

:_do_clean_all
if defined CLEANUP_FREED_FILE type nul > "%CLEANUP_FREED_FILE%" 2>nul
call "%LIB%\report.bat" :result_begin
call :_do_clean_group_ui 2 1 5
call :_do_clean_group_ui 3 2 5
call :_do_clean_group_ui 4 3 5
call :_do_clean_group_ui 5 4 5
call :_do_clean_group_ui 6 5 5
call :_finish_clean
exit /b 0

:_do_clean_one
set "_dg=%~1"
if defined CLEANUP_FREED_FILE type nul > "%CLEANUP_FREED_FILE%" 2>nul
call "%LIB%\report.bat" :result_begin
call :_do_clean_group_ui "%_dg%" 1 1
call :_finish_clean
exit /b 0

:_finish_clean
call "%CLEANUP_COMMON%" :sum_freed
set "_freed=%CLEANUP_RESULT%"
call "%CLEANUP_COMMON%" :format_bytes "%_freed%"
set "_freedf=%CLEANUP_RESULT%"
echo Đã giải phóng: %_freedf%
call "%LIB%\report.bat" :result_finish "%_freed%"
call "%LIB%\disk_info.bat" :refresh
call "%CLEANUP_COMMON%" :format_bytes "%DISK_FREE_BYTES%"
set "_freef=%CLEANUP_RESULT%"
echo Ổ đĩa đang trống: %_freef%
exit /b 0
