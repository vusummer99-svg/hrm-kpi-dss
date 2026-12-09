package com.hrm.kpi_dss.service;

import com.hrm.kpi_dss.entity.*;
import com.hrm.kpi_dss.repository.*;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.util.*;

@Service
public class DssService {

    public static final String CONFIG_WEIGHTS_KEY = "CONFIG_WEIGHTS";
    private static final BigDecimal DEFAULT_KPI_WEIGHT = new BigDecimal("0.60");
    private static final BigDecimal DEFAULT_ASK_WEIGHT = new BigDecimal("0.40");
    private static final DateTimeFormatter TS_FMT = DateTimeFormatter.ofPattern("dd/MM/yyyy HH:mm:ss");

    private final PhieuDanhGiaRepository phieuDanhGiaRepository;
    private final ChiTietDanhGiaRepository chiTietDanhGiaRepository;
    private final KetQuaDssRepository ketQuaDssRepository;
    private final NhanVienRepository nhanVienRepository;
    private final QuyTacDssRepository quyTacDssRepository;

    public DssService(PhieuDanhGiaRepository phieuDanhGiaRepository,
                      ChiTietDanhGiaRepository chiTietDanhGiaRepository,
                      KetQuaDssRepository ketQuaDssRepository,
                      NhanVienRepository nhanVienRepository,
                      QuyTacDssRepository quyTacDssRepository) {
        this.phieuDanhGiaRepository = phieuDanhGiaRepository;
        this.chiTietDanhGiaRepository = chiTietDanhGiaRepository;
        this.ketQuaDssRepository = ketQuaDssRepository;
        this.nhanVienRepository = nhanVienRepository;
        this.quyTacDssRepository = quyTacDssRepository;
    }

    /**
     * Đọc cặp trọng số (KPI, ASK) đang lưu tại dòng CONFIG_WEIGHTS của bảng dbo.quy_tac_dss.
     * Nếu chưa có trong DB thì dùng chuẩn 0.60 / 0.40.
     */
    public BigDecimal[] layTrongSoHienTai() {
        List<QuyTacDss> rules = quyTacDssRepository.findAll();
        for (QuyTacDss r : rules) {
            if (CONFIG_WEIGHTS_KEY.equalsIgnoreCase(r.getPhanLoai9Box())
                    && r.getDiemKpiToiThieu() != null
                    && r.getDiemNangLucToiThieu() != null) {
                BigDecimal wKpi = r.getDiemKpiToiThieu();
                BigDecimal wAsk = r.getDiemNangLucToiThieu();
                if (isValidWeightPair(wKpi, wAsk)) {
                    return new BigDecimal[]{
                            wKpi.setScale(2, RoundingMode.HALF_UP),
                            wAsk.setScale(2, RoundingMode.HALF_UP)
                    };
                }
            }
        }
        return new BigDecimal[]{DEFAULT_KPI_WEIGHT, DEFAULT_ASK_WEIGHT};
    }

    public boolean isValidWeightPair(BigDecimal wKpi, BigDecimal wAsk) {
        if (wKpi == null || wAsk == null) return false;
        if (wKpi.compareTo(BigDecimal.ZERO) <= 0 || wAsk.compareTo(BigDecimal.ZERO) <= 0) return false;
        BigDecimal sum = wKpi.add(wAsk);
        return sum.subtract(BigDecimal.ONE).abs().compareTo(new BigDecimal("0.01")) <= 0;
    }

