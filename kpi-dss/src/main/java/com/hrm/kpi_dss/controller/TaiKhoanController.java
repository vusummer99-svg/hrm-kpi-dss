package com.hrm.kpi_dss.controller;

import com.hrm.kpi_dss.security.AuthUser;
import com.hrm.kpi_dss.security.RbacResponses;
import com.hrm.kpi_dss.service.NhanVienService;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.Map;
import java.util.NoSuchElementException;

/**
 * API Quản lý Tài khoản đăng nhập (tách riêng khỏi Quản lý Hồ sơ Nhân sự).
 * Độc quyền cho ADMIN (Quản trị hệ thống kiêm Nhân sự).
 */
@RestController
@RequestMapping("/api/tai-khoan")
@CrossOrigin(origins = "*")
public class TaiKhoanController {

    private final NhanVienService nhanVienService;

    public TaiKhoanController(NhanVienService nhanVienService) {
        this.nhanVienService = nhanVienService;
    }

    @GetMapping
    public ResponseEntity<?> listAccounts(HttpServletRequest request) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isAdmin()) {
            return RbacResponses.forbidden("Chỉ Quản trị hệ thống (ADMIN) mới có quyền xem danh sách tài khoản.");
        }
        return ResponseEntity.ok(nhanVienService.layDanhSachTaiKhoan());
    }

    /**
     * Cấp / gắn tài khoản đăng nhập mới cho một nhân viên đã có trong hồ sơ nhân sự.
     */
    @PostMapping
    public ResponseEntity<?> assignAccount(HttpServletRequest request,
                                           @RequestBody(required = false) Map<String, Object> body) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isAdmin()) {
            return RbacResponses.forbidden("Chỉ Quản trị hệ thống (ADMIN) mới có quyền cấp tài khoản.");
        }
        if (body == null || body.isEmpty()) {
            return ResponseEntity.badRequest().body(Map.of("success", false, "message", "Thiếu thông tin cấp tài khoản."));
        }
        try {
            return ResponseEntity.status(HttpStatus.CREATED).body(nhanVienService.capTaiKhoanChoNhanVien(body));
        } catch (IllegalArgumentException e) {
            return ResponseEntity.badRequest().body(Map.of("success", false, "message", e.getMessage()));
        } catch (IllegalStateException e) {
            return ResponseEntity.status(HttpStatus.CONFLICT).body(Map.of("success", false, "message", e.getMessage()));
        } catch (NoSuchElementException e) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND).body(Map.of("success", false, "message", e.getMessage()));
        }
    }

    /**
     * Phân / đổi vai trò tài khoản (ADMIN, GIAM_DOC, TRUONG_PHONG, NHAN_VIEN).
     */
    @PutMapping("/{idNhanVien}/vai-tro")
    public ResponseEntity<?> changeRole(HttpServletRequest request,
                                        @PathVariable Integer idNhanVien,
                                        @RequestBody(required = false) Map<String, Object> body) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isAdmin()) {
            return RbacResponses.forbidden("Chỉ Quản trị hệ thống (ADMIN) mới có quyền đổi vai trò tài khoản.");
        }
        String role = body != null && body.get("role") != null ? String.valueOf(body.get("role")) : "";
        if (role.isBlank()) {
            return ResponseEntity.badRequest().body(Map.of("success", false, "message", "Vui lòng chọn vai trò mới."));
        }
        try {
            return ResponseEntity.ok(nhanVienService.doiVaiTroTaiKhoan(idNhanVien, role, auth.userId()));
        } catch (IllegalArgumentException e) {
            return ResponseEntity.badRequest().body(Map.of("success", false, "message", e.getMessage()));
        } catch (NoSuchElementException e) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND).body(Map.of("success", false, "message", e.getMessage()));
        }
    }

    /**
     * Khóa hoặc mở khóa tài khoản đăng nhập.
     */
    @PutMapping("/{idNhanVien}/trang-thai")
    public ResponseEntity<?> toggleStatus(HttpServletRequest request,
                                          @PathVariable Integer idNhanVien,
                                          @RequestBody(required = false) Map<String, Object> body) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isAdmin()) {
            return RbacResponses.forbidden("Chỉ Quản trị hệ thống (ADMIN) mới có quyền khóa/mở khóa tài khoản.");
        }
        boolean active = body != null && Boolean.TRUE.equals(body.get("trangThaiHoatDong"));
        try {
            return ResponseEntity.ok(nhanVienService.khoaHoacMoKhoaTaiKhoan(idNhanVien, active, auth.userId()));
        } catch (IllegalArgumentException e) {
            return ResponseEntity.badRequest().body(Map.of("success", false, "message", e.getMessage()));
        } catch (NoSuchElementException e) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND).body(Map.of("success", false, "message", e.getMessage()));
        }
    }

    /**
     * Đặt lại mật khẩu cho tài khoản (mặc định '123456' nếu không truyền newPassword).
     */
    @PostMapping("/{idNhanVien}/reset-mat-khau")
    public ResponseEntity<?> resetPassword(HttpServletRequest request,
                                           @PathVariable Integer idNhanVien,
                                           @RequestBody(required = false) Map<String, Object> body) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isAdmin()) {
            return RbacResponses.forbidden("Chỉ Quản trị hệ thống (ADMIN) mới có quyền đặt lại mật khẩu.");
        }
        String newPassword = body != null && body.get("newPassword") != null
                ? String.valueOf(body.get("newPassword"))
                : null;
        try {
            return ResponseEntity.ok(nhanVienService.resetMatKhauTaiKhoan(idNhanVien, newPassword));
        } catch (IllegalArgumentException e) {
            return ResponseEntity.badRequest().body(Map.of("success", false, "message", e.getMessage()));
        } catch (NoSuchElementException e) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND).body(Map.of("success", false, "message", e.getMessage()));
        }
    }
}
