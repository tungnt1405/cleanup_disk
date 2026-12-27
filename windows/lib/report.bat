@echo off
rem report.bat - lưu và dọn dẹp báo cáo cho cleanup.bat (Windows)
rem Không thay đổi phạm vi biến vì các biến CLEANUP_REPORT_* phải giữ nguyên sau khi call.

if not defined CLEANUP_COMMON set "CLEANUP_COMMON=%~dp0common.bat"
set "_CL=%~1"
if /i "%_CL%"==":root" (shift & goto :root)
if /i "%_CL%"==":reset" (shift & goto :reset)
if /i "%_CL%"==":begin" (shift & goto :begin)
if /i "%_CL%"==":group_filename" (shift & goto :group_filename)
if /i "%_CL%"==":write_group" (shift & goto :write_group)
if /i "%_CL%"==":write_file" (shift & goto :write_file)
if /i "%_CL%"==":write_summary" (shift & goto :write_summary)
if /i "%_CL%"==":result_begin" (shift & goto :result_begin)
if /i "%_CL%"==":result_append" (shift & goto :result_append)
if /i "%_CL%"==":result_log" (shift & goto :result_log)
if /i "%_CL%"==":result_finish" (shift & goto :result_finish)
if /i "%_CL%"==":cleanup_menu" (shift & goto :cleanup_menu)
if /i "%_CL%"=="root" (shift & goto :root)
if /i "%_CL%"=="reset" (shift & goto :reset)
if /i "%_CL%"=="begin" (shift & goto :begin)
if /i "%_CL%"=="group_filename" (shift & goto :group_filename)
if /i "%_CL%"=="write_group" (shift & goto :write_group)
if /i "%_CL%"=="write_file" (shift & goto :write_file)
if /i "%_CL%"=="write_summary" (shift & goto :write_summary)
if /i "%_CL%"=="result_begin" (shift & goto :result_begin)
if /i "%_CL%"=="result_append" (shift & goto :result_append)
if /i "%_CL%"=="result_log" (shift & goto :result_log)
if /i "%_CL%"=="result_finish" (shift & goto :result_finish)
if /i "%_CL%"=="cleanup_menu" (shift & goto :cleanup_menu)
echo Cách dùng: call "%~f0" :label [args]
exit /b 2

:root
set "CLEANUP_REPORT_IS_CLONE=0"
set "CLEANUP_REPORT_ROOT="
set "_base=%SCRIPT_DIR%"
if not defined _base set "_base=%~dp0..\.."
if "%_base:~-1%"=="\" set "_base=%_base:~0,-1%"
if exist "%_base%\.git" goto :root_clone
if defined LOCALAPPDATA goto :root_curl
exit /b 1
:root_clone
set "CLEANUP_REPORT_IS_CLONE=1"
set "CLEANUP_REPORT_ROOT=%_base%\tmp"
exit /b 0
:root_curl
set "CLEANUP_REPORT_ROOT=%LOCALAPPDATA%\cleanup-disk"
exit /b 0

:reset
set "CLEANUP_REPORT_ACTIVE=0"
set "CLEANUP_REPORT_ANY_WRITTEN=0"
set "CLEANUP_REPORT_RUN_DIR="
set "CLEANUP_REPORT_WARNED=0"
set "CLEANUP_RESULT_ACTIVE=0"
set "CLEANUP_RESULT_FILE="
set "CLEANUP_RESULT_INCOMPLETE=0"
set "CLEANUP_RESULT_WARNED=0"
set "CLEANUP_REPORT_TS="
exit /b 0

