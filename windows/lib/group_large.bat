@echo off
rem group_large.bat - nhóm 8: dữ liệu lớn, chọn từng mục để xóa (Windows, chỉ user hiện tại)

if not defined CLEANUP_COMMON set "CLEANUP_COMMON=%~dp0common.bat"
set "_A=%~1"
if "%_A:~0,1%"==":" set "_A=%_A:~1%"
if /i "%_A%"=="scan" goto :scan
if /i "%_A%"=="clean" goto :clean
if /i "%_A%"=="is_allowed" goto :is_allowed
if /i "%_A%"=="is_blocked" goto :is_blocked
if /i "%_A%"=="menu" goto :menu
echo Cách dùng: call "%~f0" scan hoặc clean hoặc is_allowed hoặc is_blocked hoặc menu
exit /b 2

:scan
if not defined CLEANUP_DIR goto :scan_noinit
where powershell >nul 2>nul
if errorlevel 1 goto :scan_nops
set "CLEANUP_LARGE_LIST=%CLEANUP_DIR%\large_list.tsv"
if exist "%CLEANUP_LARGE_LIST%" del /f /q "%CLEANUP_LARGE_LIST%" >nul 2>nul
powershell -NoProfile -NonInteractive -Command "$out=$env:CLEANUP_LARGE_LIST; $enc=New-Object System.Text.UTF8Encoding($false); $min=[long]104857600; if(-not [string]::IsNullOrEmpty($env:CLEANUP_LARGE_MIN_BYTES)){ [long]$tv=0; if([long]::TryParse($env:CLEANUP_LARGE_MIN_BYTES,[ref]$tv) -and $tv -ge 0){ $min=$tv } }; $h=$env:USERPROFILE; if([string]::IsNullOrEmpty($h)){exit 0}; $L=$env:LOCALAPPDATA; if([string]::IsNullOrEmpty($L)){ $L=Join-Path $h 'AppData\Local' }; function IsProj($p){ if(-not (Test-Path -LiteralPath $p -PathType Container)){return $false}; foreach($m in @('.git','.svn','.hg','package.json','pyproject.toml','Cargo.toml','go.mod','pom.xml','build.gradle','build.gradle.kts','composer.json')){ if(Test-Path -LiteralPath (Join-Path $p $m)){return $true} }; return $false }; function NoRep($x){ $full=[IO.Path]::GetFullPath($x); $cur=[IO.Path]::GetPathRoot($full); if($cur -ieq $full){return $true}; $rel=$full.Substring($cur.Length); while($rel.StartsWith([char]92)){$rel=$rel.Substring(1)}; $c=$cur; foreach($seg in ($rel -split '\\')){ if($seg -eq ''){continue}; $c=Join-Path $c $seg; $it=Get-Item -Force -LiteralPath $c -ErrorAction SilentlyContinue; if($null -eq $it){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false} }; return $true }; function Good($it){ if($null -eq $it){return $false}; if(-not (NoRep $it.FullName)){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false}; if($it.FullName -match '[\x00-\x1F\x7F]'){return $false}; if($it.PSIsContainer -and (IsProj $it.FullName)){return $false}; return $true }; function AllocFile($p){ $q=[char]34; try { if(-not ('K32.FS' -as [type])){ $src='[DllImport('+$q+'kernel32.dll'+$q+', SetLastError=true, CharSet=CharSet.Unicode)] public static extern uint GetCompressedFileSizeW(string lpFileName, out uint lpFileSizeHigh);'; Add-Type -Namespace K32 -Name FS -MemberDefinition $src -ErrorAction Stop | Out-Null }; [uint32]$hi=0; [uint32]$lo=[K32.FS]::GetCompressedFileSizeW($p,[ref]$hi); if($lo -eq [uint32]::MaxValue -and [Runtime.InteropServices.Marshal]::GetLastWin32Error() -ne 0){ return -1 }; return [long](([uint64]$hi -shl 32) -bor [uint64]$lo) } catch { return -1 } }; function DirSize($p){ [long]$s=0; $st=New-Object System.Collections.Stack; $st.Push($p); while($st.Count -gt 0){ $d=$st.Pop(); foreach($c in (Get-ChildItem -Force -LiteralPath $d -ErrorAction SilentlyContinue)){ if(($c.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; if($c.PSIsContainer){ $st.Push($c.FullName) } else { $s=$s+$c.Length } } }; return $s }; $seen=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); $items=New-Object System.Collections.ArrayList; function AddItem($p,$expectKind){ if([string]::IsNullOrEmpty($p)){return}; $it=Get-Item -Force -LiteralPath $p -ErrorAction SilentlyContinue; if(-not (Good $it)){return}; $k='file'; if($it.PSIsContainer){$k='dir'}; if($k -ne $expectKind){return}; $full=$it.FullName.TrimEnd([char]92); if(-not $seen.Add($full)){return}; $fb=0; [long]$sz=0; if($k -eq 'file'){ $a=AllocFile $full; if($a -ge 0){ $sz=$a } else { $sz=$it.Length; $fb=1 } } else { $sz=DirSize $full }; if($sz -ge $min){ [void]$items.Add([pscustomobject]@{Size=$sz;Kind=$k;Fb=$fb;Path=$full}) } }; AddItem (Join-Path $L 'Docker\wsl\disk\docker_data.vhdx') 'file'; AddItem (Join-Path $L 'Docker\wsl\data\ext4.vhdx') 'file'; foreach($sub in @('.gemini\antigravity-ide\browser_recordings','.gemini\antigravity\browser_recordings')){ $rb=Join-Path $h $sub; $ri=Get-Item -Force -LiteralPath $rb -ErrorAction SilentlyContinue; if((Good $ri) -and $ri.PSIsContainer){ foreach($c in (Get-ChildItem -Force -Directory -LiteralPath $rb -ErrorAction SilentlyContinue)){ AddItem $c.FullName 'dir' } } }; foreach($d in @((Join-Path $L 'ms-playwright'),(Join-Path $L 'ms-playwright-go'),(Join-Path $L 'Cypress\Cache'),(Join-Path $h '.cache\puppeteer'),(Join-Path $L 'Google\Chrome\User Data\OptGuideOnDeviceModel'),(Join-Path $h '.cache\huggingface\hub'),(Join-Path $h '.ollama\models'))){ AddItem $d 'dir' }; $sorted=@($items | Sort-Object -Property Size -Descending); $crlf=[string]([char]13)+[string]([char]10); $tab=[string]([char]9); $sb=New-Object System.Text.StringBuilder; $idx=0; foreach($x in $sorted){ $idx++; [void]$sb.Append($idx.ToString()+$tab+$x.Size.ToString([Globalization.CultureInfo]::InvariantCulture)+$tab+$x.Kind+$tab+$x.Fb.ToString()+$tab+$x.Path+$crlf) }; [IO.File]::WriteAllText($out,$sb.ToString(),$enc)" >nul 2>nul
if errorlevel 1 goto :scan_nops
exit /b 0
:scan_noinit
echo [LỖI] Chưa khởi tạo common.bat.
exit /b 1
:scan_nops
echo [CẢNH BÁO] Không tìm thấy PowerShell - bỏ qua quét dữ liệu lớn.
exit /b 0

