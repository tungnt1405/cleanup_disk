@echo off
rem group_os_update.bat - menu 11 (id 10): dọn bản cập nhật hệ điều hành (Windows)

if not defined CLEANUP_COMMON set "CLEANUP_COMMON=%~dp0common.bat"
set "_A=%~1"
if "%_A:~0,1%"==":" set "_A=%_A:~1%"
if /i "%_A%"=="scan" goto :scan
if /i "%_A%"=="is_busy" goto :is_busy
if /i "%_A%"=="build_report" goto :build_report
if /i "%_A%"=="preview" goto :preview
if /i "%_A%"=="menu" goto :menu
echo Cách dùng: call "%~f0" scan hoặc is_busy hoặc build_report hoặc preview hoặc menu
exit /b 2

:scan
if not defined CLEANUP_DIR goto :scan_noinit
where powershell >nul 2>nul
if errorlevel 1 goto :scan_nops
set "CLEANUP_OSU_LIST=%CLEANUP_DIR%\osu_list.tsv"
set "CLEANUP_OSU_REPORT=%CLEANUP_DIR%\osu_report.tsv"
if exist "%CLEANUP_OSU_LIST%" del /f /q "%CLEANUP_OSU_LIST%" >nul 2>nul
if exist "%CLEANUP_OSU_REPORT%" del /f /q "%CLEANUP_OSU_REPORT%" >nul 2>nul
powershell -NoProfile -NonInteractive -Command "$out=$env:CLEANUP_OSU_LIST; $rout=$env:CLEANUP_OSU_REPORT; $enc=New-Object System.Text.UTF8Encoding($false); $crlf=[string]([char]13)+[string]([char]10); $tab=[string]([char]9); $script:osuNat=$false; try { $cs='using System;using System.Collections.Generic;using System.Runtime.InteropServices;public static class OsuSz{[StructLayout(LayoutKind.Sequential)]struct BHFI{public uint A,CL,CH,AL,AH,WL,WH,V,SH,SL,NL,IH,IL;}[StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)]struct WFD{public uint A,CL,CH,AL,AH,WL,WH,SH,SL,R0,R1;[MarshalAs(UnmanagedType.ByValTStr,SizeConst=260)]public string N;[MarshalAs(UnmanagedType.ByValTStr,SizeConst=14)]public string Alt;}[DllImport(~kernel32.dll~,SetLastError=true)]static extern void SetLastError(uint e);[DllImport(~kernel32.dll~,CharSet=CharSet.Unicode,SetLastError=true)]static extern uint GetCompressedFileSizeW(string p,out uint h);[DllImport(~kernel32.dll~,CharSet=CharSet.Unicode,SetLastError=true)]static extern uint GetFileAttributesW(string p);[DllImport(~kernel32.dll~,CharSet=CharSet.Unicode,SetLastError=true)]static extern IntPtr CreateFileW(string p,uint a,uint s,IntPtr sec,uint d,uint f,IntPtr t);[DllImport(~kernel32.dll~,SetLastError=true)]static extern bool GetFileInformationByHandle(IntPtr h,out BHFI i);[DllImport(~kernel32.dll~)]static extern bool CloseHandle(IntPtr h);[DllImport(~kernel32.dll~,CharSet=CharSet.Unicode,SetLastError=true)]static extern IntPtr FindFirstFileW(string p,out WFD d);[DllImport(~kernel32.dll~,CharSet=CharSet.Unicode,SetLastError=true)]static extern bool FindNextFileW(IntPtr h,out WFD d);[DllImport(~kernel32.dll~)]static extern bool FindClose(IntPtr h);static readonly IntPtr INV=new IntPtr(-1);static long DiskSz(string p,long ls){SetLastError(0);uint hi;uint lo=GetCompressedFileSizeW(p,out hi);if(lo==0xFFFFFFFF&&Marshal.GetLastWin32Error()!=0)return ls;return ((long)hi<<32)|(long)lo;}public static long Size(string lp){uint a=GetFileAttributesW(lp);if(a==0xFFFFFFFF)return -2;if((a&0x400)!=0)return 0;if((a&0x10)==0){IntPtr hf=CreateFileW(lp,0x80,7,IntPtr.Zero,3,0x02200000,IntPtr.Zero);if(hf==INV)return -2;BHFI bi;bool ok;try{ok=GetFileInformationByHandle(hf,out bi);}finally{CloseHandle(hf);}if(!ok)return -2;long ls=((long)bi.SH<<32)|(long)bi.SL;if(bi.NL>1)return 0;return DiskSz(lp,ls);}long tot=0;var lk=new Dictionary<string,long[]>(StringComparer.Ordinal);var st=new Stack<string>();st.Push(lp);string bs=((char)92).ToString();while(st.Count>0){string d=st.Pop();string pat=d.EndsWith(bs)?d+~*~:d+~\\*~;WFD fd;IntPtr f=FindFirstFileW(pat,out fd);if(f==INV)return -2;try{do{if(fd.N==~.~||fd.N==~..~)continue;if((fd.A&0x400)!=0)continue;string ch=d.EndsWith(bs)?d+fd.N:d+bs+fd.N;if((fd.A&0x10)!=0){st.Push(ch);}else{long ls=((long)fd.SH<<32)|(long)fd.SL;IntPtr h=CreateFileW(ch,0x80,7,IntPtr.Zero,3,0x02200000,IntPtr.Zero);if(h==INV){tot+=ls;continue;}BHFI bi;bool ok;try{ok=GetFileInformationByHandle(h,out bi);}finally{CloseHandle(h);}if(!ok){tot+=ls;continue;}if(bi.NL<=1){tot+=DiskSz(ch,ls);}else{string k=bi.V+~:~+(((ulong)bi.IH<<32)|bi.IL);long[] v;if(!lk.TryGetValue(k,out v)){lk[k]=new long[]{DiskSz(ch,ls),(long)bi.NL,1L};}else{v[2]++;}}}}while(FindNextFileW(f,out fd));}finally{FindClose(f);}}foreach(var v in lk.Values){if(v[2]>=v[1])tot+=v[0];}return tot;}}'.Replace('~',[string][char]34); Add-Type -TypeDefinition $cs -ErrorAction Stop; $script:osuNat=$true } catch { $script:osuNat=$false }; function LongP($x){ if($x.StartsWith('\\?\')){ return $x }; $f=[IO.Path]::GetFullPath($x); if($f.StartsWith('\\')){ return '\\?\UNC\'+$f.Substring(2) }; return '\\?\'+$f }; function NoRep($x){ $full=[IO.Path]::GetFullPath($x); $cur=[IO.Path]::GetPathRoot($full); if($cur -ieq $full){return $true}; $rel=$full.Substring($cur.Length); while($rel.StartsWith([char]92)){$rel=$rel.Substring(1)}; $c=$cur; foreach($seg in ($rel -split '\\')){ if($seg -eq ''){continue}; $c=Join-Path $c $seg; $it=Get-Item -Force -LiteralPath $c -ErrorAction SilentlyContinue; if($null -eq $it){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false} }; return $true }; function DirSizeSafe($p){ try { $lp=LongP $p; if($script:osuNat){ return [OsuSz]::Size($lp) }; $it=Get-Item -Force -LiteralPath $lp -ErrorAction Stop; if(-not $it.PSIsContainer){ return [long]$it.Length }; [long]$s=0; $st=New-Object System.Collections.Stack; $st.Push($lp); while($st.Count -gt 0){ $d=$st.Pop(); foreach($c in (Get-ChildItem -Force -LiteralPath $d -ErrorAction Stop)){ if(($c.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; if($c.PSIsContainer){ $st.Push((LongP $c.FullName)) } else { $s=$s+$c.Length } } }; return $s } catch { return [long]-2 } }; $sb=New-Object System.Text.StringBuilder; $idx=0; $sw=Join-Path $env:SystemRoot 'SoftwareDistribution\Download'; if(Test-Path -LiteralPath $sw){ $swi=Get-Item -Force -LiteralPath $sw -ErrorAction SilentlyContinue; if($null -ne $swi -and $swi.PSIsContainer -and (NoRep $swi.FullName)){ $addSw=$false; [long]$ssz=-2; try { $swKids=@(Get-ChildItem -Force -LiteralPath (LongP $sw) -ErrorAction Stop); if($swKids.Count -gt 0){ $ssz=DirSizeSafe $sw; $addSw=$true } } catch { $ssz=[long]-2; $addSw=$true }; if($addSw){ $idx++; [void]$sb.Append($idx.ToString()+$tab+$ssz.ToString([Globalization.CultureInfo]::InvariantCulture)+$tab+'swdist'+$tab+$sw+$tab+'Gói cập nhật đã tải, Windows tự tải lại khi cần'+$crlf) } } }; if($null -ne (Get-Command Delete-DeliveryOptimizationCache -ErrorAction SilentlyContinue)){ $idx++; [void]$sb.Append($idx.ToString()+$tab+'-1'+$tab+'do_cache'+$tab+'Delivery Optimization cache'+$tab+'Cache chia sẻ bản cập nhật, tự tạo lại'+$crlf) }; if($null -ne (Get-Command Dism.exe -ErrorAction SilentlyContinue)){ $idx++; [void]$sb.Append($idx.ToString()+$tab+'-1'+$tab+'winsxs'+$tab+'WinSxS (Dism StartComponentCleanup)'+$tab+'Dọn thành phần Windows cũ, có thể mất vài phút'+$crlf) }; $wo=Join-Path $env:SystemDrive 'Windows.old'; if(Test-Path -LiteralPath $wo){ $woi=Get-Item -Force -LiteralPath $wo -ErrorAction SilentlyContinue; if($null -ne $woi -and $woi.PSIsContainer -and (NoRep $woi.FullName)){ $wsz=DirSizeSafe $wo; $idx++; [void]$sb.Append($idx.ToString()+$tab+$wsz.ToString([Globalization.CultureInfo]::InvariantCulture)+$tab+'windows_old'+$tab+$wo+$tab+'KHÔNG quay lại được bản Windows trước; hãy chắc chắn không còn file cần lấy trong đó'+$crlf) } }; [IO.File]::WriteAllText($out,$sb.ToString(),$enc); $rsb=New-Object System.Text.StringBuilder; foreach($rn in @('$WINDOWS.~BT','$Windows.~WS')){ $rp=Join-Path $env:SystemDrive $rn; if(Test-Path -LiteralPath $rp){ $rsz=DirSizeSafe $rp; [void]$rsb.Append($rsz.ToString([Globalization.CultureInfo]::InvariantCulture)+$tab+$rp+$tab+'Windows tự quản lý; dùng Cài đặt > Hệ thống > Bộ nhớ.'+$crlf) } }; [IO.File]::WriteAllText($rout,$rsb.ToString(),$enc)" >nul 2>nul
if errorlevel 1 goto :scan_nops
exit /b 0
:scan_noinit
echo [LỖI] Chưa khởi tạo common.bat.
exit /b 1
:scan_nops
echo [CẢNH BÁO] Không tìm thấy PowerShell - bỏ qua quét bản cập nhật hệ điều hành.
exit /b 0