:begin
call :reset
call :root
if errorlevel 1 goto :begin_warn
if not defined CLEANUP_REPORT_ROOT goto :begin_warn
if not defined CLEANUP_DIR goto :begin_warn
where powershell >nul 2>nul
if errorlevel 1 goto :begin_warn
set "_rout=%CLEANUP_DIR%\report_begin.tmp"
if exist "%_rout%" del /f /q "%_rout%" >nul 2>nul
powershell -NoProfile -NonInteractive -Command "$root=$env:CLEANUP_REPORT_ROOT; if([string]::IsNullOrEmpty($root)){exit 1}; function EnsureParent($d){ if([string]::IsNullOrEmpty($d)){return $false}; $full=[IO.Path]::GetFullPath($d).TrimEnd([char]92); $drv=[IO.Path]::GetPathRoot($full); if([string]::IsNullOrEmpty($drv)){return $false}; $cur=$drv; $rel=$full.Substring($drv.Length); $segs=@($rel -split '\\' | Where-Object { $_ -ne '' }); foreach($s in $segs){ $cur=Join-Path $cur $s; if(Test-Path -LiteralPath $cur){ $it=Get-Item -Force -LiteralPath $cur -ErrorAction Stop; if(-not $it.PSIsContainer){return $false} } else { [void](New-Item -ItemType Directory -Path $cur -ErrorAction Stop) } }; return $true }; function EnsureLeaf($d){ if([string]::IsNullOrEmpty($d)){return $false}; $full=[IO.Path]::GetFullPath($d).TrimEnd([char]92); if(Test-Path -LiteralPath $full){ $it=Get-Item -Force -LiteralPath $full -ErrorAction Stop; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false}; if(-not $it.PSIsContainer){return $false}; return $true }; $par=[IO.Path]::GetDirectoryName($full); if(-not (EnsureParent $par)){return $false}; $ni=New-Item -ItemType Directory -Path $full -ErrorAction Stop; if(($ni.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false}; return $true }; try { if(-not (EnsureLeaf $root)){exit 1}; $now=Get-Date; $dStr=$now.ToString('yyyyMMdd',[Globalization.CultureInfo]::InvariantCulture); $tStr=$now.ToString('HHmmss',[Globalization.CultureInfo]::InvariantCulture); $tsDisp=$now.ToString('yyyy-MM-dd HH:mm:ss',[Globalization.CultureInfo]::InvariantCulture); $dDir=Join-Path $root $dStr; if(-not (EnsureLeaf $dDir)){exit 1}; $made=''; for($n=1; $n -le 9999; $n++){ $cand=Join-Path $dDir ($tStr + '-' + $n); if(Test-Path -LiteralPath $cand){continue}; try { [void](New-Item -ItemType Directory -Path $cand -ErrorAction Stop); $made=$cand; break } catch { if(Test-Path -LiteralPath $cand){continue}; throw } }; if($made -eq ''){exit 1}; Write-Output $made; Write-Output $tsDisp; exit 0 } catch { exit 1 }" > "%_rout%" 2>nul
if errorlevel 1 goto :begin_warn
set "_rdir="
set "_rts="
powershell -NoProfile -NonInteractive -Command "$f=$env:CLEANUP_DIR+'\report_begin.tmp'; $ls=@([IO.File]::ReadAllLines($f,[Text.Encoding]::UTF8)); if($ls.Count -ge 2){ Write-Output ('D='+$ls[0]); Write-Output ('T='+$ls[1]) }" > "%CLEANUP_DIR%\report_kv.tmp" 2>nul
if exist "%CLEANUP_DIR%\report_kv.tmp" (
  for /f "usebackq tokens=1,* delims==" %%A in ("%CLEANUP_DIR%\report_kv.tmp") do (
    if "%%A"=="D" set "_rdir=%%B"
    if "%%A"=="T" set "_rts=%%B"
  )
)
if not defined _rdir goto :begin_warn
set "CLEANUP_REPORT_RUN_DIR=%_rdir%"
set "CLEANUP_REPORT_TS=%_rts%"
set "CLEANUP_REPORT_ACTIVE=1"
exit /b 0
:begin_warn
set "CLEANUP_REPORT_ACTIVE=0"
set "CLEANUP_REPORT_WARNED=1"
echo Cảnh báo: không tạo được thư mục báo cáo "%CLEANUP_REPORT_ROOT%"; sẽ hiển thị danh sách trực tiếp trên màn hình. 1>&2
exit /b 1

:group_filename
set "CLEANUP_REPORT_FNAME="
if "%~1"=="2" set "CLEANUP_REPORT_FNAME=1-he-thong.txt"
if "%~1"=="3" set "CLEANUP_REPORT_FNAME=2-ung-dung-ai.txt"
if "%~1"=="4" set "CLEANUP_REPORT_FNAME=3-file-0kb.txt"
if "%~1"=="5" set "CLEANUP_REPORT_FNAME=4-package-cache.txt"
if "%~1"=="6" set "CLEANUP_REPORT_FNAME=5-thung-rac.txt"
if "%~1"=="8" set "CLEANUP_REPORT_FNAME=du-lieu-lon.txt"
if "%~1"=="9" set "CLEANUP_REPORT_FNAME=cache-trinh-duyet.txt"
if "%~1"=="10" set "CLEANUP_REPORT_FNAME=cap-nhat-he-dieu-hanh.txt"
if not defined CLEANUP_REPORT_FNAME exit /b 1
exit /b 0

