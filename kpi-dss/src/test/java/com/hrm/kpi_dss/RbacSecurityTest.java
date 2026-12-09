package com.hrm.kpi_dss;

import com.hrm.kpi_dss.controller.*;
import com.hrm.kpi_dss.entity.*;
import com.hrm.kpi_dss.repository.*;
import com.hrm.kpi_dss.security.AuthUser;
import com.hrm.kpi_dss.security.RbacAuthFilter;
import com.hrm.kpi_dss.security.TokenService;
import com.hrm.kpi_dss.service.*;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.Mockito;
import org.springframework.http.HttpStatus;
import org.springframework.mock.web.MockFilterChain;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;

import java.math.BigDecimal;
import java.util.*;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.when;

class RbacSecurityTest {

    private TokenService tokenService;
    private RbacAuthFilter authFilter;

    private static MockHttpServletRequest reqAs(int userId, String username, String role, Integer deptId) {
        MockHttpServletRequest req = new MockHttpServletRequest();
        req.setAttribute(AuthUser.REQUEST_ATTR, new AuthUser(userId, username, role, deptId, false));
        return req;
    }

    private static NhanVien emp(int id, String user, String name, int deptId) {
        NhanVien nv = new NhanVien();
        nv.setIdNhanVien(id);
        nv.setTenDangNhap(user);
        nv.setHoTen(name);
        nv.setIdPhongBan(deptId);
        nv.setEmail(user + "@company.com");
        return nv;
    }

    @BeforeEach
    void setUp() {
        tokenService = new TokenService("TEST_SECRET_KEY_2026_1234567890", 24);
        authFilter = new RbacAuthFilter(tokenService, "HRM_IOT_SECRET_2026");
    }

    @Test
    void tokenSignVerifyTamperAndRevoke() {
        String tok = tokenService.issueToken(888, "giamdoc", "GIAM_DOC", null);
        AuthUser verified = tokenService.verifyToken(tok).orElseThrow();
        assertEquals(888, verified.userId());
        assertEquals("GIAM_DOC", verified.role());
        assertNull(verified.idPhongBan());

        // Giả mạo chữ ký -> từ chối xác thực và từ chối revokeToken (chống tràn RAM)
        assertTrue(tokenService.verifyToken(tok + "x").isEmpty());
        assertFalse(tokenService.revokeToken(tok + "x"));

        // Thu hồi khi logout -> trả true & từ chối
        assertTrue(tokenService.revokeToken(tok));
        assertTrue(tokenService.verifyToken(tok).isEmpty());

        // Vô hiệu hóa toàn bộ token cũ theo userId (khóa tài khoản / đổi vai trò)
        String oldTok = tokenService.issueToken(4, "nv01", "NHAN_VIEN", 1);
        assertTrue(tokenService.verifyToken(oldTok).isPresent());
        tokenService.invalidateUserTokens(4);
        assertTrue(tokenService.verifyToken(oldTok).isEmpty());
        String freshTok = tokenService.issueToken(4, "nv01", "TRUONG_PHONG", 1);
        assertEquals("TRUONG_PHONG", tokenService.verifyToken(freshTok).orElseThrow().role());
    }

