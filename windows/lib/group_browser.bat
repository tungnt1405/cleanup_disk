@echo off
rem group_browser.bat - menu 9 (id 9): cache trình duyệt, chỉ user hiện tại (Windows)

if not defined CLEANUP_COMMON set "CLEANUP_COMMON=%~dp0common.bat"
set "_A=%~1"
if "%_A:~0,1%"==":" set "_A=%_A:~1%"
if /i "%_A%"=="scan" goto :scan
if /i "%_A%"=="is_running" goto :is_running
if /i "%_A%"=="menu" goto :menu
echo Cách dùng: call "%~f0" scan hoặc is_running hoặc menu
exit /b 2

:scan
if not defined CLEANUP_DIR goto :scan_noinit
where powershell >nul 2>nul
if errorlevel 1 goto :scan_nops
set "CLEANUP_BROWSER_LIST=%CLEANUP_DIR%\browser_list.tsv"
if exist "%CLEANUP_BROWSER_LIST%" del /f /q "%CLEANUP_BROWSER_LIST%" >nul 2>nul
powershell -NoProfile -NonInteractive -Command "$out=$env:CLEANUP_BROWSER_LIST; $enc=New-Object System.Text.UTF8Encoding($false); $h=$env:USERPROFILE; if([string]::IsNullOrEmpty($h)){exit 0}; $L=$env:LOCALAPPDATA; if([string]::IsNullOrEmpty($L)){ $L=Join-Path $h 'AppData\Local' }; function NoRep($x){ $full=[IO.Path]::GetFullPath($x); $cur=[IO.Path]::GetPathRoot($full); if($cur -ieq $full){return $true}; $rel=$full.Substring($cur.Length); while($rel.StartsWith([char]92)){$rel=$rel.Substring(1)}; $c=$cur; foreach($seg in ($rel -split '\\')){ if($seg -eq ''){continue}; $c=Join-Path $c $seg; $it=Get-Item -Force -LiteralPath $c -ErrorAction SilentlyContinue; if($null -eq $it){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false} }; return $true }; function DirSize($p){ [long]$s=0; $st=New-Object System.Collections.Stack; $st.Push($p); while($st.Count -gt 0){ $d=$st.Pop(); foreach($c in (Get-ChildItem -Force -LiteralPath $d -ErrorAction SilentlyContinue)){ if(($c.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; if($c.PSIsContainer){ $st.Push($c.FullName) } else { $s=$s+$c.Length } } }; return $s }; $procs=$null; $procErr=$false; try { $procs=@(Get-Process -ErrorAction Stop | ForEach-Object { $_.ProcessName.ToLowerInvariant() }) } catch { $procErr=$true }; function IsRun($names){ if($procErr){return $true}; foreach($n in $names){ if($procs -contains $n.ToLowerInvariant()){return $true} }; return $false }; function ChromLeaves($base){ $res=New-Object System.Collections.ArrayList; $bi=Get-Item -Force -LiteralPath $base -ErrorAction SilentlyContinue; if($null -eq $bi -or (-not $bi.PSIsContainer) -or (-not (NoRep $bi.FullName))){ return $res }; foreach($pd in (Get-ChildItem -Force -Directory -LiteralPath $base -ErrorAction SilentlyContinue)){ if(-not (NoRep $pd.FullName)){continue}; foreach($n in @('Cache','Code Cache','GPUCache')){ $lp=Join-Path $pd.FullName $n; $li=Get-Item -Force -LiteralPath $lp -ErrorAction SilentlyContinue; if($null -ne $li -and $li.PSIsContainer -and (NoRep $li.FullName)){ [void]$res.Add($li.FullName) } } }; return $res }; function FfLeaves($base){ $res=New-Object System.Collections.ArrayList; $bi=Get-Item -Force -LiteralPath $base -ErrorAction SilentlyContinue; if($null -eq $bi -or (-not $bi.PSIsContainer) -or (-not (NoRep $bi.FullName))){ return $res }; foreach($pd in (Get-ChildItem -Force -Directory -LiteralPath $base -ErrorAction SilentlyContinue)){ if(-not (NoRep $pd.FullName)){continue}; $lp=Join-Path $pd.FullName 'cache2'; $li=Get-Item -Force -LiteralPath $lp -ErrorAction SilentlyContinue; if($null -ne $li -and $li.PSIsContainer -and (NoRep $li.FullName)){ [void]$res.Add($li.FullName) } }; return $res }; $defs=@(@{Id='chrome';Name='Google Chrome';Procs=@('chrome');Kind='chrom';Base=(Join-Path $L 'Google\Chrome\User Data')},@{Id='edge';Name='Microsoft Edge';Procs=@('msedge');Kind='chrom';Base=(Join-Path $L 'Microsoft\Edge\User Data')},@{Id='brave';Name='Brave';Procs=@('brave');Kind='chrom';Base=(Join-Path $L 'BraveSoftware\Brave-Browser\User Data')},@{Id='chromium';Name='Chromium';Procs=@('chromium');Kind='chrom';Base=(Join-Path $L 'Chromium\User Data')},@{Id='firefox';Name='Firefox';Procs=@('firefox');Kind='ff';Base=(Join-Path $L 'Mozilla\Firefox\Profiles')}); $crlf=[string]([char]13)+[string]([char]10); $tab=[string]([char]9); $sb=New-Object System.Text.StringBuilder; $idx=0; foreach($b in $defs){ $leaves=if($b.Kind -eq 'chrom'){ ChromLeaves $b.Base } else { FfLeaves $b.Base }; [long]$sz=0; foreach($lf in $leaves){ $sz=$sz+(DirSize $lf) }; if($sz -gt 0){ $idx++; $run='0'; if(IsRun $b.Procs){ $run='1' }; [void]$sb.Append($idx.ToString()+$tab+$sz.ToString([Globalization.CultureInfo]::InvariantCulture)+$tab+$b.Id+$tab+$b.Name+$tab+$run+$crlf) } }; [IO.File]::WriteAllText($out,$sb.ToString(),$enc)" >nul 2>nul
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