:is_busy
rem Trả về 10 nếu chắc chắn KHÔNG bận; mọi mã khác (0, 1, lỗi) đều coi là BẬN.
where powershell >nul 2>nul
if errorlevel 1 exit /b 1
powershell -NoProfile -NonInteractive -Command "try { if(Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending' -ErrorAction Stop){ exit 0 }; if(Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired' -ErrorAction Stop){ exit 0 }; $procs=@(Get-Process -ErrorAction Stop | ForEach-Object { $_.ProcessName.ToLowerInvariant() }); foreach($n in @('tiworker','setuphost','dism')){ if($procs -contains $n){ exit 0 } }; exit 10 } catch { exit 1 }" >nul 2>nul
exit /b %errorlevel%

:build_report
set "CLEANUP_OSU_COUNT=0"
set "CLEANUP_OSU_REPORT_COUNT=0"
set "CLEANUP_OSU_SHOW=%~1"
if not defined CLEANUP_OSU_SHOW set "CLEANUP_OSU_SHOW=0"
if not defined CLEANUP_DIR exit /b 0
set "CLEANUP_OSU_REPORT_BODY=%CLEANUP_DIR%\osu_report_body.tmp"
set "CLEANUP_OSU_META=%CLEANUP_DIR%\osu_meta.tmp"
if exist "%CLEANUP_OSU_REPORT_BODY%" del /f /q "%CLEANUP_OSU_REPORT_BODY%" >nul 2>nul
if exist "%CLEANUP_OSU_META%" del /f /q "%CLEANUP_OSU_META%" >nul 2>nul
powershell -NoProfile -NonInteractive -Command "$f=$env:CLEANUP_OSU_LIST; $rf=$env:CLEANUP_OSU_REPORT; $show=($env:CLEANUP_OSU_SHOW -eq '1'); $enc=New-Object System.Text.UTF8Encoding($false); function Fmt($b){ if($b -eq -1){ return 'chưa rõ' }; if($b -eq -2){ return 'không đọc được' }; $d=[double]$b; if($d -lt 0){ $d=0 }; $u=@('B','KB','MB','GB','TB'); $i=0; while($d -ge 1024 -and $i -lt 4){$d=$d/1024; $i++}; return ($d.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture)+' '+$u[$i]) }; $al=@(); if((-not [string]::IsNullOrEmpty($f)) -and (Test-Path -LiteralPath $f)){ $al=@([IO.File]::ReadAllLines($f,[Text.Encoding]::UTF8) | Where-Object { -not [string]::IsNullOrEmpty($_) }) }; $rl=@(); if((-not [string]::IsNullOrEmpty($rf)) -and (Test-Path -LiteralPath $rf)){ $rl=@([IO.File]::ReadAllLines($rf,[Text.Encoding]::UTF8) | Where-Object { -not [string]::IsNullOrEmpty($_) }) }; if($al.Count -eq 0 -and $rl.Count -eq 0){ exit 3 }; $body=New-Object System.Collections.ArrayList; foreach($ln in $al){ $fl=$ln -split '\t',5; if($fl.Count -lt 5){continue}; [long]$sz=0; [void][long]::TryParse($fl[1],[ref]$sz); $l1='  ['+$fl[0]+'] '+(Fmt $sz)+'  '+$fl[3]; $l2='      '+$fl[4]; if($show){ Write-Output $l1; Write-Output $l2 }; [void]$body.Add($l1); [void]$body.Add($l2) }; if($rl.Count -gt 0){ if($show){ Write-Output 'Chỉ xem, không xóa:' }; [void]$body.Add('Chỉ xem, không xóa:'); foreach($ln in $rl){ $fl=$ln -split '\t',3; if($fl.Count -lt 3){continue}; [long]$sz=0; [void][long]::TryParse($fl[0],[ref]$sz); $r1='  '+(Fmt $sz)+'  '+$fl[1]; $r2='      '+$fl[2]; if($show){ Write-Output $r1; Write-Output $r2 }; [void]$body.Add($r1); [void]$body.Add($r2) } }; $crlf=[string]([char]13)+[string]([char]10); [IO.File]::WriteAllText($env:CLEANUP_OSU_REPORT_BODY,($body -join $crlf),$enc); [IO.File]::WriteAllText($env:CLEANUP_OSU_META,($al.Count.ToString()+'|'+$rl.Count.ToString()),$enc); exit 0"
if errorlevel 3 exit /b 0
if exist "%CLEANUP_OSU_META%" for /f "usebackq tokens=1,2 delims=|" %%A in ("%CLEANUP_OSU_META%") do (
  set "CLEANUP_OSU_COUNT=%%A"
  set "CLEANUP_OSU_REPORT_COUNT=%%B"
)
exit /b 0