    @Test
    void filterBlocksMissingOrForgedRoleHeaderAndAllowsBearerOrIotKey() throws Exception {
        // Không có token nhưng giả mạo X-User-Role: ADMIN -> 401
        MockHttpServletRequest forged = new MockHttpServletRequest("GET", "/api/nhan-vien/danh-sach");
        forged.addHeader("X-User-Role", "ADMIN");
        MockHttpServletResponse forgedRes = new MockHttpServletResponse();
        authFilter.doFilter(forged, forgedRes, new MockFilterChain());
        assertEquals(401, forgedRes.getStatus());

        // Có Bearer token hợp lệ -> gắn AuthUser
        String tok = tokenService.issueToken(18, "truongphong", "TRUONG_PHONG", 1);
        MockHttpServletRequest valid = new MockHttpServletRequest("GET", "/api/nhan-vien/danh-sach");
        valid.addHeader("Authorization", "Bearer " + tok);
        MockHttpServletResponse validRes = new MockHttpServletResponse();
        authFilter.doFilter(valid, validRes, new MockFilterChain());
        assertEquals(200, validRes.getStatus());
        AuthUser attached = AuthUser.fromRequest(valid);
        assertNotNull(attached);
        assertEquals("TRUONG_PHONG", attached.role());
        assertEquals(18, attached.userId());

        // ESP32 Wokwi dùng X-API-Key hợp lệ cho POST /api/iot/attendance
        MockHttpServletRequest hw = new MockHttpServletRequest("POST", "/api/iot/attendance");
        hw.addHeader("X-API-Key", "HRM_IOT_SECRET_2026");
        MockHttpServletResponse hwRes = new MockHttpServletResponse();
        authFilter.doFilter(hw, hwRes, new MockFilterChain());
        assertEquals(200, hwRes.getStatus());
        assertTrue(AuthUser.fromRequest(hw).isHardware());

        // Tài nguyên tĩnh index.html luôn cho qua
        MockHttpServletRequest staticReq = new MockHttpServletRequest("GET", "/index.html");
        MockHttpServletResponse staticRes = new MockHttpServletResponse();
        authFilter.doFilter(staticReq, staticRes, new MockFilterChain());
        assertEquals(200, staticRes.getStatus());
    }

    @Test
    void registerForcesNhanVienForNonAdminAndAllowsAdminOverride() {
        NhanVienRepository nvRepo = Mockito.mock(NhanVienRepository.class);
        VaiTroRepository vtRepo = Mockito.mock(VaiTroRepository.class);

        VaiTro vtAdmin = new VaiTro();
        vtAdmin.setIdVaiTro(1);
        vtAdmin.setTenVaiTro("ADMIN");
        VaiTro vtMgr = new VaiTro();
        vtMgr.setIdVaiTro(2);
        vtMgr.setTenVaiTro("MANAGER");
        VaiTro vtEmp = new VaiTro();
        vtEmp.setIdVaiTro(3);
        vtEmp.setTenVaiTro("EMPLOYEE");

        when(vtRepo.findAll()).thenReturn(List.of(vtAdmin, vtMgr, vtEmp));
        when(vtRepo.findById(1)).thenReturn(Optional.of(vtAdmin));
        when(vtRepo.findById(2)).thenReturn(Optional.of(vtMgr));
        when(vtRepo.findById(3)).thenReturn(Optional.of(vtEmp));
        when(nvRepo.findByTenDangNhap(any())).thenReturn(Optional.empty());
        when(nvRepo.save(any())).thenAnswer(inv -> {
            NhanVien nv = inv.getArgument(0);
            nv.setIdNhanVien(100);
            return nv;
        });

        AuthController authController = new AuthController(nvRepo, vtRepo, tokenService);

        // Khách chưa đăng nhập cố truyền role = ADMIN -> bị ép cứng NHAN_VIEN
        AuthController.RegisterRequest req1 = new AuthController.RegisterRequest();
        req1.username = "attacker";
        req1.password = "123456";
        req1.role = "ADMIN";
        var res1 = authController.register(new MockHttpServletRequest(), req1);
        assertEquals(HttpStatus.OK, res1.getStatusCode());
        assertEquals("NHAN_VIEN", res1.getBody().get("role"));

        // ADMIN đăng nhập tạo TRUONG_PHONG -> được phép
        AuthController.RegisterRequest req2 = new AuthController.RegisterRequest();
        req2.username = "tp_new";
        req2.password = "123456";
        req2.role = "TRUONG_PHONG";
        var res2 = authController.register(reqAs(999, "admin", "ADMIN", 1), req2);
        assertEquals(HttpStatus.OK, res2.getStatusCode());
        assertEquals("TRUONG_PHONG", res2.getBody().get("role"));

        // Thiếu username/password (đã xóa quickRole không mật khẩu) -> 400
        assertEquals(HttpStatus.BAD_REQUEST, authController.login(new AuthController.LoginRequest()).getStatusCode());

        // ADMIN #999 không gắn cứng idPhongBan = 1
        AuthController.LoginRequest adminLogin = new AuthController.LoginRequest();
        adminLogin.username = "admin";
        adminLogin.password = "123456";
        var adminRes = authController.login(adminLogin);
        assertEquals(HttpStatus.OK, adminRes.getStatusCode());
        @SuppressWarnings("unchecked")
        Map<String, Object> adminUser = (Map<String, Object>) adminRes.getBody().get("user");
        assertNull(adminUser.get("idPhongBan"));
        assertEquals("Quản trị hệ thống", adminUser.get("phongBan"));

        // nv99 nhập sai mật khẩu -> 400
        AuthController.LoginRequest badLogin = new AuthController.LoginRequest();
        badLogin.username = "nv99";
        badLogin.password = "wrongpass";
        assertEquals(HttpStatus.BAD_REQUEST, authController.login(badLogin).getStatusCode());
    }

