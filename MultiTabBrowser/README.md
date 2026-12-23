# Đa Tab

Trình duyệt cho iPhone và iPad (iOS 16 trở lên) chạy nhiều tab cùng một lúc.

<img src="docs/screenshot.png" width="300" alt="Bốn trang web chạy cùng lúc trên màn hình iPhone">

- Chia màn hình 1, 2, 4 hoặc 6 ô; mỗi ô là một trang đang chạy thật.
- Tab không hiện trên màn hình vẫn chạy tiếp, không bị đóng băng.
- Tiếng: mặc định chỉ nghe tab đang chọn, các tab khác vẫn phát nhưng im lặng. Bật
  "Nghe tất cả tab cùng lúc" trong menu ⋯ để mọi tab cùng có tiếng (cần iOS 16.4; tiếng ở chế độ
  này bị tắt nếu iPhone đang gạt im lặng).
- Xem bản máy tính, toàn màn hình, tải tệp, tự khôi phục tab khi mở lại app.

## Cài lên iPhone

**Có máy Mac:** mở `DaTab.xcodeproj` bằng Xcode 16 trở lên, chọn Team ở mục Signing & Capabilities,
cắm iPhone rồi bấm Run.

**Không có máy Mac:** vào tab Actions trên GitHub, mở lần chạy "Build Da Tab (iOS)" mới nhất, tải
`DaTab-unsigned-ipa` và giải nén để lấy file `.ipa`. File này chưa ký, cần cài bằng Sideloadly hoặc
AltStore với Apple ID của bạn. Với Apple ID miễn phí, app hết hạn sau 7 ngày và phải cài lại.

## Giới hạn

- iOS tạm dừng cả app khi bạn chuyển sang app khác hoặc khoá máy.
- Mỗi trang tốn bộ nhớ riêng. Khi thiếu bộ nhớ, iOS có thể dừng bớt tab; tab đó có hình mặt trăng và
  tự tải lại khi được chọn.
- Sau khi mở lại app, các tab đang ẩn chỉ tải khi được chọn.
- Tắt tiếng áp dụng cho video và audio thông thường, không áp dụng cho game dùng Web Audio.

## Cấu trúc

- `DaTab/Model`: danh sách tab, bố cục ô, thanh địa chỉ, lưu phiên.
- `DaTab/Web`: webview của từng tab, âm thanh, hộp thoại.
- `DaTab/Views`: giao diện SwiftUI.
- `DaTabTests`: có test chạy webview thật để kiểm tra các tab chạy song song.
