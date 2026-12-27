# Dọn dẹp ổ đĩa đa nền tảng (Disk Cleanup)

Công cụ CLI an toàn để giải phóng dung lượng trên Windows (`cleanup.bat`) và Linux/macOS (`cleanup.sh`), giao diện tiếng Việt UTF-8. Công cụ chỉ quét allowlist cố định, hiển thị dung lượng trước khi xóa và chỉ xóa sau khi người dùng xác nhận.

## Yêu cầu hệ thống

- **Windows:** Windows 10/11 có sẵn `cmd.exe` và Windows PowerShell (`powershell`). Các file `.bat` dùng `chcp 65001` (UTF-8), xuống dòng CRLF.
- **Linux/macOS:** `bash` 3.2 trở lên (macOS mặc định), các lệnh có sẵn `find`, `du`, `df`, `rm`, `stat`, `tr`, `awk`. Không cần cài thêm dependency.
- Khi chạy bình thường không cần mạng; công cụ không tự cập nhật và không gọi `sudo`/UAC. (Chỉ cần mạng nếu bạn chọn cách tải mã nguồn bằng `curl` thay vì `git clone`.)

## Cách chạy

### Tùy chọn dòng lệnh `--ai-days N`

Cả `cleanup.sh` và `cleanup.bat` hỗ trợ `--ai-days N` (hoặc `--ai-days=N`) để đặt ngưỡng ngày giữ lại cho **cả chat AI và log AI** ở mục `5` (cũng áp dụng cho mục `1` và mục `3`):

- Mặc định: `7` ngày.
- Hợp lệ: số nguyên thập phân từ `1` đến `3650` (không đọc từ biến môi trường; giá trị sai, `0`, âm, rỗng, thiếu, vượt `3650`, hoặc lặp cờ sẽ báo lỗi tiếng Việt + hướng dẫn sử dụng ra stderr và thoát mã `2` trước khi hiện menu hay quét).
- Không ảnh hưởng cache ứng dụng AI, SQLite log của Codex (không áp ngưỡng tuổi) hay các nhóm khác.

Ví dụ:
- Chạy cục bộ (Linux/macOS): `./cleanup.sh --ai-days 30` hoặc `./cleanup.sh --ai-days=30`
- Tải bằng `curl` (Linux/macOS): `bash ~/cleanup-disk/cleanup.sh --ai-days 30`
- Windows (`cmd.exe`): `cleanup.bat --ai-days 30` hoặc `cleanup.bat --ai-days=30`

### Linux / macOS

```bash
chmod +x cleanup.sh
./cleanup.sh
```

### Windows

- Chạy `cleanup.bat` từ `cmd.exe`:
  ```bat
  cleanup.bat
  ```
- Hoặc nhấp đúp `cleanup.bat` trong File Explorer, hoặc gọi từ PowerShell:
  ```powershell
  .\cleanup.bat
  ```

### Chạy không cần git clone (tải bằng curl)

Công cụ cần thư mục thư viện đi kèm (`sh/lib` hoặc `windows/lib`), nên **`curl ... | bash` một file đơn lẻ sẽ không hoạt động**. Mỗi lệnh dưới đây sẽ tải toàn bộ mã nguồn vào thư mục `cleanup-disk` trong thư mục người dùng và chạy ngay.

- **Linux / macOS:**
  ```bash
  mkdir -p ~/cleanup-disk && curl -fsSL https://github.com/tungnt1405/cleanup_disk/archive/refs/heads/main.tar.gz | tar -xz --strip-components=1 -C ~/cleanup-disk && bash ~/cleanup-disk/cleanup.sh
  ```

- **Windows — PowerShell trong Windows Terminal (khuyến nghị; chạy được trên Windows PowerShell 5.1 và PowerShell 7, Windows 10 1803+ có sẵn `curl.exe` và `tar.exe`):**
  ```powershell
  $d="$env:USERPROFILE\cleanup-disk"; md $d -Force | Out-Null; curl.exe -fsSL -o "$d\main.tar.gz" "https://github.com/tungnt1405/cleanup_disk/archive/refs/heads/main.tar.gz"; if ($?) { & "$env:SystemRoot\System32\tar.exe" -xzf "$d\main.tar.gz" --strip-components=1 -C $d; $ok=$?; del "$d\main.tar.gz"; if ($ok) { & "$d\cleanup.bat" } }
  ```

- **Windows — Command Prompt (`cmd.exe`):**
  ```bat
  md "%USERPROFILE%\cleanup-disk" 2>nul & curl.exe -fsSL https://github.com/tungnt1405/cleanup_disk/archive/refs/heads/main.tar.gz | tar.exe -xzf - --strip-components=1 -C "%USERPROFILE%\cleanup-disk" && "%USERPROFILE%\cleanup-disk\cleanup.bat"
  ```
  Nếu `curl.exe` báo lỗi mà menu vẫn hiện ra thì đó là bản cũ đã tải trước đó: hãy chọn `12` để thoát, kiểm tra mạng rồi chạy lại lệnh. (Lưu ý này chỉ áp dụng cho lệnh `cmd.exe`; lệnh PowerShell ở trên tự dừng khi tải lỗi.)
  Nếu chữ tiếng Việt bị lỗi font trong cửa sổ Command Prompt cũ, công cụ sẽ tự chuyển font của cửa sổ hiện tại khi cần; nếu vẫn bị lỗi chữ, hãy dùng Windows Terminal hoặc mở Properties > Font và đổi sang `Cascadia Mono` hoặc `Courier New`.

- **Đọc mã nguồn trước khi chạy (khuyến nghị):**
  - Linux / macOS và `cmd.exe`: bỏ phần `&& ...` cuối cùng để chỉ tải về.
  - PowerShell: bỏ khối `if ($ok) { & "$d\cleanup.bat" }` cuối cùng để chỉ tải về.
  - Đọc qua mã nguồn trong thư mục `cleanup-disk`, rồi tự chạy `bash ~/cleanup-disk/cleanup.sh` (Linux/macOS), `& "$env:USERPROFILE\cleanup-disk\cleanup.bat"` (PowerShell) hoặc `"%USERPROFILE%\cleanup-disk\cleanup.bat"` (`cmd.exe`).
- **Truyền tùy chọn:** với Linux/macOS và `cmd.exe`, nối thêm vào cuối lệnh, ví dụ `--ai-days 30`. Với PowerShell, đặt ngay sau `cleanup.bat"` ở bên trong ngoặc nhọn (ví dụ `{ & "$d\cleanup.bat" --ai-days 30 }`), không đặt ở cuối dòng.
- **Quyền Administrator (Windows):** với các mục cần quyền quản trị, hãy mở Terminal (Admin), hoặc Command Prompt bằng "Run as administrator", trước khi dán lệnh.
- **Cập nhật:** chạy lại lệnh trên để tải bản mới nhất đè lên bản cũ.
- **Gỡ bỏ:** xóa thư mục `~/cleanup-disk` (Linux/macOS) hoặc `%USERPROFILE%\cleanup-disk` (Windows) và xóa thư mục báo cáo đã lưu (bằng phím `R` trong menu hoặc xóa thủ công theo bảng bên dưới).

### Chạy quyền root / Administrator (tự nguyện)

