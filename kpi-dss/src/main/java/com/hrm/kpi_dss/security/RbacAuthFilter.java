package com.hrm.kpi_dss.security;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.Ordered;
import org.springframework.core.annotation.Order;
import org.springframework.http.MediaType;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Optional;
import java.util.Set;

/**
 * Filter xác thực Bearer token phía Server cho toàn bộ endpoint /api/**.
 * Không tin cậy header X-User-Role hay cờ phân quyền gửi từ client.
 */
@Component
@Order(Ordered.HIGHEST_PRECEDENCE)
public class RbacAuthFilter extends OncePerRequestFilter {

    private static final Set<String> PUBLIC_API_PATHS = Set.of(
            "/api/status",
            "/api/auth/login",
            "/api/auth/register",
            "/api/auth/current",
            "/api/auth/logout"
    );

    private static final Set<String> IOT_KEY_PATHS = Set.of(
            "/api/iot/attendance",
            "/api/iot/heartbeat"
    );

    private final TokenService tokenService;
    private final byte[] iotApiKeyBytes;

    public RbacAuthFilter(
            TokenService tokenService,
            @Value("${app.iot.api-key:HRM_IOT_SECRET_2026}") String iotApiKey) {
        this.tokenService = tokenService;
        this.iotApiKeyBytes = iotApiKey.getBytes(StandardCharsets.UTF_8);
    }

    @Override
    protected void doFilterInternal(HttpServletRequest request,
                                    HttpServletResponse response,
                                    FilterChain filterChain) throws ServletException, IOException {
        String path = request.getRequestURI();

        // Cho phép tài nguyên tĩnh (index.html, ảnh, tài liệu wokwi...) đi qua
        if (path == null || !path.startsWith("/api/")) {
            filterChain.doFilter(request, response);
            return;
        }

        // Cho phép CORS preflight OPTIONS
        if ("OPTIONS".equalsIgnoreCase(request.getMethod())) {
            applyCorsHeaders(response);
            response.setStatus(HttpServletResponse.SC_OK);
            return;
        }

        // Thử giải mã Bearer token nếu client gửi kèm (dùng cả cho /api/auth/register bởi ADMIN và /api/auth/current)
        String token = TokenService.extractBearerToken(request.getHeader("Authorization"));
        Optional<AuthUser> authOpt = tokenService.verifyToken(token);
        authOpt.ifPresent(au -> request.setAttribute(AuthUser.REQUEST_ATTR, au));

        // Cho phép các endpoint xác thực & health-check công khai
        if (PUBLIC_API_PATHS.contains(path)) {
            filterChain.doFilter(request, response);
            return;
        }

        // Cho phép mạch ESP32 Wokwi gọi /api/iot/attendance và /api/iot/heartbeat qua X-API-Key hợp lệ
        if (authOpt.isEmpty() && "POST".equalsIgnoreCase(request.getMethod()) && IOT_KEY_PATHS.contains(path)) {
            String apiKey = request.getHeader("X-API-Key");
            if (isValidIotKey(apiKey)) {
                request.setAttribute(AuthUser.REQUEST_ATTR, AuthUser.hardware());
                filterChain.doFilter(request, response);
                return;
            }
        }

        if (authOpt.isEmpty()) {
            applyCorsHeaders(response);
            response.setStatus(HttpServletResponse.SC_UNAUTHORIZED);
            response.setCharacterEncoding(StandardCharsets.UTF_8.name());
            response.setContentType(MediaType.APPLICATION_JSON_VALUE + ";charset=UTF-8");
            response.getWriter().write(
                    "{\"success\":false,\"error\":\"UNAUTHORIZED\",\"message\":\"Vui lòng đăng nhập để sử dụng API này (thiếu hoặc hết hạn Bearer token).\"}"
            );
            return;
        }

        filterChain.doFilter(request, response);
    }

    private boolean isValidIotKey(String candidate) {
        if (candidate == null || candidate.isBlank()) return false;
        return MessageDigest.isEqual(
                iotApiKeyBytes,
                candidate.trim().getBytes(StandardCharsets.UTF_8)
        );
    }

    private static void applyCorsHeaders(HttpServletResponse response) {
        response.setHeader("Access-Control-Allow-Origin", "*");
        response.setHeader("Access-Control-Allow-Methods", "GET, POST, PUT, PATCH, DELETE, OPTIONS");
        response.setHeader("Access-Control-Allow-Headers",
                "Authorization, Content-Type, X-API-Key, X-User-Role, ngrok-skip-browser-warning");
    }
}