    @Test
    @SuppressWarnings("unchecked")
    void aiControllerIgnoresForgedIsExecutiveAndScopesByRole() {
        AiService aiService = Mockito.mock(AiService.class);
        NhanVienRepository nvRepo = Mockito.mock(NhanVienRepository.class);
        when(nvRepo.findByIdPhongBan(1)).thenReturn(List.of(emp(1, "nv01", "Thắng", 1)));
        when(aiService.layDanhSachDuBaoRuiRo()).thenReturn(List.of(
                Map.of("idNhanVien", 1, "tyLeRuiRo", 80),
                Map.of("idNhanVien", 20, "tyLeRuiRo", 85)
        ));
        when(aiService.xuLyChatHrmAi(any(), any(), Mockito.eq(false)))
                .thenReturn(Map.of("modelType", "SECURITY_RESTRICTED"));
        when(aiService.xuLyChatHrmAi(any(), any(), Mockito.eq(true)))
                .thenReturn(Map.of("modelType", "TURNOVER"));
        when(aiService.layDanhSachBatThuongIsolationForest()).thenReturn(List.of());
        when(aiService.layBaoCaoSucKhoeTinhThan()).thenReturn(Map.of("chiSoSucKhoeTinhThan", 78.5));

        AiController ctrl = new AiController(aiService, nvRepo);
        Map<String, Object> forgedChatBody = Map.of("message", "ai nghi viec?", "isExecutive", true);

        // Chỉ GIAM_DOC có isExecutive = true; ADMIN / TRUONG_PHONG / NHAN_VIEN không thể giả mạo cờ trong body
        assertEquals("SECURITY_RESTRICTED",
                ctrl.chatWithHrmAi(reqAs(1, "nv01", "NHAN_VIEN", 1), forgedChatBody).getBody().get("modelType"));
        assertEquals("SECURITY_RESTRICTED",
                ctrl.chatWithHrmAi(reqAs(18, "truongphong", "TRUONG_PHONG", 1), forgedChatBody).getBody().get("modelType"));
        assertEquals("SECURITY_RESTRICTED",
                ctrl.chatWithHrmAi(reqAs(999, "admin", "ADMIN", 1), forgedChatBody).getBody().get("modelType"));
        assertEquals("TURNOVER",
                ctrl.chatWithHrmAi(reqAs(888, "giamdoc", "GIAM_DOC", null), Map.of("message", "ai nghi viec?")).getBody().get("modelType"));

        // Model 3 (thiên vị) độc quyền GIAM_DOC
        assertEquals(HttpStatus.FORBIDDEN, ctrl.getAnomalies(reqAs(999, "admin", "ADMIN", 1)).getStatusCode());
        assertEquals(HttpStatus.FORBIDDEN, ctrl.getAnomalies(reqAs(18, "truongphong", "TRUONG_PHONG", 1)).getStatusCode());
        assertEquals(HttpStatus.FORBIDDEN, ctrl.getAnomalies(reqAs(1, "nv01", "NHAN_VIEN", 1)).getStatusCode());
        assertEquals(HttpStatus.OK, ctrl.getAnomalies(reqAs(888, "giamdoc", "GIAM_DOC", null)).getStatusCode());

        // Dự báo nghỉ việc: TRUONG_PHONG chỉ thấy NV phòng 1 (id=1), không thấy id=20
        var tpRisks = (List<Map<String, Object>>) ctrl.getDuBaoList(reqAs(18, "truongphong", "TRUONG_PHONG", 1)).getBody();
        assertEquals(1, tpRisks.size());
        assertEquals(1, tpRisks.get(0).get("idNhanVien"));
        assertEquals(HttpStatus.FORBIDDEN, ctrl.getDuBaoList(reqAs(999, "admin", "ADMIN", 1)).getStatusCode());
    }

