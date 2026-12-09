import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/nhan_vien.dart';
import '../models/dss_result.dart';
import '../models/ai_risk.dart';
import '../models/tieu_chi_kpi.dart';

class ApiService {
  static final ApiService _instance = ApiService._internal();
  factory ApiService() => _instance;
  ApiService._internal();

  /// Tự động xác định Base URL phù hợp theo nền tảng chạy (Web / Desktop / Android Emulator)
  static String _getDefaultBaseUrl() {
    if (kIsWeb) {
      return 'http://localhost:8089';
    }
    if (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux) {
      return 'http://localhost:8089';
    }
    // Mặc định cho Android Emulator
    return 'http://10.0.2.2:8089';
  }

  String baseUrl = _getDefaultBaseUrl();
  String? _authToken;

  String? get authToken => _authToken;

  void setAuthToken(String? token) {
    final trimmed = token?.trim();
    _authToken = (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
  }

  void clearAuthToken() {
    _authToken = null;
  }

  Map<String, String> _authHeaders({bool json = false}) {
    final headers = <String, String>{
      'ngrok-skip-browser-warning': 'true',
    };
    if (json) {
      headers['Content-Type'] = 'application/json';
    }
    if (_authToken != null && _authToken!.isNotEmpty) {
      headers['Authorization'] = 'Bearer $_authToken';
    }
    return headers;
  }

  bool _isAuthError(int statusCode) => statusCode == 401 || statusCode == 403;

  Map<String, dynamic> _tryDecodeMap(List<int> bytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return <String, dynamic>{};
  }

  /// Bộ nhớ đệm kết quả DSS trong phiên
  final Map<int, DssResult> _cachedDssResults = {};

  // Thời gian chờ tối đa cho request (5 giây)
  final Duration timeoutDuration = const Duration(seconds: 5);

  void setBaseUrl(String url) {
    var trimmed = url.trim();
    if (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    baseUrl = trimmed;
  }

  /// Kiểm tra kết nối tới Server Spring Boot
  Future<Map<String, dynamic>> testConnection() async {
    final startTime = DateTime.now();
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/status'), headers: _authHeaders())
          .timeout(timeoutDuration);
      final latency = DateTime.now().difference(startTime).inMilliseconds;
      if (res.statusCode == 200) {
        return {
          'success': true,
          'message': 'Kết nối thành công! Phản hồi sau ${latency}ms',
          'latency': latency,
        };
      } else {
        return {
          'success': false,
          'message': 'Server phản hồi mã lỗi HTTP ${res.statusCode}',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Không thể kết nối tới $baseUrl: $e',
      };
    }
  }

  /// Đăng xuất và thu hồi Bearer token ở Backend
  Future<void> logout() async {
    try {
      if (_authToken != null && _authToken!.isNotEmpty) {
        await http
            .post(
              Uri.parse('$baseUrl/api/auth/logout'),
              headers: _authHeaders(json: true),
            )
            .timeout(const Duration(seconds: 3));
      }
    } catch (_) {}
    clearAuthToken();
    _cachedDssResults.clear();
  }

  /// Đăng nhập tài khoản qua API Backend /api/auth/login
  Future<Map<String, dynamic>> login(String username, String password) async {
    try {
      final body = jsonEncode({
        'username': username,
        'password': password,
      });

      final res = await http.post(
        Uri.parse('$baseUrl/api/auth/login'),
        headers: {'Content-Type': 'application/json', 'ngrok-skip-browser-warning': 'true'},
        body: body,
      ).timeout(timeoutDuration);

      if (res.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(utf8.decode(res.bodyBytes));
        final bool isOk = data['success'] == true || data['status'] == 'SUCCESS';
        if (isOk && data['user'] != null) {
          setAuthToken(data['token']?.toString());
          _cachedDssResults.clear();
          final uMap = Map<String, dynamic>.from(data['user'] as Map);
          if (uMap['role'] == null && data['role'] != null) {
            uMap['role'] = data['role'];
          }
          if (uMap['idVaiTro'] == null && data['idVaiTro'] != null) {
            uMap['idVaiTro'] = data['idVaiTro'];
          }
          return {
            'success': true,
            'token': _authToken,
            'user': NhanVien.fromJson(uMap),
            'role': data['role'] ?? 'NHAN_VIEN',
            'roleName': data['roleName'] ?? 'Nhân Viên',
            'message': data['message'] ?? 'Đăng nhập thành công',
          };
        }
      }
      final err = _tryDecodeMap(res.bodyBytes);
      return {'success': false, 'message': err['message'] ?? 'Tài khoản hoặc mật khẩu không chính xác'};
    } catch (e) {
      return {
        'success': false,
        'networkError': true,
        'message': 'Không thể kết nối Backend ($baseUrl): $e',
      };
    }
  }

  /// Lấy danh sách nhân viên theo phạm vi phân quyền ở Backend
  Future<List<NhanVien>> getAllEmployees() async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/nhan-vien/danh-sach'), headers: _authHeaders())
          .timeout(timeoutDuration);
      if (_isAuthError(res.statusCode)) {
        return [];
      }
      if (res.statusCode == 200) {
        final List<dynamic> data = jsonDecode(utf8.decode(res.bodyBytes));
        return data.map((item) => NhanVien.fromJson(item)).toList();
      }
      return _getMock50Employees();
    } catch (e) {
      return _getMock50Employees();
    }
  }

  /// Lấy thông tin chi tiết 1 nhân viên (dùng cho Hồ sơ cá nhân chỉ đọc, chống IDOR ở Backend)
  Future<NhanVien?> getEmployeeById(int idNhanVien) async {
    try {
      final res = await http
          .get(
            Uri.parse('$baseUrl/api/nhan-vien/$idNhanVien'),
            headers: _authHeaders(),
          )
          .timeout(timeoutDuration);
      if (res.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(utf8.decode(res.bodyBytes));
        return NhanVien.fromJson(data);
      }
      if (_isAuthError(res.statusCode) || res.statusCode == 404) {
        return null;
      }
    } catch (_) {}
    return null;
  }

