package com.hrm.kpi_dss.security;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.Instant;
import java.util.Base64;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Dịch vụ ký và xác thực Bearer token chuẩn HMAC-SHA256 (HS256) chứa (userId, username, role, idPhongBan, iat, iatm, exp, jti).
 * Hỗ trợ thu hồi token ngay lập tức khi đăng xuất (sau khi xác minh chữ ký) và vô hiệu hóa toàn bộ phiên cũ theo userId
 * khi tài khoản bị khóa, đổi vai trò hoặc đặt lại mật khẩu.
 */
@Service
public class TokenService {

    private static final String HEADER_B64 = Base64.getUrlEncoder().withoutPadding()
            .encodeToString("{\"alg\":\"HS256\",\"typ\":\"JWT\"}".getBytes(StandardCharsets.UTF_8));
    private static final Pattern STRING_FIELD = Pattern.compile("\"([a-zA-Z0-9_]+)\"\\s*:\\s*\"([^\"]*)\"");
    private static final Pattern NUMBER_FIELD = Pattern.compile("\"([a-zA-Z0-9_]+)\"\\s*:\\s*(-?\\d+)");

    private final byte[] secretBytes;
    private final long ttlSeconds;
    private final Map<String, Long> revokedTokens = new ConcurrentHashMap<>();
    private final Map<Integer, Long> userInvalidBeforeMs = new ConcurrentHashMap<>();
    private final AtomicLong monotonicClockMs = new AtomicLong(0L);

    public TokenService(
            @Value("${app.auth.secret:HRM_KPI_DSS_HS256_SECRET_KEY_2026_CHANGE_IN_PROD}") String secret,
            @Value("${app.auth.ttl-hours:24}") long ttlHours) {
        this.secretBytes = secret.getBytes(StandardCharsets.UTF_8);
        this.ttlSeconds = Math.max(1, ttlHours) * 3600L;
    }

    public String issueToken(Integer userId, String username, String role, Integer idPhongBan) {
        String safeUser = escapeJson(username != null ? username.trim() : "");
        String safeRole = escapeJson(role != null ? role.trim().toUpperCase() : "NHAN_VIEN");
        String jti = UUID.randomUUID().toString();
        long iatMs = nextTimestampMs();
        long iat = iatMs / 1000L;
        long exp = Instant.now().getEpochSecond() + ttlSeconds;
        String deptJson = idPhongBan != null ? idPhongBan.toString() : "null";

        String payloadJson = "{\"uid\":" + (userId != null ? userId : 0)
                + ",\"sub\":\"" + safeUser + "\""
                + ",\"role\":\"" + safeRole + "\""
                + ",\"dept\":" + deptJson
                + ",\"jti\":\"" + jti + "\""
                + ",\"iat\":" + iat
                + ",\"iatm\":" + iatMs
                + ",\"exp\":" + exp + "}";

        String payloadB64 = Base64.getUrlEncoder().withoutPadding()
                .encodeToString(payloadJson.getBytes(StandardCharsets.UTF_8));
        String signingInput = HEADER_B64 + "." + payloadB64;
        String sigB64 = sign(signingInput);
        return signingInput + "." + sigB64;
    }

    public Optional<AuthUser> verifyToken(String token) {
        String[] parts = parseAndVerifySignature(token);
        if (parts == null) return Optional.empty();

        try {
            String payloadJson = new String(Base64.getUrlDecoder().decode(parts[1]), StandardCharsets.UTF_8);
            Long exp = extractLong(payloadJson, "exp");
            long now = Instant.now().getEpochSecond();
            if (exp == null || exp < now) {
                return Optional.empty();
            }

            String jti = extractString(payloadJson, "jti");
            if (jti != null && revokedTokens.containsKey(jti)) {
                return Optional.empty();
            }

            Long uid = extractLong(payloadJson, "uid");
            String sub = extractString(payloadJson, "sub");
            String role = extractString(payloadJson, "role");
            Long dept = extractLong(payloadJson, "dept");

            if (uid == null || role == null || role.isBlank()) {
                return Optional.empty();
            }

            Long invalidBefore = userInvalidBeforeMs.get(uid.intValue());
            if (invalidBefore != null) {
                Long iatMs = extractLong(payloadJson, "iatm");
                if (iatMs == null) {
                    Long iatSec = extractLong(payloadJson, "iat");
                    iatMs = iatSec != null ? iatSec * 1000L : (exp - ttlSeconds) * 1000L;
                }
                if (iatMs < invalidBefore) {
                    return Optional.empty();
                }
            }

            return Optional.of(new AuthUser(
                    uid.intValue(),
                    sub != null ? sub : "",
                    role.toUpperCase(),
                    dept != null ? dept.intValue() : null,
                    false
            ));
        } catch (IllegalArgumentException e) {
            return Optional.empty();
        }
    }

