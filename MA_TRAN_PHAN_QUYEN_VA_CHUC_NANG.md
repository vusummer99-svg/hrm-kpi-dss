# ĐẶC TẢ CHỨC NĂNG & MA TRẬN PHÂN QUYỀN (RBAC) — HRM KPI DSS

> **Mục đích tài liệu:** Mô tả trung thực 100% trạng thái phân quyền, cơ chế bảo mật và chức năng thực tế của từng vai trò trong mã nguồn hiện tại (`kpi-dss/`, `ai-service/`, `index.html`, `mobile_flutter/`) sau đợt tái cấu trúc đồng bộ RBAC 4 pha ngày **09/12/2026**, giữ nguyên 13 JPA Entity trên SQL Server `HRM_KPI_DSS`.

---

## 1. Tổng quan vai trò, tài khoản & cơ chế xác thực

Hệ thống chuẩn hóa **4 vai trò** đồng nhất ở cả 3 tầng: Backend (`kpi-dss/`), Web Dashboard (`index.html`) và Mobile App (`mobile_flutter/`).

| Vai trò chuẩn (`role`) | `idVaiTro` chuẩn | Tài khoản demo / mật khẩu | `idNhanVien` Backend trả về | `idPhongBan` | `currentUserId` trên Web sau login / đổi vai trò | Phạm vi dữ liệu |
| --- | :---: | --- | :---: | :---: | :---: | --- |
| **ADMIN** (Quản trị hệ thống kiêm Nhân sự) | `1` | `admin` / `123456` | `999` | Toàn hệ thống | `999` | 2 tab tách biệt: (1) Quản lý Tài khoản & (2) Quản lý Hồ sơ Nhân sự (thêm/sửa, xóa mềm nghỉ việc, PDF), thiết bị IoT & IP Backend |
| **GIAM_DOC** (Ban Giám đốc / BOD) | `2` | `giamdoc` hoặc `bgd` / `123456` | `888` | Toàn công ty | `888` | Điều hành toàn công ty, Ma trận 9-Box, 4 mô hình AI, Chatbot lãnh đạo, DSS động & duyệt chốt BOD |
| **TRUONG_PHONG** (Trưởng phòng) | `3` | `truongphong` / `123456` | `18` | `1` (CNTT) | `18` | Dữ liệu cá nhân + quản lý, duyệt KPI, nhân sự, chấm công & dự báo nghỉ việc thuộc phòng ban mình |
| **NHAN_VIEN** (Nhân viên) | `4` | `nv01`..`nv50` / `123456` | Theo SQL Server (`nv01` = `4`, `nv02` = `5`, ...) | Theo SQL Server (`nv01` = `1`) | `4` (`nv01` mặc định) | Chỉ dữ liệu, tự đánh giá KPI/ASK, kết quả DSS, đào tạo KNN & chấm công của chính mình |

### Cơ chế xác thực & enforce phía Server (`kpi-dss/security/`)
- **`TokenService.java`:** Phát hành token định dạng JWT ký **HMAC-SHA256 (`HS256`)** (cấu hình `app.auth.secret`, hạn mặc định `24` giờ qua `app.auth.ttl-hours`), mang payload `(uid, sub, role, dept, jti, exp)`, xác minh chữ ký constant-time và hỗ trợ thu hồi token trong bộ nhớ khi gọi `POST /api/auth/logout`.
- **`RbacAuthFilter.java`:** Filter (`OncePerRequestFilter`, `HIGHEST_PRECEDENCE`) chặn mọi `/api/**` chưa xác thực với **HTTP `401`** (trừ `/api/status` và `/api/auth/{login,register,current,logout}` — vẫn nạp `AuthUser` nếu gửi kèm Bearer token hợp lệ). Hỗ trợ header `X-API-Key` so khớp constant-time **chỉ** cho thiết bị phần cứng trên `POST /api/iot/attendance` và `POST /api/iot/heartbeat`.
- **Chống giả mạo phía Client:** Toàn bộ controller lấy danh tính từ `AuthUser.fromRequest(request)`, **bỏ qua hoàn toàn header `X-User-Role`** và các cờ `isExecutive` / `idNhanVien` / `idNguoiTao` do client tự truyền.
- **Web (`index.html`) & Mobile (`api_service.dart`):** Tự động gắn `Authorization: Bearer <token>` trên mọi yêu cầu gọi API (Web qua interceptor `window.fetch` và mở PDF qua Blob `openAuthenticatedPdf`; Mobile qua `_authHeaders()` trong singleton `ApiService`).

---

## 2. Ma trận phân quyền tổng hợp (Backend + Web + App Flutter)

Ký hiệu: **Có** = được phép & hiển thị | **Phòng ban** = chỉ dữ liệu cùng `idPhongBan` | **Cá nhân** = chỉ bản thân | **Xem thử** = chỉ đọc (`isReadOnlyPreview`) | **Không** = ẩn UI & bị Backend chặn `403`.

