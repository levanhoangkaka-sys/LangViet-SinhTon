# Làng Việt Sinh Tồn — bản thử 0.6

Game sinh tồn góc nhìn thứ ba viết bằng Swift, UIKit và SceneKit cho iOS 16+. Bản đồ nông thôn 768 × 768 m, chế độ 32 hoặc 16 người gồm người chơi và đối thủ AI offline. Thiết bị mục tiêu để tinh chỉnh: iPhone 14 Pro / Pro Max; chưa đo FPS trên máy thật.

Bản 0.6 bổ sung model súng/vật phẩm và âm thanh ghi âm, HUD và kho đồ, bản đồ lớn, ngồi/nằm/nhảy, đổi vai ngắm, hồi máu có thời gian, cửa tương tác và nội thất. Sáu loại súng hiện dùng chung ba mesh; ngồi/nằm sử dụng tư thế thay thế. Chưa có multiplayer, xe điều khiển được hay cơ chế nhảy dù.

- [Cách build và phạm vi kiểm tra](BUILD_V06.md).
- [Nguồn và giấy phép](THIRD_PARTY.md).
- [Bộ tài nguyên miễn phí, bản kiểm tra 3](https://github.com/levanhoangkaka-sys/LangViet-SinhTon/releases/tag/assets-20261216-r3): ZIP thực tế 322.460.146 byte, có manifest SHA-256, credits và phân loại; không bao gồm dữ liệu trích từ PUBG.
- [Kết quả build 0.6](https://github.com/levanhoangkaka-sys/LangViet-SinhTon/actions/workflows/build-v06.yml): chỉ xuất bản IPA thử sau khi build ARM64 và kiểm tra mô phỏng Mượt/HD đều đạt.

Dùng workflow `Build and verify Lang Viet v0.6` trên nhánh `game-v06-battle-royale`. Tài nguyên được khôi phục từ các release có checksum; converter và thư viện đã khóa phiên bản nằm trong `game_tools/`. Không cần công cụ hay tài nguyên trả phí. IPA chưa ký cần chữ ký hợp lệ trước khi cài lên iPhone.
