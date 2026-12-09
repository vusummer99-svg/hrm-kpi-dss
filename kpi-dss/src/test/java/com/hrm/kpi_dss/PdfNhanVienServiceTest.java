package com.hrm.kpi_dss;

import com.hrm.kpi_dss.controller.NhanVienController;
import com.hrm.kpi_dss.controller.PdfStorageController;
import com.hrm.kpi_dss.repository.ChucVuRepository;
import com.hrm.kpi_dss.repository.NhanVienRepository;
import com.hrm.kpi_dss.repository.PhongBanRepository;
import com.hrm.kpi_dss.repository.VaiTroRepository;
import com.hrm.kpi_dss.security.AuthUser;
import com.hrm.kpi_dss.service.NhanVienService;
import com.hrm.kpi_dss.service.PdfNhanVienService;
import com.hrm.kpi_dss.service.PdfStorageService;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.mockito.Mockito;
import org.springframework.http.HttpStatus;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockMultipartFile;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.Map;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.when;

class PdfNhanVienServiceTest {

    private static MockHttpServletRequest reqAs(int userId, String username, String role, Integer deptId) {
        MockHttpServletRequest req = new MockHttpServletRequest();
        req.setAttribute(AuthUser.REQUEST_ATTR, new AuthUser(userId, username, role, deptId, false));
        return req;
    }

    @Test
    @SuppressWarnings("unchecked")
    void samplePdfRoundTripAndAdminGuard() throws Exception {
        NhanVienRepository nvRepo = Mockito.mock(NhanVienRepository.class);
        PhongBanRepository pbRepo = Mockito.mock(PhongBanRepository.class);
        ChucVuRepository cvRepo = Mockito.mock(ChucVuRepository.class);
        VaiTroRepository vtRepo = Mockito.mock(VaiTroRepository.class);
        when(nvRepo.findByTenDangNhap(anyString())).thenReturn(Optional.empty());
        when(nvRepo.findByEmail(anyString())).thenReturn(Optional.empty());

        PdfNhanVienService pdfService = new PdfNhanVienService(nvRepo, pbRepo, cvRepo, vtRepo);
        byte[] sampleBytes = pdfService.generateSampleEmployeePdf();
        assertNotNull(sampleBytes);
        assertTrue(sampleBytes.length > 1000, "Generated sample PDF should be non-empty");
        assertEquals("%PDF-", new String(sampleBytes, 0, 5));

        Map<String, Object> preview = pdfService.previewPdfEmployees(sampleBytes, "Mau_Ho_So_Nhan_Vien_HRM.pdf");
        assertEquals(Boolean.TRUE, preview.get("success"));
        assertEquals(3, preview.get("totalParsed"));

        List<Map<String, Object>> emps = (List<Map<String, Object>>) preview.get("employees");
        assertEquals("Nguyễn Minh Hoàng", emps.get(0).get("hoTen"));
        assertEquals("hoang.nguyen.pdf@company.com", emps.get(0).get("email"));
        assertEquals("Trần Ngọc Khánh Vy", emps.get(1).get("hoTen"));
        assertEquals("Nữ", emps.get(1).get("gioiTinh"));
        assertEquals("Lê Quốc Bảo", emps.get(2).get("hoTen"));

        // Verify RBAC qua AuthUser: non-ADMIN (kể cả GIAM_DOC) bị chặn 403
        NhanVienService nvService = Mockito.mock(NhanVienService.class);
        NhanVienController controller = new NhanVienController(nvService, pdfService);
        MockMultipartFile mockFile = new MockMultipartFile("file", "test.pdf", "application/pdf", sampleBytes);

        assertEquals(HttpStatus.FORBIDDEN,
                controller.previewImportPdf(reqAs(1, "nv01", "NHAN_VIEN", 1), mockFile).getStatusCode());
        assertEquals(HttpStatus.FORBIDDEN,
                controller.previewImportPdf(reqAs(888, "giamdoc", "GIAM_DOC", null), mockFile).getStatusCode());
        assertEquals(HttpStatus.OK,
                controller.previewImportPdf(reqAs(999, "admin", "ADMIN", 1), mockFile).getStatusCode());
    }

