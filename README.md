# LOTUSTUBE iOS (SwiftUI) — Build IPA tự động cho ESign

Dự án mã nguồn **LOTUSTUBE iOS** hoàn chỉnh viết bằng SwiftUI, tích hợp đầy đủ tính năng như bản Windows và bổ sung các nút điều khiển người dùng yêu cầu:

- **Nút Phóng to màn hình (`Phóng to` / Fullscreen)**: mở trình phát toàn màn hình xoay ngang tự động kèm nút **Thu nhỏ**, **Video trước**, **Tiếp**.
- **Nút Video trước đó (`Video trước`)**: quay lại đúng video vừa phát trước đó từ cả màn hình Watch, Mini-Player và Fullscreen (`previousStack` + `playPrevious()`).
- **Nút Quay lại (`← Quay lại`)**: điều hướng lùi lịch sử màn hình Tìm kiếm / Kênh / Playlist.
- **Đề xuất theo sở thích thiết bị (không cần đăng nhập)**: tự động học thể loại video/nhạc hay xem trên iPhone (`LibraryStore` + `TasteProfile`) với tỷ trọng `[3, 2, 1, 1]`.
- **Phát mượt từ `0:00`**: tắt `resumePosition` mặc định và chỉ skip SponsorBlock từ `>= 1.5s`.
- **Ảnh nền cá nhân (`wallpaper.webp`) + Icon LOTUSTUBE** đóng gói sẵn trong `Resources/`.

## Cách biên dịch ra file `LOTUSTUBE.ipa` miễn phí không cần máy Mac

1. Tạo một repository mới trên GitHub (ví dụ `lotustube-ios`).
2. Upload toàn bộ thư mục `C:\Users\Admin\Documents\lotustube-ios-source` lên repository đó (lưu ý phải có thư mục ẩn `.github/workflows/build-ipa.yml`).
3. Vào tab **Actions** trên GitHub -> chọn workflow **Build LOTUSTUBE IPA** -> bấm **Run workflow** (hoặc nó tự chạy ngay khi push lên nhánh `main`).
4. Chờ khoảng 2–3 phút để GitHub Actions (`macos-latest` + Xcode) build xong -> kéo xuống mục **Artifacts** -> tải file **`LOTUSTUBE-iOS-IPA.zip`** về, giải nén lấy **`LOTUSTUBE.ipa`**.
5. Import `LOTUSTUBE.ipa` vào **ESign** trên iPhone, ký bằng chứng chỉ của bạn và cài đặt.
