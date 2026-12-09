package com.hrm.kpi_dss.controller;

import com.hrm.kpi_dss.entity.NhanVien;
import com.hrm.kpi_dss.entity.VaiTro;
import com.hrm.kpi_dss.repository.NhanVienRepository;
import com.hrm.kpi_dss.repository.VaiTroRepository;
import com.hrm.kpi_dss.security.AuthUser;
import com.hrm.kpi_dss.security.RbacResponses;
import com.hrm.kpi_dss.security.TokenService;
import com.hrm.kpi_dss.service.NhanVienService;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDate;
import java.util.*;

@RestController
@RequestMapping("/api/auth")
@CrossOrigin(origins = "*")
public class AuthController {

    private final NhanVienRepository nhanVienRepository;
    private final VaiTroRepository vaiTroRepository;
    private final TokenService tokenService;

    public AuthController(NhanVienRepository nhanVienRepository,
                          VaiTroRepository vaiTroRepository,
                          TokenService tokenService) {
        this.nhanVienRepository = nhanVienRepository;
        this.vaiTroRepository = vaiTroRepository;
        this.tokenService = tokenService;
    }

    public static class LoginRequest {
        public String username;
        public String password;
    }

    public static class RegisterRequest {
        public String username;
        public String password;
        public String hoTen;
        public String email;
        public String soDienThoai;
        public String role; // Chỉ có hiệu lực nếu người gọi có token ADMIN; mặc định ép cứng NHAN_VIEN
        public Integer idPhongBan;
    }

