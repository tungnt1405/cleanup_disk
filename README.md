# Dọn dẹp ổ đĩa đa nền tảng (Disk Cleanup)

Công cụ CLI an toàn để giải phóng dung lượng trên Windows (`cleanup.bat`) và Linux/macOS (`cleanup.sh`), giao diện tiếng Việt UTF-8. Công cụ chỉ quét allowlist cố định, hiển thị dung lượng trước khi xóa và chỉ xóa sau khi người dùng xác nhận `y`.

## Yêu cầu hệ thống

- **Windows:** Windows 10/11 có sẵn `cmd.exe` và Windows PowerShell (`powershell`). Các file `.bat` dùng `chcp 65001` (UTF-8), xuống dòng CRLF.
- **Linux/macOS:** `bash` 3.2 trở lên (macOS mặc định), các lệnh có sẵn `find`, `du`, `df`, `rm`, `stat`, `tr`, `awk`. Không cần cài thêm dependency.
- Không cần mạng; công cụ không tự cập nhật và không gọi `sudo`/UAC.

## Cách chạy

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

### Chạy quyền root / Administrator (tự nguyện)

Công cụ **không tự nâng quyền**. Chỉ khi người dùng chủ động chạy bằng quyền cao thì mới mở rộng phạm vi quét:

- Linux/macOS: `sudo ./cleanup.sh` (chỉ dùng khi bạn hiểu rõ các mục hệ thống sẽ được quét).
- Windows: mở Command Prompt với "Run as administrator" rồi chạy `cleanup.bat`.

Khi chạy quyền cao, chương trình hiển thị cảnh báo:

```text
[!] ĐANG CHẠY QUYỀN ROOT/ADMIN - quét sâu hệ thống và tất cả user local.
```

Cảnh báo lặp lại ở màn hình xác nhận xóa; mọi thao tác xóa vẫn yêu cầu nhập `y`/`Y` (mặc định `N`).

## Menu

| Phím | Chức năng |
|---|---|
| `0` | Kiểm tra (chỉ quét, **không xóa**): quét nhóm 2–6, hiển thị từng nhóm, tổng từng nhóm, tổng dung lượng có thể giải phóng, dung lượng còn trống hiện tại và dự kiến sau khi dọn. |
| `1` | Quét tất cả nhóm 2–6, hiển thị danh sách và tổng, hỏi xác nhận `y/N`; chỉ `y`/`Y` mới xóa toàn bộ mục đã quét. |
| `2` | Chỉ quét/xóa nhóm log hệ thống, file tạm, file mở gần nhất và cache an toàn. |
| `3` | Chỉ quét/xóa cache/log/tmp của ứng dụng AI (Claude, Antigravity, Copilot, OpenCode, Hermes) và session AI cũ hơn 30 ngày. |
| `4` | Chỉ quét/xóa file 0 KB và thư mục rỗng cũ hơn 24 giờ trong các root an toàn. |
| `5` | Chỉ quét/xóa package cache (npm, pnpm, Yarn, Bun, pip, uv, Poetry, Go, Rust/Cargo, Homebrew, Gradle, Composer, CocoaPods, NuGet, apt/dnf/yum khi phù hợp). |
| `6` | Chỉ quét/xóa thùng rác (user hiện tại; root/Administrator: tất cả user local). |
| `7` | Thoát ứng dụng (nhập `Q`/`q` để thoát; phím khác quay lại menu). |
| `q` / `Q` | Thoát nhanh từ menu chính. |

Cuối mỗi thao tác chương trình in `Nhấn Enter để quay lại menu chính...` và chờ Enter. Mục `7` in `Nhập Q để thoát, phím khác để quay lại menu: `; nhập `Q`/`q` để thoát, phím khác quay lại menu. Lựa chọn menu không hợp lệ sẽ hiển thị `Lựa chọn không hợp lệ.` và mở lại menu.

## Phạm vi an toàn

