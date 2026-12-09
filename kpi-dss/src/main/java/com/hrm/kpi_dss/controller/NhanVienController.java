package com.hrm.kpi_dss.controller;

import com.hrm.kpi_dss.entity.NhanVien;
import com.hrm.kpi_dss.security.AuthUser;
import com.hrm.kpi_dss.security.RbacResponses;
import com.hrm.kpi_dss.service.NhanVienService;
import com.hrm.kpi_dss.service.PdfNhanVienService;
import com.hrm.kpi_dss.service.PdfStorageService;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.multipart.MultipartFile;

import java.util.List;
import java.util.Map;
import java.util.Optional;

@RestController
@RequestMapping("/api/nhan-vien")
@CrossOrigin(origins = "*")
public class NhanVienController {

    private final NhanVienService nhanVienService;
    private final PdfNhanVienService pdfNhanVienService;
    private final PdfStorageService pdfStorageService;

    public NhanVienController(NhanVienService nhanVienService, PdfNhanVienService pdfNhanVienService) {
        this(nhanVienService, pdfNhanVienService, new PdfStorageService("E:/file_nhap", "E:/file_xuat"));
    }

    @Autowired
    public NhanVienController(NhanVienService nhanVienService,
                              PdfNhanVienService pdfNhanVienService,
                              PdfStorageService pdfStorageService) {
        this.nhanVienService = nhanVienService;
        this.pdfNhanVienService = pdfNhanVienService;
        this.pdfStorageService = pdfStorageService;
    }

