package com.hrm.kpi_dss.security;

import jakarta.servlet.http.HttpServletRequest;

/**
 * Thông tin phiên người dùng đã được xác thực phía Server từ Bearer token (hoặc thiết bị IoT qua X-API-Key).
 */
public record AuthUser(
        Integer userId,
        String username,
        String role,
        Integer idPhongBan,
        boolean hardwareDevice
) {
    public static final String REQUEST_ATTR = "HRM_AUTH_USER";

    public static AuthUser hardware() {
        return new AuthUser(-1, "WOKWI_DEVICE", "IOT_DEVICE", null, true);
    }

    public static AuthUser fromRequest(HttpServletRequest request) {
        if (request == null) return null;
        Object attr = request.getAttribute(REQUEST_ATTR);
        return (attr instanceof AuthUser au) ? au : null;
    }

    public boolean isAdmin() {
        return "ADMIN".equalsIgnoreCase(role);
    }

    public boolean isGiamDoc() {
        return "GIAM_DOC".equalsIgnoreCase(role);
    }

    public boolean isTruongPhong() {
        return "TRUONG_PHONG".equalsIgnoreCase(role);
    }

    public boolean isNhanVien() {
        return "NHAN_VIEN".equalsIgnoreCase(role);
    }

    public boolean isHardware() {
        return hardwareDevice || "IOT_DEVICE".equalsIgnoreCase(role);
    }

    public boolean isSameUser(Integer targetId) {
        return userId != null && targetId != null && userId.equals(targetId);
    }

    public boolean isSameDepartment(Integer targetDeptId) {
        return idPhongBan != null && targetDeptId != null && idPhongBan.equals(targetDeptId);
    }
}