:write_group
if not "%CLEANUP_REPORT_ACTIVE%"=="1" exit /b 1
if not defined CLEANUP_REPORT_RUN_DIR exit /b 1
call :group_filename "%~1"
if errorlevel 1 exit /b 1
set "CLEANUP_PS_GROUP=%~1"
set "CLEANUP_PS_GNAME=%~2"
set "CLEANUP_PS_FPATH=%CLEANUP_REPORT_RUN_DIR%\%CLEANUP_REPORT_FNAME%"
where powershell >nul 2>nul
if errorlevel 1 goto :wg_fail
powershell -NoProfile -NonInteractive -Command "$fp=$env:CLEANUP_PS_FPATH; if(Test-Path -LiteralPath $fp){ $it=Get-Item -Force -LiteralPath $fp -ErrorAction Stop; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){exit 1} }; $enc=New-Object System.Text.UTF8Encoding($false); $crlf=[string]([char]13)+[string]([char]10); $grp=$env:CLEANUP_PS_GROUP; $unr=($grp -eq '6' -and $env:CLEANUP_TRASH_UNREADABLE -eq '1'); $skLines=New-Object Collections.ArrayList; if($grp -eq '3' -and $env:CLEANUP_DIR){ $sf=Join-Path $env:CLEANUP_DIR 'ai_skipped.txt'; $lbl=@{'claude'='Claude';'antigravity'='Antigravity';'copilot'='Copilot';'opencode'='OpenCode';'hermes'='Hermes';'codex'='Codex'}; if(Test-Path -LiteralPath $sf){ foreach($sln in [IO.File]::ReadAllLines($sf,[Text.Encoding]::UTF8)){ $sk=$sln.Trim().ToLowerInvariant(); if($sk -and $lbl.ContainsKey($sk)){ [void]$skLines.Add('  '+$lbl[$sk]+' đang mở, sẽ được bỏ qua') } } }; if($env:USERPROFILE -and (Test-Path -LiteralPath (Join-Path $env:USERPROFILE '.local\share\opencode\opencode.db'))){ [void]$skLines.Add('  OpenCode: chưa hỗ trợ dọn chat trên Windows') } }; $man=$env:CLEANUP_MANIFEST; $items=New-Object System.Collections.ArrayList; [long]$tot=0; if(Test-Path -LiteralPath $man){ foreach($ln in [IO.File]::ReadAllLines($man,[Text.Encoding]::UTF8)){ if([string]::IsNullOrEmpty($ln)){continue}; $f=$ln -split '\t',4; if($f.Count -lt 4){continue}; if($f[2] -ne $grp){continue}; [long]$sz=0; [void][long]::TryParse($f[0],[ref]$sz); $tot=$tot+$sz; $b=[double]$sz; $u=@('B','KB','MB','GB','TB'); $i=0; while($b -ge 1024 -and $i -lt 4){$b=$b/1024; $i++}; $s=$b.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture); $p=$f[3] -replace '[\x00-\x1F\x7F]','?'; [void]$items.Add('  '+$s+' '+$u[$i]+'  '+$p) } }; $tb=[double]$tot; $tu=@('B','KB','MB','GB','TB'); $ti=0; while($tb -ge 1024 -and $ti -lt 4){$tb=$tb/1024; $ti++}; $ts=$tb.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture)+' '+$tu[$ti]; $sb=New-Object System.Text.StringBuilder; [void]$sb.Append($env:CLEANUP_PS_GNAME+$crlf); [void]$sb.Append('Thời gian: '+$env:CLEANUP_REPORT_TS+$crlf); if($unr -and $items.Count -eq 0){ [void]$sb.Append($crlf+'Không đọc được thùng rác; có thể vẫn còn dữ liệu bên trong.'+$crlf); if($env:CLEANUP_ELEVATED -eq '1'){ [void]$sb.Append('Một số thư mục được hệ điều hành bảo vệ nên không đọc được, kể cả khi có quyền cao nhất.'+$crlf) } else { $sp=$env:CLEANUP_SCRIPT_PATH; if([string]::IsNullOrEmpty($sp)){ $sp='cleanup.bat' }; $sc=[char]34+$sp+[char]34; [int]$sd=7; if([int]::TryParse($env:CLEANUP_AI_DAYS,[ref]$sd) -and $sd -ge 1 -and $sd -le 3650 -and $sd -ne 7){ $sc=$sc+' --ai-days '+$sd }; [void]$sb.Append('Cách chạy với quyền Administrator để xem đầy đủ:'+$crlf+'  1. Thoát công cụ (chọn 12).'+$crlf+'  2. Bấm phím Windows, gõ cmd, bấm chuột phải vào Command Prompt rồi chọn Run as administrator (Chạy với tư cách quản trị viên).'+$crlf+'  3. Bấm Yes (Có) khi Windows hỏi.'+$crlf+'  4. Trong cửa sổ mới, chạy lệnh:'+$crlf+'     '+$sc+$crlf+'  5. Chọn lại mục vừa chạy.'+$crlf+'  Lưu ý: khi chạy bằng quyền Administrator, công cụ quét dữ liệu của mọi tài khoản trên máy. Hãy xem kỹ danh sách trước khi xóa.'+$crlf) } } else { [void]$sb.Append('Số mục: '+$items.Count+$crlf); [void]$sb.Append('Tổng dung lượng: '+$ts+$crlf+$crlf); foreach($sl in $skLines){ [void]$sb.Append($sl+$crlf) }; if($items.Count -eq 0){ if($skLines.Count -eq 0){ [void]$sb.Append('Không có mục nào.'+$crlf) } } else { if($unr){ [void]$sb.Append('Có thùng rác không đọc được; danh sách có thể thiếu.'+$crlf) }; foreach($x in $items){ [void]$sb.Append($x+$crlf) } } }; try { [IO.File]::WriteAllText($fp,$sb.ToString(),$enc); exit 0 } catch { if(Test-Path -LiteralPath $fp){ Remove-Item -LiteralPath $fp -Force -ErrorAction SilentlyContinue }; exit 1 }" >nul 2>nul
if errorlevel 1 goto :wg_fail
set "CLEANUP_REPORT_ANY_WRITTEN=1"
exit /b 0
:wg_fail
if "%CLEANUP_REPORT_WARNED%"=="1" exit /b 1
set "CLEANUP_REPORT_WARNED=1"
echo Cảnh báo: không ghi được file báo cáo "%CLEANUP_PS_FPATH%"; sẽ hiển thị danh sách trực tiếp trên màn hình. 1>&2
exit /b 1

