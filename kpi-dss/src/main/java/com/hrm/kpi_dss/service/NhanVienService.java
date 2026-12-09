package com.hrm.kpi_dss.service;

import com.hrm.kpi_dss.entity.ChucVu;
import com.hrm.kpi_dss.entity.NhanVien;
import com.hrm.kpi_dss.entity.PhieuDanhGia;
import com.hrm.kpi_dss.entity.PhongBan;
import com.hrm.kpi_dss.entity.VaiTro;
import com.hrm.kpi_dss.repository.ChucVuRepository;
import com.hrm.kpi_dss.repository.NhanVienRepository;
import com.hrm.kpi_dss.repository.PhieuDanhGiaRepository;
import com.hrm.kpi_dss.repository.PhongBanRepository;
import com.hrm.kpi_dss.repository.VaiTroRepository;
import com.hrm.kpi_dss.security.TokenService;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.util.*;
import java.util.regex.Pattern;
import java.util.stream.Collectors;

@Service
public class NhanVienService {

    public static final String PENDING_PREFIX = "pending_nv_";
    private static final Pattern USERNAME_PATTERN = Pattern.compile("^[a-zA-Z0-9._-]{3,50}$");
    private static final Pattern EMAIL_PATTERN = Pattern.compile("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$");

    @Autowired
    private NhanVienRepository nhanVienRepository;

    @Autowired
    private PhongBanRepository phongBanRepository;

    @Autowired
    private ChucVuRepository chucVuRepository;

    @Autowired
    private VaiTroRepository vaiTroRepository;

    @Autowired
    private PhieuDanhGiaRepository phieuDanhGiaRepository;

    @Autowired(required = false)
    private TokenService tokenService;

    private void invalidateSessions(Integer userId) {
        if (tokenService != null && userId != null) {
            tokenService.invalidateUserTokens(userId);
        }
    }

    public static boolean isPendingUsername(String username) {
        return username == null || username.trim().isEmpty()
                || username.trim().toLowerCase(Locale.ROOT).startsWith(PENDING_PREFIX);
    }

    public record RoleMapping(String roleCode, int canonicalId, String label) {}

    public RoleMapping resolveCanonicalRole(Integer dbVaiTroId, Map<Integer, VaiTro> roleMap) {
        if (dbVaiTroId == null) return new RoleMapping("NHAN_VIEN", 4, "Nhân viên");
        VaiTro vt = roleMap != null ? roleMap.get(dbVaiTroId) : vaiTroRepository.findById(dbVaiTroId).orElse(null);
        if (vt != null && vt.getTenVaiTro() != null) {
            String name = vt.getTenVaiTro().trim().toUpperCase(Locale.ROOT);
            if (name.contains("ADMIN")) return new RoleMapping("ADMIN", 1, "Quản trị & Nhân sự");
            if (name.contains("GIAM_DOC") || name.contains("GIAM DOC") || name.contains("BOD")) {
                return new RoleMapping("GIAM_DOC", 2, "Ban Giám đốc");
            }
            if (name.contains("MANAGER") || name.contains("TRUONG")) {
                return new RoleMapping("TRUONG_PHONG", 3, "Trưởng phòng");
            }
            if (name.contains("EMPLOYEE") || name.contains("NHAN")) {
                return new RoleMapping("NHAN_VIEN", 4, "Nhân viên");
            }
        }
        if (dbVaiTroId == 1) return new RoleMapping("ADMIN", 1, "Quản trị & Nhân sự");
        if (dbVaiTroId == 2) return new RoleMapping("TRUONG_PHONG", 3, "Trưởng phòng");
        return new RoleMapping("NHAN_VIEN", 4, "Nhân viên");
    }

    public Integer resolveOrCreateDbVaiTroId(String roleCode) {
        String normalized = roleCode != null ? roleCode.trim().toUpperCase(Locale.ROOT) : "NHAN_VIEN";
        if (!Set.of("ADMIN", "GIAM_DOC", "TRUONG_PHONG", "NHAN_VIEN").contains(normalized)) {
            throw new IllegalArgumentException("Vai trò không hợp lệ: " + roleCode + ". Chỉ chấp nhận ADMIN, GIAM_DOC, TRUONG_PHONG, NHAN_VIEN.");
        }
        List<VaiTro> all = vaiTroRepository.findAll();
        for (VaiTro v : all) {
            if (v.getTenVaiTro() == null) continue;
            String n = v.getTenVaiTro().trim().toUpperCase(Locale.ROOT);
            if ("ADMIN".equals(normalized) && n.contains("ADMIN")) return v.getIdVaiTro();
            if ("GIAM_DOC".equals(normalized) && (n.contains("GIAM_DOC") || n.contains("GIAM DOC") || n.contains("BOD"))) {
                return v.getIdVaiTro();
            }
            if ("TRUONG_PHONG".equals(normalized) && (n.contains("MANAGER") || n.contains("TRUONG"))) {
                return v.getIdVaiTro();
            }
            if ("NHAN_VIEN".equals(normalized) && (n.contains("EMPLOYEE") || n.contains("NHAN"))) {
                return v.getIdVaiTro();
            }
        }
        if ("GIAM_DOC".equals(normalized)) {
            VaiTro created = new VaiTro();
            created.setTenVaiTro("GIAM_DOC");
            created.setMoTa("Ban Giám đốc / BOD");
            return vaiTroRepository.save(created).getIdVaiTro();
        }
        return all.isEmpty() ? 3 : all.get(all.size() - 1).getIdVaiTro();
    }

