package com.hrm.kpi_dss.service;

import com.hrm.kpi_dss.security.AuthUser;
import org.apache.pdfbox.pdmodel.PDDocument;
import org.apache.pdfbox.pdmodel.PDPage;
import org.apache.pdfbox.pdmodel.PDPageContentStream;
import org.apache.pdfbox.pdmodel.common.PDRectangle;
import org.apache.pdfbox.pdmodel.font.PDType0Font;
import org.apache.pdfbox.pdmodel.graphics.image.PDImageXObject;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.io.ClassPathResource;
import org.springframework.stereotype.Service;

import java.awt.Color;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.time.Instant;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.util.*;
import java.util.concurrent.ConcurrentHashMap;
import java.util.stream.Stream;

/**
 * Dịch vụ liên kết thư mục nhập (E:/file_nhap) và xuất (E:/file_xuat) trực tiếp trên ổ đĩa,
 * đồng thời sinh báo cáo PDF chuẩn A4 tiếng Việt bằng Apache PDFBox và theo dõi chủ sở hữu file xuất (chống IDOR).
 */
@Service
public class PdfStorageService {

    private static final DateTimeFormatter FILE_TS_FMT = DateTimeFormatter.ofPattern("yyyyMMdd_HHmmss");
    private static final DateTimeFormatter DISPLAY_TS_FMT = DateTimeFormatter.ofPattern("dd/MM/yyyy HH:mm:ss");
    private static final String ACL_FILE_NAME = ".export_acl.properties";
    private static final byte[] PDF_MAGIC_BYTES = "%PDF-".getBytes(StandardCharsets.US_ASCII);
    public static final long MAX_RAW_PDF_BYTES = 10L * 1024L * 1024L;

    public record ExportOwnerMeta(Integer userId, String username, String role) {
        String serialize() {
            return (userId != null ? userId : "") + "|"
                    + (username != null ? username.replace("|", "") : "") + "|"
                    + (role != null ? role.replace("|", "") : "");
        }

        static ExportOwnerMeta parse(String raw) {
            if (raw == null || raw.isBlank()) return null;
            String[] parts = raw.split("\\|", -1);
            Integer uid = null;
            if (parts.length > 0 && !parts[0].isBlank()) {
                try {
                    uid = Integer.parseInt(parts[0].trim());
                } catch (NumberFormatException ignored) {
                }
            }
            String user = parts.length > 1 ? parts[1].trim() : "";
            String role = parts.length > 2 ? parts[2].trim() : "";
            return new ExportOwnerMeta(uid, user, role);
        }
    }

    private final Path importDir;
    private final Path exportDir;
    private final Map<String, ExportOwnerMeta> exportAcl = new ConcurrentHashMap<>();
    private final Object aclLock = new Object();

    public PdfStorageService(
            @Value("${app.storage.import-dir:E:/file_nhap}") String importDirPath,
            @Value("${app.storage.export-dir:E:/file_xuat}") String exportDirPath) {
        this.importDir = Paths.get(importDirPath).toAbsolutePath().normalize();
        this.exportDir = Paths.get(exportDirPath).toAbsolutePath().normalize();
        loadExportAcl();
    }

    public static boolean hasPdfMagicBytes(byte[] bytes) {
        if (bytes == null || bytes.length < PDF_MAGIC_BYTES.length) return false;
        for (int i = 0; i < PDF_MAGIC_BYTES.length; i++) {
            if (bytes[i] != PDF_MAGIC_BYTES[i]) return false;
        }
        return true;
    }

    public String normalizePdfFileName(String rawFileName) {
        if (rawFileName == null || rawFileName.isBlank()) {
            throw new IllegalArgumentException("Tên file PDF không được để trống!");
        }
        String cleanName = Paths.get(rawFileName.trim()).getFileName().toString();
        if (!cleanName.toLowerCase(Locale.ROOT).endsWith(".pdf")) {
            throw new IllegalArgumentException("Chỉ hỗ trợ định dạng .pdf!");
        }
        return cleanName;
    }

    public void recordExportOwner(String fileName, AuthUser auth) {
        if (fileName == null || fileName.isBlank() || auth == null) return;
        String cleanName = Paths.get(fileName.trim()).getFileName().toString();
        ExportOwnerMeta meta = new ExportOwnerMeta(auth.userId(), auth.username(), auth.role());
        exportAcl.put(cleanName, meta);
        persistExportAcl();
    }

