# Lịch sử phiên bản (Changelog)

Tóm tắt các tính năng mới và cải tiến qua từng phiên bản **VietGo** dành cho người dùng macOS.

## [1.0.11] - 2026-12-22

### Cải tiến & Sửa lỗi
- **Đã sửa lỗi treo khung chú thích nổi theo con trỏ chuột khi chuyển Việt / Anh:** Khắc phục tình trạng thỉnh thoảng khi bấm phím tắt đổi giữa tiếng Việt và tiếng Anh, nhãn nhỏ `VietGo — Tiếng Anh` hoặc `VietGo — Tiếng Việt` xuất hiện ngay tại vị trí con trỏ chuột giữa màn hình và dính cố định trên mọi cửa sổ mà không tự tắt.
- **Giữ đầy đủ thông tin trạng thái gọn gàng trên thanh menu:** Biểu tượng `V` / `E` trên thanh menu vẫn phản ánh tức thì chế độ gõ hiện tại, hỗ trợ đọc trạng thái cho công cụ trợ năng của macOS và hiển thị chi tiết khi bấm mở menu.

## [1.0.10] - 2026-12-14

### Cải tiến & Sửa lỗi
- **Đã sửa lỗi nhân đôi chữ và sai dấu khi gõ tiếng Việt trên cửa sổ dòng lệnh (web terminal) trong trình duyệt:** Khắc phục tình trạng gõ các từ có dấu mũ, chữ `đ` hoặc thoát dấu (như `â`, `đ`, `ê`, `ôn`, `còn`) trên giao diện dòng lệnh web (SSH/terminal tích hợp trên trình duyệt Chrome, Safari, Arc...) bị lặp ký tự thành `aâ`, `dđ`, `eê` hoặc làm lệch con trỏ trong trình soạn thảo dòng lệnh.
- **Tối ưu nhịp gõ ổn định hơn cho dòng lệnh web và giữ nguyên bỏ dấu mượt trên thanh địa chỉ:** Tự động điều chỉnh nhịp xóa và chèn chữ phù hợp khi bạn làm việc trong khung dòng lệnh trên trình duyệt, đồng thời vẫn giữ nguyên khả năng bỏ dấu gọn khi chuyển sang thanh địa chỉ (`⌘L`) hoặc các tab thông thường.

## [1.0.9] - 2026-12-05

### Cải tiến & Sửa lỗi
- **Đã sửa triệt để lỗi nhân đôi chữ đầu khi gõ trên thanh địa chỉ Chrome:** Khắc phục hoàn toàn tình trạng gõ các từ có dấu mũ, dấu móc hoặc dấu thanh (như `â`, `ê`, `ô`, `ă`, `ôn`, `ông`, `còn`) trên thanh địa chỉ trình duyệt vẫn bị lặp chữ kiểu `aâ`, `eê`, `oôn`, `coòn` khi Chrome tự động hiện gợi ý địa chỉ web.
- **Bỏ dấu gọn và sạch hơn khi có gợi ý tự động trên trình duyệt:** Thu gọn trực tiếp phần gợi ý đang được bôi chọn thay vì chèn ký tự đệm ẩn vào ô nhập liệu, giúp từ sau khi bỏ dấu luôn chuẩn xác trên Google Chrome, Safari, Arc và các trình duyệt khác mà không làm sai lệch đường dẫn hay vướng ký tự thừa khi xóa sửa.

## [1.0.8] - 2026-12-04

### Cải tiến & Sửa lỗi
- **Đã sửa dứt điểm lỗi lặp chữ đầu khi gõ dấu mũ và dấu thanh trên giao diện thanh địa chỉ mới của Chrome:** Khắc phục tình trạng gõ các từ có `â`, `ê`, `ô` và dấu thanh (như `â`, `ê`, `ôn`, `còn`) vẫn bị nhân đôi chữ thành `aâ`, `eê`, `oôn`, `coòn` trên thanh địa chỉ mở rộng đa dòng mới của Google Chrome và các ô tìm kiếm có tự động điền gợi ý.
- **Đã mở rộng khả năng nhận diện các phiên bản trình duyệt nhân Chromium:** Tương thích đồng nhất với các nhánh trình duyệt phát triển (Beta, Dev, Canary) và các khung gợi ý tách rời của Chrome, Brave, Edge, Arc, Opera, Vivaldi, Firefox và Cốc Cốc mà không làm nháy chữ khi soạn văn bản nhiều dòng.