    public List<NhanVien> layDanhSachNhanVien() {
        return nhanVienRepository.findAll();
    }

    public Optional<NhanVien> layThongTinNhanVien(Integer id) {
        return nhanVienRepository.findById(id);
    }

    public Map<String, Object> layDanhMucToChuc() {
        List<PhongBan> phongBans = phongBanRepository.findAll();
        List<ChucVu> chucVus = chucVuRepository.findAll();
        List<NhanVien> allNv = nhanVienRepository.findAll();

        List<Map<String, Object>> quanLys = allNv.stream()
                .filter(nv -> !Boolean.FALSE.equals(nv.getTrangThaiHoatDong()))
                .filter(nv -> !isPendingUsername(nv.getTenDangNhap()))
                .sorted(Comparator.comparing(NhanVien::getIdNhanVien))
                .map(nv -> {
                    Map<String, Object> m = new LinkedHashMap<>();
                    m.put("idNhanVien", nv.getIdNhanVien());
                    m.put("hoTen", nv.getHoTen());
                    m.put("tenDangNhap", nv.getTenDangNhap());
                    m.put("idPhongBan", nv.getIdPhongBan());
                    m.put("idChucVu", nv.getIdChucVu());
                    return m;
                })
                .toList();

        List<Map<String, Object>> roles = List.of(
                Map.of("code", "ADMIN", "canonicalId", 1, "label", "Quản trị hệ thống kiêm Nhân sự (ADMIN)"),
                Map.of("code", "GIAM_DOC", "canonicalId", 2, "label", "Ban Giám đốc (GIAM_DOC)"),
                Map.of("code", "TRUONG_PHONG", "canonicalId", 3, "label", "Trưởng phòng (TRUONG_PHONG)"),
                Map.of("code", "NHAN_VIEN", "canonicalId", 4, "label", "Nhân viên (NHAN_VIEN)")
        );

        Map<String, Object> res = new LinkedHashMap<>();
        res.put("phongBans", phongBans);
        res.put("chucVus", chucVus);
        res.put("vaiTros", roles);
        res.put("quanLys", quanLys);
        return res;
    }

    public List<Map<String, Object>> layDanhSachHoSoPhongPhu(List<NhanVien> list) {
        Map<Integer, PhongBan> deptMap = phongBanRepository.findAll().stream()
                .collect(Collectors.toMap(PhongBan::getIdPhongBan, p -> p, (a, b) -> a));
        Map<Integer, ChucVu> posMap = chucVuRepository.findAll().stream()
                .collect(Collectors.toMap(ChucVu::getIdChucVu, c -> c, (a, b) -> a));
        Map<Integer, VaiTro> roleMap = vaiTroRepository.findAll().stream()
                .collect(Collectors.toMap(VaiTro::getIdVaiTro, v -> v, (a, b) -> a));
        Map<Integer, String> nameMap = nhanVienRepository.findAll().stream()
                .collect(Collectors.toMap(NhanVien::getIdNhanVien, NhanVien::getHoTen, (a, b) -> a));
        Map<Integer, Integer> latestReviewerMap = new HashMap<>();
        for (PhieuDanhGia p : phieuDanhGiaRepository.findAll()) {
            if (p.getIdNhanVien() != null && p.getIdNguoiDanhGia() != null
                    && !p.getIdNhanVien().equals(p.getIdNguoiDanhGia())) {
                latestReviewerMap.put(p.getIdNhanVien(), p.getIdNguoiDanhGia());
            }
        }
        return list.stream()
                .map(nv -> buildHrDto(nv, deptMap, posMap, roleMap, nameMap, latestReviewerMap))
                .toList();
    }

    public Map<String, Object> layHoSoPhongPhu(NhanVien nv) {
        return layDanhSachHoSoPhongPhu(List.of(nv)).get(0);
    }

