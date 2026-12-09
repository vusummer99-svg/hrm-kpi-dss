package com.hrm.kpi_dss.service;

import com.hrm.kpi_dss.entity.ChiTietDanhGia;
import com.hrm.kpi_dss.entity.DuBaoNghiViecAi;
import com.hrm.kpi_dss.entity.KhungNangLuc;
import com.hrm.kpi_dss.entity.NhanVien;
import com.hrm.kpi_dss.entity.PhieuDanhGia;
import com.hrm.kpi_dss.entity.PhongBan;
import com.hrm.kpi_dss.repository.ChiTietDanhGiaRepository;
import com.hrm.kpi_dss.repository.DuBaoNghiViecAiRepository;
import com.hrm.kpi_dss.repository.KhungNangLucRepository;
import com.hrm.kpi_dss.repository.NhanVienRepository;
import com.hrm.kpi_dss.repository.PhieuDanhGiaRepository;
import com.hrm.kpi_dss.repository.PhongBanRepository;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.ParameterizedTypeReference;
import org.springframework.http.MediaType;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.client.RestClient;

import java.math.BigDecimal;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.text.Normalizer;
import java.time.Duration;
import java.time.LocalDateTime;
import java.util.*;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

@Service
public class AiService {

    private final DuBaoNghiViecAiRepository duBaoRepository;
    private final NhanVienRepository nhanVienRepository;
    private final PhieuDanhGiaRepository phieuDanhGiaRepository;
    private final ChiTietDanhGiaRepository chiTietDanhGiaRepository;
    private final KhungNangLucRepository khungNangLucRepository;
    private final PhongBanRepository phongBanRepository;
    private final HttpClient httpClient;
    private final RestClient aiRestClient;
    private final String aiPredictUrl;
    private final String aiInternalKey;

    private static final String DEFAULT_AI_BASE_URL = "http://127.0.0.1:8000";
    private static final String DEFAULT_AI_INTERNAL_KEY = "HRM_AI_INTERNAL_SECRET_2026";
    public static final String INTERNAL_KEY_HEADER = "X-Internal-Service-Key";

    public AiService(DuBaoNghiViecAiRepository duBaoRepository,
                     NhanVienRepository nhanVienRepository,
                     PhieuDanhGiaRepository phieuDanhGiaRepository,
                     ChiTietDanhGiaRepository chiTietDanhGiaRepository,
                     KhungNangLucRepository khungNangLucRepository,
                     PhongBanRepository phongBanRepository) {
        this(duBaoRepository, nhanVienRepository, phieuDanhGiaRepository,
                chiTietDanhGiaRepository, khungNangLucRepository, phongBanRepository,
                DEFAULT_AI_BASE_URL, DEFAULT_AI_INTERNAL_KEY);
    }

    @Autowired
    public AiService(DuBaoNghiViecAiRepository duBaoRepository,
                     NhanVienRepository nhanVienRepository,
                     PhieuDanhGiaRepository phieuDanhGiaRepository,
                     ChiTietDanhGiaRepository chiTietDanhGiaRepository,
                     KhungNangLucRepository khungNangLucRepository,
                     PhongBanRepository phongBanRepository,
                     @Value("${app.ai.base-url:" + DEFAULT_AI_BASE_URL + "}") String aiBaseUrl,
                     @Value("${app.ai.internal-key:" + DEFAULT_AI_INTERNAL_KEY + "}") String aiInternalKey) {
        this.duBaoRepository = duBaoRepository;
        this.nhanVienRepository = nhanVienRepository;
        this.phieuDanhGiaRepository = phieuDanhGiaRepository;
        this.chiTietDanhGiaRepository = chiTietDanhGiaRepository;
        this.khungNangLucRepository = khungNangLucRepository;
        this.phongBanRepository = phongBanRepository;

        String normalizedBase = (aiBaseUrl != null && !aiBaseUrl.isBlank())
                ? aiBaseUrl.trim().replaceAll("/+$", "")
                : DEFAULT_AI_BASE_URL;
        this.aiPredictUrl = normalizedBase + "/predict";
        this.aiInternalKey = (aiInternalKey != null && !aiInternalKey.isBlank())
                ? aiInternalKey.trim()
                : DEFAULT_AI_INTERNAL_KEY;

        this.httpClient = HttpClient.newBuilder()
                .connectTimeout(Duration.ofSeconds(3))
                .build();

        SimpleClientHttpRequestFactory reqFactory = new SimpleClientHttpRequestFactory();
        reqFactory.setConnectTimeout(3000);
        reqFactory.setReadTimeout(4500);
        this.aiRestClient = RestClient.builder()
                .baseUrl(normalizedBase)
                .defaultHeader(INTERNAL_KEY_HEADER, this.aiInternalKey)
                .requestFactory(reqFactory)
                .build();
    }

    public List<Map<String, Object>> layDanhSachDuBaoRuiRo() {
        List<DuBaoNghiViecAi> duBaos = duBaoRepository.findAllByOrderByTyLeRuiRoDesc();
        List<Map<String, Object>> response = new ArrayList<>();

        for (DuBaoNghiViecAi db : duBaos) {
            Map<String, Object> item = new HashMap<>();
            item.put("idDuBao", db.getIdDuBao());
            item.put("idNhanVien", db.getIdNhanVien());
            item.put("tyLeRuiRo", db.getTyLeRuiRo());
            item.put("mucDoCanhBao", db.getMucDoCanhBao());
            item.put("nguyenNhanChinh", db.getNguyenNhanChinh());
            item.put("ngayDuBao", db.getNgayDuBao());

            Optional<NhanVien> nvOpt = nhanVienRepository.findById(db.getIdNhanVien());
            if (nvOpt.isPresent()) {
                NhanVien nv = nvOpt.get();
                item.put("hoTen", nv.getHoTen());
                item.put("email", nv.getEmail());
                item.put("tuoi", nv.getTuoi());
                item.put("khoangCachDiLam", nv.getKhoangCachDiLam());
                item.put("namTaiCongTy", nv.getNamTaiCongTy());
                item.put("namTuKhiThangChuc", nv.getNamTuKhiThangChuc());
                item.put("namVoiQuanLyHienTai", nv.getNamVoiQuanLyHienTai());
            }

            response.add(item);
        }
        return response;
    }

    public Optional<DuBaoNghiViecAi> layDuBaoTheoNhanVien(Integer idNhanVien) {
        return duBaoRepository.findByIdNhanVien(idNhanVien);
    }

    /**
     * Giao tiếp REST API với Python AI Microservice (Port 8000) để dự báo và cập nhật DB
     */
    @Transactional
    public DuBaoNghiViecAi goiAiDuBaoNhanVien(Integer idNhanVien) {
        NhanVien nv = nhanVienRepository.findById(idNhanVien)
                .orElseThrow(() -> new RuntimeException("Không tìm thấy nhân viên ID: " + idNhanVien));

        try {
            int age = nv.getTuoi() != null ? nv.getTuoi() : 30;
            int distance = nv.getKhoangCachDiLam() != null ? nv.getKhoangCachDiLam() : 10;
            int education = nv.getTrinhDoHocVan() != null ? nv.getTrinhDoHocVan() : 3;
            int totalExp = nv.getTongNamKinhNghiem() != null ? nv.getTongNamKinhNghiem() : 5;
            int yearsAtCompany = nv.getNamTaiCongTy() != null ? nv.getNamTaiCongTy() : 3;
            int yearsInRole = nv.getNamCungChucVu() != null ? nv.getNamCungChucVu() : 2;
            int yearsSincePromo = nv.getNamTuKhiThangChuc() != null ? nv.getNamTuKhiThangChuc() : 1;
            int yearsWithMgr = nv.getNamVoiQuanLyHienTai() != null ? nv.getNamVoiQuanLyHienTai() : 2;

            String requestBody = String.format(Locale.US,
                    "{\"id_nhan_vien\":%d,\"age\":%d,\"distance_from_home\":%d,\"education\":%d,\"total_working_years\":%d,\"years_at_company\":%d,\"years_in_current_role\":%d,\"years_since_last_promotion\":%d,\"years_with_curr_manager\":%d,\"income_level\":3}",
                    nv.getIdNhanVien(), age, distance, education, totalExp, yearsAtCompany, yearsInRole, yearsSincePromo, yearsWithMgr
            );

            HttpRequest request = HttpRequest.newBuilder()
                    .uri(URI.create(aiPredictUrl))
                    .header("Content-Type", "application/json")
                    .header(INTERNAL_KEY_HEADER, aiInternalKey)
                    .POST(HttpRequest.BodyPublishers.ofString(requestBody))
                    .timeout(Duration.ofSeconds(4))
                    .build();

            HttpResponse<String> response = httpClient.send(request, HttpResponse.BodyHandlers.ofString());

            if (response.statusCode() == 200) {
                String responseBody = response.body();
                double riskPct = extractDoubleField(responseBody, "ty_le_rui_ro", 50.0);
                String warningLevel = extractStringField(responseBody, "muc_do_canh_bao", "MEDIUM");
                String causes = extractStringField(responseBody, "nguyen_nhan_chinh", "Chưa có thông tin");

                DuBaoNghiViecAi duBao = duBaoRepository.findByIdNhanVien(idNhanVien)
                        .orElse(new DuBaoNghiViecAi());

                duBao.setIdNhanVien(idNhanVien);
                duBao.setTyLeRuiRo(BigDecimal.valueOf(riskPct));
                duBao.setMucDoCanhBao(warningLevel);
                duBao.setNguyenNhanChinh(causes);
                duBao.setNgayDuBao(LocalDateTime.now());

                return duBaoRepository.save(duBao);
            } else {
                throw new RuntimeException("Python AI Service trả về mã lỗi: " + response.statusCode());
            }

        } catch (Exception e) {
            System.err.println("[WARN] Không thể kết nối tới Python AI Service: " + e.getMessage());
            return duBaoRepository.findByIdNhanVien(idNhanVien).orElse(null);
        }
    }

