# AGENTS.md — Hướng dẫn cho coding agent

> **Phạm vi:** repo này chỉ dành cho **OpenCode CLI** (giao diện terminal TUI) trên Windows — **không phải** OpenCode Desktop (GUI). Cấu hình nằm ở `%USERPROFILE%\.config\opencode\cli.json` (file cài đặt riêng của CLI), không phải `opencode.json`.

## TL;DR

| Việc | Lệnh |
|---|---|
| Cài / cập nhật | `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install.ps1` |
| Kiểm tra (có toast + âm test) | `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify.ps1` |
| Kiểm tra nhanh, không phát gì | `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify.ps1 -NoTest` |
| Gỡ cài đặt | `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\uninstall.ps1` |

Đổi âm cho 1 sự kiện: sửa `config/attention.json` → chạy `install.ps1` → `verify.ps1 -NoTest`.

## Bản đồ repo

| File | Vai trò |
|---|---|
| `config/attention.json` | Khối `attention` để merge vào `cli.json`. Đây là nguồn chuẩn (source of truth) cho âm thanh + volume. |
| `plugins/windows-toast/index.js` | Plugin server OpenCode gửi toast Windows thật (WinRT qua Windows PowerShell 5.1). |
| `scripts/install.ps1` | Backup + merge `attention` vào `cli.json`, copy plugin vào `~/.config/opencode/plugins/windows-toast/index.js`. Idempotent. |
| `scripts/uninstall.ps1` | Xoá thư mục plugin, bỏ khoá `attention` khỏi `cli.json`. Giữ nguyên backup. |
| `scripts/verify.ps1` | Kiểm tra cấu hình + file âm thanh + plugin + PowerShell 5.1; gửi toast test và phát âm `done` (trừ khi `-NoTest`). Exit 0 = PASS, 1 = FAIL. |
| `README.md` | Tài liệu người dùng. |

## Luồng hoạt động (runtime)

1. `install.ps1` merge `config/attention.json` thành khoá `attention` trong `%USERPROFILE%\.config\opencode\cli.json` và copy `plugins/windows-toast/index.js` vào `%USERPROFILE%\.config\opencode\plugins\windows-toast\index.js`.
2. OpenCode CLI (server local) tự nạp plugin dạng thư mục `~/.config/opencode/plugins/<tên>/index.js` (default export `{ id, setup }`). Không cần khai báo `plugins` trong `opencode.json`.
3. **Âm thanh:** OpenCode CLI đọc `attention.sound`, `attention.volume`, `attention.sounds` từ `cli.json` và tự phát file wav/mp3. Tên sự kiện hợp lệ: `default`, `question`, `permission`, `error`, `done`, `subagent_done`.
4. **Toast:** `setup(ctx)` subscribe `ctx.event.subscribe({ types })`. Mỗi event → spawn `powershell.exe` (Windows PowerShell 5.1, ẩn cửa sổ) chạy script WinRT `ToastNotificationManager` với AppID `Microsoft.WindowsTerminal_8wekyb3d8bbwe!App`; tiêu đề/nội dung truyền qua biến môi trường `OPENCODE_TOAST_TITLE` / `OPENCODE_TOAST_BODY` (an toàn Unicode, không lo quoting); XML có `<audio silent="true"/>`.
5. **Chống trùng:** `globalThis[Symbol.for("opencode.windows-toast.seen")]` dedupe theo id/khoá (cửa sổ 10s) và `globalThis[Symbol.for("opencode.windows-toast.children")]` để bỏ qua toast done/failed của subagent. Dùng `globalThis` vì plugin có thể được nạp nhiều instance trong cùng server process.

## Event V2 đang dùng

| Event | Dữ liệu (`event.data`) | Toast |
|---|---|---|
| `form.created` | `form = { id, sessionID, title, fields: [{ title?, description?, key, options?: [{ label, value }] }] }` | Tiêu đề = `form.title`; nội dung = mô tả câu hỏi + options (hàm `describeForm`) |
| `permission.asked` | `{ id, sessionID, action, resources[] }` | "OpenCode xin quyền" + `action: resources` (hàm `describePermission`) |
| `session.created` | `{ sessionID, parentID? }` | Chỉ ghi nhớ subagent vào `children` |
| `session.execution.succeeded` | `{ sessionID }` | Root session: "OpenCode" / "Đã xong việc" |
| `session.execution.failed` | `{ sessionID, error: { message } }` | Root session: "OpenCode gặp lỗi" + `error.message` |

Schema nguồn: repo `anomalyco/opencode`, các file `packages/schema/src/form.ts`, `packages/schema/src/permission.ts`, `packages/schema/src/session-event.ts`, `packages/schema/src/event.ts`. Plugin nhận event dạng `{ type, data }` (không phải `properties`).

## Invariants (đừng làm hỏng)

- `cli.json`: giữ `$schema` và mọi cấu hình khác; chỉ merge khoá `attention`. Ghi UTF-8 **không BOM**.
- `config/attention.json`: JSON hợp lệ; `volume` trong `0..1`; `sounds.*` là đường dẫn tuyệt đối dùng dấu `/` tới file tồn tại; giữ `"notifications": false` (plugin lo toast; bật lên sẽ toast đôi trên terminal hỗ trợ OSC 777); giữ `"sound": true`.
- `plugins/windows-toast/index.js`:
  - UTF-8 (có tiếng Việt trong chữ toast).
  - Default export `{ id: "windows-toast", setup }`; giữ guard `if (process.platform !== "win32") return`.
  - Giữ `<audio silent="true"/>` trong XML (không thì kêu 2 lần: âm OpenCode + âm toast).
  - Giữ dedupe `seen` / `children` qua `globalThis`.
  - Không thêm dependency ngoài; chỉ dùng `node:child_process`.
  - Không truyền tiêu đề/nội dung toast qua đối số dòng lệnh (dễ lỗi quote/Unicode) — luôn dùng env.