:write_file
if not "%CLEANUP_REPORT_ACTIVE%"=="1" exit /b 1
if not defined CLEANUP_REPORT_RUN_DIR exit /b 1
set "CLEANUP_PS_FPATH=%CLEANUP_REPORT_RUN_DIR%\%~1"
where powershell >nul 2>nul
if errorlevel 1 goto :wf_fail
powershell -NoProfile -NonInteractive -Command "$fp=$env:CLEANUP_PS_FPATH; if(Test-Path -LiteralPath $fp){ $it=Get-Item -Force -LiteralPath $fp -ErrorAction Stop; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){exit 1} }; $enc=New-Object System.Text.UTF8Encoding($false); $crlf=[string]([char]13)+[string]([char]10); $sb=New-Object System.Text.StringBuilder; [void]$sb.Append($env:CLEANUP_PS_TITLE+$crlf); [void]$sb.Append('Thời gian: '+$env:CLEANUP_REPORT_TS+$crlf); if(-not [string]::IsNullOrEmpty($env:CLEANUP_PS_COUNT)){ [void]$sb.Append('Số mục: '+$env:CLEANUP_PS_COUNT+$crlf) }; if(-not [string]::IsNullOrEmpty($env:CLEANUP_PS_TOTAL)){ [void]$sb.Append('Tổng dung lượng: '+$env:CLEANUP_PS_TOTAL+$crlf) }; [void]$sb.Append($crlf); $bf=$env:CLEANUP_PS_BODY_FILE; if((-not [string]::IsNullOrEmpty($bf)) -and (Test-Path -LiteralPath $bf)){ foreach($ln in [IO.File]::ReadAllLines($bf,[Text.Encoding]::UTF8)){ [void]$sb.Append($ln+$crlf) } }; try { [IO.File]::WriteAllText($fp,$sb.ToString(),$enc); exit 0 } catch { if(Test-Path -LiteralPath $fp){ Remove-Item -LiteralPath $fp -Force -ErrorAction SilentlyContinue }; exit 1 }" >nul 2>nul
if errorlevel 1 goto :wf_fail
set "CLEANUP_REPORT_ANY_WRITTEN=1"
exit /b 0
:wf_fail
if "%CLEANUP_REPORT_WARNED%"=="1" exit /b 1
set "CLEANUP_REPORT_WARNED=1"
echo Cảnh báo: không ghi được file báo cáo "%CLEANUP_PS_FPATH%"; sẽ hiển thị danh sách trực tiếp trên màn hình. 1>&2
exit /b 1

