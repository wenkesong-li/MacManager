# Mac Manager

<details>
<summary>Tiếng Việt · Languages (21)</summary>

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [Русский](README.ru.md) · [Türkçe](README.tr.md) · [فارسی](README.fa.md) · [العربية](README.ar.md) · [हिन्दी](README.hi.md) · [Bahasa Indonesia](README.id.md) · [Nederlands](README.nl.md) · [Polski](README.pl.md) · [Svenska](README.sv.md) · [ไทย](README.th.md) · **Tiếng Việt**

</details>

[Phiên bản 3.0.0](https://github.com/wenkesong-li/MacManager/releases/tag/v3.0.0) · [Tải DMG cho Apple Silicon](https://github.com/wenkesong-li/MacManager/releases/download/v3.0.0/MacManager-3.0.0.dmg) · macOS 14 trở lên · [Các bản phát hành](https://github.com/wenkesong-li/MacManager/releases) · [Hướng dẫn bằng tiếng Trung](docs/USER_GUIDE.zh-CN.md)

Tác giả [文可颂](https://github.com/wenkesong-li) · [Kho mã của tác giả](https://github.com/wenkesong-li?tab=repositories) · [Kho mã dự án](https://github.com/wenkesong-li/MacManager)

Xem dung lượng trống ngay trên thanh menu, tìm tiến trình đang chiếm bộ nhớ hoặc mở ảnh từ Finder để chú thích. Khi làm việc với dự án, bạn có thể đổi phiên bản JDK, khởi động cơ sở dữ liệu và kiểm tra các bản dựng cũ theo từng thư mục.

![Trang chủ hiển thị dung lượng ổ đĩa, CPU, bộ nhớ, mạng và công cụ thường dùng](assets/locales/vi.jpg)

## Cài đặt và mở lần đầu

Bộ cài được ký cục bộ và chưa qua quy trình công chứng ứng dụng của Apple. Hãy kiểm tra nguồn tải và mã SHA-256 trên trang phát hành trước khi cài đặt.

1. Mở tệp DMG, kéo **Mac Manager.app** vào thư mục **Ứng dụng**, đẩy ảnh đĩa ra rồi mở ứng dụng từ thư mục vừa cài.
2. Bấm **M** trên thanh menu để xem tình trạng máy, bấm hai lần để mở cửa sổ chính hoặc bấm chuột phải để xem danh sách công cụ. Nhấn **⌘F** để tìm kiếm.
3. Mặc định, ứng dụng chọn ngôn ngữ theo thứ tự ưu tiên của macOS. Vào **Cài đặt → Giao diện → Ngôn ngữ giao diện** để chọn một trong 21 ngôn ngữ hoặc quay về **Theo hệ thống**. Các ngôn ngữ mới hỗ trợ giao diện chính. Những mục chưa dịch sẽ hiển thị bằng tiếng Anh.

**Cập nhật trong ứng dụng** · Nếu đã cài phiên bản 1.38.28 từ tệp DMG, hãy chọn **Cài đặt → Giới thiệu và cập nhật → Kiểm tra bản cập nhật**. Mac Manager sẽ chỉ tải phần thay đổi nếu có hoặc tải cả gói khi cần và xác minh chữ ký trước khi cài đặt.

## Mở công cụ từ trang chủ

| Vị trí bấm | Thao tác |
| --- | --- |
| Hình, tên hoặc dung lượng ổ đĩa | Xem phân bổ dung lượng. Bạn cũng có thể kéo qua ba ngôi sao rồi thả chuột để hình trở về vị trí ban đầu. |
| CPU hoặc bộ nhớ | Xem danh sách tiến trình được sắp xếp theo chỉ số đã chọn. Bấm biểu tượng biểu đồ để xem xu hướng trong một phút qua. |
| Mạng hoặc pin | Xem các mạng Wi-Fi đã lưu hoặc [hẹn giờ giữ máy thức](assets/awake.png). |

Bấm biểu tượng bút chì cạnh **Máy Mac của tôi** để đổi tên hiển thị trên trang chủ và bảng M. Tên máy tính trong macOS vẫn giữ nguyên.

Trong [Công cụ thường dùng](assets/home-tools.png), các mục bạn ghim luôn đứng đầu. Ứng dụng gợi ý thêm tối đa 3 công cụ đã mở ít nhất 3 lần trong 14 ngày qua. Bấm chuột phải rồi chọn **Gỡ và không gợi ý lại** để ẩn một mục. Muốn xóa thống kê trên máy, mở **Tất cả công cụ**, tắt **Tự động gợi ý** rồi bấm **Xong**.

| Bảng M | Chủ đề và giao diện |
| --- | --- |
| <img src="assets/menu_bar.png" width="310" alt="Các chỉ số hệ thống và tác vụ nhanh trên bảng M"> | <img src="assets/tray-theme.png" width="310" alt="Bộ chọn chủ đề và chế độ sáng hoặc tối"> |

Bấm biểu tượng bảng màu để chọn **Sông băng**, **Đêm cực** hoặc **Bình minh**. Chọn **Theo hệ thống** để đồng bộ với macOS, hoặc bấm biểu tượng mặt trời hay mặt trăng để chuyển nhanh giữa chế độ sáng và tối.

## Xử lý ảnh và tệp

- [Kéo chọn vùng màn hình](assets/capture.png) để chụp ảnh hoặc quay video. Khi xem ảnh, nhấn **⌘E** để [cắt xén, xoay hoặc thêm mũi tên](assets/viewer-edit.png), sau đó lưu bản sao.
- Trích xuất văn bản ngay trong cửa sổ xem trước. Tính năng [dịch văn bản](assets/viewer-translate.png) cần macOS 15 trở lên và các gói ngôn ngữ tương ứng.
- [Duyệt nhiều thư mục cạnh nhau](assets/finder.png) để so sánh tệp. Kiểm tra các bản trùng lặp trước khi xóa. Dọn sạch Thùng rác sẽ xóa vĩnh viễn các tệp trong đó.

## Quản lý môi trường phát triển

Mở **Không gian phát triển → Môi trường và triển khai → Quét nhanh**. Nếu còn thiếu công cụ, hãy thêm thư mục cài đặt. Kiểm tra phiên bản và đường dẫn tệp thực thi trước khi khởi động dịch vụ.

![Danh sách dịch vụ trên máy kèm phiên bản, đường dẫn và trạng thái](assets/environment.png)

- [Đối chiếu phiên bản](assets/versions.png) JDK, Node.js và Python với các bản phát hành chính thức. Cài bản được hỗ trợ qua Homebrew hoặc mise. Mở cửa sổ Terminal mới để dùng phiên bản mặc định vừa chọn.
- [Khởi động hoặc khởi động lại](assets/service-start.png) các bản MySQL, Redis, Nginx, MinIO và Nacos tương thích. Dừng dịch vụ do ứng dụng quản lý trước khi [đổi cổng](assets/service-ports.png), sau đó kiểm tra lại kết nối và tùy chọn mở khi đăng nhập.
- Nếu đã có Docker trên máy, bạn có thể triển khai MySQL, PostgreSQL hoặc Redis trong vùng chứa. Kiểm tra nguồn của từng Skill trước khi cập nhật hàng loạt.
- Mở [Bộ nhớ đệm AI và bản dựng](assets/ai-builds.png) để xem các bản cũ theo dự án và phiên bản. Kiểm tra tệp trong Finder trước khi chuyển vào Thùng rác.

> Khi bạn thoát Mac Manager, các dịch vụ độc lập do ứng dụng khởi chạy trực tiếp sẽ dừng. Homebrew tiếp tục quản lý các dịch vụ do chính Homebrew khởi chạy.

## Điều khoản sử dụng và tài liệu

Nội dung nguyên gốc được bổ sung trong Mac Manager 3.0 chỉ dành cho mục đích phi thương mại. Mã có sẵn và các thành phần của bên thứ ba vẫn tuân theo giấy phép ban đầu.

[Giấy phép](LICENSE) · [Bảo mật](SECURITY.md) · [Cập nhật có chữ ký](docs/IN_APP_UPDATES.md) · [Ghi chú phát hành bằng tiếng Trung](docs/releases/v3.0.0.zh-CN.md)