:is_allowed
if not defined CLEANUP_CANDIDATE exit /b 1
if not defined CLEANUP_DIR exit /b 1
where powershell >nul 2>nul
if errorlevel 1 goto :allow_nops
set "_out=%CLEANUP_DIR%\allow_g8.txt"
if exist "%_out%" del /f /q "%_out%" >nul 2>nul
powershell -NoProfile -NonInteractive -Command "$p=$env:CLEANUP_CANDIDATE; if([string]::IsNullOrEmpty($p)){exit 1}; if($p -match '[\x00-\x1F\x7F]'){exit 1}; if($p -match '(^|[\\/])\.\.([\\/]|$)'){exit 1}; $p=$p -replace '\\+$',''; if(-not [IO.Path]::IsPathRooted($p)){exit 1}; $it=Get-Item -Force -LiteralPath $p -ErrorAction SilentlyContinue; if($null -eq $it){exit 1}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){exit 1}; function IsProj($x){ if(-not (Test-Path -LiteralPath $x -PathType Container)){return $false}; foreach($m in @('.git','.svn','.hg','package.json','pyproject.toml','Cargo.toml','go.mod','pom.xml','build.gradle','build.gradle.kts','composer.json')){ if(Test-Path -LiteralPath (Join-Path $x $m)){return $true} }; return $false }; if($it.PSIsContainer -and (IsProj $p)){exit 1}; $h=$env:USERPROFILE; if([string]::IsNullOrEmpty($h)){exit 1}; $h=$h.TrimEnd([char]92); $L=$env:LOCALAPPDATA; if([string]::IsNullOrEmpty($L)){ $L=Join-Path $h 'AppData\Local' }; $L=$L.TrimEnd([char]92); function Emit($r){ Write-Output $r; exit 0 }; if(-not $it.PSIsContainer){ foreach($f in @((Join-Path $L 'Docker\wsl\disk\docker_data.vhdx'),(Join-Path $L 'Docker\wsl\data\ext4.vhdx'))){ if($p -ieq $f){ Emit ([IO.Path]::GetDirectoryName($f)) } }; exit 1 }; $parent=[IO.Path]::GetDirectoryName($p); foreach($sub in @('.gemini\antigravity-ide\browser_recordings','.gemini\antigravity\browser_recordings')){ $rb=Join-Path $h $sub; if($parent -ieq $rb){ Emit $rb } }; foreach($d in @((Join-Path $L 'ms-playwright'),(Join-Path $L 'ms-playwright-go'),(Join-Path $L 'Cypress\Cache'),(Join-Path $h '.cache\puppeteer'),(Join-Path $L 'Google\Chrome\User Data\OptGuideOnDeviceModel'),(Join-Path $h '.cache\huggingface\hub'),(Join-Path $h '.ollama\models'))){ if($p -ieq $d){ Emit ([IO.Path]::GetDirectoryName($d)) } }; exit 1" > "%_out%" 2>nul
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