    private Map<String, Object> buildHrDto(NhanVien nv,
                                           Map<Integer, PhongBan> deptMap,
                                           Map<Integer, ChucVu> posMap,
                                           Map<Integer, VaiTro> roleMap,
                                           Map<Integer, String> nameMap,
                                           Map<Integer, Integer> latestReviewerMap) {
        PhongBan pb = deptMap.get(nv.getIdPhongBan());
        ChucVu cv = posMap.get(nv.getIdChucVu());
        RoleMapping rm = resolveCanonicalRole(nv.getIdVaiTro(), roleMap);

        boolean active = !Boolean.FALSE.equals(nv.getTrangThaiHoatDong());
        boolean hasAccount = !isPendingUsername(nv.getTenDangNhap());

        Integer mgrId = latestReviewerMap.get(nv.getIdNhanVien());
        String mgrSource = "PHIEU_DANH_GIA";
        if (mgrId == null && pb != null && pb.getIdTruongPhong() != null && !pb.getIdTruongPhong().equals(nv.getIdNhanVien())) {
            mgrId = pb.getIdTruongPhong();
            mgrSource = "TRUONG_PHONG_PHONG_BAN";
        }

        Map<String, Object> m = new LinkedHashMap<>();
        m.put("idNhanVien", nv.getIdNhanVien());
        m.put("tenDangNhap", nv.getTenDangNhap());
        m.put("coTaiKhoan", hasAccount);
        m.put("hoTen", nv.getHoTen());
        m.put("email", nv.getEmail());
        m.put("soDienThoai", nv.getSoDienThoai());
        m.put("gioiTinh", nv.getGioiTinh());
        m.put("tuoi", nv.getTuoi());
        m.put("tinhTrangHonNhan", nv.getTinhTrangHonNhan());
        m.put("trinhDoHocVan", nv.getTrinhDoHocVan());
        m.put("khoangCachDiLam", nv.getKhoangCachDiLam());
        m.put("idPhongBan", nv.getIdPhongBan());
        m.put("tenPhongBan", pb != null ? pb.getTenPhongBan() : ("Phòng ban #" + nv.getIdPhongBan()));
        m.put("idChucVu", nv.getIdChucVu());
        m.put("tenChucVu", cv != null ? cv.getTenChucVu() : ("Chức vụ #" + nv.getIdChucVu()));
        m.put("idVaiTroDb", nv.getIdVaiTro());
        m.put("idVaiTro", rm.canonicalId());
        m.put("roleCode", rm.roleCode());
        m.put("tenVaiTro", rm.label());
        m.put("idNguoiQuanLy", mgrId);
        m.put("tenNguoiQuanLy", mgrId != null ? nameMap.getOrDefault(mgrId, "Nhân sự #" + mgrId) : "Chưa gán");
        m.put("nguonQuanLy", mgrId != null ? mgrSource : "NONE");
        m.put("ngayVaoLam", nv.getNgayVaoLam());
        m.put("thamNienChiTiet", nv.getThamNienChiTiet());
        m.put("tongNamKinhNghiem", nv.getTongNamKinhNghiem());
        m.put("namTaiCongTy", nv.getNamTaiCongTy());
        m.put("namCungChucVu", nv.getNamCungChucVu());
        m.put("namTuKhiThangChuc", nv.getNamTuKhiThangChuc());
        m.put("namVoiQuanLyHienTai", nv.getNamVoiQuanLyHienTai());
        m.put("trangThaiHoatDong", active);
        m.put("trangThaiNhanSu", active ? "ACTIVE" : "RESIGNED");
        m.put("trangThaiTaiKhoan", !hasAccount ? "UNASSIGNED" : (active ? "ACTIVE" : "LOCKED"));
        return m;
    }