| Nhóm | Chức năng | ADMIN | GIAM_DOC | TRUONG_PHONG | NHAN_VIEN | Kiểm tra ở Backend |
| --- | --- | :---: | :---: | :---: | :---: | --- |
| **Xác thực** | Đăng nhập username/password & nút demo nhanh (`admin`, `giamdoc`/`bgd`, `truongphong`, `nv01`) | Có | Có | Có | Có | `POST /api/auth/login` (cấp token HS256) |
| **Xác thực** | Đăng ký tài khoản mới | Tạo được theo role | Chỉ tạo `NHAN_VIEN` | Chỉ tạo `NHAN_VIEN` | Chỉ tạo `NHAN_VIEN` | `POST /api/auth/register` (ép cứng `NHAN_VIEN` nếu không phải token `ADMIN`) |
| **Xác thực** | Tự đổi mật khẩu tài khoản của chính mình | Có *(TK có trong DB)* | Có *(TK có trong DB)* | **Có** | **Có** | `POST /api/auth/change-password` (kiểm tra mật khẩu hiện tại, tối thiểu 6 ký tự; tắt bypass `123456` sau khi đổi) |
| **Xác thực** | Đăng xuất & thu hồi token | Có | Có | Có | Có | `POST /api/auth/logout` |
| **Điều hướng (App)** | Màn hình mặc định sau đăng nhập | `Quản trị` (4 tab: Quản trị, Hồ sơ NS, Tài khoản, Cài đặt) | `Tổng quan` (4 tab: Tổng quan, Cá nhân, Kết quả, Cài đặt) | `Trang chủ` (4 tab + lối tắt phòng ban) | `Trang chủ` (4 tab) | Đồng bộ theo `idVaiTro` / token |
| **Điều hướng (App)** | Chuyển góc nhìn trong menu 3 gạch (`Drawer`) | **Xem thử** (chỉ đọc, không nộp/duyệt KPI) | **Có** (chuyển về giao diện cá nhân) | Không | Không | UI khoá `isReadOnlyPreview` + Backend chặn `ADMIN` (`403`) |
| **Điều hành BOD** | Dashboard điều hành & KPI tổng hợp toàn công ty | **Không** | **Có** | **Không** | **Không** | Chỉ `GIAM_DOC` (`403` cho role khác) |
| **Điều hành BOD** | Ma trận 9-Box toàn công ty | **Không** | **Có** | **Không** | **Không** | `GET /api/dss/matrix` — chỉ `GIAM_DOC` |
| **Điều hành BOD** | Cấu hình tỷ trọng DSS động (`60/40`, `70/30`, `50/50`) lưu xuống `dbo.quy_tac_dss` | **Không** (chỉ đọc qua API) | **Có** | **Không** (chỉ đọc qua API) | **Không** (chỉ đọc qua API) | `PUT /api/dss/config` — chỉ `GIAM_DOC` |
| **Điều hành BOD** | Bấm **"Duyệt toàn bộ"** quyết sách DSS (chốt trạng thái `BOD_APPROVED` vào SQL Server) | **Không** | **Có** *(gọi API thật, bỏ qua `DRAFT` & phiếu chính chủ)* | **Không** | **Không** | `POST /api/dss/duyet-toan-bo` — chỉ `GIAM_DOC` |
| **Điều hành BOD** | Xuất PDF Báo cáo điều hành BOD (`E:\file_xuat`) | **Không** | **Có** | **Không** | **Không** | Chỉ hiển thị trên màn hình `GIAM_DOC`; API PDF yêu cầu đăng nhập |
| **Quản lý nhân sự** | Xem / tìm kiếm / lọc danh sách nhân sự (5 phòng ban) | **Có** (toàn bộ) | **Có** (toàn bộ, chỉ đọc) | **Phòng ban** (`24` NV CNTT) | **Không** *(ẩn tab Web & App)* | `GET /api/nhan-vien/danh-sach` (`NHAN_VIEN` → `403`, `TRUONG_PHONG` lọc `idPhongBan`) |
| **Quản lý Tài khoản** | Tab riêng `Quản lý Tài khoản`: xem danh sách tài khoản, trạng thái (`ACTIVE` / `UNASSIGNED` / `LOCKED`) | **Có (độc quyền)** | **Không** | **Không** | **Không** | `GET /api/tai-khoan` — chỉ `ADMIN` (không trả `matKhau`) |
| **Quản lý Tài khoản** | Cấp / gắn tài khoản đăng nhập mới cho nhân viên đã có hồ sơ | **Có (độc quyền)** | **Không** | **Không** | **Không** | `POST /api/tai-khoan` — chỉ `ADMIN` |
| **Quản lý Tài khoản** | Phân / đổi vai trò (`ADMIN`, `GIAM_DOC`, `TRUONG_PHONG`, `NHAN_VIEN`), khóa/mở khóa đăng nhập, reset mật khẩu | **Có (độc quyền)** | **Không** | **Không** | **Không** | `PUT /api/tai-khoan/{id}/{vai-tro,trang-thai}`, `POST /api/tai-khoan/{id}/reset-mat-khau` — chỉ `ADMIN` |
| **Quản lý nhân sự** | Xem **Hồ sơ cá nhân** & **tự sửa thông tin liên hệ** (`email`, `soDienThoai`, `tinhTrangHonNhan`, `khoangCachDiLam`; khóa chỉ đọc Mã NV, Phòng ban, Chức vụ, Vai trò) | **Có** *(TK có trong DB)* | **Có** *(TK có trong DB)* | **Có** *(cả Web & App)* | **Có** *(cả Web & App; mặc định khi mở Web/App)* | `GET /api/nhan-vien/me`, `PUT /api/nhan-vien/me` (allowlist 4 trường liên hệ; chặn trường tổ chức) |
| **Quản lý nhân sự** | Xem chi tiết hồ sơ nhân sự theo ID | **Có** | **Có** | **Phòng ban** | **Cá nhân** | `GET /api/nhan-vien/{id}` (chống IDOR; ẩn `matKhau` bằng `@JsonProperty(WRITE_ONLY)`) |
| **Quản lý nhân sự** | Xuất PDF danh sách nhân sự (`E:\file_xuat`) | **Có** | **Có** | **Phòng ban** | **Không** | Theo dữ liệu đã lọc từ server |
| **Quản lý nhân sự** | Luồng nhập hồ sơ nhân sự từ PDF (`E:\file_nhap`, file mẫu, upload, xem trước, lưu SQL Server) | **Có (độc quyền)** | **Không** | **Không** | **Không** | `/api/nhan-vien/import-pdf/*` — chỉ `ADMIN` (bỏ `X-User-Role`) |
| **Quản lý nhân sự** | Thêm / sửa đơn lẻ hồ sơ nhân viên (họ tên, phòng ban, chức vụ, người quản lý trực tiếp...) | **Có (độc quyền)** | **Không** | **Không** | **Không** | `POST /api/nhan-vien`, `PUT /api/nhan-vien/{id}` — chỉ `ADMIN` (không sửa username/mật khẩu/vai trò) |
| **Quản lý nhân sự** | Chuyển trạng thái nghỉ việc / khôi phục (**xóa mềm**, giữ lịch sử KPI/DSS và khóa đăng nhập) | **Có (độc quyền)** | **Không** | **Không** | **Không** | `PUT /api/nhan-vien/{id}/trang-thai`, `DELETE /api/nhan-vien/{id}` — chỉ `ADMIN` |
| **Quản lý nhân sự** | CRUD đơn lẻ danh mục `PhongBan`, `ChucVu`, `VaiTro` | Chỉ đọc (`/danh-muc`) | Chỉ đọc | Chỉ đọc | Chỉ đọc | Chưa làm form thêm/sửa/xóa 3 bảng danh mục (ngoài phạm vi) |
| **KPI & Đánh giá** | Tạo kỳ đánh giá, khởi tạo phiếu, phát hành phiếu hàng loạt & xem tất cả phiếu | **Không** | **Có** | **Không** | **Không** | Chỉ `GIAM_DOC` |
| **KPI & Đánh giá** | Tự đánh giá KPI/ASK & nộp phiếu (`DRAFT` → `SELF_SUBMITTED`) | **Không** | **Cá nhân** *(không tự duyệt)* | **Cá nhân** *(cả Web & App)* | **Cá nhân** *(cả Web & App)* | `POST /api/kpi/phieu-danh-gia/{id}/nhan-vien-nop` (kiểm tra chính chủ, chặn `ADMIN`, trả `409` nếu đã khoá) |
| **KPI & Đánh giá** | Sửa điểm nhân viên tự chấm của người khác (`canEditSelf`) | **Không** | **Không** | **Không** | **Không** | Chặn server (`403`) + chống giả mạo `idChiTiet` chéo phiếu trong `KpiService` |
| **KPI & Đánh giá** | Thẩm định & duyệt phiếu KPI cấp dưới (`SELF_SUBMITTED` → `COMPLETED`) | **Không** | **Có** *(trừ phiếu chính chủ)* | **Phòng ban / cấp dưới** *(trừ phiếu chính chủ)* | **Không** | `POST /api/kpi/phieu-danh-gia/{id}/quan-ly-duyet` (chặn tự duyệt `403`, chặn `ADMIN` `403`) |
| **KPI & Đánh giá** | Xem kết quả đánh giá DSS cá nhân (9-Box) & xuất PDF cá nhân | **Không** | **Có** | **Cá nhân** *(xem được phòng ban qua API)* | **Cá nhân** | `GET /api/dss/nhan-vien/{id}` (chặn `ADMIN` `403`, chống IDOR) |
| **Máy chấm công** | Chấm công cá nhân (chặn chấm hộ; mốc đúng giờ `08:00`) | **Cá nhân** | **Cá nhân** | **Cá nhân** | **Cá nhân** | `POST /api/iot/attendance` (Bearer user bị chặn `403` nếu chấm mã khác; bỏ `X-API-Key` cứng khỏi Web) |
| **Máy chấm công** | Xem nhật ký chấm công realtime (Web & App) | Web: Toàn bộ<br>App: Cá nhân | Web: Toàn bộ<br>App: Cá nhân | Web: Phòng ban + cá nhân<br>App: Toggle **Cá nhân / Phòng ban** | **Cá nhân** *(cả Web & App)* | `GET /api/iot/logs` (lọc trực tiếp phía server theo role) |
| **Máy chấm công** | Giám sát danh sách thiết bị IoT & nhúng mô phỏng Wokwi iframe (Web) | **Có** *(giám sát thiết bị App + iframe Web)* | **Có** *(chỉ xem thiết bị API; không mở iframe Web)* | **Không** | **Không** | `GET /api/iot/devices` — chỉ `ADMIN` / `GIAM_DOC` |
| **Phân tích AI** | Model 1 — Dự báo nguy cơ nghỉ việc (Random Forest) | **Không** | **Có** (toàn công ty + kích hoạt/đồng bộ) | **Phòng ban** *(chỉ xem; có màn hình `DepartmentRiskScreen` trên App)* | **Không** | `/api/ai/du-bao/danh-sach` (`GIAM_DOC` tất cả, `TRUONG_PHONG` lọc phòng ban, `ADMIN`/`NHAN_VIEN` → `403`) |
| **Phân tích AI** | Model 2 — Gợi ý đào tạo theo Competency Gap (KNN) | **Không** | **Có** | **Cá nhân / Phòng ban** | **Cá nhân** *(khoá dropdown trên Web)* | `/api/ai/training-recommendations/{id}` (`ADMIN` → `403`, chống IDOR) |
| **Phân tích AI** | Model 3 — Phát hiện bất thường & thiên vị chấm điểm (Isolation Forest) | **Không** | **Có (độc quyền)** | **Không** | **Không** | `GET /api/ai/anomalies` — chỉ `GIAM_DOC` |
| **Phân tích AI** | Model 4 — Báo cáo cảm xúc 360° toàn công ty (NLP) | **Không** | **Có (độc quyền)** | **Không** | **Không** *(ẩn tab Web & App)* | `GET /api/ai/sentiment/report` — chỉ `GIAM_DOC` |
| **Chatbot AI** | Hỏi đáp lãnh đạo toàn công ty (rủi ro nghỉ việc, thiên vị/trù dập, tổng quan công ty) | **Bị chặn** (`SECURITY_RESTRICTED`) | **Có (độc quyền)** | **Bị chặn** (`SECURITY_RESTRICTED`) | **Bị chặn** (`SECURITY_RESTRICTED`) | `POST /api/ai/chat` suy `isExecutive = auth.isGiamDoc()` (FastAPI `is_executive` cũng mặc định `False`) |
| **Chatbot AI** | Hỏi đáp cơ bản (đào tạo, hướng dẫn KPI/ASK, quy định chấm công `08:00`, lộ trình 9-Box) | Có | Có | Có | Có | Cho phép mọi tài khoản đã đăng nhập |
| **Chatbot AI** | Câu hỏi ngoài phạm vi HRM (VD: `"y te"`) | `UNKNOWN` | `UNKNOWN` | `UNKNOWN` | `UNKNOWN` | Từ chối rõ câu hỏi ở cả Java, FastAPI, Web & Flutter |
| **Cài đặt (App)** | Cấu hình hạ tầng kỹ thuật (địa chỉ IP Backend) | **Có** *(hoặc trước khi đăng nhập)* | **Không (đã ẩn)** | **Không** | **Không** | Ẩn theo `_isAdmin || widget.user == null` |
| **Cài đặt (App)** | Tham số chiến lược DSS (lưu `dbo.quy_tac_dss`) | **Không (đã ẩn)** | **Có** | **Không** | **Không** | `PUT /api/dss/config` — chỉ `GIAM_DOC` |
| **Cài đặt (App)** | Thông báo cá nhân KPI/DSS | **Không (đã ẩn)** | Có | Có | Có | Lưu trạng thái cục bộ trên App |
| **Cài đặt (App)** | Thông báo quản lý phòng ban (phiếu chờ duyệt, chuyên cần đội ngũ) | **Không (đã ẩn)** | Có | Có | **Không** | Lưu trạng thái cục bộ trên App |
| **Cài đặt (App)** | Thông báo chiến lược AI (rủi ro & lệch điểm) | **Không (đã ẩn)** | **Có** | **Không** | **Không** | Lưu trạng thái cục bộ trên App |