    /**
     * Chống IDOR khi tải file trong E:/file_xuat:
     * - ADMIN và GIAM_DOC được xem/tải mọi báo cáo đã xuất (khớp GET /api/pdf/export-files).
     * - TRUONG_PHONG và NHAN_VIEN chỉ được tải đúng file do chính mình xuất (default-deny với file cũ không có ACL).
     */
    public boolean canUserAccessExportFile(String rawFileName, AuthUser auth) {
        if (auth == null || auth.isHardware()) return false;
        if (auth.isAdmin() || auth.isGiamDoc()) return true;
        String cleanName;
        try {
            cleanName = normalizePdfFileName(rawFileName);
        } catch (IllegalArgumentException e) {
            return false;
        }
        ExportOwnerMeta meta = exportAcl.get(cleanName);
        if (meta == null) return false;
        if (meta.userId() != null && auth.isSameUser(meta.userId())) return true;
        return !meta.username().isBlank() && auth.username() != null
                && meta.username().equalsIgnoreCase(auth.username().trim());
    }

    private void loadExportAcl() {
        synchronized (aclLock) {
            Path aclFile = exportDir.resolve(ACL_FILE_NAME).normalize();
            if (!aclFile.startsWith(exportDir) || !Files.isRegularFile(aclFile)) return;
            Properties props = new Properties();
            try (InputStream is = Files.newInputStream(aclFile)) {
                props.load(is);
                for (String key : props.stringPropertyNames()) {
                    ExportOwnerMeta meta = ExportOwnerMeta.parse(props.getProperty(key));
                    if (meta != null) {
                        exportAcl.put(key, meta);
                    }
                }
            } catch (IOException ignored) {
            }
        }
    }

    private void persistExportAcl() {
        synchronized (aclLock) {
            try {
                Path dir = getExportDir();
                Path aclFile = dir.resolve(ACL_FILE_NAME).normalize();
                if (!aclFile.startsWith(dir)) return;
                Properties props = new Properties();
                exportAcl.forEach((k, v) -> props.setProperty(k, v.serialize()));
                try (OutputStream os = Files.newOutputStream(aclFile)) {
                    props.store(os, "HRM KPI DSS Export File Ownership ACL");
                }
            } catch (IOException ignored) {
            }
        }
    }

    public Path getImportDir() throws IOException {
        Files.createDirectories(importDir);
        return importDir;
    }

    public Path getExportDir() throws IOException {
        Files.createDirectories(exportDir);
        return exportDir;
    }

    public List<Map<String, Object>> listPdfFiles(Path dir) throws IOException {
        Files.createDirectories(dir);
        List<Map<String, Object>> items = new ArrayList<>();
        try (Stream<Path> stream = Files.list(dir)) {
            stream.filter(Files::isRegularFile)
                    .filter(p -> p.getFileName().toString().toLowerCase(Locale.ROOT).endsWith(".pdf"))
                    .sorted(Comparator.comparing((Path p) -> getLastModifiedMillis(p)).reversed())
                    .forEach(p -> {
                        try {
                            Map<String, Object> m = new LinkedHashMap<>();
                            m.put("fileName", p.getFileName().toString());
                            m.put("sizeBytes", Files.size(p));
                            LocalDateTime dt = LocalDateTime.ofInstant(
                                    Instant.ofEpochMilli(getLastModifiedMillis(p)), ZoneId.systemDefault());
                            m.put("lastModified", dt.format(DISPLAY_TS_FMT));
                            m.put("fullPath", p.toString());
                            items.add(m);
                        } catch (IOException ignored) {
                        }
                    });
        }
        return items;
    }

    public byte[] readImportPdf(String rawFileName) throws IOException {
        Path base = getImportDir();
        Path target = resolveExistingPdf(base, rawFileName);
        return Files.readAllBytes(target);
    }

    public Path readExportFile(String rawFileName) throws IOException {
        return resolveExistingPdf(getExportDir(), rawFileName);
    }

    public Map<String, Object> saveToImportDir(byte[] pdfBytes, String fileName) throws IOException {
        return writePdfFile(getImportDir(), pdfBytes, fileName, false);
    }

    public Map<String, Object> saveToExportDir(byte[] pdfBytes, String baseOrFileName) throws IOException {
        return writePdfFile(getExportDir(), pdfBytes, baseOrFileName, true);
    }