    /**
     * ADMIN thêm mới hồ sơ nhân sự đơn lẻ (tách khỏi cấp tài khoản: mặc định chưa cấp username 'pending_nv_*',
     * đăng nhập bị chặn cho tới khi ADMIN cấp tài khoản tại tab Quản lý Tài khoản).
     */
    @Transactional
    public Map<String, Object> taoHoSoNhanSu(Map<String, Object> req) {
        String hoTen = readStr(req, "hoTen");
        if (hoTen == null || hoTen.isBlank()) {
            throw new IllegalArgumentException("Vui lòng nhập họ và tên nhân viên.");
        }
        String email = readStr(req, "email");
        if (email == null || email.isBlank() || !EMAIL_PATTERN.matcher(email).matches()) {
            throw new IllegalArgumentException("Vui lòng nhập địa chỉ email hợp lệ.");
        }
        email = email.trim().toLowerCase(Locale.ROOT);
        if (nhanVienRepository.findByEmail(email).isPresent()) {
            throw new IllegalArgumentException("Email '" + email + "' đã tồn tại trong hệ thống.");
        }

        Integer idPhongBan = readInt(req, "idPhongBan", 1);
        Integer idChucVu = readInt(req, "idChucVu", 2);
        if (!phongBanRepository.existsById(idPhongBan)) {
            throw new IllegalArgumentException("Phòng ban ID " + idPhongBan + " không tồn tại.");
        }
        if (!chucVuRepository.existsById(idChucVu)) {
            throw new IllegalArgumentException("Chức vụ ID " + idChucVu + " không tồn tại.");
        }

        String rawUsername = readStr(req, "tenDangNhap");
        String username;
        String password;
        if (rawUsername != null && !rawUsername.isBlank()) {
            username = rawUsername.trim();
            if (!USERNAME_PATTERN.matcher(username).matches() || isPendingUsername(username)) {
                throw new IllegalArgumentException("Tên đăng nhập chỉ gồm chữ, số, '.', '_', '-' (3–50 ký tự).");
            }
            if (nhanVienRepository.findByTenDangNhap(username).isPresent()) {
                throw new IllegalArgumentException("Tên đăng nhập '" + username + "' đã tồn tại.");
            }
            String reqPass = readStr(req, "matKhau");
            password = (reqPass != null && reqPass.length() >= 6) ? reqPass : "123456";
        } else {
            username = PENDING_PREFIX + System.currentTimeMillis() + "_" + (100 + new Random().nextInt(900));
            password = UUID.randomUUID().toString();
        }

        NhanVien nv = new NhanVien();
        nv.setTenDangNhap(username);
        nv.setMatKhau(password);
        nv.setHoTen(truncate(hoTen.trim(), 100));
        nv.setEmail(truncate(email, 100));
        nv.setSoDienThoai(truncate(defaultStr(readStr(req, "soDienThoai"), ""), 20));
        String gt = defaultStr(readStr(req, "gioiTinh"), "Nam");
        nv.setGioiTinh(gt.toLowerCase(Locale.ROOT).contains("nữ") || gt.toLowerCase(Locale.ROOT).contains("nu") ? "Nữ" : "Nam");
        nv.setTuoi(clamp(readInt(req, "tuoi", 25), 18, 65));
        nv.setTinhTrangHonNhan(truncate(defaultStr(readStr(req, "tinhTrangHonNhan"), "Độc thân"), 20));
        nv.setTrinhDoHocVan(clamp(readInt(req, "trinhDoHocVan", 3), 1, 5));
        nv.setKhoangCachDiLam(clamp(readInt(req, "khoangCachDiLam", 5), 1, 200));
        nv.setIdPhongBan(idPhongBan);
        nv.setIdChucVu(idChucVu);
        nv.setIdVaiTro(resolveOrCreateDbVaiTroId("NHAN_VIEN"));

        LocalDate ngayVaoLam = parseDateOrDefault(readStr(req, "ngayVaoLam"), LocalDate.now());
        nv.setNgayVaoLam(ngayVaoLam);
        int namCongTy = Math.max(0, readInt(req, "namTaiCongTy", 0));
        nv.setNamTaiCongTy(clamp(namCongTy, 0, 45));
        nv.setTongNamKinhNghiem(clamp(readInt(req, "tongNamKinhNghiem", namCongTy), 0, 50));
        nv.setNamCungChucVu(clamp(readInt(req, "namCungChucVu", 0), 0, 45));
        nv.setNamTuKhiThangChuc(clamp(readInt(req, "namTuKhiThangChuc", 0), 0, 45));
        nv.setNamVoiQuanLyHienTai(clamp(readInt(req, "namVoiQuanLyHienTai", 0), 0, 45));
        nv.setTrangThaiHoatDong(true);

        NhanVien saved = nhanVienRepository.save(nv);
        Integer idQuanLy = readIntNullable(req, "idNguoiQuanLy");
        boolean setDeptMgr = Boolean.TRUE.equals(req.get("capNhatTruongPhongBan"));
        if (setDeptMgr && idQuanLy != null && nhanVienRepository.existsById(idQuanLy)) {
            phongBanRepository.findById(idPhongBan).ifPresent(pb -> {
                pb.setIdTruongPhong(idQuanLy);
                phongBanRepository.save(pb);
            });
        }

        Map<String, Object> dto = layHoSoPhongPhu(saved);
        Map<String, Object> res = new LinkedHashMap<>();
        res.put("success", true);
        res.put("message", isPendingUsername(saved.getTenDangNhap())
                ? "Đã thêm hồ sơ nhân sự '" + saved.getHoTen() + "' (chưa cấp tài khoản đăng nhập — cấp tại tab Quản lý Tài khoản)."
                : "Đã thêm hồ sơ nhân sự '" + saved.getHoTen() + "' kèm tài khoản @" + saved.getTenDangNhap() + ".");
        res.put("data", dto);
        return res;
    }

