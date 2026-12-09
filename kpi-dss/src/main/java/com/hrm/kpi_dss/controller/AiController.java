package com.hrm.kpi_dss.controller;

import com.hrm.kpi_dss.entity.DuBaoNghiViecAi;
import com.hrm.kpi_dss.entity.NhanVien;
import com.hrm.kpi_dss.repository.NhanVienRepository;
import com.hrm.kpi_dss.security.AuthUser;
import com.hrm.kpi_dss.security.RbacResponses;
import com.hrm.kpi_dss.service.AiService;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.*;
import java.util.stream.Collectors;

@RestController
@RequestMapping("/api/ai")
@CrossOrigin(origins = "*")
public class AiController {

    private final AiService aiService;
    private final NhanVienRepository nhanVienRepository;

    public AiController(AiService aiService, NhanVienRepository nhanVienRepository) {
        this.aiService = aiService;
        this.nhanVienRepository = nhanVienRepository;
    }

    private Set<Integer> getDepartmentEmployeeIds(Integer deptId) {
        if (deptId == null) return Collections.emptySet();
        return nhanVienRepository.findByIdPhongBan(deptId).stream()
                .map(NhanVien::getIdNhanVien)
                .collect(Collectors.toSet());
    }

    private boolean isInDepartment(Integer employeeId, Integer deptId) {
        if (employeeId == null || deptId == null) return false;
        return nhanVienRepository.findById(employeeId)
                .map(nv -> deptId.equals(nv.getIdPhongBan()))
                .orElse(false);
    }

