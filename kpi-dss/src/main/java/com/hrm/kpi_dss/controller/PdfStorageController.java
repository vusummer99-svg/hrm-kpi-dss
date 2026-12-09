package com.hrm.kpi_dss.controller;

import com.hrm.kpi_dss.security.AuthUser;
import com.hrm.kpi_dss.security.RbacResponses;
import com.hrm.kpi_dss.service.PdfStorageService;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.multipart.MultipartFile;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * Controller liên kết xuất file PDF ra thư mục ổ đĩa E:/file_xuat và cung cấp danh sách file đã xuất.
 */
@RestController
@RequestMapping("/api/pdf")
@CrossOrigin(origins = "*")
public class PdfStorageController {

    private final PdfStorageService pdfStorageService;

    public PdfStorageController(PdfStorageService pdfStorageService) {
        this.pdfStorageService = pdfStorageService;
    }

    @GetMapping("/paths")
    public ResponseEntity<Map<String, Object>> getStoragePaths(HttpServletRequest request) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isAdmin()) {
            return RbacResponses.forbidden("Chỉ Quản trị viên (ADMIN) mới được xem đường dẫn lưu trữ hệ thống.");
        }
        try {
            return ResponseEntity.ok(Map.of(
                    "success", true,
                    "importDir", pdfStorageService.getImportDir().toString(),
                    "exportDir", pdfStorageService.getExportDir().toString()
            ));
        } catch (Exception e) {
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR).body(Map.of(
                    "success", false,
                    "message", "Không thể khởi tạo thư mục lưu trữ: " + e.getMessage()
            ));
        }
    }

    @GetMapping("/export-files")
    public ResponseEntity<Map<String, Object>> listExportedFiles(HttpServletRequest request) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isAdmin() && !auth.isGiamDoc()) {
            return RbacResponses.forbidden("Chỉ Quản trị viên hoặc Ban Giám Đốc mới được xem toàn bộ thư mục file xuất.");
        }
        try {
            Path dir = pdfStorageService.getExportDir();
            return ResponseEntity.ok(Map.of(
                    "success", true,
                    "exportDir", dir.toString(),
                    "files", pdfStorageService.listPdfFiles(dir)
            ));
        } catch (Exception e) {
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR).body(Map.of(
                    "success", false,
                    "message", "Không đọc được danh sách E:/file_xuat: " + e.getMessage()
            ));
        }
    }

    @GetMapping("/export-files/{fileName}")
    public ResponseEntity<?> downloadExportedFile(HttpServletRequest request, @PathVariable String fileName) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null || auth.isHardware()) return RbacResponses.unauthorized();
        if (!pdfStorageService.canUserAccessExportFile(fileName, auth)) {
            return RbacResponses.forbidden("Bạn không có quyền tải tệp PDF này.");
        }
        try {
            Path file = pdfStorageService.readExportFile(fileName);
            byte[] bytes = Files.readAllBytes(file);
            return ResponseEntity.ok()
                    .header(HttpHeaders.CONTENT_DISPOSITION, "inline; filename=\"" + file.getFileName().toString() + "\"")
                    .contentType(MediaType.APPLICATION_PDF)
                    .body(bytes);
        } catch (Exception e) {
            return ResponseEntity.notFound().build();
        }
    }

    @PostMapping("/export")
    public ResponseEntity<Map<String, Object>> exportStructuredPdfToDisk(
            HttpServletRequest request,
            @RequestBody(required = false) Map<String, Object> payload) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null || auth.isHardware()) return RbacResponses.unauthorized();
        try {
            Map<String, Object> safePayload = new LinkedHashMap<>();
            if (payload != null) {
                safePayload.putAll(payload);
            }
            // Ép exportedBy từ phiên đăng nhập đã xác thực, không tin giá trị client truyền lên
            String verifiedUser = (auth.username() != null && !auth.username().isBlank())
                    ? auth.username().trim()
                    : ("user#" + auth.userId());
            safePayload.put("exportedBy", verifiedUser + " (" + auth.role() + ")");

            Map<String, Object> saved = pdfStorageService.generateAndSaveReportPdf(safePayload);
            Object savedName = saved.get("fileName");
            if (savedName != null) {
                pdfStorageService.recordExportOwner(String.valueOf(savedName), auth);
            }
            return ResponseEntity.ok(saved);
        } catch (Exception e) {
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", "Lỗi tạo và lưu file PDF: " + e.getMessage()
            ));
        }
    }

    @PostMapping(value = "/export-raw", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public ResponseEntity<Map<String, Object>> saveRawPdfToDisk(
            HttpServletRequest request,
            @RequestParam("file") MultipartFile file,
            @RequestParam(value = "fileName", required = false) String fileName) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null || auth.isHardware()) return RbacResponses.unauthorized();
        if (file == null || file.isEmpty()) {
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", "File PDF rỗng!"
            ));
        }
        if (file.getSize() > PdfStorageService.MAX_RAW_PDF_BYTES) {
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", "Kích thước file PDF vượt quá giới hạn 10MB!"
            ));
        }
        try {
            byte[] bytes = file.getBytes();
            if (!PdfStorageService.hasPdfMagicBytes(bytes)) {
                return ResponseEntity.badRequest().body(Map.of(
                        "success", false,
                        "message", "File tải lên không đúng định dạng PDF hợp lệ (thiếu magic bytes %PDF-)."
                ));
            }
            String name = (fileName != null && !fileName.isBlank()) ? fileName : file.getOriginalFilename();
            Map<String, Object> saved = pdfStorageService.saveToExportDir(bytes, name);
            Object savedName = saved.get("fileName");
            if (savedName != null) {
                pdfStorageService.recordExportOwner(String.valueOf(savedName), auth);
            }
            return ResponseEntity.ok(saved);
        } catch (Exception e) {
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", "Không thể lưu file vào E:/file_xuat: " + e.getMessage()
            ));
        }
    }
}