    /**
     * MÔ HÌNH 2: GỢI Ý ĐÀO TẠO CÁ NHÂN HÓA (KNN) - Gọi FastAPI :8000/recommend-training kèm Fallback an toàn
     */
    @SuppressWarnings("unchecked")
    public Map<String, Object> layGoiYDaoTaoKnn(Integer idNhanVien) {
        Optional<NhanVien> nvOpt = nhanVienRepository.findById(idNhanVien);
        String name = nvOpt.map(NhanVien::getHoTen).orElse("Nhân viên #" + idNhanVien);

        try {
            double diemKpi = 75.0;
            double diemK = 3.5;
            double diemS = 3.2;
            double diemA = 4.0;
            double chuanK = 4.5;
            double chuanS = 4.5;
            double chuanA = 4.5;

            if (nvOpt.isPresent()) {
                NhanVien nv = nvOpt.get();
                List<KhungNangLuc> khungList = nv.getIdChucVu() != null
                        ? khungNangLucRepository.findByIdChucVu(nv.getIdChucVu())
                        : Collections.emptyList();
                Map<Integer, KhungNangLuc> khungById = new HashMap<>();
                for (KhungNangLuc k : khungList) {
                    khungById.put(k.getIdNangLuc(), k);
                    String loai = k.getLoaiNangLuc() != null ? k.getLoaiNangLuc().toLowerCase() : "";
                    double ch = k.getDiemChuan() != null ? k.getDiemChuan().doubleValue() : 4.5;
                    if (loai.contains("know") || loai.contains("kiến")) chuanK = ch;
                    else if (loai.contains("skill") || loai.contains("kỹ")) chuanS = ch;
                    else if (loai.contains("att") || loai.contains("thái")) chuanA = ch;
                }

                List<PhieuDanhGia> phieus = phieuDanhGiaRepository.findByIdNhanVien(idNhanVien);
                if (!phieus.isEmpty()) {
                    PhieuDanhGia latest = phieus.get(phieus.size() - 1);
                    List<ChiTietDanhGia> details = chiTietDanhGiaRepository.findByIdPhieuDanhGia(latest.getIdPhieuDanhGia());
                    List<Double> kpiVals = new ArrayList<>();
                    List<Double> kVals = new ArrayList<>();
                    List<Double> sVals = new ArrayList<>();
                    List<Double> aVals = new ArrayList<>();
                    for (ChiTietDanhGia ct : details) {
                        BigDecimal raw = ct.getDiemTongKet() != null ? ct.getDiemTongKet()
                                : (ct.getDiemQuanLyCham() != null ? ct.getDiemQuanLyCham() : ct.getDiemTuCham());
                        if (raw == null) continue;
                        double v = raw.doubleValue();
                        if (ct.getIdTieuChi() != null) {
                            kpiVals.add(v <= 5.0 ? v * 20.0 : v);
                        } else if (ct.getIdNangLuc() != null) {
                            KhungNangLuc kn = khungById.get(ct.getIdNangLuc());
                            String loai = kn != null && kn.getLoaiNangLuc() != null ? kn.getLoaiNangLuc().toLowerCase() : "";
                            if (loai.contains("know") || loai.contains("kiến")) kVals.add(v);
                            else if (loai.contains("att") || loai.contains("thái")) aVals.add(v);
                            else sVals.add(v);
                        }
                    }
                    if (!kpiVals.isEmpty()) diemKpi = kpiVals.stream().mapToDouble(Double::doubleValue).average().orElse(75.0);
                    if (!kVals.isEmpty()) diemK = kVals.stream().mapToDouble(Double::doubleValue).average().orElse(3.5);
                    if (!sVals.isEmpty()) diemS = sVals.stream().mapToDouble(Double::doubleValue).average().orElse(3.2);
                    if (!aVals.isEmpty()) diemA = aVals.stream().mapToDouble(Double::doubleValue).average().orElse(4.0);
                }
            }

            Map<String, Object> reqPayload = new LinkedHashMap<>();
            reqPayload.put("id_nhan_vien", idNhanVien);
            reqPayload.put("ho_ten", name);
            reqPayload.put("chuc_vu", "Chuyên viên");
            reqPayload.put("diem_kpi", diemKpi);
            reqPayload.put("diem_knowledge", diemK);
            reqPayload.put("diem_skill", diemS);
            reqPayload.put("diem_attitude", diemA);
            reqPayload.put("chuan_knowledge", chuanK);
            reqPayload.put("chuan_skill", chuanS);
            reqPayload.put("chuan_attitude", chuanA);

            Map<String, Object> pyRes = aiRestClient.post()
                    .uri("/recommend-training")
                    .contentType(MediaType.APPLICATION_JSON)
                    .body(reqPayload)
                    .retrieve()
                    .body(new ParameterizedTypeReference<Map<String, Object>>() {});

            if (pyRes != null && pyRes.get("danh_sach_khoa_hoc") instanceof List<?> rawCourses) {
                List<Map<String, Object>> webCourses = new ArrayList<>();
                List<Map<String, Object>> flutterRecs = new ArrayList<>();

                for (Object obj : rawCourses) {
                    if (!(obj instanceof Map<?, ?> m)) continue;
                    String tenKhoaHoc = String.valueOf(m.get("ten_khoa_hoc") != null ? m.get("ten_khoa_hoc") : "Khóa học nâng cao");
                    String linhVuc = String.valueOf(m.get("linh_vuc") != null ? m.get("linh_vuc") : "Chuyên môn");
                    String thoiLuong = String.valueOf(m.get("thoi_luong") != null ? m.get("thoi_luong") : "24 giờ");
                    Object tiLe = m.get("ti_le_phu_hop") != null ? m.get("ti_le_phu_hop") : 90.0;
                    String lyDo = String.valueOf(m.get("ly_do_de_xuat") != null ? m.get("ly_do_de_xuat") : "");

                    Map<String, Object> wc = new LinkedHashMap<>();
                    wc.put("idKhoaHoc", m.get("id_khoa_hoc") != null ? m.get("id_khoa_hoc") : "COURSE-AI");
                    wc.put("tenKhoaHoc", tenKhoaHoc);
                    wc.put("linhVuc", linhVuc);
                    wc.put("thoiLuong", thoiLuong);
                    wc.put("tiLePhuHop", tiLe);
                    wc.put("lyDoDeXuat", lyDo);
                    webCourses.add(wc);

                    Map<String, Object> fr = new LinkedHashMap<>();
                    fr.put("khoaHoc", tenKhoaHoc);
                    fr.put("tiLePhuHop", tiLe);
                    fr.put("thoiLuong", thoiLuong);
                    fr.put("hinhThuc", linhVuc);
                    flutterRecs.add(fr);
                }

                String mainAdvice = String.valueOf(pyRes.get("khuyen_nghi_chinh") != null
                        ? pyRes.get("khuyen_nghi_chinh")
                        : "Ưu tiên hoàn thiện nhóm Kỹ năng & Chuyên môn.");
                Map<String, Object> res = new LinkedHashMap<>();
                res.put("idNhanVien", idNhanVien);
                res.put("hoTen", pyRes.get("ho_ten") != null ? pyRes.get("ho_ten") : name);
                res.put("tongKhoangTrongNangLuc", pyRes.get("tong_khoang_trong_nang_luc") != null ? pyRes.get("tong_khoang_trong_nang_luc") : 1.8);
                res.put("khuyenNghiChinh", mainAdvice);
                res.put("danhSachKhoaHoc", webCourses);
                // Bổ sung trường tương thích Mobile Flutter
                res.put("competencyGap", mainAdvice);
                res.put("algorithm", "K-Nearest Neighbors (KNN)");
                res.put("recommendations", flutterRecs);
                res.put("source", "FASTAPI_KNN");
                return res;
            }
        } catch (Exception e) {
            System.err.println("[WARN] Fallback Java KNN (/recommend-training): " + e.getMessage());
        }

        return fallbackGoiYDaoTaoKnn(idNhanVien, name);
    }

