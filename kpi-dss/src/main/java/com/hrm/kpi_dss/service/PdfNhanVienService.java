package com.hrm.kpi_dss.service;

import com.hrm.kpi_dss.entity.ChucVu;
import com.hrm.kpi_dss.entity.NhanVien;
import com.hrm.kpi_dss.entity.PhongBan;
import com.hrm.kpi_dss.entity.VaiTro;
import com.hrm.kpi_dss.repository.ChucVuRepository;
import com.hrm.kpi_dss.repository.NhanVienRepository;
import com.hrm.kpi_dss.repository.PhongBanRepository;
import com.hrm.kpi_dss.repository.VaiTroRepository;
import org.apache.pdfbox.Loader;
import org.apache.pdfbox.pdmodel.PDDocument;
import org.apache.pdfbox.pdmodel.PDPage;
import org.apache.pdfbox.pdmodel.PDPageContentStream;
import org.apache.pdfbox.pdmodel.common.PDRectangle;
import org.apache.pdfbox.pdmodel.font.PDType0Font;
import org.apache.pdfbox.text.PDFTextStripper;
import org.springframework.core.io.ClassPathResource;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.awt.Color;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.InputStream;
import java.text.Normalizer;
import java.time.LocalDate;
import java.util.*;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

@Service
public class PdfNhanVienService {

    private final NhanVienRepository nhanVienRepository;
    private final PhongBanRepository phongBanRepository;
    private final ChucVuRepository chucVuRepository;
    private final VaiTroRepository vaiTroRepository;

    private static final Pattern EMAIL_PATTERN =
            Pattern.compile("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}");
    private static final Pattern PHONE_PATTERN =
            Pattern.compile("(?:0|\\+84)[0-9.\\s-]{8,14}");

    public PdfNhanVienService(NhanVienRepository nhanVienRepository,
                              PhongBanRepository phongBanRepository,
                              ChucVuRepository chucVuRepository,
                              VaiTroRepository vaiTroRepository) {
        this.nhanVienRepository = nhanVienRepository;
        this.phongBanRepository = phongBanRepository;
        this.chucVuRepository = chucVuRepository;
        this.vaiTroRepository = vaiTroRepository;
    }