- **Quét nông theo allowlist cố định:** mỗi root chỉ duyệt tối đa 1 cấp con trực tiếp (trừ các mẫu profile trình duyệt/IDE/session AI cố định đã khai báo). Không quét toàn bộ ổ đĩa hay home, không đệ quy tìm file.
- **Bỏ qua dự án:** thư mục có dấu hiệu dự án (`.git`, `.svn`, `.hg`, `package.json`, `pyproject.toml`, `Cargo.toml`, `go.mod`, `pom.xml`, `build.gradle`, `build.gradle.kts`, `composer.json`) bị bỏ qua hoàn toàn, kể cả log/file 0 KB/file AI bên trong.
- **Bỏ qua symlink/junction/reparse point và mount point:** kiểm tra lại allowlist và symlink/reparse ngay trước khi xóa.
- **Không xóa:** config, auth, credentials, database/index (`*.db`, `*.sqlite`, `*.sqlite3`), bookmark/password/history trình duyệt, tài liệu người dùng, `Downloads`, file dự án, log đang hoạt động, package đã cài, `~/.m2/repository`, `~/.nuget/packages`, `~/.gem`, `~/.cargo/bin`, `node_modules`, `C:\ProgramData\Package Cache`, `/var/cache/pacman/pkg`.
- **Ngưỡng tuổi:**
  - File tạm/log xoay vòng/log hệ thống: cũ hơn **7 ngày**.
  - File 0 KB / thư mục rỗng: cũ hơn **24 giờ**.
  - Session AI cũ: cũ hơn **30 ngày** (chỉ file thường đúng mẫu allowlist, không phải database/index).
  - Recent list, cache thumbnail/browser/IDE (trừ log IDE) và cache ứng dụng AI không áp ngưỡng tuổi; log IDE dùng ngưỡng 7 ngày.
- **Chống trùng lặp:** mỗi đường dẫn chỉ ghi một lần vào manifest tạm (Unix dùng bản ghi NUL phân tách tab; Windows dùng TSV UTF-8), chỉ tính tổng và xóa một lần ngay cả khi xuất hiện ở nhiều nhóm.
- **Chống ký tự điều khiển:** đường dẫn chứa ký tự điều khiển bị từ chối; khi hiển thị được lọc để tránh lỗi terminal injection.
- **Xác nhận:** mặc định `N`; chỉ `y`/`Y` mới xóa; danh sách và tổng dung lượng luôn hiển thị trước khi hỏi.
- **Lỗi quyền/đang mở/thiếu thư mục:** in cảnh báo/bỏ qua mục đó và tiếp tục các mục khác, không làm sập chương trình.

## Các nhóm dọn dẹp và đường dẫn chính

### Nhóm 2 — Log hệ thống, file tạm, file mở gần nhất và cache an toàn

- **Linux:** `${TMPDIR:-/tmp}`, `/var/tmp` (chỉ mục thuộc user hiện tại; cũ hơn 7 ngày), `~/.xsession-errors*`, `~/.local/share/xorg/*.log`, `~/.local/share/recently-used.xbel`, `~/.recently-used.xbel`, `~/.cache/thumbnails`, cache Chrome/Chromium/Brave/Firefox, cache/log của Code/Cursor và JetBrains (`Cache`, `CachedData`, `logs`, `caches`, `log`).
- **macOS:** `~/Library/Logs`, `~/Library/Application Support/com.apple.sharedfilelist`, `~/Library/Preferences/com.apple.recentitems.plist`, `~/Library/Caches/com.apple.QuickLook.thumbnailcache`, `~/Library/Caches/...` cache trình duyệt và Code/Cursor/JetBrains.
- **Windows:** `%TEMP%`, `%TMP%`, `%LOCALAPPDATA%\CrashDumps`, file `*.log`/`*.log.*`/`*.dmp` trong temp, `%APPDATA%\Microsoft\Windows\Recent` (shortcut `.lnk`/`*.automaticDestinations-ms`), `%LOCALAPPDATA%\Microsoft\Windows\Explorer\thumbcache_*.db`, cache Chrome/Edge/Brave/Chromium/Firefox, cache/log Code/Cursor/JetBrains.
- **Root/Administrator mở rộng:**
  - Linux: log xoay vòng/nén cũ hơn 7 ngày cấp trực tiếp trong `/var/log` (`*.gz`, `*.xz`, `*.bz2`, `*.old`, `*.1`..`*.9`, `*.log.[0-9]*`), file cũ hơn 7 ngày trong `/var/tmp`, `/tmp`, `/var/crash` (loại trừ thư mục hệ thống/socket/pipe/device đã khai báo), và root an toàn của mọi user `/home/*`.
  - macOS: log xoay vòng/nén cũ hơn 7 ngày trong `/Library/Logs`, `/private/var/log`; file cũ hơn 7 ngày trong `/private/tmp`, `/private/var/tmp`; root an toàn của mọi user `/Users/*`.
  - Windows: `C:\Windows\Temp`, `C:\Windows\Logs\CBS\CbsPersist_*.log`, `C:\Windows\Minidump\*.dmp`, WER `ReportArchive`/`ReportQueue`, và root an toàn trong profile mọi user `C:\Users\*` (trừ Public/Default/Default User/All Users/Shared).

### Nhóm 3 — Ứng dụng AI