    public Map<String, Object> generateAndSaveReportPdf(Map<String, Object> payload) throws Exception {
        String baseName = asText(payload.get("baseFileName"), "Bao_Cao_HRM_KPI_DSS");
        byte[] pdfBytes = buildStructuredReportPdf(payload);
        return saveToExportDir(pdfBytes, baseName);
    }

    /**
     * Dựng file PDF báo cáo tiếng Việt chuẩn A4 hỗ trợ banner, hộp thông tin, bảng tự xuống dòng và phân trang.
     */
    public byte[] buildStructuredReportPdf(Map<String, Object> payload) throws Exception {
        String docTitle = asText(payload.get("docTitle"), "BÁO CÁO HỆ THỐNG HRM KPI DSS");
        String subTitle = asText(payload.get("subTitle"), "Hệ thống Quản trị Nhân sự & Hỗ trợ Ra Quyết định (HRM KPI DSS)");
        String exportedBy = asText(payload.get("exportedBy"), "Hệ thống HRM KPI DSS");
        List<String> infoLines = toStringList(payload.get("infoLines"));
        List<String> tableHeaders = toStringList(payload.get("tableHeaders"));
        List<List<String>> tableRows = toTableRows(payload.get("tableRows"));

        try (PDDocument doc = new PDDocument(); ByteArrayOutputStream out = new ByteArrayOutputStream()) {
            PDType0Font fontReg = PdfNhanVienService.loadFont(doc, "fonts/arial.ttf", "C:/Windows/Fonts/arial.ttf");
            PDType0Font fontBold = PdfNhanVienService.loadFont(doc, "fonts/arialbd.ttf", "C:/Windows/Fonts/arialbd.ttf");
            PDImageXObject logoImg = tryLoadLogo(doc);

            final float pageW = PDRectangle.A4.getWidth();
            final float pageH = PDRectangle.A4.getHeight();
            final float margin = 36f;
            final float contentW = pageW - 2 * margin;
            final float bottomLimit = 52f;

            PDPage page = new PDPage(PDRectangle.A4);
            doc.addPage(page);
            PDPageContentStream cs = new PDPageContentStream(doc, page);
            float y = pageH - 36f;

            try {
                // Header Banner
                cs.setNonStrokingColor(new Color(30, 58, 138));
                cs.addRect(margin, y - 54f, contentW, 56f);
                cs.fill();

                float textStartX = margin + 12f;
                if (logoImg != null) {
                    cs.drawImage(logoImg, margin + 10f, y - 46f, 38f, 38f);
                    textStartX = margin + 56f;
                }

                String safeTitle = sanitizeForFont(fontBold, docTitle);
                List<String> titleLines = wrapText(fontBold, 12.5f, safeTitle, contentW - (textStartX - margin) - 10f);
                float titleY = y - 18f;
                for (int i = 0; i < Math.min(titleLines.size(), 2); i++) {
                    drawText(cs, fontBold, 12.5f, Color.WHITE, textStartX, titleY, titleLines.get(i));
                    titleY -= 14f;
                }
                String safeSub = sanitizeForFont(fontReg, subTitle);
                List<String> subLines = wrapText(fontReg, 8.8f, safeSub, contentW - (textStartX - margin) - 10f);
                drawText(cs, fontReg, 8.8f, new Color(219, 234, 254), textStartX, y - 45f,
                        subLines.isEmpty() ? "" : subLines.get(0));
                y -= 66f;

                // Metadata box
                String ts = LocalDateTime.now().format(DISPLAY_TS_FMT);
                cs.setNonStrokingColor(new Color(248, 250, 252));
                cs.addRect(margin, y - 24f, contentW, 24f);
                cs.fill();
                cs.setStrokingColor(new Color(203, 213, 225));
                cs.addRect(margin, y - 24f, contentW, 24f);
                cs.stroke();
                drawText(cs, fontReg, 8.8f, new Color(51, 65, 85), margin + 10f, y - 15f,
                        sanitizeForFont(fontReg, "Người xuất: " + exportedBy + "   |   Thời gian: " + ts));
                y -= 34f;

                // Summary / Info lines block
                if (!infoLines.isEmpty()) {
                    List<String> wrappedInfo = new ArrayList<>();
                    for (String line : infoLines) {
                        wrappedInfo.addAll(wrapText(fontReg, 9.5f, sanitizeForFont(fontReg, "• " + line), contentW - 20f));
                    }
                    float boxH = wrappedInfo.size() * 14f + 14f;
                    if (y - boxH < bottomLimit) {
                        cs.close();
                        page = new PDPage(PDRectangle.A4);
                        doc.addPage(page);
                        cs = new PDPageContentStream(doc, page);
                        y = pageH - 40f;
                    }
                    cs.setNonStrokingColor(new Color(239, 246, 255));
                    cs.addRect(margin, y - boxH, contentW, boxH);
                    cs.fill();
                    cs.setStrokingColor(new Color(147, 197, 253));
                    cs.addRect(margin, y - boxH, contentW, boxH);
                    cs.stroke();

                    float iy = y - 16f;
                    for (String wl : wrappedInfo) {
                        drawText(cs, fontReg, 9.5f, new Color(15, 23, 42), margin + 10f, iy, wl);
                        iy -= 14f;
                    }
                    y -= (boxH + 14f);
                }

                // Table rendering with auto column widths & pagination
                if (!tableHeaders.isEmpty()) {
                    int cols = tableHeaders.size();
                    float[] colWidths = computeColumnWidths(cols, contentW, tableHeaders);

                    y = drawTableHeader(cs, fontBold, margin, y, colWidths, tableHeaders);

                    for (List<String> row : tableRows) {
                        List<List<String>> cellLines = new ArrayList<>();
                        int maxLines = 1;
                        for (int c = 0; c < cols; c++) {
                            String rawCell = c < row.size() ? row.get(c) : "";
                            List<String> wrapped = wrapText(fontReg, 8.4f, sanitizeForFont(fontReg, rawCell), colWidths[c] - 8f);
                            if (wrapped.isEmpty()) wrapped = List.of("");
                            cellLines.add(wrapped);
                            if (wrapped.size() > maxLines) maxLines = wrapped.size();
                        }
                        float rowH = maxLines * 11.5f + 8f;

                        if (y - rowH < bottomLimit) {
                            cs.close();
                            page = new PDPage(PDRectangle.A4);
                            doc.addPage(page);
                            cs = new PDPageContentStream(doc, page);
                            y = pageH - 40f;
                            y = drawTableHeader(cs, fontBold, margin, y, colWidths, tableHeaders);
                        }

                        drawTableRow(cs, fontReg, margin, y, rowH, colWidths, cellLines);
                        y -= rowH;
                    }
                }

                // Signature footer
                if (y - 75f < bottomLimit) {
                    cs.close();
                    page = new PDPage(PDRectangle.A4);
                    doc.addPage(page);
                    cs = new PDPageContentStream(doc, page);
                    y = pageH - 40f;
                }
                y -= 28f;
                drawText(cs, fontBold, 9.5f, new Color(15, 23, 42), margin + 45f, y, "NGƯỜI LẬP BÁO CÁO");
                drawText(cs, fontBold, 9.5f, new Color(15, 23, 42), margin + contentW - 185f, y, "PHÊ DUYỆT LÃNH ĐẠO / HR");
                drawText(cs, fontReg, 8.8f, new Color(71, 85, 105), margin + 35f, y - 42f,
                        sanitizeForFont(fontReg, "(" + exportedBy + ")"));
                drawText(cs, fontReg, 8.8f, new Color(71, 85, 105), margin + contentW - 175f, y - 42f, "(Ký và ghi rõ họ tên)");
            } finally {
                cs.close();
            }

            doc.save(out);
            return out.toByteArray();
        }
    }