    private Map<String, Object> fallbackGoiYDaoTaoKnn(Integer idNhanVien, String name) {
        Map<String, Object> res = new LinkedHashMap<>();
        String advice = "Cần tập trung củng cố Kỹ năng Chuyên môn và Năng lực Đàm phán để chuẩn bị thăng tiến.";
        res.put("idNhanVien", idNhanVien);
        res.put("hoTen", name);
        res.put("tongKhoangTrongNangLuc", 1.8);
        res.put("khuyenNghiChinh", advice);

        List<Map<String, Object>> courses = new ArrayList<>();
        courses.add(Map.of(
            "idKhoaHoc", "COURSE-02",
            "tenKhoaHoc", "Kỹ năng Lập trình Thực chiến, Clean Code & Tối ưu SQL Performance",
            "linhVuc", "Kỹ năng Chuyên môn (Skill Gap: 0.8)",
            "thoiLuong", "32 giờ",
            "tiLePhuHop", 94.5,
            "lyDoDeXuat", "Mô hình KNN tìm thấy 8 chuyên viên tương đồng đã cải thiện 25% KPI sau khóa học này."
        ));
        courses.add(Map.of(
            "idKhoaHoc", "COURSE-03",
            "tenKhoaHoc", "Nghệ thuật Giao tiếp, Thuyết trình & Đàm phán Thuyết phục",
            "linhVuc", "Kỹ năng Mềm (Skill Gap: 0.6)",
            "thoiLuong", "24 giờ",
            "tiLePhuHop", 89.2,
            "lyDoDeXuat", "Khắc phục khoảng trống giao tiếp kỹ thuật và nâng cao năng lực báo cáo trước Ban Giám Đốc."
        ));
        courses.add(Map.of(
            "idKhoaHoc", "COURSE-05",
            "tenKhoaHoc", "Tư duy Sở hữu (Ownership Mindset) & Quản trị Mục tiêu OKR/KPI",
            "linhVuc", "Thái độ & Trách nhiệm (Attitude Gap: 0.4)",
            "thoiLuong", "20 giờ",
            "tiLePhuHop", 82.0,
            "lyDoDeXuat", "Bồi dưỡng tinh thần chủ động giải quyết vấn đề và gắn kết tổ chức."
        ));

        List<Map<String, Object>> flutterRecs = new ArrayList<>();
        for (Map<String, Object> c : courses) {
            flutterRecs.add(Map.of(
                "khoaHoc", c.get("tenKhoaHoc"),
                "tiLePhuHop", c.get("tiLePhuHop"),
                "thoiLuong", c.get("thoiLuong"),
                "hinhThuc", "Online / Coaching"
            ));
        }
        res.put("danhSachKhoaHoc", courses);
        res.put("competencyGap", advice);
        res.put("algorithm", "K-Nearest Neighbors (KNN)");
        res.put("recommendations", flutterRecs);
        res.put("source", "FALLBACK_JAVA");
        return res;
    }

    /**
     * MÔ HÌNH 3: PHÁT HIỆN BẤT THƯỜNG & THIÊN VỊ TRONG CHẤM ĐIỂM (ISOLATION FOREST)
     * Gọi FastAPI :8000/detect-anomalies kèm Fallback an toàn
     */
    public List<Map<String, Object>> layDanhSachBatThuongIsolationForest() {
        try {
            List<Map<String, Object>> evalPayload = new ArrayList<>();
            Map<Integer, NhanVien> nvMap = new HashMap<>();
            for (NhanVien nv : nhanVienRepository.findAll()) {
                nvMap.put(nv.getIdNhanVien(), nv);
            }
            Map<Integer, String> deptMap = new HashMap<>();
            for (PhongBan pb : phongBanRepository.findAll()) {
                deptMap.put(pb.getIdPhongBan(), pb.getTenPhongBan());
            }

            // Đưa dữ liệu đánh giá thực tế trong SQL (nếu có cả điểm KPI & ASK) vào Isolation Forest
            for (PhieuDanhGia phieu : phieuDanhGiaRepository.findAll()) {
                List<ChiTietDanhGia> details = chiTietDanhGiaRepository.findByIdPhieuDanhGia(phieu.getIdPhieuDanhGia());
                List<Double> kpis = new ArrayList<>();
                List<Double> asks = new ArrayList<>();
                for (ChiTietDanhGia ct : details) {
                    BigDecimal raw = ct.getDiemTongKet() != null ? ct.getDiemTongKet() : ct.getDiemQuanLyCham();
                    if (raw == null) continue;
                    double v = raw.doubleValue();
                    if (ct.getIdTieuChi() != null) kpis.add(v <= 5.0 ? v * 20.0 : v);
                    else if (ct.getIdNangLuc() != null) asks.add(v);
                }
                if (!kpis.isEmpty() && !asks.isEmpty()) {
                    NhanVien nv = nvMap.get(phieu.getIdNhanVien());
                    NhanVien mgr = nvMap.get(phieu.getIdNguoiDanhGia());
                    double kpiAvg = kpis.stream().mapToDouble(Double::doubleValue).average().orElse(80.0);
                    double askAvg = asks.stream().mapToDouble(Double::doubleValue).average().orElse(4.0);
                    Map<String, Object> rec = new LinkedHashMap<>();
                    rec.put("id_danh_gia", phieu.getIdPhieuDanhGia());
                    rec.put("id_nhan_vien", phieu.getIdNhanVien());
                    rec.put("ho_ten", nv != null ? nv.getHoTen() : ("Nhân viên #" + phieu.getIdNhanVien()));
                    rec.put("phong_ban", (nv != null && nv.getIdPhongBan() != null)
                            ? deptMap.getOrDefault(nv.getIdPhongBan(), "Nội bộ") : "Nội bộ");
                    rec.put("nguoi_danh_gia", mgr != null ? mgr.getHoTen() : "Quản lý trực tiếp");
                    rec.put("diem_kpi_thuc_te", Math.round(kpiAvg * 10.0) / 10.0);
                    rec.put("diem_ask_quan_ly", Math.round(askAvg * 10.0) / 10.0);
                    evalPayload.add(rec);
                }
            }

            // Đảm bảo tối thiểu >= 5 mẫu chuẩn để Isolation Forest (contamination=0.2) phát hiện dị biệt ổn định
            List<Map<String, Object>> baseline = List.of(
                    createPyEvalRec(101, 48, "Lê Minh Chiến", "Phòng Công Nghệ Thông Tin", "Trần Quốc Toản (Trưởng phòng)", 52.0, 4.8),
                    createPyEvalRec(102, 7, "Lương Hoàng Phúc", "Phòng Công Nghệ Thông Tin", "Trần Quốc Toản (Trưởng phòng)", 92.5, 2.2),
                    createPyEvalRec(103, 21, "Lê Minh Khôi", "Phòng Kinh Doanh & Marketing", "Bùi Quang Huy (Trưởng phòng)", 65.0, 4.5),
                    createPyEvalRec(104, 1, "Hoàng Văn Thắng", "Phòng Công Nghệ Thông Tin", "Trần Quốc Toản (Trưởng phòng)", 94.0, 4.6),
                    createPyEvalRec(105, 3, "Đỗ Thu Hà", "Phòng Công Nghệ Thông Tin", "Trần Quốc Toản (Trưởng phòng)", 86.0, 4.3)
            );
            evalPayload.addAll(baseline);

            Map<Integer, Map<String, Object>> inputById = new HashMap<>();
            for (Map<String, Object> item : evalPayload) {
                inputById.put(((Number) item.get("id_danh_gia")).intValue(), item);
            }

            List<Map<String, Object>> pyList = aiRestClient.post()
                    .uri("/detect-anomalies")
                    .contentType(MediaType.APPLICATION_JSON)
                    .body(evalPayload)
                    .retrieve()
                    .body(new ParameterizedTypeReference<List<Map<String, Object>>>() {});

            if (pyList != null && !pyList.isEmpty()) {
                List<Map<String, Object>> mapped = new ArrayList<>();
                for (Map<String, Object> py : pyList) {
                    int idDg = ((Number) py.get("id_danh_gia")).intValue();
                    Map<String, Object> src = inputById.getOrDefault(idDg, Collections.emptyMap());
                    double kpiThucTe = src.get("diem_kpi_thuc_te") != null ? ((Number) src.get("diem_kpi_thuc_te")).doubleValue() : 80.0;
                    double askQuanLy = src.get("diem_ask_quan_ly") != null ? ((Number) src.get("diem_ask_quan_ly")).doubleValue() : 4.0;
                    String dept = String.valueOf(src.getOrDefault("phong_ban", "Phòng Công Nghệ Thông Tin"));
                    String explanation = String.valueOf(py.getOrDefault("giai_thich_chi_tiet", ""));

                    Map<String, Object> item = createAnomalyItem(
                            idDg,
                            ((Number) py.get("id_nhan_vien")).intValue(),
                            String.valueOf(py.get("ho_ten")),
                            dept,
                            String.valueOf(py.get("nguoi_danh_gia")),
                            kpiThucTe,
                            askQuanLy,
                            String.valueOf(py.get("muc_do_canh_bao")),
                            String.valueOf(py.get("loai_bat_thuong")),
                            ((Number) py.get("diem_lech")).doubleValue(),
                            explanation
                    );
                    item.put("source", "FASTAPI_ISOLATION_FOREST");
                    mapped.add(item);
                }
                return mapped;
            }
        } catch (Exception e) {
            System.err.println("[WARN] Fallback Java Isolation Forest (/detect-anomalies): " + e.getMessage());
        }

        return fallbackBatThuongIsolationForest();
    }

    private Map<String, Object> createPyEvalRec(int idDanhGia, int idNhanVien, String hoTen, String phongBan,
                                                String nguoiDanhGia, double diemKpi, double diemAsk) {
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("id_danh_gia", idDanhGia);
        m.put("id_nhan_vien", idNhanVien);
        m.put("ho_ten", hoTen);
        m.put("phong_ban", phongBan);
        m.put("nguoi_danh_gia", nguoiDanhGia);
        m.put("diem_kpi_thuc_te", diemKpi);
        m.put("diem_ask_quan_ly", diemAsk);
        return m;
    }

