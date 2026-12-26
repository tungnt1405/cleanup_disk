@echo off
rem group_system.bat - nhóm 2: log hệ thống, file tạm, file mở gần nhất và cache an toàn (Windows)

if not defined CLEANUP_COMMON set "CLEANUP_COMMON=%~dp0common.bat"
set "_A=%~1"
if "%_A:~0,1%"==":" set "_A=%_A:~1%"
if /i "%_A%"=="scan" goto :scan
if /i "%_A%"=="clean" goto :clean
if /i "%_A%"=="is_allowed" goto :is_allowed
if /i "%_A%"=="cache_roots" goto :cache_roots
echo Cách dùng: call "%~f0" scan hoặc clean hoặc is_allowed hoặc cache_roots
exit /b 2

:scan
if not defined CLEANUP_MANIFEST goto :scan_noinit
if not defined CLEANUP_DIR goto :scan_noinit
where powershell >nul 2>nul
if errorlevel 1 goto :scan_nops
set "_out=%CLEANUP_DIR%\scan_g2.txt"
if exist "%_out%" del /f /q "%_out%"
powershell -NoProfile -NonInteractive -Command "$now=Get-Date; function IsProj($p){ if(-not (Test-Path -LiteralPath $p -PathType Container)){return $false}; foreach($m in @('.git','.svn','.hg','package.json','pyproject.toml','Cargo.toml','go.mod','pom.xml','build.gradle','build.gradle.kts','composer.json')){ if(Test-Path -LiteralPath (Join-Path $p $m)){return $true} }; return $false }; function NoRep($x){ $full=[IO.Path]::GetFullPath($x); $cur=[IO.Path]::GetPathRoot($full); if($cur -ieq $full){return $true}; $rel=$full.Substring($cur.Length); while($rel.StartsWith([char]92)){$rel=$rel.Substring(1)}; $c=$cur; foreach($seg in ($rel -split '\\')){ if($seg -eq ''){continue}; $c=Join-Path $c $seg; $it=Get-Item -Force -LiteralPath $c -ErrorAction SilentlyContinue; if($null -eq $it){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false} }; return $true }; function Good($it){ if($null -eq $it){return $false}; if(-not (NoRep $it.FullName)){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false}; if($it.FullName -match '[\x00-\x1F\x7F]'){return $false}; if($it.PSIsContainer -and (IsProj $it.FullName)){return $false}; return $true }; function Out($it,$old){ if(-not (Good $it)){return}; if($old -gt 0){ if($it.LastWriteTime -ge $now.AddDays(-$old)){return} }; $k='file'; if($it.PSIsContainer){$k='dir'}; Write-Output ($k+[char]9+$it.FullName) }; function Kids($r,$old){ if([string]::IsNullOrEmpty($r)){return}; $ri=Get-Item -Force -LiteralPath $r -ErrorAction SilentlyContinue; if(-not (Good $ri)){return}; if(-not $ri.PSIsContainer){return}; foreach($c in (Get-ChildItem -Force -LiteralPath $r -ErrorAction SilentlyContinue)){ Out $c $old } }; function Leaf($p,$old){ $li=Get-Item -Force -LiteralPath $p -ErrorAction SilentlyContinue; if($null -ne $li -and $li.PSIsContainer){ Out $li $old } }; function Pat($r,$old,$pat,$onlyFiles){ if([string]::IsNullOrEmpty($r)){return}; $ri=Get-Item -Force -LiteralPath $r -ErrorAction SilentlyContinue; if(-not (Good $ri)){return}; if(-not $ri.PSIsContainer){return}; foreach($c in (Get-ChildItem -Force -LiteralPath $r -ErrorAction SilentlyContinue)){ if($onlyFiles -and $c.PSIsContainer){continue}; if($c.Name -notlike $pat){continue}; Out $c $old } }; function UScan($h){ if([string]::IsNullOrEmpty($h)){return}; $L=Join-Path $h 'AppData\Local'; $R=Join-Path $h 'AppData\Roaming'; Kids (Join-Path $L 'Temp') 7; Kids (Join-Path $L 'CrashDumps') 7; Pat (Join-Path $R 'Microsoft\Windows\Recent') 0 '*.lnk' $true; Pat (Join-Path $R 'Microsoft\Windows\Recent') 0 '*.automaticDestinations-ms' $true; Pat (Join-Path $L 'Microsoft\Windows\Explorer') 0 'thumbcache_*.db' $true; foreach($app in @('Code','Cursor')){ $ab=Join-Path $R $app; $abi=Get-Item -Force -LiteralPath $ab -ErrorAction SilentlyContinue; if((Good $abi) -and $abi.PSIsContainer){ foreach($cn in @('Cache','CachedData','CachedExtensionVSIXs','Code Cache','GPUCache','DawnWebGPUCache','DawnGraphiteCache')){ Leaf (Join-Path $ab $cn) 0 }; Kids (Join-Path $ab 'logs') 7 } }; $li=Get-Item -Force -LiteralPath $L -ErrorAction SilentlyContinue; if((Good $li) -and $li.PSIsContainer){ foreach($up in (Get-ChildItem -Force -Directory -LiteralPath $L -ErrorAction SilentlyContinue)){ if(-not (Good $up)){continue}; if($up.Name -notlike '*-updater'){continue}; if($up.Name -ieq 'pending'){continue}; Pat $up.FullName 7 'installer.exe' $true; Pat $up.FullName 7 'update.zip' $true } }; $jb=Join-Path $L 'JetBrains'; $jbi=Get-Item -Force -LiteralPath $jb -ErrorAction SilentlyContinue; if((Good $jbi) -and $jbi.PSIsContainer){ foreach($pd in (Get-ChildItem -Force -Directory -LiteralPath $jb -ErrorAction SilentlyContinue)){ if(Good $pd){ Leaf (Join-Path $pd.FullName 'caches') 0; Kids (Join-Path $pd.FullName 'log') 7 } } } }; UScan $env:USERPROFILE; Kids $env:TEMP 7; if($env:TMP -ne $env:TEMP){ Kids $env:TMP 7 }; if($env:CLEANUP_ELEVATED -eq '1'){ Kids (Join-Path $env:SystemRoot 'Temp') 7; Pat (Join-Path $env:SystemRoot 'Logs\CBS') 7 'CbsPersist_*.log' $true; Pat (Join-Path $env:SystemRoot 'Minidump') 7 '*.dmp' $true; Kids (Join-Path $env:ProgramData 'Microsoft\Windows\WER\ReportArchive') 7; Kids (Join-Path $env:ProgramData 'Microsoft\Windows\WER\ReportQueue') 7; $uroot=Join-Path ([IO.Path]::GetPathRoot($env:USERPROFILE)) 'Users'; $users=Get-Item -Force -LiteralPath $uroot -ErrorAction SilentlyContinue; if((Good $users) -and $users.PSIsContainer){ $me=$env:USERPROFILE.TrimEnd([char]92); foreach($u in (Get-ChildItem -Force -Directory -LiteralPath $uroot -ErrorAction SilentlyContinue)){ if(-not (Good $u)){continue}; if($u.Name -match '^(?i)(Public|Default|Default User|All Users|Shared)$'){continue}; if(($u.Attributes -band ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) -ne 0){continue}; if($u.FullName -ieq $me){continue}; UScan $u.FullName } } }" > "%_out%" 2>nul
if errorlevel 1 goto :scan_nops
if not exist "%_out%" exit /b 0
for /f "usebackq tokens=1,* delims=	" %%A in ("%_out%") do (
  set "CLEANUP_ADD_GROUP=2"
  set "CLEANUP_ADD_KIND=%%A"
  set "CLEANUP_ADD_PATH=%%B"
  call "%CLEANUP_COMMON%" :manifest_add_env
)
exit /b 0
:scan_noinit
echo [LỖI] Chưa khởi tạo common.bat.
exit /b 1
:scan_nops
echo [CẢNH BÁO] Không tìm thấy PowerShell - bỏ qua quét log hệ thống và cache an toàn.
exit /b 0