---

## 3. Tóm tắt chi tiết phạm vi 4 vai trò

### 3.1. `ADMIN` — Quản trị viên hệ thống (`idVaiTro = 1`, `admin`, `uid = 999`)
- **Được làm:** Nhập hồ sơ nhân sự hàng loạt từ PDF (`E:\file_nhap`), xem/tìm kiếm/xuất PDF danh sách nhân sự (`E:\file_xuat`), giám sát thiết bị IoT & nhúng Wokwi iframe (Web), cấu hình IP Backend (App `Cài đặt`), chấm công cá nhân (chặn chấm hộ), xem thông tin đường dẫn PDF (`/api/pdf/paths`), hỏi Chatbot AI phạm vi cơ bản, đăng ký tài khoản với vai trò chỉ định. Trên App có thể chuyển `Xem thử giao diện nhân viên` ở chế độ **chỉ đọc**.
- **Bị cấm:** Không xem/nộp/sửa điểm tự chấm/duyệt phiếu KPI; không xem DSS cá nhân hay Ma trận 9-Box; không sửa tỷ trọng DSS; không bấm `Duyệt toàn bộ`; không truy cập 4 mô hình AI & Chatbot AI lãnh đạo.

### 3.2. `GIAM_DOC` — Ban Giám đốc / BOD (`idVaiTro = 2`, `giamdoc` / `bgd`, `uid = 888`)
- **Được làm:** Dashboard điều hành toàn công ty (`9` tab trên Web, `Tổng quan` trên App), Ma trận 9-Box toàn công ty, đủ 4 mô hình AI (**độc quyền Model 3 thiên vị & Model 4 báo cáo cảm xúc 360° toàn công ty**), Chatbot AI cấp lãnh đạo, xem/xuất PDF toàn bộ danh sách nhân sự (chỉ đọc), tạo kỳ đánh giá / phát hành phiếu hàng loạt / duyệt chốt phiếu KPI (trừ phiếu chính chủ), chỉnh tỷ trọng DSS động lưu xuống `dbo.quy_tac_dss`, bấm `Duyệt toàn bộ` chốt `BOD_APPROVED` vào SQL Server, xem danh sách thiết bị & log chấm công toàn công ty.
- **Bị cấm:** Không nhập PDF nhân sự (`E:\file_nhap`); không sửa điểm nhân viên tự chấm; không tự duyệt phiếu của chính mình; **không hiển thị mục cấu hình IP Backend** trong Cài đặt App.