    /**
     * Tạo file PDF mẫu chứa 3 hồ sơ nhân viên chuẩn để Admin tải xuống hoặc test nhập PDF.
     */
    public byte[] generateSampleEmployeePdf() throws Exception {
        try (PDDocument doc = new PDDocument(); ByteArrayOutputStream out = new ByteArrayOutputStream()) {
            PDType0Font fontRegular = loadFont(doc, "fonts/arial.ttf", "C:/Windows/Fonts/arial.ttf");
            PDType0Font fontBold = loadFont(doc, "fonts/arialbd.ttf", "C:/Windows/Fonts/arialbd.ttf");

            PDPage page = new PDPage(PDRectangle.A4);
            doc.addPage(page);

            try (PDPageContentStream cs = new PDPageContentStream(doc, page)) {
                float pageW = page.getMediaBox().getWidth();
                float margin = 45f;
                float y = page.getMediaBox().getHeight() - 50f;

                // Header banner
                cs.setNonStrokingColor(new Color(30, 58, 138));
                cs.addRect(margin, y - 42, pageW - 2 * margin, 52);
                cs.fill();

                cs.beginText();
                cs.setNonStrokingColor(Color.WHITE);
                cs.setFont(fontBold, 14);
                cs.newLineAtOffset(margin + 14, y - 12);
                cs.showText("HỆ THỐNG HRM KPI DSS - MẪU NHẬP HỒ SƠ NHÂN VIÊN (PDF)");
                cs.endText();

                cs.beginText();
                cs.setNonStrokingColor(new Color(219, 234, 254));
                cs.setFont(fontRegular, 9.5f);
                cs.newLineAtOffset(margin + 14, y - 30);
                cs.showText("Dành cho Quản trị viên (ADMIN) • Tải lên tại mục Quản lý Nhân sự -> Nhập Từ PDF");
                cs.endText();

                y -= 60f;

                List<Map<String, String>> samples = List.of(
                        orderedSample("HỒ SƠ NHÂN VIÊN #1",
                                "Nguyễn Minh Hoàng", "nvh_pdf01", "hoang.nguyen.pdf@company.com", "0912345601",
                                "Nam", "28", "Độc thân", "Khối Công nghệ thông tin", "Senior Dev", "Nhân viên",
                                "3", "5", "7"),
                        orderedSample("HỒ SƠ NHÂN VIÊN #2",
                                "Trần Ngọc Khánh Vy", "nvv_pdf02", "vy.tran.pdf@company.com", "0912345602",
                                "Nữ", "25", "Độc thân", "Khối Bán hàng & Marketing", "Chuyên viên Marketing", "Nhân viên",
                                "2", "3", "6"),
                        orderedSample("HỒ SƠ NHÂN VIÊN #3",
                                "Lê Quốc Bảo", "nvb_pdf03", "bao.le.pdf@company.com", "0912345603",
                                "Nam", "32", "Đã kết hôn", "Khối Nhân sự", "Chuyên viên HR", "Nhân viên",
                                "4", "8", "10")
                );

                for (Map<String, String> emp : samples) {
                    float boxHeight = 204f;
                    cs.setNonStrokingColor(new Color(248, 250, 252));
                    cs.addRect(margin, y - boxHeight, pageW - 2 * margin, boxHeight);
                    cs.fill();

                    cs.setStrokingColor(new Color(203, 213, 225));
                    cs.addRect(margin, y - boxHeight, pageW - 2 * margin, boxHeight);
                    cs.stroke();

                    float curY = y - 16f;
                    cs.beginText();
                    cs.setNonStrokingColor(new Color(37, 99, 235));
                    cs.setFont(fontBold, 11);
                    cs.newLineAtOffset(margin + 12, curY);
                    cs.showText(emp.get("_title"));
                    cs.endText();

                    curY -= 17f;
                    for (Map.Entry<String, String> entry : emp.entrySet()) {
                        if ("_title".equals(entry.getKey())) continue;
                        cs.beginText();
                        cs.setNonStrokingColor(new Color(15, 23, 42));
                        cs.setFont(fontRegular, 9.5f);
                        cs.newLineAtOffset(margin + 14, curY);
                        cs.showText(entry.getKey() + ": " + entry.getValue());
                        cs.endText();
                        curY -= 13f;
                    }
                    y -= (boxHeight + 10f);
                }
            }

            doc.save(out);
            return out.toByteArray();
        }
    }

    /**
     * Đọc file PDF do Admin tải lên và phân tích thành danh sách hồ sơ để Preview trước khi lưu DB.
     */
    public Map<String, Object> previewPdfEmployees(byte[] pdfBytes, String fileName) throws Exception {
        String extractedText;
        try (PDDocument doc = Loader.loadPDF(pdfBytes)) {
            PDFTextStripper stripper = new PDFTextStripper();
            stripper.setSortByPosition(true);
            extractedText = stripper.getText(doc);
        }

        List<Map<String, Object>> parsedList = parseEmployeesFromText(extractedText);

        // Kiểm tra trùng với DB hiện tại
        for (Map<String, Object> item : parsedList) {
            String username = String.valueOf(item.getOrDefault("tenDangNhap", ""));
            String email = String.valueOf(item.getOrDefault("email", ""));
            Optional<NhanVien> existing = nhanVienRepository.findByTenDangNhap(username);
            if (existing.isEmpty() && !email.isBlank()) {
                existing = nhanVienRepository.findByEmail(email);
            }
            item.put("importAction", existing.isPresent() ? "UPDATE" : "NEW");
            item.put("existingId", existing.map(NhanVien::getIdNhanVien).orElse(null));
        }

        Map<String, Object> result = new HashMap<>();
        result.put("success", true);
        result.put("fileName", fileName);
        result.put("totalParsed", parsedList.size());
        result.put("rawTextPreview", extractedText.length() > 1500 ? extractedText.substring(0, 1500) + "..." : extractedText);
        result.put("employees", parsedList);
        return result;
    }