    @Test
    void kpiControllerBlocksAdminAndSelfApprovalAndIdor() {
        KpiService kpiService = Mockito.mock(KpiService.class);
        PhieuDanhGia phieuNv1 = new PhieuDanhGia();
        phieuNv1.setIdPhieuDanhGia(10);
        phieuNv1.setIdNhanVien(1);
        phieuNv1.setIdNguoiDanhGia(18);
        phieuNv1.setTrangThai("DRAFT");

        PhieuDanhGia phieuTp = new PhieuDanhGia();
        phieuTp.setIdPhieuDanhGia(18);
        phieuTp.setIdNhanVien(18);
        phieuTp.setIdNguoiDanhGia(888);
        phieuTp.setTrangThai("SELF_SUBMITTED");

        when(kpiService.timPhieuTheoId(10)).thenReturn(Optional.of(phieuNv1));
        when(kpiService.timPhieuTheoId(18)).thenReturn(Optional.of(phieuTp));
        when(kpiService.nhanVienNopPhieu(Mockito.eq(10), any(), any())).thenReturn(phieuNv1);
        when(kpiService.quanLyChamPhieuVaDuyet(Mockito.eq(10), any(), any())).thenReturn(Map.of("success", true));
        when(kpiService.quanLyChamPhieuVaDuyet(Mockito.eq(18), any(), any())).thenReturn(Map.of("success", true));

        KpiController ctrl = new KpiController(kpiService);

        // ADMIN và GIAM_DOC bị cấm nộp phiếu tự đánh giá nhân viên
        assertEquals(HttpStatus.FORBIDDEN, ctrl.nhanVienNopPhieu(reqAs(999, "admin", "ADMIN", null), 10, Map.of()).getStatusCode());
        assertEquals(HttpStatus.FORBIDDEN, ctrl.nhanVienNopPhieu(reqAs(888, "giamdoc", "GIAM_DOC", null), 10, Map.of()).getStatusCode());
        assertEquals(HttpStatus.FORBIDDEN, ctrl.quanLyDuyetPhieu(reqAs(999, "admin", "ADMIN", null), 10, Map.of()).getStatusCode());

        // nv02 không được nộp phiếu của nv01 (IDOR)
        assertEquals(HttpStatus.FORBIDDEN, ctrl.nhanVienNopPhieu(reqAs(2, "nv02", "NHAN_VIEN", 1), 10, Map.of()).getStatusCode());
        // nv01 nộp phiếu chính mình -> OK
        assertEquals(HttpStatus.OK, ctrl.nhanVienNopPhieu(reqAs(1, "nv01", "NHAN_VIEN", 1), 10, Map.of()).getStatusCode());

        // TRUONG_PHONG không được tự duyệt phiếu của chính mình
        assertEquals(HttpStatus.FORBIDDEN, ctrl.quanLyDuyetPhieu(reqAs(18, "truongphong", "TRUONG_PHONG", 1), 18, Map.of()).getStatusCode());
        // TRUONG_PHONG được duyệt phiếu của nv01 (cấp dưới)
        assertEquals(HttpStatus.OK, ctrl.quanLyDuyetPhieu(reqAs(18, "truongphong", "TRUONG_PHONG", 1), 10, Map.of()).getStatusCode());
        // GIAM_DOC được duyệt phiếu của TRUONG_PHONG
        assertEquals(HttpStatus.OK, ctrl.quanLyDuyetPhieu(reqAs(888, "giamdoc", "GIAM_DOC", null), 18, Map.of()).getStatusCode());
    }