    /**
     * Chỉ thu hồi token sau khi xác minh chữ ký HMAC-SHA256 hợp lệ và chưa quá hạn
     * (chống tấn công xả token giả làm tràn bộ nhớ RAM trên endpoint /api/auth/logout công khai).
     */
    public boolean revokeToken(String token) {
        String[] parts = parseAndVerifySignature(token);
        if (parts == null) return false;
        try {
            String payloadJson = new String(Base64.getUrlDecoder().decode(parts[1]), StandardCharsets.UTF_8);
            String jti = extractString(payloadJson, "jti");
            Long exp = extractLong(payloadJson, "exp");
            long now = Instant.now().getEpochSecond();
            revokedTokens.entrySet().removeIf(e -> e.getValue() < now);
            if (jti != null && !jti.isBlank() && exp != null && exp >= now) {
                revokedTokens.put(jti, exp);
                return true;
            }
            return false;
        } catch (IllegalArgumentException ignored) {
            return false;
        }
    }

    /**
     * Vô hiệu hóa ngay lập tức mọi token đã cấp trước thời điểm hiện tại cho userId
     * (gọi khi khóa tài khoản, cho nghỉ việc, đổi vai trò hoặc đặt lại mật khẩu).
     */
    public void invalidateUserTokens(Integer userId) {
        if (userId == null) return;
        long cutoffMs = nextTimestampMs();
        userInvalidBeforeMs.put(userId, cutoffMs);
    }

    public boolean isUserTokenInvalidated(Integer userId) {
        return userId != null && userInvalidBeforeMs.containsKey(userId);
    }

    private String[] parseAndVerifySignature(String token) {
        if (token == null || token.isBlank()) return null;
        String[] parts = token.trim().split("\\.");
        if (parts.length != 3) return null;
        String signingInput = parts[0] + "." + parts[1];
        String expectedSig = sign(signingInput);
        if (!MessageDigest.isEqual(
                expectedSig.getBytes(StandardCharsets.UTF_8),
                parts[2].getBytes(StandardCharsets.UTF_8))) {
            return null;
        }
        return parts;
    }

    private long nextTimestampMs() {
        return monotonicClockMs.updateAndGet(prev -> Math.max(System.currentTimeMillis(), prev + 1L));
    }

    public static String extractBearerToken(String authorizationHeader) {
        if (authorizationHeader == null) return null;
        String trimmed = authorizationHeader.trim();
        if (trimmed.regionMatches(true, 0, "Bearer ", 0, 7)) {
            String tok = trimmed.substring(7).trim();
            return tok.isEmpty() ? null : tok;
        }
        return null;
    }

    private String sign(String data) {
        try {
            Mac mac = Mac.getInstance("HmacSHA256");
            mac.init(new SecretKeySpec(secretBytes, "HmacSHA256"));
            byte[] raw = mac.doFinal(data.getBytes(StandardCharsets.UTF_8));
            return Base64.getUrlEncoder().withoutPadding().encodeToString(raw);
        } catch (Exception e) {
            throw new IllegalStateException("Không thể ký HMAC-SHA256 token", e);
        }
    }

    private static String escapeJson(String val) {
        return val.replace("\\", "").replace("\"", "");
    }

    private static String extractString(String json, String key) {
        Matcher m = STRING_FIELD.matcher(json);
        while (m.find()) {
            if (key.equals(m.group(1))) return m.group(2);
        }
        return null;
    }

    private static Long extractLong(String json, String key) {
        Matcher m = NUMBER_FIELD.matcher(json);
        while (m.find()) {
            if (key.equals(m.group(1))) {
                try {
                    return Long.parseLong(m.group(2));
                } catch (NumberFormatException ignored) {
                    return null;
                }
            }
        }
        return null;
    }
}
