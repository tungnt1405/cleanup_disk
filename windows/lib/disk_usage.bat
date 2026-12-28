@echo off
rem disk_usage.bat - menu 2: phân tích dung lượng thư mục (chỉ xem, không xóa)

set "_A=%~1"
if "%_A:~0,1%"==":" set "_A=%_A:~1%"
if /i "%_A%"=="report" goto :report
if "%_A%"=="" goto :report
echo Cách dùng: call "%~f0" report
exit /b 2

:report
call "%~dp0report.bat" :reset
set "CLEANUP_SPIN_LABEL=Đang phân tích dung lượng thư mục"
set "CLEANUP_SPIN_DONE_LABEL=Đã phân tích xong dung lượng thư mục"
call "%~dp0common.bat" :spin_start
where powershell >nul 2>nul
if errorlevel 1 goto :report_stop_nops
if not defined CLEANUP_DIR goto :report_legacy
set "CLEANUP_DU_BODY=%CLEANUP_DIR%\disk_usage_body.tmp"
set "CLEANUP_DU_TOP3=%CLEANUP_DIR%\disk_usage_top3.tmp"
set "CLEANUP_DU_TOP10=%CLEANUP_DIR%\disk_usage_top10.tmp"
set "CLEANUP_DU_META=%CLEANUP_DIR%\disk_usage_meta.tmp"
if exist "%CLEANUP_DU_BODY%" del /f /q "%CLEANUP_DU_BODY%" >nul 2>nul
if exist "%CLEANUP_DU_TOP3%" del /f /q "%CLEANUP_DU_TOP3%" >nul 2>nul
if exist "%CLEANUP_DU_TOP10%" del /f /q "%CLEANUP_DU_TOP10%" >nul 2>nul
if exist "%CLEANUP_DU_META%" del /f /q "%CLEANUP_DU_META%" >nul 2>nul
powershell -NoProfile -NonInteractive -Command "$enc=New-Object System.Text.UTF8Encoding($false); $roots=@($env:USERPROFILE,$env:LOCALAPPDATA,$env:APPDATA,$env:ProgramData); $unreadable=$false; [long]$totBytes=0; $totCount=0; $body=New-Object System.Collections.ArrayList; $t3=New-Object System.Collections.ArrayList; $t10=New-Object System.Collections.ArrayList; function Fmt($b){ $d=[double]$b; $u=@('B','KB','MB','GB','TB'); $i=0; while($d -ge 1024 -and $i -lt 4){$d=$d/1024; $i++}; return ($d.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture)+' '+$u[$i]) }; function DirSize($p,$vol){ [long]$sum=0; $st=New-Object System.Collections.Stack; $st.Push($p); while($st.Count -gt 0){ $d=$st.Pop(); try { $kids=@(Get-ChildItem -Force -LiteralPath $d -ErrorAction Stop) } catch { $script:unreadable=$true; continue }; foreach($c in $kids){ if(($c.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; $cv=[IO.Path]::GetPathRoot($c.FullName); if($cv -ine $vol){continue}; if($c.PSIsContainer){ $st.Push($c.FullName) } else { $sum=$sum+$c.Length } } }; return $sum }; $seen=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); foreach($r in $roots){ if([string]::IsNullOrEmpty($r)){continue}; $ri=Get-Item -Force -LiteralPath $r -ErrorAction SilentlyContinue; if($null -eq $ri){continue}; if(-not $ri.PSIsContainer){continue}; if(($ri.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; $full=$ri.FullName.TrimEnd([char]92); if(-not $seen.Add($full)){continue}; $safeR=$full -replace '[\x00-\x1F\x7F]','?'; $hdr='[PHÂN TÍCH] '+$safeR; [void]$body.Add($hdr); [void]$t3.Add($hdr); [void]$t10.Add($hdr); $vol=[IO.Path]::GetPathRoot($full); try { $dirs=@(Get-ChildItem -Force -Directory -LiteralPath $full -ErrorAction Stop) } catch { $script:unreadable=$true; [void]$body.Add('  (không đọc được)'); [void]$t3.Add('  (không đọc được)'); [void]$t10.Add('  (không đọc được)'); continue }; $list=New-Object System.Collections.ArrayList; foreach($d in $dirs){ if(($d.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; $dv=[IO.Path]::GetPathRoot($d.FullName); if($dv -ine $vol){continue}; $sz=DirSize $d.FullName $vol; $totBytes=$totBytes+$sz; $totCount++; [void]$list.Add([pscustomobject]@{Size=$sz;Path=$d.FullName}) }; $sorted=@($list | Sort-Object -Property Size -Descending); if($sorted.Count -eq 0){ [void]$body.Add('  (không có thư mục con)'); [void]$t3.Add('  (không có thư mục con)'); [void]$t10.Add('  (không có thư mục con)') } else { $idx=0; foreach($t in $sorted){ $safeP=$t.Path -replace '[\x00-\x1F\x7F]','?'; $ln='  '+(Fmt $t.Size)+'  '+$safeP; [void]$body.Add($ln); if($idx -lt 3){ [void]$t3.Add($ln) }; if($idx -lt 10){ [void]$t10.Add($ln) }; $idx++ } } }; if($unreadable){ [void]$body.Add('Một số thư mục không đọc được vì chưa đủ quyền, nên dung lượng có thể thấp hơn thực tế.'); if($env:CLEANUP_ELEVATED -eq '1'){ [void]$body.Add('Một số thư mục được hệ điều hành bảo vệ nên không đọc được, kể cả khi có quyền cao nhất.') } else { $sp=$env:CLEANUP_SCRIPT_PATH; if([string]::IsNullOrEmpty($sp)){ $sp='cleanup.bat' }; $sc=[char]34+$sp+[char]34; [int]$sd=7; if([int]::TryParse($env:CLEANUP_AI_DAYS,[ref]$sd) -and $sd -ge 1 -and $sd -le 3650 -and $sd -ne 7){ $sc=$sc+' --ai-days '+$sd }; [void]$body.Add('Cách chạy với quyền Administrator để xem đầy đủ:'); [void]$body.Add('  1. Thoát công cụ (chọn 12).'); [void]$body.Add('  2. Bấm phím Windows, gõ cmd, bấm chuột phải vào Command Prompt rồi chọn Run as administrator (Chạy với tư cách quản trị viên).'); [void]$body.Add('  3. Bấm Yes (Có) khi Windows hỏi.'); [void]$body.Add('  4. Trong cửa sổ mới, chạy lệnh:'); [void]$body.Add('     '+$sc); [void]$body.Add('  5. Chọn lại mục vừa chạy.'); [void]$body.Add('  Lưu ý: khi chạy bằng quyền Administrator, công cụ quét dữ liệu của mọi tài khoản trên máy. Hãy xem kỹ danh sách trước khi xóa.') } }; $crlf=[string]([char]13)+[string]([char]10); [IO.File]::WriteAllText($env:CLEANUP_DU_BODY,($body -join $crlf),$enc); [IO.File]::WriteAllText($env:CLEANUP_DU_TOP3,($t3 -join $crlf),$enc); [IO.File]::WriteAllText($env:CLEANUP_DU_TOP10,($t10 -join $crlf),$enc); $unrStr='0'; if($unreadable){ $unrStr='1' }; [IO.File]::WriteAllText($env:CLEANUP_DU_META,($totCount.ToString()+'|'+$totBytes.ToString([Globalization.CultureInfo]::InvariantCulture)+'|'+$unrStr),$enc); exit 0"
set "_du_scan_rc=%errorlevel%"
call "%~dp0common.bat" :spin_stop
if not "%_du_scan_rc%"=="0" goto :report_nops
set "_du_cnt=0"
set "_du_bytes=0"
set "_du_unr=0"
if exist "%CLEANUP_DU_META%" for /f "usebackq tokens=1,2,3 delims=|" %%A in ("%CLEANUP_DU_META%") do (
  set "_du_cnt=%%A"
  set "_du_bytes=%%B"
  set "_du_unr=%%C"
)
set "_du_wrote=0"
if "%_du_cnt%"=="0" if "%_du_unr%"=="0" goto :report_show
call "%~dp0report.bat" :begin
if errorlevel 1 goto :report_show
call "%~dp0common.bat" :format_bytes "%_du_bytes%"
set "CLEANUP_PS_TITLE=XEM THƯ MỤC CHIẾM NHIỀU DUNG LƯỢNG"
set "CLEANUP_PS_COUNT=%_du_cnt%"
set "CLEANUP_PS_TOTAL=%CLEANUP_RESULT%"
set "CLEANUP_PS_BODY_FILE=%CLEANUP_DU_BODY%"
call "%~dp0report.bat" :write_file "xem-thu-muc-lon.txt"
if not errorlevel 1 set "_du_wrote=1"
:report_show
if "%_du_wrote%"=="1" goto :report_show_top3
if exist "%CLEANUP_DU_TOP10%" powershell -NoProfile -NonInteractive -Command "foreach($ln in [IO.File]::ReadAllLines($env:CLEANUP_DU_TOP10,[Text.Encoding]::UTF8)){ Write-Output $ln }"
goto :report_warn
:report_show_top3
if exist "%CLEANUP_DU_TOP3%" powershell -NoProfile -NonInteractive -Command "foreach($ln in [IO.File]::ReadAllLines($env:CLEANUP_DU_TOP3,[Text.Encoding]::UTF8)){ Write-Output $ln }"
echo Danh sách chi tiết đã lưu tại: "%CLEANUP_REPORT_RUN_DIR%"
:report_warn
if "%_du_unr%"=="1" (
  echo Một số thư mục không đọc được vì chưa đủ quyền, nên dung lượng có thể thấp hơn thực tế.
  call "%~dp0common.bat" :print_permission_help
)
exit /b 0
:report_legacy
powershell -NoProfile -NonInteractive -Command "$roots=@($env:USERPROFILE,$env:LOCALAPPDATA,$env:APPDATA,$env:ProgramData); $unreadable=$false; function Fmt($b){ $d=[double]$b; $u=@('B','KB','MB','GB','TB'); $i=0; while($d -ge 1024 -and $i -lt 4){$d=$d/1024; $i++}; return ($d.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture)+' '+$u[$i]) }; function DirSize($p,$vol){ [long]$sum=0; $st=New-Object System.Collections.Stack; $st.Push($p); while($st.Count -gt 0){ $d=$st.Pop(); try { $kids=@(Get-ChildItem -Force -LiteralPath $d -ErrorAction Stop) } catch { $script:unreadable=$true; continue }; foreach($c in $kids){ if(($c.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; $cv=[IO.Path]::GetPathRoot($c.FullName); if($cv -ine $vol){continue}; if($c.PSIsContainer){ $st.Push($c.FullName) } else { $sum=$sum+$c.Length } } }; return $sum }; $seen=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); foreach($r in $roots){ if([string]::IsNullOrEmpty($r)){continue}; $ri=Get-Item -Force -LiteralPath $r -ErrorAction SilentlyContinue; if($null -eq $ri){continue}; if(-not $ri.PSIsContainer){continue}; if(($ri.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; $full=$ri.FullName.TrimEnd([char]92); if(-not $seen.Add($full)){continue}; $safeR=$full -replace '[\x00-\x1F\x7F]','?'; Write-Output ('[PHÂN TÍCH] '+$safeR); $vol=[IO.Path]::GetPathRoot($full); try { $dirs=@(Get-ChildItem -Force -Directory -LiteralPath $full -ErrorAction Stop) } catch { $script:unreadable=$true; Write-Output '  (không đọc được)'; continue }; $list=New-Object System.Collections.ArrayList; foreach($d in $dirs){ if(($d.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; $dv=[IO.Path]::GetPathRoot($d.FullName); if($dv -ine $vol){continue}; $sz=DirSize $d.FullName $vol; [void]$list.Add([pscustomobject]@{Size=$sz;Path=$d.FullName}) }; $top=@($list | Sort-Object -Property Size -Descending | Select-Object -First 10); if($top.Count -eq 0){ Write-Output '  (không có thư mục con)' } else { foreach($t in $top){ $safeP=$t.Path -replace '[\x00-\x1F\x7F]','?'; Write-Output ('  '+(Fmt $t.Size)+'  '+$safeP) } } }; if($unreadable){ Write-Output 'Một số thư mục không đọc được vì chưa đủ quyền, nên dung lượng có thể thấp hơn thực tế.' }"
set "_du_scan_rc=%errorlevel%"
call "%~dp0common.bat" :spin_stop
if not "%_du_scan_rc%"=="0" goto :report_nops
exit /b 0
:report_stop_nops
call "%~dp0common.bat" :spin_stop
:report_nops
echo [CẢNH BÁO] Không tìm thấy PowerShell - không thể phân tích dung lượng.
exit /b 0