### 3.3. `TRUONG_PHONG` — Trưởng phòng (`idVaiTro = 3`, `truongphong`, `uid = 18`, `idPhongBan = 1`)
- **Được làm (Cá nhân):** Tự đánh giá KPI/ASK & nộp phiếu trên **cả Web và App**, xem/xuất PDF kết quả DSS cá nhân, gợi ý đào tạo cá nhân (KNN), chấm công cá nhân (chặn chấm hộ), hỏi Chatbot AI phạm vi thường.
- **Được làm (Phòng ban — đồng bộ Web & App):** Xem/xuất PDF danh sách nhân viên thuộc phòng mình (`24` nhân sự CNTT), duyệt phiếu KPI cấp dưới thuộc phòng mình (loại trừ phiếu chính chủ), xem nhật ký chấm công phòng ban (App có nút chuyển `Cá nhân` / `Phòng ban`), xem dự báo nguy cơ nghỉ việc (Model 1 Random Forest) lọc riêng cho phòng ban mình (`9` bản ghi; App có `DepartmentRiskScreen` trong Drawer và lối tắt `Quản lý phòng ban` ở Trang chủ).
- **Bị cấm:** Không còn nằm trong cờ `isExec` trên Web; bị chặn hoàn toàn khỏi Dashboard BOD toàn công ty, Ma trận 9-Box toàn công ty, Model 3 (thiên vị/trù dập), Model 4 (cảm xúc toàn công ty), Chatbot AI lãnh đạo, nhập PDF, cấu hình DSS và cấu hình IP Backend.