:write_summary
if not "%CLEANUP_REPORT_ACTIVE%"=="1" exit /b 1
if not defined CLEANUP_REPORT_RUN_DIR exit /b 1
set "CLEANUP_PS_GROUPS=%~1"
set "CLEANUP_PS_FREE=%DISK_FREE_BYTES%"
set "CLEANUP_PS_FPATH=%CLEANUP_REPORT_RUN_DIR%\tong-ket.txt"
where powershell >nul 2>nul
if errorlevel 1 exit /b 1
powershell -NoProfile -NonInteractive -Command "$fp=$env:CLEANUP_PS_FPATH; if(Test-Path -LiteralPath $fp){ $it=Get-Item -Force -LiteralPath $fp -ErrorAction Stop; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){exit 1} }; $names=@{'2'='Log hệ thống, file tạm và danh sách mở gần đây'; '3'=('Ứng dụng AI: cache, log và đoạn chat cũ hơn '+$env:CLEANUP_AI_DAYS+' ngày'); '4'='File rỗng và thư mục trống'; '5'='Cache của npm, Python, Go, Rust...'; '6'='Thùng rác'; '8'='Dữ liệu lớn'; '9'='Cache trình duyệt'; '10'='Bản cập nhật hệ điều hành'}; $gMap=@{}; if(Test-Path -LiteralPath $env:CLEANUP_TOTALS){ foreach($ln in [IO.File]::ReadAllLines($env:CLEANUP_TOTALS,[Text.Encoding]::UTF8)){ $f=$ln -split '\t'; if($f.Count -ge 3){ $gMap[$f[0]]=@([long]$f[1],[int]$f[2]) } } }; function Fmt([long]$b){ if($b -lt 0){$b=0}; $d=[double]$b; $u=@('B','KB','MB','GB','TB'); $i=0; while($d -ge 1024 -and $i -lt 4){$d=$d/1024; $i++}; return ($d.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture)+' '+$u[$i]) }; $ext=($env:CLEANUP_PREVIEW_EXTENDED -eq '1'); $trashUnr=($env:CLEANUP_TRASH_UNREADABLE -eq '1'); $gs=@($env:CLEANUP_PS_GROUPS -split '\s+' | Where-Object { $_ -ne '' }); $crlf=[string]([char]13)+[string]([char]10); $sb=New-Object System.Text.StringBuilder; [void]$sb.Append('TỔNG KẾT BÁO CÁO QUÉT'+$crlf); [void]$sb.Append('Thời gian: '+$env:CLEANUP_REPORT_TS+$crlf+$crlf); $idx=0; foreach($g in $gs){ $idx++; $sz=0L; $cnt=0; $nm=$names[$g]; if($g -eq '10'){ [void][int]::TryParse($env:CLEANUP_PREVIEW_G10_COUNT,[ref]$cnt); [void]$sb.Append('['+$idx+'/'+$gs.Count+'] '+$nm+': '+$cnt+' mục (dung lượng không tính vào tổng)'+$crlf) } else { if($ext -and $g -eq '9'){ [void][long]::TryParse($env:CLEANUP_PREVIEW_G9_BYTES,[ref]$sz); [void][int]::TryParse($env:CLEANUP_PREVIEW_G9_COUNT,[ref]$cnt) } elseif($ext -and $g -eq '8'){ [void][long]::TryParse($env:CLEANUP_PREVIEW_G8_BYTES,[ref]$sz); [void][int]::TryParse($env:CLEANUP_PREVIEW_G8_COUNT,[ref]$cnt) } elseif($gMap.ContainsKey($g)){ $sz=$gMap[$g][0]; $cnt=$gMap[$g][1] }; if($g -eq '6' -and $trashUnr -and $cnt -eq 0){ [void]$sb.Append('['+$idx+'/'+$gs.Count+'] '+$nm+': không đọc được'+$crlf) } elseif($g -eq '6' -and $trashUnr){ [void]$sb.Append('['+$idx+'/'+$gs.Count+'] '+$nm+': '+(Fmt $sz)+' ('+$cnt+' mục, có phần không đọc được)'+$crlf) } else { [void]$sb.Append('['+$idx+'/'+$gs.Count+'] '+$nm+': '+(Fmt $sz)+' ('+$cnt+' mục)'+$crlf) } } }; $tot=0L; if($gMap.ContainsKey('0')){ $tot=$gMap['0'][0] }; $free=0L; [void][long]::TryParse($env:CLEANUP_PS_FREE,[ref]$free); [void]$sb.Append($crlf); if($ext){ $safe=0L; [void][long]::TryParse($env:CLEANUP_PREVIEW_SAFE_BYTES,[ref]$safe); $opt=0L; [void][long]::TryParse($env:CLEANUP_PREVIEW_OPT_BYTES,[ref]$opt); $tot=$safe+$opt; [void]$sb.Append('Dọn được ở mục 3: '+(Fmt $safe)+$crlf); [void]$sb.Append('Dọn riêng ở mục 9 và 10: '+(Fmt $opt)+$crlf) }; [void]$sb.Append('Tổng dung lượng có thể giải phóng: '+(Fmt $tot)+$crlf); [void]$sb.Append('Ổ đĩa đang trống: '+(Fmt $free)+$crlf); [void]$sb.Append('Ước tính còn trống sau khi dọn: '+(Fmt ($free+$tot))+$crlf); $enc=New-Object System.Text.UTF8Encoding($false); try { [IO.File]::WriteAllText($fp,$sb.ToString(),$enc); exit 0 } catch { if(Test-Path -LiteralPath $fp){ Remove-Item -LiteralPath $fp -Force -ErrorAction SilentlyContinue }; exit 1 }" >nul 2>nul
if errorlevel 1 goto :ws_fail
exit /b 0
:ws_fail
if "%CLEANUP_REPORT_WARNED%"=="1" exit /b 1
set "CLEANUP_REPORT_WARNED=1"
echo Cảnh báo: không ghi được file tổng kết "%CLEANUP_PS_FPATH%". 1>&2
exit /b 1