    /**
     * Trả thông tin cấu hình trọng số DSS hiện tại (lưu tại dbo.quy_tac_dss) và mô tả ngưỡng 9-Box.
     */
    public Map<String, Object> layCauHinhDss() {
        List<QuyTacDss> allRules = quyTacDssRepository.findAllByOrderByDiemKpiToiThieuDescDiemNangLucToiThieuDesc();
        QuyTacDss configRow = null;
        List<Map<String, Object>> boxRules = new ArrayList<>();

        for (QuyTacDss r : allRules) {
            if (CONFIG_WEIGHTS_KEY.equalsIgnoreCase(r.getPhanLoai9Box())) {
                configRow = r;
            } else {
                Map<String, Object> item = new LinkedHashMap<>();
                item.put("idQuyTac", r.getIdQuyTac());
                item.put("diemKpiToiThieu", r.getDiemKpiToiThieu());
                item.put("diemNangLucToiThieu", r.getDiemNangLucToiThieu());
                item.put("phanLoai9Box", r.getPhanLoai9Box());
                item.put("deXuatQuyetSach", r.getDeXuatQuyetSach());
                boxRules.add(item);
            }
        }

        BigDecimal wKpi = (configRow != null && isValidWeightPair(configRow.getDiemKpiToiThieu(), configRow.getDiemNangLucToiThieu()))
                ? configRow.getDiemKpiToiThieu().setScale(2, RoundingMode.HALF_UP)
                : DEFAULT_KPI_WEIGHT;
        BigDecimal wAsk = (configRow != null && isValidWeightPair(configRow.getDiemKpiToiThieu(), configRow.getDiemNangLucToiThieu()))
                ? configRow.getDiemNangLucToiThieu().setScale(2, RoundingMode.HALF_UP)
                : DEFAULT_ASK_WEIGHT;

        int kpiPct = wKpi.multiply(BigDecimal.valueOf(100)).setScale(0, RoundingMode.HALF_UP).intValue();
        int askPct = 100 - kpiPct;

        int ratioOption = -1;
        if (kpiPct == 60 && askPct == 40) ratioOption = 0;
        else if (kpiPct == 70 && askPct == 30) ratioOption = 1;
        else if (kpiPct == 50 && askPct == 50) ratioOption = 2;

        Map<String, Object> res = new LinkedHashMap<>();
        res.put("success", true);
        res.put("trongSoKpi", wKpi);
        res.put("trongSoAsk", wAsk);
        res.put("kpiPercent", kpiPct);
        res.put("askPercent", askPct);
        res.put("ratioOption", ratioOption);
        res.put("congThuc", "S = " + wKpi + " * KPI + " + wAsk + " * ASK");
        res.put("source", configRow != null ? "DB_QUY_TAC_DSS" : "DEFAULT_60_40");
        res.put("moTa", configRow != null ? configRow.getDeXuatQuyetSach() : "Cấu hình chuẩn mặc định 60% KPI + 40% ASK");
        res.put("soQuyTac9Box", boxRules.size());
        res.put("quyTac9Box", boxRules);
        return res;
    }