### 3.4. `NHAN_VIEN` — Nhân viên (`idVaiTro = 4`, `nv01`..`nv50`, `nv01` có `uid = 4`)
- **Được làm:** Xem hồ sơ cá nhân, tự đánh giá KPI/ASK & nộp phiếu của chính mình, xem/xuất PDF kết quả DSS cá nhân, gợi ý đào tạo cá nhân (KNN — dropdown trên Web bị khoá), chấm công cá nhân (chặn chấm hộ) & **chỉ xem nhật ký chấm công của chính mình**, hỏi đáp Chatbot AI phạm vi thường.
- **Bị cấm:** Ẩn và chặn hoàn toàn danh sách nhân sự (`btn-tab-employees`), cảm xúc toàn công ty (`btn-tab-sentiment`), Dashboard BOD, Ma trận 9-Box, Model 1/3/4, log chấm công & hồ sơ/phiếu KPI của nhân viên khác (chống IDOR), nút chấm công hộ & Wokwi iframe trên Web.

---

## 4. Danh sách 63 REST API Backend (`kpi-dss/`) & Trạng thái bảo vệ quyền

*(Tách logic Quản lý Tài khoản và Quản lý Hồ sơ Nhân sự — giữ nguyên 13 JPA Entity trong SQL Server `HRM_KPI_DSS`, tổng cộng **63** endpoint.)*

