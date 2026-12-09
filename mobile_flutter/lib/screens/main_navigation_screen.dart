import 'package:material_ui/material_ui.dart';

import '../models/nhan_vien.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/profile_detail_sheet.dart';
import 'home_screen.dart';
import 'evaluation_screen.dart';
import 'result_screen.dart';
import 'settings_screen.dart';
import 'executive_screen.dart';
import 'employee_directory_screen.dart';
import 'iot_attendance_screen.dart';
import 'ai_hub_screen.dart';
import 'ai_chat_screen.dart';
import 'department_risk_screen.dart';
import 'account_management_screen.dart';

class MainNavigationScreen extends StatefulWidget {
  final NhanVien user;
  final VoidCallback onLogout;

  const MainNavigationScreen({
    super.key,
    required this.user,
    required this.onLogout,
  });

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _currentIndex = 0;
  late bool _isExecutiveMode;

  @override
  void initState() {
    super.initState();
    // Nếu user có idVaiTro == 1 (ADMIN) / 2 (GIAM_DOC) hoặc username là 'bgd'/'giamdoc'/'admin', mở chế độ Ban Giám Đốc
    final uname = widget.user.tenDangNhap.toLowerCase();
    _isExecutiveMode =
        widget.user.idVaiTro == 1 ||
        widget.user.idVaiTro == 2 ||
        uname == 'bgd' ||
        uname == 'giamdoc' ||
        uname == 'admin';
  }

  void _navigateToTab(int index) {
    setState(() => _currentIndex = index);
  }