    /**
     * Giám đốc (GIAM_DOC) cập nhật trọng số KPI/ASK thật xuống bảng dbo.quy_tac_dss (dòng CONFIG_WEIGHTS)
     * và tùy chọn tính lại điểm tổng hợp cho các bản ghi ket_qua_dss hiện có.
     */
    @Transactional
    public Map<String, Object> capNhatCauHinhDss(BigDecimal kpiWeight,
                                                BigDecimal askWeight,
                                                boolean recalculateExisting,
                                                String updatedBy) {
        if (kpiWeight == null || askWeight == null) {
            throw new IllegalArgumentException("trongSoKpi và trongSoAsk là bắt buộc.");
        }
        // Hỗ trợ cả client gửi dạng 60/40 hoặc 0.60/0.40
        BigDecimal normKpi = kpiWeight.compareTo(BigDecimal.ONE) > 0
                ? kpiWeight.divide(BigDecimal.valueOf(100), 2, RoundingMode.HALF_UP)
                : kpiWeight.setScale(2, RoundingMode.HALF_UP);
        BigDecimal normAsk = askWeight.compareTo(BigDecimal.ONE) > 0
                ? askWeight.divide(BigDecimal.valueOf(100), 2, RoundingMode.HALF_UP)
                : askWeight.setScale(2, RoundingMode.HALF_UP);

        if (!isValidWeightPair(normKpi, normAsk)) {
            throw new IllegalArgumentException("Trọng số KPI và ASK phải > 0 và có tổng bằng 1.00 (100%).");
        }

        int kpiPct = normKpi.multiply(BigDecimal.valueOf(100)).setScale(0, RoundingMode.HALF_UP).intValue();
        int askPct = 100 - kpiPct;
        String actor = (updatedBy != null && !updatedBy.isBlank()) ? updatedBy : "GIAM_DOC";
        String note = "Cấu hình tỷ trọng DSS: " + kpiPct + "% KPI + " + askPct + "% ASK (cập nhật bởi "
                + actor + " lúc " + LocalDateTime.now().format(TS_FMT) + ")";
        if (note.length() > 255) {
            note = note.substring(0, 255);
        }

        QuyTacDss configRow = quyTacDssRepository.findAll().stream()
                .filter(r -> CONFIG_WEIGHTS_KEY.equalsIgnoreCase(r.getPhanLoai9Box()))
                .findFirst()
                .orElseGet(QuyTacDss::new);
        configRow.setPhanLoai9Box(CONFIG_WEIGHTS_KEY);
        configRow.setDiemKpiToiThieu(normKpi);
        configRow.setDiemNangLucToiThieu(normAsk);
        configRow.setDeXuatQuyetSach(note);
        quyTacDssRepository.save(configRow);

        int recalculated = 0;
        if (recalculateExisting) {
            List<KetQuaDss> existing = ketQuaDssRepository.findAll();
            for (KetQuaDss kq : existing) {
                BigDecimal newScore = kq.getTongDiemKpi().multiply(normKpi)
                        .add(kq.getTongDiemNangLuc().multiply(normAsk))
                        .setScale(2, RoundingMode.HALF_UP);
                kq.setDiemDanhGiaChung(newScore);
                kq.setNgayTinhToan(LocalDateTime.now());
                ketQuaDssRepository.save(kq);
                recalculated++;
            }
        }

        Map<String, Object> res = layCauHinhDss();
        res.put("recalculatedCount", recalculated);
        res.put("message", "Đã lưu tỷ trọng " + kpiPct + "% KPI + " + askPct
                + "% ASK vào bảng quy_tac_dss" + (recalculated > 0 ? " và cập nhật lại " + recalculated + " kết quả DSS." : "."));
        return res;
    }

    /**
     * Kích hoạt Thuật toán Hỗ trợ Ra quyết định (DSS Engine) cho 1 Phiếu đánh giá
     * sử dụng trọng số động từ bảng dbo.quy_tac_dss.
     */
    @Transactional
    public KetQuaDss tinhToanVaRaQuyetDinhDss(Integer idPhieuDanhGia) {
        return tinhToanVaRaQuyetDinhDss(idPhieuDanhGia, "COMPLETED");
    }