    /**
     * Xác nhận lưu danh sách hồ sơ nhân viên từ PDF vào SQL Server.
     */
    @Transactional
    public Map<String, Object> saveImportedEmployees(List<Map<String, Object>> records) {
        List<PhongBan> allDepts = phongBanRepository.findAll();
        List<ChucVu> allPositions = chucVuRepository.findAll();
        List<VaiTro> allRoles = vaiTroRepository.findAll();

        int inserted = 0;
        int updated = 0;
        List<NhanVien> savedEntities = new ArrayList<>();

        for (Map<String, Object> rec : records) {
            String hoTen = truncate(asStr(rec.get("hoTen"), "Nhân viên mới"), 100);
            if (hoTen.isBlank()) continue;

            String email = truncate(asStr(rec.get("email"), ""), 100);
            String username = truncate(asStr(rec.get("tenDangNhap"), ""), 50);

            if (username.isBlank()) {
                username = generateUsername(hoTen, email);
            }
            if (email.isBlank()) {
                email = username + "@company.com";
            }

            Optional<NhanVien> existingOpt = nhanVienRepository.findByTenDangNhap(username);
            if (existingOpt.isEmpty()) {
                existingOpt = nhanVienRepository.findByEmail(email);
            }

            NhanVien nv = existingOpt.orElseGet(NhanVien::new);
            boolean isUpdate = existingOpt.isPresent();

            if (!isUpdate) {
                nv.setTenDangNhap(ensureUniqueUsername(username));
                nv.setEmail(ensureUniqueEmail(email));
                nv.setMatKhau("123456");
            } else {
                // Giữ nguyên username/email unique đang tồn tại nếu bị trùng ở bản ghi khác
                if (nv.getTenDangNhap() == null || nv.getTenDangNhap().isBlank()) {
                    nv.setTenDangNhap(ensureUniqueUsername(username));
                }
                if (nv.getEmail() == null || nv.getEmail().isBlank()) {
                    nv.setEmail(ensureUniqueEmail(email));
                }
            }

            nv.setHoTen(hoTen);
            nv.setSoDienThoai(truncate(asStr(rec.get("soDienThoai"), "0900000000"), 20));
            String gender = asStr(rec.get("gioiTinh"), "Nam");
            nv.setGioiTinh(normalizeKey(gender).contains("nu") ? "Nữ" : "Nam");
            nv.setTuoi(clampInt(asInt(rec.get("tuoi"), 26), 18, 65));
            nv.setTinhTrangHonNhan(truncate(asStr(rec.get("tinhTrangHonNhan"), "Độc thân"), 20));
            nv.setTrinhDoHocVan(clampInt(asInt(rec.get("trinhDoHocVan"), 3), 1, 5));
            nv.setKhoangCachDiLam(clampInt(asInt(rec.get("khoangCachDiLam"), 8), 1, 100));

            int namCongTy = clampInt(asInt(rec.get("namTaiCongTy"), 1), 0, 40);
            int kinhNghiem = clampInt(asInt(rec.get("tongNamKinhNghiem"), Math.max(namCongTy, 1)), 0, 45);
            nv.setNamTaiCongTy(namCongTy);
            nv.setTongNamKinhNghiem(kinhNghiem);
            nv.setNamCungChucVu(Math.min(namCongTy, 5));
            nv.setNamTuKhiThangChuc(Math.min(namCongTy, 3));
            nv.setNamVoiQuanLyHienTai(Math.min(namCongTy, 5));
            if (nv.getNgayVaoLam() == null) {
                nv.setNgayVaoLam(LocalDate.now().minusYears(namCongTy));
            }
            nv.setTrangThaiHoatDong(true);

            String deptText = asStr(rec.get("tenPhongBan"), "");
            String posText = asStr(rec.get("tenChucVu"), "");
            String roleText = asStr(rec.get("tenVaiTro"), "");

            nv.setIdPhongBan(resolvePhongBanId(deptText, asIntNullable(rec.get("idPhongBan")), allDepts));
            nv.setIdChucVu(resolveChucVuId(posText, asIntNullable(rec.get("idChucVu")), allPositions));
            nv.setIdVaiTro(resolveVaiTroId(roleText, asIntNullable(rec.get("idVaiTro")), allRoles));

            savedEntities.add(nhanVienRepository.save(nv));
            if (isUpdate) updated++;
            else inserted++;
        }

        Map<String, Object> res = new HashMap<>();
        res.put("success", true);
        res.put("insertedCount", inserted);
        res.put("updatedCount", updated);
        res.put("totalSaved", savedEntities.size());
        res.put("message", String.format("Đã nhập thành công %d nhân sự mới và cập nhật %d hồ sơ từ PDF!", inserted, updated));
        res.put("savedEmployees", savedEntities);
        return res;
    }

