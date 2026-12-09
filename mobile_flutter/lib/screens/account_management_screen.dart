import 'package:material_ui/material_ui.dart';

import '../models/nhan_vien.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';

/// Màn hình Quản lý Tài khoản & Phân quyền (tách riêng khỏi Hồ sơ Nhân sự — chỉ ADMIN).
class AccountManagementScreen extends StatefulWidget {
  final NhanVien currentUser;
  final int? initialEmployeeId;
  const AccountManagementScreen({
    super.key,
    required this.currentUser,
    this.initialEmployeeId,
  });

  @override
  State<AccountManagementScreen> createState() => _AccountManagementScreenState();
}

class _AccountManagementScreenState extends State<AccountManagementScreen> {
  final ApiService _api = ApiService();
  bool _isLoading = true;
  bool _handledInitialAssign = false;
  List<Map<String, dynamic>> _accounts = [];
  String _search = '';
  String _statusFilter = 'ALL'; // ALL, ACTIVE, UNASSIGNED, LOCKED

  bool get _isAdmin =>
      widget.currentUser.idVaiTro == 1 ||
      widget.currentUser.tenDangNhap.toLowerCase() == 'admin';

  @override
  void initState() {
    super.initState();
    if (_isAdmin) {
      _loadAccounts();
    } else {
      _isLoading = false;
    }
  }