- Root ứng dụng: `~/.claude`, `~/.antigravity`, `~/.copilot`, `~/.opencode`, `~/.hermes` và các biến thể cache/data tương ứng theo nền tảng (`~/.cache`, `~/.local/share`; `~/Library/Caches`, `~/Library/Application Support`; `%LOCALAPPDATA%`, `%APPDATA%`).
- Chỉ dọn thư mục con tên `cache`, `caches`, `log`, `logs`, `tmp`, `temp`, `debug` và file `*.log`, `*.log.*` cấp trực tiếp trong root ứng dụng.
- Session AI cũ hơn 30 ngày: Claude `projects/*/*.jsonl`, `todos/*.json`; các ứng dụng khác trong `sessions`, `session-state`, `history`, `chats`, `conversations` (tối đa 1 cấp con, chỉ file thường không phải database/index).

### Nhóm 4 — File và thư mục thừa (0 KB)

- Phạm vi: các root an toàn của nhóm 2 (temp/cache/log/thumbnail/IDE), cache/log/tmp ứng dụng AI, cache package nhóm 5.
- Chọn file thường 0 byte và thư mục rỗng có thời gian sửa đổi cũ hơn 24 giờ; xóa file trước, thư mục sau (thư mục chỉ xóa khi thực sự rỗng).

### Nhóm 5 — Package cache

- Các root như `~/.npm/_cacache`, `~/.cache/yarn`, `~/.cache/pip`, `~/.cache/uv`, `~/.cache/pypoetry`, Go build/mod cache, Cargo `registry/cache`, `registry/src`, `git/db`, `git/checkouts`, Gradle `caches`/`daemon`, Composer, CocoaPods, NuGet HTTP cache, pnpm store, Bun cache, Homebrew, và apt `.deb` (Linux) / dnf, yum (root).
- Windows: `%LOCALAPPDATA%\npm-cache\_cacache`, `%APPDATA%\npm-cache`, pnpm, Yarn, Bun, pip, uv, Poetry, Go, Cargo, Gradle, Composer, NuGet; elevated áp dụng cho từng profile.
- Bỏ qua tên khóa (`lock`, `*.lock`, `*.lck`, `_locks`, `partial` của apt) và thư mục dự án.

### Nhóm 6 — Thùng rác

- Linux: `~/.local/share/Trash/files`, `~/.local/share/Trash/info`, `~/.Trash`.
- macOS: `~/.Trash`.
- Windows: nội dung `%SystemDrive%\$Recycle.Bin\<SID>` của user hiện tại (trừ `desktop.ini`); elevated mở rộng cho các SID profile local qua `Win32_UserProfile`. Công cụ **không dùng** `Clear-RecycleBin` mà duyệt trực tiếp allowlist `$Recycle.Bin\<SID>` để đồng bộ với manifest và hiển thị/xác nhận trước khi xóa.

## Ghi chú kỹ thuật

- Unix dùng chung thư viện `sh/lib/common.sh` (manifest NUL, kiểm tra allowlist/symlink, định dạng byte 1024-based bằng `awk`), entry `cleanup.sh` chỉ menu/tổng hợp/điều phối.
- Windows dùng batch cho menu/điều phối/xóa và PowerShell có sẵn cho số học 64-bit, định dạng dung lượng, đọc/ghi manifest UTF-8, kiểm tra reparse point, dung lượng ổ đĩa và SID thùng rác. Mọi script PowerShell là chuỗi tĩnh, dữ liệu truyền qua biến môi trường `CLEANUP_*`, không ghép đường dẫn vào lệnh; khi PowerShell không khả dụng, nhóm quét tương ứng báo cảnh báo và bỏ qua thay vì crash.

## Ghi chú kiểm chứng

- **Unix:** đã chạy kiểm tra trong thư mục cách ly (`HOME`, `TMPDIR` trỏ vào sandbox tạm) cho các hàm common, quét/xóa nhóm AI, quét nhóm 2/4/5/6, menu `0`, `3`, `2` (hủy), `7`; đã chạy `bash -n cleanup.sh sh/lib/*.sh`.
- **Windows:** chỉ kiểm tra tĩnh (`file` UTF-8/CRLF, đủ nhánh `scan`/`clean`/`is_allowed`/`cache_roots`, kiểm tra SID/`desktop.ini`, không có placeholder) vì môi trường phiên làm việc hiện tại không có Windows. Khuyến nghị chạy thử mục `0` (chỉ quét, không xóa) trên Windows thật trước khi dọn dẹp.
- Không chạy thử xóa trên dữ liệu thật; không tự động commit thay đổi (`autoCommit=false`).