    private List<Map<String, Object>> parseEmployeesFromText(String rawText) {
        List<Map<String, Object>> list = new ArrayList<>();
        if (rawText == null || rawText.isBlank()) return list;

        String[] lines = rawText.replace("\r\n", "\n").replace("\r", "\n").split("\n");
        Map<String, Object> current = new LinkedHashMap<>();

        for (String rawLine : lines) {
            String line = rawLine.trim();
            if (line.isEmpty()) continue;

            String normLine = normalizeKey(line);
            if (normLine.startsWith("ho so nhan vien") || normLine.startsWith("nhan vien #") || line.startsWith("---")) {
                if (hasMinimumIdentity(current)) {
                    list.add(finalizeParsedEmployee(current));
                    current = new LinkedHashMap<>();
                }
                continue;
            }

            int colonIdx = line.indexOf(':');
            if (colonIdx > 0 && colonIdx < 45) {
                String rawKey = line.substring(0, colonIdx).trim();
                String val = line.substring(colonIdx + 1).trim();
                String key = normalizeKey(rawKey);

                if (isNameKey(key) && current.containsKey("hoTen")) {
                    list.add(finalizeParsedEmployee(current));
                    current = new LinkedHashMap<>();
                }
                mapKeyValueField(current, key, val);
                continue;
            }

            // Hỗ trợ dòng dạng bảng ngăn cách bởi | hoặc tab (hoặc chứa email)
            if (line.contains("|") || line.contains("\t")) {
                String[] cols = line.split("\\s*[|\\t]\\s*");
                if (cols.length >= 2) {
                    Map<String, Object> rowMap = parseDelimitedRow(cols);
                    if (hasMinimumIdentity(rowMap)) {
                        list.add(finalizeParsedEmployee(rowMap));
                    }
                }
            }
        }

        if (hasMinimumIdentity(current)) {
            list.add(finalizeParsedEmployee(current));
        }

        // Fallback nếu PDF kiểu văn bản tự do có email nhưng không đúng Key: Value
        if (list.isEmpty()) {
            for (String rawLine : lines) {
                Matcher em = EMAIL_PATTERN.matcher(rawLine);
                if (em.find()) {
                    Map<String, Object> rowMap = new LinkedHashMap<>();
                    String email = em.group();
                    String beforeEmail = rawLine.substring(0, em.start()).replaceAll("[|\\-,]+$", "").trim();
                    if (!beforeEmail.isBlank()) {
                        rowMap.put("hoTen", beforeEmail);
                    }
                    rowMap.put("email", email);
                    Matcher ph = PHONE_PATTERN.matcher(rawLine);
                    if (ph.find()) rowMap.put("soDienThoai", ph.group().replaceAll("\\s+", ""));
                    list.add(finalizeParsedEmployee(rowMap));
                }
            }
        }

        return list;
    }

