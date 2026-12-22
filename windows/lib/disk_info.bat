@echo off
rem disk_info.bat - lấy và hiển thị dung lượng ổ đĩa (Windows)

if not defined CLEANUP_COMMON set "CLEANUP_COMMON=%~dp0common.bat"
set "_CL=%~1"
if /i "%_CL%"==":refresh" (shift & goto :refresh)
if /i "%_CL%"==":print" (shift & goto :print)
echo Cách dùng: call "%~f0" :refresh hoặc :print
exit /b 2

:refresh
set "DISK_TOTAL_BYTES=0"
set "DISK_USED_BYTES=0"
set "DISK_FREE_BYTES=0"
where powershell >nul 2>nul
if not errorlevel 1 goto :refresh_ps
echo [CẢNH BÁO] Không tìm thấy PowerShell - không đọc được dung lượng ổ đĩa, đặt về 0.
exit /b 0
:refresh_ps
set "_out=%TEMP%\cleanup_disk_info.tmp"
if defined CLEANUP_DIR set "_out=%CLEANUP_DIR%\disk_info.tmp"
powershell -NoProfile -NonInteractive -Command "$p=$env:USERPROFILE; if([string]::IsNullOrEmpty($p)){$p='C:\'}; $root=[IO.Path]::GetPathRoot($p); if([string]::IsNullOrEmpty($root)){exit 1}; $d=New-Object System.IO.DriveInfo $root; Write-Output ($d.TotalSize.ToString([Globalization.CultureInfo]::InvariantCulture)+[char]9+($d.TotalSize-$d.AvailableFreeSpace).ToString([Globalization.CultureInfo]::InvariantCulture)+[char]9+$d.AvailableFreeSpace.ToString([Globalization.CultureInfo]::InvariantCulture))" > "%_out%" 2>nul
if errorlevel 1 goto :refresh_err
for /f "usebackq tokens=1,2,3 delims=	" %%A in ("%_out%") do (
  set "DISK_TOTAL_BYTES=%%A"
  set "DISK_USED_BYTES=%%B"
  set "DISK_FREE_BYTES=%%C"
)
exit /b 0
:refresh_err
set "DISK_TOTAL_BYTES=0"
set "DISK_USED_BYTES=0"
set "DISK_FREE_BYTES=0"
echo [CẢNH BÁO] Không đọc được dung lượng ổ đĩa, đặt về 0.
exit /b 0

:print
if not defined CLEANUP_COMMON set "CLEANUP_COMMON=%~dp0common.bat"
echo Dung lượng (ổ hệ thống):
call "%CLEANUP_COMMON%" :format_bytes "%DISK_TOTAL_BYTES%"
echo   Tổng cộng   : %CLEANUP_RESULT%
call "%CLEANUP_COMMON%" :format_bytes "%DISK_USED_BYTES%"
echo   Đã sử dụng  : %CLEANUP_RESULT%
call "%CLEANUP_COMMON%" :format_bytes "%DISK_FREE_BYTES%"
echo   Còn trống   : %CLEANUP_RESULT%
exit /b 0
