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
| `0` | Kiểm tra (chỉ quét, **không xóa**): quét mục 2–6 (đánh số `1/5` đến `5/5`), hiển thị từng mục, tổng từng phần, tổng dung lượng có thể giải phóng, dung lượng còn trống hiện tại và dự kiến sau khi dọn. |
| `1` | Quét tất cả mục 2–6 (đánh số `1/5` đến `5/5`), hiển thị danh sách và tổng, hỏi xác nhận `y/N`; chỉ `y`/`Y` mới xóa toàn bộ mục đã quét. |
| `2` | Chỉ quét/xóa log hệ thống, file tạm, file mở gần nhất và cache an toàn (`1/1`). |
| `3` | Chỉ quét/xóa cache/log/tmp của ứng dụng AI (Claude, Antigravity, Antigravity IDE, Copilot, OpenCode, Hermes, Codex) và session AI cũ hơn 30 ngày (`1/1`). |
| `4` | Chỉ quét/xóa file 0 KB và thư mục rỗng cũ hơn 24 giờ trong các root an toàn (`1/1`). |
| `5` | Chỉ quét/xóa package cache (npm, pnpm, Yarn, Bun, pip, uv, Poetry, Go, Rust/Cargo, Homebrew, Gradle, Composer, CocoaPods, NuGet, TypeScript, node-gyp, nvm, Deno, apt/dnf/yum khi phù hợp) (`1/1`). |
| `6` | Chỉ quét/xóa thùng rác (user hiện tại; root/Administrator: tất cả user local) (`1/1`). |
| `7` | Thoát ứng dụng ngay lập tức. |
| `8` | Tìm dữ liệu lớn và chọn từng mục để xóa (`1/1`; không nằm trong mục `0` và `1`). |
| `9` | Phân tích dung lượng thư mục (chỉ xem, không xóa). |
| `q` / `Q` | Thoát nhanh từ menu chính. |

Cuối mỗi thao tác chương trình in `Nhấn Enter để quay lại menu chính...` và chờ Enter. Prompt chính là `Chọn [0-9]: `. Mục `0` và `1` chỉ bao gồm mục 2–6. Tiêu đề khi chạy được đánh số theo vị trí trong lần chạy hiện tại, bắt đầu từ 1 dạng `i/n`: mục `0` và `1` đánh số `1/5` đến `5/5` (theo thứ tự mục 2, 3, 4, 5, 6); khi chạy riêng mục 2–6 hoặc 8 sẽ đánh số `1/1`. Mục `7` thoát ngay lập tức. Lựa chọn menu không hợp lệ sẽ hiển thị `Lựa chọn không hợp lệ.` và mở lại menu.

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

## Các mục dọn dẹp và đường dẫn chính

### Mục 2 — Log hệ thống, file tạm, file mở gần nhất và cache an toàn