    @Transactional
    public KetQuaDss tinhToanVaRaQuyetDinhDss(Integer idPhieuDanhGia, String targetStatus) {
        PhieuDanhGia phieu = phieuDanhGiaRepository.findById(idPhieuDanhGia)
                .orElseThrow(() -> new RuntimeException("Không tìm thấy phiếu đánh giá ID: " + idPhieuDanhGia));

        List<ChiTietDanhGia> chiTiets = chiTietDanhGiaRepository.findByIdPhieuDanhGia(idPhieuDanhGia);

        BigDecimal tongDiemKpi = BigDecimal.ZERO;
        BigDecimal tongTrongSoKpi = BigDecimal.ZERO;
        int countKpi = 0;

        BigDecimal tongDiemNangLuc = BigDecimal.ZERO;
        BigDecimal tongTrongSoNangLuc = BigDecimal.ZERO;
        int countNangLuc = 0;

        for (ChiTietDanhGia ct : chiTiets) {
            BigDecimal diem = ct.getDiemTongKet() != null ? ct.getDiemTongKet() :
                    (ct.getDiemQuanLyCham() != null ? ct.getDiemQuanLyCham() : ct.getDiemTuCham());

            if (diem == null) diem = BigDecimal.valueOf(3.0);

            BigDecimal trongSo = ct.getTrongSo() != null && ct.getTrongSo().compareTo(BigDecimal.ZERO) > 0 ?
                    ct.getTrongSo() : BigDecimal.ONE;

            if (ct.getIdTieuChi() != null) {
                tongDiemKpi = tongDiemKpi.add(diem.multiply(trongSo));
                tongTrongSoKpi = tongTrongSoKpi.add(trongSo);
                countKpi++;
            } else if (ct.getIdNangLuc() != null) {
                tongDiemNangLuc = tongDiemNangLuc.add(diem.multiply(trongSo));
                tongTrongSoNangLuc = tongTrongSoNangLuc.add(trongSo);
                countNangLuc++;
            }
        }

        BigDecimal[] weights = layTrongSoHienTai();
        BigDecimal wKpi = weights[0];
        BigDecimal wAsk = weights[1];

        Optional<KetQuaDss> existingOpt = ketQuaDssRepository.findByIdPhieuDanhGia(idPhieuDanhGia);
        BigDecimal diemKpiFinal = (countKpi > 0 && tongTrongSoKpi.compareTo(BigDecimal.ZERO) > 0)
                ? tongDiemKpi.divide(tongTrongSoKpi, 2, RoundingMode.HALF_UP)
                : existingOpt.map(KetQuaDss::getTongDiemKpi).orElse(BigDecimal.valueOf(3.0));

        BigDecimal diemNangLucFinal = (countNangLuc > 0 && tongTrongSoNangLuc.compareTo(BigDecimal.ZERO) > 0)
                ? tongDiemNangLuc.divide(tongTrongSoNangLuc, 2, RoundingMode.HALF_UP)
                : existingOpt.map(KetQuaDss::getTongDiemNangLuc).orElse(BigDecimal.valueOf(3.0));

        BigDecimal diemChung = diemKpiFinal.multiply(wKpi)
                .add(diemNangLucFinal.multiply(wAsk))
                .setScale(2, RoundingMode.HALF_UP);

        Map<String, String> decision = xacDinhViTri9BoxVaDeXuat(diemKpiFinal, diemNangLucFinal);

        KetQuaDss ketQua = existingOpt.orElseGet(KetQuaDss::new);
        ketQua.setIdPhieuDanhGia(idPhieuDanhGia);
        ketQua.setTongDiemKpi(diemKpiFinal);
        ketQua.setTongDiemNangLuc(diemNangLucFinal);
        ketQua.setDiemDanhGiaChung(diemChung);
        ketQua.setViTri9Box(decision.get("viTri9Box"));
        ketQua.setDeXuat(decision.get("deXuat"));
        ketQua.setNgayTinhToan(LocalDateTime.now());

        KetQuaDss saved = ketQuaDssRepository.save(ketQua);

        phieu.setTrangThai((targetStatus != null && !targetStatus.isBlank()) ? targetStatus : "COMPLETED");
        phieuDanhGiaRepository.save(phieu);

        return saved;
    }

