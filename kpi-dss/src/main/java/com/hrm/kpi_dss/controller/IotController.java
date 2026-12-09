package com.hrm.kpi_dss.controller;

import com.hrm.kpi_dss.entity.NhanVien;
import com.hrm.kpi_dss.repository.NhanVienRepository;
import com.hrm.kpi_dss.security.AuthUser;
import com.hrm.kpi_dss.security.RbacResponses;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.time.Duration;
import java.time.LocalDateTime;
import java.time.LocalTime;
import java.time.format.DateTimeFormatter;
import java.util.*;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.stream.Collectors;

@RestController
@RequestMapping("/api/iot")
@CrossOrigin(origins = "*")
public class IotController {

    private static final LocalTime WORK_END_TIME = LocalTime.of(17, 30); // 17:30 chiều
    private static final DateTimeFormatter DATE_FMT = DateTimeFormatter.ofPattern("dd/MM/yyyy");
    private static final DateTimeFormatter TIME_FMT = DateTimeFormatter.ofPattern("HH:mm:ss");
    private static final DateTimeFormatter FULL_FMT = DateTimeFormatter.ofPattern("HH:mm:ss dd/MM/yyyy");

    private final NhanVienRepository nhanVienRepository;
    private final LocalTime workStartTime;

    // Nhật ký chấm công IoT thời gian thực lưu tạm trên RAM (Thread-safe, tối đa 50 bản ghi)
    private final List<Map<String, Object>> attendanceLogs = new CopyOnWriteArrayList<>();
    private final Map<String, Map<String, Object>> deviceRegistry = new ConcurrentHashMap<>();

    @Autowired
    public IotController(
            NhanVienRepository nhanVienRepository,
            @Value("${app.iot.work-start-time:08:00}") String workStartTimeStr) {
        this.nhanVienRepository = nhanVienRepository;
        this.workStartTime = parseWorkStartTime(workStartTimeStr);
        initDefaultDevice();
        seedInitialLogs();
    }

    private static LocalTime parseWorkStartTime(String raw) {
        try {
            return (raw != null && !raw.isBlank()) ? LocalTime.parse(raw.trim()) : LocalTime.of(8, 0);
        } catch (Exception e) {
            return LocalTime.of(8, 0);
        }
    }

    private void initDefaultDevice() {
        Map<String, Object> dev = new HashMap<>();
        dev.put("deviceId", "WOKWI_STATION_01");
        dev.put("deviceName", "Máy chấm công cổng chính (ESP32 Wokwi)");
        dev.put("location", "Cổng Chính - Tầng 1");
        dev.put("status", "ONLINE");
        dev.put("workStartTime", workStartTime.toString());
        dev.put("lastHeartbeat", LocalDateTime.now().format(FULL_FMT));
        dev.put("temperature", 26.5);
        dev.put("humidity", 60.0);
        deviceRegistry.put("WOKWI_STATION_01", dev);
    }

    private void seedInitialLogs() {
        addSeedLogForUsername("nv01", "1", "Hoàng Văn Thắng", 1, "07:52:14", "CHECK-IN", 0, "ĐÚNG GIỜ", 26.2, 62.0);
        addSeedLogForUsername("nv03", "3", "Đỗ Thu Hà", 1, "07:58:30", "CHECK-IN", 0, "ĐÚNG GIỜ", 26.4, 61.5);
        addSeedLogForUsername("nv02", "2", "Phạm Minh Tuấn", 1, "08:15:22", "CHECK-IN", 15, "ĐI TRỄ 15P", 26.8, 59.0);
        addSeedLogForUsername("nv04", "4", "Vũ Đức Nam", 1, "08:05:40", "CHECK-IN", 5, "ĐI TRỄ 5P", 26.9, 58.5);
    }