## [1.0.7] - 2026-12-04

### Cải tiến & Sửa lỗi
- **Đã sửa lỗi báo nhầm VietGo tự giữ khóa bàn phím trong Cài đặt:** Khi một ứng dụng khác (như trình duyệt đang đặt con trỏ ở ô mật khẩu) tạm bật chế độ bảo vệ bàn phím của macOS rồi bạn bấm mở cửa sổ **VietGo**, ứng dụng giờ đây hiển thị đúng tên ứng dụng thực sự đang giữ khóa thay vì nhận nhầm về **VietGo**.
- **Đã cải thiện cơ chế tự ẩn cảnh báo và lọc bỏ các nhịp khóa thoáng qua:** Tự động bỏ qua các khoảnh khắc bảo vệ bàn phím ngắn khi bạn lướt qua ô mật khẩu hoặc hộp thoại xác thực của hệ thống, đồng thời tự gỡ biểu tượng **`V!`** và thanh cảnh báo ngay khi ứng dụng kia nhả khóa mà không cần bấm **Kiểm tra lại**.
- **Đã bổ sung hướng dẫn xử lý sát theo từng nhóm ứng dụng:** Hiển thị gợi ý phù hợp riêng cho trình duyệt web (rời con trỏ khỏi ô mật khẩu hoặc tải lại tab `⌘R`), công cụ lập trình (tải lại cửa sổ làm việc) và các ứng dụng macOS khác.

## [1.0.6] - 2026-12-03

### Cải tiến & Sửa lỗi
- **Đã sửa lỗi nhân đôi chữ đầu khi gõ dấu mũ và dấu thanh trên thanh địa chỉ Chrome:** Khi bạn đang gõ trong khung chat hay ô nhập nhiều dòng trên web (như ChatGPT, Google Search...) rồi mở tab mới (`⌘T`), nhảy lên thanh địa chỉ (`⌘L`), mở cửa sổ mới (`⌘N`) hoặc bấm chuột chuyển vùng nhập, giờ đây các từ có `â`, `ô`, `ê` và dấu thanh (như `â`, `ôn`, `ê`, `còn`) đều bỏ dấu gọn ngay lập tức, không còn bị lặp chữ kiểu `aâ`, `oôn`, `eê`, `coòn`.
- **Đã cải thiện độ ổn định khi bỏ dấu kèm gợi ý tự động trên trình duyệt:** Tối ưu nhịp xóa và chèn chữ cho thanh địa chỉ trình duyệt để không bị hụt chữ khi gợi ý tự động vừa bật lên ngay từ ký tự đầu tiên, đồng thời vẫn giữ nguyên trải nghiệm gõ mượt không nháy chữ.

## [1.0.5] - 2026-12-03

### Tính năng mới & Sửa lỗi
- **Đã sửa lỗi mất gõ tiếng Việt sau khi đóng biểu mẫu nhập liệu hoặc rời ô mật khẩu:** Khi một công cụ AI hay ứng dụng mở rồi đóng hộp thoại nhập liệu, hoặc khi bạn nhấn `Tab` / `Enter` chuyển từ ô mật khẩu sang ô văn bản thường, giờ đây bạn vẫn gõ tiếng Việt bình thường trên các ứng dụng khác và các ô kế tiếp thay vì bị khóa lây toàn hệ thống.
- **Đã thêm cảnh báo trực quan khi có ứng dụng giữ khóa bàn phím của macOS:** Khi một ứng dụng quên nhả chế độ bảo vệ bàn phím sau khi đóng biểu mẫu khiến macOS tạm chặn bộ gõ trong riêng cửa sổ đó, biểu tượng **VietGo** trên thanh menu sẽ hiện **`V!`**, đồng thời menu nhanh và cửa sổ **Cài đặt** nêu rõ tên ứng dụng đang giữ khóa kèm cách mở lại nhanh (tải lại cửa sổ ứng dụng hoặc nhấn `⌃⌘Q`).
- **Đã cải thiện độ ổn định khi nhấn giữ Backspace trên trình duyệt:** Giữ nguyên nhịp xóa đều từng ký tự ngay sau khi vừa bỏ dấu hoặc tự động khôi phục từ tiếng Anh mà không làm sót chữ.