    private float drawTableHeader(PDPageContentStream cs, PDType0Font fontBold,
                                  float x, float y, float[] colWidths, List<String> headers) throws IOException {
        List<List<String>> hdrLines = new ArrayList<>();
        int maxLines = 1;
        for (int c = 0; c < headers.size(); c++) {
            List<String> lines = wrapText(fontBold, 8.5f, sanitizeForFont(fontBold, headers.get(c)), colWidths[c] - 8f);
            if (lines.isEmpty()) lines = List.of("");
            hdrLines.add(lines);
            if (lines.size() > maxLines) maxLines = lines.size();
        }
        float rowH = maxLines * 11.5f + 9f;
        float curX = x;
        for (int c = 0; c < headers.size(); c++) {
            cs.setNonStrokingColor(new Color(219, 234, 254));
            cs.addRect(curX, y - rowH, colWidths[c], rowH);
            cs.fill();
            cs.setStrokingColor(new Color(148, 163, 184));
            cs.addRect(curX, y - rowH, colWidths[c], rowH);
            cs.stroke();

            float ly = y - 12.5f;
            for (String ln : hdrLines.get(c)) {
                drawText(cs, fontBold, 8.5f, new Color(30, 58, 138), curX + 4f, ly, ln);
                ly -= 11.5f;
            }
            curX += colWidths[c];
        }
        return y - rowH;
    }

