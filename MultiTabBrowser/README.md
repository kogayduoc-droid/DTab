# dtab

Trình duyệt cho iPhone và iPad (iOS 16 trở lên) chạy nhiều tab cùng một lúc.

<img src="docs/tabs.jpg" width="260" alt="Lưới bốn tab đang mở, mỗi tab một màu"> <img src="docs/floating.jpg" width="260" alt="Hai trang chạy cùng lúc, một trang thứ ba nổi phía trên, nền tối">

**Nhiều tab cùng lúc**

- Chia màn hình 1, 2, 4 hoặc 6 ô; mỗi ô là một trang đang chạy thật. Tab đang ẩn vẫn chạy tiếp.
- Tách tab thành cửa sổ nổi: kéo, đổi cỡ, thu thành bong bóng, gắn lại vào ô. Cửa sổ nổi nằm trong
  app; iOS không cho nổi đè lên app khác, trừ video ở chế độ hình trong hình.
- Lưới tab có ảnh từng trang, nhóm tab, danh sách tab dọc (thanh bên trên iPad), tìm trong các tab,
  mở lại tab vừa đóng.
- Mặc định chỉ nghe tab đang chọn. Bật Thêm > Khác > Nghe tất cả tab cùng lúc để mọi tab cùng
  có tiếng (cần iOS 16.4; tiếng ở chế độ này bị tắt nếu iPhone đang gạt im lặng).

**Trình duyệt**

- Chặn quảng cáo và theo dõi bằng EasyList, EasyPrivacy, ABPVN; danh sách tự cập nhật.
- Tab riêng tư. Tab đăng nhập tách biệt để dùng nhiều tài khoản cùng lúc (iOS 17).
- Tiện ích Chrome và Firefox (iOS 18.4): mở trang của tiện ích trong kho, chọn Thêm > Khác > Cài
  tiện ích trên trang này.
- Chế độ đọc, dịch sang tiếng Việt (qua Google Dịch), tìm trong trang, hình trong hình, nền tối.
- Cài đặt riêng từng trang: chặn quảng cáo, JavaScript, nền tối, cỡ chữ, CSS.
- Dấu trang, danh sách đọc sau, lịch sử, tệp đã tải, sáu công cụ tìm kiếm.

## Cài lên iPhone

**Có máy Mac:** mở `dtab.xcodeproj` bằng Xcode 16 trở lên, chọn Team ở mục Signing & Capabilities,
cắm iPhone rồi bấm Run.

**Không có máy Mac:** tải file `.ipa` ở [trang Releases](https://github.com/kogayduoc-droid/DTab/releases/latest).
File này chưa ký, cần cài bằng Sideloadly hoặc AltStore với Apple ID của bạn. Với Apple ID miễn phí, app hết hạn sau 7 ngày và phải cài lại.

## Giới hạn

- iOS tạm dừng cả app khi bạn chuyển sang app khác hoặc khoá máy, trừ khi đang phát tiếng.
- Tiện ích dùng tính năng iOS chưa có (ví dụ chặn mạng kiểu cũ của uBlock Origin) sẽ không chạy đủ.
  Dark Reader đã được thử và chạy được.
- Chưa có đồng bộ iCloud.
- Mỗi trang tốn bộ nhớ riêng. Khi thiếu bộ nhớ, iOS có thể dừng bớt tab; tab đó có hình mặt trăng và
  tự tải lại khi được chọn.
- Sau khi mở lại app, các tab đang ẩn chỉ tải khi được chọn.
- Tắt tiếng áp dụng cho video và audio thông thường, không áp dụng cho game dùng Web Audio.

## Cấu trúc

- `dtab/Model`: danh sách tab, nhóm, ô và cửa sổ nổi, cài đặt, dấu trang, danh sách chặn, lưu phiên.
- `dtab/Web`: webview của từng tab, script chèn vào trang, chặn quảng cáo, tải tệp, hộp thoại.
- `dtab/Extensions`: cài và chạy tiện ích.
- `dtab/Resources/Readability.txt`: Mozilla Readability 0.6.0, giấy phép Apache 2.0.
- `dtab/Resources/Lexend-*.ttf`: phông chữ Lexend, giấy phép SIL OFL.
- `dtab/Views`: giao diện SwiftUI; màu, phông và mặt kính nằm trong `Theme.swift`.
- `dtabTests`: có test chạy webview thật để kiểm tra các tab chạy song song.

## Ra bản mới

Tăng `MARKETING_VERSION` trong project, viết lại `docs/release-notes.md` rồi đẩy lên `main`. Khi test đạt,
GitHub tự tạo release kèm file `.ipa`. Nếu số phiên bản đã có release thì bước này được bỏ qua.