## [1.0.4] - 2026-11-28

### Cải tiến & Sửa lỗi
- **Đã sửa lỗi kẹt dấu sau khi xóa lùi về phụ âm đầu:** Khi gõ nhầm từ (như `khoong`, `khoongg`, `nghoo`, `gho`, `kar`, `qoo`...) rồi xóa lùi về lại âm đầu (`kh`, `ngh`, `gh`, `k`, `c`, `q`, `gi`, `tr`...) để gõ tiếp, giờ đây bạn luôn bỏ dấu lại bình thường ngay lập tức (ví dụ xóa về `kh` rồi gõ `khô`, `không` không còn bị kẹt thành `khoo`).
- **Đã sửa lỗi lệch chữ khi nhấn Backspace trên thanh địa chỉ trình duyệt:** Khi thanh địa chỉ hoặc ô tìm kiếm đang bôi chọn phần gợi ý tự động phía sau từ vừa gõ, nhấn `Backspace` để xóa gợi ý hay sửa lại từ nay giữ đúng số ký tự thực tế trên màn hình, không còn làm hụt chữ hoặc kẹt dấu ở lần gõ tiếp theo.
- **Gõ dấu mượt hơn, không còn nháy ký tự thừa:** Đã loại bỏ hiện tượng thoáng hiện ký tự lạ khi bỏ dấu trên trình duyệt, tăng độ nhạy phản hồi để con trỏ bám sát tốc độ gõ phím và nhận diện chính xác khi chuyển nhanh giữa các ô nhập bằng phím `Tab`.
- **Bỏ dấu tự do và ổn định hơn cho các vần ghép đôi, ghép ba:** Cải thiện trải nghiệm gõ các từ như `điều`, `được`, `nhiều`, `tiếng`, `việt`, `trường`, `cuối`, `tuyền` giúp con trỏ tiến thẳng êm ái, hỗ trợ linh hoạt mọi thứ tự bỏ dấu quen tay (kể cả gõ dấu thanh trước dấu mũ/móc hoặc nhấn `Backspace` quay lại thêm dấu sau dấu cách).

## [1.0.3] - 2026-11-27

### Tính năng mới & Cải tiến
- **Hỗ trợ cài đặt và cập nhật qua Homebrew Cask:** Bạn có thể cài đặt hoặc nâng cấp **VietGo** nhanh bằng dòng lệnh `brew install --cask haiquang/vietgo/vietgo` (và `brew upgrade --cask haiquang/vietgo/vietgo`), tự động gỡ cảnh báo bảo mật khi mở lần đầu trên macOS.
- **Hướng dẫn mở khóa Gatekeeper rõ ràng cho macOS 15 Sequoia & macOS 14 Sonoma:** Bổ sung hướng dẫn chi tiết từng bước mở ứng dụng lần đầu khi tải trực tiếp file `.dmg` để tránh bấm nhầm xóa ứng dụng.
- **Tương thích mượt mà với Microsoft Word trên macOS:** Xác nhận và tối ưu trải nghiệm gõ đoạn văn dài xen kẽ Anh – Việt, gõ chữ `ý`/`Ý`, ký tự đặc biệt, đường dẫn, từ rút gọn và xóa sửa từng chữ / từng từ ổn định trong Microsoft Word.

## [1.0.2] - 2026-11-27

### Cải tiến & Sửa lỗi
- **Xóa từng chữ và từng từ mượt mà, không bị nhảy chữ:** Khắc phục lỗi khi xóa ngược trên đoạn văn dài có xen kẽ tiếng Anh và tiếng Việt khiến một số từ bị sập thành dấu tiếng Việt hoặc nuốt nhiều ký tự cùng lúc. Kể cả khi nhấn từng nhịp hay nhấn giữ phím `Delete` / `Backspace` để xóa nhanh, con trỏ luôn lùi đều từng ký tự một.
- **Giữ nguyên các từ tiếng Anh thông dụng khi gõ chung với tiếng Việt:**
  - Giữ đúng chữ khi gõ kéo dài âm cuối như `yess`, `yesss` thay vì tự cắt mất chữ `s` thành `yes`.
  - Nhận diện tự nhiên các từ kết thúc bằng hai phụ âm giống nhau như `less`, `mess`, `boss`, `loss`, `pass`, `miss`, `kiss`, `mass`, `guess`, `chess`, `swiss`, `tariff`, `buff`, `purr`.
  - Không còn biến đổi nhầm các từ như `away`, `awake`, `aware`, `award`, `virus`, `terms`, `turns`, `burns`, `horns`, `surf`, `turf`, `dwarf`.