    // Lấy danh mục tổ chức (phòng ban, chức vụ, vai trò, danh sách người quản lý)
    @GetMapping("/danh-muc")
    public ResponseEntity<?> getDanhMucToChuc(HttpServletRequest request) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        return ResponseEntity.ok(nhanVienService.layDanhMucToChuc());
    }

    // Lấy danh sách nhân viên theo phạm vi vai trò: ADMIN/GIAM_DOC (toàn công ty), TRUONG_PHONG (phòng mình), NHAN_VIEN (403)
    @GetMapping("/danh-sach")
    public ResponseEntity<?> getAllNhanVien(HttpServletRequest request) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();

        if (auth.isAdmin() || auth.isGiamDoc()) {
            return ResponseEntity.ok(nhanVienService.layDanhSachHoSoPhongPhu(nhanVienService.layDanhSachNhanVien()));
        }
        if (auth.isTruongPhong()) {
            List<NhanVien> deptOnly = nhanVienService.layDanhSachNhanVien().stream()
                    .filter(nv -> auth.isSameDepartment(nv.getIdPhongBan()) || auth.isSameUser(nv.getIdNhanVien()))
                    .toList();
            return ResponseEntity.ok(nhanVienService.layDanhSachHoSoPhongPhu(deptOnly));
        }
        return RbacResponses.forbidden("Nhân viên không có quyền xem danh sách nhân sự toàn công ty.");
    }

    // Lấy hồ sơ cá nhân của chính tài khoản đang đăng nhập
    @GetMapping("/me")
    public ResponseEntity<?> getMyProfile(HttpServletRequest request) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        return nhanVienService.layThongTinNhanVien(auth.userId())
                .<ResponseEntity<?>>map(nv -> ResponseEntity.ok(nhanVienService.layHoSoPhongPhu(nv)))
                .orElseGet(() -> ResponseEntity.ok(Map.of(
                        "idNhanVien", auth.userId(),
                        "tenDangNhap", auth.username(),
                        "roleCode", auth.role(),
                        "synthetic", true
                )));
    }

    // Tự cập nhật thông tin liên hệ cá nhân (email, SĐT, hôn nhân, khoảng cách đi làm; khóa các trường tổ chức)
    @PutMapping("/me")
    public ResponseEntity<?> updateMyContact(HttpServletRequest request,
                                             @RequestBody(required = false) Map<String, Object> body) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (body == null || body.isEmpty()) {
            return ResponseEntity.badRequest().body(Map.of("success", false, "message", "Không có dữ liệu cần cập nhật."));
        }
        try {
            return ResponseEntity.ok(nhanVienService.capNhatThongTinLienHeCaNhan(auth.userId(), body));
        } catch (IllegalArgumentException e) {
            return ResponseEntity.badRequest().body(Map.of("success", false, "message", e.getMessage()));
        } catch (java.util.NoSuchElementException e) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND).body(Map.of("success", false, "message", e.getMessage()));
        }
    }

    // Thêm mới 1 hồ sơ nhân sự đơn lẻ (Chỉ ADMIN kiêm Nhân sự)
    @PostMapping
    public ResponseEntity<?> createNhanVien(HttpServletRequest request,
                                            @RequestBody(required = false) Map<String, Object> body) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isAdmin()) {
            return RbacResponses.forbidden("Chỉ Quản trị hệ thống kiêm Nhân sự (ADMIN) mới có quyền thêm hồ sơ nhân viên.");
        }
        if (body == null || body.isEmpty()) {
            return ResponseEntity.badRequest().body(Map.of("success", false, "message", "Thiếu thông tin hồ sơ nhân viên."));
        }
        try {
            return ResponseEntity.status(HttpStatus.CREATED).body(nhanVienService.taoHoSoNhanSu(body));
        } catch (IllegalArgumentException e) {
            return ResponseEntity.badRequest().body(Map.of("success", false, "message", e.getMessage()));
        }
    }

    // Sửa thông tin hồ sơ nhân sự đơn lẻ — KHÔNG sửa username/mật khẩu/vai trò (Chỉ ADMIN)
    @PutMapping("/{id}")
    public ResponseEntity<?> updateNhanVien(HttpServletRequest request,
                                            @PathVariable Integer id,
                                            @RequestBody(required = false) Map<String, Object> body) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isAdmin()) {
            return RbacResponses.forbidden("Chỉ Quản trị hệ thống kiêm Nhân sự (ADMIN) mới có quyền sửa hồ sơ nhân viên.");
        }
        if (body == null || body.isEmpty()) {
            return ResponseEntity.badRequest().body(Map.of("success", false, "message", "Thiếu dữ liệu cập nhật."));
        }
        try {
            return ResponseEntity.ok(nhanVienService.capNhatHoSoNhanSu(id, body));
        } catch (IllegalArgumentException e) {
            return ResponseEntity.badRequest().body(Map.of("success", false, "message", e.getMessage()));
        } catch (java.util.NoSuchElementException e) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND).body(Map.of("success", false, "message", e.getMessage()));
        }
    }

    // Chuyển trạng thái nghỉ việc / khôi phục làm việc (xóa mềm, giữ lịch sử KPI/DSS — Chỉ ADMIN)
    @PutMapping("/{id}/trang-thai")
    public ResponseEntity<?> updateTrangThaiNhanVien(HttpServletRequest request,
                                                     @PathVariable Integer id,
                                                     @RequestBody(required = false) Map<String, Object> body) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isAdmin()) {
            return RbacResponses.forbidden("Chỉ Quản trị hệ thống kiêm Nhân sự (ADMIN) mới có quyền đổi trạng thái nhân sự.");
        }
        boolean active = body != null && Boolean.TRUE.equals(body.get("trangThaiHoatDong"));
        try {
            return ResponseEntity.ok(nhanVienService.capNhatTrangThaiLamViec(id, active, auth.userId()));
        } catch (IllegalArgumentException e) {
            return ResponseEntity.badRequest().body(Map.of("success", false, "message", e.getMessage()));
        } catch (java.util.NoSuchElementException e) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND).body(Map.of("success", false, "message", e.getMessage()));
        }
    }

    // Xóa mềm nhân viên (chuyển sang nghỉ việc trangThaiHoatDong = false, KHÔNG xóa cứng — Chỉ ADMIN)
    @DeleteMapping("/{id}")
    public ResponseEntity<?> softDeleteNhanVien(HttpServletRequest request, @PathVariable Integer id) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isAdmin()) {
            return RbacResponses.forbidden("Chỉ Quản trị hệ thống kiêm Nhân sự (ADMIN) mới có quyền chuyển trạng thái nghỉ việc.");
        }
        try {
            return ResponseEntity.ok(nhanVienService.capNhatTrangThaiLamViec(id, false, auth.userId()));
        } catch (IllegalArgumentException e) {
            return ResponseEntity.badRequest().body(Map.of("success", false, "message", e.getMessage()));
        } catch (java.util.NoSuchElementException e) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND).body(Map.of("success", false, "message", e.getMessage()));
        }
    }

    // Lấy thông tin 1 nhân viên (chống IDOR)
    @GetMapping("/{id}")
    public ResponseEntity<?> getNhanVienById(HttpServletRequest request, @PathVariable Integer id) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();

        if (auth.isNhanVien() && !auth.isSameUser(id)) {
            return RbacResponses.forbidden("Bạn chỉ được phép xem hồ sơ cá nhân của chính mình.");
        }

        Optional<NhanVien> nvOpt = nhanVienService.layThongTinNhanVien(id);
        if (auth.isTruongPhong() && !auth.isSameUser(id)) {
            if (nvOpt.isEmpty() || !auth.isSameDepartment(nvOpt.get().getIdPhongBan())) {
                return RbacResponses.forbidden("Trưởng phòng chỉ được xem hồ sơ nhân viên thuộc phòng ban của mình.");
            }
        }

        return nvOpt.<ResponseEntity<?>>map(nv -> ResponseEntity.ok(nhanVienService.layHoSoPhongPhu(nv)))
                .orElseGet(() -> ResponseEntity.notFound().build());
    }

    // Tải file PDF mẫu chứa hồ sơ nhân viên chuẩn (Chỉ ADMIN)
    @GetMapping("/import-pdf/sample")
    public ResponseEntity<?> downloadSamplePdf(HttpServletRequest request) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isAdmin()) {
            return RbacResponses.forbidden("Chỉ Quản Trị Viên (ADMIN) mới có quyền tải biểu mẫu nhập PDF!");
        }
        try {
            byte[] pdfBytes = pdfNhanVienService.generateSampleEmployeePdf();
            return ResponseEntity.ok()
                    .header(HttpHeaders.CONTENT_DISPOSITION, "attachment; filename=\"Mau_Ho_So_Nhan_Vien_HRM.pdf\"")
                    .contentType(MediaType.APPLICATION_PDF)
                    .body(pdfBytes);
        } catch (Exception e) {
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR).build();
        }
    }

    // Liệt kê danh sách file PDF có sẵn trong thư mục E:/file_nhap (Chỉ ADMIN)
    @GetMapping("/import-pdf/local-files")
    public ResponseEntity<Map<String, Object>> listLocalImportPdfs(HttpServletRequest request) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isAdmin()) {
            return RbacResponses.forbidden("Chỉ Quản Trị Viên (ADMIN) mới có quyền truy cập thư mục nhập PDF!");
        }
        try {
            var dir = pdfStorageService.getImportDir();
            return ResponseEntity.ok(Map.of(
                    "success", true,
                    "importDir", dir.toString(),
                    "files", pdfStorageService.listPdfFiles(dir)
            ));
        } catch (Exception e) {
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR).body(Map.of(
                    "success", false,
                    "message", "Không thể đọc thư mục nhập PDF: " + e.getMessage()
            ));
        }
    }

    // Đọc & Preview trực tiếp file PDF từ thư mục E:/file_nhap (Chỉ ADMIN)
    @PostMapping("/import-pdf/preview-local")
    public ResponseEntity<Map<String, Object>> previewLocalImportPdf(
            HttpServletRequest request,
            @RequestBody(required = false) Map<String, Object> body) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isAdmin()) {
            return RbacResponses.forbidden("Chỉ Quản Trị Viên (ADMIN) mới có quyền nhập hồ sơ nhân viên từ PDF!");
        }
        String fileName = body != null && body.get("fileName") != null ? String.valueOf(body.get("fileName")).trim() : "";
        if (fileName.isBlank()) {
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", "Vui lòng chọn tên file PDF trong thư mục nhập!"
            ));
        }
        try {
            byte[] bytes = pdfStorageService.readImportPdf(fileName);
            Map<String, Object> res = pdfNhanVienService.previewPdfEmployees(bytes, fileName);
            res.put("sourceDir", pdfStorageService.getImportDir().toString());
            return ResponseEntity.ok(res);
        } catch (Exception e) {
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", "Không thể đọc file từ E:/file_nhap: " + e.getMessage()
            ));
        }
    }

    // Tạo sẵn file PDF mẫu vào E:/file_nhap nhưng KHÔNG nhập trước vào SQL Server (Chỉ ADMIN)
    @PostMapping("/import-pdf/create-sample-in-folder")
    public ResponseEntity<Map<String, Object>> createSampleInImportFolder(
            HttpServletRequest request,
            @RequestBody(required = false) Map<String, Object> body) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isAdmin()) {
            return RbacResponses.forbidden("Chỉ Quản Trị Viên (ADMIN) mới có quyền tạo file mẫu!");
        }
        try {
            String targetName = (body != null && body.get("fileName") != null && !String.valueOf(body.get("fileName")).isBlank())
                    ? String.valueOf(body.get("fileName")).trim()
                    : "Mau_Ho_So_Nhan_Vien_HRM.pdf";
            byte[] pdfBytes = pdfNhanVienService.generateSampleEmployeePdf();
            Map<String, Object> saved = pdfStorageService.saveToImportDir(pdfBytes, targetName);
            saved.put("message", "Đã tạo file PDF mẫu sẵn sàng để nhập tại " + saved.get("savedPath"));
            return ResponseEntity.ok(saved);
        } catch (Exception e) {
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR).body(Map.of(
                    "success", false,
                    "message", "Lỗi tạo file mẫu vào E:/file_nhap: " + e.getMessage()
            ));
        }
    }

    // Phân tích PDF hồ sơ nhân viên (Chỉ ADMIN) -> trả về dữ liệu Preview
    @PostMapping(value = "/import-pdf/preview", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public ResponseEntity<Map<String, Object>> previewImportPdf(
            HttpServletRequest request,
            @RequestParam("file") MultipartFile file) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isAdmin()) {
            return RbacResponses.forbidden("Chỉ Quản Trị Viên (ADMIN) mới có quyền nhập hồ sơ nhân viên từ PDF!");
        }
        if (file == null || file.isEmpty()) {
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", "Vui lòng chọn file PDF hợp lệ!"
            ));
        }
        try {
            return ResponseEntity.ok(pdfNhanVienService.previewPdfEmployees(file.getBytes(), file.getOriginalFilename()));
        } catch (Exception e) {
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", "Không thể đọc file PDF: " + e.getMessage()
            ));
        }
    }

    // Lưu chính thức các hồ sơ đã kiểm duyệt vào SQL Server (Chỉ ADMIN)
    @PostMapping("/import-pdf/confirm")
    public ResponseEntity<Map<String, Object>> confirmImportPdf(
            HttpServletRequest request,
            @RequestBody(required = false) List<Map<String, Object>> employees) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isAdmin()) {
            return RbacResponses.forbidden("Chỉ Quản Trị Viên (ADMIN) mới có quyền lưu hồ sơ nhập từ PDF!");
        }
        if (employees == null || employees.isEmpty()) {
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", "Danh sách hồ sơ cần lưu đang trống!"
            ));
        }
        return ResponseEntity.ok(pdfNhanVienService.saveImportedEmployees(employees));
    }
}
