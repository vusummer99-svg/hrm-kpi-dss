import 'package:material_ui/material_ui.dart';

import '../models/nhan_vien.dart';
import '../services/api_service.dart';
import '../services/pdf_report_service.dart';
import '../theme/app_theme.dart';
import 'employee_directory_screen.dart';
import 'iot_attendance_screen.dart';
import 'ai_hub_screen.dart';
import 'ai_chat_screen.dart';
import 'account_management_screen.dart';

class ExecutiveScreen extends StatefulWidget {
  final NhanVien? currentUser;
  const ExecutiveScreen({super.key, this.currentUser});

  @override
  State<ExecutiveScreen> createState() => _ExecutiveScreenState();
}

class _ExecutiveScreenState extends State<ExecutiveScreen> {
  final ApiService _api = ApiService();
  bool _isLoading = true;
  bool _isApprovingAll = false;
  Map<String, dynamic>? _matrixData;
  List<Map<String, dynamic>> _aiRisks = [];
  List<NhanVien> _adminEmployees = [];
  List<Map<String, dynamic>> _iotDevices = [];
  double _weightKpi = 0.60;
  double _weightAsk = 0.40;

  NhanVien get _effectiveUser =>
      widget.currentUser ??
      NhanVien(
        idNhanVien: 999,
        tenDangNhap: 'admin',
        hoTen: 'Quản Trị Viên Hệ Thống',
        email: 'admin@company.com',
      );

  bool get _isAdmin =>
      _effectiveUser.idVaiTro == 1 ||
      _effectiveUser.tenDangNhap.toLowerCase() == 'admin';

  @override
  void initState() {
    super.initState();
    _loadExecutiveData();
  }

  Future<void> _loadExecutiveData() async {
    setState(() => _isLoading = true);
    try {
      if (_isAdmin) {
        final results = await Future.wait([
          _api.getAllEmployees(),
          _api.getIotDevices(),
        ]);
        if (mounted) {
          setState(() {
            _adminEmployees = results[0] as List<NhanVien>;
            _iotDevices = results[1] as List<Map<String, dynamic>>;
            _isLoading = false;
          });
        }
        return;
      }

      final results = await Future.wait([
        _api.getCompany9BoxMatrix(),
        _api.getAllAiRisks(),
        _api.getDssConfig(),
      ]);
      if (mounted) {
        final matrixMap = results[0] is Map
            ? Map<String, dynamic>.from(results[0] as Map)
            : null;
        final cfgMap = results[2] is Map
            ? Map<String, dynamic>.from(results[2] as Map)
            : <String, dynamic>{};
        setState(() {
          _matrixData = matrixMap;
          _aiRisks =
              (results[1] as List?)
                  ?.map((e) => Map<String, dynamic>.from(e as Map))
                  .toList() ??
              [];
          _weightKpi = (cfgMap['trongSoKpi'] as num?)?.toDouble() ??
              (matrixMap?['trongSoKpi'] as num?)?.toDouble() ??
              0.60;
          _weightAsk = (cfgMap['trongSoAsk'] as num?)?.toDouble() ??
              (matrixMap?['trongSoAsk'] as num?)?.toDouble() ??
              0.40;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _confirmAndApproveAllDss() async {
    if (_isAdmin || _isApprovingAll) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.verified_rounded, color: AppTheme.primary),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Phê duyệt toàn bộ quyết sách',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        content: Text(
          'Xác nhận chốt cuối toàn bộ phiếu đánh giá đã nộp/đã duyệt sang trạng thái BOD_APPROVED trong SQL Server với tỷ trọng '
          '${(_weightKpi * 100).round()}% KPI + ${(_weightAsk * 100).round()}% ASK? (Bỏ qua phiếu nháp DRAFT và phiếu cá nhân.)',
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.success),
            child: const Text('Xác nhận duyệt'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isApprovingAll = true);
    final res = await _api.approveAllDss();
    if (!mounted) return;
    setState(() => _isApprovingAll = false);

    final ok = res['success'] == true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res['message']?.toString() ??
              (ok ? 'Đã phê duyệt quyết sách DSS xuống SQL Server.' : 'Phê duyệt thất bại.'),
        ),
        backgroundColor: ok ? AppTheme.success : AppTheme.danger,
        duration: const Duration(seconds: 4),
      ),
    );
    if (ok) {
      await _loadExecutiveData();
    }
  }