    /**
     * ADMIN sửa hồ sơ nhân sự đơn lẻ (KHÔNG thay đổi tenDangNhap, matKhau hay idVaiTro).
     */
    @Transactional
    public Map<String, Object> capNhatHoSoNhanSu(Integer id, Map<String, Object> req) {
        NhanVien nv = nhanVienRepository.findById(id)
                .orElseThrow(() -> new NoSuchElementException("Không tìm thấy nhân viên ID: " + id));

        String hoTen = readStr(req, "hoTen");
        if (hoTen != null) {
            if (hoTen.isBlank()) throw new IllegalArgumentException("Họ và tên không được để trống.");
            nv.setHoTen(truncate(hoTen.trim(), 100));
        }
        String email = readStr(req, "email");
        if (email != null) {
            email = email.trim().toLowerCase(Locale.ROOT);
            if (!EMAIL_PATTERN.matcher(email).matches()) {
                throw new IllegalArgumentException("Địa chỉ email không hợp lệ.");
            }
            Optional<NhanVien> dup = nhanVienRepository.findByEmail(email);
            if (dup.isPresent() && !dup.get().getIdNhanVien().equals(id)) {
                throw new IllegalArgumentException("Email '" + email + "' đã được sử dụng bởi nhân viên khác.");
            }
            nv.setEmail(truncate(email, 100));
        }
        if (req.containsKey("soDienThoai")) {
            nv.setSoDienThoai(truncate(defaultStr(readStr(req, "soDienThoai"), ""), 20));
        }
        String gt = readStr(req, "gioiTinh");
        if (gt != null && !gt.isBlank()) {
            nv.setGioiTinh(gt.toLowerCase(Locale.ROOT).contains("nữ") || gt.toLowerCase(Locale.ROOT).contains("nu") ? "Nữ" : "Nam");
        }
        Integer tuoi = readIntNullable(req, "tuoi");
        if (tuoi != null) nv.setTuoi(clamp(tuoi, 18, 65));
        if (req.containsKey("tinhTrangHonNhan")) {
            nv.setTinhTrangHonNhan(truncate(defaultStr(readStr(req, "tinhTrangHonNhan"), "Độc thân"), 20));
        }
        Integer hocVan = readIntNullable(req, "trinhDoHocVan");
        if (hocVan != null) nv.setTrinhDoHocVan(clamp(hocVan, 1, 5));
        Integer khoangCach = readIntNullable(req, "khoangCachDiLam");
        if (khoangCach != null) nv.setKhoangCachDiLam(clamp(khoangCach, 1, 200));

        Integer idPhongBan = readIntNullable(req, "idPhongBan");
        if (idPhongBan != null) {
            if (!phongBanRepository.existsById(idPhongBan)) {
                throw new IllegalArgumentException("Phòng ban ID " + idPhongBan + " không tồn tại.");
            }
            nv.setIdPhongBan(idPhongBan);
        }
        Integer idChucVu = readIntNullable(req, "idChucVu");
        if (idChucVu != null) {
            if (!chucVuRepository.existsById(idChucVu)) {
                throw new IllegalArgumentException("Chức vụ ID " + idChucVu + " không tồn tại.");
            }
            nv.setIdChucVu(idChucVu);
        }
        String ngayVaoLamStr = readStr(req, "ngayVaoLam");
        if (ngayVaoLamStr != null && !ngayVaoLamStr.isBlank()) {
            nv.setNgayVaoLam(parseDateOrDefault(ngayVaoLamStr, nv.getNgayVaoLam()));
        }
        Integer kn = readIntNullable(req, "tongNamKinhNghiem");
        if (kn != null) nv.setTongNamKinhNghiem(clamp(kn, 0, 50));
        Integer namCt = readIntNullable(req, "namTaiCongTy");
        if (namCt != null) nv.setNamTaiCongTy(clamp(namCt, 0, 45));
        Integer namCv = readIntNullable(req, "namCungChucVu");
        if (namCv != null) nv.setNamCungChucVu(clamp(namCv, 0, 45));
        Integer namTc = readIntNullable(req, "namTuKhiThangChuc");
        if (namTc != null) nv.setNamTuKhiThangChuc(clamp(namTc, 0, 45));
        Integer namQl = readIntNullable(req, "namVoiQuanLyHienTai");
        if (namQl != null) nv.setNamVoiQuanLyHienTai(clamp(namQl, 0, 45));

        NhanVien saved = nhanVienRepository.save(nv);

        // Cập nhật người quản lý trực tiếp trên các phiếu đánh giá đang mở (giữ nguyên schema 13 Entity)
        int updatedPhieu = 0;
        if (req.containsKey("idNguoiQuanLy")) {
            Integer mgrId = readIntNullable(req, "idNguoiQuanLy");
            if (mgrId != null) {
                if (mgrId.equals(id)) {
                    throw new IllegalArgumentException("Nhân viên không thể là người quản lý trực tiếp của chính mình.");
                }
                if (!nhanVienRepository.existsById(mgrId)) {
                    throw new IllegalArgumentException("Người quản lý trực tiếp ID " + mgrId + " không tồn tại.");
                }
                List<PhieuDanhGia> phieus = phieuDanhGiaRepository.findByIdNhanVien(id);
                for (PhieuDanhGia p : phieus) {
                    String st = p.getTrangThai() != null ? p.getTrangThai().trim().toUpperCase(Locale.ROOT) : "DRAFT";
                    if ("DRAFT".equals(st) || "SELF_SUBMITTED".equals(st)) {
                        p.setIdNguoiDanhGia(mgrId);
                        phieuDanhGiaRepository.save(p);
                        updatedPhieu++;
                    }
                }
                if (Boolean.TRUE.equals(req.get("capNhatTruongPhongBan"))) {
                    phongBanRepository.findById(saved.getIdPhongBan()).ifPresent(pb -> {
                        pb.setIdTruongPhong(mgrId);
                        phongBanRepository.save(pb);
                    });
                }
            }
        }

        String note = updatedPhieu > 0
                ? " (đã cập nhật người đánh giá trên " + updatedPhieu + " phiếu KPI đang mở)."
                : ".";
        Map<String, Object> res = new LinkedHashMap<>();
        res.put("success", true);
        res.put("updatedPhieuCount", updatedPhieu);
        res.put("message", "Đã cập nhật hồ sơ nhân sự '" + saved.getHoTen() + "'" + note);
        res.put("data", layHoSoPhongPhu(saved));
        return res;
    }