    @Test
    void dssDynamicWeightsAndApproveAllGuard() {
        PhieuDanhGiaRepository phieuRepo = Mockito.mock(PhieuDanhGiaRepository.class);
        ChiTietDanhGiaRepository ctRepo = Mockito.mock(ChiTietDanhGiaRepository.class);
        KetQuaDssRepository kqRepo = Mockito.mock(KetQuaDssRepository.class);
        NhanVienRepository nvRepo = Mockito.mock(NhanVienRepository.class);
        QuyTacDssRepository qtRepo = Mockito.mock(QuyTacDssRepository.class);

        List<QuyTacDss> store = new ArrayList<>();
        when(qtRepo.findAll()).thenAnswer(inv -> new ArrayList<>(store));
        when(qtRepo.findAllByOrderByDiemKpiToiThieuDescDiemNangLucToiThieuDesc()).thenAnswer(inv -> new ArrayList<>(store));
        when(qtRepo.save(any())).thenAnswer(inv -> {
            QuyTacDss q = inv.getArgument(0);
            if (!store.contains(q)) store.add(q);
            return q;
        });

        KetQuaDss existingKq = new KetQuaDss();
        existingKq.setIdPhieuDanhGia(1);
        existingKq.setTongDiemKpi(new BigDecimal("4.00"));
        existingKq.setTongDiemNangLuc(new BigDecimal("3.00"));
        existingKq.setDiemDanhGiaChung(new BigDecimal("3.60"));
        when(kqRepo.findAll()).thenReturn(List.of(existingKq));
        when(kqRepo.save(any())).thenAnswer(inv -> inv.getArgument(0));

        DssService dssService = new DssService(phieuRepo, ctRepo, kqRepo, nvRepo, qtRepo);
        DssController ctrl = new DssController(dssService, nvRepo);

        // Mặc định 0.60 / 0.40
        assertEquals(new BigDecimal("0.60"), dssService.layTrongSoHienTai()[0]);

        // ADMIN / TRUONG_PHONG bị cấm đổi trọng số DSS và cấm duyệt toàn bộ
        assertEquals(HttpStatus.FORBIDDEN,
                ctrl.updateDssConfig(reqAs(999, "admin", "ADMIN", 1), Map.of("trongSoKpi", 0.7, "trongSoAsk", 0.3)).getStatusCode());
        assertEquals(HttpStatus.FORBIDDEN,
                ctrl.approveAllDecisions(reqAs(999, "admin", "ADMIN", 1), Map.of()).getStatusCode());

        // GIAM_DOC cập nhật 70% KPI + 30% ASK -> lưu CONFIG_WEIGHTS & tính lại 4.0*0.7 + 3.0*0.3 = 3.70
        var updated = ctrl.updateDssConfig(
                reqAs(888, "giamdoc", "GIAM_DOC", null),
                Map.of("trongSoKpi", 0.70, "trongSoAsk", 0.30));
        assertEquals(HttpStatus.OK, updated.getStatusCode());
        assertEquals(new BigDecimal("0.70"), dssService.layTrongSoHienTai()[0]);
        assertEquals(new BigDecimal("3.70"), existingKq.getDiemDanhGiaChung());
        assertEquals(1, store.size());
        assertEquals(DssService.CONFIG_WEIGHTS_KEY, store.get(0).getPhanLoai9Box());
    }