    /**
     * Giám đốc (GIAM_DOC) phê duyệt chốt cuối toàn bộ phiếu đánh giá đã nộp / đã chấm quản lý xuống SQL Server.
     * Bỏ qua phiếu của chính người duyệt và phiếu DRAFT chưa nộp.
     */
    @Transactional
    public Map<String, Object> duyetToanBoQuyetSachDss(Integer idKyDanhGia, Integer approverUserId, String approverName) {
        List<PhieuDanhGia> all = phieuDanhGiaRepository.findAll();
        BigDecimal[] weights = layTrongSoHienTai();

        int soPhieuMoiDuyet = 0;
        int soPhieuChotCuoiBod = 0;
        int soPhieuDaDuyetTruocDo = 0;
        int soPhieuNhapBoQua = 0;
        int soPhieuChinhChuBoQua = 0;

        for (PhieuDanhGia p : all) {
            if (idKyDanhGia != null && !idKyDanhGia.equals(p.getIdKyDanhGia())) {
                continue;
            }
            if (approverUserId != null && approverUserId.equals(p.getIdNhanVien())) {
                soPhieuChinhChuBoQua++;
                continue;
            }
            String st = p.getTrangThai() != null ? p.getTrangThai().trim().toUpperCase() : "DRAFT";
            if ("SELF_SUBMITTED".equals(st) || "MANAGER_APPROVED".equals(st)) {
                tinhToanVaRaQuyetDinhDss(p.getIdPhieuDanhGia(), "BOD_APPROVED");
                soPhieuMoiDuyet++;
            } else if ("COMPLETED".equals(st)) {
                tinhToanVaRaQuyetDinhDss(p.getIdPhieuDanhGia(), "BOD_APPROVED");
                soPhieuChotCuoiBod++;
            } else if ("BOD_APPROVED".equals(st)) {
                tinhToanVaRaQuyetDinhDss(p.getIdPhieuDanhGia(), "BOD_APPROVED");
                soPhieuDaDuyetTruocDo++;
            } else {
                soPhieuNhapBoQua++;
            }
        }

        int tongDaXuLy = soPhieuMoiDuyet + soPhieuChotCuoiBod + soPhieuDaDuyetTruocDo;
        String approvedAt = LocalDateTime.now().format(TS_FMT);
        String msg = "Đã phê duyệt chốt quyết sách BOD xuống SQL Server: "
                + soPhieuMoiDuyet + " phiếu chờ duyệt mới, "
                + soPhieuChotCuoiBod + " phiếu chốt cuối BOD, "
                + soPhieuDaDuyetTruocDo + " phiếu đã đồng bộ lại điểm"
                + (soPhieuNhapBoQua > 0 ? " (bỏ qua " + soPhieuNhapBoQua + " phiếu nháp DRAFT)." : ".");

        Map<String, Object> res = new LinkedHashMap<>();
        res.put("success", true);
        res.put("soPhieuMoiDuyet", soPhieuMoiDuyet);
        res.put("soPhieuChotCuoiBod", soPhieuChotCuoiBod);
        res.put("soPhieuDaDuyetTruocDo", soPhieuDaDuyetTruocDo);
        res.put("soPhieuNhapBoQua", soPhieuNhapBoQua);
        res.put("soPhieuChinhChuBoQua", soPhieuChinhChuBoQua);
        res.put("tongDaXuLy", tongDaXuLy);
        res.put("trongSoKpi", weights[0]);
        res.put("trongSoAsk", weights[1]);
        res.put("nguoiDuyet", approverName != null ? approverName : "GIAM_DOC");
        res.put("thoiGianDuyet", approvedAt);
        res.put("message", msg);
        return res;
    }

