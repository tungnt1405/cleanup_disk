@echo off
chcp 65001 >nul
setlocal EnableExtensions DisableDelayedExpansion

set "SCRIPT_DIR=%~dp0"
set "LIB=%SCRIPT_DIR%windows\lib"
set "CLEANUP_COMMON=%LIB%\common.bat"
set "EXIT_CODE=0"

call "%LIB%\common.bat" :init
if errorlevel 1 goto :exit_fail
call "%LIB%\common.bat" :detect_elevated

:menu
echo ============================================================
echo   DỌN DẸP Ổ ĐĨA - DISK CLEANUP
echo ============================================================
if "%CLEANUP_ELEVATED%"=="1" echo [!] ĐANG CHẠY QUYỀN ROOT/ADMIN - quét sâu hệ thống và tất cả user local.
echo Hệ điều hành : Windows
echo Thư mục nhà : "%USERPROFILE%"
call "%LIB%\disk_info.bat" :refresh
call "%LIB%\disk_info.bat" :print
echo ------------------------------------------------------------
echo MENU CHÍNH
echo   0. Kiểm tra danh sách có thể dọn dẹp
echo   1. Kiểm tra và dọn dẹp dung lượng
echo   2. Chỉ dọn dẹp log hệ thống, file tạm, file mở gần nhất
echo   3. Chỉ dọn dẹp cache ứng dụng AI (Claude, Antigravity, Copilot, OpenCode, Hermes, Codex; chỉ xóa session ^> 30 ngày)
echo   4. Chỉ dọn dẹp thư mục và file thừa (0 KB)
echo   5. Chỉ dọn dẹp package cache (npm, Python, Go, Rust, ...)
echo   6. Chỉ dọn dẹp thùng rác
echo   8. Tìm dữ liệu lớn và chọn từng mục để xóa
echo   9. Phân tích dung lượng thư mục (chỉ xem, không xóa)
echo   7. Thoát ứng dụng (Q - quit)
echo ------------------------------------------------------------
set "CHOICE="
set /p "CHOICE=Chọn [0-9]: "
if not defined CHOICE goto :invalid
if /i "%CHOICE%"=="q" goto :clean_exit
if "%CHOICE%"=="0" goto :do_zero
if "%CHOICE%"=="1" goto :do_all
if "%CHOICE%"=="2" goto :do_two
if "%CHOICE%"=="3" goto :do_three
if "%CHOICE%"=="4" goto :do_four
if "%CHOICE%"=="5" goto :do_five
if "%CHOICE%"=="6" goto :do_six
if "%CHOICE%"=="8" goto :do_eight
if "%CHOICE%"=="9" goto :do_nine
if "%CHOICE%"=="7" goto :clean_exit
goto :invalid

:invalid
echo Lựa chọn không hợp lệ.
goto :menu

:do_zero
call :_reset
call :_scan_all
call :_print_groups
call :_print_summary
call "%CLEANUP_COMMON%" :wait_enter
goto :menu

:do_all
call :_reset
call :_scan_all
call :_print_groups
call :_print_summary
call :_confirm_all
call "%CLEANUP_COMMON%" :wait_enter
goto :menu

:do_two
set "_g=2"
goto :do_one

:do_three
set "_g=3"
goto :do_one

:do_four
set "_g=4"
goto :do_one

:do_five
set "_g=5"
goto :do_one

:do_six
set "_g=6"
goto :do_one

:do_eight
call :_reset
call "%LIB%\group_large.bat" menu
call "%CLEANUP_COMMON%" :wait_enter
goto :menu

:do_nine
call "%LIB%\disk_usage.bat" report
call "%CLEANUP_COMMON%" :wait_enter
goto :menu

:do_one
call :_reset
call :_scan_one
call :_print_group "%_g%" 1 1
call :_print_summary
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
exit /b %EXIT_CODE%