Công cụ **không tự nâng quyền**. Chỉ khi người dùng chủ động chạy bằng quyền cao thì mới mở rộng phạm vi quét (trên Windows, cache trình duyệt và dữ liệu lớn vẫn chỉ quét user hiện tại):

- Linux/macOS: `sudo ./cleanup.sh` (chỉ dùng khi bạn hiểu rõ các mục hệ thống sẽ được quét).
- Windows: mở Command Prompt với "Run as administrator" rồi chạy `cleanup.bat`.

Khi chạy quyền cao, chương trình hiển thị cảnh báo:

```text
[!] ĐANG CHẠY BẰNG QUYỀN ROOT/ADMIN: sẽ quét cả hệ thống và mọi tài khoản trên máy.
```

Cảnh báo lặp lại ở màn hình xác nhận xóa; mọi thao tác xóa vẫn yêu cầu xác nhận rõ ràng (mặc định không xóa).

## Menu

| Phím | Chức năng |
|---|---|
| `1` | Xem trước dung lượng có thể dọn |
| `2` | Xem thư mục chiếm nhiều dung lượng |
| `3` | Dọn tất cả phần an toàn (mục 4 đến 8) |
| `4` | Dọn log hệ thống, file tạm và danh sách mở gần đây |
| `5` | Dọn cache, log và đoạn chat cũ của ứng dụng AI |
| `6` | Dọn file rỗng và thư mục trống |
| `7` | Dọn cache của npm, Python, Go, Rust... |
| `8` | Dọn thùng rác |
| `9` | Dọn cache trình duyệt |
| `10` | Tìm và dọn dữ liệu lớn |
| `11` | Dọn bản cập nhật hệ điều hành |
| `R` | Xóa báo cáo đã lưu |
| `12` | Thoát (Q) |

- Prompt chính là `Chọn [1-12, R]: `. Phím `0`, chuỗi rỗng hoặc lựa chọn không hợp lệ sẽ in `Lựa chọn không hợp lệ.` và hiển thị lại menu. Phím `r`/`R` mở mục xóa báo cáo đã lưu. `q`/`Q` hoặc `12` thoát ngay lập tức.
- **Lưu ý đổi phím từ phiên bản cũ:** `0→1`, `9→2`, `1→3`, `2→4`, `3→5`, `4→6`, `5→7`, `6→8`, `8→10`, `7→12`. Đặc biệt, phím `1` trước đây thực hiện xóa nay chỉ **xem trước**; muốn dọn toàn bộ phần an toàn dùng phím `3`.
- Mục `1` (chỉ xem trước, không xóa) quét cả 8 phần (đánh số tiêu đề `1/8` đến `8/8`): 5 phần an toàn (`4`–`8`), rồi cache trình duyệt (`9`), dữ liệu lớn (`10`) và bản cập nhật hệ điều hành (`11`). Sau phần tổng kết tách riêng `Dọn được ở mục 3:` và `Dọn riêng ở mục 9 và 10:`, chương trình ghi rõ: `Để dọn, chọn mục 3 cho phần 1 đến 5, hoặc mục 9, 10, 11 cho phần 6, 7, 8.`
- Mục `3` chỉ quét các mục `4`–`8` (đánh số tiêu đề `1/5` đến `5/5`). Sau phần tổng kết, chương trình luôn ghi rõ: `Cache trình duyệt, dữ liệu lớn và bản cập nhật hệ điều hành được dọn riêng ở mục 9, 10, 11.`

## Phạm vi an toàn

- **Quét nông theo allowlist cố định:** mỗi root chỉ duyệt tối đa 1 cấp con trực tiếp (trừ các mẫu profile trình duyệt/IDE/session AI cố định đã khai báo). Không quét toàn bộ ổ đĩa hay home, không đệ quy tìm file.
- **Bỏ qua dự án:** thư mục có dấu hiệu dự án (`.git`, `.svn`, `.hg`, `package.json`, `pyproject.toml`, `Cargo.toml`, `go.mod`, `pom.xml`, `build.gradle`, `build.gradle.kts`, `composer.json`) bị bỏ qua khỏi dọn dẹp thông thường (kể cả trong thùng rác).
- **Bỏ qua symlink/junction/reparse point và mount point:** kiểm tra lại allowlist, symlink/reparse và cùng filesystem ngay trước khi xóa.
- **Không xóa:** config, auth, credentials, database/index (`*.db`, `*.sqlite`, `*.sqlite3`) — trừ hai ngoại lệ rất hẹp ở mục `5` là SQLite log của Codex (`logs_<chữ số>.sqlite` cùng `-wal`/`-shm` trong `~/.codex` và `~/.codex/sqlite`) và file hội thoại Antigravity (`<uuid>.db` cùng `-wal`/`-shm` cũ hơn ngưỡng ngày trong `conversations/` của đúng 3 root `~/.gemini/antigravity`, `~/.gemini/antigravity-cli`, `~/.gemini/antigravity-ide`) — bookmark/password/cookie/history trình duyệt, tài liệu người dùng, `Downloads`, file dự án, log đang hoạt động, package đã cài, `~/.m2/repository`, `~/.nuget/packages`, `~/.gem`, `~/.cargo/bin`, `node_modules`, `C:\ProgramData\Package Cache`, `/var/cache/pacman/pkg`.
- **Ngưỡng tuổi:**
  - File tạm/log xoay vòng/log hệ thống: cũ hơn **7 ngày**.
  - File 0 KB / thư mục rỗng: cũ hơn **24 giờ**.
  - Chat AI và log AI (mục `5`): mặc định cũ hơn **7 ngày** (có thể chỉnh bằng `--ai-days N`, từ `1` đến `3650`).
  - Recent list, cache thumbnail/browser/IDE (trừ log IDE), cache ứng dụng AI và SQLite log của Codex không áp ngưỡng tuổi; log IDE dùng ngưỡng 7 ngày.
- **Chống trùng lặp:** mỗi đường dẫn chỉ ghi một lần vào manifest tạm (Unix dùng bản ghi NUL phân tách tab; Windows dùng TSV UTF-8), chỉ tính tổng và xóa một lần.
- **Chống ký tự điều khiển:** đường dẫn chứa ký tự điều khiển bị từ chối; khi hiển thị được lọc để tránh lỗi terminal injection.
- **Xác nhận:** mục `3`–`8` mặc định `N` (chỉ `y`/`Y` mới xóa). Các mục có cảnh báo riêng (`9`, `10`, `11`, và thư mục dự án trong thùng rác ở mục `8`) bắt buộc gõ chính xác `XOA`.
- **Lỗi quyền/đang mở/thiếu thư mục:** in cảnh báo/bỏ qua mục đó và tiếp tục các mục khác, không làm sập chương trình.

## Các mục dọn dẹp và đường dẫn chính

### Mục 2 — Xem thư mục chiếm nhiều dung lượng

Với mỗi thư mục gốc tồn tại, công cụ ghi toàn bộ thư mục con trực tiếp (sắp xếp lớn nhất trước, kèm cảnh báo nếu có thư mục không đọc được) vào file `xem-thu-muc-lon.txt` trong thư mục báo cáo. Trên màn hình chỉ hiển thị tiêu đề và 3 thư mục con trực tiếp lớn nhất mỗi gốc (định dạng `  <size>  <path>`, đã lọc ký tự điều khiển) kèm dòng `Danh sách chi tiết đã lưu tại: <folder>`. Nếu không thể ghi file báo cáo (hoặc thư mục gốc là symlink/reparse point), công cụ tự động quay về in 10 thư mục con lớn nhất mỗi gốc trực tiếp trên màn hình. Không bao giờ theo symlink/reparse point hoặc vượt sang filesystem khác.