    private Map<String, Object> parseDelimitedRow(String[] cols) {
        Map<String, Object> row = new LinkedHashMap<>();
        for (String c : cols) {
            String col = c.trim();
            if (col.isEmpty()) continue;
            String norm = normalizeKey(col);
            if (norm.equals("ho ten") || norm.equals("ho & ten") || norm.equals("email") || norm.equals("ma nv")) {
                return new LinkedHashMap<>();
            }
            if (EMAIL_PATTERN.matcher(col).matches()) {
                row.put("email", col);
            } else if (PHONE_PATTERN.matcher(col).matches()) {
                row.put("soDienThoai", col.replaceAll("\\s+", ""));
            } else if (norm.equals("nam") || norm.equals("nu")) {
                row.put("gioiTinh", norm.equals("nu") ? "Nữ" : "Nam");
            } else if (norm.matches("\\d{1,2}\\s*km")) {
                row.put("khoangCachDiLam", extractFirstInt(norm, 8));
            } else if (norm.matches("\\d{1,2}") && !row.containsKey("tuoi")) {
                int age = Integer.parseInt(norm);
                if (age >= 18 && age <= 65) row.put("tuoi", age);
            } else if (!row.containsKey("hoTen") && !norm.startsWith("#") && col.length() >= 3) {
                row.put("hoTen", col);
            } else if (norm.contains("cntt") || norm.contains("cong nghe") || norm.contains("kinh doanh") || norm.contains("marketing") || norm.contains("nhan su") || norm.contains("khoi")) {
                row.put("tenPhongBan", col);
            } else if (!row.containsKey("tenChucVu") && col.length() >= 3) {
                row.put("tenChucVu", col);
            }
        }
        return row;
    }

    private void mapKeyValueField(Map<String, Object> map, String key, String val) {
        if (val.isEmpty()) return;
        if (isNameKey(key)) {
            map.put("hoTen", val);
        } else if (key.contains("dang nhap") || key.contains("username") || key.contains("tai khoan")) {
            map.put("tenDangNhap", val);
        } else if (key.contains("email") || key.contains("thu dien tu")) {
            Matcher m = EMAIL_PATTERN.matcher(val);
            map.put("email", m.find() ? m.group() : val);
        } else if (key.contains("dien thoai") || key.equals("sdt") || key.contains("phone")) {
            map.put("soDienThoai", val.replaceAll("[^0-9+]", ""));
        } else if (key.contains("gioi tinh") || key.contains("gender")) {
            map.put("gioiTinh", normalizeKey(val).contains("nu") ? "Nữ" : "Nam");
        } else if (key.contains("tuoi") || key.equals("age")) {
            map.put("tuoi", extractFirstInt(val, 26));
        } else if (key.contains("hon nhan")) {
            map.put("tinhTrangHonNhan", val);
        } else if (key.contains("hoc van") || key.contains("trinh do")) {
            map.put("trinhDoHocVan", extractFirstInt(val, 3));
        } else if (key.contains("phong ban") || key.contains("bo phan")) {
            map.put("tenPhongBan", val);
        } else if (key.contains("chuc vu") || key.contains("vi tri")) {
            map.put("tenChucVu", val);
        } else if (key.contains("vai tro") || key.contains("quyen")) {
            map.put("tenVaiTro", val);
        } else if (key.contains("tham nien") || key.contains("tai cong ty")) {
            map.put("namTaiCongTy", extractFirstInt(val, 1));
        } else if (key.contains("kinh nghiem")) {
            map.put("tongNamKinhNghiem", extractFirstInt(val, 2));
        } else if (key.contains("khoang cach")) {
            map.put("khoangCachDiLam", extractFirstInt(val, 8));
        }
    }

    private boolean isNameKey(String key) {
        return key.equals("ho ten") || key.equals("ho va ten") || key.equals("ho & ten") || key.contains("full name");
    }

    private boolean hasMinimumIdentity(Map<String, Object> map) {
        return map.containsKey("hoTen") || map.containsKey("email");
    }