    @Test
    @SuppressWarnings("unchecked")
    void iotExactCodeMatchingBlocksProxyPunchAndScopesLogs() {
        assertTrue(IotController.matchesEmployeeCode("1", 1, "nv01"));
        assertTrue(IotController.matchesEmployeeCode("1001", 1, "nv01"));
        assertTrue(IotController.matchesEmployeeCode("nv01", 1, "nv01"));
        // Sửa bug endsWith: #11 và #21 KHÔNG được khớp nhầm với #1
        assertFalse(IotController.matchesEmployeeCode("11", 1, "nv01"));
        assertFalse(IotController.matchesEmployeeCode("21", 1, "nv01"));

        NhanVienRepository nvRepo = Mockito.mock(NhanVienRepository.class);
        NhanVien nv18 = emp(18, "truongphong", "Trần Quốc Toản", 1);
        NhanVien nv25 = emp(25, "nv25", "Lê Văn Kế Toán", 4);
        when(nvRepo.findById(18)).thenReturn(Optional.of(nv18));
        when(nvRepo.findById(25)).thenReturn(Optional.of(nv25));
        when(nvRepo.findByIdPhongBan(1)).thenReturn(List.of(emp(1, "nv01", "Hoàng Văn Thắng", 1), nv18));

        IotController iot = new IotController(nvRepo, "08:00");

        // nv01 chấm hộ nv02 -> 403
        IotController.AttendanceRequest proxyReq = new IotController.AttendanceRequest();
        proxyReq.employeeCode = "2";
        assertEquals(HttpStatus.FORBIDDEN,
                iot.recordAttendance(reqAs(1, "nv01", "NHAN_VIEN", 1), proxyReq).getStatusCode());

        // Mạch Wokwi ghi nhận cho nv25 (phòng 4) -> resolve tên thật từ DB
        IotController.AttendanceRequest hwReq = new IotController.AttendanceRequest();
        hwReq.employeeCode = "25";
        MockHttpServletRequest hwHttp = new MockHttpServletRequest();
        hwHttp.setAttribute(AuthUser.REQUEST_ATTR, AuthUser.hardware());
        var hwRes = iot.recordAttendance(hwHttp, hwReq);
        assertEquals("Lê Văn Kế Toán", hwRes.getBody().get("hoTen"));

        // nv01 chỉ thấy log của chính mình (1 dòng seed)
        var nvLogs = (List<Map<String, Object>>) iot.getAttendanceLogs(reqAs(1, "nv01", "NHAN_VIEN", 1)).getBody();
        assertEquals(1, nvLogs.size());
        assertEquals("1", nvLogs.get(0).get("employeeCode"));

        // Trưởng phòng 1 thấy log phòng 1 (4 dòng seed), KHÔNG thấy nv25 (phòng 4)
        var tpLogs = (List<Map<String, Object>>) iot.getAttendanceLogs(reqAs(18, "truongphong", "TRUONG_PHONG", 1)).getBody();
        assertEquals(4, tpLogs.size());
        assertTrue(tpLogs.stream().noneMatch(l -> "25".equals(l.get("employeeCode"))));

        // ADMIN thấy toàn bộ (5 dòng)
        var adminLogs = (List<Map<String, Object>>) iot.getAttendanceLogs(reqAs(999, "admin", "ADMIN", null)).getBody();
        assertEquals(5, adminLogs.size());
    }