    /**
     * ADMIN chuyển trạng thái làm việc / nghỉ việc (xóa mềm, KHÔNG xóa cứng để bảo toàn lịch sử KPI/DSS).
     */
    @Transactional
    public Map<String, Object> capNhatTrangThaiLamViec(Integer id, boolean active, Integer callerId) {
        if (!active && id.equals(callerId)) {
            throw new IllegalArgumentException("Không thể tự chuyển trạng thái nghỉ việc cho tài khoản đang đăng nhập.");
        }
        NhanVien nv = nhanVienRepository.findById(id)
                .orElseThrow(() -> new NoSuchElementException("Không tìm thấy nhân viên ID: " + id));
        nv.setTrangThaiHoatDong(active);
        NhanVien saved = nhanVienRepository.save(nv);
        if (!active) {
            invalidateSessions(saved.getIdNhanVien());
        }
        Map<String, Object> res = new LinkedHashMap<>();
        res.put("success", true);
        res.put("message", active
                ? "Đã khôi phục trạng thái đang làm việc cho '" + saved.getHoTen() + "'."
                : "Đã chuyển '" + saved.getHoTen() + "' sang trạng thái nghỉ việc (xóa mềm, giữ lịch sử KPI/DSS và khóa đăng nhập).");
        res.put("data", layHoSoPhongPhu(saved));
        return res;
    }

    /**
     * Tự cập nhật thông tin liên hệ cá nhân (allowlist: email, soDienThoai, tinhTrangHonNhan, khoangCachDiLam).
     * Khóa tuyệt đối mọi trường tổ chức & tài khoản (Mã NV, Phòng ban, Chức vụ, Vai trò, username, mật khẩu).
     */
    @Transactional
    public Map<String, Object> capNhatThongTinLienHeCaNhan(Integer userId, Map<String, Object> req) {
        if (userId == null || userId == 999 || userId == 888) {
            throw new IllegalArgumentException("Tài khoản demo hệ thống (admin/giamdoc) không có hồ sơ riêng trong SQL Server để chỉnh sửa.");
        }
        NhanVien nv = nhanVienRepository.findById(userId)
                .orElseThrow(() -> new NoSuchElementException("Không tìm thấy hồ sơ nhân viên của bạn."));

        if (req.containsKey("email")) {
            String email = defaultStr(readStr(req, "email"), "").trim().toLowerCase(Locale.ROOT);
            if (!EMAIL_PATTERN.matcher(email).matches()) {
                throw new IllegalArgumentException("Địa chỉ email không hợp lệ.");
            }
            Optional<NhanVien> dup = nhanVienRepository.findByEmail(email);
            if (dup.isPresent() && !dup.get().getIdNhanVien().equals(userId)) {
                throw new IllegalArgumentException("Email '" + email + "' đã được sử dụng bởi nhân viên khác.");
            }
            nv.setEmail(truncate(email, 100));
        }
        if (req.containsKey("soDienThoai")) {
            String phone = defaultStr(readStr(req, "soDienThoai"), "").trim();
            if (phone.length() > 20) {
                throw new IllegalArgumentException("Số điện thoại tối đa 20 ký tự.");
            }
            nv.setSoDienThoai(phone);
        }
        if (req.containsKey("tinhTrangHonNhan")) {
            String marital = defaultStr(readStr(req, "tinhTrangHonNhan"), "").trim();
            if (!marital.isEmpty()) {
                nv.setTinhTrangHonNhan(truncate(marital, 20));
            }
        }
        if (req.containsKey("khoangCachDiLam")) {
            Integer dist = readIntNullable(req, "khoangCachDiLam");
            if (dist == null || dist < 0 || dist > 200) {
                throw new IllegalArgumentException("Khoảng cách đi làm phải từ 0 đến 200 km.");
            }
            nv.setKhoangCachDiLam(dist);
        }

        NhanVien saved = nhanVienRepository.save(nv);
        Map<String, Object> res = new LinkedHashMap<>();
        res.put("success", true);
        res.put("message", "Đã cập nhật thông tin liên hệ cá nhân (đồng bộ Web & App).");
        res.put("data", layHoSoPhongPhu(saved));
        return res;
    }