    /**
     * Phân loại Ma trận 9-Box: ưu tiên đối chiếu các dòng quy tắc thật trong bảng dbo.quy_tac_dss
     * (bỏ qua dòng CONFIG_WEIGHTS); fallback về chuẩn 9-Box (ngưỡng 4.0 / 3.0) nếu bảng chưa có luật 9-Box.
     */
    public Map<String, String> xacDinhViTri9BoxVaDeXuat(BigDecimal kpi, BigDecimal nangLuc) {
        List<QuyTacDss> dbRules = quyTacDssRepository.findAllByOrderByDiemKpiToiThieuDescDiemNangLucToiThieuDesc()
                .stream()
                .filter(r -> r.getPhanLoai9Box() != null && !CONFIG_WEIGHTS_KEY.equalsIgnoreCase(r.getPhanLoai9Box()))
                .toList();

        for (QuyTacDss rule : dbRules) {
            if (kpi.compareTo(rule.getDiemKpiToiThieu()) >= 0
                    && nangLuc.compareTo(rule.getDiemNangLucToiThieu()) >= 0) {
                Map<String, String> matched = new HashMap<>();
                matched.put("viTri9Box", rule.getPhanLoai9Box());
                matched.put("deXuat", rule.getDeXuatQuyetSach());
                return matched;
            }
        }

        double k = kpi.doubleValue();
        double n = nangLuc.doubleValue();
        String viTri;
        String deXuat;

        if (k >= 4.0 && n >= 4.0) {
            viTri = "Star (Ngôi sao)";
            deXuat = "Quy hoạch cán bộ nguồn cấp tốc, đề xuất thăng chức và tăng 15-20% lương cơ bản.";
        } else if (k >= 4.0 && n >= 3.0) {
            viTri = "High Performer (Chuyên gia hiệu suất)";
            deXuat = "Khen thưởng thành tích xuất sắc, bồi dưỡng thêm kỹ năng quản lý và lãnh đạo.";
        } else if (k >= 4.0 && n < 3.0) {
            viTri = "Solid Professional (Chuyên môn vững chắc)";
            deXuat = "Duy trì vị trí chuyên môn hiện tại, kèm cặp nâng cao các kỹ năng mềm còn hạn chế.";
        } else if (k >= 3.0 && n >= 4.0) {
            viTri = "High Potential (Tiềm năng cao)";
            deXuat = "Giao thêm thử thách và dự án quan trọng để khai phóng toàn diện năng lực.";
        } else if (k >= 3.0 && n >= 3.0) {
            viTri = "Core Player (Trụ cột công ty)";
            deXuat = "Giữ vững vị trí nòng cốt, áp dụng chính sách phúc lợi và khen thưởng quý đều đặn.";
        } else if (k >= 3.0 && n < 3.0) {
            viTri = "Effective (Nhân viên trung bình)";
            deXuat = "Bổ sung các khóa đào tạo nâng cao năng lực, theo dõi sát tiến độ hoàn thành chỉ tiêu.";
        } else if (k < 3.0 && n >= 4.0) {
            viTri = "Enigma (Chưa phát huy)";
            deXuat = "Phỏng vấn tìm hiểu trở ngại hiệu suất, xem xét chuyển giao công việc hoặc phòng ban phù hợp hơn.";
        } else if (k < 3.0 && n >= 3.0) {
            viTri = "Dilemma (Cần cải thiện)";
            deXuat = "Thiết lập kế hoạch cải thiện hiệu suất công việc (PIP) thời hạn 3 tháng.";
        } else {
            viTri = "Risk (Nguy cơ đào thải)";
            deXuat = "Cảnh báo nghiêm túc về hiệu suất; xem xét tinh giản hoặc sắp xếp công việc phù hợp hơn.";
        }

        Map<String, String> result = new HashMap<>();
        result.put("viTri9Box", viTri);
        result.put("deXuat", deXuat);
        return result;
    }

