import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../models/nhan_vien.dart';
import '../services/api_service.dart';
import '../services/pdf_report_service.dart';
import '../theme/app_theme.dart';
import 'account_management_screen.dart';

class EmployeeDirectoryScreen extends StatefulWidget {
  final NhanVien currentUser;
  const EmployeeDirectoryScreen({super.key, required this.currentUser});

  @override
  State<EmployeeDirectoryScreen> createState() =>
      _EmployeeDirectoryScreenState();
}

class _EmployeeDirectoryScreenState extends State<EmployeeDirectoryScreen> {
  final ApiService _api = ApiService();
  List<NhanVien> _allEmployees = [];
  List<NhanVien> _filteredEmployees = [];
  bool _isLoading = true;
  String _searchQuery = '';
  int _selectedDept = 0; // 0: Tất cả, >0: idPhongBan
  String _statusFilter = 'ALL'; // ALL, ACTIVE, RESIGNED, UNASSIGNED
  List<Map<String, dynamic>> _deptOptions = [
    {'id': 0, 'name': 'Tất cả'},
    {'id': 1, 'name': 'Khối CNTT'},
    {'id': 2, 'name': 'Kinh Doanh'},
    {'id': 3, 'name': 'Nhân Sự'},
    {'id': 4, 'name': 'Kế Toán'},
    {'id': 5, 'name': 'Vận Hành'},
  ];

  String _displayDept(NhanVien emp) {
    final name = emp.tenPhongBan?.trim();
    return (name != null && name.isNotEmpty) ? name : _getDeptName(emp.idPhongBan);
  }

  String _displayPos(NhanVien emp) {
    final pos = emp.tenChucVu?.trim();
    return (pos != null && pos.isNotEmpty) ? pos : '';
  }

  @override
  void initState() {
    super.initState();
    _loadEmployees();
  }

  Future<void> _loadEmployees() async {
    setState(() => _isLoading = true);
    final results = await Future.wait<dynamic>([
      _api.getAllEmployees(),
      _api.getOrgCatalog(),
    ]);
    final list = results[0] as List<NhanVien>;
    final catalog = results[1] is Map
        ? Map<String, dynamic>.from(results[1] as Map)
        : <String, dynamic>{};
    final rawDepts = catalog['phongBans'];
    if (mounted) {
      setState(() {
        if (rawDepts is List && rawDepts.isNotEmpty) {
          _deptOptions = [
            {'id': 0, 'name': 'Tất cả'},
            ...rawDepts.whereType<Map>().map((d) => {
                  'id': (d['idPhongBan'] as num?)?.toInt() ?? 0,
                  'name': (d['tenPhongBan'] ?? '').toString(),
                }),
          ];
          if (!_deptOptions.any((d) => d['id'] == _selectedDept)) {
            _selectedDept = 0;
          }
        }
        _allEmployees = list;
        _applyFilters();
        _isLoading = false;
      });
    }
  }

  void _applyFilters() {
    List<NhanVien> result = _allEmployees;

    // Filter by department
    if (_selectedDept > 0) {
      result = result.where((e) => e.idPhongBan == _selectedDept).toList();
    }

    // Filter by working/account status (khớp Web: ACTIVE, RESIGNED, UNASSIGNED)
    if (_statusFilter == 'ACTIVE') {
      result = result.where((e) => e.trangThaiHoatDong).toList();
    } else if (_statusFilter == 'RESIGNED') {
      result = result.where((e) => !e.trangThaiHoatDong).toList();
    } else if (_statusFilter == 'UNASSIGNED') {
      result = result.where((e) => !e.coTaiKhoan).toList();
    }

    // Filter by search query (tên, username, email, SĐT, chức vụ)
    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      result = result.where((e) {
        return e.hoTen.toLowerCase().contains(q) ||
            e.tenDangNhap.toLowerCase().contains(q) ||
            e.email.toLowerCase().contains(q) ||
            (e.soDienThoai ?? '').toLowerCase().contains(q) ||
            (e.tenChucVu ?? '').toLowerCase().contains(q);
      }).toList();
    }

