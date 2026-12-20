# opencode-cli-windows-notify

Âm thanh thông báo mặc định của Windows + toast Windows thật cho **OpenCode CLI** (giao diện terminal TUI) trên Windows.

> **Phạm vi:** chỉ dành cho **OpenCode CLI** (chạy `opencode` trong terminal). **Không** áp dụng cho OpenCode Desktop (GUI) — bản desktop có hệ thống thông báo riêng. Cấu hình dùng `cli.json` (file cài đặt riêng của CLI), không phải `opencode.json`.

Đã kiểm chứng trên: OpenCode CLI `2.6.5` (V2), Windows Terminal `1.25`, Windows 10/11, Windows PowerShell 5.1.

## Tính năng

- Thay âm thanh cảnh báo mặc định (nhỏ) bằng âm thông báo Windows (`C:\Windows\Media\...`) và `volume: 1.0`.
- Toast Windows thật (WinRT) hiện **nội dung câu hỏi** khi agent hỏi, **chi tiết quyền** khi xin quyền, **Đã xong việc** khi kết thúc, **lỗi** khi thất bại.
- Toast im lặng (`<audio silent="true"/>`) để không bị trùng âm với âm thanh của OpenCode.

## Vì sao cần plugin?

- OpenCode CLI phát thông báo hệ thống bằng mã OSC 777; **Windows Terminal 1.25 (stable) không hiển thị OSC 777** (chỉ Windows Terminal Preview 1.26+ hỗ trợ), nên toast mặc định không hiện.
- Toast mặc định chỉ hiện khi terminal mất focus, nội dung chung chung ("Input needs response"). Plugin `windows-toast` gửi toast thật qua WinRT, kèm tiêu đề + nội dung câu hỏi, và hiện kể cả khi terminal đang focus.

| Sự kiện | Âm thanh | Toast |
|---|---|---|
| Agent hỏi (question / form) | `Windows Notify Messaging.wav` | Tiêu đề = tiêu đề câu hỏi; nội dung = câu hỏi + các lựa chọn |
| Xin quyền (permission) | `Windows Notify System Generic.wav` | "OpenCode xin quyền" + hành động/tài nguyên (chỉ khi `session.permissions` = `"prompt"`) |
| Xong việc (done) | `Windows Notify System Generic.wav` | "OpenCode" / "Đã xong việc" |
| Lỗi (error) | `Windows Critical Stop.wav` | "OpenCode gặp lỗi" + thông báo lỗi |
| Subagent xong | `Windows Notify Calendar.wav` | (không có toast) |

## Cài đặt

Yêu cầu: Windows 10/11, Windows PowerShell 5.1 (có sẵn trong Windows), OpenCode CLI.

```powershell
git clone https://github.com/Lean-Duong/opencode-cli-windows-notify.git
cd opencode-cli-windows-notify
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify.ps1
```

`install.ps1` sẽ:

1. Backup `%USERPROFILE%\.config\opencode\cli.json` → `cli.json.bak-<thời-gian>`.
2. Merge khối `attention` (từ `config/attention.json`) vào `cli.json`, **không đụng** cấu hình khác.
3. Copy plugin vào `%USERPROFILE%\.config\opencode\plugins\windows-toast\index.js`.

OpenCode CLI tự reload `cli.json` và plugin, không cần khởi động lại. Chạy lại `install.ps1` nhiều lần vẫn an toàn.

## Cấu trúc repo

```
AGENTS.md                       Hướng dẫn cho coding agent (kiểm tra / sửa)
config/attention.json           Khối "attention" để merge vào cli.json
plugins/windows-toast/index.js  Plugin gửi toast Windows (WinRT qua PowerShell 5.1)
scripts/install.ps1             Cài đặt / cập nhật
scripts/uninstall.ps1           Gỡ cài đặt
scripts/verify.ps1              Kiểm tra + gửi toast/âm test
```

## Kiểm tra & gỡ lỗi

`verify.ps1` kiểm tra `cli.json`, khối `attention`, file âm thanh, plugin, PowerShell 5.1 rồi gửi 1 toast test và phát âm `done`. Thêm `-NoTest` để bỏ qua bước phát thử.

| Hiện tượng | Cách xử lý |
|---|---|
| Không có toast | Chạy `verify.ps1`; bật Windows Settings → System → Notifications; tắt Focus Assist / Do Not Disturb; xem log `%USERPROFILE%\.local\share\opencode\log\opencode.log` có dòng `windows-toast` chưa |
| Có âm thanh, không toast | Plugin chưa nạp (chạy lại `install.ps1`) hoặc Windows đang chặn thông báo của Windows Terminal |
| Không bao giờ thấy hỏi cấp quyền | `session.permissions` đang `"autoaccept"` trong `cli.json` → đổi thành `"prompt"` |
| Dùng Windows Terminal Preview 1.26+ | Giữ `attention.notifications: false` như config để không bị 2 toast |
| Toast kêu thêm tiếng chuông | Đừng xoá `<audio silent="true"/>` trong `plugins/windows-toast/index.js` |

## Gỡ cài đặt

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\uninstall.ps1
```

Script xoá plugin `windows-toast` và bỏ khoá `attention` khỏi `cli.json`; các file backup `cli.json.bak-*` được giữ nguyên.

## Ghi chú

- Repo chỉ chứa phần âm thanh + toast; không chứa cấu hình cá nhân khác (`theme`, `session`, ...).
- Dùng cho CLI kết nối server local (mặc định `opencode`). Với `opencode --server <remote>`, plugin chạy trên máy của server nên ngoài phạm vi.
- Hướng dẫn dành cho coding agent (cách kiểm tra, sửa, invariants): xem [`AGENTS.md`](AGENTS.md).

## License

[MIT](LICENSE)