  /// Lấy kết quả DSS và phân loại 9-box của nhân viên
  Future<DssResult?> getDssResult(int idNhanVien) async {
    if (_cachedDssResults.containsKey(idNhanVien)) {
      return _cachedDssResults[idNhanVien];
    }
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/dss/nhan-vien/$idNhanVien'), headers: _authHeaders())
          .timeout(timeoutDuration);
      if (_isAuthError(res.statusCode) || res.statusCode == 404) {
        return null;
      }
      if (res.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(utf8.decode(res.bodyBytes));
        return DssResult.fromJson(data);
      }
      return _getMockDssResult(idNhanVien);
    } catch (e) {
      return _getMockDssResult(idNhanVien);
    }
  }

  /// Lấy ma trận 9-Box toàn công ty (Chỉ Ban Giám Đốc)
  Future<Map<String, dynamic>> getCompany9BoxMatrix() async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/dss/matrix'), headers: _authHeaders())
          .timeout(timeoutDuration);
      if (_isAuthError(res.statusCode)) {
        return {'totalAssessed': 0, 'matrix': <String, dynamic>{}, 'forbidden': true};
      }
      if (res.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(utf8.decode(res.bodyBytes));
        if (data.containsKey('matrix') && data['totalAssessed'] != null) {
          return data;
        }
      }
      return _getMockCompany9Box();
    } catch (e) {
      return _getMockCompany9Box();
    }
  }

  /// Đọc cấu hình trọng số DSS động từ dbo.quy_tac_dss
  Future<Map<String, dynamic>> getDssConfig() async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/dss/config'), headers: _authHeaders())
          .timeout(timeoutDuration);
      if (res.statusCode == 200) {
        return _tryDecodeMap(res.bodyBytes);
      }
      final err = _tryDecodeMap(res.bodyBytes);
      return {
        'success': false,
        'message': err['message'] ?? 'Không thể tải cấu hình DSS (HTTP ${res.statusCode})',
      };
    } catch (e) {
      return {
        'success': false,
        'trongSoKpi': 0.60,
        'trongSoAsk': 0.40,
        'ratioOption': 0,
        'congThuc': 'S = 0.60 * KPI + 0.40 * ASK',
        'message': 'Không kết nối được Backend ($baseUrl): $e',
      };
    }
  }

  /// Ban Giám Đốc lưu trọng số KPI/ASK thật xuống bảng dbo.quy_tac_dss
  Future<Map<String, dynamic>> updateDssConfig({
    required double trongSoKpi,
    required double trongSoAsk,
    bool recalculateExisting = true,
  }) async {
    try {
      final res = await http
          .put(
            Uri.parse('$baseUrl/api/dss/config'),
            headers: _authHeaders(json: true),
            body: jsonEncode({
              'trongSoKpi': trongSoKpi,
              'trongSoAsk': trongSoAsk,
              'recalculateExisting': recalculateExisting,
            }),
          )
          .timeout(const Duration(seconds: 10));
      final data = _tryDecodeMap(res.bodyBytes);
      if (res.statusCode == 200) {
        _cachedDssResults.clear();
        data['success'] = true;
        return data;
      }
      return {
        'success': false,
        'message': data['message'] ?? data['error'] ?? 'Lỗi lưu cấu hình DSS (HTTP ${res.statusCode})',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Không thể kết nối Backend ($baseUrl): $e',
      };
    }
  }

  /// Ban Giám Đốc phê duyệt chốt cuối toàn bộ quyết sách DSS xuống SQL Server
  Future<Map<String, dynamic>> approveAllDss({int? idKyDanhGia}) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/dss/duyet-toan-bo'),
            headers: _authHeaders(json: true),
            body: jsonEncode({
              'idKyDanhGia': ?idKyDanhGia,
            }),
          )
          .timeout(const Duration(seconds: 12));
      final data = _tryDecodeMap(res.bodyBytes);
      if (res.statusCode == 200) {
        _cachedDssResults.clear();
        data['success'] = true;
        return data;
      }
      return {
        'success': false,
        'message': data['message'] ?? data['error'] ?? 'Không thể phê duyệt quyết sách (HTTP ${res.statusCode})',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Không thể kết nối Backend ($baseUrl): $e',
      };
    }
  }

  /// Danh sách thiết bị chấm công IoT (Chỉ ADMIN / GIAM_DOC)
  Future<List<Map<String, dynamic>>> getIotDevices() async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/iot/devices'), headers: _authHeaders())
          .timeout(timeoutDuration);
      if (_isAuthError(res.statusCode)) {
        return [];
      }
      if (res.statusCode == 200) {
        final List<dynamic> data = jsonDecode(utf8.decode(res.bodyBytes));
        return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } catch (_) {}
    return [];
  }

  /// AI 1: Lấy dự báo nguy cơ nghỉ việc từ mô hình AI (Random Forest)
  Future<AiRisk?> getAiRisk(int idNhanVien) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/ai/du-bao/nhan-vien/$idNhanVien'), headers: _authHeaders())
          .timeout(timeoutDuration);
      if (_isAuthError(res.statusCode) || res.statusCode == 404) {
        return null;
      }
      if (res.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(utf8.decode(res.bodyBytes));
        return AiRisk.fromJson(data);
      }
      return _getMockAiRisk(idNhanVien);
    } catch (e) {
      return _getMockAiRisk(idNhanVien);
    }
  }

  /// AI 1: Lấy danh sách dự báo rủi ro AI (GIAM_DOC: toàn công ty; TRUONG_PHONG: phòng ban)
  Future<List<Map<String, dynamic>>> getAllAiRisks() async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/ai/du-bao/danh-sach'), headers: _authHeaders())
          .timeout(timeoutDuration);
      if (_isAuthError(res.statusCode)) {
        return [];
      }
      if (res.statusCode == 200) {
        final List<dynamic> data = jsonDecode(utf8.decode(res.bodyBytes));
        return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
      return _getMockAllAiRisks();
    } catch (e) {
      return _getMockAllAiRisks();
    }
  }

  /// AI 1: Kích hoạt quét & đồng bộ dự báo nghỉ việc toàn công ty (Chỉ GIAM_DOC)
  Future<Map<String, dynamic>> syncAllAiTurnover() async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/ai/du-bao/dong-bo-toan-bo'),
            headers: _authHeaders(json: true),
          )
          .timeout(const Duration(seconds: 25));
      final data = _tryDecodeMap(res.bodyBytes);
      if (res.statusCode == 200 && data['success'] != false) {
        data['success'] = true;
        data['message'] ??= 'Đã quét & đồng bộ dự báo nghỉ việc AI toàn công ty.';
        return data;
      }
      return {
        'success': false,
        'message': data['message'] ?? data['error'] ?? 'Không thể quét AI (HTTP ${res.statusCode}).',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Không thể kết nối Backend ($baseUrl): $e',
      };
    }
  }

  /// AI 2: Gợi ý đào tạo cá nhân hóa theo Competency Gap (KNN)
  Future<Map<String, dynamic>> getTrainingRecommendations(int idNhanVien) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/ai/training-recommendations/$idNhanVien'), headers: _authHeaders())
          .timeout(timeoutDuration);
      if (_isAuthError(res.statusCode)) {
        return {'idNhanVien': idNhanVien, 'recommendations': <dynamic>[], 'forbidden': true};
      }
      if (res.statusCode == 200) {
        return jsonDecode(utf8.decode(res.bodyBytes));
      }
    } catch (_) {}
    return {
      'idNhanVien': idNhanVien,
      'competencyGap': 'Lãnh đạo & Quản trị mục tiêu OKR',
      'algorithm': 'K-Nearest Neighbors (KNN)',
      'recommendations': [
        {'khoaHoc': 'Kỹ Năng Lãnh Đạo & Quản Trị Mục Tiêu OKR/KPI', 'tiLePhuHop': 94.5, 'thoiLuong': '30 giờ', 'hinhThuc': 'Online + Coaching'},
        {'khoaHoc': 'Nghệ Thuật Đàm Phán & Giao Tiếp Chiến Lược', 'tiLePhuHop': 89.0, 'thoiLuong': '20 giờ', 'hinhThuc': 'Workshop'},
      ]
    };
  }

  /// AI 3: Phát hiện bất thường & Thiên vị trong chấm điểm (Isolation Forest — Chỉ GIAM_DOC)
  Future<List<Map<String, dynamic>>> getAnomalies() async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/ai/anomalies'), headers: _authHeaders())
          .timeout(timeoutDuration);
      if (_isAuthError(res.statusCode)) {
        return [];
      }
      if (res.statusCode == 200) {
        final List<dynamic> data = jsonDecode(utf8.decode(res.bodyBytes));
        return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } catch (_) {}
    return [
      {
        'idNhanVien': 14,
        'hoTen': 'Lê Văn Cường',
        'phongBan': 'Kinh Doanh',
        'diemQuanLy': 4.9,
        'hieuSuatThucTe': 2.3,
        'loaiBatThuong': 'OVER_RATED',
        'canhBao': 'CỜ ĐỎ: Quản lý ưu ái quá mức! Điểm đánh giá (4.9) cao bất thường so với doanh số thực tế (2.3).',
        'mucDo': 'HIGH'
      },
      {
        'idNhanVien': 22,
        'hoTen': 'Ngô Minh Tú',
        'phongBan': 'CNTT',
        'diemQuanLy': 2.0,
        'hieuSuatThucTe': 4.6,
        'loaiBatThuong': 'UNDER_RATED',
        'canhBao': 'CỜ ĐỎ: Dấu hiệu trù dập! Điểm quản lý chấm (2.0) thấp bất thường so với tiến độ task hoàn thành 100% (4.6).',
        'mucDo': 'HIGH'
      }
    ];
  }

  /// AI 4: Báo cáo phân tích cảm xúc phản hồi 360 & Tinh thần công ty (NLP — Chỉ GIAM_DOC)
  Future<Map<String, dynamic>> getSentimentMoraleReport() async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/ai/sentiment/report'), headers: _authHeaders())
          .timeout(timeoutDuration);
      if (_isAuthError(res.statusCode)) {
        return {'forbidden': true};
      }
      if (res.statusCode == 200) {
        return jsonDecode(utf8.decode(res.bodyBytes));
      }
    } catch (_) {}
    return {
      'companyMoraleScore': 8.2,
      'totalFeedbacks': 45,
      'positiveRate': 76.5,
      'neutralRate': 15.0,
      'negativeRate': 8.5,
      'burnoutAlerts': 2,
      'topPositiveKeywords': ['nhiệt tình', 'hỗ trợ tốt', 'chuyên nghiệp', 'gắn kết'],
      'topRiskKeywords': ['áp lực deadline', 'tăng ca nhiều']
    };
  }

  /// AI 4: Phân tích cảm xúc nhận xét trực tiếp (NLP)
  Future<Map<String, dynamic>> analyzeSentiment(String comment, String name) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/api/ai/sentiment/analyze'),
        headers: _authHeaders(json: true),
        body: jsonEncode({'noiDung': comment, 'hoTen': name}),
      ).timeout(timeoutDuration);
      if (_isAuthError(res.statusCode)) {
        final err = _tryDecodeMap(res.bodyBytes);
        return {
          'forbidden': true,
          'hoTen': name,
          'noiDung': comment,
          'sacThai': 'RESTRICTED',
          'diemCamXuc': 0.0,
          'danhGia': err['message'] ?? 'Bạn không có quyền sử dụng tính năng này.',
        };
      }
      if (res.statusCode == 200) {
        return jsonDecode(utf8.decode(res.bodyBytes));
      }
    } catch (_) {}
    final lower = comment.toLowerCase();
    final isPos = lower.contains('tốt') || lower.contains('hài lòng') || lower.contains('tuyệt');
    return {
      'hoTen': name,
      'noiDung': comment,
      'sacThai': isPos ? 'POSITIVE' : 'NEUTRAL',
      'diemCamXuc': isPos ? 0.85 : 0.0,
      'danhGia': isPos ? 'Phản hồi tích cực, nhân viên gắn bó.' : 'Phản hồi đóng góp trung tính.'
    };
  }

  /// Gửi câu hỏi tới Chatbot Trợ Lý AI (Server tự suy quyền lãnh đạo từ Bearer token)
  Future<Map<String, dynamic>> sendChatMessage(String message, {int? idNhanVien, bool isExecutive = false}) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/api/ai/chat'),
        headers: _authHeaders(json: true),
        body: jsonEncode({'message': message}),
      ).timeout(timeoutDuration);
      if (_isAuthError(res.statusCode)) {
        final err = _tryDecodeMap(res.bodyBytes);
        return {
          'reply': err['message'] ?? 'Phiên đăng nhập đã hết hạn hoặc không có quyền truy cập.',
          'modelType': 'SECURITY_RESTRICTED',
          'modelName': 'Bảo mật phân quyền',
          'suggestions': <String>[],
        };
      }
      if (res.statusCode == 200) {
        return jsonDecode(utf8.decode(res.bodyBytes));
      }
    } catch (_) {}
    return _getFallbackChatReply(message, isExecutive: isExecutive);
  }

  static String _normalizeVi(String input) {
    var s = input.trim().toLowerCase();
    const groups = <String, String>{
      'a': 'àáạảãâầấậẩẫăằắặẳẵ',
      'e': 'èéẹẻẽêềếệểễ',
      'i': 'ìíịỉĩ',
      'o': 'òóọỏõôồốộổỗơờớợởỡ',
      'u': 'ùúụủũưừứựửữ',
      'y': 'ỳýỵỷỹ',
      'd': 'đ',
    };
    groups.forEach((base, chars) {
      for (var i = 0; i < chars.length; i++) {
        s = s.replaceAll(chars[i], base);
      }
    });
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static bool _hasAnyPhrase(String norm, List<String> phrases) {
    return phrases.any((p) => norm.contains(p));
  }

  static bool _hasAnyWord(String norm, List<String> words) {
    if (norm.isEmpty) return false;
    final padded = ' ${norm.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim()} ';
    return words.any((w) => padded.contains(' $w '));
  }

  Map<String, dynamic> _getFallbackChatReply(String query, {bool isExecutive = false}) {
    final norm = _normalizeVi(query);

    final isGreeting = norm.isEmpty ||
        _hasAnyPhrase(norm, [
          'xin chao', 'chao ban', 'chao ad', 'chao bot', 'chao ai',
          'ban la ai', 'ban lam duoc gi', 'giup toi', 'ho tro gi', 'co the hoi gi',
        ]) ||
        _hasAnyWord(norm, ['chao', 'hello', 'hi', 'hey', 'alo']);
    final isThanks = _hasAnyPhrase(norm, ['cam on', 'thank', 'thanks']) ||
        _hasAnyWord(norm, ['tks', 'ty']);
    final isGoodbye = _hasAnyPhrase(norm, ['tam biet', 'hen gap lai', 'goodbye']) ||
        _hasAnyWord(norm, ['bye']);

    final isTurnover = _hasAnyPhrase(norm, [
      'nghi viec', 'thoi viec', 'bo viec', 'roi bo', 'nguy co nghi', 'nguy co roi',
      'rui ro nghi', 'rui ro nhan su', 'du bao nghi', 'du bao rui ro', 'ty le nghi',
      'turnover', 'attrition', 'giu chan', 'random forest',
    ]);
    final isTraining = _hasAnyPhrase(norm, [
      'dao tao', 'khoa hoc', 'ky nang', 'nang luc', 'khoang trong ask',
      'lo hong', 'hoc tap', 'nang cao ask', 'boi duong', 'knn',
    ]);
    final isAnomaly = _hasAnyPhrase(norm, [
      'thien vi', 'tru dap', 'bat thuong', 'chenh lech diem', 'lech diem',
      'co do', 'red flag', 'isolation forest', 'isolation', 'phuc tra',
      'khong cong bang', 'cong bang danh gia', 'cong bang trong danh gia',
    ]);
    final isSentiment = _hasAnyPhrase(norm, [
      'cam xuc', 'tam tu', 'tinh than', 'hai long', 'ap luc', 'qua tai',
      'stress', 'buc xuc', 'met moi', 'phan hoi 360', 'khao sat', 'nlp',
    ]);
    final isNineBoxCoach = _hasAnyPhrase(norm, [
      '9-box', '9 box', 'nine box', 'ngoi sao', 'star performer', 'nhom star',
      'nhom stars', 'thang tien', 'thang chuc', 'lo trinh', 'tang luong',
      'bo nhiem', 'nhan tai', 'high potential',
    ]);
    final isKpiGuide = _hasAnyPhrase(norm, [
      'kpi', 'ask', 'dss', 'dat chuan', 'tieu chi danh gia', 'tu danh gia',
      'cach tinh diem', 'cong thuc danh gia', 'diem tong hop', 'cai thien diem',
      'hieu suat', 'xep loai', 'chuan kpi', 'huong dan kpi',
    ]);
    final isAttendance = _hasAnyPhrase(norm, [
      'cham cong', 'may cham cong', 'chuyen can', 'gio giac', 'gio lam viec',
      'di muon', 'di tre', 'check-in', 'check in', 'check-out', 'check out',
      'ky luat', 'quet the', 'nghi phep', 'nghi khong phep', 'iot', 'wokwi', 'esp32',
    ]);
    final isOverview = _hasAnyPhrase(norm, [
      'tong quan', 'toan cong ty', 'tinh hinh cong ty', 'tinh hinh nhan su',
      'bao cao dieu hanh', 'bao cao tong quan', 'bao cao nhan su',
      'tom tat dieu hanh', 'tom tat tinh hinh', 'quy mo nhan su',
      'bao nhieu nhan vien', 'tong so nhan vien',
    ]);

    const execSuggestions = [
      'Ai có nguy cơ nghỉ việc cao nhất?',
      'Gợi ý khóa học cho nhân viên',
      'Kiểm tra thiên vị / trù dập điểm',
      'Đánh giá cảm xúc & sức khỏe tinh thần',
      'Tóm tắt tình hình công ty hôm nay',
    ];
    const empSuggestions = [
      'Gợi ý khóa đào tạo cho tôi',
      'Hướng dẫn cách đạt chuẩn KPI',
      'Quy định chấm công',
      'Bí quyết đạt nhóm Ngôi Sao 9-Box',
    ];

    // RBAC: Chặn non-executive xem rủi ro nghỉ việc, thiên vị, cảm xúc 360° & điều hành toàn công ty
    if (!isExecutive && (isTurnover || isAnomaly || isSentiment || (isOverview && !isNineBoxCoach && !isKpiGuide && !isAttendance))) {
      return {
        'reply': '🔒 Thông tin về **Dự báo rủi ro nghỉ việc**, **Kiểm tra thiên vị đánh giá**, **Phân tích cảm xúc 360°** và **Báo cáo điều hành toàn công ty** thuộc phạm vi bảo mật của **Ban Giám Đốc (BOD)**.\n\n'
            'Bạn có thể tra cứu các nội dung cá nhân sau:\n'
            '• 🎓 **Lộ trình đào tạo:** Khóa học phù hợp để nâng cao kỹ năng.\n'
            '• 📝 **Tư vấn KPI:** Hướng dẫn đánh giá và hoàn thành mục tiêu.\n'
            '• ⏱️ **Quy định chấm công:** Giờ giấc làm việc và điểm chuyên cần.\n'
            '• ⭐ **Lộ trình 9-Box:** Bí quyết đạt nhóm Ngôi Sao Nòng Cốt.',
        'modelType': 'SECURITY_RESTRICTED',
        'modelName': 'Bảo mật phân quyền',
        'suggestions': empSuggestions,
      };
    }

    if (isTurnover) {
      return {
        'reply': '🎯 **Dự báo nguy cơ nghỉ việc nhân sự:**\n\n'
            'Hệ thống ghi nhận 3 nhân sự thuộc nhóm nguy cơ rời bỏ cao (Cảnh báo Đỏ):\n\n'
            '1. **Nguyễn Thị Mai** (Nguy cơ: 85.0%)\n   • Nguyên nhân: Quá tải làm thêm giờ, 3 năm chưa thăng tiến.\n   • Đề xuất: Phỏng vấn 1-on-1, rà soát điều chỉnh lộ trình thăng tiến.\n\n'
            '2. **Đặng Văn Long** (Nguy cơ: 78.2%)\n   • Nguyên nhân: Quãng đường xa (28km).\n   • Đề xuất: Cân nhắc hỗ trợ phụ cấp đi lại hoặc làm việc linh hoạt.',
        'modelType': 'TURNOVER',
        'modelName': 'Dự báo nghỉ việc',
        'suggestions': ['Gợi ý khóa học cho nhân viên', 'Kiểm tra thiên vị chấm điểm', 'Tóm tắt điều hành'],
      };
    } else if (isTraining) {
      return {
        'reply': '🎓 **Khóa đào tạo đề xuất cho bạn:**\n\n'
            '• **Khoảng trống năng lực (ASK):** Cần củng cố thêm `1.8 điểm` (Kỹ năng chuyên môn & Kỹ năng mềm)\n\n'
            '**Top khóa học phù hợp nhất:**\n'
            '1. 📘 **Kỹ năng Lập trình Thực chiến & Tối ưu SQL** (Phù hợp: `94.5%`) - 40 giờ\n'
            '2. 📗 **Nghệ thuật Giao tiếp & Thuyết trình Thuyết phục** (Phù hợp: `89.2%`) - 24 giờ\n'
            '3. 📙 **Tư duy Sở hữu & Quản trị Mục tiêu OKR/KPI** (Phù hợp: `82.0%`) - 16 giờ',
        'modelType': 'TRAINING',
        'modelName': 'Gợi ý đào tạo',
        'suggestions': isExecutive
            ? ['Ai có nguy cơ nghỉ việc cao nhất?', 'Kiểm tra thiên vị chấm điểm', 'Đánh giá cảm xúc & sức khỏe tinh thần']
            : ['Hướng dẫn cách đạt chuẩn KPI', 'Quy định chấm công', 'Bí quyết đạt nhóm Ngôi Sao 9-Box'],
      };
    } else if (isAnomaly) {
      return {
        'reply': '🚩 **Cảnh báo bất thường & chênh lệch điểm đánh giá:**\n\n'
            '1. 🚨 **Lê Minh Chiến** (Phòng Kinh Doanh) — Lệch +44đ (KPI 52đ, quản lý chấm 4.8/5.0 sao - dấu hiệu thiên vị).\n'
            '2. 🚨 **Lương Hoàng Phúc** (Phòng Kỹ Thuật) — Lệch -48.5đ (KPI 92.5đ, quản lý chấm 2.2/5.0 sao - dấu hiệu trù dập).\n\n'
            '⚖️ **Đề xuất:** Hội đồng đánh giá nên phúc tra độc lập 2 trường hợp Cờ Đỏ này.',
        'modelType': 'ANOMALY',
        'modelName': 'Kiểm tra thiên vị',
        'suggestions': ['Ai có nguy cơ nghỉ việc cao nhất?', 'Gợi ý khóa học cho nhân viên', 'Báo cáo tổng quan'],
      };
    } else if (isSentiment) {
      return {
        'reply': '💬 **Đánh giá sức khỏe tinh thần & cảm xúc nhân sự:**\n\n'
            '📊 **Chỉ số chung toàn doanh nghiệp:** `78.5/100` (Mức TỐT)\n'
            '• Tỷ lệ phản hồi: `68.8%` Tích cực | `18.7%` Trung tính | `12.5%` Áp lực\n'
            '• Kết luận: Tập thể gắn kết tốt; cần theo dõi thêm một số phản hồi về áp lực tiến độ dự án.',
        'modelType': 'SENTIMENT',
        'modelName': 'Sức khỏe tinh thần',
        'suggestions': isExecutive
            ? ['Ai có nguy cơ nghỉ việc cao nhất?', 'Gợi ý khóa học cho nhân viên', 'Tóm tắt điều hành']
            : empSuggestions,
      };
    } else if (isNineBoxCoach) {
      if (isExecutive) {
        return {
          'reply': '⭐ **Phân bổ nhân tài theo Ma trận 9-Box toàn công ty:**\n\n'
              '• 🌟 **Ngôi Sao Nòng Cốt (Stars - 12%):** 6 nhân sự xuất sắc toàn diện.\n'
              '• 🚀 **Tiềm Năng Phát Triển (High Potentials - 30%):** 15 nhân sự tiềm năng bứt phá.\n'
              '• 💼 **Lực Lượng Nòng Cốt (Core Players - 44%):** 22 nhân sự hoàn thành tốt nhiệm vụ.\n'
              '• ⚠️ **Cần Hỗ Trợ (Underperformers - 14%):** 7 nhân sự cần kèm cặp và đào tạo thêm (PIP).',
          'modelType': 'NINE_BOX',
          'modelName': 'Quản trị 9-Box',
          'suggestions': ['Ai có nguy cơ nghỉ việc cao nhất?', 'Gợi ý khóa học cho nhân viên', 'Tóm tắt điều hành'],
        };
      }
      return {
        'reply': '⭐ **Cách đạt nhóm Ngôi Sao Nòng Cốt (9-Box):**\n\n'
            '• **Bước 1:** Duy trì điểm KPI >= 85 điểm, bàn giao đúng hạn.\n'
            '• **Bước 2:** Hoàn thành các khóa đào tạo gợi ý để nâng điểm năng lực ASK.\n'
            '• **Bước 3:** Đi làm đúng giờ qua **Máy chấm công** (chuyên cần > 95% để giữ 5.0 điểm kỷ luật).',
        'modelType': 'NINE_BOX',
        'modelName': 'Lộ trình 9-Box',
        'suggestions': empSuggestions,
      };
    } else if (isKpiGuide) {
      return {
        'reply': '📝 **Hướng dẫn đạt chuẩn KPI & công thức DSS:**\n\n'
            'Công thức tổng hợp: `S = 0.6 * KPI + 0.4 * ASK`\n\n'
            '1. 🎯 **Hiệu suất KPI (60%):** Mức độ hoàn thành mục tiêu, tiến độ dự án và điểm chuyên cần khóa cứng từ **Máy chấm công**.\n'
            '2. 🧠 **Năng lực ASK (40%):** Thái độ (A), Kỹ năng (S) và Kiến thức (K) do Quản lý thẩm định.',
        'modelType': 'KPI_GUIDE',
        'modelName': 'Tư vấn KPI',
        'suggestions': empSuggestions,
      };
    } else if (isAttendance) {
      return {
        'reply': '⏱️ **Quy định chấm công & tính điểm chuyên cần:**\n\n'
            '• **Ca sáng:** Check-in trước 08:00 (đúng giờ). Sau 08:00 tính đi muộn.\n'
            '• **Ca chiều:** Check-out sau 17:30.\n'
            '• **Cách tính điểm:** Khởi tạo `5.0 / 5.0` — đi muộn trừ `0.2đ/lần`, nghỉ có phép không trừ, nghỉ không phép trừ `1.0đ/ngày`.\n'
            '• Dữ liệu từ **Máy chấm công** đồng bộ tự động vào hồ sơ KPI và khóa cứng chống chỉnh sửa thủ công.',
        'modelType': 'ATTENDANCE_GUIDE',
        'modelName': 'Máy chấm công',
        'suggestions': empSuggestions,
      };
    } else if (isOverview) {
      return {
        'reply': '📊 **Tóm tắt tình hình nhân sự toàn công ty:**\n\n'
            '1. 👥 **Quy mô:** 50+ nhân viên đang hoạt động.\n'
            '2. 🎯 **Nguy cơ nghỉ việc:** 3 nhân sự cảnh báo đỏ cần phỏng vấn giữ chân.\n'
            '3. 🎓 **Đào tạo:** Đề xuất khóa học nâng cao chuyên môn & kỹ năng mềm.\n'
            '4. 🚩 **Đánh giá bất thường:** 2 trường hợp cờ đỏ cần phúc tra.\n'
            '5. 💬 **Sức khỏe tinh thần:** `78.5/100` điểm.\n'
            '6. ⭐ **Nhân tài 9-Box:** 6 Ngôi sao nòng cốt sẵn sàng quy hoạch.',
        'modelType': 'OVERVIEW',
        'modelName': 'Báo cáo tổng quan',
        'suggestions': ['Ai có nguy cơ nghỉ việc cao nhất?', 'Xem cờ đỏ bất thường', 'Gợi ý khóa học cho nhân viên'],
      };
    } else if (isThanks) {
      return {
        'reply': 'Không có gì! Rất vui được hỗ trợ bạn. Nếu cần tra cứu thêm về nhân sự, KPI, đào tạo hoặc chấm công, hãy nhắn cho tôi nhé.',
        'modelType': 'SMALLTALK',
        'modelName': 'Trợ lý AI HRM',
        'suggestions': isExecutive ? execSuggestions.take(3).toList() : empSuggestions.take(3).toList(),
      };
    } else if (isGoodbye) {
      return {
        'reply': 'Tạm biệt bạn! Chúc bạn một ngày làm việc hiệu quả.',
        'modelType': 'SMALLTALK',
        'modelName': 'Trợ lý AI HRM',
        'suggestions': <String>[],
      };
    } else if (isGreeting) {
      return {
        'reply': isExecutive
            ? 'Xin chào! Tôi là **Trợ lý AI HRM KPI DSS**. Tôi có thể hỗ trợ:\n\n'
                '• 🎯 Dự báo nguy cơ nghỉ việc\n'
                '• 🎓 Gợi ý khóa học & đào tạo\n'
                '• 🚩 Kiểm tra thiên vị chấm điểm\n'
                '• 💬 Đánh giá sức khỏe tinh thần\n'
                '• 📊 Báo cáo tổng quan, 9-Box, KPI & Máy chấm công'
            : 'Xin chào! Tôi là **Trợ lý AI HRM KPI DSS**. Tôi có thể hỗ trợ:\n\n'
                '• 🎓 Gợi ý khóa đào tạo kỹ năng\n'
                '• 📝 Hướng dẫn đạt chuẩn KPI & DSS\n'
                '• ⏱️ Quy định máy chấm công & chuyên cần\n'
                '• ⭐ Lộ trình đạt nhóm Ngôi Sao 9-Box',
        'modelType': isExecutive ? 'GENERAL' : 'EMPLOYEE_GENERAL',
        'modelName': isExecutive ? 'Trợ lý điều hành' : 'Trợ lý AI cá nhân',
        'suggestions': isExecutive ? execSuggestions : empSuggestions,
      };
    } else {
      final raw = query.trim();
      final shortQ = (raw.length > 60 ? '${raw.substring(0, 60)}...' : raw)
          .replaceAll('**', '')
          .replaceAll('`', '');
      return {
        'reply': 'Xin lỗi, tôi chưa nhận biết hoặc không thể trả lời câu hỏi **"$shortQ"**.\n\n'
            'Nội dung này nằm ngoài phạm vi dữ liệu hiện có của hệ thống **HRM KPI DSS**.\n\n'
            '${isExecutive ? 'Tôi chỉ hỗ trợ các chủ đề: **dự báo nghỉ việc, gợi ý đào tạo, kiểm tra thiên vị, cảm xúc nhân sự, Ma trận 9-Box, KPI/DSS, máy chấm công** và **tổng quan công ty**.' : 'Tôi chỉ hỗ trợ các chủ đề: **gợi ý đào tạo, hướng dẫn KPI/ASK, quy định máy chấm công** và **lộ trình 9-Box**.'}',
        'modelType': 'UNKNOWN',
        'modelName': 'Ngoài phạm vi hỗ trợ',
        'suggestions': isExecutive ? execSuggestions : empSuggestions,
      };
    }
  }

  /// Máy chấm công: Gửi lệnh chấm công cá nhân từ app mobile
  Future<Map<String, dynamic>> submitIotAttendance(
    String maNhanVien, {
    String? hoTen,
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/api/iot/attendance'),
        headers: _authHeaders(json: true),
        body: jsonEncode({
          'employeeCode': maNhanVien,
          'deviceId': 'APP_MOBILE',
        }),
      ).timeout(timeoutDuration);
      if (res.statusCode == 200) {
        return jsonDecode(utf8.decode(res.bodyBytes));
      }
      if (res.statusCode >= 400) {
        final err = _tryDecodeMap(res.bodyBytes);
        return {
          'success': false,
          'forbidden': _isAuthError(res.statusCode),
          'message': err['message'] ?? err['error'] ?? 'Chấm công bị từ chối (HTTP ${res.statusCode}).',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'offline': true,
        'message': 'Không thể kết nối tới máy chấm công ($baseUrl). Vui lòng kiểm tra mạng và thử lại.',
      };
    }
    return {
      'success': false,
      'message': 'Máy chấm công trả về phản hồi không hợp lệ.',
    };
  }

  /// IoT: Lấy nhật ký lịch sử chấm công thời gian thực (lọc phạm vi từ Backend)
  Future<List<Map<String, dynamic>>> getIotLogs() async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/iot/logs'), headers: _authHeaders())
          .timeout(timeoutDuration);
      if (_isAuthError(res.statusCode)) {
        return [];
      }
      if (res.statusCode == 200) {
        final List<dynamic> data = jsonDecode(utf8.decode(res.bodyBytes));
        return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } catch (_) {}
    return _getMockIotLogs();
  }

  /// IoT: Lấy điểm kỷ luật chuyên cần đồng bộ vào KPI của nhân viên (Khóa cứng Read-only)
  Future<Map<String, dynamic>> getIotKpiSync(int idNhanVien) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/iot/kpi-sync/$idNhanVien'), headers: _authHeaders())
          .timeout(timeoutDuration);
      if (_isAuthError(res.statusCode)) {
        return <String, dynamic>{};
      }
      if (res.statusCode == 200) {
        return jsonDecode(utf8.decode(res.bodyBytes));
      }
    } catch (_) {}
    return {
      'idNhanVien': idNhanVien,
      'diemChuyenCan': 4.8,
      'soNgayDiLam': 22,
      'soNgayDungGio': 21,
      'soNgayDiMuon': 1,
      'tiLeDungGio': 95.5,
      'khoaChinhSua': true,
      'nguonDuLieu': 'Trạm IoT Wokwi ESP32 (Đồng bộ)'
    };
  }

  /// Lấy danh sách tiêu chí KPI
  Future<List<TieuChiKpi>> getKpiCriteria() async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/kpi/tieu-chi'), headers: _authHeaders())
          .timeout(timeoutDuration);
      if (_isAuthError(res.statusCode)) {
        return [];
      }
      if (res.statusCode == 200) {
        final List<dynamic> data = jsonDecode(utf8.decode(res.bodyBytes));
        return data.map((item) => TieuChiKpi.fromJson(item)).toList();
      }
      return _getMockKpis();
    } catch (e) {
      return _getMockKpis();
    }
  }

  /// Gửi phiếu tự đánh giá thật lên Backend (không báo thành công ảo khi lỗi/mất mạng)
  Future<bool> submitSelfEvaluation({
    required int idNhanVien,
    required Map<String, double> scores,
    required String feedback,
    NhanVien? user,
  }) async {
    final trimmedFeedback = feedback.trim();
    try {
      final phieuRes = await http
          .get(
            Uri.parse('$baseUrl/api/kpi/phieu-danh-gia/nhan-vien/$idNhanVien'),
            headers: _authHeaders(),
          )
          .timeout(timeoutDuration);
      if (phieuRes.statusCode != 200) {
        final err = _tryDecodeMap(phieuRes.bodyBytes);
        throw Exception(
          err['message']?.toString() ??
              'Không thể tải phiếu đánh giá (HTTP ${phieuRes.statusCode}).',
        );
      }

      final List<dynamic> phieus = jsonDecode(utf8.decode(phieuRes.bodyBytes));
      if (phieus.isEmpty) {
        throw Exception('Bạn chưa có phiếu đánh giá nào được phát hành trong kỳ.');
      }

      final Map<String, dynamic> targetPhieu = phieus
          .map((e) => Map<String, dynamic>.from(e as Map))
          .lastWhere(
            (p) {
              final st = (p['trangThai'] ?? '').toString().toUpperCase();
              return st == 'DRAFT' || st == 'SELF_SUBMITTED';
            },
            orElse: () => Map<String, dynamic>.from(phieus.last as Map),
          );
      final int? idPhieu = (targetPhieu['idPhieuDanhGia'] as num?)?.toInt();
      if (idPhieu == null) {
        throw Exception('Dữ liệu mã phiếu đánh giá không hợp lệ.');
      }

      final orderedValues = <double>[
        scores['kpiProgress'] ?? 4.0,
        scores['kpiQuality'] ?? 4.0,
        scores['kpiInitiative'] ?? 4.0,
        scores['askKnowledge'] ?? 4.0,
        scores['askSkill'] ?? 4.0,
        scores['askAttitude'] ?? 4.0,
      ];
      List<Map<String, dynamic>> payloadScores = [
        for (var i = 0; i < orderedValues.length; i++)
          {
            'idChiTiet': i + 1,
            'diemTuCham': orderedValues[i],
            if (i == 0 && trimmedFeedback.isNotEmpty)
              'nhanXetTuCham': trimmedFeedback,
          },
      ];
      final ctRes = await http
          .get(
            Uri.parse('$baseUrl/api/kpi/phieu-danh-gia/$idPhieu'),
            headers: _authHeaders(),
          )
          .timeout(timeoutDuration);
      if (ctRes.statusCode == 200) {
        final ctBody = _tryDecodeMap(ctRes.bodyBytes);
        final List<dynamic> cts =
            (ctBody['danhSachTieuChi'] as List?) ?? const [];
        if (cts.isNotEmpty) {
          payloadScores = [
            for (var i = 0; i < cts.length && i < orderedValues.length; i++)
              {
                'idChiTiet': cts[i]['idChiTiet'],
                'diemTuCham': orderedValues[i],
                if (i == 0 && trimmedFeedback.isNotEmpty)
                  'nhanXetTuCham': trimmedFeedback,
              },
          ];
        }
      }
      final nopRes = await http.post(
        Uri.parse('$baseUrl/api/kpi/phieu-danh-gia/$idPhieu/nhan-vien-nop'),
        headers: _authHeaders(json: true),
        body: jsonEncode({
          'danhSachDiem': payloadScores,
          'nhanXetChung': trimmedFeedback,
        }),
      ).timeout(timeoutDuration);
      if (nopRes.statusCode == 200) {
        _cachedDssResults.remove(idNhanVien);
        return true;
      }
      final err = _tryDecodeMap(nopRes.bodyBytes);
      throw Exception(
        err['message']?.toString() ??
            'Không thể nộp phiếu (HTTP ${nopRes.statusCode}).',
      );
    } on Exception {
      rethrow;
    } catch (e) {
      throw Exception('Không thể kết nối Backend ($baseUrl): $e');
    }
  }

  /// Lấy chi tiết 1 phiếu đánh giá kèm điểm tự chấm/quản lý chấm từng tiêu chí
  Future<Map<String, dynamic>?> getEvaluationDetail(int idPhieu) async {
    try {
      final res = await http
          .get(
            Uri.parse('$baseUrl/api/kpi/phieu-danh-gia/$idPhieu'),
            headers: _authHeaders(),
          )
          .timeout(timeoutDuration);
      if (res.statusCode == 200) {
        return _tryDecodeMap(res.bodyBytes);
      }
    } catch (_) {}
    return null;
  }

  /// Lấy danh sách phiếu đánh giá thật của cấp dưới từ Backend (không trộn dữ liệu mock)
  Future<List<Map<String, dynamic>>> getManagerEvaluations(int idNguoiDanhGia) async {
    try {
      final res = await http
          .get(
            Uri.parse('$baseUrl/api/kpi/phieu-danh-gia/quan-ly/$idNguoiDanhGia'),
            headers: _authHeaders(),
          )
          .timeout(timeoutDuration);
      if (res.statusCode == 200) {
        final List<dynamic> data = jsonDecode(utf8.decode(res.bodyBytes));
        return data
            .map((item) => Map<String, dynamic>.from(item as Map))
            .where((map) {
              final idNv = (map['idNhanVien'] as num?)?.toInt();
              return idNv == null || idNv != idNguoiDanhGia;
            })
            .toList();
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  /// Quản lý duyệt và chấm lại điểm đánh giá thật lên Backend, kích hoạt DSS
  Future<Map<String, dynamic>> submitManagerReview({
    required int idPhieu,
    required List<Map<String, dynamic>> scores,
    required String feedback,
  }) async {
    final trimmedFeedback = feedback.trim();
    try {
      List<Map<String, dynamic>> payloadScores = [
        for (var i = 0; i < scores.length; i++)
          {
            ...scores[i],
            if (i == 0 && trimmedFeedback.isNotEmpty)
              'nhanXetQuanLy': trimmedFeedback,
          },
      ];
      final ctRes = await http
          .get(
            Uri.parse('$baseUrl/api/kpi/phieu-danh-gia/$idPhieu'),
            headers: _authHeaders(),
          )
          .timeout(timeoutDuration);
      if (ctRes.statusCode == 200) {
        final ctBody = _tryDecodeMap(ctRes.bodyBytes);
        final List<dynamic> cts =
            (ctBody['danhSachTieuChi'] as List?) ?? const [];
        if (cts.isNotEmpty) {
          payloadScores = [
            for (var i = 0; i < cts.length && i < scores.length; i++)
              {
                ...scores[i],
                'idChiTiet': cts[i]['idChiTiet'],
                if (i == 0 && trimmedFeedback.isNotEmpty)
                  'nhanXetQuanLy': trimmedFeedback,
              },
          ];
        }
      }
      final res = await http.post(
        Uri.parse('$baseUrl/api/kpi/phieu-danh-gia/$idPhieu/quan-ly-duyet'),
        headers: _authHeaders(json: true),
        body: jsonEncode({
          'danhSachDiem': payloadScores,
          'nhanXetQuanLy': trimmedFeedback,
        }),
      ).timeout(timeoutDuration);
      if (res.statusCode == 200) {
        _cachedDssResults.clear();
        return Map<String, dynamic>.from(
          jsonDecode(utf8.decode(res.bodyBytes)) as Map,
        );
      }
      final err = _tryDecodeMap(res.bodyBytes);
      throw Exception(
        err['message']?.toString() ??
            'Không thể duyệt phiếu này (HTTP ${res.statusCode}).',
      );
    } on Exception {
      rethrow;
    } catch (e) {
      throw Exception('Không thể kết nối Backend ($baseUrl): $e');
    }
  }

  // ================= DỮ LIỆU DỰ PHÒNG OFFLINE ĐỒNG BỘ 50 NHÂN SỰ =================

  List<NhanVien> _getMock50Employees() {
    final List<NhanVien> list = [
      NhanVien(idNhanVien: 1, tenDangNhap: 'nv01', hoTen: 'Hoàng Văn Thắng', email: 'nv01@company.com', idPhongBan: 1, tuoi: 31, namTaiCongTy: 6, khoangCachDiLam: 6),
      NhanVien(idNhanVien: 2, tenDangNhap: 'nv02', hoTen: 'Phạm Minh Tuấn', email: 'nv02@company.com', idPhongBan: 1, tuoi: 24, namTaiCongTy: 2, khoangCachDiLam: 12),
      NhanVien(idNhanVien: 3, tenDangNhap: 'nv03', hoTen: 'Đỗ Thu Hà', email: 'nv03@company.com', idPhongBan: 1, tuoi: 27, namTaiCongTy: 4, khoangCachDiLam: 8),
      NhanVien(idNhanVien: 4, tenDangNhap: 'nv04', hoTen: 'Vũ Đức Nam', email: 'nv04@company.com', idPhongBan: 1, tuoi: 34, namTaiCongTy: 7, khoangCachDiLam: 15),
      NhanVien(idNhanVien: 5, tenDangNhap: 'nv05', hoTen: 'Nguyễn Quang Dũng', email: 'nv05@company.com', idPhongBan: 1, tuoi: 23, namTaiCongTy: 1, khoangCachDiLam: 5),
      NhanVien(idNhanVien: 6, tenDangNhap: 'nv06', hoTen: 'Trịnh Bích Ngọc', email: 'nv06@company.com', idPhongBan: 1, tuoi: 28, namTaiCongTy: 5, khoangCachDiLam: 18),
      NhanVien(idNhanVien: 7, tenDangNhap: 'nv07', hoTen: 'Lương Hoàng Phúc', email: 'nv07@company.com', idPhongBan: 1, tuoi: 29, namTaiCongTy: 5, khoangCachDiLam: 4),
      NhanVien(idNhanVien: 8, tenDangNhap: 'nv08', hoTen: 'Đinh Tuấn Kiệt', email: 'nv08@company.com', idPhongBan: 1, tuoi: 25, namTaiCongTy: 3, khoangCachDiLam: 9),
      NhanVien(idNhanVien: 9, tenDangNhap: 'nv09', hoTen: 'Phan Thanh Mai', email: 'nv09@company.com', idPhongBan: 1, tuoi: 26, namTaiCongTy: 3, khoangCachDiLam: 11),
      NhanVien(idNhanVien: 10, tenDangNhap: 'nv10', hoTen: 'Bùi Minh Trí', email: 'nv10@company.com', idPhongBan: 1, tuoi: 36, namTaiCongTy: 8, khoangCachDiLam: 7),
    ];

    for (int i = 11; i <= 53; i++) {
      list.add(NhanVien(
        idNhanVien: i,
        tenDangNhap: 'nv$i',
        hoTen: 'Nhân viên Nguyễn Văn ${String.fromCharCode(65 + (i % 26))}',
        email: 'nv$i@company.com',
        idPhongBan: (i % 5) + 1,
        tuoi: 24 + (i % 15),
        namTaiCongTy: (i % 8) + 1,
        khoangCachDiLam: 3 + (i % 18),
      ));
    }
    return list;
  }

  Map<String, dynamic> _getMockCompany9Box() {
    return {
      'totalAssessed': 53,
      'matrix': {
        'Star (Ngôi sao)': [
          {'idNhanVien': 1, 'hoTen': 'Hoàng Văn Thắng', 'email': 'nv01@company.com', 'diemKpi': 4.8, 'diemNangLuc': 4.5, 'diemChung': 4.68, 'deXuat': 'Quy hoạch cán bộ nguồn cấp tốc, đề xuất thăng chức và tăng 15-20% lương.'}
        ],
        'High Potential (Tiềm năng cao)': [
          {'idNhanVien': 2, 'hoTen': 'Phạm Minh Tuấn', 'email': 'nv02@company.com', 'diemKpi': 3.6, 'diemNangLuc': 4.2, 'diemChung': 3.84, 'deXuat': 'Giao thêm thử thách và dự án quan trọng để khai phóng toàn diện năng lực.'}
        ],
        'Core Player (Trụ cột công ty)': [
          {'idNhanVien': 3, 'hoTen': 'Đỗ Thu Hà', 'email': 'nv03@company.com', 'diemKpi': 3.8, 'diemNangLuc': 3.6, 'diemChung': 3.72, 'deXuat': 'Giữ vững vị trí nòng cốt, áp dụng chính sách khen thưởng quý.'}
        ],
        'High Performer (Chuyên gia hiệu suất)': [
          {'idNhanVien': 4, 'hoTen': 'Vũ Đức Nam', 'email': 'nv04@company.com', 'diemKpi': 4.5, 'diemNangLuc': 3.2, 'diemChung': 3.98, 'deXuat': 'Khen thưởng thành tích xuất sắc, bồi dưỡng thêm kỹ năng quản trị.'}
        ],
        'Solid Professional (Chuyên môn vững chắc)': [
          {'idNhanVien': 5, 'hoTen': 'Nguyễn Quang Dũng', 'email': 'nv05@company.com', 'diemKpi': 4.0, 'diemNangLuc': 2.8, 'diemChung': 3.52, 'deXuat': 'Duy trì vị trí chuyên môn hiện tại, kèm cặp nâng cao kỹ năng mềm.'}
        ],
        'Effective (Nhân viên trung bình)': [
          {'idNhanVien': 6, 'hoTen': 'Trịnh Bích Ngọc', 'email': 'nv06@company.com', 'diemKpi': 3.2, 'diemNangLuc': 2.9, 'diemChung': 3.08, 'deXuat': 'Bổ sung các khóa đào tạo nâng cao năng lực, theo dõi sát tiến độ.'}
        ],
        'Enigma (Chưa phát huy)': [
          {'idNhanVien': 7, 'hoTen': 'Lương Hoàng Phúc', 'email': 'nv07@company.com', 'diemKpi': 2.7, 'diemNangLuc': 4.0, 'diemChung': 3.22, 'deXuat': 'Phỏng vấn tìm hiểu trở ngại, xem xét luân chuyển công việc.'}
        ],
        'Dilemma (Cần cải thiện)': [
          {'idNhanVien': 8, 'hoTen': 'Đinh Tuấn Kiệt', 'email': 'nv08@company.com', 'diemKpi': 2.8, 'diemNangLuc': 3.1, 'diemChung': 2.92, 'deXuat': 'Thiết lập kế hoạch cải thiện hiệu suất công việc (PIP) thời hạn 3 tháng.'}
        ],
        'Risk (Nguy cơ đào thải)': [
          {'idNhanVien': 9, 'hoTen': 'Phan Thanh Mai', 'email': 'nv09@company.com', 'diemKpi': 2.2, 'diemNangLuc': 2.1, 'diemChung': 2.16, 'deXuat': 'Cảnh báo nghiêm túc về hiệu suất; xem xét tinh giản hoặc bố trí lại.'}
        ],
      }
    };
  }

  List<Map<String, dynamic>> _getMockAllAiRisks() {
    return [
      {'idNhanVien': 8, 'hoTen': 'Đinh Tuấn Kiệt', 'tyLeRuiRo': 78.5, 'mucDoCanhBao': 'HIGH', 'nguyenNhanChinh': 'Khoảng cách xa (18km), tăng ca nhiều, 3 năm chưa thăng chức'},
      {'idNhanVien': 9, 'hoTen': 'Phan Thanh Mai', 'tyLeRuiRo': 64.0, 'mucDoCanhBao': 'HIGH', 'nguyenNhanChinh': 'Hiệu suất giảm sút, mức độ hài lòng môi trường thấp'},
      {'idNhanVien': 2, 'hoTen': 'Phạm Minh Tuấn', 'tyLeRuiRo': 45.0, 'mucDoCanhBao': 'MEDIUM', 'nguyenNhanChinh': 'Khoảng cách đi làm xa (12km), chưa thăng chức'},
      {'idNhanVien': 1, 'hoTen': 'Hoàng Văn Thắng', 'tyLeRuiRo': 12.5, 'mucDoCanhBao': 'LOW', 'nguyenNhanChinh': 'Chỉ số ổn định, thâm niên và gắn bó cao'},
    ];
  }

  List<Map<String, dynamic>> _getMockIotLogs() {
    return [
      {'thoiGian': '07:55:12', 'maNhanVien': '1001', 'hoTen': 'Hoàng Văn Thắng', 'phongBan': 'CNTT', 'trangThai': 'ON_TIME', 'ghiChu': 'Đúng giờ (LED Xanh)'},
      {'thoiGian': '08:02:40', 'maNhanVien': '1002', 'hoTen': 'Phạm Minh Tuấn', 'phongBan': 'CNTT', 'trangThai': 'LATE', 'ghiChu': 'Đi muộn 2 phút (LED Vàng)'},
      {'thoiGian': '07:48:30', 'maNhanVien': '1003', 'hoTen': 'Đỗ Thu Hà', 'phongBan': 'CNTT', 'trangThai': 'ON_TIME', 'ghiChu': 'Đúng giờ (LED Xanh)'},
      {'thoiGian': '07:59:15', 'maNhanVien': '1004', 'hoTen': 'Vũ Đức Nam', 'phongBan': 'CNTT', 'trangThai': 'ON_TIME', 'ghiChu': 'Đúng giờ (LED Xanh)'},
    ];
  }

  DssResult _getMockDssResult(int idNhanVien) {
    if (idNhanVien == 1) {
      return DssResult(
        idNhanVien: 1,
        hoTen: 'Hoàng Văn Thắng',
        idPhieuDanhGia: 1,
        tongDiemKpi: 4.8,
        tongDiemNangLuc: 4.5,
        diemDanhGiaChung: 4.68,
        viTri9Box: 'Star (Ngôi sao)',
        deXuat: 'Quy hoạch cán bộ nguồn cấp tốc, đề xuất thăng chức và tăng 15-20% lương cơ bản.',
        ngayTinhToan: DateTime.now().toIso8601String(),
      );
    } else {
      return DssResult(
        idNhanVien: idNhanVien,
        hoTen: 'Nhân Viên Mẫu #$idNhanVien',
        idPhieuDanhGia: idNhanVien,
        tongDiemKpi: 3.8,
        tongDiemNangLuc: 3.6,
        diemDanhGiaChung: 3.72,
        viTri9Box: 'Core Player (Trụ cột công ty)',
        deXuat: 'Giữ vững vị trí nòng cốt, áp dụng chính sách khen thưởng quý đều đặn.',
        ngayTinhToan: DateTime.now().toIso8601String(),
      );
    }
  }

  AiRisk _getMockAiRisk(int idNhanVien) {
    if (idNhanVien == 1) {
      return AiRisk(
        idNhanVien: 1,
        tyLeRuiRo: 12.5,
        mucDoCanhBao: 'LOW',
        nguyenNhanChinh: 'Các chỉ số ổn định, thâm niên và khoảng cách làm việc phù hợp, độ hài lòng cao.',
        ngayDuBao: DateTime.now().toIso8601String(),
      );
    } else {
      return AiRisk(
        idNhanVien: idNhanVien,
        tyLeRuiRo: 45.0,
        mucDoCanhBao: 'MEDIUM',
        nguyenNhanChinh: 'Khoảng cách đi làm xa, số giờ làm thêm có xu hướng tăng.',
        ngayDuBao: DateTime.now().toIso8601String(),
      );
    }
  }

  List<TieuChiKpi> _getMockKpis() {
    return [
      TieuChiKpi(
        idTieuChi: 1,
        idNhomTieuChi: 1,
        tenTieuChi: 'Tiến độ hoàn thành Sprint / Task đúng Deadline',
        donViTinh: '%',
        chiTieuMucTieu: 95.0,
        moTa: 'Tỷ lệ đầu việc bàn giao chuẩn tiến độ không bị trễ hạn',
      ),
      TieuChiKpi(
        idTieuChi: 2,
        idNhomTieuChi: 1,
        tenTieuChi: 'Chất lượng bàn giao & Tỷ lệ lỗi (Defect Rate)',
        donViTinh: '%',
        chiTieuMucTieu: 98.0,
        moTa: 'Sản phẩm qua QA nghiệm thu đạt chuẩn không phát sinh lỗi nghiêm trọng',
      ),
      TieuChiKpi(
        idTieuChi: 3,
        idNhomTieuChi: 2,
        tenTieuChi: 'Đóng góp sáng kiến cải tiến quy trình công việc',
        donViTinh: 'Sáng kiến',
        chiTieuMucTieu: 2.0,
        moTa: 'Đề xuất giải pháp tối ưu hóa hiệu suất nhóm hoặc doanh nghiệp',
      ),
    ];
  }

  // =========================================================================
  // CHỨC NĂNG NHẬP HỒ SƠ NHÂN VIÊN TỪ PDF (CHỈ DÀNH CHO ADMIN — XÁC THỰC BEARER TOKEN)
  // =========================================================================
  Future<Uint8List?> downloadSampleEmployeePdf() async {
    try {
      final res = await http
          .get(
            Uri.parse('$baseUrl/api/nhan-vien/import-pdf/sample'),
            headers: _authHeaders(),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        return res.bodyBytes;
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>> previewImportEmployeePdf({
    required Uint8List bytes,
    required String fileName,
    String role = '',
  }) async {
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl/api/nhan-vien/import-pdf/preview'),
      );
      request.headers.addAll(_authHeaders());
      request.files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: fileName),
      );
      final streamed = await request.send().timeout(const Duration(seconds: 15));
      final bodyBytes = await streamed.stream.toBytes();
      final decoded = _tryDecodeMap(bodyBytes);
      if (decoded.isNotEmpty) {
        if (streamed.statusCode != 200) {
          decoded['success'] = false;
        }
        return decoded;
      }
      return {'success': false, 'message': 'Phản hồi không hợp lệ từ server'};
    } catch (e) {
      return {
        'success': false,
        'message': 'Không kết nối được Backend ($baseUrl): $e',
      };
    }
  }

  Future<Map<String, dynamic>> confirmImportEmployeePdf({
    required List<Map<String, dynamic>> employees,
    String role = '',
  }) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/nhan-vien/import-pdf/confirm'),
            headers: _authHeaders(json: true),
            body: jsonEncode(employees),
          )
          .timeout(const Duration(seconds: 15));
      final decoded = _tryDecodeMap(res.bodyBytes);
      if (decoded.isNotEmpty) {
        if (res.statusCode != 200) {
          decoded['success'] = false;
        }
        return decoded;
      }
      return {'success': false, 'message': 'Phản hồi không hợp lệ'};
    } catch (e) {
      return {'success': false, 'message': 'Lỗi lưu dữ liệu: $e'};
    }
  }

  Future<Map<String, dynamic>> getLocalImportPdfFiles({
    String role = '',
  }) async {
    try {
      final res = await http
          .get(
            Uri.parse('$baseUrl/api/nhan-vien/import-pdf/local-files'),
            headers: _authHeaders(),
          )
          .timeout(const Duration(seconds: 8));
      final map = _tryDecodeMap(res.bodyBytes);
      if (map.isNotEmpty) {
        if (res.statusCode != 200) {
          map['success'] = false;
          map['message'] ??= 'Server trả về HTTP ${res.statusCode}';
        }
        return map;
      }
      return {
        'success': false,
        'files': [],
        'message': 'Phản hồi không hợp lệ (HTTP ${res.statusCode})',
      };
    } catch (e) {
      return {
        'success': false,
        'files': [],
        'message': 'Không kết nối được backend ($baseUrl): $e',
      };
    }
  }

  Future<Map<String, dynamic>> previewLocalImportEmployeePdf({
    required String fileName,
    String role = '',
  }) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/nhan-vien/import-pdf/preview-local'),
            headers: _authHeaders(json: true),
            body: jsonEncode({'fileName': fileName}),
          )
          .timeout(const Duration(seconds: 12));
      final decoded = _tryDecodeMap(res.bodyBytes);
      if (decoded.isNotEmpty) {
        if (res.statusCode != 200) {
          decoded['success'] = false;
        }
        return decoded;
      }
      return {'success': false, 'message': 'Phản hồi không hợp lệ từ server'};
    } catch (e) {
      return {
        'success': false,
        'message': 'Không đọc được file từ E:\\file_nhap: $e',
      };
    }
  }

  Future<Map<String, dynamic>> createSampleInLocalImportFolder({
    String role = '',
  }) async {
    try {
      final res = await http
          .post(
            Uri.parse(
                '$baseUrl/api/nhan-vien/import-pdf/create-sample-in-folder'),
            headers: _authHeaders(json: true),
            body: jsonEncode({}),
          )
          .timeout(const Duration(seconds: 10));
      final decoded = _tryDecodeMap(res.bodyBytes);
      if (decoded.isNotEmpty) {
        if (res.statusCode != 200) {
          decoded['success'] = false;
        }
        return decoded;
      }
      return {'success': false, 'message': 'Không tạo được file mẫu'};
    } catch (e) {
      return {'success': false, 'message': e.toString()};
    }
  }

  Future<Map<String, dynamic>> saveExportedPdfToDisk({
    required Uint8List bytes,
    required String fileName,
  }) async {
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl/api/pdf/export-raw'),
      );
      request.headers.addAll(_authHeaders());
      request.fields['fileName'] = fileName;
      request.files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: fileName),
      );
      final streamed =
          await request.send().timeout(const Duration(seconds: 12));
      final bodyBytes = await streamed.stream.toBytes();
      final decoded = _tryDecodeMap(bodyBytes);
      if (decoded.isNotEmpty) {
        return decoded;
      }
      return {'success': false};
    } catch (e) {
      return {'success': false, 'message': e.toString()};
    }
  }

  // =========================================================================
  // QUẢN LÝ HỒ SƠ NHÂN SỰ, TỰ SỬA LIÊN HỆ & ĐỔI MẬT KHẨU
  // =========================================================================
  Future<Map<String, dynamic>> getOrgCatalog() async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/nhan-vien/danh-muc'), headers: _authHeaders())
          .timeout(timeoutDuration);
      if (res.statusCode == 200) {
        return _tryDecodeMap(res.bodyBytes);
      }
    } catch (_) {}
    return {'phongBans': <dynamic>[], 'chucVus': <dynamic>[], 'vaiTros': <dynamic>[], 'quanLys': <dynamic>[]};
  }

  Future<Map<String, dynamic>> createEmployeeHr(Map<String, dynamic> payload) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/nhan-vien'),
            headers: _authHeaders(json: true),
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));
      final data = _tryDecodeMap(res.bodyBytes);
      data['success'] = (res.statusCode == 200 || res.statusCode == 201) && data['success'] != false;
      data['message'] ??= data['success'] == true ? 'Đã thêm hồ sơ nhân sự.' : 'Lỗi HTTP ${res.statusCode}';
      return data;
    } catch (e) {
      return {'success': false, 'message': 'Không kết nối được Backend: $e'};
    }
  }

  Future<Map<String, dynamic>> updateEmployeeHr(int id, Map<String, dynamic> payload) async {
    try {
      final res = await http
          .put(
            Uri.parse('$baseUrl/api/nhan-vien/$id'),
            headers: _authHeaders(json: true),
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));
      final data = _tryDecodeMap(res.bodyBytes);
      data['success'] = res.statusCode == 200 && data['success'] != false;
      data['message'] ??= data['success'] == true ? 'Đã cập nhật hồ sơ.' : 'Lỗi HTTP ${res.statusCode}';
      return data;
    } catch (e) {
      return {'success': false, 'message': 'Không kết nối được Backend: $e'};
    }
  }

  Future<Map<String, dynamic>> updateEmployeeStatus(int id, bool active) async {
    try {
      final res = await http
          .put(
            Uri.parse('$baseUrl/api/nhan-vien/$id/trang-thai'),
            headers: _authHeaders(json: true),
            body: jsonEncode({'trangThaiHoatDong': active}),
          )
          .timeout(const Duration(seconds: 10));
      final data = _tryDecodeMap(res.bodyBytes);
      data['success'] = res.statusCode == 200 && data['success'] != false;
      data['message'] ??= data['success'] == true ? 'Đã cập nhật trạng thái.' : 'Lỗi HTTP ${res.statusCode}';
      return data;
    } catch (e) {
      return {'success': false, 'message': 'Không kết nối được Backend: $e'};
    }
  }

  Future<Map<String, dynamic>> updateMyContact(Map<String, dynamic> payload) async {
    try {
      final res = await http
          .put(
            Uri.parse('$baseUrl/api/nhan-vien/me'),
            headers: _authHeaders(json: true),
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));
      final data = _tryDecodeMap(res.bodyBytes);
      data['success'] = res.statusCode == 200 && data['success'] != false;
      data['message'] ??= data['success'] == true ? 'Đã cập nhật thông tin liên hệ.' : 'Lỗi HTTP ${res.statusCode}';
      return data;
    } catch (e) {
      return {'success': false, 'message': 'Không kết nối được Backend: $e'};
    }
  }

  Future<Map<String, dynamic>> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/auth/change-password'),
            headers: _authHeaders(json: true),
            body: jsonEncode({
              'currentPassword': currentPassword,
              'newPassword': newPassword,
            }),
          )
          .timeout(const Duration(seconds: 10));
      final data = _tryDecodeMap(res.bodyBytes);
      data['success'] = res.statusCode == 200 && data['success'] != false;
      data['message'] ??= data['success'] == true ? 'Đổi mật khẩu thành công!' : 'Lỗi HTTP ${res.statusCode}';
      return data;
    } catch (e) {
      return {'success': false, 'message': 'Không kết nối được Backend: $e'};
    }
  }

  // =========================================================================
  // QUẢN LÝ TÀI KHOẢN ĐĂNG NHẬP (CHỈ ADMIN)
  // =========================================================================
  Future<List<Map<String, dynamic>>> getAccounts() async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/tai-khoan'), headers: _authHeaders())
          .timeout(timeoutDuration);
      if (res.statusCode == 200) {
        final List<dynamic> data = jsonDecode(utf8.decode(res.bodyBytes));
        return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } catch (_) {}
    return [];
  }

  Future<Map<String, dynamic>> assignAccount(Map<String, dynamic> payload) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/tai-khoan'),
            headers: _authHeaders(json: true),
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));
      final data = _tryDecodeMap(res.bodyBytes);
      data['success'] = (res.statusCode == 200 || res.statusCode == 201) && data['success'] != false;
      data['message'] ??= data['success'] == true ? 'Đã cấp tài khoản.' : 'Lỗi HTTP ${res.statusCode}';
      return data;
    } catch (e) {
      return {'success': false, 'message': 'Không kết nối được Backend: $e'};
    }
  }

  Future<Map<String, dynamic>> updateAccountRole(int idNhanVien, String role) async {
    try {
      final res = await http
          .put(
            Uri.parse('$baseUrl/api/tai-khoan/$idNhanVien/vai-tro'),
            headers: _authHeaders(json: true),
            body: jsonEncode({'role': role}),
          )
          .timeout(const Duration(seconds: 10));
      final data = _tryDecodeMap(res.bodyBytes);
      data['success'] = res.statusCode == 200 && data['success'] != false;
      data['message'] ??= data['success'] == true ? 'Đã đổi vai trò.' : 'Lỗi HTTP ${res.statusCode}';
      return data;
    } catch (e) {
      return {'success': false, 'message': 'Không kết nối được Backend: $e'};
    }
  }

  Future<Map<String, dynamic>> updateAccountStatus(int idNhanVien, bool active) async {
    try {
      final res = await http
          .put(
            Uri.parse('$baseUrl/api/tai-khoan/$idNhanVien/trang-thai'),
            headers: _authHeaders(json: true),
            body: jsonEncode({'trangThaiHoatDong': active}),
          )
          .timeout(const Duration(seconds: 10));
      final data = _tryDecodeMap(res.bodyBytes);
      data['success'] = res.statusCode == 200 && data['success'] != false;
      data['message'] ??= data['success'] == true ? 'Đã cập nhật trạng thái.' : 'Lỗi HTTP ${res.statusCode}';
      return data;
    } catch (e) {
      return {'success': false, 'message': 'Không kết nối được Backend: $e'};
    }
  }

  Future<Map<String, dynamic>> resetAccountPassword(int idNhanVien, {String? newPassword}) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/tai-khoan/$idNhanVien/reset-mat-khau'),
            headers: _authHeaders(json: true),
            body: jsonEncode({'newPassword': ?newPassword}),
          )
          .timeout(const Duration(seconds: 10));
      final data = _tryDecodeMap(res.bodyBytes);
      data['success'] = res.statusCode == 200 && data['success'] != false;
      data['message'] ??= data['success'] == true ? 'Đã đặt lại mật khẩu.' : 'Lỗi HTTP ${res.statusCode}';
      return data;
    } catch (e) {
      return {'success': false, 'message': 'Không kết nối được Backend: $e'};
    }
  }
}