    private Map<String, Object> finalizeParsedEmployee(Map<String, Object> raw) {
        Map<String, Object> clean = new LinkedHashMap<>();
        String hoTen = asStr(raw.get("hoTen"), "");
        String email = asStr(raw.get("email"), "");
        String username = asStr(raw.get("tenDangNhap"), "");

        if (hoTen.isBlank() && !email.isBlank()) {
            hoTen = email.substring(0, email.indexOf('@'));
        }
        if (username.isBlank()) {
            username = generateUsername(hoTen, email);
        }
        if (email.isBlank()) {
            email = username + "@company.com";
        }

        clean.put("hoTen", hoTen);
        clean.put("tenDangNhap", username);
        clean.put("email", email);
        clean.put("soDienThoai", asStr(raw.get("soDienThoai"), "0901234567"));
        clean.put("gioiTinh", asStr(raw.get("gioiTinh"), "Nam"));
        clean.put("tuoi", asInt(raw.get("tuoi"), 26));
        clean.put("tinhTrangHonNhan", asStr(raw.get("tinhTrangHonNhan"), "Độc thân"));
        clean.put("trinhDoHocVan", asInt(raw.get("trinhDoHocVan"), 3));
        clean.put("tenPhongBan", asStr(raw.get("tenPhongBan"), "Khối Công nghệ thông tin"));
        clean.put("tenChucVu", asStr(raw.get("tenChucVu"), "Lập trình viên"));
        clean.put("tenVaiTro", asStr(raw.get("tenVaiTro"), "Nhân viên"));
        clean.put("namTaiCongTy", asInt(raw.get("namTaiCongTy"), 1));
        clean.put("tongNamKinhNghiem", asInt(raw.get("tongNamKinhNghiem"), 2));
        clean.put("khoangCachDiLam", asInt(raw.get("khoangCachDiLam"), 8));
        return clean;
    }

    private Integer resolvePhongBanId(String text, Integer explicitId, List<PhongBan> list) {
        if (explicitId != null && list.stream().anyMatch(p -> explicitId.equals(p.getIdPhongBan()))) {
            return explicitId;
        }
        String norm = normalizeKey(text);
        if (!norm.isBlank()) {
            for (PhongBan p : list) {
                String pn = normalizeKey(p.getTenPhongBan());
                if (pn.contains(norm) || norm.contains(pn)) return p.getIdPhongBan();
            }
            if (norm.contains("kinh doanh") || norm.contains("marketing") || norm.contains("sales") || norm.contains("ban hang")) {
                return findIdByKeyword(list, "kinh doanh", "marketing", "ban hang");
            }
            if (norm.contains("nhan su") || norm.contains("hr")) {
                return findIdByKeyword(list, "nhan su", "hr", "hanh chinh");
            }
        }
        return list.isEmpty() ? 1 : list.get(0).getIdPhongBan();
    }

    private Integer findIdByKeyword(List<PhongBan> list, String... keywords) {
        for (PhongBan p : list) {
            String pn = normalizeKey(p.getTenPhongBan());
            for (String kw : keywords) {
                if (pn.contains(kw)) return p.getIdPhongBan();
            }
        }
        return list.isEmpty() ? 1 : list.get(0).getIdPhongBan();
    }

    private Integer resolveChucVuId(String text, Integer explicitId, List<ChucVu> list) {
        if (explicitId != null && list.stream().anyMatch(c -> explicitId.equals(c.getIdChucVu()))) {
            return explicitId;
        }
        String norm = normalizeKey(text);
        if (!norm.isBlank()) {
            for (ChucVu c : list) {
                String cn = normalizeKey(c.getTenChucVu());
                if (cn.contains(norm) || norm.contains(cn)) return c.getIdChucVu();
            }
            if (norm.contains("truong phong") || norm.contains("quan ly")) {
                return list.stream().filter(c -> normalizeKey(c.getTenChucVu()).contains("truong"))
                        .map(ChucVu::getIdChucVu).findFirst().orElse(list.isEmpty() ? 1 : list.get(0).getIdChucVu());
            }
        }
        if (list.size() > 1) return list.get(1).getIdChucVu();
        return list.isEmpty() ? 2 : list.get(0).getIdChucVu();
    }

    private Integer resolveVaiTroId(String text, Integer explicitId, List<VaiTro> list) {
        if (explicitId != null && list.stream().anyMatch(v -> explicitId.equals(v.getIdVaiTro()))) {
            return explicitId;
        }
        String norm = normalizeKey(text);
        if (!norm.isBlank()) {
            for (VaiTro v : list) {
                String vn = normalizeKey(v.getTenVaiTro());
                if (vn.contains(norm) || norm.contains(vn)) return v.getIdVaiTro();
            }
        }
        // Mặc định vai trò Nhân viên (ưu tiên tên chứa "nhan vien" hoặc ID lớn nhất trong bảng vai_tro)
        return list.stream()
                .filter(v -> normalizeKey(v.getTenVaiTro()).contains("nhan vien"))
                .map(VaiTro::getIdVaiTro)
                .findFirst()
                .orElse(list.isEmpty() ? 3 : list.get(list.size() - 1).getIdVaiTro());
    }