  void _toggleRoleMode() {
    setState(() {
      _isExecutiveMode = !_isExecutiveMode;
      _currentIndex = 0;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _isExecutiveMode
              ? (_isAdminAccount
                  ? 'Đã chuyển sang giao diện quản trị'
                  : 'Đã chuyển sang giao diện Ban Giám đốc')
              : (_isAdminAccount
                  ? 'Đang xem thử giao diện nhân viên (chỉ đọc)'
                  : 'Đã chuyển sang giao diện nhân viên'),
        ),
        backgroundColor: _isExecutiveMode
            ? AppTheme.primaryDark
            : AppTheme.primary,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _confirmLogout() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Đăng xuất'),
        content: const Text(
          'Bạn muốn đăng xuất khỏi hệ thống?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await ApiService().logout();
              widget.onLogout();
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.danger),
            child: const Text('Đăng Xuất'),
          ),
        ],
      ),
    );
  }

  bool get _isAdminAccount {
    final uname = widget.user.tenDangNhap.toLowerCase();
    return widget.user.idVaiTro == 1 || uname == 'admin';
  }

  bool get _isGiamDocAccount {
    final uname = widget.user.tenDangNhap.toLowerCase();
    return !_isAdminAccount &&
        (widget.user.idVaiTro == 2 || uname == 'giamdoc' || uname == 'bgd');
  }

  bool get _isTruongPhongAccount {
    final uname = widget.user.tenDangNhap.toLowerCase();
    return !_isAdminAccount &&
        !_isGiamDocAccount &&
        (widget.user.idVaiTro == 3 || uname == 'truongphong');
  }

  bool get _isBodActive => _isGiamDocAccount && _isExecutiveMode;

  bool get _isAdminActive => _isAdminAccount && _isExecutiveMode;

  bool get _isAdminReadOnlyPreview => _isAdminAccount && !_isExecutiveMode;

  String get _drawerRoleTitle {
    if (_isAdminAccount) return 'Quản trị & Nhân sự';
    if (_isGiamDocAccount) return 'Ban Giám đốc';
    if (_isTruongPhongAccount) return 'Trưởng phòng';
    return 'Nhân viên';
  }

  Future<void> _openMyProfileFromDrawer() async {
    final api = ApiService();
    final id = widget.user.idNhanVien;
    final isSynthetic = id == 999 || id == 888;
    final results = await Future.wait<dynamic>([
      isSynthetic ? Future<NhanVien?>.value(null) : api.getEmployeeById(id),
      api.getIotKpiSync(id),
    ]);
    if (!mounted) return;
    final profile = (results[0] as NhanVien?) ?? widget.user;
    final iot = results[1] is Map
        ? Map<String, dynamic>.from(results[1] as Map)
        : <String, dynamic>{};
    showEmployeeProfileDetailSheet(
      context,
      profile,
      roleTitle: _drawerRoleTitle,
      iotSync: iot.isNotEmpty ? iot : null,
      onEditContact: isSynthetic
          ? null
          : () => showEditContactDialog(
                context,
                profile,
                roleTitle: _drawerRoleTitle,
                onSaved: () {},
              ),
    );
  }

  bool get _canSwitchRole => _isAdminAccount || _isGiamDocAccount;

  String get _appBarTitle {
    if (_isAdminActive) {
      switch (_currentIndex) {
        case 0:
          return 'Quản trị';
        case 1:
          return 'Hồ sơ NS';
        case 2:
          return 'Tài khoản';
        case 3:
          return 'Cài đặt';
        default:
          return 'Quản trị';
      }
    } else if (_isBodActive) {
      switch (_currentIndex) {
        case 0:
          return 'Tổng quan';
        case 1:
          return 'Duyệt KPI';
        case 2:
          return 'Kết quả';
        case 3:
          return 'Cài đặt';
        default:
          return 'Tổng quan';
      }
    } else {
      switch (_currentIndex) {
        case 0:
          return _isAdminReadOnlyPreview ? 'Xem thử (Chỉ đọc)' : 'HRM KPI DSS';
        case 1:
          return 'Đánh giá';
        case 2:
          return 'Kết quả';
        case 3:
          return 'Cài đặt';
        default:
          return 'HRM KPI DSS';
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final adminScreens = [
      ExecutiveScreen(currentUser: widget.user),
      EmployeeDirectoryScreen(currentUser: widget.user),
      AccountManagementScreen(currentUser: widget.user),
      SettingsScreen(
        user: widget.user,
        isExecutive: false,
        showAppBar: false,
        onLogout: widget.onLogout,
      ),
    ];

    final bodScreens = [
      ExecutiveScreen(currentUser: widget.user),
      EvaluationScreen(user: widget.user, onNavigateTab: _navigateToTab),
      ResultScreen(user: widget.user),
      SettingsScreen(
        user: widget.user,
        isExecutive: true,
        showAppBar: false,
        onLogout: widget.onLogout,
      ),
    ];

    final employeeScreens = [
      HomeScreen(
        user: widget.user,
        onNavigateTab: _navigateToTab,
        isReadOnlyPreview: _isAdminReadOnlyPreview,
      ),
      EvaluationScreen(
        user: widget.user,
        onNavigateTab: _navigateToTab,
        isReadOnlyPreview: _isAdminReadOnlyPreview,
      ),
      ResultScreen(
        user: widget.user,
        isReadOnlyPreview: _isAdminReadOnlyPreview,
      ),
      SettingsScreen(
        user: widget.user,
        isExecutive: false,
        showAppBar: false,
        onLogout: widget.onLogout,
      ),
    ];

    final currentScreens = _isAdminActive
        ? adminScreens
        : (_isBodActive ? bodScreens : employeeScreens);
    final safeIndex = _currentIndex.clamp(0, currentScreens.length - 1);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.3),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.15),
                    blurRadius: 4,
                  ),
                ],
              ),
              child: ClipOval(
                child: Image.asset(
                  'assets/images/logo.png',
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) => Container(
                    color: _isExecutiveMode
                        ? Colors.amber.shade800
                        : AppTheme.primary,
                    child: Center(
                      child: Text(
                        _isExecutiveMode ? 'BOD' : 'HR',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _appBarTitle,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Máy chấm công',
            icon: const Icon(
              Icons.fingerprint_rounded,
              color: AppTheme.secondary,
            ),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) =>
                      IotAttendanceScreen(currentUser: widget.user),
                ),
              );
            },
          ),
          if (_isBodActive)
            IconButton(
              tooltip: 'Phân tích AI',
              icon: const Icon(Icons.smart_toy_rounded, color: Colors.purple),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => AiHubScreen(currentUser: widget.user),
                  ),
                );
              },
            ),
          IconButton(
            tooltip: 'Trợ lý AI',
            icon: const Icon(Icons.chat_bubble_rounded, color: Colors.purple),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => AiChatScreen(
                    currentUser: widget.user,
                    isExecutive: _isBodActive,
                  ),
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'Đăng xuất',
            icon: const Icon(
              Icons.logout_rounded,
              color: AppTheme.textSecondary,
            ),
            onPressed: _confirmLogout,
          ),
        ],
      ),
      drawer: Drawer(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            UserAccountsDrawerHeader(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: _isExecutiveMode
                      ? [const Color(0xFF0F172A), Colors.amber.shade800]
                      : [AppTheme.primary, AppTheme.secondary],
                ),
              ),
              currentAccountPicture: CircleAvatar(
                backgroundColor: Colors.white,
                child: Text(
                  widget.user.initials,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: _isExecutiveMode
                        ? Colors.amber.shade800
                        : AppTheme.primary,
                  ),
                ),
              ),
              otherAccountsPictures: [
                CircleAvatar(
                  backgroundColor: Colors.white,
                  child: ClipOval(
                    child: Image.asset(
                      'assets/images/logo.png',
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => const Icon(
                        Icons.school_rounded,
                        color: AppTheme.primary,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ],
              accountName: Text(
                widget.user.hoTen,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              accountEmail: Text(
                '${widget.user.tenDangNhap} • $_drawerRoleTitle',
                style: const TextStyle(fontSize: 13, color: Colors.white70),
              ),
            ),
            // Hồ sơ cá nhân (chỉ thông tin của chính người đang đăng nhập — không phải danh sách toàn công ty)
            ListTile(
              leading: const Icon(
                Icons.badge_outlined,
                color: AppTheme.primary,
              ),
              title: const Text('Hồ sơ cá nhân'),
              subtitle: Text(
                (widget.user.idNhanVien == 999 || widget.user.idNhanVien == 888)
                    ? 'Xem thông tin tài khoản hệ thống'
                    : 'Xem chi tiết & sửa thông tin liên hệ',
                style: const TextStyle(fontSize: 11),
              ),
              onTap: () {
                Navigator.pop(context);
                _openMyProfileFromDrawer();
              },
            ),
            // Máy chấm công
            ListTile(
              leading: const Icon(
                Icons.fingerprint_rounded,
                color: AppTheme.secondary,
              ),
              title: const Text('Máy chấm công'),
              subtitle: Text(
                _isTruongPhongAccount
                    ? 'Chấm công cá nhân & phòng ban'
                    : 'Chấm công cá nhân & chuyên cần',
                style: const TextStyle(fontSize: 11),
              ),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) =>
                        IotAttendanceScreen(currentUser: widget.user),
                  ),
                );
              },
            ),
            // Danh sách nhân sự (ADMIN: nhập/xuất PDF; GIAM_DOC: chỉ xem & xuất PDF; TRUONG_PHONG: phòng ban)
            if (_isAdminActive || _isBodActive || _isTruongPhongAccount)
              ListTile(
                leading: const Icon(
                  Icons.groups_rounded,
                  color: AppTheme.primary,
                ),
                title: Text(_isTruongPhongAccount ? 'Nhân sự phòng ban' : 'Nhân sự'),
                subtitle: Text(
                  _isAdminAccount
                      ? 'Hồ sơ & nhập/xuất PDF'
                      : (_isTruongPhongAccount
                          ? 'Danh sách nhân sự thuộc phòng mình'
                          : 'Chỉ xem & xuất PDF toàn công ty'),
                  style: const TextStyle(fontSize: 11),
                ),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) =>
                          EmployeeDirectoryScreen(currentUser: widget.user),
                    ),
                  );
                },
              ),
            if (_isAdminActive)
              ListTile(
                leading: const Icon(
                  Icons.manage_accounts_rounded,
                  color: AppTheme.secondary,
                ),
                title: const Text('Quản lý Tài khoản'),
                subtitle: const Text(
                  'Cấp TK, đổi vai trò, khóa & reset MK',
                  style: TextStyle(fontSize: 11),
                ),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) =>
                          AccountManagementScreen(currentUser: widget.user),
                    ),
                  );
                },
              ),
            // Cảnh báo nghỉ việc phạm vi phòng ban cho Trưởng phòng (không có Model 3/4)
            if (_isTruongPhongAccount)
              ListTile(
                leading: const Icon(
                  Icons.warning_amber_rounded,
                  color: AppTheme.warning,
                ),
                title: const Text('Cảnh báo phòng ban'),
                subtitle: const Text(
                  'Dự báo nguy cơ nghỉ việc đội ngũ',
                  style: TextStyle(fontSize: 11),
                ),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) =>
                          DepartmentRiskScreen(currentUser: widget.user),
                    ),
                  );
                },
              ),
            // 4 mô hình AI toàn công ty (CHỈ GIAM_DOC)
            if (_isBodActive)
              ListTile(
                leading: const Icon(
                  Icons.smart_toy_rounded,
                  color: Colors.purple,
                ),
                title: const Text('Phân tích AI'),
                subtitle: const Text(
                  'Nghỉ việc, đào tạo, thiên vị, NLP',
                  style: TextStyle(fontSize: 11),
                ),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) =>
                          AiHubScreen(currentUser: widget.user),
                    ),
                  );
                },
              ),
            // Trợ lý AI
            ListTile(
              leading: const Icon(
                Icons.chat_bubble_rounded,
                color: Colors.purple,
              ),
              title: const Text('Trợ lý AI'),
              subtitle: Text(
                _isBodActive
                    ? 'Hỏi đáp điều hành, KPI & rủi ro'
                    : 'Hỏi đáp KPI, kỹ năng & chấm công',
                style: const TextStyle(fontSize: 11),
              ),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => AiChatScreen(
                      currentUser: widget.user,
                      isExecutive: _isBodActive,
                    ),
                  ),
                );
              },
            ),
            if (_canSwitchRole) ...[
              const Divider(),
              ListTile(
                leading: Icon(
                  _isExecutiveMode
                      ? Icons.person_outline_rounded
                      : Icons.admin_panel_settings_rounded,
                  color: _isExecutiveMode
                      ? AppTheme.primary
                      : Colors.amber.shade800,
                ),
                title: Text(
                  _isExecutiveMode
                      ? (_isAdminAccount
                          ? 'Xem thử giao diện nhân viên'
                          : 'Về giao diện nhân viên')
                      : (_isAdminAccount
                          ? 'Về giao diện quản trị'
                          : 'Về giao diện Ban Giám đốc'),
                ),
                subtitle: Text(
                  _isExecutiveMode
                      ? (_isAdminAccount
                          ? 'Chế độ chỉ đọc (không nộp/duyệt KPI)'
                          : 'Xem giao diện cá nhân & tự đánh giá')
                      : (_isAdminAccount
                          ? 'Quay lại bảng quản trị kỹ thuật'
                          : 'Quay lại bảng điều hành BOD'),
                  style: const TextStyle(fontSize: 11),
                ),
                onTap: () {
                  Navigator.pop(context);
                  _toggleRoleMode();
                },
              ),
            ],
            const Divider(),
            ListTile(
              leading: const Icon(Icons.logout_rounded, color: AppTheme.danger),
              title: const Text('Đăng xuất'),
              onTap: () {
                Navigator.pop(context);
                _confirmLogout();
              },
            ),
          ],
        ),
      ),
      body: currentScreens[safeIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: safeIndex,
        onDestinationSelected: _navigateToTab,
        backgroundColor: Colors.white,
        elevation: 3,
        indicatorColor: _isBodActive
            ? Colors.amber.withValues(alpha: 0.2)
            : AppTheme.primary.withValues(alpha: 0.15),
        destinations: _isAdminActive
            ? const [
                NavigationDestination(
                  icon: Icon(Icons.admin_panel_settings_outlined),
                  selectedIcon: Icon(
                    Icons.admin_panel_settings_rounded,
                    color: AppTheme.primary,
                  ),
                  label: 'Quản trị',
                ),
                NavigationDestination(
                  icon: Icon(Icons.groups_outlined),
                  selectedIcon: Icon(
                    Icons.groups_rounded,
                    color: AppTheme.primary,
                  ),
                  label: 'Hồ sơ NS',
                ),
                NavigationDestination(
                  icon: Icon(Icons.manage_accounts_outlined),
                  selectedIcon: Icon(
                    Icons.manage_accounts_rounded,
                    color: AppTheme.primary,
                  ),
                  label: 'Tài khoản',
                ),
                NavigationDestination(
                  icon: Icon(Icons.settings_outlined),
                  selectedIcon: Icon(
                    Icons.settings_rounded,
                    color: AppTheme.primary,
                  ),
                  label: 'Cài đặt',
                ),
              ]
            : (_isBodActive
                ? const [
                    NavigationDestination(
                      icon: Icon(Icons.dashboard_outlined),
                      selectedIcon: Icon(
                        Icons.dashboard_rounded,
                        color: AppTheme.primaryDark,
                      ),
                      label: 'Tổng quan',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.fact_check_outlined),
                      selectedIcon: Icon(
                        Icons.fact_check_rounded,
                        color: AppTheme.primaryDark,
                      ),
                      label: 'Duyệt KPI',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.analytics_outlined),
                      selectedIcon: Icon(
                        Icons.analytics_rounded,
                        color: AppTheme.primaryDark,
                      ),
                      label: 'Kết quả',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.settings_outlined),
                      selectedIcon: Icon(
                        Icons.settings_rounded,
                        color: AppTheme.primaryDark,
                      ),
                      label: 'Cài đặt',
                    ),
                  ]
                : const [
                    NavigationDestination(
                      icon: Icon(Icons.home_outlined),
                      selectedIcon: Icon(
                        Icons.home_rounded,
                        color: AppTheme.primary,
                      ),
                      label: 'Trang chủ',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.rate_review_outlined),
                      selectedIcon: Icon(
                        Icons.rate_review_rounded,
                        color: AppTheme.primary,
                      ),
                      label: 'Đánh giá',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.analytics_outlined),
                      selectedIcon: Icon(
                        Icons.analytics_rounded,
                        color: AppTheme.primary,
                      ),
                      label: 'Kết quả',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.settings_outlined),
                      selectedIcon: Icon(
                        Icons.settings_rounded,
                        color: AppTheme.primary,
                      ),
                      label: 'Cài đặt',
                    ),
                  ]),
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'ai_chat_fab',
        backgroundColor: Colors.purple.shade700,
        tooltip: 'Trợ lý AI',
        child: const Text('🤖', style: TextStyle(fontSize: 24)),
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => AiChatScreen(
                currentUser: widget.user,
                isExecutive: _isBodActive,
              ),
            ),
          );
        },
      ),
    );
  }
}