- **Linux:** `${TMPDIR:-/tmp}`, `/var/tmp` (chỉ mục thuộc user hiện tại; cũ hơn 7 ngày), `~/.xsession-errors*`, `~/.local/share/xorg/*.log`, `~/.local/share/recently-used.xbel`, `~/.recently-used.xbel`, `~/.cache/thumbnails`, cache Chrome/Chromium/Brave/Microsoft Edge (`.cache/microsoft-edge`) với `Cache`, `Code Cache`, `GPUCache`, Firefox `cache2`, cache/log của Code/Cursor (`Cache`, `CachedData`, `CachedExtensionVSIXs`, `Code Cache`, `GPUCache`, `DawnWebGPUCache`, `DawnGraphiteCache`, `logs`) và JetBrains (`caches`, `log`), file `~/.cache/*-updater/update.zip` cũ hơn 7 ngày (không bao giờ xóa `pending`).
- **macOS:** `~/Library/Logs`, `~/Library/Application Support/com.apple.sharedfilelist`, `~/Library/Preferences/com.apple.recentitems.plist`, `~/Library/Caches/com.apple.QuickLook.thumbnailcache`, `~/Library/Caches/...` cache Chrome/Chromium/Brave/Microsoft Edge (`Library/Caches/Microsoft Edge`) với `Cache`, `Code Cache`, `GPUCache`, Firefox `cache2`, cache/log Code/Cursor (`Cache`, `CachedData`, `CachedExtensionVSIXs`, `Code Cache`, `GPUCache`, `DawnWebGPUCache`, `DawnGraphiteCache`, `logs`) và JetBrains, file `~/Library/Caches/*-updater/update.zip` cũ hơn 7 ngày (không bao giờ xóa `pending`). Không đưa Antigravity vào mục 2 để tránh trùng với mục 3 trên filesystem không phân biệt hoa/thường.
- **Windows:** `%TEMP%`, `%TMP%`, `%LOCALAPPDATA%\CrashDumps`, file `*.log`/`*.log.*`/`*.dmp` trong temp, `%APPDATA%\Microsoft\Windows\Recent` (shortcut `.lnk`/`*.automaticDestinations-ms`), `%LOCALAPPDATA%\Microsoft\Windows\Explorer\thumbcache_*.db`, cache Chrome/Edge/Brave/Chromium/Firefox, cache/log Code/Cursor (`Cache`, `CachedData`, `CachedExtensionVSIXs`, `Code Cache`, `GPUCache`, `DawnWebGPUCache`, `DawnGraphiteCache`, `logs`) và JetBrains, file `%LOCALAPPDATA%\*-updater\installer.exe` và `update.zip` cũ hơn 7 ngày (không bao giờ xóa `pending`).
- **Root/Administrator mở rộng:**
  - Linux: log xoay vòng/nén cũ hơn 7 ngày cấp trực tiếp trong `/var/log` (`*.gz`, `*.xz`, `*.bz2`, `*.old`, `*.1`..`*.9`, `*.log.[0-9]*`), file cũ hơn 7 ngày trong `/var/tmp`, `/tmp`, `/var/crash` (loại trừ thư mục hệ thống/socket/pipe/device đã khai báo), và root an toàn của mọi user `/home/*`.
  - macOS: log xoay vòng/nén cũ hơn 7 ngày trong `/Library/Logs`, `/private/var/log`; file cũ hơn 7 ngày trong `/private/tmp`, `/private/var/tmp`; root an toàn của mọi user `/Users/*`.
  - Windows: `C:\Windows\Temp`, `C:\Windows\Logs\CBS\CbsPersist_*.log`, `C:\Windows\Minidump\*.dmp`, WER `ReportArchive`/`ReportQueue`, và root an toàn trong profile mọi user `C:\Users\*` (trừ Public/Default/Default User/All Users/Shared).

### Mục 3 — Ứng dụng AI

- Root ứng dụng: `~/.claude`, `~/.antigravity`, `~/.antigravity-ide`, `~/.antigravity ide`, `~/.copilot`, `~/.opencode`, `~/.hermes`, `~/.codex` và các biến thể cache/data tương ứng theo nền tảng (`~/.cache`, `~/.local/share`; `~/Library/Caches`, `~/Library/Application Support`; `%LOCALAPPDATA%`, `%APPDATA%`). Không thêm `gemini` (không bao giờ xóa `~/.gemini/tmp`).
- Chỉ dọn thư mục con tên `cache`, `caches`, `log`, `logs`, `tmp`, `temp`, `debug`, `code cache`, `gpucache`, `cacheddata`, `cachedextensionvsixs`, `dawnwebgpucache`, `dawngraphitecache` và file `*.log`, `*.log.*` cấp trực tiếp trong root ứng dụng. Riêng `codex` không bao giờ chọn `tmp`/`temp`.
- Session AI cũ hơn 30 ngày: Claude `projects/*/*.jsonl`, `todos/*.json`; các ứng dụng khác trong `sessions`, `session-state`, `history`, `chats`, `conversations` (tối đa 1 cấp con, chỉ file thường không phải database/index).

### Mục 4 — File và thư mục thừa (0 KB)

- Phạm vi: các root an toàn của mục 2 (temp/cache/log/thumbnail/IDE), cache/log/tmp ứng dụng AI, cache package mục 5.
- Chọn file thường 0 byte (không dùng kích thước khối đã cấp phát cho phép kiểm tra 0 byte) và thư mục rỗng có thời gian sửa đổi cũ hơn 24 giờ; xóa file trước, thư mục sau (thư mục chỉ xóa khi thực sự rỗng).

### Mục 5 — Package cache