:clean
if not defined CLEANUP_COMMON set "CLEANUP_COMMON=%~dp0common.bat"
call "%CLEANUP_COMMON%" :clean_group 2 "%~f0"
exit /b %errorlevel%

:is_allowed
if not defined CLEANUP_CANDIDATE exit /b 1
if not defined CLEANUP_DIR exit /b 1
where powershell >nul 2>nul
if errorlevel 1 goto :allow_nops
set "_out=%CLEANUP_DIR%\allow_g2.txt"
if exist "%_out%" del /f /q "%_out%"
powershell -NoProfile -NonInteractive -Command "$p=$env:CLEANUP_CANDIDATE; if([string]::IsNullOrEmpty($p)){exit 1}; if($p -match '[\x00-\x1F\x7F]'){exit 1}; if($p -match '(^|[\\/])\.\.([\\/]|$)'){exit 1}; $p=$p -replace '\\+$',''; if(-not [IO.Path]::IsPathRooted($p)){exit 1}; $it=Get-Item -Force -LiteralPath $p -ErrorAction SilentlyContinue; if($null -eq $it){exit 1}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){exit 1}; $isDir=$it.PSIsContainer; function IsProj($x){ if(-not (Test-Path -LiteralPath $x -PathType Container)){return $false}; foreach($m in @('.git','.svn','.hg','package.json','pyproject.toml','Cargo.toml','go.mod','pom.xml','build.gradle','build.gradle.kts','composer.json')){ if(Test-Path -LiteralPath (Join-Path $x $m)){return $true} }; return $false }; if($isDir -and (IsProj $p)){exit 1}; $parent=[IO.Path]::GetDirectoryName($p); $name=[IO.Path]::GetFileName($p); function Emit($r){ Write-Output $r; exit 0 }; function AgeOk($d){ if($d -le 0){return $true}; return ($it.LastWriteTime -lt (Get-Date).AddDays(-$d)) }; function CheckUnder($root,$days){ if([string]::IsNullOrEmpty($root)){return}; $rp=[IO.Path]::GetFullPath($root).TrimEnd([char]92); if($parent -ieq $rp){ if(AgeOk $days){ Emit $rp } } }; $homes=New-Object System.Collections.ArrayList; if(-not [string]::IsNullOrEmpty($env:USERPROFILE)){ [void]$homes.Add($env:USERPROFILE.TrimEnd([char]92)) }; if($env:CLEANUP_ELEVATED -eq '1'){ $uroot=Join-Path ([IO.Path]::GetPathRoot($env:USERPROFILE)) 'Users'; $users=Get-Item -Force -LiteralPath $uroot -ErrorAction SilentlyContinue; if($null -ne $users){ foreach($u in (Get-ChildItem -Force -Directory -LiteralPath $uroot -ErrorAction SilentlyContinue)){ if(($u.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; if(($u.Attributes -band ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) -ne 0){continue}; if($u.Name -match '^(?i)(Public|Default|Default User|All Users|Shared)$'){continue}; if($homes.Count -gt 0 -and $u.FullName -ieq $homes[0]){continue}; [void]$homes.Add($u.FullName) } } }; CheckUnder $env:TEMP 7; CheckUnder $env:TMP 7; foreach($h in $homes){ $L=Join-Path $h 'AppData\Local'; $R=Join-Path $h 'AppData\Roaming'; CheckUnder (Join-Path $L 'Temp') 7; CheckUnder (Join-Path $L 'CrashDumps') 7; $rec=Join-Path $R 'Microsoft\Windows\Recent'; if($parent -ieq $rec){ if(-not $isDir -and ($name -like '*.lnk' -or $name -like '*.automaticDestinations-ms')){ Emit $rec } }; $th=Join-Path $L 'Microsoft\Windows\Explorer'; if($parent -ieq $th){ if(-not $isDir -and $name -like 'thumbcache_*.db'){ Emit $th } }; foreach($app in @('Code','Cursor')){ $ab=Join-Path $R $app; if(-not (IsProj $ab)){ if($isDir -and (@('Cache','CachedData','CachedExtensionVSIXs','Code Cache','GPUCache','DawnWebGPUCache','DawnGraphiteCache') -contains $name) -and ($parent -ieq $ab)){ Emit $ab }; $lg=Join-Path $ab 'logs'; if($parent -ieq $lg){ if(AgeOk 7){ Emit $lg } } } }; $upName=[IO.Path]::GetFileName($parent); if(-not $isDir -and ([IO.Path]::GetDirectoryName($parent) -ieq $L) -and ($upName -like '*-updater') -and ($upName -ine 'pending') -and ($name -ieq 'installer.exe' -or $name -ieq 'update.zip')){ if((AgeOk 7) -and (-not (IsProj $parent))){ Emit $parent } }; $jb=Join-Path $L 'JetBrains'; if($isDir -and $name -ieq 'caches' -and ([IO.Path]::GetDirectoryName($parent) -ieq $jb)){ Emit $jb }; $pp=[IO.Path]::GetDirectoryName($parent); if([IO.Path]::GetFileName($parent) -ieq 'log' -and ([IO.Path]::GetDirectoryName($pp) -ieq $jb)){ if(AgeOk 7){ Emit $jb } } }; if($env:CLEANUP_ELEVATED -eq '1'){ CheckUnder (Join-Path $env:SystemRoot 'Temp') 7; $cbs=Join-Path $env:SystemRoot 'Logs\CBS'; if($parent -ieq $cbs -and -not $isDir -and $name -like 'CbsPersist_*.log'){ if(AgeOk 7){ Emit $cbs } }; $md=Join-Path $env:SystemRoot 'Minidump'; if($parent -ieq $md -and -not $isDir -and $name -like '*.dmp'){ if(AgeOk 7){ Emit $md } }; CheckUnder (Join-Path $env:ProgramData 'Microsoft\Windows\WER\ReportArchive') 7; CheckUnder (Join-Path $env:ProgramData 'Microsoft\Windows\WER\ReportQueue') 7 }; exit 1" > "%_out%" 2>nul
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