    _filteredEmployees = result;
  }

  void _showEmployeeDetail(NhanVien emp) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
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
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: AppTheme.primary.withValues(alpha: 0.15),
                  child: Text(
                    emp.initials,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        emp.hoTen,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '${emp.tenDangNhap} • ${emp.email}',
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(),
            const SizedBox(height: 8),
            _infoRow('Mã nhân viên:', '#${emp.idNhanVien}'),
            _infoRow('Phòng ban:', _displayDept(emp)),
            _infoRow(
              'Tuổi & Giới tính:',
              '${emp.tuoi ?? 28} tuổi • ${emp.gioiTinh ?? "Nam"}',
            ),
            _infoRow('Thâm niên:', '${emp.thamNienHienThi} tại công ty'),
            _infoRow('Khoảng cách đi làm:', '${emp.khoangCachDiLam ?? 5} km'),
            const SizedBox(height: 20),
            if (emp.tenChucVu != null && emp.tenChucVu!.isNotEmpty)
              _infoRow('Chức vụ', emp.tenChucVu!),
            if (emp.tenNguoiQuanLy != null && emp.tenNguoiQuanLy!.isNotEmpty)
              _infoRow('Quản lý trực tiếp', emp.tenNguoiQuanLy!),
            _infoRow('Tài khoản', emp.coTaiKhoan ? '@${emp.tenDangNhap}' : 'Chưa cấp tài khoản'),
            _infoRow('Trạng thái', emp.trangThaiHoatDong ? 'Đang làm việc' : 'Đã nghỉ việc'),
            const SizedBox(height: 12),
            if (_isAdmin) ...[
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _openHrEmployeeFormDialog(existing: emp);
                      },
                      icon: const Icon(Icons.edit_rounded, size: 16),
                      label: const Text('Sửa hồ sơ'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _confirmToggleWorkingStatus(emp);
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: emp.trangThaiHoatDong ? AppTheme.danger : AppTheme.success,
                        side: BorderSide(color: emp.trangThaiHoatDong ? AppTheme.danger : AppTheme.success),
                      ),
                      icon: Icon(
                        emp.trangThaiHoatDong ? Icons.person_off_rounded : Icons.restore_rounded,
                        size: 16,
                      ),
                      label: Text(emp.trangThaiHoatDong ? 'Nghỉ việc' : 'Khôi phục'),
                    ),
                  ),
                ],
              ),
              if (!emp.coTaiKhoan) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => AccountManagementScreen(
                            currentUser: widget.currentUser,
                            initialEmployeeId: emp.idNhanVien,
                          ),
                        ),
                      ).then((_) => _loadEmployees());
                    },
                    icon: const Icon(Icons.vpn_key_rounded, size: 16),
                    label: const Text('Cấp tài khoản đăng nhập'),
                  ),
                ),
              ],
              const SizedBox(height: 8),
            ],
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Đóng'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13),
          ),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
        ],
      ),
    );
  }

  String _getDeptName(int? id) {
    switch (id) {
      case 1:
        return 'Khối CNTT';
      case 2:
        return 'Khối Kinh Doanh';
      case 3:
        return 'Khối Nhân Sự';
      case 4:
        return 'Khối Kế Toán';
      case 5:
        return 'Khối Vận Hành';
      default:
        return 'Phòng Ban Tổng Hợp';
    }
  }

  bool get _isAdmin =>
      widget.currentUser.idVaiTro == 1 ||
      widget.currentUser.tenDangNhap.toLowerCase() == 'admin';

  bool get _isTruongPhong =>
      !_isAdmin &&
      (widget.currentUser.idVaiTro == 3 ||
          widget.currentUser.tenDangNhap.toLowerCase() == 'truongphong');

  Future<void> _openHrEmployeeFormDialog({NhanVien? existing}) async {
    if (!_isAdmin) return;
    final catalog = await _api.getOrgCatalog();
    if (!mounted) return;
    final phongBans = (catalog['phongBans'] as List?)
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .toList() ??
        [];
    final chucVus = (catalog['chucVus'] as List?)
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .toList() ??
        [];
    final quanLys = (catalog['quanLys'] as List?)
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .where((q) => q['idNhanVien'] != existing?.idNhanVien)
            .toList() ??
        [];

    final hoTenCtrl = TextEditingController(text: existing?.hoTen ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final sdtCtrl = TextEditingController(text: existing?.soDienThoai ?? '');
    final tuoiCtrl = TextEditingController(text: (existing?.tuoi ?? 26).toString());
    final rawDate = (existing?.ngayVaoLam ?? '').split('T').first;
    final now = DateTime.now();
    final todayIso =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final ngayVaoLamCtrl = TextEditingController(text: rawDate.isNotEmpty ? rawDate : todayIso);
    final khoangCachCtrl = TextEditingController(text: (existing?.khoangCachDiLam ?? 8).toString());
    final kinhNghiemCtrl = TextEditingController(text: (existing?.tongNamKinhNghiem ?? 1).toString());
    final namCongTyCtrl = TextEditingController(text: (existing?.namTaiCongTy ?? 0).toString());
    final namChucVuCtrl = TextEditingController(text: (existing?.namCungChucVu ?? 0).toString());
    int selectedDept = existing?.idPhongBan ?? (phongBans.isNotEmpty ? phongBans.first['idPhongBan'] as int : 1);
    int selectedPos = existing?.idChucVu ?? (chucVus.isNotEmpty ? chucVus.first['idChucVu'] as int : 2);
    int? selectedMgr = existing?.idNguoiQuanLy;
    if (selectedMgr != null && !quanLys.any((q) => q['idNhanVien'] == selectedMgr)) {
      selectedMgr = null;
    }
    String selectedGender = (existing?.gioiTinh == 'Nữ') ? 'Nữ' : 'Nam';
    String selectedMarital = (existing?.tinhTrangHonNhan == 'Đã kết hôn') ? 'Đã kết hôn' : 'Độc thân';
    int selectedEdu = (existing?.trinhDoHocVan != null && existing!.trinhDoHocVan! >= 1 && existing.trinhDoHocVan! <= 5)
        ? existing.trinhDoHocVan!
        : 3;
    bool setDeptMgr = false;
    bool saving = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(
            existing == null ? 'Thêm hồ sơ nhân sự' : 'Sửa hồ sơ #${existing.idNhanVien}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Tên đăng nhập, mật khẩu & vai trò quản lý riêng tại tab Tài khoản.',
                  style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: hoTenCtrl,
                  decoration: const InputDecoration(labelText: 'Họ và tên *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email công ty *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: sdtCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Số điện thoại'),
                ),
                const SizedBox(height: 8),
                if (phongBans.isNotEmpty)
                  DropdownButtonFormField<int>(
                    initialValue: phongBans.any((p) => p['idPhongBan'] == selectedDept)
                        ? selectedDept
                        : phongBans.first['idPhongBan'] as int,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Phòng ban *'),
                    items: phongBans
                        .map((p) => DropdownMenuItem(
                              value: p['idPhongBan'] as int,
                              child: Text(p['tenPhongBan'].toString(), overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setLocal(() => selectedDept = v);
                    },
                  ),
                const SizedBox(height: 8),
                if (chucVus.isNotEmpty)
                  DropdownButtonFormField<int>(
                    initialValue: chucVus.any((c) => c['idChucVu'] == selectedPos)
                        ? selectedPos
                        : chucVus.first['idChucVu'] as int,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Chức vụ *'),
                    items: chucVus
                        .map((c) => DropdownMenuItem(
                              value: c['idChucVu'] as int,
                              child: Text(c['tenChucVu'].toString(), overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setLocal(() => selectedPos = v);
                    },
                  ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int?>(
                  initialValue: selectedMgr,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Người quản lý trực tiếp'),
                  items: [
                    const DropdownMenuItem<int?>(value: null, child: Text('Mặc định Trưởng phòng ban')),
                    ...quanLys.map((q) => DropdownMenuItem<int?>(
                          value: q['idNhanVien'] as int,
                          child: Text('#${q['idNhanVien']} - ${q['hoTen']}', overflow: TextOverflow.ellipsis),
                        )),
                  ],
                  onChanged: (v) => setLocal(() => selectedMgr = v),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: selectedGender,
                        decoration: const InputDecoration(labelText: 'Giới tính'),
                        items: const [
                          DropdownMenuItem(value: 'Nam', child: Text('Nam')),
                          DropdownMenuItem(value: 'Nữ', child: Text('Nữ')),
                        ],
                        onChanged: (v) {
                          if (v != null) setLocal(() => selectedGender = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: tuoiCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Tuổi'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: selectedMarital,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Hôn nhân'),
                        items: const [
                          DropdownMenuItem(value: 'Độc thân', child: Text('Độc thân')),
                          DropdownMenuItem(value: 'Đã kết hôn', child: Text('Đã kết hôn')),
                        ],
                        onChanged: (v) {
                          if (v != null) setLocal(() => selectedMarital = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: selectedEdu,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Học vấn'),
                        items: const [
                          DropdownMenuItem(value: 1, child: Text('Trung cấp / THPT', overflow: TextOverflow.ellipsis)),
                          DropdownMenuItem(value: 2, child: Text('Cao đẳng')),
                          DropdownMenuItem(value: 3, child: Text('Đại học')),
                          DropdownMenuItem(value: 4, child: Text('Thạc sĩ')),
                          DropdownMenuItem(value: 5, child: Text('Tiến sĩ')),
                        ],
                        onChanged: (v) {
                          if (v != null) setLocal(() => selectedEdu = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: ngayVaoLamCtrl,
                        readOnly: true,
                        decoration: const InputDecoration(
                          labelText: 'Ngày vào làm',
                          suffixIcon: Icon(Icons.calendar_today_rounded, size: 16),
                        ),
                        onTap: () async {
                          final initial = DateTime.tryParse(ngayVaoLamCtrl.text) ?? now;
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: initial,
                            firstDate: DateTime(1990),
                            lastDate: DateTime(2035),
                          );
                          if (picked != null) {
                            setLocal(() {
                              ngayVaoLamCtrl.text =
                                  '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
                            });
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: khoangCachCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Khoảng cách (km)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: kinhNghiemCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Tổng KN (năm)'),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: TextField(
                        controller: namCongTyCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Năm công ty'),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: TextField(
                        controller: namChucVuCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Cùng chức vụ'),
                      ),
                    ),
                  ],
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: setDeptMgr,
                  onChanged: (v) => setLocal(() => setDeptMgr = v ?? false),
                  title: const Text('Đặt làm Trưởng phòng ban này', style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: saving ? null : () => Navigator.pop(ctx), child: const Text('Hủy')),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      setLocal(() => saving = true);
                      final payload = {
                        'hoTen': hoTenCtrl.text.trim(),
                        'email': emailCtrl.text.trim(),
                        'soDienThoai': sdtCtrl.text.trim(),
                        'idPhongBan': selectedDept,
                        'idChucVu': selectedPos,
                        'idNguoiQuanLy': selectedMgr,
                        'capNhatTruongPhongBan': setDeptMgr,
                        'gioiTinh': selectedGender,
                        'tuoi': int.tryParse(tuoiCtrl.text.trim()) ?? 26,
                        'tinhTrangHonNhan': selectedMarital,
                        'trinhDoHocVan': selectedEdu,
                        'ngayVaoLam': ngayVaoLamCtrl.text.trim().isEmpty ? null : ngayVaoLamCtrl.text.trim(),
                        'khoangCachDiLam': int.tryParse(khoangCachCtrl.text.trim()) ?? 5,
                        'tongNamKinhNghiem': int.tryParse(kinhNghiemCtrl.text.trim()) ?? 0,
                        'namTaiCongTy': int.tryParse(namCongTyCtrl.text.trim()) ?? 0,
                        'namCungChucVu': int.tryParse(namChucVuCtrl.text.trim()) ?? 0,
                      };
                      final res = existing == null
                          ? await _api.createEmployeeHr(payload)
                          : await _api.updateEmployeeHr(existing.idNhanVien, payload);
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
                      if (ok) _loadEmployees();
                    },
              child: Text(saving ? 'Đang lưu...' : 'Lưu'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmToggleWorkingStatus(NhanVien emp) async {
    final nextActive = !emp.trangThaiHoatDong;
    final okConfirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(nextActive ? 'Khôi phục làm việc?' : 'Chuyển sang nghỉ việc?'),
        content: Text(
          nextActive
              ? 'Khôi phục trạng thái đang làm việc cho ${emp.hoTen} (#${emp.idNhanVien})?'
              : 'Chuyển ${emp.hoTen} (#${emp.idNhanVien}) sang trạng thái nghỉ việc (xóa mềm, giữ lịch sử KPI/DSS và khóa đăng nhập)?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: nextActive ? AppTheme.success : AppTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(nextActive ? 'Khôi phục' : 'Xác nhận'),
          ),
        ],
      ),
    );
    if (okConfirm != true) return;
    final res = await _api.updateEmployeeStatus(emp.idNhanVien, nextActive);
    if (!mounted) return;
    final ok = res['success'] == true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res['message']?.toString() ?? ''),
        backgroundColor: ok ? AppTheme.success : AppTheme.danger,
      ),
    );
    if (ok) _loadEmployees();
  }

  Future<void> _openImportPdfSheet() async {
    if (!_isAdmin) return;
    List<Map<String, dynamic>> parsedEmployees = [];
    List<Map<String, dynamic>> localFiles = [];
    String localDirLabel = r'E:\file_nhap';
    String statusMsg = 'Chọn file PDF từ thư mục liên kết E:\\file_nhap để xem trước và lưu.';
    bool isLoading = false;
    bool isLoadingLocal = true;
    String? localError;
    String? selectedFileName;
    bool initialized = false;

    String formatSizeKb(dynamic bytesVal) {
      final b = (bytesVal is num) ? bytesVal.toDouble() : double.tryParse('$bytesVal') ?? 0;
      if (b <= 0) return '--';
      return '${(b / 1024).toStringAsFixed(1)} KB';
    }

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          void applyPreviewResult(Map<String, dynamic> res, String fileLabel) {
            if (!ctx.mounted) return;
            final rawList = res['employees'];
            final list = (rawList is List)
                ? rawList.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
                : <Map<String, dynamic>>[];
            setSheetState(() {
              isLoading = false;
              parsedEmployees = list;
              if (res['success'] == true && list.isNotEmpty) {
                statusMsg = '✅ Đã đọc ${list.length} hồ sơ từ "$fileLabel". Kiểm tra rồi bấm Lưu.';
              } else {
                statusMsg = res['message']?.toString() ?? '⚠️ Không đọc được hồ sơ nào từ "$fileLabel".';
              }
            });
          }

          Future<void> refreshLocalFiles() async {
            if (!ctx.mounted) return;
            setSheetState(() {
              isLoadingLocal = true;
              localError = null;
            });
            final localRes = await _api.getLocalImportPdfFiles(role: 'ADMIN');
            if (!ctx.mounted) return;
            final ok = localRes['success'] == true;
            final rawFiles = localRes['files'];
            final files = (rawFiles is List)
                ? rawFiles.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
                : <Map<String, dynamic>>[];
            setSheetState(() {
              isLoadingLocal = false;
              if (localRes['importDir'] != null &&
                  localRes['importDir'].toString().trim().isNotEmpty) {
                localDirLabel = localRes['importDir'].toString();
              }
              if (!ok) {
                localFiles = [];
                selectedFileName = null;
                localError = localRes['message']?.toString() ??
                    'Không tải được danh sách file từ $localDirLabel.';
              } else {
                localFiles = files;
                localError = null;
                final names = files
                    .map((f) => f['fileName']?.toString() ?? '')
                    .where((s) => s.isNotEmpty)
                    .toList();
                if (names.isEmpty) {
                  selectedFileName = null;
                } else if (selectedFileName == null || !names.contains(selectedFileName)) {
                  selectedFileName = names.first;
                }
              }
            });
          }

          Future<void> readSelectedLocalFile() async {
            final name = selectedFileName;
            if (name == null || name.isEmpty || isLoading) return;
            setSheetState(() {
              isLoading = true;
              parsedEmployees = [];
              statusMsg = '⏳ Đang đọc "$name" từ $localDirLabel...';
            });
            final res = await _api.previewLocalImportEmployeePdf(
              fileName: name,
              role: 'ADMIN',
            );
            applyPreviewResult(res, name);
          }

          Future<void> createSampleInFolder() async {
            if (isLoading) return;
            setSheetState(() {
              isLoading = true;
              statusMsg = '⏳ Đang tạo file PDF mẫu tại $localDirLabel...';
            });
            final cr = await _api.createSampleInLocalImportFolder(role: 'ADMIN');
            if (!ctx.mounted) return;
            await refreshLocalFiles();
            if (!ctx.mounted) return;
            setSheetState(() {
              isLoading = false;
              statusMsg = cr['message']?.toString() ??
                  (cr['success'] == true
                      ? '✅ Đã tạo file mẫu trong $localDirLabel.'
                      : '⚠️ Không tạo được file mẫu.');
            });
          }

          if (!initialized) {
            initialized = true;
            Future.microtask(refreshLocalFiles);
          }

          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.88,
              ),
              child: SingleChildScrollView(
                padding: EdgeInsets.only(
                  left: 20,
                  right: 20,
                  top: 12,
                  bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppTheme.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.folder_open_rounded,
                            color: AppTheme.primary,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'Nhập hồ sơ nhân viên (PDF)',
                            style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, size: 20),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      statusMsg,
                      style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                    ),
                    const SizedBox(height: 12),

                    // Khu vực chính: liên kết trực tiếp thư mục E:\file_nhap qua Backend
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.blue.shade200),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.link_rounded, size: 16, color: Colors.blue.shade800),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Thư mục máy chủ: $localDirLabel',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.blue.shade900,
                                  ),
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.refresh_rounded, size: 18),
                                tooltip: 'Tải lại E:\\file_nhap',
                                onPressed: (isLoading || isLoadingLocal) ? null : refreshLocalFiles,
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          if (isLoadingLocal)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 14),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  ),
                                  SizedBox(width: 10),
                                  Text(
                                    'Đang đọc danh sách file từ E:\\file_nhap...',
                                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                                  ),
                                ],
                              ),
                            )
                          else if (localError != null)
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.red.shade50,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.red.shade200),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Không kết nối được $localDirLabel',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.red.shade800,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    localError ?? 'Không thể tải danh sách tệp từ máy chủ. Vui lòng thử lại sau.',
                                    style: TextStyle(fontSize: 11, color: Colors.red.shade700),
                                  ),
                                  const SizedBox(height: 6),
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: OutlinedButton.icon(
                                      onPressed: refreshLocalFiles,
                                      icon: const Icon(Icons.refresh_rounded, size: 15),
                                      label: const Text('Thử lại', style: TextStyle(fontSize: 11.5)),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else if (localFiles.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Chưa có file .pdf trong $localDirLabel.',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: isLoading ? null : createSampleInFolder,
                                    icon: const Icon(Icons.note_add_outlined, size: 16),
                                    label: const Text('Tạo file mẫu', style: TextStyle(fontSize: 12)),
                                  ),
                                ],
                              ),
                            )
                          else
                            Column(
                              children: localFiles.map((f) {
                                final name = f['fileName']?.toString() ?? '';
                                final isSelected = name == selectedFileName;
                                final meta =
                                    '${formatSizeKb(f['sizeBytes'])} • ${f['lastModified'] ?? ''}';
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Material(
                                    color: isSelected ? Colors.blue.shade50 : Colors.white,
                                    borderRadius: BorderRadius.circular(10),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(10),
                                      onTap: isLoading
                                          ? null
                                          : () => setSheetState(() => selectedFileName = name),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 9,
                                        ),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(
                                            color: isSelected
                                                ? AppTheme.primary
                                                : Colors.grey.shade300,
                                            width: isSelected ? 1.4 : 0.9,
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            const Icon(
                                              Icons.picture_as_pdf_rounded,
                                              color: Colors.red,
                                              size: 22,
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    name,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 12.5,
                                                      fontWeight: FontWeight.w700,
                                                    ),
                                                  ),
                                                  Text(
                                                    meta,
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
                                            Icon(
                                              isSelected
                                                  ? Icons.check_circle_rounded
                                                  : Icons.radio_button_unchecked_rounded,
                                              size: 20,
                                              color: isSelected
                                                  ? AppTheme.primary
                                                  : Colors.grey.shade400,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Nút chính: Đọc trực tiếp file đã chọn từ E:\file_nhap
                    ElevatedButton.icon(
                      onPressed: (isLoading || isLoadingLocal || selectedFileName == null)
                          ? null
                          : readSelectedLocalFile,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.file_open_rounded, size: 18),
                      label: Text(
                        selectedFileName != null
                            ? 'Đọc từ E:\\file_nhap'
                            : 'Chưa có file trong E:\\file_nhap',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Hàng nút phụ: Tạo mẫu & Xem mẫu
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: isLoading ? null : createSampleInFolder,
                            icon: const Icon(Icons.note_add_outlined, size: 16),
                            label: const Text('Tạo mẫu mới', style: TextStyle(fontSize: 12)),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: isLoading
                                ? null
                                : () async {
                                    setSheetState(() => isLoading = true);
                                    final bytes = await _api.downloadSampleEmployeePdf();
                                    if (!ctx.mounted) return;
                                    setSheetState(() => isLoading = false);
                                    if (bytes != null) {
                                      await PdfReportService.previewExistingPdfBytes(
                                        ctx,
                                        bytes: bytes,
                                        fileName: 'Mau_Ho_So_Nhan_Vien_HRM.pdf',
                                      );
                                    } else {
                                      setSheetState(() {
                                        statusMsg = '⚠️ Không tải được PDF mẫu từ máy chủ.';
                                      });
                                    }
                                  },
                            icon: const Icon(Icons.visibility_outlined, size: 16),
                            label: const Text('Xem file mẫu', style: TextStyle(fontSize: 12)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),

                    // Tùy chọn phụ: chọn PDF nằm sẵn trong bộ nhớ điện thoại / máy ảo
                    TextButton.icon(
                      onPressed: isLoading
                          ? null
                          : () async {
                              final picked = await FilePicker.pickFile(
                                dialogTitle: 'Chọn file PDF trên thiết bị',
                                type: FileType.custom,
                                allowedExtensions: ['pdf'],
                              );
                              if (picked == null || !ctx.mounted) return;
                              setSheetState(() {
                                isLoading = true;
                                statusMsg = '⏳ Đang phân tích "${picked.name}"...';
                              });
                              final bytes = await picked.readAsBytes();
                              final res = await _api.previewImportEmployeePdf(
                                bytes: bytes,
                                fileName: picked.name,
                                role: 'ADMIN',
                              );
                              applyPreviewResult(res, picked.name);
                            },
                      icon: const Icon(Icons.smartphone_rounded, size: 16),
                      label: const Text(
                        'Hoặc chọn file PDF trên thiết bị',
                        style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                      ),
                    ),

                    if (isLoading) ...[
                      const SizedBox(height: 10),
                      const Center(child: CircularProgressIndicator()),
                    ],
                    if (parsedEmployees.isNotEmpty) ...[
                      const Divider(height: 20),
                      Text(
                        'Xem trước (${parsedEmployees.length} hồ sơ):',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 220),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: parsedEmployees.length,
                          separatorBuilder: (_, idx) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final emp = parsedEmployees[i];
                            final isUpdate = emp['importAction'] == 'UPDATE';
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                emp['hoTen']?.toString() ?? '--',
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                              ),
                              subtitle: Text(
                                '${emp['email']} • ${emp['tenPhongBan']} (${emp['tenChucVu']})',
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: isUpdate
                                      ? Colors.orange.withValues(alpha: 0.15)
                                      : Colors.green.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  isUpdate ? 'Cập nhật' : 'Thêm mới',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: isUpdate
                                        ? Colors.orange.shade800
                                        : Colors.green.shade800,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton.icon(
                        onPressed: isLoading
                            ? null
                            : () async {
                                setSheetState(() => isLoading = true);
                                final saveRes = await _api.confirmImportEmployeePdf(
                                  employees: parsedEmployees,
                                  role: 'ADMIN',
                                );
                                if (!ctx.mounted) return;
                                Navigator.pop(ctx);
                                _loadEmployees();
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        saveRes['message']?.toString() ?? 'Đã lưu hồ sơ!',
                                      ),
                                      backgroundColor: saveRes['success'] == true
                                          ? AppTheme.success
                                          : AppTheme.danger,
                                    ),
                                  );
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.success,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.check_circle_rounded),
                        label: Text('Lưu ${parsedEmployees.length} hồ sơ vào SQL Server'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isTruongPhong ? 'Nhân sự phòng ban' : 'Nhân sự'),
        actions: [
          if (_isAdmin)
            IconButton(
              icon: const Icon(Icons.folder_open_rounded, color: AppTheme.primary),
              tooltip: 'Nhập PDF từ E:\\file_nhap',
              onPressed: _openImportPdfSheet,
            ),
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_rounded),
            tooltip: 'Xuất PDF ra E:\\file_xuat',
            onPressed: () => PdfReportService.exportEmployeesListPdf(
              context: context,
              user: widget.currentUser,
              employees: _filteredEmployees,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Làm mới',
            onPressed: _loadEmployees,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_isAdmin)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => _openHrEmployeeFormDialog(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.success,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.person_add_rounded, size: 17),
                      label: const Text(
                        'Thêm NV',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _openImportPdfSheet,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.folder_open_rounded, size: 17),
                      label: const Text(
                        'Nhập PDF',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton(
                    onPressed: () => PdfReportService.exportEmployeesListPdf(
                      context: context,
                      user: widget.currentUser,
                      employees: _filteredEmployees,
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                  ),
                ],
              ),
            ),
          // Search Bar
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Tìm tên, tài khoản, email',
                prefixIcon: const Icon(Icons.search_rounded),
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 0,
                  horizontal: 16,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onChanged: (val) {
                setState(() {
                  _searchQuery = val.trim();
                  _applyFilters();
                });
              },
            ),
          ),

          // Department Filter Chips (ưu tiên danh mục từ API)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: _deptOptions.map((dept) {
                final deptId = dept['id'] as int;
                final deptName = dept['name'] as String;
                final isSelected = _selectedDept == deptId;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(deptName),
                    selected: isSelected,
                    selectedColor: AppTheme.primary.withValues(alpha: 0.2),
                    checkmarkColor: AppTheme.primary,
                    labelStyle: TextStyle(
                      color: isSelected
                          ? AppTheme.primary
                          : AppTheme.textPrimary,
                      fontWeight: isSelected
                          ? FontWeight.w700
                          : FontWeight.normal,
                      fontSize: 12,
                    ),
                    onSelected: (_) {
                      setState(() {
                        _selectedDept = deptId;
                        _applyFilters();
                      });
                    },
                  ),
                );
              }).toList(),
            ),
          ),

          const SizedBox(height: 4),

          // Status Filter Chips (đồng bộ Web: ALL, ACTIVE, RESIGNED, UNASSIGNED)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: const [
                ('ALL', 'Tất cả trạng thái'),
                ('ACTIVE', 'Đang làm việc'),
                ('RESIGNED', 'Đã nghỉ việc'),
                ('UNASSIGNED', 'Chưa cấp TK'),
              ].map((entry) {
                final code = entry.$1;
                final label = entry.$2;
                final isSelected = _statusFilter == code;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(label, style: const TextStyle(fontSize: 11.5)),
                    selected: isSelected,
                    onSelected: (v) {
                      if (v) {
                        setState(() {
                          _statusFilter = code;
                          _applyFilters();
                        });
                      }
                    },
                  ),
                );
              }).toList(),
            ),
          ),

          const SizedBox(height: 8),

          // Employee Count Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Hiển thị ${_filteredEmployees.length} / ${_allEmployees.length} nhân sự',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.success.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'Đồng bộ CSDL',
                    style: TextStyle(
                      color: AppTheme.success,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const Divider(),

          // List View
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _filteredEmployees.isEmpty
                ? const Center(child: Text('Không có nhân sự phù hợp.'))
                : ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: _filteredEmployees.length,
                    separatorBuilder: (ctx, i) => const SizedBox(height: 8),
                    itemBuilder: (ctx, idx) {
                      final emp = _filteredEmployees[idx];
                      return Card(
                        elevation: 1,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: AppTheme.primary.withValues(
                              alpha: 0.12,
                            ),
                            child: Text(
                              emp.initials,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: AppTheme.primary,
                              ),
                            ),
                          ),
                          title: Text(
                            emp.hoTen,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                [
                                  emp.coTaiKhoan ? '@${emp.tenDangNhap}' : 'Chưa cấp TK',
                                  _displayDept(emp),
                                  if (_displayPos(emp).isNotEmpty) _displayPos(emp),
                                ].join(' • '),
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                              if (!emp.trangThaiHoatDong || !emp.coTaiKhoan)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Wrap(
                                    spacing: 6,
                                    children: [
                                      if (!emp.trangThaiHoatDong)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: AppTheme.danger.withValues(alpha: 0.12),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: const Text(
                                            'Đã nghỉ việc',
                                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppTheme.danger),
                                          ),
                                        ),
                                      if (!emp.coTaiKhoan)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: AppTheme.warning.withValues(alpha: 0.14),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: const Text(
                                            'Chưa cấp tài khoản',
                                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF92400E)),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                          trailing: const Icon(
                            Icons.chevron_right_rounded,
                            color: AppTheme.textMuted,
                          ),
                          onTap: () => _showEmployeeDetail(emp),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