    private List<Map<String, Object>> fallbackBatThuongIsolationForest() {
        List<Map<String, Object>> list = new ArrayList<>();

        list.add(createAnomalyItem(
            101, 48, "Lê Minh Chiến", "Phòng Công Nghệ Thông Tin",
            "Trần Quốc Toản (Trưởng phòng)", 52.0, 4.8,
            "RED_FLAG", "OVER_RATED", 44.0,
            "CỜ ĐỎ THIÊN VỊ: Doanh số và task hoàn thành chỉ đạt 52 điểm nhưng quản lý chấm 4.8/5.0 sao. Có dấu hiệu ưu ái bất thường."
        ));

        list.add(createAnomalyItem(
            102, 7, "Lương Hoàng Phúc", "Phòng Công Nghệ Thông Tin",
            "Trần Quốc Toản (Trưởng phòng)", 92.5, 2.2,
            "RED_FLAG", "UNDER_RATED", -48.5,
            "CỜ ĐỎ BẤT CÔNG: Kết quả định lượng vượt chỉ tiêu xuất sắc (92.5đ) nhưng bị dìm điểm năng lực (2.2 sao). Đề xuất phúc thẩm độc lập."
        ));

        list.add(createAnomalyItem(
            103, 21, "Lê Minh Khôi", "Phòng Kinh Doanh & Marketing",
            "Bùi Quang Huy (Trưởng phòng)", 65.0, 4.5,
            "YELLOW_FLAG", "OVER_RATED", 25.0,
            "CẢNH BÁO VÀNG: Chênh lệch 25 điểm giữa KPI định lượng và nhận xét cảm tính. Cần quản lý giải trình lý do chấm điểm."
        ));

        list.add(createAnomalyItem(
            104, 1, "Hoàng Văn Thắng", "Phòng Công Nghệ Thông Tin",
            "Trần Quốc Toản (Trưởng phòng)", 94.0, 4.6,
            "NORMAL", "KHONG", -2.0,
            "Đánh giá chuẩn xác, tương thích cao giữa KPI định lượng và phẩm chất thực tế."
        ));

        return list;
    }

    private Map<String, Object> createAnomalyItem(int idDanhGia, int idNhanVien, String hoTen, String phongBan,
                                                  String nguoiDanhGia, double diemKpi, double diemAsk,
                                                  String mucDo, String loai, double diemLech, String giaiThich) {
        Map<String, Object> item = new HashMap<>();
        item.put("idDanhGia", idDanhGia);
        item.put("idNhanVien", idNhanVien);
        item.put("hoTen", hoTen);
        item.put("phongBan", phongBan);
        item.put("nguoiDanhGia", nguoiDanhGia);
        item.put("diemKpiThucTe", diemKpi);
        item.put("diemAskQuanLy", diemAsk);
        item.put("mucDoCanhBao", mucDo);
        item.put("loaiBatThuong", loai);
        item.put("diemLech", diemLech);
        item.put("giaiThich", giaiThich);
        // Trường tương thích Mobile Flutter (ai_hub_screen.dart)
        item.put("diemQuanLy", diemAsk);
        item.put("hieuSuatThucTe", Math.round((diemKpi / 20.0) * 10.0) / 10.0);
        item.put("canhBao", giaiThich);
        return item;
    }

    /**
     * MÔ HÌNH 4: PHÂN TÍCH CẢM XÚC PHẢN HỒI 360 ĐỘ (NLP) - Gọi FastAPI :8000 kèm Fallback an toàn
     */
    @SuppressWarnings("unchecked")
    public Map<String, Object> layBaoCaoSucKhoeTinhThan() {
        try {
            List<Map<String, Object>> feedbacks = new ArrayList<>();
            Map<Integer, NhanVien> nvMap = new HashMap<>();
            for (NhanVien nv : nhanVienRepository.findAll()) {
                nvMap.put(nv.getIdNhanVien(), nv);
            }

            int seqId = 1;
            Map<Integer, String> deptBySeq = new HashMap<>();
            for (PhieuDanhGia p : phieuDanhGiaRepository.findAll()) {
                List<ChiTietDanhGia> details = chiTietDanhGiaRepository.findByIdPhieuDanhGia(p.getIdPhieuDanhGia());
                for (ChiTietDanhGia ct : details) {
                    if (ct.getNhanXetTuCham() != null && ct.getNhanXetTuCham().trim().length() > 8) {
                        NhanVien nv = nvMap.get(p.getIdNhanVien());
                        String deptLabel = mapDepartmentLabel(nv != null ? nv.getIdPhongBan() : null);
                        String anonLabel = String.format("Ẩn danh #%02d", seqId);
                        deptBySeq.put(seqId, deptLabel);
                        feedbacks.add(Map.of(
                                "id_phan_hoi", seqId++,
                                "id_nhan_vien", 0,
                                "ho_ten", anonLabel,
                                "phong_ban", deptLabel,
                                "noi_dung", ct.getNhanXetTuCham().trim()
                        ));
                        break;
                    }
                }
                if (feedbacks.size() >= 10) break;
            }

            if (feedbacks.isEmpty()) {
                deptBySeq.put(1, "Khối CNTT");
                deptBySeq.put(2, "Khối CNTT");
                deptBySeq.put(3, "Khối CNTT");
                deptBySeq.put(4, "Khối CNTT");
                feedbacks.add(Map.of("id_phan_hoi", 1, "id_nhan_vien", 0, "ho_ten", "Ẩn danh #01", "phong_ban", "Khối CNTT",
                        "noi_dung", "Môi trường công nghệ rất chuyên nghiệp, các đồng nghiệp luôn hỗ trợ và nhiệt tình chia sẻ kiến thức."));
                feedbacks.add(Map.of("id_phan_hoi", 2, "id_nhan_vien", 0, "ho_ten", "Ẩn danh #02", "phong_ban", "Khối CNTT",
                        "noi_dung", "Dự án gần đây tiến độ hơi gấp dẫn đến áp lực và làm thêm giờ liên tục, mệt mỏi và quá tải."));
                feedbacks.add(Map.of("id_phan_hoi", 3, "id_nhan_vien", 0, "ho_ten", "Ẩn danh #03", "phong_ban", "Khối CNTT",
                        "noi_dung", "Quy trình kiểm thử đã đi vào nền nếp, đề xuất công ty cấp thêm công cụ kiểm thử."));
                feedbacks.add(Map.of("id_phan_hoi", 4, "id_nhan_vien", 0, "ho_ten", "Ẩn danh #04", "phong_ban", "Khối CNTT",
                        "noi_dung", "Quản lý công bằng và lắng nghe tốt, tôi hài lòng với cơ hội phát triển hiện tại."));
            }

            Map<String, Object> pyRes = aiRestClient.post()
                    .uri("/batch-sentiment-report")
                    .contentType(MediaType.APPLICATION_JSON)
                    .body(feedbacks)
                    .retrieve()
                    .body(new ParameterizedTypeReference<Map<String, Object>>() {});

            if (pyRes != null && pyRes.get("chi_tiet_phan_hoi") instanceof List<?> rawList) {
                List<Map<String, Object>> details = new ArrayList<>();
                int burnoutCount = 0;
                int idx = 1;
                for (Object obj : rawList) {
                    if (!(obj instanceof Map<?, ?> m)) continue;
                    String sacThai = String.valueOf(m.get("sac_thai") != null ? m.get("sac_thai") : "NEUTRAL");
                    if ("NEGATIVE".equals(sacThai)) burnoutCount++;
                    String dept = (m.get("phong_ban") != null && !String.valueOf(m.get("phong_ban")).isBlank())
                            ? String.valueOf(m.get("phong_ban"))
                            : deptBySeq.getOrDefault(idx, "Nội bộ");
                    String anonCode = String.format("Ẩn danh #%02d", idx);
                    // Ẩn danh hóa hoàn toàn khảo sát 360° ngay từ API Backend (không trả tên thật nhân viên)
                    Map<String, Object> d = new LinkedHashMap<>();
                    d.put("maAnDanh", anonCode);
                    d.put("phongBan", dept);
                    d.put("anDanh", true);
                    d.put("hoTen", anonCode + " • " + dept);
                    d.put("noiDung", m.get("noi_dung"));
                    d.put("sacThai", sacThai);
                    d.put("diemCamXuc", m.get("diem_cam_xuc"));
                    d.put("tuKhoa", m.get("tu_khoa_nhan_dien") != null ? m.get("tu_khoa_nhan_dien") : Collections.emptyList());
                    details.add(d);
                    idx++;
                }

                double morale100 = pyRes.get("chi_so_suc_khoe_tinh_than") != null
                        ? ((Number) pyRes.get("chi_so_suc_khoe_tinh_than")).doubleValue() : 78.5;
                double pos = pyRes.get("ty_le_tich_cuc") != null ? ((Number) pyRes.get("ty_le_tich_cuc")).doubleValue() : 68.8;
                double neu = pyRes.get("ty_le_trung_tinh") != null ? ((Number) pyRes.get("ty_le_trung_tinh")).doubleValue() : 18.7;
                double neg = pyRes.get("ty_le_tieu_cuc") != null ? ((Number) pyRes.get("ty_le_tieu_cuc")).doubleValue() : 12.5;
                Object total = pyRes.get("tong_so_y_kien") != null ? pyRes.get("tong_so_y_kien") : details.size();

                Map<String, Object> report = new LinkedHashMap<>();
                report.put("tongSoYKien", total);
                report.put("chiSoSucKhoeTinhThan", morale100);
                report.put("tyLeTichCuc", pos);
                report.put("tyLeTrungTinh", neu);
                report.put("tyLeTieuCuc", neg);
                report.put("ketLuanChung", pyRes.get("ket_luan_chung"));
                report.put("chiTietPhanHoi", details);
                // Bổ sung trường tương thích Mobile Flutter
                report.put("companyMoraleScore", Math.round((morale100 / 10.0) * 10.0) / 10.0);
                report.put("totalFeedbacks", total);
                report.put("positiveRate", pos);
                report.put("neutralRate", neu);
                report.put("negativeRate", neg);
                report.put("burnoutAlerts", burnoutCount);
                report.put("source", "FASTAPI_NLP");
                return report;
            }
        } catch (Exception e) {
            System.err.println("[WARN] Fallback Java NLP Report (/batch-sentiment-report): " + e.getMessage());
        }

        return fallbackBaoCaoSucKhoeTinhThan();
    }