    // =========================================================================
    // 1. MÔ HÌNH DỰ BÁO NGHỈ VIỆC (RANDOM FOREST)
    //    GIAM_DOC: toàn công ty | TRUONG_PHONG: chỉ phòng mình | ADMIN/NHAN_VIEN: 403
    // =========================================================================
    @GetMapping("/du-bao/danh-sach")
    public ResponseEntity<?> getDuBaoList(HttpServletRequest request) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (auth.isGiamDoc()) {
            return ResponseEntity.ok(aiService.layDanhSachDuBaoRuiRo());
        }
        if (auth.isTruongPhong()) {
            Set<Integer> deptIds = getDepartmentEmployeeIds(auth.idPhongBan());
            List<Map<String, Object>> filtered = aiService.layDanhSachDuBaoRuiRo().stream()
                    .filter(item -> {
                        Object rawId = item.get("idNhanVien");
                        if (rawId instanceof Number num) {
                            return deptIds.contains(num.intValue());
                        }
                        return false;
                    })
                    .toList();
            return ResponseEntity.ok(filtered);
        }
        return RbacResponses.forbidden("Bạn không có quyền xem danh sách dự báo nguy cơ nghỉ việc.");
    }

    @GetMapping("/du-bao/nhan-vien/{idNhanVien}")
    public ResponseEntity<?> getDuBaoByEmployee(HttpServletRequest request, @PathVariable Integer idNhanVien) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isGiamDoc() && !(auth.isTruongPhong() && isInDepartment(idNhanVien, auth.idPhongBan()))) {
            return RbacResponses.forbidden("Bạn không có quyền xem dự báo nghỉ việc của nhân viên này.");
        }
        return aiService.layDuBaoTheoNhanVien(idNhanVien)
                .<ResponseEntity<?>>map(ResponseEntity::ok)
                .orElseGet(() -> ResponseEntity.notFound().build());
    }

    @PostMapping("/du-bao/kich-hoat/{idNhanVien}")
    public ResponseEntity<?> triggerAiForEmployee(HttpServletRequest request, @PathVariable Integer idNhanVien) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isGiamDoc()) {
            return RbacResponses.forbidden("Chỉ Ban Giám Đốc (GIAM_DOC) mới có quyền kích hoạt dự báo AI.");
        }
        DuBaoNghiViecAi result = aiService.goiAiDuBaoNhanVien(idNhanVien);
        return ResponseEntity.ok(result);
    }

    @PostMapping("/du-bao/dong-bo-toan-bo")
    public ResponseEntity<Map<String, Object>> syncAllEmployees(HttpServletRequest request) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isGiamDoc()) {
            return RbacResponses.forbidden("Chỉ Ban Giám Đốc (GIAM_DOC) mới có quyền đồng bộ dự báo AI toàn công ty.");
        }
        int synced = aiService.dongBoDuBaoToanCongTy();
        Map<String, Object> res = new HashMap<>();
        res.put("status", "SUCCESS");
        res.put("totalSynced", synced);
        res.put("message", "Đã đồng bộ dự báo nguy cơ nghỉ việc từ Python AI Service cho toàn bộ nhân sự!");
        return ResponseEntity.ok(res);
    }

    // =========================================================================
    // 2. MÔ HÌNH GỢI Ý ĐÀO TẠO CÁ NHÂN HÓA (KNN)
    //    GIAM_DOC: mọi NV | TRUONG_PHONG: mình + phòng mình | NHAN_VIEN: chính mình | ADMIN: 403
    // =========================================================================
    @GetMapping("/training-recommendations/{idNhanVien}")
    public ResponseEntity<Map<String, Object>> getTrainingRecommendations(HttpServletRequest request,
                                                                          @PathVariable Integer idNhanVien) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (auth.isAdmin()) {
            return RbacResponses.forbidden("Quản trị viên (ADMIN) không có quyền truy cập gợi ý đào tạo nhân sự.");
        }
        if (auth.isNhanVien() && !auth.isSameUser(idNhanVien)) {
            return RbacResponses.forbidden("Bạn chỉ được xem gợi ý khóa đào tạo của chính mình.");
        }
        if (auth.isTruongPhong() && !auth.isSameUser(idNhanVien) && !isInDepartment(idNhanVien, auth.idPhongBan())) {
            return RbacResponses.forbidden("Trưởng phòng chỉ được xem gợi ý đào tạo của bản thân và nhân viên phòng mình.");
        }
        return ResponseEntity.ok(aiService.layGoiYDaoTaoKnn(idNhanVien));
    }

    // =========================================================================
    // 3. MÔ HÌNH PHÁT HIỆN BẤT THƯỜNG & THIÊN VỊ (ISOLATION FOREST)
    //    ĐỘC QUYỀN GIAM_DOC (BOD)
    // =========================================================================
    @GetMapping("/anomalies")
    public ResponseEntity<?> getAnomalies(HttpServletRequest request) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isGiamDoc()) {
            return RbacResponses.forbidden("Mô hình phát hiện thiên vị & bất thường chấm điểm chỉ dành riêng cho Ban Giám Đốc (GIAM_DOC).");
        }
        return ResponseEntity.ok(aiService.layDanhSachBatThuongIsolationForest());
    }

    // =========================================================================
    // 4. MÔ HÌNH PHÂN TÍCH CẢM XÚC PHẢN HỒI 360 ĐỘ (NLP)
    //    Báo cáo toàn công ty: chỉ GIAM_DOC | Phân tích câu đơn lẻ: GIAM_DOC, TRUONG_PHONG, NHAN_VIEN
    // =========================================================================
    @GetMapping("/sentiment/report")
    public ResponseEntity<Map<String, Object>> getSentimentMoraleReport(HttpServletRequest request) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isGiamDoc()) {
            return RbacResponses.forbidden("Chỉ Ban Giám Đốc (GIAM_DOC) mới có quyền xem báo cáo cảm xúc 360° toàn công ty.");
        }
        return ResponseEntity.ok(aiService.layBaoCaoSucKhoeTinhThan());
    }

    @PostMapping("/sentiment/analyze")
    public ResponseEntity<Map<String, Object>> analyzeFeedbackComment(HttpServletRequest request,
                                                                      @RequestBody(required = false) Map<String, String> body) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (auth.isAdmin()) {
            return RbacResponses.forbidden("Quản trị viên (ADMIN) không sử dụng chức năng phân tích phản hồi nhân sự.");
        }
        String text = body != null ? body.getOrDefault("noiDung", "") : "";
        String name = (body != null && body.get("hoTen") != null && !body.get("hoTen").isBlank())
                ? body.get("hoTen")
                : auth.username();
        return ResponseEntity.ok(aiService.phanTichCamXucDonLe(text, name));
    }

    // =========================================================================
    // 5. TRỢ LÝ CHATBOT AI (SUY RA QUYỀN LÃNH ĐẠO HOÀN TOÀN TỪ TOKEN PHÍA SERVER)
    //    TUYỆT ĐỐI KHÔNG đọc cờ isExecutive từ JSON body và KHÔNG mặc định true!
    // =========================================================================
    @PostMapping("/chat")
    public ResponseEntity<Map<String, Object>> chatWithHrmAi(HttpServletRequest request,
                                                             @RequestBody(required = false) Map<String, Object> body) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();

        String message = (body != null && body.get("message") != null)
                ? String.valueOf(body.get("message"))
                : "";
        boolean isExecutive = auth.isGiamDoc(); // Chỉ GIAM_DOC được truy vấn dữ liệu lãnh đạo toàn công ty
        Integer contextUserId = auth.userId();
        return ResponseEntity.ok(aiService.xuLyChatHrmAi(message, contextUserId, isExecutive));
    }
}