    @PostMapping("/login")
    public ResponseEntity<Map<String, Object>> login(@RequestBody(required = false) LoginRequest req) {
        if (req == null) {
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", "Thiếu thông tin đăng nhập!"
            ));
        }

        // Đăng nhập bắt buộc đầy đủ Username & Password (đã loại bỏ cửa hậu quickRole không mật khẩu)
        String u = req.username != null ? req.username.trim() : "";
        String p = req.password != null ? req.password.trim() : "";
        if (u.isEmpty() || p.isEmpty()) {
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", "Vui lòng nhập đầy đủ tên đăng nhập và mật khẩu!"
            ));
        }

        // Tài khoản hệ thống mặc định (hỗ trợ cả giamdoc lẫn bgd cho Ban Giám đốc)
        if ("admin".equalsIgnoreCase(u) && ("admin".equals(p) || "123456".equals(p))) {
            return ResponseEntity.ok(buildRoleUserResponse("ADMIN"));
        } else if (("giamdoc".equalsIgnoreCase(u) || "bgd".equalsIgnoreCase(u))
                && ("123456".equals(p) || "bgd".equals(p))) {
            return ResponseEntity.ok(buildRoleUserResponse("GIAM_DOC"));
        } else if ("truongphong".equalsIgnoreCase(u) && "123456".equals(p)) {
            return ResponseEntity.ok(buildRoleUserResponse("TRUONG_PHONG"));
        }

        // Kiểm tra trong SQL Server bảng dbo.nhan_vien
        Optional<NhanVien> nvOpt = nhanVienRepository.findByTenDangNhap(u);
        if (nvOpt.isPresent()) {
            NhanVien nv = nvOpt.get();
            if (NhanVienService.isPendingUsername(nv.getTenDangNhap())) {
                return ResponseEntity.status(HttpStatus.FORBIDDEN).body(Map.of(
                        "success", false,
                        "message", "Hồ sơ nhân sự này chưa được cấp tài khoản đăng nhập!"
                ));
            }
            if (Boolean.FALSE.equals(nv.getTrangThaiHoatDong())) {
                return ResponseEntity.status(HttpStatus.FORBIDDEN).body(Map.of(
                        "success", false,
                        "message", "Tài khoản đã bị khóa hoặc nhân viên đã nghỉ việc!"
                ));
            }
            if (nv.getMatKhau() != null && p.equals(nv.getMatKhau())) {
                RoleResolution resolved = resolveCanonicalRole(nv.getIdVaiTro());
                return ResponseEntity.ok(formatUserResponse(nv, resolved.roleCode, resolved.canonicalId));
            }
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", "Tên đăng nhập hoặc mật khẩu không chính xác!"
            ));
        }

        // Tài khoản demo nv01, nv02... nếu chưa có trong DB (vẫn bắt buộc mật khẩu 123456)
        if (u.matches("(?i)nv\\d+") && "123456".equals(p)) {
            int parsedId = 1;
            try {
                parsedId = Integer.parseInt(u.substring(2));
            } catch (NumberFormatException ignored) {
            }
            return ResponseEntity.ok(buildDemoEmployeeResponse(u, Math.max(1, parsedId)));
        }

        return ResponseEntity.badRequest().body(Map.of(
                "success", false,
                "message", "Tên đăng nhập hoặc mật khẩu không chính xác!"
        ));
    }

    @PostMapping("/register")
    public ResponseEntity<Map<String, Object>> register(HttpServletRequest request,
                                                        @RequestBody(required = false) RegisterRequest req) {
        Map<String, Object> res = new HashMap<>();
        if (req == null || req.username == null || req.username.trim().isEmpty()) {
            res.put("success", false);
            res.put("message", "Vui lòng nhập tên đăng nhập!");
            return ResponseEntity.badRequest().body(res);
        }

        // Bảo mật: chỉ ADMIN đã xác thực mới được chọn role khi tạo tài khoản; mọi caller khác ép cứng NHAN_VIEN.
        AuthUser caller = AuthUser.fromRequest(request);
        String requestedRole = (req.role != null && !req.role.isBlank())
                ? req.role.trim().toUpperCase(Locale.ROOT)
                : "NHAN_VIEN";
        String targetRoleCode;
        if (caller != null && caller.isAdmin()
                && Set.of("ADMIN", "GIAM_DOC", "TRUONG_PHONG", "NHAN_VIEN").contains(requestedRole)) {
            targetRoleCode = requestedRole;
        } else {
            targetRoleCode = "NHAN_VIEN";
        }

        try {
            if (nhanVienRepository.findByTenDangNhap(req.username.trim()).isPresent()) {
                return ResponseEntity.badRequest().body(Map.of(
                        "success", false,
                        "message", "Tên đăng nhập đã tồn tại!"
                ));
            }

            NhanVien nv = new NhanVien();
            nv.setTenDangNhap(req.username.trim());
            nv.setMatKhau(req.password != null && !req.password.isBlank() ? req.password : "123456");
            nv.setHoTen(req.hoTen != null && !req.hoTen.isBlank() ? req.hoTen : req.username.trim());
            nv.setEmail(req.email != null && !req.email.isBlank() ? req.email : (req.username.trim() + "@company.com"));
            nv.setSoDienThoai(req.soDienThoai != null && !req.soDienThoai.isBlank() ? req.soDienThoai : "0901234567");
            nv.setGioiTinh("Nam");
            nv.setTuoi(28);
            nv.setTinhTrangHonNhan("Độc thân");
            nv.setTrinhDoHocVan(3);
            nv.setKhoangCachDiLam(8);
            nv.setIdPhongBan(req.idPhongBan != null ? req.idPhongBan : 1);
            nv.setIdChucVu(2);
            nv.setIdVaiTro(resolveDbVaiTroIdForRoleCode(targetRoleCode));
            nv.setNgayVaoLam(LocalDate.now());

            nhanVienRepository.save(nv);

            RoleResolution resolved = resolveCanonicalRole(nv.getIdVaiTro());
            Map<String, Object> formatted = formatUserResponse(nv, resolved.roleCode, resolved.canonicalId);
            res.put("success", true);
            res.put("message", "Đăng ký tài khoản thành công với vai trò " + resolved.roleCode + "!");
            res.put("role", resolved.roleCode);
            res.put("token", formatted.get("token"));
            res.put("user", formatted.get("user"));
            return ResponseEntity.ok(res);
        } catch (Exception e) {
            return ResponseEntity.internalServerError().body(Map.of(
                    "success", false,
                    "message", "Không thể đăng ký tài khoản: " + e.getMessage()
            ));
        }
    }

    @PostMapping("/logout")
    public ResponseEntity<Map<String, Object>> logout(
            @RequestHeader(value = "Authorization", required = false) String authHeader) {
        String token = TokenService.extractBearerToken(authHeader);
        if (token != null) {
            tokenService.revokeToken(token);
        }
        return ResponseEntity.ok(Map.of(
                "success", true,
                "message", "Đã đăng xuất và thu hồi phiên đăng nhập."
        ));
    }

    /**
     * Mọi người dùng đã đăng nhập (có bản ghi trong dbo.nhan_vien) được tự đổi mật khẩu của chính mình.
     */
    @PostMapping("/change-password")
    public ResponseEntity<Map<String, Object>> changePassword(
            HttpServletRequest request,
            @RequestBody(required = false) Map<String, Object> body) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (auth.userId() == 999 || auth.userId() == 888) {
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", "Tài khoản demo hệ thống (admin/giamdoc) không lưu mật khẩu trong SQL Server."
            ));
        }
        String currentPassword = body != null && body.get("currentPassword") != null
                ? String.valueOf(body.get("currentPassword")).trim()
                : "";
        String newPassword = body != null && body.get("newPassword") != null
                ? String.valueOf(body.get("newPassword")).trim()
                : "";
        if (currentPassword.isEmpty() || newPassword.isEmpty()) {
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", "Vui lòng nhập đầy đủ mật khẩu hiện tại và mật khẩu mới."
            ));
        }
        if (newPassword.length() < 6) {
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", "Mật khẩu mới phải có ít nhất 6 ký tự."
            ));
        }
        Optional<NhanVien> nvOpt = nhanVienRepository.findById(auth.userId());
        if (nvOpt.isEmpty()) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND).body(Map.of(
                    "success", false,
                    "message", "Không tìm thấy tài khoản trong cơ sở dữ liệu."
            ));
        }
        NhanVien nv = nvOpt.get();
        if (nv.getMatKhau() == null || !currentPassword.equals(nv.getMatKhau())) {
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", "Mật khẩu hiện tại không chính xác!"
            ));
        }
        if (newPassword.equals(nv.getMatKhau())) {
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", "Mật khẩu mới phải khác mật khẩu hiện tại."
            ));
        }
        nv.setMatKhau(newPassword);
        nhanVienRepository.save(nv);
        return ResponseEntity.ok(Map.of(
                "success", true,
                "message", "Đổi mật khẩu thành công! Áp dụng ngay trên cả Web và App."
        ));
    }

    @GetMapping("/current")
    public ResponseEntity<Map<String, Object>> getCurrentRoles(HttpServletRequest request) {
        AuthUser auth = AuthUser.fromRequest(request);
        Map<String, Object> res = new LinkedHashMap<>();
        res.put("roles", List.of("ADMIN", "GIAM_DOC", "TRUONG_PHONG", "NHAN_VIEN"));
        res.put("system", "HRM KPI DSS Multi-Role Authentication (HS256 RBAC)");
        res.put("authenticated", auth != null && !auth.isHardware());
        if (auth != null && !auth.isHardware()) {
            Map<String, Object> sessionMap = new LinkedHashMap<>();
            sessionMap.put("idNhanVien", auth.userId());
            sessionMap.put("username", auth.username());
            sessionMap.put("role", auth.role());
            sessionMap.put("idPhongBan", auth.idPhongBan());
            res.put("currentUser", sessionMap);
        }
        return ResponseEntity.ok(res);
    }

    private Integer resolveDepartmentOrDefault(Integer userId, Integer fallbackDept) {
        if (userId == null) return fallbackDept;
        return nhanVienRepository.findById(userId)
                .map(NhanVien::getIdPhongBan)
                .orElse(fallbackDept);
    }

    private Map<String, Object> buildRoleUserResponse(String role) {
        String upper = role.toUpperCase(Locale.ROOT);
        int userId;
        int canonicalId;
        String username;
        String hoTen;
        String chucVu;
        String phongBan;
        Integer idPhongBan;
        String email;
        String avatar;

        if ("ADMIN".equals(upper)) {
            userId = 999;
            canonicalId = 1;
            username = "admin";
            hoTen = "Quản Trị Viên Hệ Thống";
            chucVu = "System Administrator";
            phongBan = "Quản trị hệ thống";
            idPhongBan = null;
            email = "admin@company.com";
            avatar = "AD";
        } else if ("GIAM_DOC".equals(upper)) {
            userId = 888;
            canonicalId = 2;
            username = "giamdoc";
            hoTen = "TS. Nguyễn Thế Anh";
            chucVu = "Tổng Giám Đốc (CEO)";
            phongBan = "Ban Giám Đốc";
            idPhongBan = null;
            email = "ceo@company.com";
            avatar = "GD";
        } else if ("TRUONG_PHONG".equals(upper)) {
            userId = 18;
            canonicalId = 3;
            Optional<NhanVien> tpOpt = nhanVienRepository.findById(18);
            username = tpOpt.map(NhanVien::getTenDangNhap).orElse("truongphong");
            hoTen = tpOpt.map(NhanVien::getHoTen).orElse("Trần Quốc Toản");
            chucVu = "Trưởng Phòng Kỹ Thuật";
            idPhongBan = tpOpt.map(NhanVien::getIdPhongBan).orElse(1);
            phongBan = "Phòng ban " + idPhongBan;
            email = tpOpt.map(NhanVien::getEmail).orElse("toan.tq@company.com");
            avatar = "TP";
        } else {
            upper = "NHAN_VIEN";
            Optional<NhanVien> nvOpt = nhanVienRepository.findByTenDangNhap("nv01")
                    .or(() -> nhanVienRepository.findById(1));
            userId = nvOpt.map(NhanVien::getIdNhanVien).orElse(1);
            canonicalId = 4;
            username = nvOpt.map(NhanVien::getTenDangNhap).orElse("nv01");
            hoTen = nvOpt.map(NhanVien::getHoTen).orElse("Hoàng Văn Thắng");
            chucVu = "Lập trình viên Senior";
            idPhongBan = nvOpt.map(NhanVien::getIdPhongBan).orElse(1);
            phongBan = "Phòng ban " + idPhongBan;
            email = nvOpt.map(NhanVien::getEmail).orElse("nv01@company.com");
            avatar = "NV";
        }

        String token = tokenService.issueToken(userId, username, upper, idPhongBan);

        Map<String, Object> u = new LinkedHashMap<>();
        u.put("idNhanVien", userId);
        u.put("idVaiTro", canonicalId);
        u.put("idPhongBan", idPhongBan);
        u.put("role", upper);
        u.put("username", username);
        u.put("hoTen", hoTen);
        u.put("chucVu", chucVu);
        u.put("phongBan", phongBan);
        u.put("email", email);
        u.put("avatar", avatar);
        u.put("permissions", permissionsForRole(upper));

        Map<String, Object> data = new LinkedHashMap<>();
        data.put("success", true);
        data.put("token", token);
        data.put("role", upper);
        data.put("user", u);
        return data;
    }

    private Map<String, Object> buildDemoEmployeeResponse(String username, int idNhanVien) {
        String cleanUser = username.toLowerCase(Locale.ROOT);
        int deptId = 1;
        String token = tokenService.issueToken(idNhanVien, cleanUser, "NHAN_VIEN", deptId);

        Map<String, Object> u = new LinkedHashMap<>();
        u.put("idNhanVien", idNhanVien);
        u.put("idVaiTro", 4);
        u.put("idPhongBan", deptId);
        u.put("role", "NHAN_VIEN");
        u.put("username", cleanUser);
        u.put("hoTen", "Nhân viên " + cleanUser.toUpperCase(Locale.ROOT));
        u.put("chucVu", "Chuyên viên");
        u.put("phongBan", "Phòng Công Nghệ Thông Tin");
        u.put("email", cleanUser + "@company.com");
        u.put("avatar", "NV");
        u.put("permissions", permissionsForRole("NHAN_VIEN"));

        Map<String, Object> data = new LinkedHashMap<>();
        data.put("success", true);
        data.put("token", token);
        data.put("role", "NHAN_VIEN");
        data.put("user", u);
        return data;
    }

    private Map<String, Object> formatUserResponse(NhanVien nv, String role, int canonicalIdVaiTro) {
        String upper = role.toUpperCase(Locale.ROOT);
        Integer deptId = "GIAM_DOC".equals(upper) ? null : (nv.getIdPhongBan() != null ? nv.getIdPhongBan() : 1);
        String token = tokenService.issueToken(nv.getIdNhanVien(), nv.getTenDangNhap(), upper, deptId);

        Map<String, Object> u = new LinkedHashMap<>();
        u.put("idNhanVien", nv.getIdNhanVien());
        u.put("idVaiTro", canonicalIdVaiTro);
        u.put("idPhongBan", deptId);
        u.put("role", upper);
        u.put("username", nv.getTenDangNhap());
        u.put("hoTen", nv.getHoTen());
        u.put("chucVu", "TRUONG_PHONG".equals(upper) ? "Trưởng phòng" : "Chuyên viên");
        u.put("phongBan", deptId != null ? "Phòng ban " + deptId : "Ban Giám Đốc");
        u.put("email", nv.getEmail());
        u.put("avatar", nv.getHoTen() != null && nv.getHoTen().length() >= 2
                ? nv.getHoTen().substring(0, 2).toUpperCase(Locale.ROOT)
                : "NV");
        u.put("permissions", permissionsForRole(upper));

        Map<String, Object> data = new LinkedHashMap<>();
        data.put("success", true);
        data.put("token", token);
        data.put("role", upper);
        data.put("user", u);
        return data;
    }

    private static List<String> permissionsForRole(String role) {
        return switch (role) {
            case "ADMIN" -> List.of("MANAGE_ACCOUNTS", "MANAGE_EMPLOYEES_HR", "IMPORT_EMPLOYEES_PDF",
                    "VIEW_ALL_EMPLOYEES", "EXPORT_EMPLOYEES_PDF",
                    "MANAGE_SYSTEM_CONFIG", "MONITOR_IOT_SYSTEM", "SELF_ATTENDANCE");
            case "GIAM_DOC" -> List.of("EXECUTIVE_DASHBOARD", "VIEW_ALL_EMPLOYEES", "VIEW_9BOX_MATRIX",
                    "VIEW_ALL_AI_MODELS", "VIEW_BIAS_ANOMALIES", "EXECUTIVE_AI_CHAT",
                    "MANAGE_KPI_CYCLES", "APPROVE_KPI", "APPROVE_ALL_DSS", "CONFIGURE_DSS_WEIGHTS",
                    "VIEW_ALL_ATTENDANCE", "SELF_ATTENDANCE");
            case "TRUONG_PHONG" -> List.of("DEPARTMENT_EMPLOYEES", "DEPARTMENT_ATTENDANCE",
                    "DEPARTMENT_TURNOVER_RISK", "DEPARTMENT_TRAINING", "APPROVE_SUBORDINATE_KPI",
                    "SELF_EVALUATE", "VIEW_SELF_DSS", "SELF_ATTENDANCE");
            default -> List.of("SELF_VIEW", "SELF_EVALUATE", "VIEW_SELF_DSS",
                    "SELF_TRAINING", "SELF_ATTENDANCE");
        };
    }

    private static class RoleResolution {
        final String roleCode;
        final int canonicalId;

        RoleResolution(String roleCode, int canonicalId) {
            this.roleCode = roleCode;
            this.canonicalId = canonicalId;
        }
    }

    /**
     * Đồng bộ hóa quy ước vai trò giữa DB (dbo.vai_tro: 1=ADMIN, 2=MANAGER, 3=EMPLOYEE)
     * và ứng dụng Web/Flutter (1=ADMIN, 2=GIAM_DOC, 3=TRUONG_PHONG, 4=NHAN_VIEN).
     */
    private RoleResolution resolveCanonicalRole(Integer dbVaiTroId) {
        if (dbVaiTroId == null) return new RoleResolution("NHAN_VIEN", 4);
        Optional<VaiTro> vtOpt = vaiTroRepository.findById(dbVaiTroId);
        if (vtOpt.isPresent() && vtOpt.get().getTenVaiTro() != null) {
            String name = vtOpt.get().getTenVaiTro().trim().toUpperCase(Locale.ROOT);
            if (name.contains("ADMIN")) return new RoleResolution("ADMIN", 1);
            if (name.contains("GIAM_DOC") || name.contains("GIAM DOC") || name.contains("BOD")) {
                return new RoleResolution("GIAM_DOC", 2);
            }
            if (name.contains("MANAGER") || name.contains("TRUONG")) {
                return new RoleResolution("TRUONG_PHONG", 3);
            }
            if (name.contains("EMPLOYEE") || name.contains("NHAN")) {
                return new RoleResolution("NHAN_VIEN", 4);
            }
        }
        if (dbVaiTroId == 1) return new RoleResolution("ADMIN", 1);
        if (dbVaiTroId == 2) return new RoleResolution("TRUONG_PHONG", 3);
        return new RoleResolution("NHAN_VIEN", 4);
    }

    private Integer resolveDbVaiTroIdForRoleCode(String roleCode) {
        List<VaiTro> all = vaiTroRepository.findAll();
        for (VaiTro v : all) {
            if (v.getTenVaiTro() == null) continue;
            String n = v.getTenVaiTro().trim().toUpperCase(Locale.ROOT);
            if ("ADMIN".equals(roleCode) && n.contains("ADMIN")) return v.getIdVaiTro();
            if ("GIAM_DOC".equals(roleCode) && (n.contains("GIAM_DOC") || n.contains("GIAM DOC") || n.contains("BOD"))) {
                return v.getIdVaiTro();
            }
            if ("TRUONG_PHONG".equals(roleCode) && (n.contains("MANAGER") || n.contains("TRUONG"))) return v.getIdVaiTro();
            if ("NHAN_VIEN".equals(roleCode) && (n.contains("EMPLOYEE") || n.contains("NHAN"))) return v.getIdVaiTro();
        }
        return all.isEmpty() ? 3 : all.get(all.size() - 1).getIdVaiTro();
    }
}