    // ================= QUẢN LÝ TÀI KHOẢN (CHỈ ADMIN) =================

    public List<Map<String, Object>> layDanhSachTaiKhoan() {
        return layDanhSachHoSoPhongPhu(nhanVienRepository.findAll()).stream()
                .map(dto -> {
                    Map<String, Object> acc = new LinkedHashMap<>();
                    acc.put("idNhanVien", dto.get("idNhanVien"));
                    acc.put("hoTen", dto.get("hoTen"));
                    acc.put("email", dto.get("email"));
                    acc.put("idPhongBan", dto.get("idPhongBan"));
                    acc.put("tenPhongBan", dto.get("tenPhongBan"));
                    acc.put("tenChucVu", dto.get("tenChucVu"));
                    acc.put("coTaiKhoan", dto.get("coTaiKhoan"));
                    acc.put("tenDangNhap", Boolean.TRUE.equals(dto.get("coTaiKhoan")) ? dto.get("tenDangNhap") : null);
                    acc.put("idVaiTroDb", dto.get("idVaiTroDb"));
                    acc.put("idVaiTro", dto.get("idVaiTro"));
                    acc.put("roleCode", dto.get("roleCode"));
                    acc.put("tenVaiTro", dto.get("tenVaiTro"));
                    acc.put("trangThaiHoatDong", dto.get("trangThaiHoatDong"));
                    acc.put("trangThaiTaiKhoan", dto.get("trangThaiTaiKhoan"));
                    return acc;
                })
                .toList();
    }

    @Transactional
    public Map<String, Object> capTaiKhoanChoNhanVien(Map<String, Object> req) {
        Integer idNhanVien = readIntNullable(req, "idNhanVien");
        if (idNhanVien == null) {
            throw new IllegalArgumentException("Vui lòng chọn nhân viên cần gắn tài khoản.");
        }
        String username = defaultStr(readStr(req, "tenDangNhap"), "").trim();
        if (!USERNAME_PATTERN.matcher(username).matches() || isPendingUsername(username)) {
            throw new IllegalArgumentException("Tên đăng nhập chỉ gồm chữ, số, '.', '_', '-' (3–50 ký tự).");
        }
        String password = defaultStr(readStr(req, "matKhau"), "").trim();
        if (password.isEmpty()) {
            password = "123456";
        } else if (password.length() < 6) {
            throw new IllegalArgumentException("Mật khẩu phải có ít nhất 6 ký tự.");
        }
        String roleCode = defaultStr(readStr(req, "role"), "NHAN_VIEN").trim().toUpperCase(Locale.ROOT);
        boolean overwrite = Boolean.TRUE.equals(req.get("overwrite"));

        NhanVien nv = nhanVienRepository.findById(idNhanVien)
                .orElseThrow(() -> new NoSuchElementException("Không tìm thấy nhân viên ID: " + idNhanVien));
        if (!isPendingUsername(nv.getTenDangNhap()) && !overwrite) {
            throw new IllegalStateException("Nhân viên '" + nv.getHoTen() + "' đã có tài khoản @" + nv.getTenDangNhap() + ".");
        }
        Optional<NhanVien> dup = nhanVienRepository.findByTenDangNhap(username);
        if (dup.isPresent() && !dup.get().getIdNhanVien().equals(idNhanVien)) {
            throw new IllegalArgumentException("Tên đăng nhập '" + username + "' đã tồn tại.");
        }

        nv.setTenDangNhap(username);
        nv.setMatKhau(password);
        nv.setIdVaiTro(resolveOrCreateDbVaiTroId(roleCode));
        nv.setTrangThaiHoatDong(true);
        NhanVien saved = nhanVienRepository.save(nv);
        if (overwrite) {
            invalidateSessions(saved.getIdNhanVien());
        }

        Map<String, Object> res = new LinkedHashMap<>();
        res.put("success", true);
        res.put("message", "Đã cấp tài khoản @" + saved.getTenDangNhap() + " (" + roleCode + ") cho " + saved.getHoTen() + ".");
        res.put("data", layHoSoPhongPhu(saved));
        return res;
    }