| Controller | Method & Endpoint | Bảo vệ quyền thực tế ở Backend (`RbacAuthFilter` + Controller) |
| --- | --- | --- |
| `AuthController` (5) | `POST /api/auth/login` | Công khai — cấp token HS256; chặn `403` hồ sơ `pending_nv_*` (chưa cấp TK) hoặc `trangThaiHoatDong = false` (bị khóa / nghỉ việc); so khớp đúng mật khẩu DB |
| | `POST /api/auth/register` | Công khai — ép cứng `NHAN_VIEN`; chỉ token `ADMIN` hợp lệ mới tạo được vai trò khác |
| | `POST /api/auth/logout` | Thu hồi token HS256 hiện tại khỏi danh sách hợp lệ |
| | `POST /api/auth/change-password` | Yêu cầu đăng nhập — mọi tài khoản có trong `dbo.nhan_vien` tự đổi mật khẩu của chính mình |
| | `GET /api/auth/current` | Công khai — trả thông tin phiên hiện tại (nếu có Bearer token) và danh mục 4 vai trò |
| `TaiKhoanController` (5) | `GET /api/tai-khoan` | **Chỉ `ADMIN`** — danh sách tài khoản gắn nhân viên (`ACTIVE` / `UNASSIGNED` / `LOCKED`, ẩn mật khẩu) |
| | `POST /api/tai-khoan` | **Chỉ `ADMIN`** — cấp / gắn tài khoản đăng nhập mới cho nhân viên đã có hồ sơ |
| | `PUT /api/tai-khoan/{idNhanVien}/vai-tro` | **Chỉ `ADMIN`** — phân / đổi vai trò (chặn tự hạ quyền `ADMIN`) |
| | `PUT /api/tai-khoan/{idNhanVien}/trang-thai` | **Chỉ `ADMIN`** — khóa / mở khóa tài khoản đăng nhập (chặn tự khóa) |
| | `POST /api/tai-khoan/{idNhanVien}/reset-mat-khau` | **Chỉ `ADMIN`** — đặt lại mật khẩu (mặc định `123456` hoặc chuỗi ≥ 6 ký tự) |
| `NhanVienController` (15) | `GET /api/nhan-vien/danh-muc` | Yêu cầu đăng nhập — danh mục phòng ban, chức vụ, vai trò & danh sách người quản lý |
| | `GET /api/nhan-vien/danh-sach` | `ADMIN`/`GIAM_DOC`: tất cả · `TRUONG_PHONG`: lọc `idPhongBan` · `NHAN_VIEN`: **`403`** |
| | `GET /api/nhan-vien/me` | Yêu cầu đăng nhập — hồ sơ đầy đủ của chính người đang đăng nhập |
| | `PUT /api/nhan-vien/me` | Yêu cầu đăng nhập — tự sửa allowlist (`email`, `soDienThoai`, `tinhTrangHonNhan`, `khoangCachDiLam`), bỏ qua trường tổ chức |
| | `POST /api/nhan-vien` | **Chỉ `ADMIN`** — thêm hồ sơ nhân sự đơn lẻ (mặc định username chờ `pending_nv_*` cho tới khi cấp ở `TaiKhoanController`) |
| | `PUT /api/nhan-vien/{id}` | **Chỉ `ADMIN`** — sửa hồ sơ nhân sự đơn lẻ (họ tên, phòng ban, chức vụ, quản lý trực tiếp trên phiếu mở / tuỳ chọn trưởng phòng ban; không đụng tài khoản/vai trò) |
| | `PUT /api/nhan-vien/{id}/trang-thai` | **Chỉ `ADMIN`** — chuyển trạng thái nghỉ việc / khôi phục làm việc (xóa mềm) |
| | `DELETE /api/nhan-vien/{id}` | **Chỉ `ADMIN`** — xóa mềm (`trangThaiHoatDong = false`, không xóa cứng) |
| | `GET /api/nhan-vien/{id}` | `ADMIN`/`GIAM_DOC`: tất cả · `TRUONG_PHONG`: cùng phòng ban · `NHAN_VIEN`: chỉ chính chủ |
| | `GET /api/nhan-vien/import-pdf/sample` | **Chỉ `ADMIN`** (`403` cho role khác) |
| | `GET /api/nhan-vien/import-pdf/local-files` | **Chỉ `ADMIN`** |
| | `POST /api/nhan-vien/import-pdf/preview-local` | **Chỉ `ADMIN`** |
| | `POST /api/nhan-vien/import-pdf/create-sample-in-folder` | **Chỉ `ADMIN`** |
| | `POST /api/nhan-vien/import-pdf/preview` | **Chỉ `ADMIN`** |
| | `POST /api/nhan-vien/import-pdf/confirm` | **Chỉ `ADMIN`** |
| `KpiController` (12) | `GET /api/kpi/ky-danh-gia` | Yêu cầu đăng nhập (`401` nếu thiếu token) |
| | `POST /api/kpi/ky-danh-gia` | **Chỉ `GIAM_DOC`** |
| | `GET /api/kpi/tieu-chi` | Yêu cầu đăng nhập |
| | `GET /api/kpi/khung-nang-luc/{idChucVu}` | Yêu cầu đăng nhập |
| | `GET /api/kpi/phieu-danh-gia/nhan-vien/{idNhanVien}` | `ADMIN`: **`403`** · `NHAN_VIEN`: chính chủ · `TRUONG_PHONG`: bản thân + phòng mình · `GIAM_DOC`: tất cả |
| | `GET /api/kpi/phieu-danh-gia/quan-ly/{idNguoiDanhGia}` | `GIAM_DOC`: tất cả (trừ chính chủ) · `TRUONG_PHONG`: chỉ `id == self` (trừ chính chủ) · `ADMIN`/`NHAN_VIEN`: **`403`** |
| | `GET /api/kpi/phieu-danh-gia/tat-ca` | **Chỉ `GIAM_DOC`** |
| | `GET /api/kpi/phieu-danh-gia/{idPhieuDanhGia}` | `ADMIN`: **`403`** · chống IDOR cho `NHAN_VIEN` & `TRUONG_PHONG` (trả `phieu`, `nhanVien`, `kyDanhGia`, `danhSachTieuChi`) |
| | `POST /api/kpi/phieu-danh-gia/khoi-tao` | **Chỉ `GIAM_DOC`** |
| | `POST /api/kpi/phat-hanh-phieu-hang-loat` | **Chỉ `GIAM_DOC`** (lấy `idNguoiTao` từ `auth.userId()`) |
| | `POST /api/kpi/phieu-danh-gia/{idPhieu}/nhan-vien-nop` | Chính chủ phiếu · `ADMIN`: **`403`** · phiếu đã `COMPLETED`/`BOD_APPROVED`: **`409`** · chặn sửa `idChiTiet` chéo phiếu |
| | `POST /api/kpi/phieu-danh-gia/{idPhieu}/quan-ly-duyet` | `GIAM_DOC` hoặc `TRUONG_PHONG` phụ trách/cùng phòng · **chặn tự duyệt (`403`)** · `ADMIN`/`NHAN_VIEN`: **`403`** |
| `DssController` (6) | `GET /api/dss/config` | Yêu cầu đăng nhập (chỉ đọc tỷ trọng từ `dbo.quy_tac_dss`) |
| | `PUT /api/dss/config` | **Chỉ `GIAM_DOC`** (lưu dòng `CONFIG_WEIGHTS` trong `dbo.quy_tac_dss` và tuỳ chọn tính lại `ket_qua_dss`) |
| | `GET /api/dss/matrix` | **Chỉ `GIAM_DOC`** |
| | `POST /api/dss/duyet-toan-bo` | **Chỉ `GIAM_DOC`** (chốt `BOD_APPROVED` vào SQL Server, bỏ qua `DRAFT` & phiếu chính chủ) |
| | `GET /api/dss/nhan-vien/{idNhanVien}` | `ADMIN`: **`403`** · `NHAN_VIEN`: chính chủ · `TRUONG_PHONG`: bản thân + phòng mình · `GIAM_DOC`: tất cả |
| | `POST /api/dss/tinh-toan/{idPhieuDanhGia}` | **Chỉ `GIAM_DOC`** |
| `AiController` (9) | `GET /api/ai/du-bao/danh-sach` | `GIAM_DOC`: tất cả · `TRUONG_PHONG`: lọc `idPhongBan` · `ADMIN`/`NHAN_VIEN`: **`403`** |
| | `GET /api/ai/du-bao/nhan-vien/{idNhanVien}` | `GIAM_DOC`: tất cả · `TRUONG_PHONG`: cùng phòng ban · `ADMIN`/`NHAN_VIEN`: **`403`** |
| | `POST /api/ai/du-bao/kich-hoat/{idNhanVien}` | **Chỉ `GIAM_DOC`** |
| | `POST /api/ai/du-bao/dong-bo-toan-bo` | **Chỉ `GIAM_DOC`** |
| | `GET /api/ai/training-recommendations/{idNhanVien}` | `ADMIN`: **`403`** · `NHAN_VIEN`: chính chủ · `TRUONG_PHONG`: bản thân + phòng mình · `GIAM_DOC`: tất cả |
| | `GET /api/ai/anomalies` | **Chỉ `GIAM_DOC`** (độc quyền Model 3) |
| | `GET /api/ai/sentiment/report` | **Chỉ `GIAM_DOC`** (độc quyền Model 4 toàn công ty) |
| | `POST /api/ai/sentiment/analyze` | Yêu cầu đăng nhập |
| | `POST /api/ai/chat` | Yêu cầu đăng nhập — bỏ qua `isExecutive`/`idNhanVien` client gửi, tự suy `isExecutive = auth.isGiamDoc()` |
| `IotController` (5) | `POST /api/iot/attendance` | Bearer token: **chỉ chấm cho chính mình** (chấm hộ → `403`) · Phần cứng ESP32: `X-API-Key` hợp lệ |
| | `POST /api/iot/heartbeat` | Phần cứng (`X-API-Key`) hoặc token **`ADMIN`** |
| | `GET /api/iot/logs` | `ADMIN`/`GIAM_DOC`: tất cả · `TRUONG_PHONG`: phòng ban + cá nhân · `NHAN_VIEN`: chỉ cá nhân |
| | `GET /api/iot/devices` | **Chỉ `ADMIN` / `GIAM_DOC`** |
| | `GET /api/iot/kpi-sync/{idNhanVien}` | So khớp chính xác mã NV (bỏ `endsWith`); chống IDOR cho `NHAN_VIEN` & `TRUONG_PHONG` |
| `PdfStorageController` (5) | `GET /api/pdf/paths` | **Chỉ `ADMIN`** |
| | `GET /api/pdf/export-files` | **Chỉ `ADMIN` / `GIAM_DOC`** |
| | `GET /api/pdf/export-files/{fileName}` | Yêu cầu đăng nhập |
| | `POST /api/pdf/export` | Yêu cầu đăng nhập (sinh & lưu PDF vào `E:\file_xuat`) |
| | `POST /api/pdf/export-raw` | Yêu cầu đăng nhập (lưu PDF từ Flutter vào `E:\file_xuat`) |
| `TestController` (1) | `GET /api/status` | Công khai (health check) |

