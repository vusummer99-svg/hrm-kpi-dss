package com.hrm.kpi_dss.controller;

import com.hrm.kpi_dss.entity.KetQuaDss;
import com.hrm.kpi_dss.repository.NhanVienRepository;
import com.hrm.kpi_dss.security.AuthUser;
import com.hrm.kpi_dss.security.RbacResponses;
import com.hrm.kpi_dss.service.DssService;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.math.BigDecimal;
import java.util.Map;

@RestController
@RequestMapping("/api/dss")
@CrossOrigin(origins = "*")
public class DssController {

    private final DssService dssService;
    private final NhanVienRepository nhanVienRepository;

    public DssController(DssService dssService, NhanVienRepository nhanVienRepository) {
        this.dssService = dssService;
        this.nhanVienRepository = nhanVienRepository;
    }

    /**
     * Đọc cấu hình tỷ trọng KPI/ASK hiện tại từ dbo.quy_tac_dss (chỉ đọc cho mọi tài khoản đã đăng nhập).
     */
    @GetMapping("/config")
    public ResponseEntity<Map<String, Object>> getDssConfig(HttpServletRequest request) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        return ResponseEntity.ok(dssService.layCauHinhDss());
    }

    /**
     * Cập nhật trọng số KPI/ASK động xuống dòng CONFIG_WEIGHTS trong dbo.quy_tac_dss (chỉ GIAM_DOC).
     */
    @PutMapping("/config")
    public ResponseEntity<Map<String, Object>> updateDssConfig(HttpServletRequest request,
                                                               @RequestBody(required = false) Map<String, Object> body) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isGiamDoc()) {
            return RbacResponses.forbidden("Chỉ Ban Giám Đốc (GIAM_DOC) mới có quyền cấu hình tham số trọng số DSS.");
        }
        if (body == null || body.get("trongSoKpi") == null || body.get("trongSoAsk") == null) {
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", "Vui lòng cung cấp trongSoKpi và trongSoAsk (tổng bằng 1.0 hoặc 100)."
            ));
        }
        try {
            BigDecimal wKpi = new BigDecimal(body.get("trongSoKpi").toString().trim());
            BigDecimal wAsk = new BigDecimal(body.get("trongSoAsk").toString().trim());
            boolean recalculate = body.get("recalculateExisting") == null
                    || Boolean.parseBoolean(body.get("recalculateExisting").toString());
            return ResponseEntity.ok(dssService.capNhatCauHinhDss(wKpi, wAsk, recalculate, auth.username()));
        } catch (IllegalArgumentException e) {
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", e.getMessage()
            ));
        }
    }

    /**
     * Ma trận 9-Box toàn công ty (chỉ GIAM_DOC).
     */
    @GetMapping("/matrix")
    public ResponseEntity<Map<String, Object>> get9BoxMatrix(HttpServletRequest request) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isGiamDoc()) {
            return RbacResponses.forbidden("Chỉ Ban Giám Đốc (GIAM_DOC) mới có quyền xem Ma trận 9-Box toàn công ty.");
        }
        return ResponseEntity.ok(dssService.layThongKeMaTran9Box());
    }

    /**
     * Phê duyệt chốt cuối toàn bộ quyết sách DSS xuống SQL Server (chỉ GIAM_DOC).
     */
    @PostMapping("/duyet-toan-bo")
    public ResponseEntity<Map<String, Object>> approveAllDecisions(
            HttpServletRequest request,
            @RequestBody(required = false) Map<String, Object> body) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isGiamDoc()) {
            return RbacResponses.forbidden("Chỉ Ban Giám Đốc (GIAM_DOC) mới có quyền phê duyệt toàn bộ quyết sách DSS.");
        }
        Integer idKy = (body != null && body.get("idKyDanhGia") != null)
                ? ((Number) body.get("idKyDanhGia")).intValue()
                : null;
        return ResponseEntity.ok(dssService.duyetToanBoQuyetSachDss(idKy, auth.userId(), auth.username()));
    }

    /**
     * Kết quả DSS và đề xuất chính sách của 1 nhân viên (chống IDOR).
     */
    @GetMapping("/nhan-vien/{idNhanVien}")
    public ResponseEntity<?> getDssByEmployee(HttpServletRequest request, @PathVariable Integer idNhanVien) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (auth.isAdmin()) {
            return RbacResponses.forbidden("Quản trị viên (ADMIN) không có quyền xem kết quả đánh giá DSS cá nhân.");
        }
        if (auth.isNhanVien() && !auth.isSameUser(idNhanVien)) {
            return RbacResponses.forbidden("Bạn chỉ được xem kết quả đánh giá DSS của chính mình.");
        }
        if (auth.isTruongPhong() && !auth.isSameUser(idNhanVien)) {
            boolean sameDept = nhanVienRepository.findById(idNhanVien)
                    .map(nv -> auth.isSameDepartment(nv.getIdPhongBan()))
                    .orElse(false);
            if (!sameDept) {
                return RbacResponses.forbidden("Trưởng phòng chỉ được xem kết quả DSS của bản thân và nhân viên phòng mình.");
            }
        }
        return dssService.layKetQuaDssNhanVien(idNhanVien)
                .<ResponseEntity<?>>map(ResponseEntity::ok)
                .orElseGet(() -> ResponseEntity.notFound().build());
    }

    /**
     * Kích hoạt tính toán DSS cho 1 phiếu đánh giá (chỉ GIAM_DOC).
     */
    @PostMapping("/tinh-toan/{idPhieuDanhGia}")
    public ResponseEntity<?> calculateDss(HttpServletRequest request, @PathVariable Integer idPhieuDanhGia) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isGiamDoc()) {
            return RbacResponses.forbidden("Chỉ Ban Giám Đốc (GIAM_DOC) mới có quyền kích hoạt tính toán DSS trực tiếp.");
        }
        KetQuaDss result = dssService.tinhToanVaRaQuyetDinhDss(idPhieuDanhGia);
        return ResponseEntity.ok(result);
    }
}