- **macOS:** `~`, `~/Library`, `~/Library/Application Support`, `~/Library/Caches`, `~/Library/Containers`.
- **Linux:** `~`, `~/.cache`, `~/.local/share`, `~/.config`, `~/.var/app`.
- **Windows:** `%USERPROFILE%`, `%LOCALAPPDATA%`, `%APPDATA%`, `%ProgramData%`.

Nếu có thư mục không đọc được do thiếu quyền, hiển thị `Một số thư mục không đọc được vì chưa đủ quyền, nên dung lượng có thể thấp hơn thực tế.` kèm hướng dẫn tương ứng (xem mục [Khi có thư mục không đọc được](#khi-có-thư-mục-không-đọc-được)).

### Mục 4 — Log hệ thống, file tạm và danh sách mở gần đây

Không bao gồm cache trình duyệt (đã chuyển sang mục `9`). Code, Cursor và JetBrains vẫn nằm ở đây.

- **Linux:** `${TMPDIR:-/tmp}`, `/var/tmp` (chỉ mục thuộc user hiện tại; cũ hơn 7 ngày), `~/.xsession-errors*`, `~/.local/share/xorg/*.log`, `~/.local/share/recently-used.xbel`, `~/.recently-used.xbel`, file `*.desktop` trực tiếp trong `~/.local/share/RecentDocuments` (KDE, không áp ngưỡng tuổi), `~/.cache/thumbnails`, cache/log của Code/Cursor (`Cache`, `CachedData`, `CachedExtensionVSIXs`, `Code Cache`, `GPUCache`, `DawnWebGPUCache`, `DawnGraphiteCache`, `logs`) và JetBrains (`caches`, `log`), file `~/.cache/*-updater/update.zip` cũ hơn 7 ngày (không bao giờ xóa `pending`).
- **macOS:** `~/Library/Logs`, chỉ các danh sách mở gần đây trong `~/Library/Application Support/com.apple.sharedfilelist` (file `com.apple.LSSharedFileList.Recent*.sfl`, `.sfl2`, `.sfl3`, `.sfl4` và thư mục `com.apple.LSSharedFileList.ApplicationRecentDocuments`; giữ nguyên các mục ghim như `FavoriteItems`, `FavoriteVolumes`, `FavoriteServers`, `ProjectsItems`, `iCloudItems`), `~/Library/Preferences/com.apple.recentitems.plist`, `~/Library/Caches/com.apple.QuickLook.thumbnailcache`, cache/log Code/Cursor và JetBrains, file `~/Library/Caches/*-updater/update.zip` cũ hơn 7 ngày (không bao giờ xóa `pending`). Nếu không đọc được thư mục `com.apple.sharedfilelist` do thiếu quyền, màn hình và báo cáo `1-he-thong.txt` sẽ in `Không đọc được danh sách mở gần đây.` kèm hướng dẫn cấp quyền một lần ở cuối. Không đưa Antigravity vào mục `4` để tránh trùng với mục `5` trên filesystem không phân biệt hoa/thường.
- **Windows:** `%TEMP%`, `%TMP%`, `%LOCALAPPDATA%\CrashDumps`, file `*.log`/`*.log.*`/`*.dmp` trong temp, `%APPDATA%\Microsoft\Windows\Recent\*.lnk` (danh sách Recent Places cũ) và `%APPDATA%\Microsoft\Windows\Recent\AutomaticDestinations\*.automaticDestinations-ms` (không xóa hai mục ghim Quick Access của File Explorer; mục ghim trong jump list riêng của ứng dụng bị xóa cùng danh sách đó, còn `CustomDestinations` chứa task/pin tùy chỉnh của ứng dụng thì không bị đụng tới), `%APPDATA%\Microsoft\Office\Recent\*.lnk`/`*.url`, `%LOCALAPPDATA%\Microsoft\Windows\Explorer\thumbcache_*.db`/`iconcache_*.db`, file cũ hơn 7 ngày trong `%LOCALAPPDATA%\Microsoft\Windows\WER\ReportArchive`, `ReportQueue` và `D3DSCache`, cache/log Code/Cursor và JetBrains, file `%LOCALAPPDATA%\*-updater\installer.exe` và `update.zip` cũ hơn 7 ngày (không bao giờ xóa `pending`).
- **Root/Administrator mở rộng:**
  - Linux: log xoay vòng/nén cũ hơn 7 ngày cấp trực tiếp trong `/var/log` (`*.gz`, `*.xz`, `*.bz2`, `*.old`, `*.1`..`*.9`, `*.log.[0-9]*`), file cũ hơn 7 ngày trong `/var/tmp`, `/tmp`, `/var/crash` (loại trừ thư mục hệ thống/socket/pipe/device đã khai báo), và root an toàn của mọi user `/home/*`.
  - macOS: log xoay vòng/nén cũ hơn 7 ngày trong `/Library/Logs`, `/private/var/log`; file cũ hơn 7 ngày trong `/private/tmp`, `/private/var/tmp`; root an toàn của mọi user `/Users/*`.
  - Windows: `C:\Windows\Temp`, `C:\Windows\Logs\CBS\CbsPersist_*.log`, `C:\Windows\Minidump\*.dmp`, WER `ReportArchive`/`ReportQueue`, `%SystemRoot%\Prefetch\*.pf` cũ hơn 7 ngày (Windows sẽ dựng lại các file này, dung lượng thu được ít và ứng dụng ít dùng có thể mở chậm hơn một lần), và root an toàn trong profile mọi user `C:\Users\*` (trừ Public/Default/Default User/All Users/Shared).

### Mục 5 — Ứng dụng AI

Áp dụng cho cả mục `1` (chỉ xem trước), mục `3` và mục `5`. Ngưỡng tuổi mặc định cho **chat AI và log AI** là **7 ngày** (có thể chỉnh bằng `--ai-days N` từ `1` đến `3650`).

- **Root ứng dụng:** `~/.claude`, `~/.antigravity`, `~/.antigravity-ide`, `~/.antigravity ide`, `~/.copilot`, `~/.opencode`, `~/.hermes`, `~/.codex` và các biến thể cache/data tương ứng theo nền tảng (`~/.cache`, `~/.local/share`; `~/Library/Caches`, `~/Library/Application Support`; `%LOCALAPPDATA%`, `%APPDATA%`).
- **Cache/tmp (không áp ngưỡng tuổi):** thư mục con tên `cache`, `caches`, `tmp`, `temp`, `code cache`, `gpucache`, `cacheddata`, `cachedextensionvsixs`, `dawnwebgpucache`, `dawngraphitecache`. Riêng `codex` không bao giờ chọn `tmp`, `temp` hoặc `.tmp`.
- **Log (ngưỡng `--ai-days`, mặc định 7 ngày):** thư mục `log`, `logs`, `debug` **không** bị chọn nguyên thư mục — chỉ chọn file con trực tiếp cũ hơn ngưỡng, và thư mục con trực tiếp khi **mọi thứ bên trong** đều cũ hơn ngưỡng. File `*.log` / `*.log.*` cấp root cũng phải cũ hơn ngưỡng.
- **Codex SQLite log (không áp ngưỡng tuổi):** chỉ `logs_<chữ số>.sqlite` và `-wal`/`-shm` đi kèm nằm trực tiếp trong `~/.codex` và `~/.codex/sqlite`. Xóa file chính trước; nếu xóa file chính lỗi thì giữ lại sidecar. Không bao giờ đụng `state_*`, `memories_*`, `goals_*`, `queue_*`, `codex-dev.db`.
- **Chat AI cũ (ngưỡng `--ai-days`, mặc định 7 ngày; xóa là không khôi phục được):**
  - **Codex:** `*.jsonl` trong `sessions/YYYY/MM/DD/` (đúng độ sâu, tên là chữ số) và trực tiếp trong `archived_sessions/`.
  - **Copilot:** thư mục con trực tiếp tên UUID trong `~/.copilot/session-state/` (chỉ khi thư mục và mọi thứ bên trong đều cũ hơn ngưỡng; không bao giờ chọn `.session-operation-locks` hoặc `session-store.db`).
  - **Antigravity:** `<uuid>.db` và `<uuid>.pb` trực tiếp trong `conversations/` của đúng 3 root: `~/.gemini/antigravity`, `~/.gemini/antigravity-cli`, `~/.gemini/antigravity-ide` (kèm `-wal`/`-shm` của `.db` được chọn; tuổi tính theo file mới nhất giữa `.db` và `-wal`; xóa file chính trước). Không đụng `tmp`, `brain`, `config`, `antigravity-backup`, `conversation_summaries.db`.
  - **Claude:** `projects/*/*.jsonl`, `todos/*.json`, và thư mục per-chat `projects/*/<uuid>/` (chỉ khi mọi thứ bên trong đều cũ hơn ngưỡng và file `<uuid>.jsonl` cạnh nó vắng mặt hoặc cũng cũ hơn ngưỡng; không bao giờ chọn `memory/`, `history.jsonl`, `file-history`, `sessions`, `plugins`, `skills`, `backups`).
  - **OpenCode & ứng dụng khác:** các quy tắc session cũ (không phải database/index). Riêng trên **macOS/Linux**, công cụ dọn các đoạn chat cũ trong `opencode.db` (một đoạn chat kèm các chat con tính là một) rồi nén (`VACUUM`), hoặc chỉ nén khi còn >= 20 MB trang trống. Các bảng `accounts`, `credentials` và `projects` luôn được giữ nguyên và không được đọc; bản thân file DB không bị xóa. Công cụ sẽ bỏ qua nếu OpenCode đang chạy, chạy quyền root, thiếu `sqlite3`/`opencode` hoặc thiếu `--standalone`, file DB là symlink/không thuộc user, dung lượng trống < 2x kích thước DB, `integrity_check` lỗi, hoặc sai cấu trúc bảng. Dung lượng hiển thị là ước tính và **không** cộng vào tổng dung lượng chung. Trên Windows chưa hỗ trợ dọn chat trong `opencode.db`.
- **Kiểm tra agent đang chạy:** bỏ qua toàn bộ mục của agent đang chạy (kiểm tra lúc quét và kiểm tra lại ngay trước khi xóa từng mục; cơ chế fail-closed nếu không xác định được trạng thái tiến trình). Mọi biến thể Antigravity (kể cả CLI `agy`) dùng chung một trạng thái. Trên macOS dùng `pgrep -a` để phát hiện cả tiến trình cha. Agent có dữ liệu bị bỏ qua sẽ in `  <Tên agent> đang mở, sẽ được bỏ qua` ở màn hình xem trước và file `2-ung-dung-ai.txt`.
- **Lưu ý hiển thị:** khi có chat AI được chọn, mục `1`, `3` và `5` in `  Lưu ý: các đoạn chat cũ hơn <N> ngày sẽ bị xóa vĩnh viễn.` Tên của các đoạn chat đã xóa có thể vẫn còn trong danh sách hiển thị của ứng dụng agent.

### Mục 6 — File rỗng và thư mục trống

- Phạm vi: các root an toàn của mục `4` (không gồm thư mục trình duyệt), cache/log/tmp ứng dụng AI (mục `5`), cache package (mục `7`).
- Chọn file thường 0 byte (không dùng kích thước khối đã cấp phát cho phép kiểm tra 0 byte) và thư mục rỗng có thời gian sửa đổi cũ hơn 24 giờ; xóa file trước, thư mục sau (thư mục chỉ xóa khi thực sự rỗng).

### Mục 7 — Cache của npm, Python, Go, Rust...

- Các root như `~/.npm/_cacache`, `~/.cache/yarn`, `~/.cache/pip`, `~/.cache/uv`, `~/.cache/pypoetry`, Go build/mod cache, Cargo `registry/cache`, `registry/src`, `git/db`, `git/checkouts`, Gradle `caches`/`daemon`, Composer, CocoaPods, NuGet HTTP cache, pnpm store, `Library/Caches/pnpm`, `.cache/pnpm`, `Library/Caches/typescript`, `.cache/typescript`, `Library/Caches/node-gyp`, `.cache/node-gyp`, `.nvm/.cache`, `Library/Caches/deno`, `.cache/deno`, Bun cache, Homebrew, và apt `.deb` (Linux) / dnf, yum (root).
- Windows: `%LOCALAPPDATA%\npm-cache\_cacache`, `%APPDATA%\npm-cache`, pnpm, `%LOCALAPPDATA%\pnpm-cache`, `%LOCALAPPDATA%\Microsoft\TypeScript`, `%LOCALAPPDATA%\node-gyp\Cache`, Yarn, Bun, pip, uv, Poetry, Go, Cargo, Gradle, Composer, NuGet; elevated áp dụng cho từng profile.
- Không xóa `~/.npm/_npx` hay corepack caches.
- Bỏ qua tên khóa (`lock`, `*.lock`, `*.lck`, `_locks`, `partial` của apt) và thư mục dự án.

### Mục 8 — Thùng rác

- **Phạm vi root (user hiện tại; elevated mở rộng cho tất cả user local với cùng quy tắc):**
  - **macOS:** `~/.Trash` và `<volume>/.Trashes/<uid>` cho mỗi ổ đĩa local được mount trực tiếp dưới `/Volumes` (bỏ qua symlink và filesystem mạng).
  - **Linux:** `~/.local/share/Trash/files`, `~/.local/share/Trash/info`, `~/.Trash`, cùng `<mount>/.Trash/<uid>` và `<mount>/.Trash-<uid>` (kèm `files` và `info`) cho các mount local, ghi được, không phải pseudo/network filesystem (có giải mã `\040` trong `/proc/self/mounts`).
  - **Windows:** `<drive>:\$Recycle.Bin\<SID>` trên mọi ổ đĩa Fixed hoặc Removable đang sẵn sàng (không quét ổ Network/CD). Không dùng `Clear-RecycleBin`.
- **Kiểm tra cùng filesystem:** xóa trên ổ ngoài kiểm tra cùng filesystem với chính root thùng rác của ổ đó (không so với `HOME`).
- **Thư mục dự án trong thùng rác:** không bao giờ bị xóa bởi mục `3` hay xác nhận thông thường của mục `8`, và dung lượng của chúng **không** tính vào tổng có thể giải phóng. Khi có, mục `1`, `3` và `8` in: `  Có <n> thư mục dự án trong thùng rác (<size>). Muốn xóa, hãy vào mục 8.` Trong mục `8`, sau xác nhận thông thường (dù trả lời gì), chương trình liệt kê các thư mục dự án kèm cảnh báo và yêu cầu gõ chính xác `XOA` (`Gõ XOA để xóa các thư mục dự án này: `).
- **Bảo toàn metadata đi kèm:** khi bỏ qua thư mục dự án hoặc bất kỳ mục nào, file metadata đi kèm cũng được giữ lại để vẫn có thể khôi phục (Linux: `info/<name>.trashinfo` đi với `files/<name>`; Windows: `$I<rest>` đi với `$R<rest>`). Metadata chỉ bị xóa cùng mục chính, hoặc khi là file mồ côi.
- **Thùng rác không đọc được:** thay vì hiển thị `0`, mục `1`, `3` và `8` in `  Không đọc được thùng rác.` (trên macOS bổ sung `  Nếu chỉ muốn dọn thùng rác, mở Finder và chọn Dọn sạch Thùng rác.`, và ở mục `1`/`3` bổ sung gợi ý vào mục `8`), và không in cảnh báo ra stderr giữa lúc thanh tiến trình đang chạy. Hướng dẫn cấp quyền được in một lần ở cuối màn hình (xem mục [Khi có thư mục không đọc được](#khi-có-thư-mục-không-đọc-được)). Trong báo cáo, `5-thung-rac.txt` ghi `Không đọc được thùng rác; có thể vẫn còn dữ liệu bên trong.` (không in số mục, tổng dung lượng hay `Không có mục nào.`, kèm hướng dẫn cấp quyền) và `tong-ket.txt` ghi `Thùng rác: không đọc được`. Nếu một số thùng rác đọc được nhưng có phần khác không đọc được, báo cáo giữ nguyên danh sách và bổ sung `Có thùng rác không đọc được; danh sách có thể thiếu.` cùng ghi chú `, có phần không đọc được` trong `tong-ket.txt`. Thùng rác đọc được nhưng trống vẫn hiển thị `0`.
- **Dọn thùng rác macOS bằng Finder (chỉ mục `8`):** khi không chạy bằng quyền `root`, `~/.Trash` (hoặc thùng rác khác) không đọc được và có sẵn `osascript`, mục `8` sẽ đề nghị dọn **toàn bộ** thùng rác bằng Finder mà không cần cấp Full Disk Access. Trước khi hỏi xác nhận `XOA`, công cụ hỏi Finder (chỉ đọc, chờ tối đa khoảng 30 giây) số mục và tổng `physical size` trong thùng rác (mục không có kích thước được đếm riêng, không coi là `0`); nếu thùng rác đang trống (`0` mục) thì báo và kết thúc ngay, nếu lỗi/hết giờ thì vẫn cho phép xác nhận như cũ. Lệnh dọn vẫn yêu cầu gõ chính xác `XOA` (tách riêng khỏi xác nhận `y/N` và prompt `XOA` của thư mục dự án), hoạt động cả khi quét được 0 mục, và **không** gọi lệnh dọn trước khi bạn gõ `XOA`. Khi chạy, macOS có thể hỏi quyền điều khiển Finder (`System Settings > Privacy & Security > Automation`); nếu bị từ chối (mã lỗi `-1743`), công cụ sẽ báo rõ nơi bật lại quyền. Thao tác xóa vĩnh viễn toàn bộ thùng rác, kể cả thư mục dự án và thùng rác của các ổ đĩa đang kết nối. Sau khi dọn, công cụ kiểm tra lại số mục trong thùng rác; chỉ khi xác nhận còn `0` mục mới in và ghi vào `ket-qua-xoa.txt` dung lượng từ thùng rác (khoảng/ít nhất, nếu đo được) cùng mức tăng dung lượng trống của ổ đĩa đo trước và sau (đo lại mỗi giây tối đa 10 giây cho APFS), không cộng hai con số này với nhau hay với phần khác. Mục `1` và `3` không bao giờ gọi Finder.

### Mục 9 — Cache trình duyệt

Tách hoàn toàn khỏi mục `4` và không nằm trong mục `3` hay mục `6` (vẫn được quét chỉ xem ở mục `1`). Trên macOS/Linux khi chạy quyền root, công cụ quét cả `HOME` hiện tại và các user local (từng user được đánh số riêng và ghi nhãn `(user: <tên>)` nếu khác `HOME` hiện tại); trên Windows vẫn chỉ quét user hiện tại (kể cả khi chạy quyền Administrator).

- **Phạm vi:** họ Chromium (Chrome, Chromium, Brave, Edge) chỉ quét `Cache`, `Code Cache`, `GPUCache` trong từng profile; Firefox chỉ quét `cache2`. Không bao giờ xóa mật khẩu, cookie, lịch sử, dấu trang, `Service Worker`, `IndexedDB`, `Local Storage` hay tiện ích mở rộng.
- **Cảnh báo & bảo vệ tiến trình:** hiển thị cảnh báo rõ trước khi hỏi xác nhận `XOA`. Trình duyệt đang chạy sẽ bị gắn nhãn `(đang mở, sẽ được bỏ qua)` và được kiểm tra lại ngay trước khi xóa từng đường dẫn (cơ chế fail-closed: nếu không xác định được trạng thái tiến trình thì coi như đang chạy).
- **Chọn mục:** nhập số mục cách nhau bằng dấu cách (Enter để hủy); chỉ gõ chính xác `XOA` mới xóa.

### Mục 10 — Dữ liệu lớn

Trên macOS/Linux khi chạy quyền root, công cụ quét cả `HOME` hiện tại và các user local (hiển thị đường dẫn đầy đủ, sắp xếp lớn nhất trước trên toàn bộ các user); trên Windows vẫn chỉ quét user hiện tại (kể cả khi chạy quyền Administrator). Chỉ liệt kê mục có dung lượng đã cấp phát >= 100 MB (có thể chỉnh bằng `CLEANUP_LARGE_MIN_BYTES`, mặc định `104857600`). Không bao giờ bị xóa bởi mục `3`.

| Mục | macOS (dưới `~`) | Linux (dưới `~`) | Windows | Kiểm tra app đang chạy | Ghi chú |
|---|---|---|---|---|---|
| Docker disk (file) | `Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw` | `.docker/desktop/vms/0/data/Docker.raw` | `%LOCALAPPDATA%\Docker\wsl\disk\docker_data.vhdx`, `Docker\wsl\data\ext4.vhdx` | Docker Desktop backend | Mất VĨNH VIỄN mọi image, container và volume (kể cả database) của Docker Desktop |
| Bộ cài hệ điều hành (file trực tiếp) | `Library/Parallels/Downloads/*.iso`; `Library/iTunes/iPhone Software Updates/*.ipsw` | — | — | — | Bộ cài hệ điều hành, cần thì phải tải lại |
| Bản ghi Antigravity (thư mục con trực tiếp) | `.gemini/antigravity-ide/browser_recordings/*`; `.gemini/antigravity/browser_recordings/*` | tương tự | `%USERPROFILE%\` tương tự | Antigravity GUI app | Bản ghi trình duyệt của Antigravity, xóa là không xem lại được |
| Trình duyệt kiểm thử (thư mục) | `Library/Caches/ms-playwright`, `Library/Caches/ms-playwright-go`, `Library/Caches/Cypress`, `.cache/puppeteer` | `.cache/ms-playwright`, `.cache/ms-playwright-go`, `.cache/Cypress`, `.cache/puppeteer` | `%LOCALAPPDATA%\ms-playwright`, `%LOCALAPPDATA%\ms-playwright-go`, `%LOCALAPPDATA%\Cypress\Cache`, `%USERPROFILE%\.cache\puppeteer` | — | Trình duyệt kiểm thử, phải cài lại trước khi chạy test |
| Model AI Chrome (thư mục) | `Library/Application Support/Google/Chrome/OptGuideOnDeviceModel` | `.config/google-chrome/OptGuideOnDeviceModel` | `%LOCALAPPDATA%\Google\Chrome\User Data\OptGuideOnDeviceModel` | Chrome | Model AI trong Chrome, Chrome có thể tự tải lại |
| Model AI (thư mục) | `.cache/huggingface/hub`, `.ollama/models` | tương tự | `%USERPROFILE%\` tương tự | `ollama` (cho `.ollama`) | Model AI đã tải, phải tải lại; model tự tạo sẽ mất |
| Xcode (thư mục) | `Library/Developer/Xcode/DerivedData`, `Library/Developer/Xcode/iOS DeviceSupport`, `Library/Developer/CoreSimulator/Caches` | — | — | Xcode | Dữ liệu build của Xcode, tự tạo lại khi build |
| Dữ liệu app đã gỡ cài đặt (thư mục, chỉ macOS) | Danh sách cố định gồm Cursor, ChatGPT Atlas, Messenger, Zalo, Visual Studio Code, Antigravity, Discord, Slack và `NoBackup` của container Teamfight Tactics (chỉ khi có marker plist `com.riotgames.league.teamfighttactics*.plist`; chỉ xóa `NoBackup`, không đụng container) | Chưa hỗ trợ (không xác định chắc chắn app AppImage/portable) | Chưa hỗ trợ | `<App>.app/Contents/` | Ứng dụng đã gỡ cài đặt; dữ liệu cục bộ như cài đặt, lịch sử, tin nhắn hoặc file chưa lưu sẽ mất vĩnh viễn |

**Quy tắc an toàn mục 10:**
- Sắp xếp lớn nhất trước, đánh số từ `1`, hiển thị `(đang mở, sẽ được bỏ qua)` nếu ứng dụng sở hữu đang chạy.
- Nhập số mục cách nhau bằng dấu cách (Enter để hủy). Bất kỳ token nào không phải số nguyên trong `1..n` sẽ từ chối toàn bộ lựa chọn và không xóa gì; số trùng chỉ tính một lần.
- Xác nhận phải gõ chính xác `XOA` (nhập `y`, chuỗi khác hoặc EOF đều hủy).
- Kiểm tra lại allowlist và trạng thái app đang chạy ngay trước khi xóa từng mục.
- Với ảnh đĩa sparse, dung lượng hiển thị là dung lượng block thực tế đã cấp phát (trên Windows nếu dùng fallback `Length` sẽ ghi chú `(kích thước tối đa)`).
- Trên macOS/Linux, nếu có vị trí dữ liệu lớn không đọc được hoặc không đo đủ (thiếu quyền), mục `1` phần `7/8`, mục `10` và báo cáo `du-lieu-lon.txt` sẽ liệt kê rõ thay vì âm thầm bỏ qua; các vị trí đó không bao giờ được chọn hay xóa.
- Với dữ liệu app đã gỡ cài đặt trên macOS, chỉ kiểm tra danh sách cố định (không đoán thư mục lạ) theo cơ chế fail-closed: nếu không đọc được thư mục ứng dụng, không đọc được `CFBundleIdentifier` hoặc Spotlight (`mdfind`) tắt/lỗi thì không liệt kê mục nào. Trạng thái cài đặt luôn được kiểm tra lại ngay trước khi xóa từng mục (app được cài lại giữa lúc quét và xóa sẽ bị bỏ qua).

### Mục 11 — Bản cập nhật hệ điều hành

Hiển thị dung lượng và ghi chú cho từng mục cập nhật. Không nằm trong mục `3` (vẫn được quét chỉ xem ở mục `1`, không tính vào tổng dung lượng).

- **Yêu cầu quyền:** nếu không chạy quyền root/Administrator, công cụ vẫn liệt kê danh sách nhưng in `Cần chạy bằng quyền root/Administrator để dọn các mục này.` và không cho chọn xóa.
- **Kiểm tra hệ điều hành đang bận cập nhật:** nếu phát hiện đang tải/cài đặt bản cập nhật hoặc chờ khởi động lại (hoặc kiểm tra bị lỗi — fail-closed), công cụ in `Hệ điều hành đang tải, cài hoặc chờ khởi động lại để cập nhật. Không dọn lúc này.` và không cho chọn xóa. Kiểm tra được chạy lại ngay trước từng thao tác.
  - **macOS:** có mục `*MacSoftwareUpdate*` trong `/System/Library/AssetsV2/downloadDir`, hoặc gói `*.asset` đang chờ cài trong `/System/Library/AssetsV2/com_apple_MobileAsset_MacSoftwareUpdate` (đọc `Info.plist`, so sánh phiên bản/build với hệ thống; thông tin không đọc được sẽ chặn dọn); tồn tại `/macOS Install Data` hoặc có tiến trình `InstallAssistant`.
  - **Linux:** tồn tại `/var/run/reboot-required`, hoặc có tiến trình `apt`, `apt-get`, `dpkg`, `dnf`, `yum`, `zypper`, `pacman`, `snap` đang chạy (không tính daemon nhàn rỗi `unattended-upgrade-shutdown` hay `snapd`).
  - **Windows:** tồn tại registry `RebootPending` (`Component Based Servicing`) hoặc `RebootRequired` (`WindowsUpdate\Auto Update`), hoặc tiến trình `TiWorker`, `SetupHost`, `Dism`.
- **Dung lượng giải phóng:** trên Windows, dung lượng ước tính hiển thị trước khi xóa là phần dung lượng trên đĩa dự kiến sẽ được giải phóng (có tính file sparse/nén và hard link). Sau khi xóa, dung lượng đã giải phóng luôn đo bằng khoảng trống ổ đĩa trước và sau khi chạy các lệnh hệ thống. Dung lượng không rõ in `chưa rõ`; không đọc được in `không đọc được`.

| Nền tảng | Mục có thể dọn | Cách thực hiện | Lưu ý |
|---|---|---|---|
| Linux (apt) | Gói mồ côi gồm kernel cũ | Xem trước từ `LC_ALL=C apt-get -s autoremove --purge`; chạy `apt-get -y autoremove --purge` | Kernel đang chạy được giữ lại |
| Linux (systemd) | Journal lưu trữ | Đo từ `journalctl --disk-usage`; chạy `journalctl --vacuum-time=30d` | Xóa log hệ thống cũ hơn 30 ngày |
| Linux (snap) | Revision đã tắt (`disabled`) | Từ `LC_ALL=C snap list --all`; chạy `snap remove <name> --revision=<rev>` (kiểm tra chặt chuỗi tên và revision) | Không quay lại bản trước được |
| macOS | `/Applications/Install macOS*.app` (thư mục thật, con trực tiếp) | Xóa qua cơ chế an toàn với allowlist riêng | Bộ cài macOS, cần thì phải tải lại |
| Windows | Nội dung `%SystemRoot%\SoftwareDistribution\Download` | Dừng `bits`/`wuauserv` nếu đang chạy, xóa con, luôn khởi động lại đúng dịch vụ đã dừng (kể cả khi lỗi) | Windows tự tải lại khi cần |
| Windows | Delivery Optimization cache | `Delete-DeliveryOptimizationCache -Force` nếu cmdlet tồn tại | Tự tạo lại khi cần |
| Windows | WinSxS | `Dism.exe /Online /Cleanup-Image /StartComponentCleanup` (không bao giờ dùng `/ResetBase`; dung lượng `chưa rõ`) | Có thể mất vài phút |
| Windows | `%SystemDrive%\Windows.old` | Dùng `cleanmgr.exe /sagerun:N` với `StateFlagsNNNN` riêng trên `VolumeCaches\Previous Installations`, luôn xóa giá trị sau khi xong (không bao giờ dùng `takeown`/`rd`) | KHÔNG quay lại được bản Windows trước |

### Các mục chỉ xem, không xóa (report-only)

Trong mục `11`, các mục dưới đây **chỉ hiển thị thông tin/dung lượng, không bao giờ bị xóa** vì do hệ điều hành hoặc trình quản lý gói tự quản lý và việc xóa trực tiếp dễ gây hỏng trạng thái cập nhật:

- **macOS:** `/System/Library/AssetsV2` (chỉ đo `downloadDir` và `*SoftwareUpdate*`) và `/Library/Updates` — hiển thị dưới tiêu đề *Các thư mục dưới đây do macOS tự quản lý, không cần xóa:* (khi không có mục nào dọn được, đọc đủ hai dung lượng và máy không bận cập nhật, công cụ in thêm `Không có bản cập nhật cũ nào cần dọn.`).
- **Linux:** gợi ý các lệnh để người dùng tự chạy khi có công cụ tương ứng (công cụ không tự chạy): `sudo dnf remove --oldinstallonly` (xóa các bản kernel cũ), `sudo paccache -r` (xóa gói cũ đã tải về, cần cài `pacman-contrib`), `flatpak uninstall --unused` (xóa thành phần Flatpak không còn dùng).
- **Windows:** `$WINDOWS.~BT` và `$Windows.~WS` — lý do: Windows tự quản lý; nên dùng *Cài đặt > Hệ thống > Bộ nhớ*.

## Khi có thư mục không đọc được

Khi công cụ gặp thư mục không đủ quyền để đọc (ở mục `1`, `2`, `3`, `4`, `8` hoặc `10`), màn hình và file báo cáo sẽ in hướng dẫn tương ứng tối đa một lần.

**Vì sao macOS cần cấp quyền cho thùng rác của chính bạn còn Windows và Linux thì không?** Trên Windows và Linux, tài khoản người dùng bình thường có thể đọc và dọn thùng rác của chính mình mà không cần quyền quản trị (quyền Administrator/root chỉ cần khi quét hoặc dọn thùng rác của tài khoản khác). Trên macOS, dù bạn sở hữu `~/.Trash` và `~/Library/Application Support/com.apple.sharedfilelist`, cơ chế bảo vệ quyền riêng tư (TCC) vẫn chặn các ứng dụng Terminal chưa có *Full Disk Access* — kể cả khi chạy bằng `sudo`. Vì vậy trên macOS bạn cần cấp Full Disk Access cho ứng dụng Terminal (hoặc ở mục `8` dùng Finder để dọn toàn bộ thùng rác với quyền điều khiển Finder một lần).

### macOS

```text
Cách cấp quyền để xem đầy đủ:
  1. Mở Cài đặt hệ thống > Quyền riêng tư & Bảo mật > Quyền truy cập đầy đủ vào ổ đĩa
     (tiếng Anh: System Settings > Privacy & Security > Full Disk Access)
  2. Bật công tắc cho <ứng dụng>. Nếu chưa có trong danh sách, bấm dấu + rồi chọn <ứng dụng> trong thư mục Ứng dụng.
  3. Thoát hẳn <ứng dụng> (Command + Q), mở lại rồi chạy lại công cụ.
  Mở nhanh trang cài đặt bằng lệnh:
     open "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
```

Tên `<ứng dụng>` được suy ra từ danh sách cố định qua `TERM_PROGRAM` (Terminal, iTerm, Visual Studio Code, Warp, Ghostty, WezTerm; mặc định `ứng dụng Terminal bạn đang dùng`). Kể cả khi chạy bằng `root`, macOS vẫn yêu cầu cấp quyền này.

### Linux

Nếu chưa chạy bằng `sudo`:

```text
Cách chạy với quyền cao hơn để xem đầy đủ:
  1. Thoát công cụ (chọn 12), giữ nguyên cửa sổ Terminal.
  2. Chạy lệnh sau rồi nhập mật khẩu máy (khi gõ, mật khẩu không hiện ra):
     sudo HOME="$HOME" bash "<đường dẫn tới cleanup.sh>"
  3. Chọn lại mục vừa chạy.
  Lưu ý: khi chạy bằng sudo, công cụ quét dữ liệu của mọi tài khoản trên máy. Hãy xem kỹ danh sách trước khi xóa.
```

Giữ `HOME="$HOME"` để công cụ vẫn xem đúng thư mục nhà của bạn thay vì `/root`. Nếu đã chạy bằng `sudo` mà vẫn còn thư mục không đọc được: `Một số thư mục được hệ điều hành bảo vệ nên không đọc được, kể cả khi có quyền cao nhất.`

### Windows

Nếu chưa chạy bằng quyền Administrator:

```text
Cách chạy với quyền Administrator để xem đầy đủ:
  1. Thoát công cụ (chọn 12).
  2. Bấm phím Windows, gõ cmd, bấm chuột phải vào Command Prompt rồi chọn Run as administrator (Chạy với tư cách quản trị viên).
  3. Bấm Yes (Có) khi Windows hỏi.
  4. Trong cửa sổ mới, chạy lệnh:
     "<đường dẫn đầy đủ tới cleanup.bat>"
  5. Chọn lại mục vừa chạy.
  Lưu ý: khi chạy bằng quyền Administrator, công cụ quét dữ liệu của mọi tài khoản trên máy. Hãy xem kỹ danh sách trước khi xóa.
```

Nếu đã chạy bằng quyền Administrator mà vẫn còn thư mục không đọc được: `Một số thư mục được hệ điều hành bảo vệ nên không đọc được, kể cả khi có quyền cao nhất.`

## File báo cáo

Khi chạy quét các mục `1`, `2`, `3`, `4`, `5`, `6`, `7`, `8` (kể cả bước thư mục dự án trong thùng rác), `9`, `10`, `11`, công cụ ghi danh sách chi tiết vào thư mục báo cáo riêng thay vì chỉ in trên màn hình.

- Với mục `1` (chỉ xem): quét 8 phần `1/8`–`8/8`, trên màn hình chỉ hiển thị tiêu đề, tổng từng phần, tên file chi tiết (không in đường dẫn) và đường dẫn thư mục báo cáo.
- Với các mục `3`, `4`, `5`, `6`, `7`, `8` (phần dọn thông thường): trên màn hình chỉ hiển thị tiêu đề, tổng dung lượng, số mục, tên file chi tiết và đường dẫn thư mục báo cáo (trước bước xác nhận xóa `y/N`).
- Với mục `2`: màn hình chỉ hiển thị 3 thư mục con lớn nhất mỗi gốc và đường dẫn thư mục báo cáo (hoặc 10 mục mỗi gốc nếu không ghi được file).
- Với các mục `9`, `10`, `11` và bước thư mục dự án trong thùng rác của mục `8`: danh sách **vẫn giữ trên màn hình** để bạn chọn mục, kèm đường dẫn thư mục báo cáo trước lời nhắc chọn (riêng bước dự án trong mục `8` chỉ in thêm `  Chi tiết: du-an-trong-thung-rac.txt` vì đường dẫn đã in trước đó). Nếu không tìm thấy mục nào, công cụ không tạo thư mục báo cáo.

### Vị trí lưu báo cáo

Công cụ tự chọn thư mục gốc dựa trên cách cài đặt (không có biến môi trường ghi đè):

| Chế độ | macOS | Linux | Windows |
|---|---|---|---|
| `git clone` (có `.git` cạnh script) | `<project>/tmp` | `<project>/tmp` | `<project>\tmp` |
| Tải bằng `curl` (không có `.git`) | `$HOME/Library/Application Support/cleanup-disk` | `$HOME/.local/state/cleanup-disk` | `%LOCALAPPDATA%\cleanup-disk` |

> **Lưu ý riêng tư:** file báo cáo chứa đường dẫn file trên máy của bạn. Hãy kiểm tra trước khi chia sẻ cho người khác.
>
> **Lưu ý khi dùng `sudo` trên Linux:** ở chế độ tải bằng `curl`, `HOME` thường là `/root` nên báo cáo sẽ được lưu dưới `/root/.local/state/cleanup-disk`.

### Cấu trúc thư mục và file

Mỗi lần quét tạo một thư mục mới theo dạng `<root>/yyyymmdd/hhmmss-N` (`N` bắt đầu từ `1` và tăng dần nếu trùng giây, không bao giờ tái sử dụng thư mục cũ):

- `1-he-thong.txt` — log hệ thống, file tạm và danh sách mở gần đây
- `2-ung-dung-ai.txt` — cache/log ứng dụng AI, SQLite log của Codex và chat AI cũ hơn ngưỡng `--ai-days` (mặc định 7 ngày)
- `3-file-0kb.txt` — file 0 KB và thư mục rỗng
- `4-package-cache.txt` — package cache
- `5-thung-rac.txt` — thùng rác
- `du-an-trong-thung-rac.txt` — thư mục dự án trong thùng rác (mục `8`, lưu cùng thư mục phiên của mục `8`)
- `xem-thu-muc-lon.txt` — toàn bộ thư mục con trực tiếp mỗi gốc và cảnh báo thiếu quyền (mục `2`)
- `cache-trinh-duyet.txt` — danh sách trình duyệt kèm các thư mục cache và dung lượng (mục `1` phần `6/8` và mục `9`)
- `du-lieu-lon.txt` — danh sách dữ liệu lớn kèm ghi chú (mục `1` phần `7/8` và mục `10`)
- `cap-nhat-he-dieu-hanh.txt` — danh sách bản cập nhật hệ điều hành và các mục chỉ xem (mục `1` phần `8/8` và mục `11`)
- `tong-ket.txt` — số mục, dung lượng từng phần và tổng kết chung (mục `1` gồm cả 8 phần tách phần an toàn/chọn riêng; mục `3`–`8`)
- `ket-qua-xoa.txt` — chỉ tạo khi bạn xác nhận xóa; lưu từng dòng `[ĐÃ XÓA]`/`[BỎ QUA]`/`[LỖI]` (kèm lý do như `[BỎ QUA - ĐANG CHẠY]` hoặc hệ điều hành đang bận cập nhật) và dung lượng đã giải phóng. Ở mục `8`, bước xóa thư mục dự án sẽ ghi nối (append) vào cuối file `ket-qua-xoa.txt` đã có, không ghi đè.

Nếu không thể tạo thư mục hoặc ghi file báo cáo (hoặc phát hiện symlink/reparse point), công cụ sẽ in cảnh báo và tự động quay về hiển thị toàn bộ danh sách trực tiếp trên màn hình để bạn vẫn xem được trước khi xác nhận (mục `2` quay về hiển thị 10 thư mục con lớn nhất mỗi gốc). Kết quả lệnh hệ thống ở mục `11` (`apt-get`, `Dism.exe`...) vẫn hiển thị trực tiếp trên màn hình.

### Xóa báo cáo cũ (phím `R`)

Chọn `R` ở menu chính để xem số báo cáo, tổng dung lượng và xác nhận xóa (`y/N`, mặc định không xóa). Công cụ chỉ xóa rất hẹp đúng các thư mục `<8 chữ số>/<6 chữ số>-<số>` và đúng các file báo cáo liệt kê ở trên (không dùng xóa đệ quy). Các file cá nhân của bạn trong `tmp/` hoặc file lạ nằm trong thư mục báo cáo đều được giữ lại và báo rõ.

## Ghi chú kỹ thuật

- Unix dùng chung thư viện `sh/lib/common.sh` (manifest NUL, kiểm tra allowlist/symlink, định dạng byte 1024-based bằng `awk`), entry `cleanup.sh` chỉ menu/tổng hợp/điều phối.
- Windows dùng batch cho menu/điều phối/xóa và PowerShell có sẵn cho số học 64-bit, định dạng dung lượng, đọc/ghi manifest UTF-8, kiểm tra reparse point, dung lượng ổ đĩa và SID thùng rác. Mọi script PowerShell là chuỗi tĩnh, dữ liệu truyền qua biến môi trường `CLEANUP_*`, không ghép đường dẫn vào lệnh; khi PowerShell không khả dụng, nhóm quét tương ứng báo cảnh báo và bỏ qua thay vì crash.

## Ghi chú kiểm chứng

Các lệnh kiểm tra:

```bash
/bin/bash -n cleanup.sh sh/lib/*.sh
/bin/bash tests/unix/test_core.sh
/bin/bash tests/unix/test_allowlist.sh
/bin/bash tests/unix/test_ai_chats_logs.sh
/bin/bash tests/unix/test_trash.sh
/bin/bash tests/unix/test_browser_osupdate.sh
/bin/bash tests/unix/test_report.sh
python3 tests/windows/check_static.py
```

- **Unix:** kiểm tra trong thư mục cách ly (`HOME`, `TMPDIR` trỏ vào sandbox `mktemp -d`), với lệnh hệ thống được giả lập (stub). Không chạy thử trên dữ liệu thật.
- **Windows:** chỉ được kiểm tra tĩnh bằng `tests/windows/check_static.py` (**chưa chạy trên Windows thật**). Khuyến nghị chạy thử mục `1` (chỉ xem trước, không xóa) và mục `2` (chỉ xem dung lượng) trên Windows thật trước khi dọn dẹp.