:cache_roots
if not defined CLEANUP_ROOTS_FILE goto :roots_noinit
if not defined CLEANUP_DIR goto :roots_noinit
where powershell >nul 2>nul
if errorlevel 1 goto :roots_nops
powershell -NoProfile -NonInteractive -Command "$rf=$env:CLEANUP_ROOTS_FILE; $enc=New-Object System.Text.UTF8Encoding($false); $existing=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); if(Test-Path -LiteralPath $rf){ foreach($ln in [IO.File]::ReadAllLines($rf,[Text.Encoding]::UTF8)){ if(-not [string]::IsNullOrEmpty($ln)){ [void]$existing.Add($ln.Trim()) } } }; $list=New-Object System.Collections.ArrayList; function IsProj($p){ if(-not (Test-Path -LiteralPath $p -PathType Container)){return $false}; foreach($m in @('.git','.svn','.hg','package.json','pyproject.toml','Cargo.toml','go.mod','pom.xml','build.gradle','build.gradle.kts','composer.json')){ if(Test-Path -LiteralPath (Join-Path $p $m)){return $true} }; return $false }; function NoRep($x){ $full=[IO.Path]::GetFullPath($x); $cur=[IO.Path]::GetPathRoot($full); if($cur -ieq $full){return $true}; $rel=$full.Substring($cur.Length); while($rel.StartsWith([char]92)){$rel=$rel.Substring(1)}; $c=$cur; foreach($seg in ($rel -split '\\')){ if($seg -eq ''){continue}; $c=Join-Path $c $seg; $it=Get-Item -Force -LiteralPath $c -ErrorAction SilentlyContinue; if($null -eq $it){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false} }; return $true }; function Good($it){ if($null -eq $it){return $false}; if(-not (NoRep $it.FullName)){return $false}; if(($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false}; if($it.FullName -match '[\x00-\x1F\x7F]'){return $false}; if($it.PSIsContainer -and (IsProj $it.FullName)){return $false}; return $true }; function AddRoot($r){ if([string]::IsNullOrEmpty($r)){return}; $it=Get-Item -Force -LiteralPath $r -ErrorAction SilentlyContinue; if(-not (Good $it)){return}; if(-not $it.PSIsContainer){return}; $full=$it.FullName.TrimEnd([char]92); if($full -ieq [IO.Path]::GetPathRoot($full)){return}; [void]$list.Add($full) }; function UScan($h){ if([string]::IsNullOrEmpty($h)){return}; $L=Join-Path $h 'AppData\Local'; $R=Join-Path $h 'AppData\Roaming'; AddRoot (Join-Path $L 'Temp'); AddRoot (Join-Path $L 'CrashDumps'); AddRoot (Join-Path $L 'Microsoft\Windows\Explorer'); foreach($app in @('Code','Cursor')){ $ab=Join-Path $R $app; foreach($cn in @('Cache','CachedData','CachedExtensionVSIXs','Code Cache','GPUCache','DawnWebGPUCache','DawnGraphiteCache','logs')){ AddRoot (Join-Path $ab $cn) } }; $jb=Join-Path $L 'JetBrains'; $jbi=Get-Item -Force -LiteralPath $jb -ErrorAction SilentlyContinue; if((Good $jbi) -and $jbi.PSIsContainer){ foreach($pd in (Get-ChildItem -Force -Directory -LiteralPath $jb -ErrorAction SilentlyContinue)){ if(Good $pd){ AddRoot (Join-Path $pd.FullName 'caches'); AddRoot (Join-Path $pd.FullName 'log') } } } }; UScan $env:USERPROFILE; AddRoot $env:TEMP; AddRoot $env:TMP; if($env:CLEANUP_ELEVATED -eq '1'){ AddRoot (Join-Path $env:SystemRoot 'Temp'); $uroot=Join-Path ([IO.Path]::GetPathRoot($env:USERPROFILE)) 'Users'; $users=Get-Item -Force -LiteralPath $uroot -ErrorAction SilentlyContinue; if((Good $users) -and $users.PSIsContainer){ $me=$env:USERPROFILE.TrimEnd([char]92); foreach($u in (Get-ChildItem -Force -Directory -LiteralPath $uroot -ErrorAction SilentlyContinue)){ if(-not (Good $u)){continue}; if($u.Name -match '^(?i)(Public|Default|Default User|All Users|Shared)$'){continue}; if(($u.Attributes -band ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) -ne 0){continue}; if($u.FullName -ieq $me){continue}; UScan $u.FullName } } }; foreach($x in $list){ [void]$existing.Add($x) }; $crlf=[string]([char]13)+[string]([char]10); $out=New-Object System.Collections.ArrayList; foreach($x in $existing){ [void]$out.Add($x) }; $content=''; if($out.Count -gt 0){ $content=($out -join $crlf)+$crlf }; [IO.File]::WriteAllText($rf,$content,$enc)" >nul 2>nul
if errorlevel 1 goto :roots_nops
exit /b 0
:roots_noinit
echo [LỖI] Chưa khởi tạo common.bat.
exit /b 1
:roots_nops
echo [CẢNH BÁO] Không tìm thấy PowerShell - bỏ qua lấy root log hệ thống và cache an toàn.
exit /b 0