    @Test
    @SuppressWarnings("unchecked")
    void storageImportAndExportRoundTrip(@TempDir Path tempRoot) throws Exception {
        Path importDir = tempRoot.resolve("file_nhap");
        Path exportDir = tempRoot.resolve("file_xuat");
        PdfStorageService storage = new PdfStorageService(importDir.toString(), exportDir.toString());

        NhanVienRepository nvRepo = Mockito.mock(NhanVienRepository.class);
        when(nvRepo.findByTenDangNhap(anyString())).thenReturn(Optional.empty());
        when(nvRepo.findByEmail(anyString())).thenReturn(Optional.empty());
        PdfNhanVienService pdfService = new PdfNhanVienService(
                nvRepo,
                Mockito.mock(PhongBanRepository.class),
                Mockito.mock(ChucVuRepository.class),
                Mockito.mock(VaiTroRepository.class)
        );
        NhanVienController nvController = new NhanVienController(
                Mockito.mock(NhanVienService.class), pdfService, storage);
        MockHttpServletRequest adminReq = reqAs(999, "admin", "ADMIN", 1);
        MockHttpServletRequest empReq = reqAs(1, "nv01", "NHAN_VIEN", 1);

        // 1. Tạo file mẫu vào thư mục nhập (chưa ghi DB)
        var createRes = nvController.createSampleInImportFolder(adminReq, Map.of());
        assertEquals(HttpStatus.OK, createRes.getStatusCode());
        assertTrue(Files.exists(importDir.resolve("Mau_Ho_So_Nhan_Vien_HRM.pdf")));

        // 2. Preview trực tiếp từ thư mục nhập + chặn non-ADMIN
        assertEquals(HttpStatus.FORBIDDEN,
                nvController.previewLocalImportPdf(empReq, Map.of("fileName", "Mau_Ho_So_Nhan_Vien_HRM.pdf")).getStatusCode());
        var localPreview = nvController.previewLocalImportPdf(adminReq, Map.of("fileName", "Mau_Ho_So_Nhan_Vien_HRM.pdf"));
        assertEquals(HttpStatus.OK, localPreview.getStatusCode());
        assertEquals(3, localPreview.getBody().get("totalParsed"));

        // 3. Chặn path traversal
        assertEquals(HttpStatus.BAD_REQUEST,
                nvController.previewLocalImportPdf(adminReq, Map.of("fileName", "../secret.txt")).getStatusCode());

        // 4. Xuất báo cáo tiếng Việt ra thư mục xuất
        PdfStorageController exportController = new PdfStorageController(storage);
        assertEquals(HttpStatus.FORBIDDEN, exportController.getStoragePaths(empReq).getStatusCode());
        assertEquals(HttpStatus.OK, exportController.getStoragePaths(adminReq).getStatusCode());

        var exportRes = exportController.exportStructuredPdfToDisk(adminReq, Map.of(
                "baseFileName", "Bao_Cao_Test",
                "docTitle", "BÁO CÁO ĐÁNH GIÁ NHÂN SỰ (KPI & ASK)",
                "subTitle", "Kiểm thử xuất PDF tiếng Việt",
                "exportedBy", "Admin Test",
                "infoLines", List.of("Tổng nhân sự: 53", "Cảnh báo rủi ro: 4"),
                "tableHeaders", List.of("STT", "Họ & Tên", "Nhận xét"),
                "tableRows", List.of(
                        List.of("1", "Hoàng Văn Thắng", "Đạt xuất sắc KPI Quý 4"),
                        List.of("2", "Lê Minh Chiến", "Cần thanh tra điểm đánh giá")
                )
        ));
        assertEquals(HttpStatus.OK, exportRes.getStatusCode());
        String savedName = (String) exportRes.getBody().get("fileName");
        Path exportedFile = exportDir.resolve(savedName);
        assertTrue(Files.exists(exportedFile));
        byte[] exportedBytes = Files.readAllBytes(exportedFile);
        assertEquals("%PDF-", new String(exportedBytes, 0, 5));
    }
}
