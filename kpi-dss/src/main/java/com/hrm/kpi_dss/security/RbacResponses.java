package com.hrm.kpi_dss.security;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;

import java.util.Map;

/**
 * Tiện ích trả phản hồi lỗi xác thực / phân quyền chuẩn JSON (401 / 403).
 */
public final class RbacResponses {

    private RbacResponses() {
    }

    public static ResponseEntity<Map<String, Object>> unauthorized() {
        return ResponseEntity.status(HttpStatus.UNAUTHORIZED).body(Map.of(
                "success", false,
                "error", "UNAUTHORIZED",
                "message", "Phiên đăng nhập không hợp lệ hoặc đã hết hạn."
        ));
    }

    public static ResponseEntity<Map<String, Object>> forbidden(String message) {
        return ResponseEntity.status(HttpStatus.FORBIDDEN).body(Map.of(
                "success", false,
                "error", "FORBIDDEN",
                "message", message
        ));
    }
}