:result_begin
set "CLEANUP_RESULT_ACTIVE=0"
set "CLEANUP_RESULT_FILE="
set "CLEANUP_RESULT_INCOMPLETE=0"
set "CLEANUP_RESULT_WARNED=0"
if not "%CLEANUP_REPORT_ACTIVE%"=="1" exit /b 1
if not defined CLEANUP_REPORT_RUN_DIR exit /b 1
set "CLEANUP_PS_FPATH=%CLEANUP_REPORT_RUN_DIR%\ket-qua-xoa.txt"
set "CLEANUP_PS_MODE=%~1"
where powershell >nul 2>nul
if errorlevel 1 exit /b 1
if /i "%CLEANUP_PS_MODE%"=="append" if exist "%CLEANUP_PS_FPATH%" goto :rb_append
powershell -NoProfile -NonInteractive -Command "$fp=$env:CLEANUP_PS_FPATH; if(Test-Path -LiteralPath $fp){ $it=Get-Item -Force -LiteralPath $fp -ErrorAction Stop; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){exit 1} }; $enc=New-Object System.Text.UTF8Encoding($false); $crlf=[string]([char]13)+[string]([char]10); $txt='KẾT QUẢ XÓA'+$crlf+'Thời gian: '+$env:CLEANUP_REPORT_TS+$crlf+$crlf; try { [IO.File]::WriteAllText($fp,$txt,$enc); exit 0 } catch { if(Test-Path -LiteralPath $fp){ Remove-Item -LiteralPath $fp -Force -ErrorAction SilentlyContinue }; exit 1 }" >nul 2>nul
if errorlevel 1 goto :rb_fail
set "CLEANUP_RESULT_FILE=%CLEANUP_PS_FPATH%"
set "CLEANUP_RESULT_ACTIVE=1"
exit /b 0
:rb_append
powershell -NoProfile -NonInteractive -Command "$fp=$env:CLEANUP_PS_FPATH; $it=Get-Item -Force -LiteralPath $fp -ErrorAction Stop; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){exit 1}; $enc=New-Object System.Text.UTF8Encoding($false); $crlf=[string]([char]13)+[string]([char]10); try { [IO.File]::AppendAllText($fp,$crlf,$enc); exit 0 } catch { exit 1 }" >nul 2>nul
if errorlevel 1 goto :rb_fail
set "CLEANUP_RESULT_FILE=%CLEANUP_PS_FPATH%"
set "CLEANUP_RESULT_ACTIVE=1"
exit /b 0
:rb_fail
set "CLEANUP_RESULT_WARNED=1"
echo Cảnh báo: không ghi được file kết quả xóa "%CLEANUP_PS_FPATH%"; sẽ in trực tiếp trên màn hình. 1>&2
exit /b 1

:result_append
if not "%CLEANUP_RESULT_ACTIVE%"=="1" exit /b 1
if not defined CLEANUP_RESULT_FILE exit /b 1
set "CLEANUP_PS_FPATH=%CLEANUP_RESULT_FILE%"
powershell -NoProfile -NonInteractive -Command "$fp=$env:CLEANUP_PS_FPATH; $enc=New-Object System.Text.UTF8Encoding($false); $crlf=[string]([char]13)+[string]([char]10); $line=$env:CLEANUP_MSG_LINE; [IO.File]::AppendAllText($fp,$line+$crlf,$enc); exit 0" >nul 2>nul
if errorlevel 1 goto :ra_fail
exit /b 0
:ra_fail
set "CLEANUP_RESULT_ACTIVE=0"
set "CLEANUP_RESULT_INCOMPLETE=1"
if "%CLEANUP_RESULT_WARNED%"=="1" exit /b 1
set "CLEANUP_RESULT_WARNED=1"
echo Cảnh báo: không ghi được file kết quả xóa "%CLEANUP_RESULT_FILE%"; các dòng còn lại sẽ in trực tiếp trên màn hình. 1>&2
exit /b 1