:_reset
if defined CLEANUP_MANIFEST type nul > "%CLEANUP_MANIFEST%" 2>nul
if defined CLEANUP_PATHS type nul > "%CLEANUP_PATHS%" 2>nul
if defined CLEANUP_FREED_FILE type nul > "%CLEANUP_FREED_FILE%" 2>nul
if defined CLEANUP_TOTALS type nul > "%CLEANUP_TOTALS%" 2>nul
set "CLEANUP_MANIFEST_COUNT=0"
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
set "_has_ps=0"
if defined CLEANUP_DIR (
  where powershell >nul 2>nul
  if not errorlevel 1 set "_has_ps=1"
)
if "%_has_ps%"=="1" (
  set "CLEANUP_SPIN_DONE=%CLEANUP_DIR%\spin.done"
  set "CLEANUP_SPIN_PID=%CLEANUP_DIR%\spin.pid"
  set "CLEANUP_SPIN_LABEL=Đang quét %_pos%/%_tot%: %_nm%"
  if exist "%CLEANUP_SPIN_DONE%" del /f /q "%CLEANUP_SPIN_DONE%" >nul 2>nul
  if exist "%CLEANUP_SPIN_PID%" del /f /q "%CLEANUP_SPIN_PID%" >nul 2>nul
  start "" /b powershell -NoProfile -NonInteractive -Command "$f=$env:CLEANUP_SPIN_DONE; $pf=$env:CLEANUP_SPIN_PID; $lbl=$env:CLEANUP_SPIN_LABEL; $sp=@('|','/','-','\'); $i=0; Set-Content -LiteralPath $pf -Value $PID; $t0=Get-Date; while(-not (Test-Path -LiteralPath $f) -and ((Get-Date)-$t0).TotalSeconds -lt 600){ if(-not [Console]::IsOutputRedirected){ [Console]::Write([string][char]13 + '  [' + $sp[$i % 4] + '] ' + $lbl + '...') }; Start-Sleep -Milliseconds 150; $i++ }; Remove-Item -LiteralPath $pf -ErrorAction SilentlyContinue"
) else (
  echo   [...] Đang quét %_pos%/%_tot%: %_nm%...
)
if "%_sg%"=="2" call "%LIB%\group_system.bat" scan
if "%_sg%"=="3" call "%LIB%\group_ai.bat" scan
if "%_sg%"=="4" call "%LIB%\group_zero.bat" scan
if "%_sg%"=="5" call "%LIB%\group_packages.bat" scan
if "%_sg%"=="6" call "%LIB%\group_trash.bat" scan
if "%_has_ps%"=="1" (
  type nul > "%CLEANUP_SPIN_DONE%" 2>nul
  powershell -NoProfile -NonInteractive -Command "$pf=$env:CLEANUP_SPIN_PID; $n=0; while(-not (Test-Path -LiteralPath $pf) -and $n -lt 20){ Start-Sleep -Milliseconds 100; $n++ }; if(Test-Path -LiteralPath $pf){ $spid=[int](Get-Content -LiteralPath $pf | Select-Object -First 1); try{ Wait-Process -Id $spid -Timeout 3 -ErrorAction Stop }catch{}; if(Get-Process -Id $spid -ErrorAction SilentlyContinue){ try{ Stop-Process -Id $spid -Force -ErrorAction Stop }catch{} } }; $done='  [✓] Đã quét ' + $env:CLEANUP_SPIN_POS + '/' + $env:CLEANUP_SPIN_TOT + ': ' + $env:CLEANUP_SPIN_NM; $pad=[Math]::Max(0, $env:CLEANUP_SPIN_LABEL.Length + 12 - $done.Length); [Console]::Write([string][char]13 + $done + (' ' * $pad) + [Environment]::NewLine)" 2>nul
) else (
  echo   [✓] Đã quét %_pos%/%_tot%: %_nm%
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

:_scan_one
call :_scan_group_ui "%_g%" 1 1
call "%CLEANUP_COMMON%" :manifest_finalize
exit /b 0

:_group_name
if "%_g%"=="2" set "_nm=Log hệ thống, file tạm, file mở gần nhất và cache an toàn"
if "%_g%"=="3" set "_nm=Ứng dụng AI: Claude, Antigravity, Copilot, OpenCode, Hermes, Codex; chỉ xóa session quá 30 ngày"
if "%_g%"=="4" set "_nm=File và thư mục thừa 0 KB"
if "%_g%"=="5" set "_nm=Package cache: npm, Python, Go, Rust, ..."
if "%_g%"=="6" set "_nm=Thùng rác"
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
call "%CLEANUP_COMMON%" :format_bytes "%_gt%"
set "_gtf=%CLEANUP_RESULT%"
echo [%_pos%/%_tot%] %_pn%
call "%CLEANUP_COMMON%" :manifest_print_group "%_pg%"
echo   Tổng phần %_pos%/%_tot%: %_gtf%
exit /b 0

:_print_groups
call :_print_group 2 1 5
call :_print_group 3 2 5
call :_print_group 4 3 5
call :_print_group 5 4 5
call :_print_group 6 5 5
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
echo Dung lượng còn trống hiện tại: %_freef%
echo Dung lượng còn trống dự kiến sau khi dọn: %_expf%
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
if "%CLEANUP_ELEVATED%"=="1" echo [!] ĐANG CHẠY QUYỀN ROOT/ADMIN - quét sâu hệ thống và tất cả user local.
call "%CLEANUP_COMMON%" :ask_confirm "Xóa %_cnt% mục (%_mtf%)? [y/N]: "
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
if "%CLEANUP_ELEVATED%"=="1" echo [!] ĐANG CHẠY QUYỀN ROOT/ADMIN - quét sâu hệ thống và tất cả user local.
call "%CLEANUP_COMMON%" :ask_confirm "Xóa %_cnt% mục (%_mtf%)? [y/N]: "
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
echo Đang dọn %_pos%/%_tot%: %_nm%...
if "%_dg_ui%"=="2" call "%LIB%\group_system.bat" clean
if "%_dg_ui%"=="3" call "%LIB%\group_ai.bat" clean
if "%_dg_ui%"=="4" call "%LIB%\group_zero.bat" clean
if "%_dg_ui%"=="5" call "%LIB%\group_packages.bat" clean
if "%_dg_ui%"=="6" call "%LIB%\group_trash.bat" clean
exit /b 0

:_do_clean_all
if defined CLEANUP_FREED_FILE type nul > "%CLEANUP_FREED_FILE%" 2>nul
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
call :_do_clean_group_ui "%_dg%" 1 1
call :_finish_clean
exit /b 0

:_finish_clean
call "%CLEANUP_COMMON%" :sum_freed
set "_freed=%CLEANUP_RESULT%"
call "%CLEANUP_COMMON%" :format_bytes "%_freed%"
set "_freedf=%CLEANUP_RESULT%"
echo Đã giải phóng: %_freedf%
call "%LIB%\disk_info.bat" :refresh
call "%CLEANUP_COMMON%" :format_bytes "%DISK_FREE_BYTES%"
set "_freef=%CLEANUP_RESULT%"
echo Còn trống hiện tại: %_freef%
exit /b 0