:menu
echo [1/1] Cache trình duyệt
call :scan
if not defined CLEANUP_BROWSER_LIST exit /b 0
if not exist "%CLEANUP_BROWSER_LIST%" (
  echo Không tìm thấy cache trình duyệt nào.
  exit /b 0
)
powershell -NoProfile -NonInteractive -Command "$f=$env:CLEANUP_BROWSER_LIST; $lines=@([IO.File]::ReadAllLines($f,[Text.Encoding]::UTF8) | Where-Object { -not [string]::IsNullOrEmpty($_) }); if($lines.Count -eq 0){ exit 3 }; function Fmt($b){ $d=[double]$b; $u=@('B','KB','MB','GB','TB'); $i=0; while($d -ge 1024 -and $i -lt 4){$d=$d/1024; $i++}; return ($d.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture)+' '+$u[$i]) }; foreach($ln in $lines){ $fl=$ln -split '\t',5; if($fl.Count -lt 5){continue}; $tag=''; if($fl[4] -eq '1'){ $tag=' [ĐANG CHẠY - sẽ bỏ qua]' }; Write-Output ('  ['+$fl[0]+'] '+(Fmt $fl[1])+'  '+$fl[3]+$tag) }"
if errorlevel 3 (
  echo Không tìm thấy cache trình duyệt nào.
  exit /b 0
)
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
for /f "usebackq tokens=1,2,3,4,* delims=	" %%A in ("%CLEANUP_SEL_OUT%") do (
  set "CLEANUP_BROWSER_ID=%%C"
  set "CLEANUP_BROWSER_NAME=%%D"
  call :_clean_browser
)
call "%CLEANUP_COMMON%" :sum_freed
set "_freed=%CLEANUP_RESULT%"
call "%CLEANUP_COMMON%" :format_bytes "%_freed%"
set "_freedf=%CLEANUP_RESULT%"
echo Đã giải phóng: %_freedf%
call "%~dp0disk_info.bat" :refresh
call "%CLEANUP_COMMON%" :format_bytes "%DISK_FREE_BYTES%"
set "_freef=%CLEANUP_RESULT%"
echo Còn trống hiện tại: %_freef%
exit /b 0

:_clean_browser
call :is_running
if not "%errorlevel%"=="10" (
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
  set "CLEANUP_MSG_PREFIX=  [BỎ QUA - ĐANG CHẠY] "
  set "CLEANUP_MSG_PATH=%CLEANUP_BROWSER_NAME%"
  call :_print_msg
  exit /b 0
)
call "%CLEANUP_COMMON%" :path_safe_env
if errorlevel 1 (
  set "CLEANUP_MSG_PREFIX=  [BỎ QUA] "
  set "CLEANUP_MSG_PATH=%CLEANUP_CANDIDATE%"
  call :_print_msg
  exit /b 0
)
set "CLEANUP_DELETE_KIND=dir"
call "%CLEANUP_COMMON%" :delete_record
if errorlevel 1 (
  set "CLEANUP_MSG_PREFIX=  [LỖI] "
  set "CLEANUP_MSG_PATH=%CLEANUP_CANDIDATE%"
  call :_print_msg
  exit /b 0
)
>>"%CLEANUP_FREED_FILE%" echo(%CLEANUP_B_SZ%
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
powershell -NoProfile -NonInteractive -Command "Write-Output ($env:CLEANUP_PS_PREFIX + ($env:CLEANUP_PS_PATH -replace '[\x00-\x1F\x7F]','?'))" 2>nul
exit /b 0