- Các root như `~/.npm/_cacache`, `~/.cache/yarn`, `~/.cache/pip`, `~/.cache/uv`, `~/.cache/pypoetry`, Go build/mod cache, Cargo `registry/cache`, `registry/src`, `git/db`, `git/checkouts`, Gradle `caches`/`daemon`, Composer, CocoaPods, NuGet HTTP cache, pnpm store, `Library/Caches/pnpm`, `.cache/pnpm`, `Library/Caches/typescript`, `.cache/typescript`, `Library/Caches/node-gyp`, `.cache/node-gyp`, `.nvm/.cache`, `Library/Caches/deno`, `.cache/deno`, Bun cache, Homebrew, và apt `.deb` (Linux) / dnf, yum (root).
- Windows: `%LOCALAPPDATA%\npm-cache\_cacache`, `%APPDATA%\npm-cache`, pnpm, `%LOCALAPPDATA%\pnpm-cache`, `%LOCALAPPDATA%\Microsoft\TypeScript`, `%LOCALAPPDATA%\node-gyp\Cache`, Yarn, Bun, pip, uv, Poetry, Go, Cargo, Gradle, Composer, NuGet; elevated áp dụng cho từng profile.
- Không xóa `~/.npm/_npx` hay corepack caches.
- Bỏ qua tên khóa (`lock`, `*.lock`, `*.lck`, `_locks`, `partial` của apt) và thư mục dự án.

### Mục 6 — Thùng rác

- Linux: `~/.local/share/Trash/files`, `~/.local/share/Trash/info`, `~/.Trash`.
- macOS: `~/.Trash`.
- Khi thư mục thùng rác tồn tại nhưng không thể liệt kê (ví dụ thiếu quyền / macOS TCC), Unix in cảnh báo ra stderr: `Cảnh báo: không đọc được thùng rác <path>; trên macOS hãy cấp Full Disk Access cho Terminal.` thay vì im lặng hiển thị `0`.
- Windows: nội dung `%SystemDrive%\$Recycle.Bin\<SID>` của user hiện tại (trừ `desktop.ini`); elevated mở rộng cho các SID profile local qua `Win32_UserProfile`. Công cụ **không dùng** `Clear-RecycleBin` mà duyệt trực tiếp allowlist `$Recycle.Bin\<SID>` để đồng bộ với manifest và hiển thị/xác nhận trước khi xóa.

### Mục 8 — Dữ liệu lớn (chọn từng mục để xóa)

Chỉ quét user hiện tại (kể cả khi chạy quyền root/Administrator). Chỉ liệt kê mục có dung lượng đã cấp phát >= 100 MB (có thể chỉnh bằng `CLEANUP_LARGE_MIN_BYTES`, mặc định `104857600`). Không bao giờ bị xóa bởi menu `1`.

