package com.hrm.kpi_dss.controller;

import com.hrm.kpi_dss.entity.*;
import com.hrm.kpi_dss.security.AuthUser;
import com.hrm.kpi_dss.security.RbacResponses;
import com.hrm.kpi_dss.service.KpiService;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Map;
import java.util.Optional;

@RestController
@RequestMapping("/api/kpi")
@CrossOrigin(origins = "*")
public class KpiController {

    private final KpiService kpiService;

    public KpiController(KpiService kpiService) {
        this.kpiService = kpiService;
    }

    @GetMapping("/ky-danh-gia")
    public ResponseEntity<List<KyDanhGia>> getKyDanhGia() {
        return ResponseEntity.ok(kpiService.layTatCaKyDanhGia());
    }

    @PostMapping("/ky-danh-gia")
    public ResponseEntity<?> createKyDanhGia(HttpServletRequest request, @RequestBody KyDanhGia kyDanhGia) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isGiamDoc()) {
            return RbacResponses.forbidden("Chỉ Ban Giám Đốc (GIAM_DOC) mới có quyền tạo kỳ đánh giá mới.");
        }
        return ResponseEntity.ok(kpiService.taoKyDanhGia(kyDanhGia));
    }

    @GetMapping("/tieu-chi")
    public ResponseEntity<List<TieuChiKpi>> getTieuChiKpi() {
        return ResponseEntity.ok(kpiService.layTatCaTieuChiKpi());
    }

    @GetMapping("/khung-nang-luc/{idChucVu}")
    public ResponseEntity<List<KhungNangLuc>> getKhungNangLuc(@PathVariable Integer idChucVu) {
        return ResponseEntity.ok(kpiService.layKhungNangLucTheoChucVu(idChucVu));
    }

    @GetMapping("/phieu-danh-gia/nhan-vien/{idNhanVien}")
    public ResponseEntity<?> getPhieuByEmployee(HttpServletRequest request, @PathVariable Integer idNhanVien) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (auth.isAdmin()) {
            return RbacResponses.forbidden("Quản trị viên (ADMIN) không có quyền truy cập phiếu chấm KPI cá nhân.");
        }
        if (auth.isNhanVien() && !auth.isSameUser(idNhanVien)) {
            return RbacResponses.forbidden("Bạn chỉ được xem phiếu đánh giá của chính mình.");
        }
        if (auth.isTruongPhong() && !auth.isSameUser(idNhanVien)
                && !kpiService.nhanVienThuocPhongBan(idNhanVien, auth.idPhongBan())) {
            return RbacResponses.forbidden("Trưởng phòng chỉ được xem phiếu của bản thân và nhân viên thuộc phòng ban mình.");
        }
        return ResponseEntity.ok(kpiService.layPhieuDanhGiaTheoNhanVien(idNhanVien));
    }

    @GetMapping("/phieu-danh-gia/quan-ly/{idNguoiDanhGia}")
    public ResponseEntity<?> getPhieuByManager(HttpServletRequest request, @PathVariable Integer idNguoiDanhGia) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (auth.isGiamDoc()) {
            return ResponseEntity.ok(kpiService.layTatCaPhieuDanhGia(auth.userId()));
        }
        if (auth.isTruongPhong()) {
            if (!auth.isSameUser(idNguoiDanhGia)) {
                return RbacResponses.forbidden("Trưởng phòng chỉ được xem danh sách phiếu do chính mình phụ trách.");
            }
            return ResponseEntity.ok(kpiService.layDanhSachPhieuChoTruongPhong(auth.userId(), auth.idPhongBan()));
        }
        return RbacResponses.forbidden("Chỉ Trưởng phòng hoặc Ban Giám Đốc mới có quyền xem danh sách phiếu chờ duyệt.");
    }

    @GetMapping("/phieu-danh-gia/tat-ca")
    public ResponseEntity<?> getAllPhieu(HttpServletRequest request) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isGiamDoc()) {
            return RbacResponses.forbidden("Chỉ Ban Giám Đốc (GIAM_DOC) mới có quyền xem toàn bộ phiếu đánh giá toàn công ty.");
        }
        return ResponseEntity.ok(kpiService.layTatCaPhieuDanhGia());
    }

    @GetMapping("/phieu-danh-gia/{idPhieuDanhGia}")
    public ResponseEntity<?> getPhieuDetail(HttpServletRequest request, @PathVariable Integer idPhieuDanhGia) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (auth.isAdmin()) {
            return RbacResponses.forbidden("Quản trị viên (ADMIN) không có quyền xem hoặc can thiệp chi tiết phiếu chấm KPI.");
        }
        Optional<PhieuDanhGia> phieuOpt = kpiService.timPhieuTheoId(idPhieuDanhGia);
        if (phieuOpt.isEmpty()) {
            return ResponseEntity.notFound().build();
        }
        PhieuDanhGia phieu = phieuOpt.get();
        if (auth.isNhanVien() && !auth.isSameUser(phieu.getIdNhanVien())) {
            return RbacResponses.forbidden("Bạn chỉ được xem chi tiết phiếu đánh giá của chính mình.");
        }
        if (auth.isTruongPhong()
                && !auth.isSameUser(phieu.getIdNhanVien())
                && !auth.isSameUser(phieu.getIdNguoiDanhGia())
                && !kpiService.nhanVienThuocPhongBan(phieu.getIdNhanVien(), auth.idPhongBan())) {
            return RbacResponses.forbidden("Trưởng phòng chỉ được xem phiếu thuộc phòng ban của mình.");
        }
        return ResponseEntity.ok(kpiService.layChiTietPhieu(idPhieuDanhGia));
    }

    @PostMapping("/phieu-danh-gia/khoi-tao")
    public ResponseEntity<?> createPhieu(HttpServletRequest request,
                                         @RequestParam Integer idKyDanhGia,
                                         @RequestParam Integer idNhanVien,
                                         @RequestParam Integer idNguoiDanhGia) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isGiamDoc()) {
            return RbacResponses.forbidden("Chỉ Ban Giám Đốc (GIAM_DOC) mới có quyền khởi tạo phiếu đánh giá.");
        }
        return ResponseEntity.ok(kpiService.taoPhieuDanhGia(idKyDanhGia, idNhanVien, idNguoiDanhGia));
    }

    @PostMapping("/phat-hanh-phieu-hang-loat")
    public ResponseEntity<Map<String, Object>> phatHanhPhieuHangLoat(HttpServletRequest request,
                                                                     @RequestBody Map<String, Object> req) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isGiamDoc()) {
            return RbacResponses.forbidden("Chỉ Ban Giám Đốc (GIAM_DOC) mới có quyền phát hành phiếu hàng loạt.");
        }
        Integer idKyDanhGia = req.get("idKyDanhGia") != null ? ((Number) req.get("idKyDanhGia")).intValue() : null;
        Integer idPhongBan = req.get("idPhongBan") != null ? ((Number) req.get("idPhongBan")).intValue() : null;
        if (idKyDanhGia == null) {
            return ResponseEntity.badRequest().body(Map.of("error", "idKyDanhGia là bắt buộc"));
        }
        // Dùng userId từ token đã xác thực thay vì tin req.get("idNguoiTao")
        return ResponseEntity.ok(kpiService.phatHanhPhieuHangLoat(idKyDanhGia, idPhongBan, auth.userId()));
    }

    @PostMapping("/phieu-danh-gia/{idPhieu}/nhan-vien-nop")
    @SuppressWarnings("unchecked")
    public ResponseEntity<?> nhanVienNopPhieu(HttpServletRequest request,
                                              @PathVariable Integer idPhieu,
                                              @RequestBody(required = false) Map<String, Object> req) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (auth.isAdmin() || auth.isGiamDoc()) {
            return RbacResponses.forbidden("Quản trị viên (ADMIN) và Ban Giám Đốc (GIAM_DOC) không được phép nộp phiếu tự đánh giá nhân viên.");
        }

        Optional<PhieuDanhGia> phieuOpt = kpiService.timPhieuTheoId(idPhieu);
        if (phieuOpt.isEmpty()) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND).body(Map.of(
                    "success", false,
                    "message", "Không tìm thấy phiếu đánh giá ID: " + idPhieu
            ));
        }
        PhieuDanhGia phieu = phieuOpt.get();
        if (!auth.isSameUser(phieu.getIdNhanVien())) {
            return RbacResponses.forbidden("Chỉ chính chủ phiếu mới có quyền tự đánh giá và nộp phiếu này!");
        }
        String st = phieu.getTrangThai() != null ? phieu.getTrangThai().trim().toUpperCase() : "DRAFT";
        if ("COMPLETED".equals(st) || "BOD_APPROVED".equals(st)) {
            return ResponseEntity.status(HttpStatus.CONFLICT).body(Map.of(
                    "success", false,
                    "message", "Phiếu đánh giá đã được duyệt hoàn tất, không thể chỉnh sửa."
            ));
        }

        List<Map<String, Object>> danhSachDiem = req != null ? (List<Map<String, Object>>) req.get("danhSachDiem") : null;
        String nhanXet = (req != null && req.get("nhanXetChung") != null) ? req.get("nhanXetChung").toString() : "";
        return ResponseEntity.ok(kpiService.nhanVienNopPhieu(idPhieu, danhSachDiem, nhanXet));
    }

    @PostMapping("/phieu-danh-gia/{idPhieu}/quan-ly-duyet")
    @SuppressWarnings("unchecked")
    public ResponseEntity<Map<String, Object>> quanLyDuyetPhieu(HttpServletRequest request,
                                                                @PathVariable Integer idPhieu,
                                                                @RequestBody(required = false) Map<String, Object> req) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isTruongPhong() && !auth.isGiamDoc()) {
            return RbacResponses.forbidden("Chỉ Trưởng phòng quản lý trực tiếp hoặc Ban Giám Đốc mới có quyền duyệt phiếu KPI.");
        }

        Optional<PhieuDanhGia> phieuOpt = kpiService.timPhieuTheoId(idPhieu);
        if (phieuOpt.isEmpty()) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND).body(Map.of(
                    "success", false,
                    "message", "Không tìm thấy phiếu đánh giá ID: " + idPhieu
            ));
        }
        PhieuDanhGia phieu = phieuOpt.get();
        if (auth.isSameUser(phieu.getIdNhanVien())) {
            return RbacResponses.forbidden("Không được phép tự chấm điểm và tự duyệt phiếu đánh giá của chính mình!");
        }
        if (auth.isTruongPhong()
                && !auth.isSameUser(phieu.getIdNguoiDanhGia())
                && !kpiService.nhanVienThuocPhongBan(phieu.getIdNhanVien(), auth.idPhongBan())) {
            return RbacResponses.forbidden("Trưởng phòng chỉ được duyệt phiếu của nhân viên mình trực tiếp quản lý / cùng phòng ban.");
        }
        String st = phieu.getTrangThai() != null ? phieu.getTrangThai().trim().toUpperCase() : "DRAFT";
        if (!"SELF_SUBMITTED".equals(st)) {
            String reason = "DRAFT".equals(st)
                    ? "Nhân viên chưa nộp phiếu tự đánh giá (DRAFT), không thể duyệt."
                    : "Phiếu đánh giá đã ở trạng thái " + st + ", không thể duyệt lại.";
            return ResponseEntity.status(HttpStatus.CONFLICT).body(Map.of(
                    "success", false,
                    "error", "CONFLICT",
                    "message", reason
            ));
        }

        List<Map<String, Object>> danhSachDiem = req != null ? (List<Map<String, Object>>) req.get("danhSachDiem") : null;
        String nhanXet = (req != null && req.get("nhanXetQuanLy") != null) ? req.get("nhanXetQuanLy").toString() : "";
        return ResponseEntity.ok(kpiService.quanLyChamPhieuVaDuyet(idPhieu, danhSachDiem, nhanXet));
    }
}