:result_log
if not "%CLEANUP_RESULT_ACTIVE%"=="1" goto :rl_screen
if not defined CLEANUP_RESULT_FILE goto :rl_screen
call :result_append
if not errorlevel 1 exit /b 0
:rl_screen
where powershell >nul 2>nul
if errorlevel 1 goto :rl_raw
powershell -NoProfile -NonInteractive -Command "Write-Output ($env:CLEANUP_MSG_LINE -replace '[\x00-\x1F\x7F]','?')" 2>nul
exit /b 0
:rl_raw
echo %CLEANUP_MSG_LINE%
exit /b 0

:result_finish
if not defined CLEANUP_RESULT_FILE goto :rf_reset
if "%CLEANUP_RESULT_INCOMPLETE%"=="1" goto :rf_incomplete
if not "%CLEANUP_RESULT_ACTIVE%"=="1" goto :rf_reset
set "CLEANUP_PS_FPATH=%CLEANUP_RESULT_FILE%"
set "CLEANUP_PS_FREED=%~1"
powershell -NoProfile -NonInteractive -Command "$fp=$env:CLEANUP_PS_FPATH; $b=0L; [void][long]::TryParse($env:CLEANUP_PS_FREED,[ref]$b); if($b -lt 0){$b=0}; $d=[double]$b; $u=@('B','KB','MB','GB','TB'); $i=0; while($d -ge 1024 -and $i -lt 4){$d=$d/1024; $i++}; $fs=$d.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture)+' '+$u[$i]; $enc=New-Object System.Text.UTF8Encoding($false); $crlf=[string]([char]13)+[string]([char]10); [IO.File]::AppendAllText($fp,$crlf+'Đã giải phóng: '+$fs+$crlf,$enc); exit 0" >nul 2>nul
if errorlevel 1 goto :rf_incomplete
echo Kết quả xóa đã lưu tại: "%CLEANUP_RESULT_FILE%"
goto :rf_reset
:rf_incomplete
echo Kết quả xóa đã lưu tại: "%CLEANUP_RESULT_FILE%" (không đầy đủ)
:rf_reset
set "CLEANUP_RESULT_ACTIVE=0"
set "CLEANUP_RESULT_FILE="
set "CLEANUP_RESULT_INCOMPLETE=0"
exit /b 0