| Mục | macOS (dưới `~`) | Linux (dưới `~`) | Windows | Kiểm tra app đang chạy | Ghi chú |
|---|---|---|---|---|---|
| Docker disk (file) | `Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw` | `.docker/desktop/vms/0/data/Docker.raw` | `%LOCALAPPDATA%\Docker\wsl\disk\docker_data.vhdx`, `Docker\wsl\data\ext4.vhdx` | Docker Desktop backend | Mất VĨNH VIỄN mọi image, container và volume (kể cả database) của Docker Desktop |
| Bộ cài hệ điều hành (file trực tiếp) | `Library/Parallels/Downloads/*.iso`; `Library/iTunes/iPhone Software Updates/*.ipsw` | — | — | — | Bộ cài hệ điều hành, cần thì phải tải lại |
| Bản ghi Antigravity (thư mục con trực tiếp) | `.gemini/antigravity-ide/browser_recordings/*`; `.gemini/antigravity/browser_recordings/*` | tương tự | `%USERPROFILE%\` tương tự | Antigravity GUI app | Bản ghi trình duyệt của Antigravity, xóa là không xem lại được |
| Trình duyệt kiểm thử (thư mục) | `Library/Caches/ms-playwright`, `Library/Caches/ms-playwright-go`, `Library/Caches/Cypress`, `.cache/puppeteer` | `.cache/ms-playwright`, `.cache/ms-playwright-go`, `.cache/Cypress`, `.cache/puppeteer` | `%LOCALAPPDATA%\ms-playwright`, `%LOCALAPPDATA%\ms-playwright-go`, `%LOCALAPPDATA%\Cypress\Cache`, `%USERPROFILE%\.cache\puppeteer` | — | Trình duyệt kiểm thử, phải cài lại trước khi chạy test |
| Model AI Chrome (thư mục) | `Library/Application Support/Google/Chrome/OptGuideOnDeviceModel` | `.config/google-chrome/OptGuideOnDeviceModel` | `%LOCALAPPDATA%\Google\Chrome\User Data\OptGuideOnDeviceModel` | Chrome | Model AI trong Chrome, Chrome có thể tự tải lại |
| Model AI (thư mục) | `.cache/huggingface/hub`, `.ollama/models` | tương tự | `%USERPROFILE%\` tương tự | `ollama` (cho `.ollama`) | Model AI đã tải, phải tải lại; model tự tạo sẽ mất |
| Xcode (thư mục) | `Library/Developer/Xcode/DerivedData`, `Library/Developer/Xcode/iOS DeviceSupport`, `Library/Developer/CoreSimulator/Caches` | — | — | Xcode | Dữ liệu build của Xcode, tự tạo lại khi build |

**Quy tắc an toàn mục 8:**
- Sắp xếp lớn nhất trước, đánh số từ `1`, hiển thị `[ĐANG CHẠY - sẽ bỏ qua]` nếu ứng dụng sở hữu đang chạy.
- Người dùng nhập số mục cách nhau bằng dấu cách (Enter để hủy). Bất kỳ token nào không phải số nguyên trong `1..n` sẽ từ chối toàn bộ lựa chọn và không xóa gì; số trùng chỉ tính một lần.
- Xác nhận phải gõ chính xác `XOA` (nhập `y`, chuỗi khác hoặc EOF đều hủy). Cảnh báo rõ dữ liệu bị xóa vĩnh viễn, không vào thùng rác.
- Kiểm tra lại allowlist và trạng thái app đang chạy ngay trước khi xóa từng mục.
- Với ảnh đĩa sparse, dung lượng hiển thị là dung lượng block thực tế đã cấp phát (trên Windows nếu dùng fallback `Length` sẽ ghi chú `(kích thước tối đa)`).

### Menu 9 — Phân tích dung lượng thư mục (chỉ xem, không xóa)

Với mỗi thư mục gốc tồn tại, in tiêu đề và 10 thư mục con trực tiếp lớn nhất (lớn nhất trước, định dạng `  <size>  <path>`, đã lọc ký tự điều khiển). Không bao giờ theo symlink/reparse point hoặc vượt sang filesystem khác.

- **macOS:** `~`, `~/Library`, `~/Library/Application Support`, `~/Library/Caches`, `~/Library/Containers`.
- **Linux:** `~`, `~/.cache`, `~/.local/share`, `~/.config`, `~/.var/app`.
- **Windows:** `%USERPROFILE%`, `%LOCALAPPDATA%`, `%APPDATA%`, `%ProgramData%`.

Nếu có thư mục không đọc được do thiếu quyền, hiển thị cảnh báo `Có thư mục không đọc được do thiếu quyền; dung lượng có thể thấp hơn thực tế.` (macOS bổ sung: `Hãy cấp Full Disk Access cho Terminal để xem đầy đủ.`).

## Ghi chú kỹ thuật

- Unix dùng chung thư viện `sh/lib/common.sh` (manifest NUL, kiểm tra allowlist/symlink, định dạng byte 1024-based bằng `awk`), entry `cleanup.sh` chỉ menu/tổng hợp/điều phối.
- Windows dùng batch cho menu/điều phối/xóa và PowerShell có sẵn cho số học 64-bit, định dạng dung lượng, đọc/ghi manifest UTF-8, kiểm tra reparse point, dung lượng ổ đĩa và SID thùng rác. Mọi script PowerShell là chuỗi tĩnh, dữ liệu truyền qua biến môi trường `CLEANUP_*`, không ghép đường dẫn vào lệnh; khi PowerShell không khả dụng, nhóm quét tương ứng báo cảnh báo và bỏ qua thay vì crash.

## Ghi chú kiểm chứng

Các lệnh kiểm tra:

```bash
/bin/bash tests/unix/test_core.sh
/bin/bash tests/unix/test_allowlist.sh
python3 tests/windows/check_static.py
```

- **Unix:** kiểm tra trong thư mục cách ly (`HOME`, `TMPDIR` trỏ vào sandbox `mktemp -d`), kiểm tra cú pháp `/bin/bash -n cleanup.sh sh/lib/*.sh`.
- **Windows:** chỉ được kiểm tra tĩnh bằng `tests/windows/check_static.py` (chưa chạy trên Windows thật). Khuyến nghị chạy thử mục `0` (chỉ quét, không xóa) và mục `9` (chỉ xem) trên Windows thật trước khi dọn dẹp.
- Không chạy thử xóa trên dữ liệu thật; không tự động commit thay đổi (`autoCommit=false`).