  Future<void> _loadAccounts() async {
    setState(() => _isLoading = true);
    final list = await _api.getAccounts();
    if (mounted) {
      setState(() {
        _accounts = list;
        _isLoading = false;
      });
      if (!_handledInitialAssign && widget.initialEmployeeId != null) {
        _handledInitialAssign = true;
        final targetId = widget.initialEmployeeId!;
        if (list.any((a) => (a['idNhanVien'] as num?)?.toInt() == targetId)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _openAssignDialog(preselectId: targetId);
          });
        }
      }
    }
  }

  void _showSnack(String msg, bool ok) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: ok ? AppTheme.success : AppTheme.danger,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  String _roleLabel(String code) {
    switch (code.toUpperCase()) {
      case 'ADMIN':
        return 'Admin & Nhân sự';
      case 'GIAM_DOC':
        return 'Ban Giám đốc';
      case 'TRUONG_PHONG':
        return 'Trưởng phòng';
      default:
        return 'Nhân viên';
    }
  }

  Future<void> _openAssignDialog({int? preselectId}) async {
    if (_accounts.isEmpty) return;
    final unassigned = _accounts.where((a) => a['coTaiKhoan'] != true).toList();
    final ordered = [...unassigned, ..._accounts.where((a) => a['coTaiKhoan'] == true)];
    int selectedId = preselectId ?? (ordered.first['idNhanVien'] as int);
    String selectedRole = 'NHAN_VIEN';
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    bool saving = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Cấp tài khoản cho nhân viên', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  initialValue: selectedId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Chọn nhân viên'),
                  items: ordered.map((a) {
                    final id = a['idNhanVien'] as int;
                    final has = a['coTaiKhoan'] == true;
                    return DropdownMenuItem(
                      value: id,
                      child: Text(
                        '#$id - ${a['hoTen']} (${has ? '@${a['tenDangNhap']}' : 'Chưa cấp TK'})',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    );
                  }).toList(),
                  onChanged: (v) {
                    if (v != null) setLocal(() => selectedId = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: userCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên đăng nhập *',
                    hintText: 'vd: nv55',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Mật khẩu (trống = 123456)',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: selectedRole,
                  decoration: const InputDecoration(labelText: 'Vai trò hệ thống'),
                  items: const [
                    DropdownMenuItem(value: 'NHAN_VIEN', child: Text('Nhân viên (NHAN_VIEN)')),
                    DropdownMenuItem(value: 'TRUONG_PHONG', child: Text('Trưởng phòng (TRUONG_PHONG)')),
                    DropdownMenuItem(value: 'GIAM_DOC', child: Text('Ban Giám đốc (GIAM_DOC)')),
                    DropdownMenuItem(value: 'ADMIN', child: Text('Admin & Nhân sự (ADMIN)')),
                  ],
                  onChanged: (v) {
                    if (v != null) setLocal(() => selectedRole = v);
                  },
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
                      final existing = ordered.firstWhere((e) => e['idNhanVien'] == selectedId);
                      final hasAccount = existing['coTaiKhoan'] == true;
                      if (hasAccount) {
                        final confirmed = await showDialog<bool>(
                          context: ctx,
                          builder: (confirmCtx) => AlertDialog(
                            title: const Text('Xác nhận ghi đè tài khoản', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                            content: Text(
                              'Nhân viên ${existing['hoTen'] ?? '#$selectedId'} đã có tài khoản (@${existing['tenDangNhap'] ?? '--'}). Bạn có chắc muốn cấp mới & ghi đè không?',
                              style: const TextStyle(fontSize: 13),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(confirmCtx, false),
                                child: const Text('Hủy'),
                              ),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.danger, foregroundColor: Colors.white),
                                onPressed: () => Navigator.pop(confirmCtx, true),
                                child: const Text('Ghi đè'),
                              ),
                            ],
                          ),
                        );
                        if (confirmed != true || !ctx.mounted) return;
                      }
                      setLocal(() => saving = true);
                      final res = await _api.assignAccount({
                        'idNhanVien': selectedId,
                        'tenDangNhap': userCtrl.text.trim(),
                        'matKhau': passCtrl.text.trim(),
                        'role': selectedRole,
                        'overwrite': hasAccount,
                      });
                      if (!ctx.mounted) return;
                      setLocal(() => saving = false);
                      final ok = res['success'] == true;
                      if (ok) Navigator.pop(ctx);
                      _showSnack(res['message']?.toString() ?? '', ok);
                      if (ok) _loadAccounts();
                    },
              child: Text(saving ? 'Đang lưu...' : 'Cấp tài khoản'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _changeRole(Map<String, dynamic> acc) async {
    String selected = (acc['roleCode'] ?? 'NHAN_VIEN').toString();
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('Đổi vai trò @${acc['tenDangNhap']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          content: DropdownButtonFormField<String>(
            initialValue: selected,
            items: const [
              DropdownMenuItem(value: 'NHAN_VIEN', child: Text('Nhân viên')),
              DropdownMenuItem(value: 'TRUONG_PHONG', child: Text('Trưởng phòng')),
              DropdownMenuItem(value: 'GIAM_DOC', child: Text('Ban Giám đốc')),
              DropdownMenuItem(value: 'ADMIN', child: Text('Admin & Nhân sự')),
            ],
            onChanged: (v) {
              if (v != null) setLocal(() => selected = v);
            },
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, selected), child: const Text('Cập nhật')),
          ],
        ),
      ),
    );
    if (chosen == null || chosen == acc['roleCode']) return;
    final res = await _api.updateAccountRole(acc['idNhanVien'] as int, chosen);
    final ok = res['success'] == true;
    _showSnack(res['message']?.toString() ?? '', ok);
    if (ok) _loadAccounts();
  }

  Future<void> _resetPassword(Map<String, dynamic> acc) async {
    final ctrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Reset mật khẩu @${acc['tenDangNhap']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'Mật khẩu mới (trống = 123456)',
            hintText: 'Tối thiểu 6 ký tự',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Đặt lại')),
        ],
      ),
    );
    if (confirmed != true) return;
    final custom = ctrl.text.trim();
    final res = await _api.resetAccountPassword(
      acc['idNhanVien'] as int,
      newPassword: custom.isEmpty ? null : custom,
    );
    _showSnack(res['message']?.toString() ?? '', res['success'] == true);
  }

  Future<void> _toggleLock(Map<String, dynamic> acc) async {
    final active = acc['trangThaiTaiKhoan'] == 'ACTIVE';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(active ? 'Khóa tài khoản?' : 'Mở khóa tài khoản?'),
        content: Text(
          active
              ? 'Ngừng cho phép @${acc['tenDangNhap']} (${acc['hoTen']}) đăng nhập?'
              : 'Cho phép @${acc['tenDangNhap']} (${acc['hoTen']}) đăng nhập trở lại?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: active ? AppTheme.danger : AppTheme.success),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(active ? 'Khóa' : 'Mở khóa'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final res = await _api.updateAccountStatus(acc['idNhanVien'] as int, !active);
    final ok = res['success'] == true;
    _showSnack(res['message']?.toString() ?? '', ok);
    if (ok) _loadAccounts();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('Quản lý Tài khoản')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Chỉ Quản trị hệ thống kiêm Nhân sự (ADMIN) mới có quyền quản lý tài khoản.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textSecondary),
            ),
          ),
        ),
      );
    }

    final q = _search.trim().toLowerCase();
    final filtered = _accounts.where((a) {
      final st = (a['trangThaiTaiKhoan'] ?? 'ACTIVE').toString();
      final matchSt = _statusFilter == 'ALL' || st == _statusFilter;
      final matchQ = q.isEmpty ||
          (a['hoTen'] ?? '').toString().toLowerCase().contains(q) ||
          (a['tenDangNhap'] ?? '').toString().toLowerCase().contains(q) ||
          (a['email'] ?? '').toString().toLowerCase().contains(q);
      return matchSt && matchQ;
    }).toList();

    final unassignedCount = _accounts.where((a) => a['trangThaiTaiKhoan'] == 'UNASSIGNED').length;
    final lockedCount = _accounts.where((a) => a['trangThaiTaiKhoan'] == 'LOCKED').length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Quản lý Tài khoản'),
        actions: [
          IconButton(
            icon: const Icon(Icons.person_add_alt_1_rounded, color: AppTheme.primary),
            tooltip: 'Cấp tài khoản',
            onPressed: () => _openAssignDialog(),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Làm mới',
            onPressed: _isLoading ? null : _loadAccounts,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Tìm tên, username, email...',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onChanged: (v) => setState(() => _search = v),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                ChoiceChip(
                  label: Text('Tất cả (${_accounts.length})', style: const TextStyle(fontSize: 11.5)),
                  selected: _statusFilter == 'ALL',
                  onSelected: (_) => setState(() => _statusFilter = 'ALL'),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: const Text('Hoạt động', style: TextStyle(fontSize: 11.5)),
                  selected: _statusFilter == 'ACTIVE',
                  onSelected: (_) => setState(() => _statusFilter = 'ACTIVE'),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: Text('Chưa cấp TK ($unassignedCount)', style: const TextStyle(fontSize: 11.5)),
                  selected: _statusFilter == 'UNASSIGNED',
                  onSelected: (_) => setState(() => _statusFilter = 'UNASSIGNED'),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: Text('Đã khóa ($lockedCount)', style: const TextStyle(fontSize: 11.5)),
                  selected: _statusFilter == 'LOCKED',
                  onSelected: (_) => setState(() => _statusFilter = 'LOCKED'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _loadAccounts,
                    child: filtered.isEmpty
                        ? const Center(child: Text('Không có tài khoản phù hợp.', style: TextStyle(color: AppTheme.textSecondary)))
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 80),
                            itemCount: filtered.length,
                            itemBuilder: (_, i) {
                              final a = filtered[i];
                              final st = (a['trangThaiTaiKhoan'] ?? 'ACTIVE').toString();
                              final has = a['coTaiKhoan'] == true;
                              final badgeColor = st == 'ACTIVE'
                                  ? AppTheme.success
                                  : (st == 'UNASSIGNED' ? AppTheme.warning : AppTheme.danger);
                              final badgeText = st == 'ACTIVE'
                                  ? 'Hoạt động'
                                  : (st == 'UNASSIGNED' ? 'Chưa cấp TK' : 'Đã khóa');
                              return Card(
                                margin: const EdgeInsets.only(bottom: 8),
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
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  '#${a['idNhanVien']} • ${a['hoTen']}',
                                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  has
                                                      ? '@${a['tenDangNhap']} • ${_roleLabel((a['roleCode'] ?? '').toString())}'
                                                      : 'Chưa gắn tài khoản • ${a['tenPhongBan'] ?? ''}',
                                                  style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: badgeColor.withValues(alpha: 0.12),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              badgeText,
                                              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: badgeColor),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: !has
                                            ? [
                                                ElevatedButton.icon(
                                                  onPressed: () => _openAssignDialog(preselectId: a['idNhanVien'] as int),
                                                  icon: const Icon(Icons.vpn_key_rounded, size: 15),
                                                  label: const Text('Cấp tài khoản', style: TextStyle(fontSize: 11.5)),
                                                  style: ElevatedButton.styleFrom(
                                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                                    minimumSize: Size.zero,
                                                  ),
                                                ),
                                              ]
                                            : [
                                                OutlinedButton.icon(
                                                  onPressed: () => _changeRole(a),
                                                  icon: const Icon(Icons.manage_accounts_rounded, size: 15),
                                                  label: const Text('Đổi vai trò', style: TextStyle(fontSize: 11.5)),
                                                  style: OutlinedButton.styleFrom(
                                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                                    minimumSize: Size.zero,
                                                  ),
                                                ),
                                                OutlinedButton.icon(
                                                  onPressed: () => _resetPassword(a),
                                                  icon: const Icon(Icons.lock_reset_rounded, size: 15),
                                                  label: const Text('Reset MK', style: TextStyle(fontSize: 11.5)),
                                                  style: OutlinedButton.styleFrom(
                                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                                    minimumSize: Size.zero,
                                                  ),
                                                ),
                                                OutlinedButton.icon(
                                                  onPressed: () => _toggleLock(a),
                                                  icon: Icon(
                                                    st == 'ACTIVE' ? Icons.lock_outline_rounded : Icons.lock_open_rounded,
                                                    size: 15,
                                                    color: st == 'ACTIVE' ? AppTheme.danger : AppTheme.success,
                                                  ),
                                                  label: Text(
                                                    st == 'ACTIVE' ? 'Khóa' : 'Mở khóa',
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      color: st == 'ACTIVE' ? AppTheme.danger : AppTheme.success,
                                                    ),
                                                  ),
                                                  style: OutlinedButton.styleFrom(
                                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                                    minimumSize: Size.zero,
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
          ),
        ],
      ),
    );
  }
}