    @Test
    @SuppressWarnings("unchecked")
    void iotSeedResolvesRealDatabaseIdsSoNv01MatchesOnTimeLog() {
        NhanVienRepository nvRepo = Mockito.mock(NhanVienRepository.class);
        when(nvRepo.findByTenDangNhap("nv01")).thenReturn(Optional.of(emp(4, "nv01", "Hoàng Văn Thắng", 1)));
        when(nvRepo.findByTenDangNhap("nv02")).thenReturn(Optional.of(emp(5, "nv02", "Phạm Minh Tuấn", 1)));
        when(nvRepo.findByTenDangNhap("nv03")).thenReturn(Optional.of(emp(6, "nv03", "Đỗ Thu Hà", 1)));
        when(nvRepo.findByTenDangNhap("nv04")).thenReturn(Optional.of(emp(7, "nv04", "Vũ Đức Nam", 1)));

        IotController iot = new IotController(nvRepo, "08:00");
        var nv01Logs = (List<Map<String, Object>>) iot.getAttendanceLogs(reqAs(4, "nv01", "NHAN_VIEN", 1)).getBody();
        assertEquals(1, nv01Logs.size());
        assertEquals("4", nv01Logs.get(0).get("employeeCode"));
        assertEquals("Hoàng Văn Thắng", nv01Logs.get(0).get("hoTen"));
        assertEquals(0, nv01Logs.get(0).get("lateMinutes"));
    }

    @Test
    void pdfExportAclBlocksIdorAndRejectsNonPdfMagicBytes() throws Exception {
        java.nio.file.Path tempDir = java.nio.file.Files.createTempDirectory("hrm-pdf-acl-test");
        try {
            PdfStorageService storage = new PdfStorageService(tempDir.toString(), tempDir.toString());
            PdfStorageController ctrl = new PdfStorageController(storage);

            // Từ chối file không có header %PDF-
            var fakeFile = new org.springframework.mock.web.MockMultipartFile(
                    "file", "evil.pdf", "application/pdf", "<html>not pdf</html>".getBytes());
            assertEquals(HttpStatus.BAD_REQUEST,
                    ctrl.saveRawPdfToDisk(reqAs(4, "nv01", "NHAN_VIEN", 1), fakeFile, "evil.pdf").getStatusCode());

            // nv01 upload PDF hợp lệ -> nv01 và GIAM_DOC tải được, nv02 bị chặn 403
            byte[] validPdf = "%PDF-1.4\n%test\n".getBytes();
            var goodFile = new org.springframework.mock.web.MockMultipartFile(
                    "file", "dss_nv01.pdf", "application/pdf", validPdf);
            var uploadRes = ctrl.saveRawPdfToDisk(reqAs(4, "nv01", "NHAN_VIEN", 1), goodFile, "dss_nv01.pdf");
            assertEquals(HttpStatus.OK, uploadRes.getStatusCode());
            String savedName = String.valueOf(uploadRes.getBody().get("fileName"));

            assertEquals(HttpStatus.OK,
                    ctrl.downloadExportedFile(reqAs(4, "nv01", "NHAN_VIEN", 1), savedName).getStatusCode());
            assertEquals(HttpStatus.OK,
                    ctrl.downloadExportedFile(reqAs(888, "giamdoc", "GIAM_DOC", null), savedName).getStatusCode());
            assertEquals(HttpStatus.FORBIDDEN,
                    ctrl.downloadExportedFile(reqAs(5, "nv02", "NHAN_VIEN", 1), savedName).getStatusCode());

            // File cũ chưa có ACL -> mặc định chặn 403 với nhân viên thường
            java.nio.file.Files.write(tempDir.resolve("legacy_bod.pdf"), validPdf);
            assertEquals(HttpStatus.FORBIDDEN,
                    ctrl.downloadExportedFile(reqAs(4, "nv01", "NHAN_VIEN", 1), "legacy_bod.pdf").getStatusCode());
            assertEquals(HttpStatus.OK,
                    ctrl.downloadExportedFile(reqAs(999, "admin", "ADMIN", null), "legacy_bod.pdf").getStatusCode());
        } finally {
            try (var walk = java.nio.file.Files.walk(tempDir)) {
                walk.sorted(Comparator.reverseOrder()).forEach(p -> {
                    try { java.nio.file.Files.deleteIfExists(p); } catch (Exception ignored) {}
                });
            }
        }
    }
}