    public static PDType0Font loadFont(PDDocument doc, String classpath, String fallbackWinPath) throws Exception {
        try {
            ClassPathResource res = new ClassPathResource(classpath);
            if (res.exists()) {
                try (InputStream is = res.getInputStream()) {
                    return PDType0Font.load(doc, is);
                }
            }
        } catch (Exception ignored) {
        }
        return PDType0Font.load(doc, new File(fallbackWinPath));
    }

    private Map<String, String> orderedSample(String title, String hoTen, String username, String email,
                                              String phone, String gender, String age, String marital,
                                              String dept, String pos, String role,
                                              String companyYears, String expYears, String distance) {
        Map<String, String> m = new LinkedHashMap<>();
        m.put("_title", title);
        m.put("Họ tên", hoTen);
        m.put("Tên đăng nhập", username);
        m.put("Email", email);
        m.put("Số điện thoại", phone);
        m.put("Giới tính", gender);
        m.put("Tuổi", age);
        m.put("Tình trạng hôn nhân", marital);
        m.put("Phòng ban", dept);
        m.put("Chức vụ", pos);
        m.put("Vai trò", role);
        m.put("Thâm niên (năm)", companyYears);
        m.put("Kinh nghiệm (năm)", expYears);
        m.put("Khoảng cách đi làm (km)", distance);
        return m;
    }

    private String generateUsername(String hoTen, String email) {
        if (email != null && email.contains("@")) {
            String prefix = email.substring(0, email.indexOf('@')).replaceAll("[^a-zA-Z0-9._-]", "").toLowerCase();
            if (!prefix.isBlank()) return truncate(prefix, 40);
        }
        String slug = normalizeKey(hoTen).replaceAll("[^a-z0-9]", "");
        if (slug.isBlank()) slug = "nv" + (System.currentTimeMillis() % 10000);
        return truncate(slug, 40);
    }

    private String ensureUniqueUsername(String base) {
        String candidate = truncate(base, 45);
        int idx = 1;
        while (nhanVienRepository.findByTenDangNhap(candidate).isPresent()) {
            candidate = truncate(base, 40) + "_" + idx++;
        }
        return candidate;
    }

    private String ensureUniqueEmail(String base) {
        String candidate = truncate(base, 95);
        int idx = 1;
        int at = base.indexOf('@');
        while (nhanVienRepository.findByEmail(candidate).isPresent() && at > 0) {
            candidate = truncate(base.substring(0, at), 60) + "+" + idx++ + base.substring(at);
        }
        return candidate;
    }

    private String normalizeKey(String s) {
        if (s == null) return "";
        String n = Normalizer.normalize(s, Normalizer.Form.NFD).replaceAll("\\p{M}", "");
        return n.replace('đ', 'd').replace('Đ', 'D').toLowerCase().trim();
    }

    private int extractFirstInt(String s, int def) {
        Matcher m = Pattern.compile("\\d+").matcher(s == null ? "" : s);
        if (m.find()) {
            try {
                return Integer.parseInt(m.group());
            } catch (NumberFormatException ignored) {
            }
        }
        return def;
    }

    private String asStr(Object o, String def) {
        return o == null ? def : String.valueOf(o).trim();
    }

    private int asInt(Object o, int def) {
        if (o instanceof Number n) return n.intValue();
        return extractFirstInt(o == null ? "" : String.valueOf(o), def);
    }

    private Integer asIntNullable(Object o) {
        if (o instanceof Number n) return n.intValue();
        return null;
    }

    private int clampInt(int v, int min, int max) {
        return Math.max(min, Math.min(max, v));
    }

    private String truncate(String s, int maxLen) {
        if (s == null) return "";
        return s.length() <= maxLen ? s : s.substring(0, maxLen);
    }
}
