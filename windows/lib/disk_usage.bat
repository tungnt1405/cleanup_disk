@echo off
rem disk_usage.bat - menu 2: phân tích dung lượng thư mục (chỉ xem, không xóa)

set "_A=%~1"
if "%_A:~0,1%"==":" set "_A=%_A:~1%"
if /i "%_A%"=="report" goto :report
if "%_A%"=="" goto :report
echo Cách dùng: call "%~f0" report
exit /b 2

:report
where powershell >nul 2>nul
if errorlevel 1 goto :report_nops
powershell -NoProfile -NonInteractive -Command "$roots=@($env:USERPROFILE,$env:LOCALAPPDATA,$env:APPDATA,$env:ProgramData); $unreadable=$false; function Fmt($b){ $d=[double]$b; $u=@('B','KB','MB','GB','TB'); $i=0; while($d -ge 1024 -and $i -lt 4){$d=$d/1024; $i++}; return ($d.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture)+' '+$u[$i]) }; function DirSize($p,$vol){ [long]$sum=0; $st=New-Object System.Collections.Stack; $st.Push($p); while($st.Count -gt 0){ $d=$st.Pop(); try { $kids=@(Get-ChildItem -Force -LiteralPath $d -ErrorAction Stop) } catch { $script:unreadable=$true; continue }; foreach($c in $kids){ if(($c.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; $cv=[IO.Path]::GetPathRoot($c.FullName); if($cv -ine $vol){continue}; if($c.PSIsContainer){ $st.Push($c.FullName) } else { $sum=$sum+$c.Length } } }; return $sum }; $seen=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); foreach($r in $roots){ if([string]::IsNullOrEmpty($r)){continue}; $ri=Get-Item -Force -LiteralPath $r -ErrorAction SilentlyContinue; if($null -eq $ri){continue}; if(-not $ri.PSIsContainer){continue}; if(($ri.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; $full=$ri.FullName.TrimEnd([char]92); if(-not $seen.Add($full)){continue}; $safeR=$full -replace '[\x00-\x1F\x7F]','?'; Write-Output ('[PHÂN TÍCH] '+$safeR); $vol=[IO.Path]::GetPathRoot($full); try { $dirs=@(Get-ChildItem -Force -Directory -LiteralPath $full -ErrorAction Stop) } catch { $script:unreadable=$true; Write-Output '  (không đọc được)'; continue }; $list=New-Object System.Collections.ArrayList; foreach($d in $dirs){ if(($d.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}; $dv=[IO.Path]::GetPathRoot($d.FullName); if($dv -ine $vol){continue}; $sz=DirSize $d.FullName $vol; [void]$list.Add([pscustomobject]@{Size=$sz;Path=$d.FullName}) }; $top=@($list | Sort-Object -Property Size -Descending | Select-Object -First 10); if($top.Count -eq 0){ Write-Output '  (không có thư mục con)' } else { foreach($t in $top){ $safeP=$t.Path -replace '[\x00-\x1F\x7F]','?'; Write-Output ('  '+(Fmt $t.Size)+'  '+$safeP) } } }; if($unreadable){ Write-Output 'Có thư mục không đọc được do thiếu quyền; dung lượng có thể thấp hơn thực tế.' }"
if errorlevel 1 goto :report_nops
exit /b 0
:report_nops
echo [CẢNH BÁO] Không tìm thấy PowerShell - không thể phân tích dung lượng.
exit /b 0