### Dịch vụ AI phụ trợ (`ai-service/main.py` — 8 endpoint nội bộ cổng `8000`)
- `GET /`, `POST /predict` (Random Forest `.pkl`), `POST /batch-predict`, `POST /recommend-training` (KNN `NearestNeighbors`), `POST /detect-anomalies` (Isolation Forest), `POST /analyze-sentiment` (từ điển cảm xúc tiếng Việt), `POST /batch-sentiment-report`, `POST /chat` (Keyword Router, **`is_executive` mặc định `False`**).

---

## 5. Quy tắc nghiệp vụ chuẩn & đồng bộ

- **Công thức DSS động:** Đọc từ dòng đánh dấu `phan_loai_9_box = 'CONFIG_WEIGHTS'` trong bảng `dbo.quy_tac_dss` (fallback chuẩn `S = 0.60 * KPI + 0.40 * ASK` khi bảng chưa có dòng cấu hình; bỏ qua dòng `CONFIG_WEIGHTS` khi tra luật 9-Box). `GIAM_DOC` chỉnh trực tiếp trên cả Web và App Flutter.
- **Cơ sở dữ liệu:** Giữ nguyên **13 JPA Entity** trên SQL Server `HRM_KPI_DSS`. Nhật ký chấm công IoT lưu tạm trên RAM (`CopyOnWriteArrayList` trong `IotController.java`, tối đa 50 bản ghi gần nhất).
- **Mốc giờ chấm công thống nhất `08:00`:** Trước `12:00` là `CHECK-IN` (đúng giờ trước **`08:00`**, sau **`08:00`** tính đi muộn — cấu hình `app.iot.work-start-time: "08:00"`); từ `12:00` trở đi là `CHECK-OUT` (mốc `17:30`). Đã đồng bộ 100% ở `IotController.java`, `AiService.java`, `ai-service/main.py`, `index.html`, `api_service.dart` và `settings_screen.dart`.
- **Ánh xạ nhân viên IoT:** `IotController` truy vấn tên và `idPhongBan` trực tiếp từ `NhanVienRepository` (`resolveEmployeeFromDb`), bỏ map cứng 4 mã và bỏ `endsWith` (tránh khớp nhầm `#1` với `#11`, `#21`).
- **Liên kết ổ đĩa PDF:** Thư mục nhập `E:\file_nhap` (chỉ `ADMIN`); thư mục xuất `E:\file_xuat`.

---

## 6. Trạng thái khắc phục 10 điểm bất nhất trước đây

| # | Vấn đề trước đây | Trạng thái | Cách xử lý đã áp dụng |
| :---: | --- | :---: | --- |
| 1 | Lệch quyền `TRUONG_PHONG` giữa Web và Mobile | **Đã xử lý** | Bỏ `TRUONG_PHONG` khỏi `isExec` trên Web; bật tự chấm KPI trên cả Web/App; bổ sung màn hình `DepartmentRiskScreen`, `Nhân sự phòng ban` và toggle log `Cá nhân / Phòng ban` trên App |
| 2 | Trùng quyền `ADMIN` vs `GIAM_DOC` | **Đã xử lý** | Tách biệt hoàn toàn: `ADMIN` chỉ quản trị nguồn PDF, IoT, IP Backend (xem thử nhân viên chỉ đọc); `GIAM_DOC` độc quyền BOD, 9-Box, Model 3/4, DSS động & duyệt chốt toàn bộ |
| 3 | Web chưa ẩn `btn-tab-employees` và `btn-tab-sentiment` với `NHAN_VIEN` | **Đã xử lý** | Ẩn triệt để trên Web (`NHAN_VIEN` chỉ còn 3 tab: `iot`, `training`, `eval`) và chặn `403` ở Backend |
| 4 | Lệch `currentUserId` trên Web khi đổi vai trò (`ADMIN`/`GIAM_DOC` cùng bằng `1`) | **Đã xử lý** | Đồng bộ qua `/api/auth/login` (`ADMIN = 999`, `GIAM_DOC = 888`, `TRUONG_PHONG = 18`, `NHAN_VIEN = 4`) |
| 5 | Client-side RBAC, giả mạo `X-User-Role`, `isExecutive` mặc định `true`, `/register` mở `role` | **Đã xử lý** | Bổ sung `TokenService` (HS256) + `RbacAuthFilter`; bỏ qua `X-User-Role`; `POST /api/ai/chat` suy quyền từ token (FastAPI mặc định `False`); `/register` ép cứng `NHAN_VIEN` |
| 6 | Lệch mốc giờ đi muộn (`08:00` vs `08:30`) | **Đã xử lý** | Thống nhất toàn hệ thống về **`08:00`** (`0` kết quả `08:30` trong mã nguồn chạy) |
| 7 | Nút `"Duyệt toàn bộ"` trên Mobile chỉ hiện `SnackBar` giả | **Đã xử lý** | Nối `POST /api/dss/duyet-toan-bo` (có hộp thoại xác nhận, lưu `BOD_APPROVED` vào SQL Server); ẩn khỏi `ADMIN`; thay nút duyệt giả trong bottom sheet 9-Box bằng nhãn trạng thái thật |
| 8 | `IotController.resolveEmployeeName` map cứng 4 mã | **Đã xử lý** | Thay bằng truy vấn `NhanVienRepository` (`resolveEmployeeFromDb`) |
| 9 | `IotController.syncKpiAttendance` dùng `endsWith` gây khớp nhầm `#1` vs `#11`, `#21` | **Đã xử lý** | Đổi sang so khớp chính xác `matchesEmployeeCode` |
| 10 | Cài đặt tỷ trọng DSS trên App chỉ lưu trạng thái client | **Đã xử lý** | Nối `GET/PUT /api/dss/config` lưu xuống `dbo.quy_tac_dss` (`CONFIG_WEIGHTS`) |