    private void addSeedLogForUsername(String username, String fallbackCode, String fallbackName, Integer fallbackDept,
                                       String timeStr, String type, int late, String status, double temp, double hum) {
        String code = fallbackCode;
        String name = fallbackName;
        Integer dept = fallbackDept;
        try {
            Optional<NhanVien> nvOpt = nhanVienRepository.findByTenDangNhap(username);
            if (nvOpt.isPresent()) {
                NhanVien nv = nvOpt.get();
                if (nv.getIdNhanVien() != null) code = String.valueOf(nv.getIdNhanVien());
                if (nv.getHoTen() != null && !nv.getHoTen().isBlank()) name = nv.getHoTen();
                if (nv.getIdPhongBan() != null) dept = nv.getIdPhongBan();
            }
        } catch (Exception ignored) {
            // Giữ fallback khi khởi tạo bằng repository mock tối giản
        }
        attendanceLogs.add(createLogEntry(code, name, dept, timeStr, type, late, status, temp, hum));
    }

    private Map<String, Object> createLogEntry(String code, String name, Integer idPhongBan, String timeStr,
                                               String type, int late, String status, double temp, double hum) {
        Map<String, Object> log = new HashMap<>();
        log.put("id", UUID.randomUUID().toString().substring(0, 8));
        log.put("employeeCode", code);
        log.put("hoTen", name);
        log.put("idPhongBan", idPhongBan);
        log.put("timestamp", timeStr + " " + LocalDateTime.now().format(DATE_FMT));
        log.put("type", type);
        log.put("lateMinutes", late);
        log.put("status", status);
        log.put("temperature", temp);
        log.put("humidity", hum);
        log.put("deviceId", "WOKWI_STATION_01");
        return log;
    }

    public static class AttendanceRequest {
        public String employeeCode;
        public String deviceId;
        public Double temperature;
        public Double humidity;
    }

    public static class HeartbeatRequest {
        public String deviceId;
        public Double temperature;
        public Double humidity;
        public String status;
    }

    private record ResolvedEmployee(String canonicalCode, String hoTen, Integer idPhongBan) {
    }

    // 1. API NHẬN CHẤM CÔNG:
    //    - Thiết bị ESP32 Wokwi (X-API-Key hợp lệ): ghi nhận cho employeeCode gửi lên.
    //    - Người dùng Web/App (Bearer token): chỉ được chấm công cho chính mình (chặn chấm hộ trả 403).
    @PostMapping("/attendance")
    public ResponseEntity<Map<String, Object>> recordAttendance(
            HttpServletRequest request,
            @RequestBody(required = false) AttendanceRequest req) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();

        String rawCode = (req != null && req.employeeCode != null) ? req.employeeCode.trim() : "";
        if (!auth.isHardware()) {
            if (rawCode.isEmpty()) {
                rawCode = String.valueOf(auth.userId());
            } else if (!matchesEmployeeCode(rawCode, auth.userId(), auth.username())) {
                return RbacResponses.forbidden("Bạn không có quyền chấm công hộ nhân viên khác!");
            }
        } else if (rawCode.isEmpty()) {
            return ResponseEntity.badRequest().body(Map.of(
                    "success", false,
                    "message", "Thiếu mã nhân viên (employeeCode)."
            ));
        }

        ResolvedEmployee emp = resolveEmployeeFromDb(rawCode, auth.isHardware() ? null : auth);
        String devId = (req != null && req.deviceId != null && !req.deviceId.isBlank())
                ? req.deviceId.trim()
                : (auth.isHardware() ? "WOKWI_STATION_01" : "APP_MOBILE");
        double temp = (req != null && req.temperature != null) ? req.temperature : 26.5;
        double hum = (req != null && req.humidity != null) ? req.humidity : 60.0;

        LocalTime now = LocalTime.now();
        String timeDisplay = now.format(TIME_FMT);
        String type = now.isBefore(LocalTime.of(12, 0)) ? "CHECK-IN" : "CHECK-OUT";
        int lateMinutes = 0;
        String statusText;

        if ("CHECK-IN".equals(type)) {
            if (now.isAfter(workStartTime)) {
                lateMinutes = (int) Duration.between(workStartTime, now).toMinutes();
                statusText = "ĐI TRỄ " + lateMinutes + " PHÚT";
            } else {
                statusText = "CHECK-IN ĐÚNG GIỜ (100đ)";
            }
        } else {
            if (now.isBefore(WORK_END_TIME)) {
                int early = (int) Duration.between(now, WORK_END_TIME).toMinutes();
                statusText = "VỀ SỚM " + early + " PHÚT";
            } else {
                statusText = "CHECK-OUT ĐÚNG GIỜ (100đ)";
            }
        }