- `scripts/*.ps1`: **chỉ dùng ASCII** trong mã nguồn script (Windows PowerShell 5.1 đọc file không BOM theo ANSI → ký tự Việt sẽ hỏng). Ghi file JSON bằng `[System.IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($false)))`.
- Không đổi tên `plugins/windows-toast`, `config/attention.json`, các script khi chưa cập nhật `AGENTS.md` + `README.md` + `verify.ps1` (verify kiểm tra đường dẫn cố định).

## Công thức sửa thường gặp

### Đổi âm thanh cho một sự kiện
1. Sửa `config/attention.json` → `sounds.<sự-kiện>` = đường dẫn file `.wav`/`.mp3` (vd `C:/Windows/Media/Windows Ding.wav`). Xem danh sách âm có sẵn trong `C:\Windows\Media`.
2. Chạy `install.ps1` (hoặc sửa thẳng `~/.config/opencode/cli.json` — OpenCode tự reload).
3. Chạy `verify.ps1 -NoTest` để chắc file tồn tại.
Thiếu file → OpenCode tự fallback về âm bundled. Có thể dùng tên khác với 6 tên trên chỉ khi OpenCode hỗ trợ thêm.

### Đổi âm lượng toàn cục
`config/attention.json` → `"volume": 1.0` (0..1) → `install.ps1`.

### Đổi chữ toast
- Tiêu đề + nội dung câu hỏi được lấy tự động từ form (không hard-code).
- Chữ cố định ("OpenCode xin quyền", "OpenCode gặp lỗi", "Đã xong việc"): sửa trong `plugins/windows-toast/index.js` → chạy `install.ps1` (copy đè plugin; OpenCode tự nạp lại).
- Độ dài bị cắt bởi hàm `clean`: tiêu đề 120 ký tự, nội dung 240 ký tự.

### Đổi AppID / tên hiển thị của toast
Trong `index.js`, sửa `$appId` trong `TOAST_SCRIPT` (mặc định `Microsoft.WindowsTerminal_8wekyb3d8bbwe!App`). AppID phải là ứng dụng đã đăng ký trong Start Menu (xem `Get-StartApps` trong PowerShell).

### Thêm sự kiện mới
1. Thêm tên event V2 vào `EVENT_TYPES`.
2. Thêm `case` trong `switch (event.type)` và gọi `showToast(title, body)`; dùng `first("khoá", ms)` để dedupe.
3. `install.ps1` → `verify.ps1`.
4. Lưu ý: OpenCode chỉ có 6 tên âm thanh ở trên; event mới không có âm riêng trừ khi dùng tên gần nhất.

## Kiểm tra (checklist)

1. `verify.ps1` → `RESULT: PASS`; thấy toast `OpenCode CLI - test toast` và nghe âm `done`.
2. Test câu hỏi: trong OpenCode CLI để agent gọi công cụ hỏi (question/form) → toast có tiêu đề = tiêu đề câu hỏi, nội dung = câu hỏi + các lựa chọn.
3. Test xong việc: kết thúc 1 lượt agent → toast "OpenCode" / "Đã xong việc" + âm `done`.
4. Test xin quyền (nếu dùng): `cli.json` phải có `"session": { ..., "permissions": "prompt" }`; với `"autoaccept"` sẽ không có yêu cầu quyền nào để báo.
5. Log server: `%USERPROFILE%\.local\share\opencode\log\opencode.log` — tìm `windows-toast` (dòng "loading plugin") và các lỗi liên quan.
6. Debug module plugin không cần OpenCode:
   `node --input-type=module -e "import('file:///C:/Users/<you>/.config/opencode/plugins/windows-toast/index.js').then(m => console.log(m.default.id))"`

## Pitfalls đã biết

- **Windows Terminal 1.25 (stable) không hỗ trợ OSC 777** → toast mặc định của OpenCode CLI không hiện; plugin là bắt buộc. Windows Terminal Preview 1.26+ hỗ trợ OSC 777 → với `notifications: false` vẫn chỉ có 1 toast (từ plugin).
- Toast mặc định của OpenCode chỉ hiện khi terminal mất focus; toast của plugin **luôn** hiện (kể cả khi đang focus), nên đây là hành vi có chủ ý — đừng thêm điều kiện focus.
- WinRT toast cần **Windows PowerShell 5.1** (`%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe`); `pwsh` 7 không dùng trực tiếp được projection WinRT. `verify.ps1` kiểm tra điều này.
- Toast dùng AppID Windows Terminal nên Windows hiển thị dưới tên/icon Windows Terminal; người dùng có thể tắt thông báo của Windows Terminal trong Windows Settings.
- Không chạy `opencode service restart` chỉ vì sửa cấu hình: OpenCode tự reload `cli.json` và plugin khi file đổi. Chỉ restart service khi thật sự kẹt.
- Plugin chạy trong server local; `opencode --server <remote>` nằm ngoài phạm vi (toast sẽ hiện trên máy chạy server).
- Backup `cli.json.bak-*` có thể tồn tại nhiều bản trong `~/.config/opencode`; đừng xoá khi chưa hỏi người dùng.