    @Transactional
    public Map<String, Object> doiVaiTroTaiKhoan(Integer idNhanVien, String roleCode, Integer callerId) {
        if (idNhanVien.equals(callerId) && !"ADMIN".equalsIgnoreCase(roleCode)) {
            throw new IllegalArgumentException("Không thể tự hạ quyền ADMIN của chính mình.");
        }
        NhanVien nv = nhanVienRepository.findById(idNhanVien)
                .orElseThrow(() -> new NoSuchElementException("Không tìm thấy nhân viên ID: " + idNhanVien));
        if (isPendingUsername(nv.getTenDangNhap())) {
            throw new IllegalArgumentException("Nhân viên chưa được cấp tài khoản. Hãy cấp tài khoản trước khi phân vai trò.");
        }
        Integer dbRoleId = resolveOrCreateDbVaiTroId(roleCode);
        nv.setIdVaiTro(dbRoleId);
        NhanVien saved = nhanVienRepository.save(nv);
        invalidateSessions(saved.getIdNhanVien());
        String upper = roleCode.trim().toUpperCase(Locale.ROOT);
        Map<String, Object> res = new LinkedHashMap<>();
        res.put("success", true);
        res.put("message", "Đã đổi vai trò tài khoản @" + saved.getTenDangNhap() + " thành " + upper + ".");
        res.put("data", layHoSoPhongPhu(saved));
        return res;
    }

    @Transactional
    public Map<String, Object> khoaHoacMoKhoaTaiKhoan(Integer idNhanVien, boolean active, Integer callerId) {
        if (!active && idNhanVien.equals(callerId)) {
            throw new IllegalArgumentException("Không thể tự khóa tài khoản đang đăng nhập.");
        }
        NhanVien nv = nhanVienRepository.findById(idNhanVien)
                .orElseThrow(() -> new NoSuchElementException("Không tìm thấy nhân viên ID: " + idNhanVien));
        if (isPendingUsername(nv.getTenDangNhap())) {
            throw new IllegalArgumentException("Nhân viên chưa có tài khoản đăng nhập để khóa/mở khóa.");
        }
        nv.setTrangThaiHoatDong(active);
        NhanVien saved = nhanVienRepository.save(nv);
        if (!active) {
            invalidateSessions(saved.getIdNhanVien());
        }
        Map<String, Object> res = new LinkedHashMap<>();
        res.put("success", true);
        res.put("message", active
                ? "Đã mở khóa tài khoản @" + saved.getTenDangNhap() + "."
                : "Đã khóa tài khoản @" + saved.getTenDangNhap() + " (ngừng cho phép đăng nhập).");
        res.put("data", layHoSoPhongPhu(saved));
        return res;
    }

    @Transactional
    public Map<String, Object> resetMatKhauTaiKhoan(Integer idNhanVien, String rawNewPassword) {
        NhanVien nv = nhanVienRepository.findById(idNhanVien)
                .orElseThrow(() -> new NoSuchElementException("Không tìm thấy nhân viên ID: " + idNhanVien));
        if (isPendingUsername(nv.getTenDangNhap())) {
            throw new IllegalArgumentException("Nhân viên chưa có tài khoản đăng nhập để reset mật khẩu.");
        }
        String newPass = (rawNewPassword != null && !rawNewPassword.trim().isEmpty())
                ? rawNewPassword.trim()
                : "123456";
        if (newPass.length() < 6) {
            throw new IllegalArgumentException("Mật khẩu mới phải có ít nhất 6 ký tự.");
        }
        nv.setMatKhau(newPass);
        nhanVienRepository.save(nv);
        invalidateSessions(nv.getIdNhanVien());
        Map<String, Object> res = new LinkedHashMap<>();
        res.put("success", true);
        res.put("message", "Đã đặt lại mật khẩu cho tài khoản @" + nv.getTenDangNhap()
                + ("123456".equals(newPass) ? " về mặc định '123456'." : "."));
        return res;
    }

    private static String readStr(Map<String, Object> req, String key) {
        if (req == null || req.get(key) == null) return null;
        return String.valueOf(req.get(key));
    }

    private static String defaultStr(String v, String fallback) {
        return (v != null && !v.trim().isEmpty()) ? v.trim() : fallback;
    }

    private static Integer readIntNullable(Map<String, Object> req, String key) {
        if (req == null || req.get(key) == null) return null;
        String s = String.valueOf(req.get(key)).trim();
        if (s.isEmpty() || "null".equalsIgnoreCase(s)) return null;
        if (req.get(key) instanceof Number n) return n.intValue();
        try {
            return Integer.parseInt(s);
        } catch (NumberFormatException e) {
            throw new IllegalArgumentException("Trường '" + key + "' phải là số nguyên hợp lệ.");
        }
    }

    private static int readInt(Map<String, Object> req, String key, int fallback) {
        Integer v = readIntNullable(req, key);
        return v != null ? v : fallback;
    }

    private static int clamp(int val, int min, int max) {
        return Math.max(min, Math.min(max, val));
    }

    private static String truncate(String s, int maxLen) {
        if (s == null) return "";
        return s.length() <= maxLen ? s : s.substring(0, maxLen);
    }

    private static LocalDate parseDateOrDefault(String raw, LocalDate fallback) {
        if (raw == null || raw.isBlank()) return fallback != null ? fallback : LocalDate.now();
        try {
            return LocalDate.parse(raw.trim().split("T")[0]);
        } catch (Exception e) {
            throw new IllegalArgumentException("Ngày vào làm không đúng định dạng yyyy-MM-dd: " + raw);
        }
    }
}