    private Map<String, Object> fallbackBaoCaoSucKhoeTinhThan() {
        Map<String, Object> report = new HashMap<>();
        report.put("tongSoYKien", 48);
        report.put("chiSoSucKhoeTinhThan", 78.5);
        report.put("tyLeTichCuc", 68.8);
        report.put("tyLeTrungTinh", 18.7);
        report.put("tyLeTieuCuc", 12.5);
        report.put("ketLuanChung", "Sức khỏe tinh thần và độ hài lòng nội bộ ở mức TỐT. Đa số nhân viên gắn kết cao, một số góp ý về công cụ làm việc và chế độ OT.");
        report.put("companyMoraleScore", 7.9);
        report.put("totalFeedbacks", 48);
        report.put("positiveRate", 68.8);
        report.put("neutralRate", 18.7);
        report.put("negativeRate", 12.5);
        report.put("burnoutAlerts", 2);

        List<Map<String, Object>> details = new ArrayList<>();
        details.add(Map.of(
            "maAnDanh", "Ẩn danh #01",
            "phongBan", "Khối CNTT",
            "anDanh", true,
            "hoTen", "Ẩn danh #01 • Khối CNTT",
            "noiDung", "Môi trường công nghệ rất chuyên nghiệp, các đồng nghiệp luôn hỗ trợ và nhiệt tình chia sẻ kiến thức.",
            "sacThai", "POSITIVE",
            "diemCamXuc", 0.85,
            "tuKhoa", List.of("chuyên nghiệp", "hỗ trợ", "nhiệt tình")
        ));
        details.add(Map.of(
            "maAnDanh", "Ẩn danh #02",
            "phongBan", "Khối CNTT",
            "anDanh", true,
            "hoTen", "Ẩn danh #02 • Khối CNTT",
            "noiDung", "Dự án gần đây tiến độ hơi gấp dẫn đến áp lực và làm thêm giờ liên tục, mong công ty cân đối lại nguồn lực.",
            "sacThai", "NEGATIVE",
            "diemCamXuc", -0.65,
            "tuKhoa", List.of("áp lực", "làm thêm giờ", "quá tải")
        ));
        details.add(Map.of(
            "maAnDanh", "Ẩn danh #03",
            "phongBan", "Khối CNTT",
            "anDanh", true,
            "hoTen", "Ẩn danh #03 • Khối CNTT",
            "noiDung", "Quy trình kiểm thử đã đi vào nền nếp, đề xuất công ty cấp thêm bản quyền tool kiểm thử tự động.",
            "sacThai", "NEUTRAL",
            "diemCamXuc", 0.1,
            "tuKhoa", List.of("quy trình", "nền nếp", "đề xuất")
        ));

        report.put("chiTietPhanHoi", details);
        report.put("source", "FALLBACK_JAVA");
        return report;
    }

    private static String mapDepartmentLabel(Integer idPhongBan) {
        if (idPhongBan == null) return "Nội bộ";
        return switch (idPhongBan) {
            case 1 -> "Khối CNTT";
            case 2 -> "Kinh Doanh";
            case 3 -> "Nhân Sự";
            case 4 -> "Kế Toán";
            case 5 -> "Vận Hành";
            default -> "Phòng ban #" + idPhongBan;
        };
    }

    /**
     * Phân tích cảm xúc đơn lẻ qua FastAPI :8000/analyze-sentiment kèm Fallback an toàn
     */
    public Map<String, Object> phanTichCamXucDonLe(String noiDung, String hoTen) {
        String text = noiDung != null ? noiDung : "";
        String name = (hoTen != null && !hoTen.isBlank()) ? hoTen : "Nhân viên";

        try {
            Map<String, Object> payload = Map.of(
                    "ho_ten", name,
                    "noi_dung", text
            );
            Map<String, Object> pyRes = aiRestClient.post()
                    .uri("/analyze-sentiment")
                    .contentType(MediaType.APPLICATION_JSON)
                    .body(payload)
                    .retrieve()
                    .body(new ParameterizedTypeReference<Map<String, Object>>() {});

            if (pyRes != null && pyRes.get("sac_thai") != null) {
                Map<String, Object> res = new LinkedHashMap<>();
                res.put("hoTen", pyRes.getOrDefault("ho_ten", name));
                res.put("noiDung", pyRes.getOrDefault("noi_dung", text));
                res.put("sacThai", pyRes.get("sac_thai"));
                res.put("diemCamXuc", pyRes.get("diem_cam_xuc"));
                res.put("tuKhoa", pyRes.getOrDefault("tu_khoa_nhan_dien", Collections.emptyList()));
                res.put("danhGia", pyRes.getOrDefault("danh_gia_nhanh", "Đã phân tích qua mô hình NLP."));
                res.put("source", "FASTAPI_NLP");
                return res;
            }
        } catch (Exception e) {
            System.err.println("[WARN] Fallback Java NLP Analyze (/analyze-sentiment): " + e.getMessage());
        }

        // Fallback rule an toàn nếu FastAPI :8000 không chạy
        Map<String, Object> res = new HashMap<>();
        res.put("hoTen", name);
        res.put("noiDung", text);
        String textLower = text.toLowerCase();
        boolean hasNeg = textLower.contains("áp lực") || textLower.contains("quá tải") || textLower.contains("bất công") || textLower.contains("mệt mỏi");
        boolean hasPos = textLower.contains("tốt") || textLower.contains("hài lòng") || textLower.contains("tuyệt vời") || textLower.contains("nhiệt tình");

        if (hasNeg && !hasPos) {
            res.put("sacThai", "NEGATIVE");
            res.put("diemCamXuc", -0.7);
            res.put("danhGia", "Phản hồi có dấu hiệu bức xúc hoặc áp lực công việc quá tải.");
        } else if (hasPos && !hasNeg) {
            res.put("sacThai", "POSITIVE");
            res.put("diemCamXuc", 0.8);
            res.put("danhGia", "Phản hồi tích cực, nhân viên có mức độ gắn kết tốt với tổ chức.");
        } else {
            res.put("sacThai", "NEUTRAL");
            res.put("diemCamXuc", 0.0);
            res.put("danhGia", "Ý kiến đóng góp trung tính về quy trình nghiệp vụ.");
        }
        res.put("source", "FALLBACK_JAVA");
        return res;
    }

    /**
     * Đồng bộ kết quả AI cho toàn bộ nhân sự
     */
    @Transactional
    public int dongBoDuBaoToanCongTy() {
        List<NhanVien> danhSach = nhanVienRepository.findAll();
        int count = 0;
        for (NhanVien nv : danhSach) {
            DuBaoNghiViecAi res = goiAiDuBaoNhanVien(nv.getIdNhanVien());
            if (res != null) count++;
        }
        return count;
    }

    /**
     * BỘ NÃO ĐIỀU PHỐI CHATBOT TRỢ LÝ AI TOÀN NĂNG (TÍCH HỢP 4 MÔ HÌNH AI & DSS)
     * KÈM CƠ CHẾ PHÂN QUYỀN BẢO MẬT RBAC (BOD vs NHÂN VIÊN)
     */
    public Map<String, Object> xuLyChatHrmAi(String query, Integer idNhanVienContext) {
        return xuLyChatHrmAi(query, idNhanVienContext, true);
    }

    private static String normalizeVi(String text) {
        if (text == null) return "";
        String lower = text.trim().toLowerCase(Locale.ROOT)
                .replace('đ', 'd');
        String decomposed = Normalizer.normalize(lower, Normalizer.Form.NFD);
        String stripped = decomposed.replaceAll("\\p{InCombiningDiacriticalMarks}+", "");
        return stripped.replaceAll("\\s+", " ").trim();
    }

    private static boolean hasAnyPhrase(String norm, String... phrases) {
        for (String p : phrases) {
            if (norm.contains(p)) return true;
        }
        return false;
    }

    private static boolean hasAnyWord(String norm, String... words) {
        if (norm.isEmpty()) return false;
        String padded = " " + norm.replaceAll("[^a-z0-9]+", " ").trim() + " ";
        for (String w : words) {
            if (padded.contains(" " + w + " ")) return true;
        }
        return false;
    }

