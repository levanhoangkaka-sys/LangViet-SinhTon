# LÀNG VIỆT: SINH TỒN | v0.1

Game sinh tồn 3D nguyên bản, Swift + UIKit + SceneKit, iOS 16+. Bản đồ làng Việt 160 x 160 m, 17 bot, 3 vũ khí hư cấu, vòng bo, nhặt đồ và HUD cảm ứng. Chơi ngoại tuyến.

## Build
Chạy python3 scripts/prepare_assets.py để tạo icon và hiệu ứng âm thanh tạm bằng Python, sau đó mở LangViet.xcodeproj bằng Xcode. Workflow GitHub Actions tạo LangViet-unsigned.ipa. Bản IPA chưa ký cần được ký bằng chứng chỉ và provisioning profile hợp lệ trước khi cài đặt. Không cần thay đổi quyền riêng tư kho hoặc cài dependency bổ sung.

## Kiểm thử
Đây là prototype, chưa xác nhận chạy trên thiết bị iPhone. Tài nguyên nhị phân được tạo lại từ mã trong CI; chúng không giống byte-for-byte với ZIP ban đầu. Không sử dụng tài sản hay mã nguồn của PUBG.