:preview
call :build_report 0
set "_op_wrote=0"
if "%CLEANUP_OSU_COUNT%"=="0" if "%CLEANUP_OSU_REPORT_COUNT%"=="0" goto :_op_print_total
if not "%CLEANUP_REPORT_ACTIVE%"=="1" goto :_op_fallback
set "CLEANUP_PS_TITLE=BẢN CẬP NHẬT HỆ ĐIỀU HÀNH"
set "CLEANUP_PS_COUNT=%CLEANUP_OSU_COUNT%"
set "CLEANUP_PS_TOTAL="
set "CLEANUP_PS_BODY_FILE=%CLEANUP_OSU_REPORT_BODY%"
call "%~dp0report.bat" :write_file "cap-nhat-he-dieu-hanh.txt"
if not errorlevel 1 set "_op_wrote=1"
if "%_op_wrote%"=="1" goto :_op_print_total
:_op_fallback
if exist "%CLEANUP_OSU_REPORT_BODY%" powershell -NoProfile -NonInteractive -Command "foreach($ln in [IO.File]::ReadAllLines($env:CLEANUP_OSU_REPORT_BODY,[Text.Encoding]::UTF8)){ Write-Output $ln }"
:_op_print_total
echo   Có thể dọn: %CLEANUP_OSU_COUNT% mục (dung lượng không tính vào tổng)
if "%_op_wrote%"=="1" echo   Chi tiết: cap-nhat-he-dieu-hanh.txt
call :is_busy
if not "%errorlevel%"=="10" echo Hệ điều hành đang tải, cài hoặc chờ khởi động lại để cập nhật. Không dọn lúc này.
exit /b 0