### Phạm vi & giới hạn còn lại (ghi rõ minh bạch)
- Giữ nguyên **13 JPA Entity** (`ddl-auto: none`): cột *địa chỉ văn bản* chưa có trong `dbo.nhan_vien` nên tự sửa liên hệ gồm `email`, `soDienThoai`, `tinhTrangHonNhan`, `khoangCachDiLam`; trường *người quản lý trực tiếp* đọc/ghi qua `phieu_danh_gia.id_nguoi_danh_gia` (các phiếu đang mở `DRAFT`/`SELF_SUBMITTED`) kết hợp fallback `phong_ban.id_truong_phong`.
- Chưa tách bảng vật lý `dbo.tai_khoan`: hồ sơ mới thêm chưa cấp tài khoản dùng định danh chờ `pending_nv_*` (`trangThaiTaiKhoan = UNASSIGNED`, bị `AuthController` chặn đăng nhập `403`); cả *khóa tài khoản* lẫn *chuyển nghỉ việc (xóa mềm)* đều dùng cột `trang_thai_hoat_dong = 0`.
- Chưa có form thêm/sửa/xóa cho 3 bảng danh mục phụ `PhongBan`, `ChucVu`, `VaiTro` (chỉ đọc qua `/api/nhan-vien/danh-muc`).
- Nhật ký chấm công IoT và danh sách thu hồi token (`logout`) lưu trên bộ nhớ RAM của tiến trình Spring Boot (reset khi khởi động lại server).
- Các công tắc thông báo push và sinh trắc học trong `settings_screen.dart` là cấu hình giao diện cục bộ (nút **Đổi mật khẩu** và **Cập nhật thông tin liên hệ** đã nối API thật xuống SQL Server).
- Dữ liệu điểm `kpi_progress`/`ask_knowledge` khi `mobile_flutter` không kết nối được server vẫn giữ lớp fallback ngoại tuyến cục bộ cho riêng luồng tự đánh giá/hiển thị offline (không kích hoạt fallback khi server trả `401`/`403`).

---

## 7. Kết quả kiểm thử đối chiếu (09/12/2026)

| Hạng mục kiểm thử | Kết quả |
| --- | --- |
| JUnit Backend (`AiServiceChatTest`, `PdfNhanVienServiceTest`, `RbacSecurityTest`) | **12/12 PASS** (`BUILD SUCCESS`) |
| Live REST API RBAC 4 vai trò + chống giả mạo `X-User-Role` / `isExecutive` + logout revocation (`:8089`) | **87/87 PASS** (`failed = 0`, `emps: 53/24`, `risks: 15/9`, `logs: 4/4/1`, round-trip `PUT /api/dss/config` `0.70/0.30` → khôi phục `0.60/0.40`; `POST /api/dss/duyet-toan-bo` kiểm tra an toàn với `idKyDanhGia = -999` để không sửa dữ liệu phiếu mẫu) |
| FastAPI mặc định `POST /chat` không truyền `is_executive` (`:8000`) | **PASS** (`SECURITY_RESTRICTED`) |
| Web Dashboard 4 vai trò qua Playwright + Chrome headless (`http://localhost:8089/?role=...`) | **4/4 PASS** (`0` `pageerror`, `0` lỗi API `4xx/5xx`, `ADMIN`: 2 tab, `GIAM_DOC`: 9 tab, `TRUONG_PHONG`: 5 tab, `NHAN_VIEN`: 3 tab, không chứa `08:30`) |
| Phân tích tĩnh Mobile Flutter (`flutter analyze`) trên các file Phase 3 | **0 lỗi, 0 cảnh báo** (`No issues found!`) |
| Quét chuỗi `08:30` trong `kpi-dss/src`, `ai-service`, `mobile_flutter/lib`, `wokwi` | **0** trong mã nguồn chạy (chỉ còn 1 `assertFalse` kiểm chứng trong `AiServiceChatTest.java`) |

---

## 8. Prompt gợi ý khi gửi file này cho AI kiểm thử lại logic

```text
Hãy đóng vai Senior QA Engineer kiêm Security Architect. Đọc đặc tả phân quyền và chức năng HRM KPI DSS đính kèm (phiên bản đã tái cấu trúc RBAC HS256 ngày 09/12/2026), sau đó:
1. Kiểm tra lại tính nhất quán nghiệp vụ & nguyên tắc tối thiểu đặc quyền (Least Privilege) giữa 4 vai trò ADMIN, GIAM_DOC, TRUONG_PHONG, NHAN_VIEN trên cả 3 tầng API / Web / Mobile.
2. Phát hiện các rủi ro bảo mật hoặc edge case còn lại (nếu có) như IDOR, leo thang đặc quyền, tự duyệt chéo, hoặc bất đồng bộ trạng thái offline/online.
3. Gợi ý các test case hồi quy ưu tiên cao dạng bảng: Mã TC | Vai trò | Kênh (App/Web/API) | Thao tác | Kết quả mong đợi.
```
