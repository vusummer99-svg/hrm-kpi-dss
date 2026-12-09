import 'package:material_ui/material_ui.dart';

import '../models/nhan_vien.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/profile_detail_sheet.dart';

class SettingsScreen extends StatefulWidget {
  final NhanVien? user;
  final bool isExecutive;
  final bool showAppBar;
  final VoidCallback? onLogout;

  const SettingsScreen({
    super.key,
    this.user,
    this.isExecutive = false,
    this.showAppBar = true,
    this.onLogout,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final ApiService _api = ApiService();
  late final TextEditingController _urlController;

  // Trạng thái kiểm tra kết nối Backend
  bool _isTesting = false;
  String? _testResult;
  bool _testSuccess = false;

  // Cấu hình tham số DSS động lưu vào dbo.quy_tac_dss (CHỈ GIAM_DOC)
  int _dssRatioOption = 0; // 0: 60/40 (Chuẩn), 1: 70/30 (KPI cao), 2: 50/50 (Cân bằng)
  bool _isLoadingDssConfig = false;
  bool _isSavingDssConfig = false;
  String _dssFormulaText = 'S = 0.60 * KPI + 0.40 * ASK';

  // Hồ sơ đồng bộ mới nhất từ Backend (chỉ đọc)
  NhanVien? _latestProfile;
  Map<String, dynamic>? _iotSync;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(text: _api.baseUrl);
    if (widget.user != null) {
      _loadProfileDetail();
      _loadDssConfig();
    }
  }

  Future<void> _loadProfileDetail() async {
    final u = widget.user;
    if (u == null) return;
    final id = u.idNhanVien;
    final isSynthetic = id == 999 || id == 888;
    final results = await Future.wait<dynamic>([
      isSynthetic ? Future<NhanVien?>.value(null) : _api.getEmployeeById(id),
      _api.getIotKpiSync(id),
    ]);
    if (!mounted) return;
    final fresh = results[0] as NhanVien?;
    final iot = results[1] is Map ? Map<String, dynamic>.from(results[1] as Map) : <String, dynamic>{};
    setState(() {
      if (fresh != null) _latestProfile = fresh;
      _iotSync = iot.isNotEmpty ? iot : null;
    });
  }

  Future<void> _loadDssConfig() async {
    setState(() => _isLoadingDssConfig = true);
    final cfg = await _api.getDssConfig();
    if (!mounted) return;
    setState(() {
      _isLoadingDssConfig = false;
      final opt = cfg['ratioOption'];
      if (opt is int && opt >= 0 && opt <= 2) {
        _dssRatioOption = opt;
      }
      final formula = cfg['congThuc']?.toString();
      if (formula != null && formula.isNotEmpty) {
        _dssFormulaText = formula;
      }
    });
  }

  Future<void> _updateDssRatio(int option, double wKpi, double wAsk) async {
    if (_isSavingDssConfig || !_isGiamDoc) return;
    final prevOption = _dssRatioOption;
    setState(() {
      _dssRatioOption = option;
      _isSavingDssConfig = true;
    });
    final res = await _api.updateDssConfig(
      trongSoKpi: wKpi,
      trongSoAsk: wAsk,
      recalculateExisting: true,
    );
    if (!mounted) return;
    final ok = res['success'] == true;
    setState(() {
      _isSavingDssConfig = false;
      if (!ok) {
        _dssRatioOption = prevOption;
      } else if (res['congThuc'] != null) {
        _dssFormulaText = res['congThuc'].toString();
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res['message']?.toString() ??
              (ok ? 'Đã lưu tỷ trọng DSS xuống SQL Server.' : 'Lưu tỷ trọng DSS thất bại.'),
        ),
        backgroundColor: ok ? AppTheme.success : AppTheme.danger,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  bool get _isAdmin {
    final uname = widget.user?.tenDangNhap.toLowerCase();
    return widget.user?.idVaiTro == 1 || uname == 'admin';
  }

  bool get _isGiamDoc {
    if (_isAdmin || widget.user == null) return false;
    final uname = widget.user!.tenDangNhap.toLowerCase();
    return widget.isExecutive ||
        widget.user!.idVaiTro == 2 ||
        uname == 'bgd' ||
        uname == 'giamdoc';
  }

  bool get _isManager {
    if (_isAdmin || _isGiamDoc || widget.user == null) return false;
    final uname = widget.user!.tenDangNhap.toLowerCase();
    return widget.user!.idVaiTro == 3 || uname == 'truongphong';
  }

  String _getDeptName(int? id) {
    switch (id) {
      case 1:
        return 'Khối Công Nghệ Thông Tin';
      case 2:
        return 'Khối Kinh Doanh & Tiếp Thị';
      case 3:
        return 'Khối Nhân Sự & Hành Chính';
      case 4:
        return 'Khối Kế Toán & Tài Chính';
      case 5:
        return 'Khối Vận Hành';
      default:
        return _isAdmin
            ? 'Quản trị hệ thống'
            : (_isGiamDoc ? 'Ban Giám Đốc điều hành' : 'Khối Kỹ Thuật');
    }
  }

  String _getRoleTitle() {
    if (_isAdmin) return 'Quản Trị & Nhân Sự (Admin)';
    if (_isGiamDoc) return 'Ban Giám Đốc (BOD)';
    if (_isManager) return 'Trưởng Phòng Bộ Phận';
    return 'Nhân Viên Chính Thức';
  }

  Color _getRoleColor() {
    if (_isAdmin) return const Color(0xFF1E3A8A);
    if (_isGiamDoc) return Colors.amber.shade700;
    if (_isManager) return AppTheme.secondary;
    return AppTheme.primary;
  }

  // =========================================================================
  // XỬ LÝ KẾT NỐI BACKEND (DÀNH CHO ADMIN / BOD / TRƯỚC ĐĂNG NHẬP)
  // =========================================================================
  void _saveUrl() {
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('⚠️ Nhập địa chỉ server.'),
          backgroundColor: AppTheme.danger,
        ),
      );
      return;
    }

    _api.setBaseUrl(url);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('✅ Đã lưu server: $url'),
        backgroundColor: AppTheme.success,
      ),
    );
  }

  Future<void> _testConnection() async {
    _saveUrl();
    setState(() {
      _isTesting = true;
      _testResult = null;
    });

    final res = await _api.testConnection();

    if (mounted) {
      setState(() {
        _isTesting = false;
        _testSuccess = res['success'] as bool? ?? false;
        _testResult = res['message'] as String? ?? '';
      });
    }
  }

  // =========================================================================
  // HỘP THOẠI ĐỔI MẬT KHẨU
  // =========================================================================
  void _showChangePasswordDialog() {
    final oldPassController = TextEditingController();
    final newPassController = TextEditingController();
    final confirmPassController = TextEditingController();

    bool saving = false;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.lock_reset_rounded, color: AppTheme.primary),
            SizedBox(width: 8),
            Text('Đổi mật khẩu', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: oldPassController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Mật khẩu hiện tại',
                  prefixIcon: Icon(Icons.key_rounded, size: 20),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: newPassController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Mật khẩu mới (tối thiểu 6 ký tự)',
                  prefixIcon: Icon(Icons.lock_outline_rounded, size: 20),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: confirmPassController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Xác nhận mật khẩu mới',
                  prefixIcon: Icon(Icons.check_circle_outline_rounded, size: 20),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: saving
                ? null
                : () async {
                    final oldP = oldPassController.text.trim();
                    final newP = newPassController.text.trim();
                    final confP = confirmPassController.text.trim();
                    if (oldP.isEmpty || newP.isEmpty || confP.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Nhập đủ mật khẩu hiện tại và mật khẩu mới.'),
                          backgroundColor: AppTheme.warning,
                        ),
                      );
                      return;
                    }
                    if (newP.length < 6) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Mật khẩu mới phải có ít nhất 6 ký tự.'),
                          backgroundColor: AppTheme.warning,
                        ),
                      );
                      return;
                    }
                    if (newP != confP) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Mật khẩu xác nhận không khớp.'),
                          backgroundColor: AppTheme.danger,
                        ),
                      );
                      return;
                    }
                    setLocal(() => saving = true);
                    final res = await _api.changePassword(
                      currentPassword: oldP,
                      newPassword: newP,
                    );
                    if (!ctx.mounted) return;
                    setLocal(() => saving = false);
                    final ok = res['success'] == true;
                    if (ok) Navigator.pop(ctx);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(res['message']?.toString() ?? ''),
                          backgroundColor: ok ? AppTheme.success : AppTheme.danger,
                        ),
                      );
                    }
                  },
            child: Text(saving ? 'Đang lưu...' : 'Cập nhật'),
          ),
        ],
      ),
      ),
    );
  }

  // =========================================================================
  // HỘP THOẠI QUY CHẾ KPI & ASK
  // =========================================================================
  void _showKpiAskPolicyDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.menu_book_rounded, color: AppTheme.primary),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Quy Chế Đánh Giá KPI & ASK',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Công thức tổng hợp DSS:',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.primary),
              ),
              const SizedBox(height: 4),
              Text(
                _dssFormulaText,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const Divider(height: 16),
              const Text(
                '1. Khối KPI Định Lượng (Thang 1.0 - 5.0):',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              const SizedBox(height: 4),
              const Text(
                '• Tiến độ bàn giao Sprint / Task đúng hạn.\n'
                '• Chất lượng bàn giao & tỷ lệ phát sinh lỗi.\n'
                '• Sáng kiến cải tiến quy trình công việc.\n'
                '• Điểm chuyên cần tự động từ máy chấm công (Khóa cứng read-only).',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary, height: 1.4),
              ),
              const SizedBox(height: 10),
              const Text(
                '2. Khối Năng Lực ASK (Thang 1.0 - 5.0):',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              const SizedBox(height: 4),
              const Text(
                '• K (Knowledge - Kiến thức): Am hiểu quy trình nghiệp vụ.\n'
                '• S (Skill - Kỹ năng): Tay nghề chuyên môn & giải quyết bài toán khó.\n'
                '• A (Attitude - Thái độ): Tính kỷ luật, tinh thần làm việc nhóm và chủ động.',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary, height: 1.4),
              ),
              Divider(height: 16),
              Text(
                '3. Ma trận nhân tài 9-Box:',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              SizedBox(height: 4),
              Text(
                'Sau khi Quản lý duyệt phiếu, thuật toán DSS tự động định vị nhân sự vào 9 ô ma trận (Ngôi sao, Trụ cột, Tiềm năng, Cần cải thiện) để đề xuất chế độ đãi ngộ, thăng chức hoặc kế hoạch đào tạo PIP phù hợp.',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary, height: 1.4),
              ),
            ],
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đã Hiểu'),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // HỘP THOẠI QUY CHUẨN CHẤM CÔNG IOT
  // =========================================================================
  void _showIotRegulationsDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.timer_rounded, color: AppTheme.secondary),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Quy định máy chấm công',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
          ],
        ),
        content: const SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '1. Khung giờ làm việc chuẩn:',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              SizedBox(height: 4),
              Text(
                '• Check-in ca sáng: Trước 08:00 (Đúng giờ). Sau 08:00 tính đi muộn.\n'
                '• Check-out ca chiều: Sau 17:30.\n'
                '• Dữ liệu giờ vào/ra được đối chiếu theo mốc 08:00 từ máy chủ.',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary, height: 1.4),
              ),
              Divider(height: 16),
              Text(
                '2. Cơ chế trừ điểm kỷ luật:',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              SizedBox(height: 4),
              Text(
                '• Điểm chuyên cần khởi tạo: 5.0 / 5.0 điểm.\n'
                '• Đi muộn: Trừ 0.2 điểm / lần vi phạm.\n'
                '• Nghỉ không phép: Trừ 1.0 điểm / ngày.\n'
                '• Nghỉ có phép hợp lệ: Không trừ điểm chuyên cần.',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary, height: 1.4),
              ),
              Divider(height: 16),
              Text(
                '3. Bảo mật & Chống can thiệp:',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              SizedBox(height: 4),
              Text(
                'Dữ liệu từ máy chấm công được đồng bộ tự động vào phiếu KPI. Cột điểm chuyên cần được khóa cứng chống chỉnh sửa thủ công để đảm bảo tính khách quan.',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary, height: 1.4),
              ),
            ],
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đã Rõ'),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // HỘP THOẠI LIÊN HỆ PHÒNG NHÂN SỰ
  // =========================================================================
  void _showSupportContactDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.headset_mic_rounded, color: AppTheme.primary),
            SizedBox(width: 8),
            Text('Hỗ Trợ Nhân Sự & Kỹ Thuật', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Mọi thắc mắc về quy chế KPI, biểu mẫu đánh giá hoặc lỗi ứng dụng, vui lòng liên hệ:', style: TextStyle(fontSize: 13)),
            SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.phone_rounded, size: 18, color: AppTheme.primary),
                SizedBox(width: 8),
                Text('Hotline: 1900 6868 (Nhánh 102)', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              ],
            ),
            SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.email_rounded, size: 18, color: AppTheme.primary),
                SizedBox(width: 8),
                Text('Email: hr-support@company.com', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              ],
            ),
            SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.business_rounded, size: 18, color: AppTheme.primary),
                SizedBox(width: 8),
                Text('Địa điểm: P.402 - Khối Nhân Sự & Hành Chính', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              ],
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Thẻ hồ sơ người dùng (User Profile Summary Card)
          if (widget.user != null) _buildUserProfileCard(),
          if (widget.user == null) _buildPreLoginCard(),

          const SizedBox(height: 16),

          // 2. Nhóm Bảo Mật & Tài Khoản (ẩn khi chưa đăng nhập hoặc tài khoản tổng hợp 888/999)
          if (widget.user != null && widget.user!.idNhanVien != 999 && widget.user!.idNhanVien != 888) ...[
            _buildSecuritySection(),
            const SizedBox(height: 16),
          ],

          // 3. Nhóm Quy Chế & Trợ Giúp (Dành cho tất cả nhân sự)
          _buildPolicyAndHelpSection(),

          // 5. CẤU HÌNH THAM SỐ CHIẾN LƯỢC DSS (CHỈ DÀNH CHO BAN GIÁM ĐỐC)
          if (_isGiamDoc) ...[
            const SizedBox(height: 16),
            _buildExecutiveDssConfigSection(),
          ],

          // Cấu hình địa chỉ máy chủ (chỉ hiện khi mở từ màn hình lỗi kết nối trước đăng nhập)
          if (widget.user == null) ...[
            const SizedBox(height: 16),
            _buildTechnicalBackendSection(),
          ],

          const SizedBox(height: 20),

          // 7. Thông tin ứng dụng & Nút Đăng Xuất
          _buildFooterSection(),
        ],
      ),
    );

    if (widget.showAppBar) {
      return Scaffold(
        appBar: AppBar(title: const Text('Cài đặt')),
        body: content,
      );
    }
    return content;
  }

  // =========================================================================
  // 1. THẺ HỒ SƠ NGƯỜI DÙNG (PROFILE HEADER)
  // =========================================================================
  Widget _buildUserProfileCard() {
    final u = _latestProfile ?? widget.user!;
    final roleColor = _getRoleColor();

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => showEmployeeProfileDetailSheet(
        context,
        u,
        roleTitle: _getRoleTitle(),
        iotSync: _iotSync,
        onEditContact: (u.idNhanVien == 999 || u.idNhanVien == 888)
            ? null
            : () => showEditContactDialog(
                  context,
                  u,
                  roleTitle: _getRoleTitle(),
                  onSaved: _loadProfileDetail,
                ),
      ),
      child: Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: _isGiamDoc
              ? [const Color(0xFF0F172A), Colors.amber.shade900]
              : (_isAdmin
                  ? [const Color(0xFF0F172A), const Color(0xFF1E3A8A)]
                  : [AppTheme.primary, const Color(0xFF1E40AF)]),
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: Colors.white,
                child: Text(
                  u.initials,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: roleColor,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      u.hoTen,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${u.tenDangNhap} • ${u.email}',
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            _getRoleTitle(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'Mã NV: #${u.idNhanVien.toString().padLeft(4, '0')}',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                const Icon(Icons.corporate_fare_rounded, color: Colors.white70, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _getDeptName(u.idPhongBan),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  'Thâm niên: ${u.namTaiCongTy} năm',
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
                const SizedBox(width: 6),
                const Icon(Icons.chevron_right_rounded, color: Colors.white70, size: 16),
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildPreLoginCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.3)),
      ),
      child: const Row(
        children: [
          Icon(Icons.settings_suggest_rounded, color: AppTheme.primary, size: 28),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Cấu hình máy chủ',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
                SizedBox(height: 2),
                Text(
                  'Nhập địa chỉ server trước khi đăng nhập.',
                  style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // 2. NHÓM BẢO MẬT & ĐĂNG NHẬP
  // =========================================================================
  Widget _buildSecuritySection() {
    return Card(
      elevation: 1.5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.shield_outlined, color: AppTheme.primary, size: 20),
                SizedBox(width: 8),
                Text(
                  'Bảo Mật & Tài Khoản',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (widget.user != null && widget.user!.idNhanVien != 999 && widget.user!.idNhanVien != 888) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.contact_mail_outlined, color: AppTheme.textSecondary),
                title: const Text('Cập nhật thông tin liên hệ', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                subtitle: const Text('SĐT, email, hôn nhân, khoảng cách (khóa trường tổ chức)', style: TextStyle(fontSize: 11)),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppTheme.textMuted),
                onTap: () => showEditContactDialog(
                  context,
                  _latestProfile ?? widget.user!,
                  roleTitle: _getRoleTitle(),
                  onSaved: _loadProfileDetail,
                ),
              ),
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.password_rounded, color: AppTheme.textSecondary),
                title: const Text('Đổi mật khẩu tài khoản', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                subtitle: const Text('Lưu trực tiếp SQL Server (đồng bộ Web & App)', style: TextStyle(fontSize: 11)),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppTheme.textMuted),
                onTap: _showChangePasswordDialog,
              ),
            ],
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // 3. NHÓM QUY CHẾ DOANH NGHIỆP & HỖ TRỢ
  // =========================================================================
  Widget _buildPolicyAndHelpSection() {
    return Card(
      elevation: 1.5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.help_outline_rounded, color: AppTheme.primary, size: 20),
                SizedBox(width: 8),
                Text(
                  'Quy Chế Doanh Nghiệp & Trợ Giúp',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.menu_book_rounded, color: AppTheme.textSecondary),
              title: const Text('Quy chế tính điểm KPI & Khung ASK', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              subtitle: const Text('Công thức 60/40, thang đo 1-5 sao và tiêu chí', style: TextStyle(fontSize: 11)),
              trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppTheme.textMuted),
              onTap: _showKpiAskPolicyDialog,
            ),
            const Divider(height: 1),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.punch_clock_rounded, color: AppTheme.textSecondary),
              title: const Text('Quy định máy chấm công & kỷ luật', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              subtitle: const Text('Khung giờ 08:00, mức phạt đi muộn và khóa điểm', style: TextStyle(fontSize: 11)),
              trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppTheme.textMuted),
              onTap: _showIotRegulationsDialog,
            ),
            const Divider(height: 1),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.headset_mic_rounded, color: AppTheme.textSecondary),
              title: const Text('Trung tâm hỗ trợ HR & Kỹ thuật', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              subtitle: const Text('Hotline nội bộ 1900 6868 • Email hỗ trợ', style: TextStyle(fontSize: 11)),
              trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppTheme.textMuted),
              onTap: _showSupportContactDialog,
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // 5. CẤU HÌNH THAM SỐ CHIẾN LƯỢC DSS (CHỈ BAN GIÁM ĐỐC)
  // =========================================================================
  Widget _buildExecutiveDssConfigSection() {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.amber.shade300, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.analytics_rounded, color: Colors.amber, size: 20),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tham số chiến lược DSS',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: AppTheme.textPrimary),
                      ),
                      Text(
                        'Quyền hạn: Ban Giám Đốc',
                        style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Tỷ trọng điểm DSS (lưu SQL Server):',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                if (_isLoadingDssConfig || _isSavingDssConfig)
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Đang áp dụng: $_dssFormulaText',
              style: const TextStyle(fontSize: 11, color: AppTheme.primary, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),

            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('60% KPI + 40% ASK (Chuẩn)'),
                  selected: _dssRatioOption == 0,
                  onSelected: _isSavingDssConfig
                      ? null
                      : (val) {
                          if (val) _updateDssRatio(0, 0.60, 0.40);
                        },
                ),
                ChoiceChip(
                  label: const Text('70% KPI + 30% ASK (Ưu tiên kết quả)'),
                  selected: _dssRatioOption == 1,
                  onSelected: _isSavingDssConfig
                      ? null
                      : (val) {
                          if (val) _updateDssRatio(1, 0.70, 0.30);
                        },
                ),
                ChoiceChip(
                  label: const Text('50% KPI + 50% ASK (Cân bằng)'),
                  selected: _dssRatioOption == 2,
                  onSelected: _isSavingDssConfig
                      ? null
                      : (val) {
                          if (val) _updateDssRatio(2, 0.50, 0.50);
                        },
                ),
              ],
            ),

            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 12),

            const Text(
              'Ngưỡng 2 trục KPI × ASK Ma trận 9-Box (thang 1.0 – 5.0):',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _thresholdBox('🌟 Cao', '≥ 4.0 ⭐', AppTheme.success),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _thresholdBox('💼 Trung bình', '3.0 – <4.0', AppTheme.info),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _thresholdBox('⚠️ Thấp', '< 3.0 ⭐', AppTheme.warning),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Star: KPI ≥ 4.0 & ASK ≥ 4.0 • Core: ≥ 3.0 & ≥ 3.0 • Risk: < 3.0 & < 3.0 (đồng bộ SQL Server / DssService).',
              style: TextStyle(fontSize: 10.5, color: AppTheme.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _thresholdBox(String title, String val, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Text(title, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color)),
          const SizedBox(height: 2),
          Text(val, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }

  // =========================================================================
  // CẤU HÌNH KẾT NỐI MÁY CHỦ (CHỈ HIỆN KHI LỖI KẾT NỐI TRƯỚC ĐĂNG NHẬP)
  // =========================================================================
  Widget _buildTechnicalBackendSection() {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.dns_rounded, color: AppTheme.primary, size: 20),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Cấu Hình Kết Nối Máy Chủ',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                      Text(
                        'Nhập địa chỉ máy chủ khi không thể kết nối tự động',
                        style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            TextField(
              controller: _urlController,
              decoration: const InputDecoration(
                labelText: 'Địa chỉ máy chủ',
                hintText: 'https://...',
                prefixIcon: Icon(Icons.link_rounded),
              ),
            ),
            const SizedBox(height: 14),

            // Nút Lưu & Test
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _saveUrl,
                    icon: const Icon(Icons.save_rounded, size: 16),
                    label: const Text('Lưu'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isTesting ? null : _testConnection,
                    icon: _isTesting
                        ? const SizedBox(
                            height: 14,
                            width: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.wifi_find_rounded, size: 16),
                    label: const Text('Kiểm tra'),
                  ),
                ),
              ],
            ),

            if (_testResult != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _testSuccess ? AppTheme.success.withValues(alpha: 0.1) : AppTheme.danger.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _testSuccess ? AppTheme.success : AppTheme.danger),
                ),
                child: Row(
                  children: [
                    Icon(
                      _testSuccess ? Icons.check_circle_rounded : Icons.error_rounded,
                      color: _testSuccess ? AppTheme.success : AppTheme.danger,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _testResult!,
                        style: TextStyle(
                          fontSize: 12,
                          color: _testSuccess ? AppTheme.success : AppTheme.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // 7. FOOTER & ĐĂNG XUẤT
  // =========================================================================
  Widget _buildFooterSection() {
    return Column(
      children: [
        const Text(
          'HRM KPI DSS Enterprise Edition • v2.4.0',
          style: TextStyle(fontSize: 11, color: AppTheme.textMuted, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        const Text(
          'Hệ thống Hỗ trợ ra quyết định & Quản trị nhân sự theo chuẩn RBAC',
          style: TextStyle(fontSize: 10, color: AppTheme.textMuted),
        ),
        const SizedBox(height: 16),
        if (widget.onLogout != null)
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                showDialog(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Xác Nhận Đăng Xuất'),
                    content: const Text('Bạn có chắc chắn muốn đăng xuất khỏi hệ thống không?'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
                      ElevatedButton(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await _api.logout();
                          widget.onLogout?.call();
                        },
                        style: ElevatedButton.styleFrom(backgroundColor: AppTheme.danger),
                        child: const Text('Đăng Xuất'),
                      ),
                    ],
                  ),
                );
              },
              icon: const Icon(Icons.logout_rounded, color: AppTheme.danger, size: 18),
              label: const Text('Đăng Xuất Khỏi Tài Khoản', style: TextStyle(color: AppTheme.danger, fontWeight: FontWeight.bold)),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: AppTheme.danger),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
      ],
    );
  }
}