:cleanup_menu
call :root
if errorlevel 1 goto :cm_none
if not defined CLEANUP_DIR exit /b 1
where powershell >nul 2>nul
if errorlevel 1 goto :cm_nops
set "_cout=%CLEANUP_DIR%\report_scan.tmp"
if exist "%_cout%" del /f /q "%_cout%" >nul 2>nul
powershell -NoProfile -NonInteractive -Command "$root=$env:CLEANUP_REPORT_ROOT; $known=@('1-he-thong.txt','2-ung-dung-ai.txt','3-file-0kb.txt','4-package-cache.txt','5-thung-rac.txt','tong-ket.txt','ket-qua-xoa.txt','xem-thu-muc-lon.txt','cache-trinh-duyet.txt','du-lieu-lon.txt','cap-nhat-he-dieu-hanh.txt','du-an-trong-thung-rac.txt'); if([string]::IsNullOrEmpty($root) -or (-not (Test-Path -LiteralPath $root))){ Write-Output 'NONE'; exit 0 }; $ri=Get-Item -Force -LiteralPath $root -ErrorAction SilentlyContinue; if($null -eq $ri -or (-not $ri.PSIsContainer) -or (($ri.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)){ Write-Output 'NONE'; exit 0 }; $runs=0; [long]$bytes=0; $kept=0; foreach($dd in (Get-ChildItem -Force -LiteralPath $root -ErrorAction SilentlyContinue)){ if($dd.Name -notmatch '^\d{8}$'){continue}; if(($dd.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){ $kept++; continue }; if(-not $dd.PSIsContainer){continue}; foreach($rd in (Get-ChildItem -Force -LiteralPath $dd.FullName -ErrorAction SilentlyContinue)){ if($rd.Name -notmatch '^\d{6}-\d+$'){continue}; if(($rd.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){ $kept++; continue }; if(-not $rd.PSIsContainer){continue}; $hasKnown=$false; $ec=0; foreach($en in (Get-ChildItem -Force -LiteralPath $rd.FullName -ErrorAction SilentlyContinue)){ $ec++; if((-not $en.PSIsContainer) -and (($en.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) -and ($known -contains $en.Name)){ $hasKnown=$true; $bytes=$bytes+$en.Length } }; if($hasKnown -or ($ec -eq 0)){ $runs++ } } }; if($runs -eq 0){ Write-Output 'NONE'; exit 0 }; Write-Output ('OK='+$runs+'|'+$bytes+'|'+$kept); exit 0" > "%_cout%" 2>nul
if errorlevel 1 goto :cm_none
set "_rc_line="
for /f "usebackq delims=" %%A in ("%_cout%") do set "_rc_line=%%A"
if not defined _rc_line goto :cm_none
if /i "%_rc_line%"=="NONE" goto :cm_none
set "_rc_cnt=0"
set "_rc_bytes=0"
set "_rc_kept=0"
for /f "tokens=1,2,3 delims=|" %%A in ("%_rc_line:~3%") do (
  set "_rc_cnt=%%A"
  set "_rc_bytes=%%B"
  set "_rc_kept=%%C"
)
call "%CLEANUP_COMMON%" :format_bytes "%_rc_bytes%"
set "_rc_fmt=%CLEANUP_RESULT%"
echo Thư mục báo cáo: "%CLEANUP_REPORT_ROOT%"
echo Số báo cáo: %_rc_cnt%
echo Tổng dung lượng báo cáo: %_rc_fmt%
if not "%_rc_kept%"=="0" echo Bỏ qua %_rc_kept% mục là liên kết hoặc không hợp lệ.
call "%CLEANUP_COMMON%" :ask_confirm "Xóa %_rc_cnt% báo cáo (%_rc_fmt%)? [y/N]: "
if not "%CLEANUP_CONFIRMED%"=="1" goto :cm_cancel
powershell -NoProfile -NonInteractive -Command "$root=$env:CLEANUP_REPORT_ROOT; $isClone=($env:CLEANUP_REPORT_IS_CLONE -eq '1'); $known=@('1-he-thong.txt','2-ung-dung-ai.txt','3-file-0kb.txt','4-package-cache.txt','5-thung-rac.txt','tong-ket.txt','ket-qua-xoa.txt','xem-thu-muc-lon.txt','cache-trinh-duyet.txt','du-lieu-lon.txt','cap-nhat-he-dieu-hanh.txt','du-an-trong-thung-rac.txt'); $removed=0; [long]$freed=0; foreach($dd in (Get-ChildItem -Force -LiteralPath $root -ErrorAction SilentlyContinue)){ if($dd.Name -notmatch '^\d{8}$'){continue}; if(($dd.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){ Write-Output ('  [GIỮ LẠI] '+$dd.FullName+' (reparse point)'); continue }; if(-not $dd.PSIsContainer){continue}; foreach($rd in (Get-ChildItem -Force -LiteralPath $dd.FullName -ErrorAction SilentlyContinue)){ if($rd.Name -notmatch '^\d{6}-\d+$'){continue}; if(($rd.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){ Write-Output ('  [GIỮ LẠI] '+$rd.FullName+' (reparse point)'); continue }; if(-not $rd.PSIsContainer){continue}; $rKept=$false; foreach($en in (Get-ChildItem -Force -LiteralPath $rd.FullName -ErrorAction SilentlyContinue)){ if((-not $en.PSIsContainer) -and (($en.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) -and ($known -contains $en.Name)){ $sz=$en.Length; try { [IO.File]::Delete($en.FullName); $freed=$freed+$sz } catch { Write-Output ('  [LỖI] Không xóa được '+$en.FullName); $rKept=$true } } else { Write-Output ('  [GIỮ LẠI] '+$en.FullName); $rKept=$true } }; if(-not $rKept){ try { [IO.Directory]::Delete($rd.FullName, $false); $removed++ } catch { Write-Output ('  [GIỮ LẠI] '+$rd.FullName+' (không rỗng)') } } else { Write-Output ('  [GIỮ LẠI] '+$rd.FullName+' (còn file khác)') } }; try { [IO.Directory]::Delete($dd.FullName, $false) } catch { } }; if(-not $isClone){ try { [IO.Directory]::Delete($root, $false) } catch { } }; $d=[double]$freed; $u=@('B','KB','MB','GB','TB'); $i=0; while($d -ge 1024 -and $i -lt 4){$d=$d/1024; $i++}; $fs=$d.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture)+' '+$u[$i]; Write-Output ('Đã xóa '+$removed+' báo cáo, giải phóng '+$fs+'.')"
exit /b 0
:cm_none
echo Chưa có báo cáo nào.
exit /b 0
:cm_nops
echo [CẢNH BÁO] Không tìm thấy PowerShell - không thể dọn báo cáo.
exit /b 1
:cm_cancel
echo Đã hủy xóa báo cáo.
exit /b 0