  Color _getBoxColor(String boxName) {
    final b = boxName.toLowerCase();
    if (b.contains('star') || b.contains('ngôi sao')) return AppTheme.success;
    if (b.contains('high potential') || b.contains('tiềm năng')) {
      return AppTheme.primaryLight;
    }
    if (b.contains('core') || b.contains('high performer') || b.contains('trụ cột')) {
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

  void _showBoxDetail(String boxName, List<dynamic> employees) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.65,
          maxChildSize: 0.9,
          minChildSize: 0.4,
          expand: false,
          builder: (_, scrollController) {
            return Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppTheme.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          boxName,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: _getBoxColor(boxName),
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: _getBoxColor(boxName).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '${employees.length} nhân sự',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                            color: _getBoxColor(boxName),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Divider(),
                  const SizedBox(height: 8),

                  Expanded(
                    child: employees.isEmpty
                        ? const Center(
                            child: Text(
                              'Chưa có nhân sự.',
                              style: TextStyle(color: AppTheme.textMuted),
                            ),
                          )
                        : ListView.separated(
                            controller: scrollController,
                            itemCount: employees.length,
                            separatorBuilder: (context, index) =>
                                const SizedBox(height: 10),
                            itemBuilder: (_, i) {
                              final item = employees[i];
                              final emp = (item is Map)
                                  ? Map<String, dynamic>.from(item)
                                  : <String, dynamic>{};
                              return Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              emp['hoTen']?.toString() ??
                                                  'Nhân viên',
                                              style: const TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            'Tổng: ${emp['diemChung'] ?? ''}',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              color: AppTheme.primary,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'KPI: ${emp['diemKpi']} • ASK: ${emp['diemNangLuc']}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: AppTheme.textSecondary,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Container(
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color: AppTheme.surfaceVariant,
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Text(
                                          '💡 Quyết sách: ${emp['deXuat'] ?? ''}',
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Row(
                                        children: [
                                          Icon(
                                            (emp['trangThai'] ?? '').toString().toUpperCase() == 'BOD_APPROVED'
                                                ? Icons.verified_rounded
                                                : Icons.schedule_rounded,
                                            size: 15,
                                            color: (emp['trangThai'] ?? '').toString().toUpperCase() == 'BOD_APPROVED'
                                                ? AppTheme.success
                                                : AppTheme.textSecondary,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            (emp['trangThai'] ?? '').toString().toUpperCase() == 'BOD_APPROVED'
                                                ? 'Đã chốt quyết sách BOD'
                                                : 'Trạng thái: ${emp['trangThai'] ?? 'COMPLETED'}',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: (emp['trangThai'] ?? '').toString().toUpperCase() == 'BOD_APPROVED'
                                                  ? AppTheme.success
                                                  : AppTheme.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_isAdmin) {
      return _buildAdminDashboard();
    }

    final rawMatrix = _matrixData?['matrix'];
    final matrix = (rawMatrix is Map)
        ? Map<String, dynamic>.from(rawMatrix)
        : <String, dynamic>{};
    final totalAssessed = _matrixData?['totalAssessed'] ?? 0;

    return RefreshIndicator(
      onRefresh: _loadExecutiveData,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Executive Header Banner
            _buildExecutiveBanner(totalAssessed),
            const SizedBox(height: 16),

            // Top KPIs & Analytics Cards (2x2 Grid đồng bộ Web)
            _buildBODStatsGrid(matrix),
            const SizedBox(height: 16),

            // Quick Navigation Actions (Đồng bộ các phân hệ Web)
            _buildQuickNavActions(),
            const SizedBox(height: 16),

            // Company 9-Box Talent Matrix (Interactive)
            _buildCompany9BoxMatrix(matrix),
            const SizedBox(height: 16),

            // AI Attrition Risk Alert for BOD
            _buildAiRiskSection(),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildAdminDashboard() {
    final empCount = _adminEmployees.length;
    final onlineCount = _iotDevices
        .where((d) => (d['status'] ?? '').toString().toUpperCase() == 'ONLINE')
        .length;

    return RefreshIndicator(
      onRefresh: _loadExecutiveData,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF0F172A), Color(0xFF1E3A8A)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.shield_rounded,
                          color: Colors.lightBlueAccent,
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'QUẢN TRỊ HỆ THỐNG KIÊM NHÂN SỰ',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                              ),
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'Tài khoản, Hồ sơ & IoT',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$empCount hồ sơ • $onlineCount/${_iotDevices.length} thiết bị online',
                              style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryLight,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (ctx) => EmployeeDirectoryScreen(
                              currentUser: _effectiveUser,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.folder_open_rounded, size: 18),
                      label: const Text(
                        'Mở Nhân sự & Nhập PDF (E:\\file_nhap)',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _statCard(
                    'TỔNG HỒ SƠ NHÂN SỰ',
                    '$empCount',
                    'Đồng bộ SQL Server',
                    Icons.groups_rounded,
                    AppTheme.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _statCard(
                    'THIẾT BỊ CHẤM CÔNG',
                    '$onlineCount / ${_iotDevices.length}',
                    'Giám sát trực tuyến',
                    Icons.developer_board_rounded,
                    AppTheme.success,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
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
                      Icon(Icons.grid_view_rounded, color: AppTheme.primary, size: 17),
                      SizedBox(width: 6),
                      Text(
                        'Công cụ quản trị',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _quickActionTile(
                          title: 'Hồ sơ NS',
                          subtitle: 'Thêm/sửa & PDF',
                          icon: Icons.groups_rounded,
                          color: AppTheme.primary,
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (ctx) => EmployeeDirectoryScreen(
                                  currentUser: _effectiveUser,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _quickActionTile(
                          title: 'Tài khoản',
                          subtitle: 'Cấp TK, vai trò, MK',
                          icon: Icons.manage_accounts_rounded,
                          color: Colors.indigo,
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (ctx) => AccountManagementScreen(
                                  currentUser: _effectiveUser,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _quickActionTile(
                          title: 'Máy chấm công',
                          subtitle: 'Chấm công cá nhân',
                          icon: Icons.fingerprint_rounded,
                          color: AppTheme.secondary,
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (ctx) => IotAttendanceScreen(
                                  currentUser: _effectiveUser,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _quickActionTile(
                          title: 'Trợ lý AI',
                          subtitle: 'Phạm vi cơ bản',
                          icon: Icons.chat_bubble_rounded,
                          color: Colors.teal.shade600,
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (ctx) => AiChatScreen(
                                  currentUser: _effectiveUser,
                                  isExecutive: false,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: AppTheme.border),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.router_rounded, color: AppTheme.secondary, size: 20),
                        SizedBox(width: 8),
                        Text(
                          'Giám sát thiết bị IoT',
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_iotDevices.isEmpty)
                      const Text(
                        'Chưa ghi nhận thiết bị chấm công nào đang kết nối.',
                        style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                      )
                    else
                      ..._iotDevices.map((dev) {
                        final online = (dev['status'] ?? '').toString().toUpperCase() == 'ONLINE';
                        final color = online ? AppTheme.success : AppTheme.danger;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceVariant,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.developer_board_rounded, color: color, size: 22),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      dev['deviceName']?.toString() ?? dev['deviceId']?.toString() ?? 'Thiết bị IoT',
                                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${dev['location'] ?? 'Văn phòng'} • Mốc ca sáng: ${dev['workStartTime'] ?? '08:00'}',
                                      style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                                    ),
                                    if (dev['lastHeartbeat'] != null)
                                      Text(
                                        'Tín hiệu cuối: ${dev['lastHeartbeat']}',
                                        style: const TextStyle(fontSize: 10.5, color: AppTheme.textMuted),
                                      ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  online ? 'ONLINE' : 'OFFLINE',
                                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: color),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildExecutiveBanner(dynamic total) {
    final isAdmin =
        _effectiveUser.idVaiTro == 1 ||
        _effectiveUser.tenDangNhap.toLowerCase() == 'admin';
    final totalCount = (total is num && total > 0) ? total.toInt() : 53;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isAdmin
              ? const [Color(0xFF0F172A), Color(0xFF1E3A8A)]
              : const [Color(0xFF0F172A), Color(0xFF1E293B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  isAdmin
                      ? Icons.shield_rounded
                      : Icons.admin_panel_settings_rounded,
                  color: Colors.amber.shade400,
                  size: 28,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isAdmin ? 'QUẢN TRỊ HỆ THỐNG' : 'BAN GIÁM ĐỐC',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.9,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isAdmin
                          ? 'Quản trị nhân sự & DSS'
                          : 'Điều hành nhân tài & DSS',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$totalCount nhân sự • Quý 4/2026',
                      style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.amber.shade700,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: _isApprovingAll ? null : _confirmAndApproveAllDss,
                  icon: _isApprovingAll
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.verified_rounded, size: 17),
                  label: Text(
                    _isApprovingAll ? 'Đang duyệt...' : 'Duyệt toàn bộ',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: Colors.white.withValues(alpha: 0.06),
                    side: const BorderSide(color: Colors.white38),
                    padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () {
                    final rawMatrix = _matrixData?['matrix'];
                    final matrixMap = (rawMatrix is Map)
                        ? Map<String, dynamic>.from(rawMatrix)
                        : <String, dynamic>{};
                    PdfReportService.exportBodExecutivePdf(
                      context: context,
                      user: _effectiveUser,
                      matrix: matrixMap,
                      risks: _aiRisks,
                      totalAssessed: totalCount,
                    );
                  },
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 17),
                  label: const Text(
                    'Xuất PDF',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBODStatsGrid(Map<String, dynamic> matrix) {
    final totalCount =
        (_matrixData?['totalAssessed'] as num?)?.toInt() ?? 0;
    final starCount = (matrix['Star (Ngôi sao)'] as List?)?.length ?? 0;
    final hiPotCount = (matrix['High Potential (Tiềm năng cao)'] as List?)?.length ?? 0;
    final starPct = totalCount > 0
        ? '${(((starCount + hiPotCount) / totalCount) * 100).round()}%'
        : '0%';
    final avgScoreNum = (_matrixData?['averageScore'] as num?)?.toDouble();
    final avgScoreLabel = avgScoreNum != null && avgScoreNum > 0
        ? avgScoreNum.toStringAsFixed(2)
        : '--';
    final highRiskCount = _aiRisks
        .where((r) => (r['mucDoCanhBao'] ?? '').toString().toUpperCase() == 'HIGH')
        .length;

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _statCard(
                'ĐÃ ĐÁNH GIÁ DSS',
                '$totalCount',
                'Hồ sơ trong 9-Box',
                Icons.groups_rounded,
                AppTheme.primary,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _statCard(
                'STAR & TIỀM NĂNG',
                starPct,
                '${starCount + hiPotCount} nhân sự nòng cốt',
                Icons.star_rounded,
                AppTheme.success,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _statCard(
                'NGUY CƠ NGHỈ VIỆC',
                '$highRiskCount',
                'Cảnh báo mức cao',
                Icons.warning_amber_rounded,
                AppTheme.danger,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _statCard(
                'ĐIỂM TB DSS',
                avgScoreLabel,
                '${_weightKpi.toStringAsFixed(1)} KPI + ${_weightAsk.toStringAsFixed(1)} ASK',
                Icons.score_rounded,
                AppTheme.secondary,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildQuickNavActions() {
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
              Icon(Icons.grid_view_rounded, color: AppTheme.primary, size: 17),
              SizedBox(width: 6),
              Text(
                'Truy cập nhanh',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5,
                  color: AppTheme.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _quickActionTile(
                  title: 'Nhân sự',
                  subtitle: _isAdmin ? 'Hồ sơ & nhập PDF' : 'Chỉ xem & xuất PDF',
                  icon: Icons.groups_rounded,
                  color: AppTheme.primary,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (ctx) => EmployeeDirectoryScreen(
                          currentUser: _effectiveUser,
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _quickActionTile(
                  title: 'Máy chấm công',
                  subtitle: 'Chấm công & nhật ký',
                  icon: Icons.fingerprint_rounded,
                  color: AppTheme.secondary,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (ctx) =>
                            IotAttendanceScreen(currentUser: _effectiveUser),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _quickActionTile(
                  title: 'Phân tích AI',
                  subtitle: '4 mô hình dự báo',
                  icon: Icons.smart_toy_rounded,
                  color: Colors.purple.shade600,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (ctx) =>
                            AiHubScreen(currentUser: _effectiveUser),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _quickActionTile(
                  title: 'Trợ lý AI',
                  subtitle: 'Hỏi đáp nhanh',
                  icon: Icons.chat_bubble_rounded,
                  color: Colors.teal.shade600,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (ctx) => AiChatScreen(
                          currentUser: _effectiveUser,
                          isExecutive: true,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _quickActionTile({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: color.withValues(alpha: 0.05),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withValues(alpha: 0.22)),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 19, color: color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppTheme.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statCard(
    String label,
    String value,
    String sub,
    IconData icon,
    Color color,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
          Text(
            label,
            style: const TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              color: AppTheme.textMuted,
            ),
          ),
          Text(
            sub,
            style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildCompany9BoxMatrix(Map<String, dynamic> matrix) {
    final gridItems = [
      [
        'Enigma (Chưa phát huy)',
        'High Potential (Tiềm năng cao)',
        'Star (Ngôi sao)',
      ],
      [
        'Dilemma (Cần cải thiện)',
        'Core Player (Trụ cột công ty)',
        'High Performer (Chuyên gia hiệu suất)',
      ],
      [
        'Risk (Nguy cơ đào thải)',
        'Effective (Nhân viên trung bình)',
        'Solid Professional (Chuyên môn vững chắc)',
      ],
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.grid_4x4_rounded,
                  color: AppTheme.primary,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Ma trận 9-Box',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Chọn ô để xem chi tiết nhân sự.',
              style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
            ),
            const SizedBox(height: 14),

            Table(
              border: TableBorder.all(color: AppTheme.border, width: 1),
              children: gridItems.map((row) {
                return TableRow(
                  children: row.map((boxName) {
                    final employees = (matrix[boxName] as List<dynamic>?) ?? [];
                    final count = employees.length;
                    final color = _getBoxColor(boxName);

                    return InkWell(
                      onTap: () => _showBoxDetail(boxName, employees),
                      child: Container(
                        height: 72,
                        padding: const EdgeInsets.all(4),
                        color: count > 0
                            ? color.withValues(alpha: 0.08)
                            : Colors.white,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '$count',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              boxName.split('(')[0].trim(),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: color,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAiRiskSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.smart_toy_rounded,
                  color: AppTheme.danger,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Cảnh báo nghỉ việc (AI)',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Nhân sự có nguy cơ nghỉ việc cao:',
              style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
            ),
            const SizedBox(height: 12),

            Builder(
              builder: (_) {
                final highRisks = _aiRisks
                    .where((r) => (r['mucDoCanhBao'] ?? '').toString().toUpperCase() == 'HIGH')
                    .take(4)
                    .toList();
                if (highRisks.isEmpty) {
                  return const Text('Không có nhân sự nào ở mức nguy cơ cao (HIGH).');
                }
                return ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: highRisks.length,
                  separatorBuilder: (context, index) => const SizedBox(height: 8),
                  itemBuilder: (_, index) {
                    final item = highRisks[index];
                    const riskColor = AppTheme.danger;

                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: riskColor.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: riskColor.withValues(alpha: 0.2),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CircleAvatar(
                          radius: 16,
                          backgroundColor: riskColor.withValues(alpha: 0.15),
                          child: Text(
                            '#${item['idNhanVien']}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: riskColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      item['hoTen']?.toString() ??
                                          'Nhân viên #${item['idNhanVien']}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${item['tyLeRuiRo']}% ${item['mucDoCanhBao']}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12,
                                      color: riskColor,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                item['nguyenNhanChinh']?.toString() ??
                                    'Chưa rõ nguyên nhân',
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
                },
              );
              },
            ),
          ],
        ),
      ),
    );
  }
}
