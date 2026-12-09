import 'package:material_ui/material_ui.dart';

import '../models/nhan_vien.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';

class AiHubScreen extends StatefulWidget {
  final NhanVien currentUser;
  const AiHubScreen({super.key, required this.currentUser});

  @override
  State<AiHubScreen> createState() => _AiHubScreenState();
}

class _AiHubScreenState extends State<AiHubScreen>
    with SingleTickerProviderStateMixin {
  final ApiService _api = ApiService();
  late TabController _tabController;
  bool _isLoading = true;

  // AI 1 Data
  List<Map<String, dynamic>> _aiRisks = [];
  bool _isSyncingTurnover = false;

  // AI 2 Data
  List<NhanVien> _employees = [];
  int? _selectedTrainingEmpId;
  bool _isLoadingTraining = false;
  Map<String, dynamic>? _trainingData;

  // AI 3 Data
  List<Map<String, dynamic>> _anomalies = [];

  // AI 4 Data
  Map<String, dynamic>? _moraleData;
  final TextEditingController _feedbackController = TextEditingController(
    text: 'Quản lý luôn lắng nghe và hỗ trợ nhiệt tình, nhưng các đợt phát hành gần đây khối lượng công việc tăng cao gây áp lực.',
  );
  Map<String, dynamic>? _sentimentTestResult;
  bool _isAnalyzingSentiment = false;

  bool get _isGiamDoc {
    final uname = widget.currentUser.tenDangNhap.toLowerCase();
    return widget.currentUser.idVaiTro != 1 &&
        uname != 'admin' &&
        (widget.currentUser.idVaiTro == 2 || uname == 'giamdoc' || uname == 'bgd');
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    if (_isGiamDoc) {
      _loadAllAiData();
    } else {
      _isLoading = false;
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _feedbackController.dispose();
    super.dispose();
  }

  Future<void> _loadAllAiData() async {
    setState(() => _isLoading = true);
    try {
      final results = await Future.wait<dynamic>([
        _api.getAllAiRisks(),
        _api.getAllEmployees(),
        _api.getAnomalies(),
        _api.getSentimentMoraleReport(),
      ]);

      final fetchedEmps = (results[1] as List<NhanVien>?) ?? <NhanVien>[];
      final selectableEmps = fetchedEmps
          .where((e) => e.idNhanVien != 999 && e.idNhanVien != 888)
          .toList();
      final int targetEmpId =
          (_selectedTrainingEmpId != null &&
                  selectableEmps.any((e) => e.idNhanVien == _selectedTrainingEmpId))
              ? _selectedTrainingEmpId!
              : (selectableEmps.isNotEmpty
                  ? selectableEmps.first.idNhanVien
                  : widget.currentUser.idNhanVien);
      final trainingRes = await _api.getTrainingRecommendations(targetEmpId);

      if (mounted) {
        setState(() {
          _aiRisks =
              (results[0] as List?)
                  ?.map((e) => Map<String, dynamic>.from(e as Map))
                  .toList() ??
              [];
          _employees = selectableEmps;
          _selectedTrainingEmpId = targetEmpId;
          _trainingData = Map<String, dynamic>.from(trainingRes);
          _anomalies =
              (results[2] as List?)
                  ?.map((e) => Map<String, dynamic>.from(e as Map))
                  .toList() ??
              [];
          _moraleData = results[3] is Map
              ? Map<String, dynamic>.from(results[3] as Map)
              : null;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _onSelectTrainingEmployee(int empId) async {
    if (_selectedTrainingEmpId == empId && _trainingData != null) return;
    setState(() {
      _selectedTrainingEmpId = empId;
      _isLoadingTraining = true;
    });
    final res = await _api.getTrainingRecommendations(empId);
    if (mounted) {
      setState(() {
        _trainingData = Map<String, dynamic>.from(res);
        _isLoadingTraining = false;
      });
    }
  }

  Future<void> _testSentiment() async {
    final text = _feedbackController.text.trim();
    if (text.isEmpty) return;

    setState(() => _isAnalyzingSentiment = true);
    final res = await _api.analyzeSentiment(text, widget.currentUser.hoTen);
    if (mounted) {
      setState(() {
        _isAnalyzingSentiment = false;
        _sentimentTestResult = res;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_isGiamDoc) {
      return Scaffold(
        appBar: AppBar(title: const Text('Phân tích AI')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline_rounded, size: 56, color: AppTheme.danger),
                SizedBox(height: 12),
                Text(
                  'Chỉ dành cho Ban Giám Đốc',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 6),
                Text(
                  'Bộ 4 mô hình AI toàn công ty (bao gồm phát hiện thiên vị và báo cáo cảm xúc 360°) chỉ cấp quyền cho vai trò GIAM_DOC.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Phân tích AI'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Làm mới',
            onPressed: _loadAllAiData,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          labelColor: AppTheme.primary,
          unselectedLabelColor: AppTheme.textMuted,
          indicatorColor: AppTheme.primary,
          indicatorWeight: 3,
          tabs: const [
            Tab(text: '1. Nghỉ Việc (RF)'),
            Tab(text: '2. Đào Tạo (KNN)'),
            Tab(text: '3. Thiên Vị (IF)'),
            Tab(text: '4. Cảm Xúc (NLP)'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                _buildTurnoverTab(),
                _buildTrainingTab(),
                _buildAnomalyTab(),
                _buildSentimentTab(),
              ],
            ),
    );
  }

  // ================= TAB 1: AI DỰ ĐOÁN NGHỈ VIỆC =================
  Future<void> _syncAllTurnover() async {
    if (_isSyncingTurnover || !_isGiamDoc) return;
    setState(() => _isSyncingTurnover = true);
    final res = await _api.syncAllAiTurnover();
    if (!mounted) return;
    setState(() => _isSyncingTurnover = false);
    final ok = res['success'] == true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text((res['message'] ?? (ok ? 'Đã đồng bộ dự báo AI.' : 'Quét AI thất bại.')).toString()),
        backgroundColor: ok ? AppTheme.success : AppTheme.danger,
        duration: const Duration(seconds: 3),
      ),
    );
    if (ok) {
      _loadAllAiData();
    }
  }

  Widget _buildTurnoverTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: const Color(0xFFEFF6FF),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const Icon(
                  Icons.smart_toy_rounded,
                  color: AppTheme.primary,
                  size: 36,
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Thuật toán Random Forest Classifier',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Dự báo nguy cơ nghỉ việc từ KPI, khoảng cách và lương.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Nhân sự nguy cơ nghỉ việc:',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            ),
            ElevatedButton.icon(
              onPressed: _isSyncingTurnover ? null : _syncAllTurnover,
              icon: _isSyncingTurnover
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.bolt_rounded, size: 16),
              label: Text(_isSyncingTurnover ? 'Đang quét...' : 'Quét AI'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ..._aiRisks.map((item) {
          final level = (item['mucDoCanhBao'] ?? 'LOW').toString().toUpperCase();
          final color = level == 'HIGH'
              ? AppTheme.danger
              : (level == 'MEDIUM' ? AppTheme.warning : AppTheme.success);

          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(
              side: BorderSide(color: color.withValues(alpha: 0.3)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          item['hoTen']?.toString() ??
                              'Nhân viên #${item['idNhanVien']}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '${item['tyLeRuiRo']}% ${item['mucDoCanhBao']}',
                          style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Nguyên nhân AI nhận diện: ${item['nguyenNhanChinh'] ?? ""}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  // ================= TAB 2: AI GỢI Ý ĐÀO TẠO (KNN — CHỈ XEM THAM KHẢO DUYỆT ĐÀO TẠO) =================
  Widget _buildTrainingTab() {
    final recs = (_trainingData?['recommendations'] as List<dynamic>?) ??
        (_trainingData?['danhSachKhoaHoc'] as List<dynamic>?) ??
        [];
    final gap =
        _trainingData?['competencyGap'] ?? 'Chưa có nhận định khoảng trống năng lực.';
    final selectedEmp = _employees.where((e) => e.idNhanVien == _selectedTrainingEmpId).firstOrNull;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_employees.isNotEmpty) ...[
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: AppTheme.border),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Chọn nhân viên cần tham khảo lộ trình đào tạo:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int>(
                    initialValue: _selectedTrainingEmpId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      isDense: true,
                      prefixIcon: const Icon(Icons.person_search_rounded, size: 20),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    items: _employees.map((emp) {
                      final dept = emp.tenPhongBan ?? emp.phongBanLabel;
                      return DropdownMenuItem<int>(
                        value: emp.idNhanVien,
                        child: Text(
                          '#${emp.idNhanVien} - ${emp.hoTen} ($dept)',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                      );
                    }).toList(),
                    onChanged: _isLoadingTraining
                        ? null
                        : (val) {
                            if (val != null) _onSelectTrainingEmployee(val);
                          },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (_isLoadingTraining)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          Card(
            color: const Color(0xFFF0FDF4),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.school_rounded,
                        color: AppTheme.success,
                        size: 28,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Khuyến Nghị Khóa Học K-Nearest Neighbors (KNN)',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (selectedEmp != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Nhân sự: ${selectedEmp.hoTen} (#${selectedEmp.idNhanVien}) • ${selectedEmp.tenPhongBan ?? selectedEmp.phongBanLabel}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.success,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    'Khoảng trống năng lực (Competency Gap): $gap',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Chế độ chỉ xem tham khảo giúp Ban Giám đốc rà soát khoảng trống năng lực và định hướng duyệt kế hoạch đào tạo.',
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Khóa đào tạo đề xuất (Tham khảo):',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
          ),
          const SizedBox(height: 8),
          if (recs.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Chưa có khóa đào tạo đề xuất cho nhân sự này.',
                  style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                ),
              ),
            )
          else
            ...recs.map((r) {
              final title = (r['khoaHoc'] ?? r['tenKhoaHoc'] ?? 'Khóa học').toString();
              final rate = r['tiLePhuHop'] ?? 90.0;
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.success.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              'Khớp $rate%',
                              style: const TextStyle(
                                color: AppTheme.success,
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Thời lượng: ${r['thoiLuong'] ?? "24 giờ"} • Hình thức: ${r['hinhThuc'] ?? "Online"}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Row(
                        children: [
                          Icon(Icons.visibility_outlined, size: 14, color: AppTheme.textMuted),
                          SizedBox(width: 5),
                          Text(
                            'Đề xuất tham khảo duyệt đào tạo (chỉ đọc)',
                            style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ],
    );
  }

  // ================= TAB 3: AI CẢNH BÁO THIÊN VỊ (ISOLATION FOREST) =================
  Widget _buildAnomalyTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: const Color(0xFFFEF2F2),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: const [
                Icon(Icons.flag_rounded, color: AppTheme.danger, size: 32),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Phát Hiện Dị Biệt (Isolation Forest)',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Tự động cắm Cờ Đỏ (Red Flag) khi điểm quản lý chấm chênh lệch bất thường so với dữ liệu thực tế (ưu ái hoặc trù dập).',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Cảnh báo bất thường:',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
        const SizedBox(height: 8),
        ..._anomalies.map((anom) {
          final type = (anom['loaiBatThuong'] ?? 'KHONG').toString().toUpperCase();
          final level = (anom['mucDoCanhBao'] ?? anom['mucDo'] ?? '').toString().toUpperCase();
          final isOver = type == 'OVER_RATED';
          final isUnder = type == 'UNDER_RATED';
          final isNormal = !isOver && !isUnder;
          final cardColor = isNormal
              ? AppTheme.success
              : (level == 'YELLOW_FLAG' ? AppTheme.warning : AppTheme.danger);
          final iconPrefix = isNormal ? '✅' : (level == 'YELLOW_FLAG' ? '⚠️' : '🚩');
          final typeLabel = isOver
              ? 'Ưu ái (Over-rated)'
              : (isUnder ? 'Trù dập (Under-rated)' : 'Bình thường');
          return Card(
            margin: const EdgeInsets.only(bottom: 12),
            shape: RoundedRectangleBorder(
              side: BorderSide(color: cardColor, width: 1.2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '$iconPrefix ${anom['hoTen']} (${anom['phongBan'] ?? "Phòng ban"})',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: cardColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        typeLabel,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: isNormal ? AppTheme.success : Colors.orange,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceVariant,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        Text(
                          'Quản lý chấm: ${anom['diemQuanLy']} / 5.0',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Text('vs'),
                        Text(
                          'Thực tế: ${anom['hieuSuatThucTe']} / 5.0',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    anom['canhBao']?.toString() ?? 'Chưa rõ',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _sentimentStatBox(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ================= TAB 4: AI CẢM XÚC 360 & MORALE (NLP) =================
  Widget _buildSentimentTab() {
    final moraleScore = _moraleData?['companyMoraleScore'] ?? 0;
    final posRate = _moraleData?['positiveRate'] ?? _moraleData?['tyLeTichCuc'] ?? 0;
    final neuRate = _moraleData?['neutralRate'] ?? _moraleData?['tyLeTrungTinh'] ?? 0;
    final negRate = _moraleData?['negativeRate'] ?? _moraleData?['tyLeTieuCuc'] ?? 0;
    final totalFeedbacks = _moraleData?['totalFeedbacks'] ?? _moraleData?['tongSoYKien'] ?? 0;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Morale Overview
        Card(
          color: const Color(0xFFFAF5FF),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: Colors.purple.withValues(alpha: 0.2),
                  child: Text(
                    '$moraleScore',
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      color: Colors.purple,
                      fontSize: 18,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Chỉ Số Năng Lượng Doanh Nghiệp (Morale)',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      Text(
                        'Tổng: $totalFeedbacks phản hồi ẩn danh • Cảnh báo Burnout: ${_moraleData?['burnoutAlerts'] ?? 0}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // 3 thẻ tỷ lệ Tích cực / Trung tính / Tiêu cực (đồng bộ Web)
        Row(
          children: [
            _sentimentStatBox('Tích cực', '$posRate%', AppTheme.success),
            const SizedBox(width: 8),
            _sentimentStatBox('Trung tính', '$neuRate%', const Color(0xFF64748B)),
            const SizedBox(width: 8),
            _sentimentStatBox('Tiêu cực', '$negRate%', AppTheme.danger),
          ],
        ),

        const SizedBox(height: 16),

        // Live Sentiment Analyzer Tester
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Kiểm thử nhanh cảm xúc phản hồi',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _feedbackController,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: 'Nhập nhận xét cần phân tích',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  onPressed: _isAnalyzingSentiment ? null : _testSentiment,
                  icon: const Icon(Icons.analytics_rounded),
                  label: _isAnalyzingSentiment
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Text('Phân tích'),
                ),
                if (_sentimentTestResult != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceVariant,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Sắc thái: ${_sentimentTestResult!['sacThai']}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            Text(
                              'Điểm: ${_sentimentTestResult!['diemCamXuc']}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: AppTheme.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Đánh giá AI: ${_sentimentTestResult!['danhGia']}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Builder(
          builder: (_) {
            final rawDetails = _moraleData?['chiTietPhanHoi'];
            final details = rawDetails is List
                ? rawDetails
                    .whereType<Map>()
                    .map((e) => Map<String, dynamic>.from(e))
                    .toList()
                : <Map<String, dynamic>>[];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Chi tiết phản hồi ẩn danh (${details.length}):',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
                const SizedBox(height: 8),
                if (details.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(14),
                      child: Text(
                        'Chưa có phản hồi ẩn danh nào trong báo cáo.',
                        style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                      ),
                    ),
                  )
                else
                  ...details.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final f = entry.value;
                    final alias = (f['maAnDanh'] ?? 'Ẩn danh #${(idx + 1).toString().padLeft(2, '0')}').toString();
                    final dept = (f['phongBan'] ?? 'Nội bộ').toString();
                    final content = (f['noiDung'] ?? '').toString();
                    final sentiment = (f['sacThai'] ?? 'NEUTRAL').toString().toUpperCase();
                    final score = f['diemCamXuc'] ?? 0;
                    final rawKw = f['tuKhoa'];
                    final keywords = rawKw is List
                        ? rawKw.map((e) => e.toString()).join(', ')
                        : (rawKw ?? '').toString();
                    final sColor = sentiment == 'POSITIVE'
                        ? AppTheme.success
                        : (sentiment == 'NEGATIVE' ? AppTheme.danger : AppTheme.primaryLight);
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: sColor.withValues(alpha: 0.25)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    '🔒 $alias • $dept',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: sColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    '$sentiment ($score)',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: sColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (content.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                content,
                                style: const TextStyle(fontSize: 12, color: AppTheme.textPrimary, height: 1.35),
                              ),
                            ],
                            if (keywords.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                'Từ khóa: $keywords',
                                style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            );
          },
        ),
      ],
    );
  }
}