:is_blocked
if not defined CLEANUP_CANDIDATE exit /b 1
where powershell >nul 2>nul
if errorlevel 1 exit /b 0
powershell -NoProfile -NonInteractive -Command "$p=$env:CLEANUP_CANDIDATE; if([string]::IsNullOrEmpty($p)){exit 1}; $lp=$p.ToLowerInvariant(); function HasProc($names){ foreach($n in $names){ if(Get-Process -Name $n -ErrorAction SilentlyContinue){ return $true } }; return $false }; if($lp -match '\\docker\\wsl\\(disk\\docker_data|data\\ext4)\.vhdx$'){ if(HasProc @('com.docker.backend','Docker Desktop','com.docker.proxy')){ exit 0 } }; if($lp -match '\\\.gemini\\antigravity(-ide)?\\browser_recordings\\'){ if(HasProc @('Antigravity','antigravity-ide','Antigravity IDE')){ exit 0 } }; if($lp -match '\\google\\chrome\\user data\\optguideondevicemodel$'){ if(HasProc @('chrome')){ exit 0 } }; if($lp -match '\\\.ollama\\models$'){ if(HasProc @('ollama','ollama app')){ exit 0 } }; exit 1" >nul 2>nul
exit /b %errorlevel%

:clean
if not defined CLEANUP_MANIFEST exit /b 1
if not defined CLEANUP_FREED_FILE exit /b 1
if not exist "%CLEANUP_MANIFEST%" exit /b 0
set "CLEANUP_PS_GROUP=8"
for /f "usebackq tokens=1,2,3,* delims=	" %%A in ("%CLEANUP_MANIFEST%") do (
  if "%%C"=="8" (
    set "CLEANUP_CANDIDATE=%%D"
    call :is_allowed
    if errorlevel 1 (
      set "CLEANUP_MSG_PREFIX=  [BỎ QUA] "
      set "CLEANUP_MSG_PATH=%%D"
      call :_print_msg
    ) else (
      call :is_blocked
      if not errorlevel 1 (
        set "CLEANUP_MSG_PREFIX=  [BỎ QUA - ĐANG CHẠY] "
        set "CLEANUP_MSG_PATH=%%D"
        call :_print_msg
      ) else (
        set "CLEANUP_DELETE_KIND=%%B"
        call "%CLEANUP_COMMON%" :delete_record
        if errorlevel 1 (
          set "CLEANUP_MSG_PREFIX=  [LỖI] "
          set "CLEANUP_MSG_PATH=%%D"
          call :_print_msg
        ) else (
          >>"%CLEANUP_FREED_FILE%" echo(%%A
          set "CLEANUP_MSG_PREFIX=  [ĐÃ XÓA] "
          set "CLEANUP_MSG_PATH=%%D"
          call :_print_msg
        )
      )
    )
  )
)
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

:menu
echo [1/1] Dữ liệu lớn (chọn từng mục để xóa)
call :scan
if not defined CLEANUP_LARGE_LIST exit /b 0
if not exist "%CLEANUP_LARGE_LIST%" (
  echo Không tìm thấy dữ liệu lớn nào.
  exit /b 0
)
set "_out=%CLEANUP_DIR%\large_print.tmp"
if exist "%_out%" del /f /q "%_out%" >nul 2>nul
powershell -NoProfile -NonInteractive -Command "$f=$env:CLEANUP_LARGE_LIST; $lines=@(); if(Test-Path -LiteralPath $f){ $lines=@([IO.File]::ReadAllLines($f,[Text.Encoding]::UTF8) | Where-Object { -not [string]::IsNullOrEmpty($_) }) }; if($lines.Count -eq 0){ exit 3 }; function Fmt($b){ $d=[double]$b; $u=@('B','KB','MB','GB','TB'); $i=0; while($d -ge 1024 -and $i -lt 4){$d=$d/1024; $i++}; return ($d.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture)+' '+$u[$i]) }; function HasProc($names){ foreach($n in $names){ if(Get-Process -Name $n -ErrorAction SilentlyContinue){ return $true } }; return $false }; function NoteFor($p,$fb){ $lp=$p.ToLowerInvariant(); $note=''; $blk=$false; if($lp -match '\\docker\\wsl\\(disk\\docker_data|data\\ext4)\.vhdx$'){ $note='Mất VĨNH VIỄN mọi image, container và volume (kể cả database) của Docker Desktop'; $blk=HasProc @('com.docker.backend','Docker Desktop','com.docker.proxy') } elseif($lp -match '\\\.gemini\\antigravity(-ide)?\\browser_recordings\\'){ $note='Bản ghi trình duyệt của Antigravity, xóa là không xem lại được'; $blk=HasProc @('Antigravity','antigravity-ide','Antigravity IDE') } elseif($lp -match '\\(ms-playwright|ms-playwright-go|cypress\\cache|puppeteer)$'){ $note='Trình duyệt kiểm thử, phải cài lại trước khi chạy test' } elseif($lp -match '\\google\\chrome\\user data\\optguideondevicemodel$'){ $note='Model AI trong Chrome, Chrome có thể tự tải lại'; $blk=HasProc @('chrome') } elseif($lp -match '\\\.cache\\huggingface\\hub$'){ $note='Model AI đã tải, phải tải lại; model tự tạo sẽ mất' } elseif($lp -match '\\\.ollama\\models$'){ $note='Model AI đã tải, phải tải lại; model tự tạo sẽ mất'; $blk=HasProc @('ollama','ollama app') }; if($fb -eq '1'){ $note=$note+' (kích thước tối đa)' }; if($blk){ $note=$note+' [ĐANG CHẠY - sẽ bỏ qua]' }; return $note }; foreach($ln in $lines){ $flds=$ln -split '\t',5; if($flds.Count -lt 5){continue}; $safeP=$flds[4] -replace '[\x00-\x1F\x7F]','?'; Write-Output ('  ['+$flds[0]+'] '+(Fmt $flds[1])+'  '+$safeP); Write-Output ('      '+(NoteFor $flds[4] $flds[3])) }"
if errorlevel 3 (
  echo Không tìm thấy dữ liệu lớn nào.
  exit /b 0
)
set "CLEANUP_LARGE_SEL="
set /p "CLEANUP_LARGE_SEL=Nhập số mục cần xóa, cách nhau bằng dấu cách (Enter để hủy): "
set "CLEANUP_LARGE_SELECTED=%CLEANUP_DIR%\large_selected.tsv"
if exist "%CLEANUP_LARGE_SELECTED%" del /f /q "%CLEANUP_LARGE_SELECTED%" >nul 2>nul
powershell -NoProfile -NonInteractive -Command "$f=$env:CLEANUP_LARGE_LIST; $selOut=$env:CLEANUP_LARGE_SELECTED; $enc=New-Object System.Text.UTF8Encoding($false); $raw=$env:CLEANUP_LARGE_SEL; if([string]::IsNullOrWhiteSpace($raw)){ exit 2 }; $lines=@([IO.File]::ReadAllLines($f,[Text.Encoding]::UTF8) | Where-Object { -not [string]::IsNullOrEmpty($_) }); $map=@{}; foreach($ln in $lines){ $fl=$ln -split '\t',5; if($fl.Count -ge 5){ $map[$fl[0]]=$fl } }; $max=$lines.Count; $tokens=$raw.Trim() -split '\s+'; $seen=New-Object 'System.Collections.Generic.HashSet[int]'; $picked=New-Object System.Collections.ArrayList; foreach($t in $tokens){ if($t -notmatch '^\d+$'){ exit 3 }; [int]$num=0; if(-not [int]::TryParse($t,[ref]$num)){ exit 3 }; if($num -lt 1 -or $num -gt $max){ exit 3 }; if($seen.Add($num)){ $key=$num.ToString(); if(-not $map.ContainsKey($key)){ exit 3 }; [void]$picked.Add($map[$key]) } }; function Fmt($b){ $d=[double]$b; $u=@('B','KB','MB','GB','TB'); $i=0; while($d -ge 1024 -and $i -lt 4){$d=$d/1024; $i++}; return ($d.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture)+' '+$u[$i]) }; [long]$tot=0; $crlf=[string]([char]13)+[string]([char]10); $tab=[string]([char]9); $sb=New-Object System.Text.StringBuilder; Write-Output 'Các mục đã chọn:'; foreach($fl in $picked){ [long]$sz=0; [void][long]::TryParse($fl[1],[ref]$sz); $tot=$tot+$sz; $safeP=$fl[4] -replace '[\x00-\x1F\x7F]','?'; Write-Output ('  ['+$fl[0]+'] '+(Fmt $sz)+'  '+$safeP); [void]$sb.Append($fl[1]+$tab+$fl[2]+$tab+'8'+$tab+$fl[4]+$crlf) }; Write-Output ('Tổng cộng: '+(Fmt $tot)); [IO.File]::WriteAllText($selOut,$sb.ToString(),$enc); exit 0"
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
set "CLEANUP_LARGE_CONFIRM="
set /p "CLEANUP_LARGE_CONFIRM=Gõ XOA để xác nhận: "
powershell -NoProfile -NonInteractive -Command "if($env:CLEANUP_LARGE_CONFIRM -ceq 'XOA'){ exit 0 }else{ exit 1 }" >nul 2>nul
if errorlevel 1 (
  echo Đã hủy xóa.
  exit /b 0
)
if defined CLEANUP_MANIFEST type nul > "%CLEANUP_MANIFEST%" 2>nul
if defined CLEANUP_FREED_FILE type nul > "%CLEANUP_FREED_FILE%" 2>nul
copy /y "%CLEANUP_LARGE_SELECTED%" "%CLEANUP_MANIFEST%" >nul 2>nul
call :clean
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