    /**
     * Lấy dữ liệu phân bố toàn diện ma trận 9-Box phục vụ vẽ biểu đồ trên Dashboard (chỉ GIAM_DOC).
     */
    public Map<String, Object> layThongKeMaTran9Box() {
        List<KetQuaDss> allResults = ketQuaDssRepository.findAll();
        Map<String, List<Map<String, Object>>> boxGroups = new LinkedHashMap<>();

        String[] boxNames = {
                "Star (Ngôi sao)", "High Performer (Chuyên gia hiệu suất)", "Solid Professional (Chuyên môn vững chắc)",
                "High Potential (Tiềm năng cao)", "Core Player (Trụ cột công ty)", "Effective (Nhân viên trung bình)",
                "Enigma (Chưa phát huy)", "Dilemma (Cần cải thiện)", "Risk (Nguy cơ đào thải)"
        };

        for (String box : boxNames) {
            boxGroups.put(box, new ArrayList<>());
        }

        double sumScore = 0.0;
        int scoredCount = 0;

        for (KetQuaDss kq : allResults) {
            Optional<PhieuDanhGia> phieuOpt = phieuDanhGiaRepository.findById(kq.getIdPhieuDanhGia());
            if (phieuOpt.isPresent()) {
                PhieuDanhGia phieu = phieuOpt.get();
                Optional<NhanVien> nvOpt = nhanVienRepository.findById(phieu.getIdNhanVien());
                if (nvOpt.isPresent()) {
                    NhanVien nv = nvOpt.get();
                    Map<String, Object> empData = new HashMap<>();
                    empData.put("idNhanVien", nv.getIdNhanVien());
                    empData.put("idPhongBan", nv.getIdPhongBan());
                    empData.put("hoTen", nv.getHoTen());
                    empData.put("email", nv.getEmail());
                    empData.put("trangThai", phieu.getTrangThai());
                    empData.put("diemKpi", kq.getTongDiemKpi());
                    empData.put("diemNangLuc", kq.getTongDiemNangLuc());
                    empData.put("diemChung", kq.getDiemDanhGiaChung());
                    empData.put("deXuat", kq.getDeXuat());

                    if (kq.getDiemDanhGiaChung() != null) {
                        sumScore += kq.getDiemDanhGiaChung().doubleValue();
                        scoredCount++;
                    }

                    String viTri = kq.getViTri9Box();
                    boxGroups.computeIfAbsent(viTri, k -> new ArrayList<>()).add(empData);
                }
            }
        }

        BigDecimal[] weights = layTrongSoHienTai();
        Map<String, Object> response = new HashMap<>();
        response.put("totalAssessed", allResults.size());
        response.put("averageScore", scoredCount > 0
                ? BigDecimal.valueOf(sumScore / scoredCount).setScale(2, RoundingMode.HALF_UP)
                : BigDecimal.ZERO);
        response.put("trongSoKpi", weights[0]);
        response.put("trongSoAsk", weights[1]);
        response.put("matrix", boxGroups);
        return response;
    }

    /**
     * Lấy kết quả DSS theo ID nhân viên
     */
    public Optional<Map<String, Object>> layKetQuaDssNhanVien(Integer idNhanVien) {
        List<PhieuDanhGia> phieus = phieuDanhGiaRepository.findByIdNhanVien(idNhanVien);
        if (phieus.isEmpty()) return Optional.empty();

        PhieuDanhGia phieuMoiNhat = phieus.get(phieus.size() - 1);
        Optional<KetQuaDss> kqOpt = ketQuaDssRepository.findByIdPhieuDanhGia(phieuMoiNhat.getIdPhieuDanhGia());
        if (kqOpt.isEmpty()) return Optional.empty();

        KetQuaDss kq = kqOpt.get();
        NhanVien nv = nhanVienRepository.findById(idNhanVien).orElse(null);
        BigDecimal[] weights = layTrongSoHienTai();

        Map<String, Object> res = new HashMap<>();
        res.put("idNhanVien", idNhanVien);
        res.put("hoTen", nv != null ? nv.getHoTen() : "");
        res.put("idPhieuDanhGia", phieuMoiNhat.getIdPhieuDanhGia());
        res.put("trangThai", phieuMoiNhat.getTrangThai());
        res.put("tongDiemKpi", kq.getTongDiemKpi());
        res.put("tongDiemNangLuc", kq.getTongDiemNangLuc());
        res.put("diemDanhGiaChung", kq.getDiemDanhGiaChung());
        res.put("trongSoKpi", weights[0]);
        res.put("trongSoAsk", weights[1]);
        res.put("viTri9Box", kq.getViTri9Box());
        res.put("deXuat", kq.getDeXuat());
        res.put("ngayTinhToan", kq.getNgayTinhToan());

        return Optional.of(res);
    }
}
