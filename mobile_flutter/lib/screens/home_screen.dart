import 'package:material_ui/material_ui.dart';

import '../models/nhan_vien.dart';
import '../models/dss_result.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/profile_detail_sheet.dart';
import 'employee_directory_screen.dart';
import 'iot_attendance_screen.dart';
import 'department_risk_screen.dart';

class HomeScreen extends StatefulWidget {
  final NhanVien user;
  final Function(int targetTab) onNavigateTab;
  final bool isReadOnlyPreview;

  const HomeScreen({
    super.key,
    required this.user,
    required this.onNavigateTab,
    this.isReadOnlyPreview = false,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ApiService _api = ApiService();
  late NhanVien _profile;
  DssResult? _dssResult;
  Map<String, dynamic>? _iotSync;
  Map<String, dynamic>? _trainingRec;
  List<NhanVien> _deptEmployees = [];
  int? _selectedTrainingEmpId;
  bool _isLoadingTraining = false;
  List<String> _pendingSubordinateNames = [];
  bool _isLoading = true;

  bool get _isReadOnly =>
      widget.isReadOnlyPreview ||
      widget.user.idVaiTro == 1 ||
      widget.user.tenDangNhap.toLowerCase() == 'admin';

  bool get _isGiamDoc {
    final uname = widget.user.tenDangNhap.toLowerCase();
    return !_isReadOnly &&
        (widget.user.idVaiTro == 2 || uname == 'giamdoc' || uname == 'bgd');
  }

  bool get _isTruongPhong {
    final uname = widget.user.tenDangNhap.toLowerCase();
    return !_isReadOnly && (widget.user.idVaiTro == 3 || uname == 'truongphong');
  }

  String get _roleTitle {
    final uname = widget.user.tenDangNhap.toLowerCase();
    if (widget.user.idVaiTro == 1 || uname == 'admin') return 'Quản Trị Viên (Admin)';
    if (widget.user.idVaiTro == 2 || uname == 'giamdoc' || uname == 'bgd') return 'Ban Giám Đốc (BOD)';
    if (_isTruongPhong) return 'Trưởng Phòng Bộ Phận';
    return 'Nhân Viên Chính Thức';
  }

  @override
  void initState() {
    super.initState();
    _profile = widget.user;
    _loadData();
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.idNhanVien != widget.user.idNhanVien ||
        oldWidget.user.tenDangNhap != widget.user.tenDangNhap) {
      _profile = widget.user;
      _loadData();
    }
  }

  Future<void> _loadData() async {
    final id = widget.user.idNhanVien;
    final isSynthetic = id == 999 || id == 888;
    setState(() => _isLoading = true);
    try {
      if (_isReadOnly) {
        final iot = await _api.getIotKpiSync(id);
        if (mounted) {
          setState(() {
            _profile = widget.user;
            _dssResult = null;
            _trainingRec = null;
            _iotSync = iot.isNotEmpty ? iot : null;
            _isLoading = false;
          });
        }
        return;
      }

      final targetTrainId = _selectedTrainingEmpId ?? id;
      final results = await Future.wait<dynamic>([
        isSynthetic ? Future<NhanVien?>.value(null) : _api.getEmployeeById(id),
        isSynthetic ? Future<DssResult?>.value(null) : _api.getDssResult(id),
        _api.getIotKpiSync(id),
        _api.getTrainingRecommendations(targetTrainId),
        _isTruongPhong
            ? _api.getManagerEvaluations(id)
            : Future<List<Map<String, dynamic>>>.value(const []),
        _isTruongPhong
            ? _api.getAllEmployees()
            : Future<List<NhanVien>>.value(const []),
      ]);
      if (mounted) {
        final freshEmp = results[0] as NhanVien?;
        final iotMap = results[2] is Map
            ? Map<String, dynamic>.from(results[2] as Map)
            : <String, dynamic>{};
        final trainMap = results[3] is Map
            ? Map<String, dynamic>.from(results[3] as Map)
            : <String, dynamic>{};
        final rawMgrList = results[4] as List<Map<String, dynamic>>;
        final deptList = List<NhanVien>.from(results[5] as List<NhanVien>);
        if (_isTruongPhong && !deptList.any((e) => e.idNhanVien == id)) {
          deptList.insert(0, freshEmp ?? widget.user);
        }
        final pendingNames = rawMgrList
            .where((e) => (e['trangThai'] ?? '').toString().toUpperCase() == 'SELF_SUBMITTED')
            .map((e) => (e['hoTen'] ?? 'Nhân viên #${e['idNhanVien']}').toString())
            .toList();
        setState(() {
          _profile = freshEmp ?? widget.user;
          _dssResult = results[1] as DssResult?;
          _iotSync = iotMap.isNotEmpty ? iotMap : null;
          _trainingRec = trainMap['forbidden'] == true ? null : trainMap;
          _deptEmployees = deptList;
          _selectedTrainingEmpId = deptList.any((e) => e.idNhanVien == targetTrainId)
              ? targetTrainId
              : id;
          _pendingSubordinateNames = pendingNames;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Color _getBoxColor(String boxName) {
    final b = boxName.toLowerCase();
    if (b.contains('star') || b.contains('ngôi sao')) {
      return AppTheme.success;
    }
    if (b.contains('high potential') || b.contains('tiềm năng cao')) {
      return AppTheme.primaryLight;
    }
    if (b.contains('high performer') || b.contains('core') || b.contains('trụ cột')) {
      return AppTheme.secondary;
    }
    if (b.contains('solid') ||
        b.contains('chuyên môn vững') ||
        b.contains('effective') ||
        b.contains('trung bình')) {
      return AppTheme.info;
    }
    if (b.contains('cải thiện') ||
        b.contains('dilemma') ||
        b.contains('enigma') ||
        b.contains('chưa phát huy')) {
      return AppTheme.warning;
    }
    return AppTheme.danger;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: RefreshIndicator(
        onRefresh: _loadData,
        color: AppTheme.primary,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_isReadOnly) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.visibility_outlined, size: 18, color: AppTheme.primary),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Chế độ xem thử (Chỉ đọc) — Admin không thể nộp hoặc duyệt KPI.',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.primaryDark),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              // User Profile Card
              _buildProfileCard(),
              const SizedBox(height: 16),

              // Work Metrics Grid (2x2)
              _buildMetricsGrid(),
              const SizedBox(height: 16),

              // 9-Box DSS Result Card
              _buildDssCard(),
              const SizedBox(height: 16),

              // AI Training Recommendation Card (Mô hình KNN - Dành cho Nhân viên)
              _buildEmployeeTrainingCard(),
              const SizedBox(height: 16),

              // Công cụ quản lý phòng ban dành riêng cho Trưởng phòng
              if (_isTruongPhong) ...[
                _buildDepartmentShortcutsCard(),
                if (_pendingSubordinateNames.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _buildManagerReviewAlertBanner(),
                ],
                const SizedBox(height: 16),
              ],

              // Quick Actions
              if (!_isReadOnly) _buildQuickActions(),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProfileCard() {
    final idCode = '#${_profile.idNhanVien.toString().padLeft(4, '0')}';
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppTheme.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => showEmployeeProfileDetailSheet(
          context,
          _profile,
          roleTitle: _roleTitle,
          iotSync: _iotSync,
          onEditContact: (_profile.idNhanVien == 999 || _profile.idNhanVien == 888)
              ? null
              : () => showEditContactDialog(
                    context,
                    _profile,
                    roleTitle: _roleTitle,
                    onSaved: _loadData,
                  ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppTheme.primary, AppTheme.secondary],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.primary.withValues(alpha: 0.3),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Center(
                  child: Text(
                    _profile.initials,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _profile.hoTen,
                      style: const TextStyle(
                        fontSize: 17.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '@${_profile.tenDangNhap} • Mã NV $idCode',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _profile.email.isNotEmpty ? _profile.email : _roleTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textMuted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.primary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            _profile.idPhongBan != null ? _profile.phongBanLabel : _roleTitle,
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
                  Text(
                    'Chi tiết',
                    style: TextStyle(fontSize: 10, color: AppTheme.textMuted, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMetricsGrid() {
    final isSynthetic = _profile.idNhanVien == 999 || _profile.idNhanVien == 888;
    final attScore = (_iotSync?['diemChuyenCan'] as num?)?.toDouble();
    final attRate = ((_iotSync?['tiLeDungGio'] ?? _iotSync?['tiLeChuyenCan']) as num?)?.toDouble();
    final attValue = attScore != null ? '${attScore.toStringAsFixed(1)} ⭐' : '--';
    final attHint = attRate != null
        ? 'Đúng giờ ${attRate.toStringAsFixed(0)}%'
        : 'Mốc đúng giờ 08:00';

    return Row(
      children: [
        Expanded(
          child: Column(
            children: [
              _metricTile(
                label: 'THÂM NIÊN',
                value: isSynthetic ? 'Hệ thống' : _profile.thamNienHienThi,
                hint: 'Tại công ty',
                icon: Icons.business_rounded,
                color: AppTheme.primary,
              ),
              const SizedBox(height: 12),
              _metricTile(
                label: 'CÙNG CHỨC VỤ',
                value: isSynthetic ? '--' : '${_profile.namCungChucVu} năm',
                hint: 'Vị trí hiện tại',
                icon: Icons.badge_outlined,
                color: AppTheme.warning,
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            children: [
              _metricTile(
                label: 'KINH NGHIỆM',
                value: isSynthetic ? '--' : '${_profile.tongNamKinhNghiem} năm',
                hint: 'Tổng số năm',
                icon: Icons.work_history_rounded,
                color: AppTheme.secondary,
              ),
              const SizedBox(height: 12),
              _metricTile(
                label: 'CHUYÊN CẦN',
                value: attValue,
                hint: attHint,
                icon: Icons.fingerprint_rounded,
                color: AppTheme.success,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _metricTile({
    required String label,
    required String value,
    required String hint,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 20, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textMuted,
                    letterSpacing: 0.5,
                  ),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textPrimary,
                  ),
                ),
                Text(
                  hint,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDssCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '🎯 Ma Trận 9-Box (DSS)',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                if (_dssResult != null)
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _getBoxColor(_dssResult!.viTri9Box)
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        _dssResult!.viTri9Box,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: _getBoxColor(_dssResult!.viTri9Box),
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),

            if (_isLoading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else if (_dssResult != null) ...[
              // Score breakdown row
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceVariant,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _scoreCol(
                      'Hiệu suất KPI',
                      _dssResult!.tongDiemKpi.toStringAsFixed(1),
                      AppTheme.textPrimary,
                    ),
                    Container(height: 28, width: 1, color: AppTheme.border),
                    _scoreCol(
                      'Năng lực ASK',
                      _dssResult!.tongDiemNangLuc.toStringAsFixed(1),
                      AppTheme.textPrimary,
                    ),
                    Container(height: 28, width: 1, color: AppTheme.border),
                    _scoreCol(
                      'Tổng Hợp (DSS)',
                      _dssResult!.diemDanhGiaChung.toStringAsFixed(2),
                      AppTheme.primary,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Policy suggestion
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFBFDBFE)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.lightbulb_rounded,
                      color: AppTheme.primary,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Khuyến nghị chính sách nhân tài:',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.primaryDark,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _dssResult!.deXuat,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.textSecondary,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ] else if (_isReadOnly) ...[
              const Text(
                'Tài khoản ADMIN đang ở chế độ xem thử giao diện và không có kết quả DSS cá nhân.',
                style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
              ),
            ] else ...[
              const Text(
                'Chưa có kết quả 9-Box kỳ này.',
                style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
              ),
              if (!_isGiamDoc && !_isReadOnly) ...[
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  onPressed: () => widget.onNavigateTab(1),
                  icon: const Icon(Icons.rate_review_rounded, size: 16),
                  label: const Text('Tự chấm điểm'),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _scoreCol(String label, String value, Color color) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Future<void> _onSelectTrainingEmployee(int? empId) async {
    if (empId == null) return;
    setState(() {
      _selectedTrainingEmpId = empId;
      _isLoadingTraining = true;
    });
    final trainMap = await _api.getTrainingRecommendations(empId);
    if (!mounted) return;
    setState(() {
      _trainingRec = trainMap['forbidden'] == true ? null : trainMap;
      _isLoadingTraining = false;
    });
  }

  Widget _buildEmployeeTrainingCard() {
    final rawRecs = _trainingRec?['recommendations'] ?? _trainingRec?['danhSachKhoaHoc'];
    final recs = rawRecs is List
        ? rawRecs
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .where((c) => (c['khoaHoc'] ?? c['tenKhoaHoc'] ?? '').toString().isNotEmpty)
            .toList()
        : <Map<String, dynamic>>[];
    final gap = (_trainingRec?['competencyGap'] ?? '').toString().trim();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '🎓 Gợi Ý Đào Tạo (AI KNN)',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (recs.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${recs.length} khóa học',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primary,
                      ),
                    ),
                  ),
              ],
            ),
            if (_isTruongPhong && _deptEmployees.isNotEmpty) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                initialValue: _deptEmployees.any((e) => e.idNhanVien == _selectedTrainingEmpId)
                    ? _selectedTrainingEmpId
                    : _deptEmployees.first.idNhanVien,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Xem gợi ý cho nhân sự phòng ban',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
                items: _deptEmployees
                    .map((e) => DropdownMenuItem<int>(
                          value: e.idNhanVien,
                          child: Text(
                            '#${e.idNhanVien} - ${e.hoTen}${e.idNhanVien == widget.user.idNhanVien ? " (Bạn)" : ""}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ))
                    .toList(),
                onChanged: _isLoadingTraining ? null : _onSelectTrainingEmployee,
              ),
            ],
            if (gap.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Khoảng trống năng lực: $gap',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (_isReadOnly)
              const Text(
                'Tài khoản ADMIN đang ở chế độ xem thử nên không tải gợi ý đào tạo cá nhân.',
                style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
              )
            else if (_isLoading || _isLoadingTraining)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(14),
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else if (recs.isNotEmpty)
              Column(
                children: recs.asMap().entries.map((entry) {
                  final i = entry.key;
                  final course = entry.value;
                  final courseTitle = (course['khoaHoc'] ?? course['tenKhoaHoc'] ?? '').toString();
                  final matchNum = (course['tiLePhuHop'] as num?)?.toDouble();
                  final duration = (course['thoiLuong'] ?? '').toString();
                  final field = (course['linhVuc'] ?? course['hinhThuc'] ?? '').toString();
                  final reason = (course['lyDoDeXuat'] ?? '').toString().trim();
                  return Container(
                    margin: EdgeInsets.only(bottom: i == recs.length - 1 ? 0 : 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppTheme.primary.withValues(alpha: 0.15),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.school_rounded,
                              color: AppTheme.primary,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                courseTitle,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                            ),
                            if (matchNum != null) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppTheme.success.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  '${matchNum.toStringAsFixed(1)}%',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.success,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (duration.isNotEmpty || field.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            [
                              if (field.isNotEmpty) field,
                              if (duration.isNotEmpty) 'Thời lượng: $duration',
                            ].join(' • '),
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ],
                        if (reason.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            reason,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.textMuted,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                }).toList(),
              )
            else
              const Text(
                'Chưa có gợi ý khóa đào tạo cho tài khoản này.',
                style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActions() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (!_isGiamDoc) ...[
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => widget.onNavigateTab(1),
                  icon: const Icon(Icons.edit_note_rounded, size: 20),
                  label: const Text('Tự Đánh Giá'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: ElevatedButton.icon(
                onPressed: () => widget.onNavigateTab(2),
                icon: const Icon(Icons.bar_chart_rounded, size: 20),
                label: const Text('Báo Cáo DSS'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.secondary,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDepartmentShortcutsCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.domain_rounded, color: AppTheme.primary, size: 18),
              SizedBox(width: 6),
              Text(
                'Quản lý phòng ban',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Dữ liệu lọc theo phạm vi phòng ban của bạn (đồng bộ Web).',
            style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _deptShortcutBtn(
                  icon: Icons.groups_rounded,
                  label: 'Nhân sự',
                  color: AppTheme.primary,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => EmployeeDirectoryScreen(currentUser: widget.user),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _deptShortcutBtn(
                  icon: Icons.fingerprint_rounded,
                  label: 'Chấm công',
                  color: AppTheme.secondary,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => IotAttendanceScreen(currentUser: widget.user),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _deptShortcutBtn(
                  icon: Icons.warning_amber_rounded,
                  label: 'Cảnh báo AI',
                  color: AppTheme.warning,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => DepartmentRiskScreen(currentUser: widget.user),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _deptShortcutBtn({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Column(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(height: 5),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildManagerReviewAlertBanner() {
    final count = _pendingSubordinateNames.length;
    final preview = _pendingSubordinateNames.length <= 2
        ? '${_pendingSubordinateNames.join(' và ')} đã nộp phiếu. Chờ thẩm định.'
        : '${_pendingSubordinateNames.take(2).join(', ')} và ${count - 2} nhân sự khác đã nộp phiếu. Chờ thẩm định.';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F172A), Color(0xFF1E3A8A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1E3A8A).withValues(alpha: 0.25),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.warning.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.pending_actions_rounded, color: AppTheme.warning, size: 14),
                    SizedBox(width: 4),
                    Text(
                      'TRƯỞNG PHÒNG • CẦN DUYỆT',
                      style: TextStyle(
                        color: AppTheme.warning,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.warning,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$count phiếu chờ chấm',
                  style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'Phiếu cấp dưới chờ duyệt',
            style: TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            preview,
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => widget.onNavigateTab(1),
              icon: const Icon(Icons.rate_review_rounded, size: 16),
              label: const Text('Thẩm định ngay'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryLight,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 10),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
