# Đóng góp cho VMware-Workstation-Pro-For-broadcom

Tạo nhánh riêng từ nhánh mặc định đã cập nhật. Ghi lại mã commit bằng `git rev-parse HEAD` và phiên bản công cụ để người khác chạy lại. Tách thay đổi theo từng lỗi và kèm ca thử tái hiện.

Cần Python, Bash và PowerShell 7. Đối chiếu danh mục cần mạng. Chỉ bổ sung mã băm khi có nguồn độc lập và đúng tên tệp. Không chạy bộ cài trong kiểm thử.

## Kiểm tra từ thư mục gốc

```sh
python tests/check_downloads.py
python tests/check_archive.py
```

Trong đề nghị hợp nhất, ghi kết quả trước và sau, điều chưa kiểm chứng và nguồn của thư viện mới kèm giấy phép tương thích. Giữ nguyên các thông báo bản quyền. Khi cần hoàn tác, dùng `git revert <commit>` trên một nhánh mới và chạy lại các kiểm tra trên.

Đọc [hướng dẫn bảo mật](SECURITY.md) trước khi gửi dữ liệu chẩn đoán.

## Đo lại SHA-256

Chạy thủ công quy trình `verify-bytes.yml` để đọc khoảng 3 GB hoặc dùng `python tests/verify_archive_bytes.py 17.5.1` cho một phiên bản. Mỗi lần đọc đều so với mã đã ghim. Mã băm trùng khớp xác nhận nội dung tệp theo nguồn đối chiếu. Hãy kiểm tra thêm chữ ký nhà phát hành trước khi cài.
