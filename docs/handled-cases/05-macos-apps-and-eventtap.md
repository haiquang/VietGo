# 05 — Tương thích ứng dụng macOS & Tầng `CGEventTap`

Tài liệu này tổng hợp các tình huống đặc thù ở mức hệ điều hành và ứng dụng đích được xử lý trong `EventTapManager.swift` và `AppSettings.swift`.

## 1. Bắt và bơm sự kiện phím tốc độ cao

| Vấn đề | Giải pháp trong VietGo | Phạm vi áp dụng |
| :--- | :--- | :--- |
| Trễ nhịp hoặc đảo phím khi gõ nhanh (`140–250+ WPM`) | Bắt phím ở `.cghidEventTap`, đồng bộ bằng `injectionSemaphore`, bơm sự kiện qua `event.tapPostEvent(proxy)` từ nguồn `.privateState` và giữ lại system flag `NX_NONCOALESCEDMASK` (`0x20000000`) | Toàn hệ thống |
| Dính phím modifier (`Shift`, `Command`, `Option`, `Control`, `CapsLock`, `Fn`) vào ký tự thay thế | Loại bỏ `strippedModifierFlags` trên các event Backspace và Unicode tổng hợp trong `postSyntheticEvent` | Toàn hệ thống |
| Mất chữ `á`/`à` hoặc sai encoding do chuỗi tổ hợp NFD | Toàn bộ chuỗi đầu ra được chuẩn hóa NFC qua `.precomposedStringWithCanonicalMapping` trước khi bơm (trừ ngoại lệ `ý`/`Ý` trên Microsoft Office) | Toàn hệ thống |

## 2. Xung đột trình duyệt, Inline Autocomplete & Inline Predictive Text

| Tình huống | Cơ chế xử lý | Ghi chú kỹ thuật |
| :--- | :--- | :--- |
| Thanh địa chỉ / omnibox trình duyệt & Launcher bôi xanh gợi ý (`đà[ nẵng]`) | Bật `applyAutocompleteFix`: nhóm `isBrowserBundle` (`browserBundleIDs` + prefix Chromium) gửi `1x Shift + Left Arrow` trước `backspaceCount` phím Backspace; nhóm `alwaysAutocompleteBundleIDs` gửi 1 ký tự đệm `U+3164` rồi gửi `backspaceCount + 1` | Áp dụng cho Chrome, Safari, Arc, Dia, Brave, Edge, Firefox, Opera, Opera Air, Vivaldi, Orion, Zen, Comet, ChatGPT Atlas, Helium, Cốc Cốc, Spotlight, Raycast, Alfred, Mail, Excel |
| Tránh chớp ký tự thừa, chặn Inline Predictive Text (`dep[artment]`) & ngắt inline autocomplete Chrome Omnibox | Trên trình duyệt (`isBrowserBundle`), gửi **1 lần `Shift + Left Arrow`** trước **`backspaceCount`** phím Backspace (không chèn ký tự mồi vào DOM); nhóm `alwaysAutocompleteBundleIDs` ngoài trình duyệt (Spotlight, Raycast, Alfred, Mail, Excel) giữ `U+3164` (`0,00 px`) + `backspaceCount + 1` | Trong `OmniboxViewViews`, selection inline được đặt ngược (`{display_text.size(), user_text.length()}`), nên 1 lần `Shift + Left` bôi đen cả phần gợi ý lẫn ký tự cuối của người dùng để Backspace #1 xóa sạch; với ô thường không có selection, `Shift + Left` chỉ chọn 1 ký tự ngay trước con trỏ, tránh hoàn toàn lỗi `aâ`/`eê`/`oôn`/`coòn` (do `U+3164` bị UTS #46 IDNA lược bỏ), lỗi nuốt/gộp ký tự trên WebKit (`U+200C`/`U+200E` làm `nguyên` → `nguên`, `depend` → `epend`), nháy chữ (`U+0259`) và Inline Predictive Text (`U+202F`) |
| Ô nhập đa dòng `<textarea role="combobox">` trên Chrome 158 WebUI Omnibox / New Tab / Web editor | Giữ bật đồng nhất `applyAutocompleteFix` cho toàn bộ bề mặt trình duyệt (`isBrowserBundle`, bao gồm cả phần tử có `AXTextArea`) kèm làm mới focus 3 nhịp (`0,05 s` + `0,24 s` + `0,48 s`) và đối chiếu prefix bundle cho biến thể Chromium | Thao tác `Shift + Left` + `backspaceCount` phím Backspace áp dụng đồng nhất cho cả `AXTextField` lẫn `<textarea>`/`contenteditable` trong trình duyệt mà không bơm ký tự ẩn vào cây DOM (`R4_01`, `R6_01`, `R6_05`–`R6_07`) |
| Bảo toàn DOM có thẻ định dạng & React controlled input | Gõ vào cuối đoạn chứa `<b>`, `<code>` trong `contenteditable` giữ nguyên cấu trúc thẻ; `selectionStart`/`selectionEnd` trong React controlled input đồng bộ chuẩn NFC ở tốc độ cao | Kiểm chứng qua Browser QA `R3_06` và `R3_09` |

## 3. Ứng dụng chuyên biệt: Terminal, Microsoft Office và Design Tools