    private void drawTableRow(PDPageContentStream cs, PDType0Font fontReg,
                              float x, float y, float rowH, float[] colWidths,
                              List<List<String>> cellLines) throws IOException {
        float curX = x;
        for (int c = 0; c < colWidths.length; c++) {
            cs.setStrokingColor(new Color(203, 213, 225));
            cs.addRect(curX, y - rowH, colWidths[c], rowH);
            cs.stroke();

            float ly = y - 12f;
            for (String ln : cellLines.get(c)) {
                drawText(cs, fontReg, 8.4f, new Color(15, 23, 42), curX + 4f, ly, ln);
                ly -= 11.5f;
            }
            curX += colWidths[c];
        }
    }

    private float[] computeColumnWidths(int cols, float totalW, List<String> headers) {
        float[] weights = new float[cols];
        float sum = 0f;
        for (int i = 0; i < cols; i++) {
            String h = headers.get(i).toLowerCase(Locale.ROOT);
            if (h.equals("stt") || h.startsWith("mã") || h.contains("sl") || h.contains("số lượng")) {
                weights[i] = 0.65f;
            } else if (h.contains("danh sách") || h.contains("tiêu chí") || h.contains("kết quả") || h.contains("thâm niên")) {
                weights[i] = 1.6f;
            } else {
                weights[i] = 1.0f;
            }
            sum += weights[i];
        }
        float[] widths = new float[cols];
        for (int i = 0; i < cols; i++) {
            widths[i] = totalW * (weights[i] / sum);
        }
        return widths;
    }

    private Map<String, Object> writePdfFile(Path dir, byte[] pdfBytes, String rawName, boolean appendTimestamp) throws IOException {
        if (pdfBytes == null || pdfBytes.length == 0) {
            throw new IllegalArgumentException("Nội dung file PDF trống!");
        }
        String sanitized = sanitizeFileName(rawName, appendTimestamp);
        Path target = dir.resolve(sanitized).normalize();
        if (!target.startsWith(dir)) {
            throw new SecurityException("Đường dẫn file không hợp lệ!");
        }
        Files.write(target, pdfBytes);

        Map<String, Object> res = new LinkedHashMap<>();
        res.put("success", true);
        res.put("fileName", sanitized);
        res.put("savedPath", target.toString());
        res.put("exportDir", exportDir.toString());
        res.put("importDir", importDir.toString());
        res.put("sizeBytes", pdfBytes.length);
        res.put("downloadUrl", "/api/pdf/export-files/" + sanitized);
        return res;
    }

    private Path resolveExistingPdf(Path baseDir, String rawFileName) throws IOException {
        if (rawFileName == null || rawFileName.isBlank()) {
            throw new IllegalArgumentException("Tên file PDF không được để trống!");
        }
        String cleanName = Paths.get(rawFileName.trim()).getFileName().toString();
        if (!cleanName.toLowerCase(Locale.ROOT).endsWith(".pdf")) {
            throw new IllegalArgumentException("Chỉ hỗ trợ định dạng .pdf!");
        }
        Path resolved = baseDir.resolve(cleanName).normalize();
        if (!resolved.startsWith(baseDir) || !Files.isRegularFile(resolved)) {
            throw new IOException("Không tìm thấy file '" + cleanName + "' trong " + baseDir);
        }
        return resolved;
    }

    private String sanitizeFileName(String rawName, boolean appendTimestamp) {
        String base = (rawName == null || rawName.isBlank()) ? "HRM_KPI_DSS_Report" : rawName.trim();
        base = Paths.get(base).getFileName().toString();
        if (base.toLowerCase(Locale.ROOT).endsWith(".pdf")) {
            base = base.substring(0, base.length() - 4);
        }
        base = base.replaceAll("[\\\\/:*?\"<>|\\s]+", "_").replaceAll("_+", "_");
        if (base.isBlank()) base = "HRM_KPI_DSS_Report";
        if (base.length() > 75) base = base.substring(0, 75);
        if (appendTimestamp) {
            base = base + "_" + LocalDateTime.now().format(FILE_TS_FMT);
        }
        return base + ".pdf";
    }