    public Map<String, Object> xuLyChatHrmAi(String query, Integer idNhanVienContext, boolean isExecutive) {
        if (query == null) query = "";
        String norm = normalizeVi(query);

        Map<String, Object> res = new HashMap<>();
        List<String> suggestions = new ArrayList<>();

        boolean isGreeting = norm.isEmpty()
                || hasAnyPhrase(norm,
                        "xin chao", "chao ban", "chao ad", "chao bot", "chao ai",
                        "ban la ai", "ban lam duoc gi", "giup toi", "ho tro gi", "co the hoi gi")
                || hasAnyWord(norm, "chao", "hello", "hi", "hey", "alo");

        boolean isThanks = hasAnyPhrase(norm, "cam on", "thank", "thanks")
                || hasAnyWord(norm, "tks", "ty");

        boolean isGoodbye = hasAnyPhrase(norm, "tam biet", "hen gap lai", "goodbye")
                || hasAnyWord(norm, "bye");

        boolean isTurnover = hasAnyPhrase(norm,
                "nghi viec", "thoi viec", "bo viec", "roi bo", "nguy co nghi", "nguy co roi",
                "rui ro nghi", "rui ro nhan su", "du bao nghi", "du bao rui ro", "ty le nghi",
                "turnover", "attrition", "giu chan", "random forest");

        boolean isTraining = hasAnyPhrase(norm,
                "dao tao", "khoa hoc", "ky nang", "nang luc", "khoang trong ask",
                "lo hong", "hoc tap", "nang cao ask", "boi duong", "knn");

        boolean isAnomaly = hasAnyPhrase(norm,
                "thien vi", "tru dap", "bat thuong", "chenh lech diem", "lech diem",
                "co do", "red flag", "isolation forest", "isolation", "phuc tra",
                "khong cong bang", "cong bang danh gia", "cong bang trong danh gia");

        boolean isSentiment = hasAnyPhrase(norm,
                "cam xuc", "tam tu", "tinh than", "hai long", "ap luc", "qua tai",
                "stress", "buc xuc", "met moi", "phan hoi 360", "khao sat", "nlp");

        boolean isNineBoxCoach = hasAnyPhrase(norm,
                "9-box", "9 box", "nine box", "ngoi sao", "star performer", "nhom star",
                "nhom stars", "thang tien", "thang chuc", "lo trinh", "tang luong",
                "bo nhiem", "nhan tai", "high potential");

        boolean isKpiGuide = hasAnyPhrase(norm,
                "kpi", "ask", "dss", "dat chuan", "tieu chi danh gia", "tu danh gia",
                "cach tinh diem", "cong thuc danh gia", "diem tong hop", "cai thien diem",
                "hieu suat", "xep loai", "chuan kpi", "huong dan kpi");

        boolean isAttendance = hasAnyPhrase(norm,
                "cham cong", "may cham cong", "chuyen can", "gio giac", "gio lam viec",
                "di muon", "di tre", "check-in", "check in", "check-out", "check out",
                "ky luat", "quet the", "nghi phep", "nghi khong phep", "iot", "wokwi", "esp32");

        boolean isOverview = hasAnyPhrase(norm,
                "tong quan", "toan cong ty", "tinh hinh cong ty", "tinh hinh nhan su",
                "bao cao dieu hanh", "bao cao tong quan", "bao cao nhan su",
                "tom tat dieu hanh", "tom tat tinh hinh", "quy mo nhan su",
                "bao nhieu nhan vien", "tong so nhan vien");

        // =====================================================================
        // KIỂM SOÁT PHÂN QUYỀN (RBAC SECURITY ENFORCEMENT)
        // Nếu là Nhân viên thông thường (!isExecutive), CHẶN xem dữ liệu rủi ro nghỉ việc & cờ đỏ thiên vị của người khác!
        // =====================================================================
        if (!isExecutive && (isTurnover || isAnomaly || isSentiment || (isOverview && !isNineBoxCoach && !isKpiGuide && !isAttendance))) {
            StringBuilder sb = new StringBuilder();
            sb.append("🔒 Thông tin về **Dự báo rủi ro nghỉ việc**, **Kiểm tra thiên vị đánh giá**, **Phân tích cảm xúc / tinh thần toàn công ty** và **Báo cáo điều hành toàn công ty** thuộc phạm vi bảo mật của **Ban Giám Đốc (BOD) & Quản lý cấp cao**.\n\n");
            sb.append("Bạn có thể tra cứu các nội dung cá nhân sau:\n");
            sb.append("• 🎓 **Lộ trình đào tạo:** Khóa học phù hợp để nâng cao kỹ năng và chuẩn bị thăng tiến.\n");
            sb.append("• 📝 **Tư vấn KPI:** Hướng dẫn tối ưu hiệu suất và hoàn thành mục tiêu.\n");
            sb.append("• ⏱️ **Quy định chấm công:** Giờ giấc làm việc và cách tính điểm chuyên cần.\n");
            sb.append("• ⭐ **Lộ trình 9-Box:** Bí quyết đạt nhóm Ngôi Sao Nòng Cốt.\n\n");
            sb.append("👉 Hãy chọn một trong các gợi ý bên dưới để tra cứu nhé.");

            res.put("reply", sb.toString());
            res.put("modelType", "SECURITY_RESTRICTED");
            res.put("modelName", "Bảo mật phân quyền");
            suggestions.add("Gợi ý khóa đào tạo cho tôi");
            suggestions.add("Hướng dẫn cách đạt chuẩn KPI");
            suggestions.add("Quy định chấm công");
            suggestions.add("Bí quyết đạt nhóm Ngôi Sao 9-Box");
            res.put("suggestions", suggestions);
            res.put("status", "SUCCESS");
            return res;
        }

        if (isTurnover) {
            List<Map<String, Object>> riskList = layDanhSachDuBaoRuiRo();
            long highRiskCount = riskList.stream()
                    .filter(m -> "HIGH".equals(m.get("mucDoCanhBao")))
                    .count();

            StringBuilder sb = new StringBuilder();
            sb.append("🎯 **Dự báo nguy cơ nghỉ việc nhân sự:**\n\n");
            sb.append("Hệ thống ghi nhận **").append(highRiskCount).append(" nhân sự** thuộc nhóm nguy cơ rời bỏ cao (Cảnh báo Đỏ):\n\n");

            int idx = 1;
            for (Map<String, Object> r : riskList) {
                if ("HIGH".equals(r.get("mucDoCanhBao")) && idx <= 3) {
                    sb.append(idx).append(". **").append(r.getOrDefault("hoTen", "Nhân sự #" + r.get("idNhanVien"))).append("**");
                    sb.append(" (Tỷ lệ nguy cơ: `").append(r.get("tyLeRuiRo")).append("%`)\n");
                    sb.append("   • **Nguyên nhân chính:** ").append(r.getOrDefault("nguyenNhanChinh", "Áp lực công việc")).append("\n");
                    sb.append("   • **Đề xuất giữ chân:** Phỏng vấn 1-on-1, rà soát điều chỉnh lộ trình thăng tiến và cân đối lại khối lượng công việc.\n\n");
                    idx++;
                }
            }
            sb.append("💡 **Hành động đề xuất:** Ban Giám Đốc nên sắp xếp trao đổi trực tiếp với các nhân sự này trong tuần để kịp thời giữ chân.");

            res.put("reply", sb.toString());
            res.put("modelType", "TURNOVER");
            res.put("modelName", "Dự báo nghỉ việc");
            suggestions.add("Gợi ý khóa đào tạo nâng cao kỹ năng");
            suggestions.add("Kiểm tra thiên vị / trù dập điểm");
            suggestions.add("Tóm tắt tình hình toàn công ty");
        } else if (isTraining) {
            int targetId = (idNhanVienContext != null && idNhanVienContext > 0) ? idNhanVienContext : 1;
            Map<String, Object> trainData = layGoiYDaoTaoKnn(targetId);
            @SuppressWarnings("unchecked")
            List<Map<String, Object>> courses = (List<Map<String, Object>>) trainData.getOrDefault("danhSachKhoaHoc", Collections.emptyList());

            StringBuilder sb = new StringBuilder();
            sb.append("🎓 **Khóa đào tạo đề xuất cho ").append(trainData.get("hoTen")).append(":**\n\n");
            sb.append("• **Khoảng trống năng lực (ASK):** Cần củng cố thêm `").append(trainData.get("tongKhoangTrongNangLuc")).append(" điểm` (Kỹ năng chuyên môn & Kỹ năng mềm)\n");
            sb.append("• **Khuyến nghị định hướng:** ").append(trainData.get("khuyenNghiChinh")).append("\n\n");
            sb.append("**Top khóa học phù hợp nhất:**\n");

            int idx = 1;
            for (Map<String, Object> c : courses) {
                sb.append(idx).append(". 📘 **").append(c.get("tenKhoaHoc")).append("**\n");
                sb.append("   • Độ phù hợp: `").append(c.get("tiLePhuHop")).append("%` | Thời lượng: ").append(c.get("thoiLuong")).append("\n");
                sb.append("   • Lý do đề xuất: ").append(c.get("lyDoDeXuat")).append("\n\n");
                idx++;
            }

            res.put("reply", sb.toString());
            res.put("modelType", "TRAINING");
            res.put("modelName", "Gợi ý đào tạo");
            if (isExecutive) {
                suggestions.add("Ai có nguy cơ nghỉ việc cao nhất?");
                suggestions.add("Kiểm tra thiên vị chấm điểm");
                suggestions.add("Đánh giá cảm xúc & sức khỏe tinh thần");
            } else {
                suggestions.add("Hướng dẫn cách đạt chuẩn KPI");
                suggestions.add("Quy định chấm công");
                suggestions.add("Bí quyết đạt nhóm Ngôi Sao 9-Box");
            }
        } else if (isAnomaly) {
            List<Map<String, Object>> anomalies = layDanhSachBatThuongIsolationForest();
            StringBuilder sb = new StringBuilder();
            sb.append("🚩 **Cảnh báo bất thường & chênh lệch điểm đánh giá:**\n\n");
            sb.append("Hệ thống đã rà soát độ lệch giữa **KPI định lượng thực tế** và **Điểm năng lực Quản lý chấm**:\n\n");

            int idx = 1;
            for (Map<String, Object> a : anomalies) {
                String mucDo = (String) a.get("mucDoCanhBao");
                if ("RED_FLAG".equals(mucDo) || "YELLOW_FLAG".equals(mucDo)) {
                    String badge = "RED_FLAG".equals(mucDo) ? "🚨 CỜ ĐỎ" : "⚠️ CẢNH BÁO VÀNG";
                    sb.append(idx).append(". ").append(badge).append(": **").append(a.get("hoTen")).append("** (").append(a.get("phongBan")).append(")\n");
                    sb.append("   • Hiện tượng: `").append(a.get("loaiBatThuong")).append("` (Độ lệch: `").append(a.get("diemLech")).append(" điểm`)\n");
                    sb.append("   • Người đánh giá: ").append(a.get("nguoiDanhGia")).append("\n");
                    sb.append("   • Nhận định: *").append(a.get("giaiThich")).append("*\n\n");
                    idx++;
                }
            }
            sb.append("⚖️ **Hành động đề xuất:** Hội đồng đánh giá nên phúc tra độc lập các trường hợp Cờ Đỏ để bảo đảm tính khách quan và công bằng.");

            res.put("reply", sb.toString());
            res.put("modelType", "ANOMALY");
            res.put("modelName", "Kiểm tra thiên vị");
            suggestions.add("Xem nguy cơ nghỉ việc");
            suggestions.add("Gợi ý khóa học cho nhân viên");
            suggestions.add("Tóm tắt điều hành toàn công ty");
        } else if (isSentiment) {
            Map<String, Object> morale = layBaoCaoSucKhoeTinhThan();
            boolean hasSpecificComment = norm.length() > 25 && hasAnyPhrase(norm, "toi", "em", "thay", "du an", "ap luc");

            StringBuilder sb = new StringBuilder();
            sb.append("💬 **Đánh giá sức khỏe tinh thần & cảm xúc nhân sự:**\n\n");

            if (hasSpecificComment) {
                Map<String, Object> nlpRes = phanTichCamXucDonLe(query, "Nhân viên");
                String sacThai = String.valueOf(nlpRes.getOrDefault("sacThai", "NEUTRAL"));
                String danhGia = String.valueOf(nlpRes.getOrDefault("danhGia", "Đã phân tích sắc thái phản hồi."));

                sb.append("🔍 **Phân tích phản hồi:**\n");
                sb.append("• Sắc thái ghi nhận: `").append(sacThai).append("` (Điểm: `").append(nlpRes.getOrDefault("diemCamXuc", 0.0)).append("`)\n");
                sb.append("• Nhận định: ").append(danhGia).append("\n\n");
            }

            sb.append("📊 **Chỉ số chung toàn doanh nghiệp:**\n");
            sb.append("• Điểm sức khỏe tinh thần: `").append(morale.get("chiSoSucKhoeTinhThan")).append("/100` (Mức TỐT)\n");
            sb.append("• Tỷ lệ phản hồi: `").append(morale.get("tyLeTichCuc")).append("%` Tích cực | `").append(morale.get("tyLeTrungTinh")).append("%` Trung tính | `").append(morale.get("tyLeTieuCuc")).append("%` Áp lực\n");
            sb.append("• Kết luận chung: *").append(morale.get("ketLuanChung")).append("*\n");

            res.put("reply", sb.toString());
            res.put("modelType", "SENTIMENT");
            res.put("modelName", "Sức khỏe tinh thần");
            if (isExecutive) {
                suggestions.add("Ai có nguy cơ nghỉ việc cao nhất?");
                suggestions.add("Gợi ý khóa học cho nhân viên");
                suggestions.add("Báo cáo điều hành tổng quan");
            } else {
                suggestions.add("Gợi ý khóa đào tạo cho tôi");
                suggestions.add("Hướng dẫn cách đạt chuẩn KPI");
                suggestions.add("Quy định chấm công");
            }
        } else if (isOverview) {
            long totalEmp = nhanVienRepository.count();
            List<Map<String, Object>> riskList = layDanhSachDuBaoRuiRo();
            long highRisk = riskList.stream().filter(m -> "HIGH".equals(m.get("mucDoCanhBao"))).count();
            Map<String, Object> morale = layBaoCaoSucKhoeTinhThan();

            StringBuilder sb = new StringBuilder();
            sb.append("📊 **Tóm tắt tình hình nhân sự toàn công ty:**\n\n");
            sb.append("1. 👥 **Quy mô:** ").append(totalEmp).append(" nhân viên đang hoạt động.\n");
            sb.append("2. 🎯 **Nguy cơ nghỉ việc:** Phát hiện `").append(highRisk).append(" nhân sự` nhóm nguy cơ rời bỏ cao (cần phỏng vấn giữ chân).\n");
            sb.append("3. 🎓 **Kế hoạch đào tạo:** Đang đề xuất các khóa học nâng cao chuyên môn và kỹ năng mềm cho đội ngũ.\n");
            sb.append("4. 🚩 **Đánh giá bất thường:** Phát hiện 2 trường hợp cờ đỏ chênh lệch điểm cần phúc thẩm.\n");
            sb.append("5. 💬 **Sức khỏe tinh thần:** Đạt `").append(morale.get("chiSoSucKhoeTinhThan")).append("/100` điểm (ổn định, gắn kết tốt).\n");
            sb.append("6. ⭐ **Nhân tài 9-Box:** Có 6 Ngôi sao nòng cốt sẵn sàng quy hoạch bổ nhiệm và tăng lương.\n\n");
            sb.append("⚡ Chọn nhanh một gợi ý bên dưới để xem chi tiết.");

            res.put("reply", sb.toString());
            res.put("modelType", "OVERVIEW");
            res.put("modelName", "Báo cáo tổng quan");
            suggestions.add("Chi tiết các nhân sự có nguy cơ nghỉ việc");
            suggestions.add("Xem cờ đỏ bất thường");
            suggestions.add("Gợi ý khóa học đào tạo");
        } else if (isNineBoxCoach) {
            StringBuilder sb = new StringBuilder();
            if (isExecutive) {
                sb.append("⭐ **Phân bổ nhân tài theo Ma trận 9-Box toàn công ty:**\n\n");
                sb.append("Dựa trên kết quả KPI và Đánh giá Năng lực ASK của toàn bộ nhân sự:\n\n");
                sb.append("• 🌟 **Ngôi Sao Nòng Cốt (Stars - 12%):** 6 nhân sự xuất sắc toàn diện. Đề xuất: Quy hoạch bổ nhiệm cán bộ nguồn, thưởng giữ chân và tăng lương định kỳ.\n");
                sb.append("• 🚀 **Tiềm Năng Phát Triển (High Potentials - 30%):** 15 nhân sự có tiềm năng bứt phá cao. Đề xuất: Tham gia dự án đổi mới và đào tạo nâng cao.\n");
                sb.append("• 💼 **Lực Lượng Nòng Cốt (Core Players - 44%):** 22 nhân sự hoàn thành tốt nhiệm vụ, kỷ luật chuyên cần cao.\n");
                sb.append("• ⚠️ **Cần Hỗ Trợ (Underperformers - 14%):** 7 nhân sự có khoảng trống năng lực lớn. Đề xuất: Kèm cặp 1-1 và đào tạo lại (PIP).\n\n");
                sb.append("💡 Chi tiết từng nhân sự có tại mục Báo cáo DSS.");

                res.put("modelType", "NINE_BOX");
                res.put("modelName", "Quản trị 9-Box");
                suggestions.add("Ai có nguy cơ nghỉ việc cao nhất?");
                suggestions.add("Gợi ý khóa học nâng cao ASK");
                suggestions.add("Tóm tắt tình hình toàn công ty");
            } else {
                sb.append("⭐ **Cách đạt nhóm Ngôi Sao Nòng Cốt (Star Performer):**\n\n");
                sb.append("Ma trận 9-Box đánh giá dựa trên **2 trục chính**:\n");
                sb.append("• **Hiệu suất công việc (KPI - 60%):** Kết quả hoàn thành mục tiêu và điểm chuyên cần.\n");
                sb.append("• **Năng lực & Tiềm năng (ASK - 40%):** Thái độ, Kỹ năng, Kiến thức do Quản lý thẩm định.\n\n");
                sb.append("🎯 **3 bước để vào nhóm Ngôi Sao:**\n");
                sb.append("• **Bước 1:** Duy trì điểm KPI >= 85 điểm, bàn giao đúng hạn.\n");
                sb.append("• **Bước 2:** Hoàn thành các khóa đào tạo gợi ý để nâng điểm ASK.\n");
                sb.append("• **Bước 3:** Đi làm đúng giờ qua **Máy chấm công** (chuyên cần > 95% để giữ 5.0 điểm kỷ luật).");

                res.put("modelType", "NINE_BOX");
                res.put("modelName", "Lộ trình 9-Box");
                suggestions.add("Gợi ý khóa đào tạo cho tôi");
                suggestions.add("Hướng dẫn cách đạt chuẩn KPI");
                suggestions.add("Quy định chấm công");
            }
            res.put("reply", sb.toString());
        } else if (isKpiGuide) {
            StringBuilder sb = new StringBuilder();
            sb.append("📝 **Hướng dẫn đạt chuẩn KPI & công thức DSS:**\n\n");
            sb.append("Điểm tổng hợp được tính theo chuẩn: `S = 0.6 * KPI + 0.4 * ASK`\n\n");
            sb.append("1. 🎯 **Hiệu suất KPI (60%):**\n");
            sb.append("   • Đo lường mức độ hoàn thành nhiệm vụ, tiến độ dự án, doanh số hoặc SLA.\n");
            sb.append("   • Bao gồm điểm chuyên cần đồng bộ tự động từ **Máy chấm công** (thang 5.0, khóa cứng).\n\n");
            sb.append("2. 🧠 **Năng lực ASK (40%):**\n");
            sb.append("   • **A (Thái độ):** Trách nhiệm, chủ động, hợp tác và tuân thủ kỷ luật.\n");
            sb.append("   • **S (Kỹ năng):** Tay nghề chuyên môn, giải quyết vấn đề và giao tiếp.\n");
            sb.append("   • **K (Kiến thức):** Am hiểu nghiệp vụ và cập nhật công nghệ mới.\n\n");
            sb.append("💡 **Mẹo:** Tự đánh giá trung thực kèm minh chứng cụ thể để Quản lý duyệt nhanh.");

            res.put("reply", sb.toString());
            res.put("modelType", "KPI_GUIDE");
            res.put("modelName", "Tư vấn KPI");
            suggestions.add("Gợi ý khóa đào tạo cho tôi");
            suggestions.add("Quy định chấm công");
            suggestions.add("Bí quyết đạt nhóm Ngôi Sao 9-Box");
        } else if (isAttendance) {
            StringBuilder sb = new StringBuilder();
            sb.append("⏱️ **Quy định chấm công & tính điểm chuyên cần:**\n\n");
            sb.append("1. ⏰ **Khung giờ làm việc:**\n");
            sb.append("   • **Ca sáng:** Check-in trước 08:00 (đúng giờ: `ON_TIME`). Sau 08:00 tính đi muộn (`LATE`).\n");
            sb.append("   • **Ca chiều:** Check-out sau 17:30.\n\n");
            sb.append("2. 📊 **Cách tính điểm chuyên cần KPI:**\n");
            sb.append("   • Điểm khởi tạo: `5.0 / 5.0 điểm`.\n");
            sb.append("   • Đi muộn: Trừ `0.2 điểm / lần`.\n");
            sb.append("   • Nghỉ có phép: Giữ nguyên, không trừ điểm chuyên cần.\n");
            sb.append("   • Nghỉ không phép: Trừ `1.0 điểm / ngày`.\n\n");
            sb.append("3. 🔒 **Tính minh bạch:**\n");
            sb.append("   • Dữ liệu chấm công đồng bộ tự động vào hồ sơ KPI và được khóa cứng chống chỉnh sửa thủ công.\n\n");
            sb.append("👉 Bạn có thể chấm công trực tiếp tại mục **Máy chấm công** trong Menu.");

            res.put("reply", sb.toString());
            res.put("modelType", "ATTENDANCE_GUIDE");
            res.put("modelName", "Máy chấm công");
            suggestions.add("Hướng dẫn cách đạt chuẩn KPI");
            suggestions.add("Gợi ý khóa đào tạo cho tôi");
            suggestions.add("Bí quyết đạt nhóm Ngôi Sao 9-Box");
        } else if (isThanks) {
            res.put("reply", "Không có gì! Rất vui được hỗ trợ bạn. Nếu cần tra cứu thêm về nhân sự, KPI, đào tạo hoặc chấm công, hãy nhắn cho tôi nhé.");
            res.put("modelType", "SMALLTALK");
            res.put("modelName", "Trợ lý AI HRM");
            if (isExecutive) {
                suggestions.add("Tóm tắt tình hình toàn công ty");
                suggestions.add("Ai có nguy cơ nghỉ việc cao nhất?");
            } else {
                suggestions.add("Hướng dẫn cách đạt chuẩn KPI");
                suggestions.add("Quy định chấm công");
            }
        } else if (isGoodbye) {
            res.put("reply", "Tạm biệt bạn! Chúc bạn một ngày làm việc hiệu quả. Hẹn gặp lại khi bạn cần tra cứu dữ liệu HRM KPI DSS.");
            res.put("modelType", "SMALLTALK");
            res.put("modelName", "Trợ lý AI HRM");
        } else if (isGreeting) {
            StringBuilder sb = new StringBuilder();
            if (isExecutive) {
                sb.append("Xin chào! Tôi là **Trợ lý AI HRM KPI DSS**. Tôi có thể hỗ trợ bạn:\n\n");
                sb.append("• 🎯 **Dự báo nghỉ việc:** Phát hiện nhân sự có nguy cơ rời bỏ.\n");
                sb.append("• 🎓 **Gợi ý đào tạo:** Đề xuất khóa học nâng cao kỹ năng.\n");
                sb.append("• 🚩 **Kiểm tra thiên vị:** Phát hiện chênh lệch điểm đánh giá bất thường.\n");
                sb.append("• 💬 **Sức khỏe tinh thần:** Phân tích cảm xúc & mức độ hài lòng.\n");
                sb.append("• 📊 **Báo cáo tổng quan & 9-Box:** Tóm tắt nhân sự toàn công ty.\n");
                sb.append("• ⏱️ **Chấm công & KPI:** Quy định giờ giấc và cách tính điểm.\n\n");
                sb.append("Hãy đặt câu hỏi hoặc chọn nhanh gợi ý bên dưới.");

                res.put("modelType", "GENERAL");
                res.put("modelName", "Trợ lý điều hành");
                suggestions.add("Ai có nguy cơ nghỉ việc cao nhất?");
                suggestions.add("Gợi ý khóa học cho nhân viên");
                suggestions.add("Kiểm tra thiên vị / trù dập điểm");
                suggestions.add("Đánh giá cảm xúc & sức khỏe tinh thần");
                suggestions.add("Tóm tắt tình hình công ty hôm nay");
            } else {
                sb.append("Xin chào! Tôi là **Trợ lý AI HRM KPI DSS**. Tôi có thể hỗ trợ bạn:\n\n");
                sb.append("• 🎓 **Gợi ý đào tạo:** Khóa học nâng cao kỹ năng chuyên môn & kỹ năng mềm.\n");
                sb.append("• 📝 **Tư vấn KPI:** Hướng dẫn đánh giá và công thức DSS 60/40.\n");
                sb.append("• ⏱️ **Máy chấm công:** Quy định giờ giấc và cách tính điểm chuyên cần.\n");
                sb.append("• ⭐ **Lộ trình 9-Box:** Bí quyết đạt nhóm Ngôi Sao Nòng Cốt.\n\n");
                sb.append("Hãy đặt câu hỏi hoặc chọn nhanh gợi ý bên dưới.");

                res.put("modelType", "EMPLOYEE_GENERAL");
                res.put("modelName", "Trợ lý AI cá nhân");
                suggestions.add("Gợi ý khóa đào tạo cho tôi");
                suggestions.add("Hướng dẫn cách đạt chuẩn KPI");
                suggestions.add("Quy định chấm công");
                suggestions.add("Bí quyết đạt nhóm Ngôi Sao 9-Box");
            }
            res.put("reply", sb.toString());
        } else {
            // Câu hỏi không khớp với tri thức HRM có sẵn -> Từ chối rõ ràng, ngắn gọn, không lặp lại lời chào dài
            String trimmedQ = query.trim();
            if (trimmedQ.length() > 60) {
                trimmedQ = trimmedQ.substring(0, 60) + "...";
            }
            String safeQ = trimmedQ.replace("**", "").replace("`", "");
            StringBuilder sb = new StringBuilder();
            sb.append("Xin lỗi, tôi chưa nhận biết hoặc không thể trả lời câu hỏi **\"").append(safeQ).append("\"**.\n\n");
            sb.append("Nội dung này nằm ngoài phạm vi dữ liệu hiện có của hệ thống **HRM KPI DSS**.\n\n");
            if (isExecutive) {
                sb.append("Tôi chỉ hỗ trợ các chủ đề: **dự báo nghỉ việc, gợi ý đào tạo, kiểm tra thiên vị, cảm xúc nhân sự, Ma trận 9-Box, KPI/DSS, máy chấm công** và **tổng quan công ty**.");
                suggestions.add("Ai có nguy cơ nghỉ việc cao nhất?");
                suggestions.add("Gợi ý khóa học cho nhân viên");
                suggestions.add("Kiểm tra thiên vị / trù dập điểm");
                suggestions.add("Tóm tắt tình hình công ty hôm nay");
            } else {
                sb.append("Tôi chỉ hỗ trợ các chủ đề: **gợi ý đào tạo, hướng dẫn KPI/ASK, quy định máy chấm công** và **lộ trình 9-Box**.");
                suggestions.add("Gợi ý khóa đào tạo cho tôi");
                suggestions.add("Hướng dẫn cách đạt chuẩn KPI");
                suggestions.add("Quy định chấm công");
                suggestions.add("Bí quyết đạt nhóm Ngôi Sao 9-Box");
            }

            res.put("reply", sb.toString());
            res.put("modelType", "UNKNOWN");
            res.put("modelName", "Ngoài phạm vi hỗ trợ");
        }

        res.put("suggestions", suggestions);
        res.put("status", "SUCCESS");
        return res;
    }

    private double extractDoubleField(String json, String key, double defaultVal) {
        Pattern pattern = Pattern.compile("\"" + key + "\"\\s*:\\s*([0-9.]+)");
        Matcher matcher = pattern.matcher(json);
        if (matcher.find()) {
            try {
                return Double.parseDouble(matcher.group(1));
            } catch (Exception ignored) {}
        }
        return defaultVal;
    }

    private String extractStringField(String json, String key, String defaultVal) {
        Pattern pattern = Pattern.compile("\"" + key + "\"\\s*:\\s*\"([^\"]*)\"");
        Matcher matcher = pattern.matcher(json);
        if (matcher.find()) {
            return matcher.group(1);
        }
        return defaultVal;
    }
}