        Map<String, Object> newLog = new HashMap<>();
        newLog.put("id", UUID.randomUUID().toString().substring(0, 8));
        newLog.put("employeeCode", emp.canonicalCode());
        newLog.put("hoTen", emp.hoTen());
        newLog.put("idPhongBan", emp.idPhongBan());
        newLog.put("timestamp", timeDisplay + " " + LocalDateTime.now().format(DATE_FMT));
        newLog.put("type", type);
        newLog.put("lateMinutes", lateMinutes);
        newLog.put("status", statusText);
        newLog.put("temperature", temp);
        newLog.put("humidity", hum);
        newLog.put("deviceId", devId);

        attendanceLogs.add(0, newLog);
        if (attendanceLogs.size() > 50) {
            attendanceLogs.remove(attendanceLogs.size() - 1);
        }

        updateDeviceStatus(devId, temp, hum);

        Map<String, Object> response = new LinkedHashMap<>();
        response.put("success", true);
        response.put("employeeCode", emp.canonicalCode());
        response.put("hoTen", emp.hoTen());
        response.put("idPhongBan", emp.idPhongBan());
        response.put("type", type);
        response.put("status", statusText);
        response.put("lateMinutes", lateMinutes);
        response.put("time", timeDisplay);
        response.put("timestamp", newLog.get("timestamp"));
        response.put("workStartTime", workStartTime.toString());
        response.put("message", "Ghi nhận chấm công thành công!");
        return ResponseEntity.ok(response);
    }

    // 2. API HEARTBEAT TỪ ESP32 WOKWI (X-API-Key hợp lệ hoặc ADMIN)
    @PostMapping("/heartbeat")
    public ResponseEntity<Map<String, Object>> heartbeat(
            HttpServletRequest request,
            @RequestBody(required = false) HeartbeatRequest req) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isHardware() && !auth.isAdmin()) {
            return RbacResponses.forbidden("Chỉ thiết bị IoT hoặc Quản trị viên (ADMIN) mới được gửi heartbeat.");
        }

        String devId = (req != null && req.deviceId != null && !req.deviceId.isBlank()) ? req.deviceId : "WOKWI_STATION_01";
        double temp = (req != null && req.temperature != null) ? req.temperature : 26.5;
        double hum = (req != null && req.humidity != null) ? req.humidity : 60.0;

        updateDeviceStatus(devId, temp, hum);

        Map<String, Object> res = new HashMap<>();
        res.put("status", "ACK");
        res.put("serverTime", LocalDateTime.now().toString());
        return ResponseEntity.ok(res);
    }

    // 3. API LẤY NHẬT KÝ CHẤM CÔNG (lọc phía Server theo vai trò)
    //    ADMIN/GIAM_DOC: toàn bộ | TRUONG_PHONG: phòng mình + bản thân | NHAN_VIEN: chỉ bản thân
    @GetMapping("/logs")
    public ResponseEntity<?> getAttendanceLogs(HttpServletRequest request) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();

        if (auth.isAdmin() || auth.isGiamDoc()) {
            return ResponseEntity.ok(attendanceLogs);
        }

        if (auth.isTruongPhong()) {
            List<NhanVien> deptEmps = auth.idPhongBan() != null
                    ? nhanVienRepository.findByIdPhongBan(auth.idPhongBan())
                    : Collections.emptyList();
            Set<Integer> deptIds = deptEmps.stream().map(NhanVien::getIdNhanVien).collect(Collectors.toSet());
            Map<Integer, String> deptUsernames = deptEmps.stream()
                    .filter(nv -> nv.getTenDangNhap() != null)
                    .collect(Collectors.toMap(NhanVien::getIdNhanVien, NhanVien::getTenDangNhap, (a, b) -> a));

            List<Map<String, Object>> filtered = attendanceLogs.stream()
                    .filter(log -> {
                        String code = String.valueOf(log.getOrDefault("employeeCode", ""));
                        if (matchesEmployeeCode(code, auth.userId(), auth.username())) return true;
                        Object rawDept = log.get("idPhongBan");
                        if (rawDept instanceof Number num && auth.isSameDepartment(num.intValue())) {
                            return true;
                        }
                        for (Integer empId : deptIds) {
                            if (matchesEmployeeCode(code, empId, deptUsernames.get(empId))) {
                                return true;
                            }
                        }
                        return false;
                    })
                    .toList();
            return ResponseEntity.ok(filtered);
        }

        // NHAN_VIEN: chỉ log của chính mình
        List<Map<String, Object>> mine = attendanceLogs.stream()
                .filter(log -> matchesEmployeeCode(
                        String.valueOf(log.getOrDefault("employeeCode", "")),
                        auth.userId(),
                        auth.username()))
                .toList();
        return ResponseEntity.ok(mine);
    }

    // 4. API LẤY DANH SÁCH THIẾT BỊ IOT (Chỉ ADMIN / GIAM_DOC)
    @GetMapping("/devices")
    public ResponseEntity<?> getDevices(HttpServletRequest request) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();
        if (!auth.isAdmin() && !auth.isGiamDoc()) {
            return RbacResponses.forbidden("Chỉ Quản trị viên (ADMIN) hoặc Ban Giám Đốc mới có quyền giám sát thiết bị chấm công.");
        }
        return ResponseEntity.ok(deviceRegistry.values());
    }

    // 5. API ĐỒNG BỘ ĐIỂM CHUYÊN CẦN SANG KPI (so khớp chính xác mã NV, bỏ endsWith gây trùng #1 vs #11)
    @GetMapping("/kpi-sync/{idNhanVien}")
    public ResponseEntity<Map<String, Object>> syncKpiAttendance(HttpServletRequest request,
                                                                 @PathVariable String idNhanVien) {
        AuthUser auth = AuthUser.fromRequest(request);
        if (auth == null) return RbacResponses.unauthorized();

        Integer parsedTargetId = parsePositiveInt(idNhanVien);
        Optional<NhanVien> targetOpt = parsedTargetId != null
                ? nhanVienRepository.findById(parsedTargetId)
                : nhanVienRepository.findByTenDangNhap(idNhanVien.trim());
        Integer targetId = targetOpt.map(NhanVien::getIdNhanVien).orElse(parsedTargetId);
        String targetUsername = targetOpt.map(NhanVien::getTenDangNhap)
                .orElse(parsedTargetId == null ? idNhanVien.trim() : null);

        if (auth.isNhanVien() && !matchesEmployeeCode(idNhanVien, auth.userId(), auth.username())) {
            return RbacResponses.forbidden("Bạn chỉ được xem điểm chuyên cần của chính mình.");
        }
        if (auth.isTruongPhong() && !matchesEmployeeCode(idNhanVien, auth.userId(), auth.username())) {
            boolean sameDept = targetOpt.map(nv -> auth.isSameDepartment(nv.getIdPhongBan())).orElse(false);
            if (!sameDept) {
                return RbacResponses.forbidden("Trưởng phòng chỉ được xem điểm chuyên cần của bản thân và nhân viên phòng mình.");
            }
        }

        int totalLateTimes = 0;
        int totalLateMinutes = 0;

        for (Map<String, Object> log : attendanceLogs) {
            String code = String.valueOf(log.getOrDefault("employeeCode", ""));
            if (matchesEmployeeCode(code, targetId, targetUsername)) {
                Object lateObj = log.get("lateMinutes");
                int late = (lateObj instanceof Number num) ? num.intValue() : 0;
                if (late > 0) {
                    totalLateTimes++;
                    totalLateMinutes += late;
                }
            }
        }

        double calculatedScore = Math.max(50.0, 100.0 - (totalLateTimes * 5.0));
        double scale5 = Math.max(0.0, Math.round((5.0 - totalLateTimes * 0.2) * 10.0) / 10.0);

        Map<String, Object> res = new LinkedHashMap<>();
        res.put("idNhanVien", targetId != null ? targetId : idNhanVien);
        res.put("tieuChiKpi", "Kỷ luật & Chuyên cần");
        res.put("tiLeChuyenCan", calculatedScore);
        res.put("tiLeDungGio", calculatedScore);
        res.put("diemChuyenCan", scale5);
        res.put("soNgayDiLam", 22);
        res.put("soNgayDiMuon", totalLateTimes);
        res.put("soLanDiTre", totalLateTimes);
        res.put("tongSoPhutTre", totalLateMinutes);
        res.put("workStartTime", workStartTime.toString());
        res.put("readOnly", true);
        res.put("dssRule", "Đồng bộ từ máy chấm công (mốc đúng giờ " + workStartTime + "); so khớp chính xác mã nhân viên.");
        return ResponseEntity.ok(res);
    }

    /**
     * So khớp chính xác mã nhân viên (hỗ trợ các dạng id, 100+id, 1000+id và username).
     * Tuyệt đối KHÔNG dùng endsWith() để tránh #1 khớp nhầm #11, #21...
     */
    public static boolean matchesEmployeeCode(String rawCode, Integer targetId, String targetUsername) {
        if (rawCode == null) return false;
        String clean = rawCode.trim().toLowerCase(Locale.ROOT);
        if (clean.isEmpty()) return false;

        if (targetUsername != null && !targetUsername.isBlank()
                && clean.equals(targetUsername.trim().toLowerCase(Locale.ROOT))) {
            return true;
        }
        if (targetId != null && targetId > 0) {
            return clean.equals(String.valueOf(targetId))
                    || clean.equals(String.valueOf(100 + targetId))
                    || clean.equals(String.valueOf(1000 + targetId));
        }
        return false;
    }

    private ResolvedEmployee resolveEmployeeFromDb(String rawCode, AuthUser fallbackAuth) {
        String clean = rawCode.trim();
        Integer numeric = parsePositiveInt(clean);
        Optional<NhanVien> found = Optional.empty();

        if (numeric != null) {
            found = nhanVienRepository.findById(numeric);
            if (found.isEmpty() && numeric > 1000 && numeric < 2000) {
                found = nhanVienRepository.findById(numeric - 1000);
            }
            if (found.isEmpty() && numeric > 100 && numeric < 200) {
                found = nhanVienRepository.findById(numeric - 100);
            }
        } else {
            found = nhanVienRepository.findByTenDangNhap(clean);
        }

        if (found.isPresent()) {
            NhanVien nv = found.get();
            return new ResolvedEmployee(
                    String.valueOf(nv.getIdNhanVien()),
                    nv.getHoTen(),
                    nv.getIdPhongBan()
            );
        }

        if (fallbackAuth != null) {
            if (fallbackAuth.isAdmin()) {
                return new ResolvedEmployee("999", "Quản Trị Viên Hệ Thống", fallbackAuth.idPhongBan());
            }
            if (fallbackAuth.isGiamDoc()) {
                return new ResolvedEmployee("888", "TS. Nguyễn Thế Anh", null);
            }
            return new ResolvedEmployee(
                    String.valueOf(fallbackAuth.userId()),
                    "Nhân viên " + fallbackAuth.username(),
                    fallbackAuth.idPhongBan()
            );
        }

        if ("999".equals(clean)) return new ResolvedEmployee("999", "Quản Trị Viên Hệ Thống", 1);
        if ("888".equals(clean)) return new ResolvedEmployee("888", "TS. Nguyễn Thế Anh", null);
        return new ResolvedEmployee(clean, "Nhân viên Mã #" + clean, null);
    }

    private static Integer parsePositiveInt(String raw) {
        if (raw == null) return null;
        try {
            int v = Integer.parseInt(raw.trim());
            return v > 0 ? v : null;
        } catch (NumberFormatException e) {
            return null;
        }
    }

    private void updateDeviceStatus(String devId, double temp, double hum) {
        Map<String, Object> dev = deviceRegistry.computeIfAbsent(devId, k -> new HashMap<>());
        dev.put("deviceId", devId);
        dev.put("deviceName", "WOKWI_STATION_01".equals(devId)
                ? "Máy chấm công cổng chính (ESP32 Wokwi)"
                : "Thiết bị chấm công (" + devId + ")");
        dev.put("location", "Cổng Chính - Tầng 1");
        dev.put("status", "ONLINE");
        dev.put("workStartTime", workStartTime.toString());
        dev.put("lastHeartbeat", LocalDateTime.now().format(FULL_FMT));
        dev.put("temperature", Math.round(temp * 10.0) / 10.0);
        dev.put("humidity", Math.round(hum * 10.0) / 10.0);
    }
}