    private PDImageXObject tryLoadLogo(PDDocument doc) {
        try {
            ClassPathResource logoRes = new ClassPathResource("static/project_logo.png");
            if (logoRes.exists()) {
                try (InputStream is = logoRes.getInputStream()) {
                    return PDImageXObject.createFromByteArray(doc, is.readAllBytes(), "logo.png");
                }
            }
        } catch (Exception ignored) {
        }
        return null;
    }

    private void drawText(PDPageContentStream cs, PDType0Font font, float size, Color color,
                          float x, float y, String text) throws IOException {
        if (text == null || text.isEmpty()) return;
        cs.beginText();
        cs.setNonStrokingColor(color);
        cs.setFont(font, size);
        cs.newLineAtOffset(x, y);
        cs.showText(text);
        cs.endText();
    }

    private String sanitizeForFont(PDType0Font font, String input) {
        if (input == null) return "";
        String normalized = input
                .replace("✅", "[DAT]")
                .replace("⚠️", "[CANH BAO]")
                .replace("⚠", "[CANH BAO]")
                .replace("🚩", "[CO DO]")
                .replace("•", "-")
                .replace("×", "x")
                .replace("\r", " ")
                .replace("\n", " ");
        StringBuilder sb = new StringBuilder();
        int i = 0;
        while (i < normalized.length()) {
            int cp = normalized.codePointAt(i);
            i += Character.charCount(cp);
            if (cp < 32) continue;
            String ch = new String(Character.toChars(cp));
            try {
                font.encode(ch);
                sb.append(ch);
            } catch (IllegalArgumentException | IOException ignored) {
            }
        }
        return sb.toString().trim();
    }

    private List<String> wrapText(PDType0Font font, float fontSize, String text, float maxWidth) throws IOException {
        List<String> lines = new ArrayList<>();
        if (text == null || text.isBlank()) return lines;

        String[] words = text.trim().split("\\s+");
        StringBuilder current = new StringBuilder();
        for (String w : words) {
            String candidate = current.isEmpty() ? w : current + " " + w;
            float width = font.getStringWidth(candidate) / 1000f * fontSize;
            if (width <= maxWidth) {
                current.setLength(0);
                current.append(candidate);
            } else {
                if (!current.isEmpty()) {
                    lines.add(current.toString());
                    current.setLength(0);
                }
                if (font.getStringWidth(w) / 1000f * fontSize <= maxWidth) {
                    current.append(w);
                } else {
                    // Cắt chữ quá dài (email/URL/ID) theo ký tự để không tràn cột
                    StringBuilder part = new StringBuilder();
                    for (int i = 0; i < w.length(); i++) {
                        String next = part.toString() + w.charAt(i);
                        if (font.getStringWidth(next) / 1000f * fontSize > maxWidth && !part.isEmpty()) {
                            lines.add(part.toString());
                            part.setLength(0);
                        }
                        part.append(w.charAt(i));
                    }
                    current.append(part);
                }
            }
        }
        if (!current.isEmpty()) {
            lines.add(current.toString());
        }
        return lines;
    }

    private long getLastModifiedMillis(Path p) {
        try {
            return Files.getLastModifiedTime(p).toMillis();
        } catch (IOException e) {
            return 0L;
        }
    }

    private String asText(Object o, String def) {
        return (o == null || String.valueOf(o).isBlank()) ? def : String.valueOf(o).trim();
    }

    private List<String> toStringList(Object o) {
        List<String> res = new ArrayList<>();
        if (o instanceof List<?> raw) {
            for (Object item : raw) {
                if (item != null) res.add(String.valueOf(item));
            }
        }
        return res;
    }

    private List<List<String>> toTableRows(Object o) {
        List<List<String>> res = new ArrayList<>();
        if (o instanceof List<?> rawRows) {
            for (Object rowObj : rawRows) {
                if (rowObj instanceof List<?> rawCells) {
                    List<String> cells = new ArrayList<>();
                    for (Object c : rawCells) {
                        cells.add(c == null ? "" : String.valueOf(c));
                    }
                    res.add(cells);
                }
            }
        }
        return res;
    }
}