- **Gõ chuẩn cả chữ `w` tiếng Anh lẫn gõ tắt `w` thành `ư` tiếng Việt:** Giữ nguyên các từ tiếng Anh bắt đầu bằng `w` (`was`, `war`, `wax`, `won`, `woo`, `wow`, `worm`, `worn`), đồng thời vẫn hỗ trợ trọn vẹn cách gõ nhanh `w` thành `ư` trong tiếng Việt (`như`, `nhưng`, `thử`, `chữ`, `chưa`, `được`, `trường`, `người`, `giữ`, `giữa`, `rượu`...).

## [1.0.1] - 2026-11-27

### Cải tiến & Sửa lỗi
- **Bấm chọn thoải mái toàn khung trong Cài đặt:** Khắc phục lỗi trước đây phải bấm trúng vào chữ hoặc nút gạt nhỏ mới chuyển được. Giờ đây bạn có thể bấm vào bất kỳ chỗ nào trên các thẻ tab (`Bộ gõ`, `Thông minh`, `Phím tắt`, `Gõ thử`), thẻ chọn `Telex` / `VNI`, cả dòng của các tùy chọn bật/tắt, nút đổi phím tắt, các nút mẫu nhanh và huy hiệu trạng thái quyền.
- **Chuyển nhanh Việt / Anh từ góc trên cửa sổ:** Bạn có thể bấm trực tiếp vào biểu tượng chữ **V** / **E** ở góc trên bên trái cửa sổ Cài đặt để bật hoặc tắt chế độ gõ tiếng Việt.

## [1.0.0] - 2026-11-27

### Tính năng mới
- **Phát hành VietGo v1.0.0 cho macOS 14 trở lên (Apple Silicon):** Bộ gõ tiếng Việt gọn nhẹ trên thanh menu (`V` / `E`), bỏ dấu trực tiếp mượt mà và không bị gạch chân khó chịu khi gõ trên trình duyệt, phần mềm chat hay trình soạn thảo văn bản.
- **Hỗ trợ đầy đủ Telex & VNI, gõ dấu tự do:** Hỗ trợ bỏ dấu ở bất kỳ vị trí nào trong từ, giữ đúng quy tắc dấu mới (`hòa, khỏe, thủy`) hoặc dấu cũ (`` `hoà, khoẻ, thuỷ` ``), xử lý mượt các vần đặc trưng (`ươ`, `oă`, `ưu`, `oo`, `giữ`, `giữa`, `Đắk Lắk`, `Krông Búk`) và các từ viết tắt in hoa (`SĐT`, `QĐ`, `NĐ`).
- **Tự nhận diện tiếng Anh, từ viết tắt và đường dẫn:** Tự giữ nguyên bản các từ tiếng Anh, từ rút gọn (`doesn't`, `won't`, `isn't`, `hasn't`), từ viết tắt (`URL`, `JSON`, `CORS`), địa chỉ web (`https://...`) và đường dẫn thư mục (`~/...`) khi gõ xen kẽ với tiếng Việt.
- **Tùy biến linh hoạt & an toàn:** Cho phép tùy chỉnh phím tắt chuyển Việt/Anh (gồm cả `Fn` hoặc tổ hợp hai phím modifier), giữ tab **Gõ thử** ngay trong app, tự động tạm ngưng khi bạn nhập mật khẩu hoặc khi chuyển sang bộ gõ Nhật/Trung/Hàn.

### Cải tiến & Độ ổn định
- **Gõ nhanh tốc độ cao không rớt phím:** Giữ đúng thứ tự chữ khi gõ lướt nhanh và tránh hiện tượng nhảy chữ hoặc dính gợi ý trên Chrome, Safari, Arc, Spotlight, Raycast, Terminal và Microsoft Office.
- **Xóa và sửa dấu tự nhiên bằng Backspace:** Có thể nhấn Backspace quay lại sửa dấu cho từ vừa gõ xong sau dấu cách hoặc dấu câu, tự động căn lại vị trí dấu khi xóa bớt chữ cuối mà không bị bung chữ lạ.