| Nhóm ứng dụng | Cách nhận diện | Hành vi điều chỉnh |
| :--- | :--- | :--- |
| **Terminal, PTY & IDE** | `terminalAndPTYBundleIDs` (Terminal, iTerm2, Warp, Ghostty, kitty, Alacritty, WezTerm, VSCode, Cursor, Zed, Antigravity, Zalo) và prefix `com.jetbrains.*` | Tăng nhịp delay (`2.000 µs` mỗi Backspace, `4.000 µs` sau Backspace, `2.000 µs` mỗi chunk, `3.000 µs` settle) để tránh rớt phím trên PTY / Claude Code CLI |
| **Web Terminal trong trình duyệt (`xterm.js`, `hterm`, `noVNC`, `Guacamole`)** | Khi phần tử AX đang focus trong `isBrowserBundle` có `AXDOMClassList` / `AXDOMIdentifier` chứa `xterm-helper-textarea` (`xterm`, `hterm`, `novnc`, `guacamole`), `AXDescription`/`AXTitle` `"Terminal input"`, hoặc `role == "AXCanvas"`, bật `cachedIsWebTerminal = true` | Tắt `Shift + Left Arrow` (vốn bị `xterm.js` dịch thành `\x1b[1;2D`), bỏ qua kiểm tra `syncActiveSelectionBeforeBackspaceIfNeeded`, và bật nhịp `applyTerminalPacing` (`2.000–4.000 µs`); xóa cờ khi chuyển sang Omnibox (`⌘L`, `⌘T`, đổi app) nhưng giữ nguyên qua `Tab`/`Return`/`Escape` (`R6_08`–`R6_09`) |
| **Microsoft Office (`ý`/`Ý`)** | `microsoftOfficeBundleIDs` (Word, PowerPoint, Outlook) và `Excel` trong `alwaysAutocompleteBundleIDs` | Tăng nhịp pacing (`2.000–5.000 µs`); riêng Word/PowerPoint/Outlook phân tách `ý`/`Ý` sang dạng NFD (`requiresDecomposedAcuteY`) và cộng bù thêm Backspace khi xóa ký tự này |
| **Ứng dụng thiết kế (`canvas`)** | `designCanvasBundleIDs` (Photoshop, Illustrator, Affinity Designer 2, Affinity Photo 2, Figma) | Kiểm tra `role` AX; khi focus không nằm trên `AXTextField`, `AXTextArea`, `AXComboBox`, `AXSearchField`, `AXWebArea`, bật `cachedIsCanvasNonTextInDesignApp = true` để nhường phím tắt vẽ |

## 4. An toàn, xung đột bộ gõ hệ thống & tự phục hồi

- **Ô mật khẩu (`AXSecureTextField`) & chẩn đoán `Secure Input`**: Kiểm tra `kAXSubroleAttribute == "AXSecureTextField"` trên phần tử đang focus để chỉ bypass tại đúng ô mật khẩu và phục hồi ngay khi `Tab`/`Enter`/`Escape` hoặc chuyển ô. Khi `IsSecureEventInputEnabled()` bật kéo dài (`>= 1,5 s`), VietGo truy vấn `kCGSSessionSecureInputPID` trực tiếp từ `IOKit` (`IOConsoleUsers`) thay vì `CGSessionCopyCurrentDictionary()` (vốn gán nhầm PID của cửa sổ `frontmost` trên `macOS 27`), loại trừ các hộp thoại xác thực macOS và chính VietGo, đồng thời theo dõi `1 s` để tự tắt cảnh báo ngay khi khóa được nhả và hiển thị hướng dẫn phù hợp theo từng loại ứng dụng (trình duyệt vs. IDE Electron).
- **Xung đột Input Source**: Lắng nghe `kTISNotifySelectedKeyboardInputSourceChanged`, kiểm tra `TISCopyCurrentKeyboardInputSource()` để tự bypass nếu người dùng chuyển sang bộ gõ Nhật (`Japanese`, `Kotoeri`), Trung (`SCIM`, `TCIM`), Hàn (`Korean`) hoặc Apple Vietnamese (`Vietnamese`, `com.apple.inputmethod`).
- **Phím tắt modifier nhả tuần tự**: `handleModifierOnlyShortcutFlags` theo dõi trạng thái nhấn và nhả tuần tự không kèm phím khác trong ngưỡng `0,025 s – 1,5 s`, hỗ trợ `⌘⇧`, `⌃⇧` và `Fn`.
- **Tự phục hồi Event Tap**: Lắng nghe `didWakeNotification`, `screensDidWakeNotification`, `sessionDidBecomeActiveNotification`, `sessionDidResignActiveNotification`, sự kiện `tapDisabledByTimeout`/`tapDisabledByUserInput` và timer watchdog chu kỳ `5 giây` để tự khởi tạo lại tap khi hệ thống mở khóa hoặc cấp quyền.
- **Tránh treo popup tooltip của biểu tượng thanh menu (`NSToolTipPanel` layer `103`)**: Luôn giữ `NSStatusBarButton.toolTip = nil` và chỉ cập nhật `setAccessibilityLabel(...)` để mô tả trạng thái cho VoiceOver/Accessibility. Trên macOS 27.3, việc gán lại `button.toolTip` khi chuyển chế độ Việt/Anh hoặc đổi trạng thái `Secure Input` có thể kích hoạt bug của `NSToolTipManager`, làm tooltip bị vẽ sai ngay tại vị trí con trỏ chuột và treo nổi trên màn hình.