:menu
call "%~dp0report.bat" :reset
echo [1/1] Bản cập nhật hệ điều hành
set "CLEANUP_SPIN_LABEL=Đang tìm 1/1: Bản cập nhật hệ điều hành"
set "CLEANUP_SPIN_DONE_LABEL=Đã tìm xong 1/1: Bản cập nhật hệ điều hành"
call "%~dp0common.bat" :spin_start
call :scan
set "_om_scan_rc=%errorlevel%"
call "%~dp0common.bat" :spin_stop
if not "%_om_scan_rc%"=="0" exit /b %_om_scan_rc%
if not defined CLEANUP_OSU_LIST exit /b 0
call :build_report 1
set "_om_cnt=%CLEANUP_OSU_COUNT%"
if "%CLEANUP_OSU_COUNT%"=="0" if "%CLEANUP_OSU_REPORT_COUNT%"=="0" goto :om_empty
set "_om_rc=0"
if "%CLEANUP_OSU_COUNT%"=="0" set "_om_rc=4"
call "%~dp0report.bat" :begin
if errorlevel 1 goto :om_after_report
set "CLEANUP_PS_TITLE=BẢN CẬP NHẬT HỆ ĐIỀU HÀNH"
set "CLEANUP_PS_COUNT=%_om_cnt%"
set "CLEANUP_PS_TOTAL="
set "CLEANUP_PS_BODY_FILE=%CLEANUP_OSU_REPORT_BODY%"
call "%~dp0report.bat" :write_file "cap-nhat-he-dieu-hanh.txt"
if not errorlevel 1 echo Danh sách chi tiết đã lưu tại: "%CLEANUP_REPORT_RUN_DIR%"
:om_after_report
if "%_om_rc%"=="4" exit /b 0
goto :om_check_elev
:om_empty
echo Không tìm thấy bản cập nhật hệ điều hành nào để dọn.
exit /b 0
:om_check_elev
if not "%CLEANUP_ELEVATED%"=="1" (
  echo Cần chạy bằng quyền root/Administrator để dọn các mục này.
  call "%CLEANUP_COMMON%" :print_permission_help dọn
  exit /b 0
)
call :is_busy
if not "%errorlevel%"=="10" (
  echo Hệ điều hành đang tải, cài hoặc chờ khởi động lại để cập nhật. Không dọn lúc này.
  exit /b 0
)
set "CLEANUP_SEL_RAW="
set /p "CLEANUP_SEL_RAW=Nhập số mục cần xóa, cách nhau bằng dấu cách (Enter để hủy): "
if not defined CLEANUP_SEL_RAW (
  echo Đã hủy xóa.
  exit /b 0
)
set "CLEANUP_SEL_LIST=%CLEANUP_OSU_LIST%"
set "CLEANUP_SEL_OUT=%CLEANUP_DIR%\osu_selected.tsv"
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
set "CLEANUP_OSU_CONFIRM="
set /p "CLEANUP_OSU_CONFIRM=Gõ XOA để xác nhận: "
if not defined CLEANUP_OSU_CONFIRM (
  echo Đã hủy xóa.
  exit /b 0
)
powershell -NoProfile -NonInteractive -Command "if($env:CLEANUP_OSU_CONFIRM -ceq 'XOA'){ exit 0 }else{ exit 1 }" >nul 2>nul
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
  set "CLEANUP_MSG_LINE=[1/1] Bản cập nhật hệ điều hành"
  call "%~dp0report.bat" :result_append
)
for /f "usebackq tokens=1,2,3,4,* delims=	" %%A in ("%CLEANUP_SEL_OUT%") do (
  set "CLEANUP_OSU_ACTION=%%C"
  set "CLEANUP_OSU_LABEL=%%D"
  call :_run_action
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

:_run_action
if not "%CLEANUP_ELEVATED%"=="1" (
  echo Cần chạy bằng quyền root/Administrator để dọn các mục này.
  set /a "CLEANUP_SKIP_COUNT+=1" >nul
  set "CLEANUP_MSG_LINE=  [BỎ QUA] %CLEANUP_OSU_LABEL% (cần quyền Administrator)"
  call "%~dp0report.bat" :result_log
  exit /b 0
)
call :is_busy
if not "%errorlevel%"=="10" (
  echo Hệ điều hành đang tải, cài hoặc chờ khởi động lại để cập nhật. Không dọn lúc này.
  set /a "CLEANUP_SKIP_COUNT+=1" >nul
  set "CLEANUP_MSG_LINE=  [BỎ QUA] %CLEANUP_OSU_LABEL% (hệ điều hành đang bận cập nhật)"
  call "%~dp0report.bat" :result_log
  exit /b 0
)
if /i "%CLEANUP_OSU_ACTION%"=="swdist" goto :_act_swdist
if /i "%CLEANUP_OSU_ACTION%"=="do_cache" goto :_act_docache
if /i "%CLEANUP_OSU_ACTION%"=="winsxs" goto :_act_winsxs
if /i "%CLEANUP_OSU_ACTION%"=="windows_old" goto :_act_winold
set /a "CLEANUP_SKIP_COUNT+=1" >nul
set "CLEANUP_MSG_LINE=  [BỎ QUA] %CLEANUP_OSU_LABEL%"
call "%~dp0report.bat" :result_log
exit /b 0

:_act_swdist
powershell -NoProfile -NonInteractive -Command "$sw=Join-Path $env:SystemRoot 'SoftwareDistribution\Download'; $drv=[IO.Path]::GetPathRoot($sw); $before=(New-Object IO.DriveInfo $drv).AvailableFreeSpace; function LongP($x){ if($x.StartsWith('\\?\')){ return $x }; $f=[IO.Path]::GetFullPath($x); if($f.StartsWith('\\')){ return '\\?\UNC\'+$f.Substring(2) }; return '\\?\'+$f }; function NoRep($x){ $full=[IO.Path]::GetFullPath($x); $cur=[IO.Path]::GetPathRoot($full); if($cur -ieq $full){return $true}; $rel=$full.Substring($cur.Length); while($rel.StartsWith([char]92)){$rel=$rel.Substring(1)}; $c=$cur; foreach($seg in ($rel -split '\\')){ if($seg -eq ''){continue}; $c=Join-Path $c $seg; $it=Get-Item -Force -LiteralPath $c -ErrorAction SilentlyContinue; if($null -eq $it){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false} }; return $true }; $script:failN=0; $script:firstErr=''; function RecErr($p,$ex){ $script:failN++; if($script:firstErr -eq ''){ $disp=$p; if($disp.StartsWith('\\?\UNC\')){ $disp='\\'+$disp.Substring(8) } elseif($disp.StartsWith('\\?\')){ $disp=$disp.Substring(4) }; $msg=if($ex.InnerException){ $ex.InnerException.Message } else { $ex.Message }; $script:firstErr=$disp+': '+$msg } }; function DelFile($p,$attr){ if(($attr -band [IO.FileAttributes]::ReadOnly) -ne 0){ [IO.File]::SetAttributes($p,[IO.FileAttributes]($attr -band (-bnot [IO.FileAttributes]::ReadOnly))) }; [IO.File]::Delete($p) }; function SafeDel($target){ $tp=LongP $target; $ti=Get-Item -Force -LiteralPath $tp -ErrorAction Stop; if(($ti.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){ return }; if($tp -match '[\x00-\x1F\x7F]'){ return }; if(-not $ti.PSIsContainer){ try { DelFile $tp $ti.Attributes } catch { RecErr $tp $_.Exception }; return }; $st=New-Object System.Collections.Stack; $dirs=New-Object System.Collections.ArrayList; $parent=@{}; $dirty=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); $st.Push($tp); while($st.Count -gt 0){ $d=$st.Pop(); [void]$dirs.Add($d); $kids=$null; try { $kids=@(Get-ChildItem -Force -LiteralPath $d -ErrorAction Stop) } catch { RecErr $d $_.Exception; $k=$d; while($k -and $dirty.Add($k)){ $k=$parent[$k] }; continue }; foreach($ch in $kids){ $cp=LongP $ch.FullName; if(($ch.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){ $k=$d; while($k -and $dirty.Add($k)){ $k=$parent[$k] }; continue }; if($cp -match '[\x00-\x1F\x7F]'){ $k=$d; while($k -and $dirty.Add($k)){ $k=$parent[$k] }; continue }; if($ch.PSIsContainer){ $parent[$cp]=$d; $st.Push($cp) } else { try { DelFile $cp $ch.Attributes } catch { RecErr $cp $_.Exception; $k=$d; while($k -and $dirty.Add($k)){ $k=$parent[$k] } } } } }; for($i=$dirs.Count-1; $i -ge 0; $i--){ $d=$dirs[$i]; if($dirty.Contains($d)){ continue }; try { $di=Get-Item -Force -LiteralPath $d -ErrorAction Stop; if(($di.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){ $k=$parent[$d]; while($k -and $dirty.Add($k)){ $k=$parent[$k] }; continue }; if(($di.Attributes -band [IO.FileAttributes]::ReadOnly) -ne 0){ [IO.File]::SetAttributes($d,[IO.FileAttributes]($di.Attributes -band (-bnot [IO.FileAttributes]::ReadOnly))) }; [IO.Directory]::Delete($d,$false) } catch { RecErr $d $_.Exception; $k=$parent[$d]; while($k -and $dirty.Add($k)){ $k=$parent[$k] } } } }; $stopped=New-Object System.Collections.ArrayList; $ok=$true; try { if(-not (NoRep $sw)){ throw 'Đường dẫn SoftwareDistribution\Download không an toàn' }; foreach($s in @('bits','wuauserv')){ $svc=Get-Service -Name $s -ErrorAction SilentlyContinue; if($null -ne $svc -and $svc.Status -eq 'Running'){ Stop-Service -Name $s -Force -ErrorAction Stop; [void]$stopped.Add($s) } }; foreach($c in (Get-ChildItem -Force -LiteralPath (LongP $sw) -ErrorAction Stop)){ try { if(($c.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; if($c.FullName -match '[\x00-\x1F\x7F]'){continue}; SafeDel $c.FullName } catch { RecErr (LongP $c.FullName) $_.Exception } } } catch { $ok=$false; Write-Output ('  Không dọn được SoftwareDistribution\Download: '+$_.Exception.Message) } finally { foreach($s in $stopped){ try { Start-Service -Name $s -ErrorAction Stop; $chk=Get-Service -Name $s -ErrorAction Stop; if($chk.Status -ne 'Running'){ throw 'Chưa chạy' } } catch { Write-Output ('[CẢNH BÁO] Không khởi động lại được dịch vụ '+$s+'.') } } }; if($script:failN -gt 0){ $ok=$false; Write-Output ('  Không xóa được '+$script:failN+' mục (đầu tiên: '+$script:firstErr+')') }; $after=(New-Object IO.DriveInfo $drv).AvailableFreeSpace; $freed=[Math]::Max([long]0,($after-$before)); if($env:CLEANUP_FREED_FILE){ [IO.File]::AppendAllText($env:CLEANUP_FREED_FILE,$freed.ToString([Globalization.CultureInfo]::InvariantCulture)+[Environment]::NewLine) }; if($ok){ exit 0 } else { exit 1 }"
if errorlevel 1 goto :_sw_err
set /a "CLEANUP_DEL_COUNT+=1" >nul
set "CLEANUP_MSG_LINE=  [ĐÃ XÓA] %CLEANUP_OSU_LABEL%"
call "%~dp0report.bat" :result_log
exit /b 0
:_sw_err
set /a "CLEANUP_ERR_COUNT+=1" >nul
set "CLEANUP_MSG_LINE=  [LỖI] %CLEANUP_OSU_LABEL%"
call "%~dp0report.bat" :result_log
exit /b 0

:_act_docache
powershell -NoProfile -NonInteractive -Command "$drv=[IO.Path]::GetPathRoot($env:SystemDrive+'\'); $before=(New-Object IO.DriveInfo $drv).AvailableFreeSpace; $ok=$true; try { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop | Out-Null } catch { $ok=$false; [Console]::Error.WriteLine($_.Exception.Message) }; $after=(New-Object IO.DriveInfo $drv).AvailableFreeSpace; $freed=[Math]::Max([long]0,($after-$before)); if($env:CLEANUP_FREED_FILE){ [IO.File]::AppendAllText($env:CLEANUP_FREED_FILE,$freed.ToString([Globalization.CultureInfo]::InvariantCulture)+[Environment]::NewLine) }; if($ok){ exit 0 } else { exit 1 }"
if errorlevel 1 goto :_do_err
set /a "CLEANUP_DEL_COUNT+=1" >nul
set "CLEANUP_MSG_LINE=  [ĐÃ XÓA] Delivery Optimization cache"
call "%~dp0report.bat" :result_log
exit /b 0
:_do_err
set /a "CLEANUP_ERR_COUNT+=1" >nul
set "CLEANUP_MSG_LINE=  [LỖI] Delivery Optimization cache"
call "%~dp0report.bat" :result_log
exit /b 0

:_act_winsxs
powershell -NoProfile -NonInteractive -Command "$drv=[IO.Path]::GetPathRoot($env:SystemDrive+'\'); $before=(New-Object IO.DriveInfo $drv).AvailableFreeSpace; $p=Start-Process -FilePath 'Dism.exe' -ArgumentList @('/Online','/Cleanup-Image','/StartComponentCleanup') -Wait -PassThru -NoNewWindow; $after=(New-Object IO.DriveInfo $drv).AvailableFreeSpace; $freed=[Math]::Max([long]0,($after-$before)); if($env:CLEANUP_FREED_FILE){ [IO.File]::AppendAllText($env:CLEANUP_FREED_FILE,$freed.ToString([Globalization.CultureInfo]::InvariantCulture)+[Environment]::NewLine) }; if($p.ExitCode -eq 0){ exit 0 } elseif($p.ExitCode -eq 3010){ Write-Output '  Cần khởi động lại máy để hoàn tất.'; exit 0 } else { Write-Output ('  [LỖI] WinSxS (exit '+$p.ExitCode+')'); exit 1 }"
if errorlevel 1 goto :_wx_err
set /a "CLEANUP_DEL_COUNT+=1" >nul
set "CLEANUP_MSG_LINE=  [ĐÃ XÓA] WinSxS (Dism StartComponentCleanup)"
call "%~dp0report.bat" :result_log
exit /b 0
:_wx_err
set /a "CLEANUP_ERR_COUNT+=1" >nul
set "CLEANUP_MSG_LINE=  [LỖI] WinSxS (Dism StartComponentCleanup)"
call "%~dp0report.bat" :result_log
exit /b 0

:_act_winold
powershell -NoProfile -NonInteractive -Command "$wo=Join-Path $env:SystemDrive 'Windows.old'; $drv=[IO.Path]::GetPathRoot($wo); $before=(New-Object IO.DriveInfo $drv).AvailableFreeSpace; $vc='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'; $reg=$vc+'\Previous Installations'; $flagName=''; $flagSet=$false; try { $subs=@(Get-ChildItem -LiteralPath $vc -ErrorAction Stop); if($subs.Count -eq 0){ throw 'Không đọc được danh sách VolumeCaches' }; $used=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); foreach($sk in $subs){ $props=Get-ItemProperty -LiteralPath $sk.PSPath -ErrorAction Stop; if($null -ne $props){ foreach($pr in $props.PSObject.Properties){ if($pr.Name -match '^StateFlags\d{4}$'){ [void]$used.Add($pr.Name) } } } }; for($n=1; $n -le 9999; $n++){ $cand=('StateFlags{0:D4}' -f $n); if(-not $used.Contains($cand)){ $flagName=$cand; $flagNum=$n; break } }; if([string]::IsNullOrEmpty($flagName)){ throw 'Không còn StateFlags trống' }; $subs2=@(Get-ChildItem -LiteralPath $vc -ErrorAction Stop); foreach($sk in $subs2){ $p2=Get-ItemProperty -LiteralPath $sk.PSPath -Name $flagName -ErrorAction SilentlyContinue; if($null -ne $p2){ throw ('StateFlags đã được dùng: '+$flagName) } }; New-ItemProperty -LiteralPath $reg -Name $flagName -PropertyType DWord -Value 2 -Force -ErrorAction Stop | Out-Null; $flagSet=$true; Start-Process -FilePath 'cleanmgr.exe' -ArgumentList ('/sagerun:'+$flagNum) -Wait -ErrorAction Stop | Out-Null } catch { [Console]::Error.WriteLine($_.Exception.Message); Write-Output ('  [LỖI] '+$wo+': '+$_.Exception.Message) } finally { if($flagSet -and (-not [string]::IsNullOrEmpty($flagName))){ Remove-ItemProperty -LiteralPath $reg -Name $flagName -ErrorAction SilentlyContinue } }; $after=(New-Object IO.DriveInfo $drv).AvailableFreeSpace; $freed=[Math]::Max([long]0,($after-$before)); if($env:CLEANUP_FREED_FILE){ [IO.File]::AppendAllText($env:CLEANUP_FREED_FILE,$freed.ToString([Globalization.CultureInfo]::InvariantCulture)+[Environment]::NewLine) }; if(-not (Test-Path -LiteralPath $wo)){ exit 0 } else { Write-Output ('  [LỖI] '+$wo+' vẫn còn tồn tại'); exit 1 }"
if errorlevel 1 goto :_wo_err
set /a "CLEANUP_DEL_COUNT+=1" >nul
set "CLEANUP_MSG_LINE=  [ĐÃ XÓA] %CLEANUP_OSU_LABEL%"
call "%~dp0report.bat" :result_log
exit /b 0
:_wo_err
set /a "CLEANUP_ERR_COUNT+=1" >nul
set "CLEANUP_MSG_LINE=  [LỖI] %CLEANUP_OSU_LABEL%"
call "%~dp0report.bat" :result_log
exit /b 0
