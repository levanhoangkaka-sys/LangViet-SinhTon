# Bàn giao Làng Việt Sinh Tồn 0.6

Mục tiêu: nâng cấp game sinh tồn góc nhìn thứ ba theo hướng chân thực, thiết bị thử chính iPhone 14 Pro / Pro Max. Toàn bộ tài nguyên và công cụ sử dụng phải miễn phí. Phân biệt nhân vật mặc định với skin; không dùng dữ liệu trích từ PUBG. Người dùng đã yêu cầu lưu mã/tài nguyên lên GitHub và chụp ảnh game thực tế.

## Mã nguồn và tài nguyên

- Nhánh phát triển: `game-v06-battle-royale`; mã sửa lỗi cảnh mới nhất: `74b2abc63f971e788c9624658770045e4e1af8db`.
- Bộ tài nguyên đầy đủ: release `assets-20261216-r3`, file `LangViet-SinhTon-Free-Assets-20261216.zip`, 322.460.146 byte.
- SHA-256 ZIP: `00a5ce863a7cf980597d5751c99338fd6796b34af075feba228adcb54026d55e`.
- ZIP chứa 186 GLB, 18 GLB có rig, 125 tên animation; có nguồn, giấy phép, danh mục độ phủ và lỗi tải. Một số GLB dùng meshopt/KTX2. Chưa đủ mọi hoạt ảnh yêu cầu, đặc biệt nằm/bò và nhảy dù.
- Tài nguyên nền/nhân vật/địa hình game được khôi phục từ release `v0.5-ci-assets`, `hd-art-inputs.tar.gz` và file SHA đi kèm.
- `game_tools/` chuyển bộ miễn phí thành 11 model native, 38 texture RGBA 1K và 16 WAV thực tế. Dependency Node khóa trong package-lock; các nguồn và biến đổi có báo cáo/credits.

## Phần đã triển khai

HUD/kho đồ/bản đồ lớn; nút ngồi/nằm/nhảy và đổi vai ngắm; bắn theo camera, chặn nòng súng xuyên tường sát người; nạp đạn/hồi máu có thời gian; cửa mở/đóng có va chạm, nội thất; model súng/vật phẩm và âm thanh ghi âm; đồ họa Mượt/HD; thông báo tác giả/giấy phép trong cài đặt.

Game vẫn offline với AI, bản đồ 768 × 768 m, chế độ 32/16 người. Sáu súng dùng ba mesh; ngồi/nằm dùng tư thế thay thế. Chưa có xe lái được, nhảy dù hay multiplayer. Chưa đo FPS/nhiệt/bộ nhớ trên iPhone thật.

## Thiết lập, build và kiểm tra

Xem `BUILD_V06.md`, `game_tools/README.md` và `.github/workflows/build-v06.yml` để có URL tải và checksum cụ thể. Workflow dùng runner công khai tiêu chuẩn Ubuntu/macOS, Node 22, Python 3, FFmpeg, KTX-Software 4.4.2 và Xcode.

```sh
npm ci --prefix game_tools --no-audit --no-fund
node game_tools/convert_combat.mjs COLLECTION_ROOT native-art
python3 game_tools/prepare_audio.py COLLECTION_ROOT native-art
# Khôi phục hd-art-inputs.tar.gz, chép nội dung native-art vào LangViet/Art rồi:
xcodebuild -project LangViet.xcodeproj -scheme LangViet -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build ARCHS=arm64 CODE_SIGNING_ALLOWED=NO build
LANGVIET_CI_HD=0 bash scripts/smoke_ios.sh
mv smoke smoke-balanced
LANGVIET_CI_HD=1 bash scripts/smoke_ios.sh
```

IPA chưa ký; cần ký hợp lệ trước khi cài. Workflow chỉ xuất bản IPA thử khi build ARM64 và hai lượt kiểm tra mô phỏng đều đạt. Kiểm tra gồm nguồn tài nguyên, chiến đấu, cửa, HUD, nhặt đồ và luồng đăng nhập cục bộ → sảnh → tạo trận → khu chờ → chiến đấu.

## Lịch sử lỗi và trạng thái xác minh

- Bộ tài nguyên r3 đã qua kiểm tra CRC ZIP, manifest SHA-256, decode geometry và glTF validator.
- CI 49815199145: thiếu FFmpeg ở runner Ubuntu. Đã bổ sung cài đặt rõ ràng.
- CI 49816910218: chuyển tài nguyên và build/đóng gói ARM64 đạt; mô phỏng văng sau `battle scene constructed`, SceneKit `Assertion 'mesh' failed. Null argument`, SIGSEGV. Chưa chạy được kiểm tra HD.
- Bản 74b2abc bỏ các phép gộp mesh/LOD mới trong Map, giữ nguyên các node, nội thất và cửa; tiếp tục cắt cảnh theo khoảng cách. Đây là sửa để cô lập lỗi; cần kết quả CI xác nhận.
- Lượt kiểm tra sau sửa: https://github.com/levanhoangkaka-sys/LangViet-SinhTon/actions/runs/49877809968
- Trạng thái tại lần ghi này: đang kiểm tra, chưa xác nhận bản 0.6 vào trận thành công. Không dùng IPA lỗi làm bản đã kiểm chứng.

## Việc cần làm tiếp

1. Đọc kết quả CI mới, lấy ảnh sảnh/khu chờ/trong trận từ artifact `LangViet-v06-test-reports`; xử lý lỗi còn lại nếu có.
2. Khi CI đạt, dùng release `v0.6.0-rc.<run_number>` đúng commit; thử trên iPhone thật và ghi FPS/nhiệt/bộ nhớ, kiểm tra nhiều ngón và một trận dài.
3. Sau ổn định, ưu tiên hoạt ảnh nằm/bò, nhảy dù, nhân vật nữ/chọn skin trong runtime và phương tiện.

ZIP tài nguyên đã ở GitHub Releases. Upload một ZIP 322 MB qua công cụ Drive bị giới hạn 100 MiB; trình duyệt Drive chưa đăng nhập. Chưa bàn giao Drive. Không lưu mật khẩu, token hay chứng chỉ ký trong repository.
