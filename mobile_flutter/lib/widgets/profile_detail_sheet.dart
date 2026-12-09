import 'package:material_ui/material_ui.dart';

import '../models/nhan_vien.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';

/// Dialog tự cập nhật thông tin liên hệ cá nhân (email, SĐT, hôn nhân, khoảng cách đi làm).
/// Khóa chỉ đọc các trường tổ chức: Mã NV, Phòng ban, Chức vụ, Vai trò.
Future<void> showEditContactDialog(
  BuildContext context,
  NhanVien profile, {
  required String roleTitle,
  required VoidCallback onSaved,
}) async {
  final emailCtrl = TextEditingController(text: profile.email);
  final phoneCtrl = TextEditingController(text: profile.soDienThoai ?? '');
  final distCtrl = TextEditingController(text: (profile.khoangCachDiLam ?? 5).toString());
  String marital = (profile.tinhTrangHonNhan == 'Đã kết hôn') ? 'Đã kết hôn' : 'Độc thân';
  bool saving = false;
  final deptLabel = profile.tenPhongBan ?? (profile.idPhongBan != null ? profile.phongBanLabel : roleTitle);

  await showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.contact_mail_rounded, color: AppTheme.primary),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Sửa thông tin liên hệ',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceVariant,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Khóa chỉ đọc: Mã NV #${profile.idNhanVien.toString().padLeft(4, '0')} • $deptLabel'
                  '${profile.tenChucVu != null ? ' • ${profile.tenChucVu}' : ''} • $roleTitle',
                  style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary, height: 1.35),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Email liên hệ *',
                  prefixIcon: Icon(Icons.email_outlined, size: 19),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Số điện thoại',
                  prefixIcon: Icon(Icons.phone_outlined, size: 19),
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: marital,
                decoration: const InputDecoration(labelText: 'Tình trạng hôn nhân'),
                items: const [
                  DropdownMenuItem(value: 'Độc thân', child: Text('Độc thân')),
                  DropdownMenuItem(value: 'Đã kết hôn', child: Text('Đã kết hôn')),
                ],
                onChanged: (v) {
                  if (v != null) setLocal(() => marital = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: distCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Khoảng cách đi làm (km)',
                  prefixIcon: Icon(Icons.route_outlined, size: 19),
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
                    setLocal(() => saving = true);
                    final res = await ApiService().updateMyContact({
                      'email': emailCtrl.text.trim(),
                      'soDienThoai': phoneCtrl.text.trim(),
                      'tinhTrangHonNhan': marital,
                      'khoangCachDiLam': int.tryParse(distCtrl.text.trim()) ?? 0,
                    });
                    if (!ctx.mounted) return;
                    setLocal(() => saving = false);
                    final ok = res['success'] == true;
                    if (ok) {
                      Navigator.pop(ctx);
                      onSaved();
                    }
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(res['message']?.toString() ?? ''),
                          backgroundColor: ok ? AppTheme.success : AppTheme.danger,
                        ),
                      );
                    }
                  },
            child: Text(saving ? 'Đang lưu...' : 'Lưu'),
          ),
        ],
      ),
    ),
  );
}

/// Bottom sheet hiển thị đầy đủ hồ sơ cá nhân (khóa chỉ đọc các trường tổ chức), đồng bộ với tab Hồ sơ cá nhân trên Web.
void showEmployeeProfileDetailSheet(
  BuildContext context,
  NhanVien profile, {
  required String roleTitle,
  Map<String, dynamic>? iotSync,
  VoidCallback? onEditContact,
}) {
  final isSynthetic = profile.idNhanVien == 999 || profile.idNhanVien == 888;
  final idCode = '#${profile.idNhanVien.toString().padLeft(4, '0')}';
  final deptLabel = profile.idPhongBan != null
      ? profile.phongBanLabel
      : roleTitle;

  final rows = <MapEntry<String, String>>[
    MapEntry('Mã nhân viên', idCode),
    MapEntry('Tên đăng nhập', '@${profile.tenDangNhap}'),
    MapEntry('Vai trò', roleTitle),
    MapEntry('Email', profile.email.isNotEmpty ? profile.email : 'Chưa cập nhật'),
    MapEntry(
      'Số điện thoại',
      (profile.soDienThoai != null && profile.soDienThoai!.trim().isNotEmpty)
          ? profile.soDienThoai!.trim()
          : 'Chưa cập nhật',
    ),
    MapEntry(
      'Giới tính',
      (profile.gioiTinh != null && profile.gioiTinh!.trim().isNotEmpty)
          ? profile.gioiTinh!.trim()
          : 'Chưa cập nhật',
    ),
    MapEntry('Tuổi', profile.tuoi != null ? '${profile.tuoi} tuổi' : 'Chưa cập nhật'),
    MapEntry(
      'Tình trạng hôn nhân',
      (profile.tinhTrangHonNhan != null && profile.tinhTrangHonNhan!.trim().isNotEmpty)
          ? profile.tinhTrangHonNhan!.trim()
          : 'Chưa cập nhật',
    ),
    MapEntry('Trình độ học vấn', profile.trinhDoHocVanLabel),
    MapEntry('Phòng ban (khóa)', profile.tenPhongBan ?? deptLabel),
    MapEntry('Chức vụ (khóa)', profile.tenChucVu ?? 'Chưa cập nhật'),
    MapEntry('Quản lý trực tiếp', profile.tenNguoiQuanLy ?? 'Chưa gán'),
    MapEntry('Ngày vào làm', profile.ngayVaoLamHienThi),
    MapEntry('Thâm niên', isSynthetic ? 'Tài khoản hệ thống' : profile.thamNienHienThi),
    MapEntry('Tổng năm kinh nghiệm', isSynthetic ? '--' : '${profile.tongNamKinhNghiem} năm'),
    MapEntry('Số năm cùng chức vụ', isSynthetic ? '--' : '${profile.namCungChucVu} năm'),
    MapEntry(
      'Khoảng cách đi làm',
      (!isSynthetic && profile.khoangCachDiLam != null)
          ? '${profile.khoangCachDiLam} km'
          : 'Chưa cập nhật',
    ),
    MapEntry('Năm từ khi thăng chức', isSynthetic ? '--' : '${profile.namTuKhiThangChuc} năm'),
    MapEntry('Năm với quản lý hiện tại', isSynthetic ? '--' : '${profile.namVoiQuanLyHienTai} năm'),
  ];

  if (iotSync != null && iotSync['diemChuyenCan'] != null) {
    final score = (iotSync['diemChuyenCan'] as num).toDouble().toStringAsFixed(1);
    final rate = ((iotSync['tiLeDungGio'] ?? iotSync['tiLeChuyenCan'] ?? 100) as num)
        .toDouble()
        .toStringAsFixed(0);
    final late = ((iotSync['soNgayDiMuon'] ?? iotSync['soLanDiTre'] ?? 0) as num).toInt();
    final start = (iotSync['workStartTime'] ?? '08:00').toString();
    rows.add(
      MapEntry('Chuyên cần (mốc $start)', '$score ⭐ • Đúng giờ $rate% ($late lần trễ)'),
    );
  }

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => DraggableScrollableSheet(
      initialChildSize: 0.72,
      maxChildSize: 0.92,
      minChildSize: 0.45,
      expand: false,
      builder: (_, scrollController) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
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
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: AppTheme.primary.withValues(alpha: 0.14),
                  child: Text(
                    profile.initials,
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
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
                        profile.hoTen,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '@${profile.tenDangNhap} • $idCode',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.success.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.lock_outline_rounded, size: 12, color: AppTheme.success),
                      SizedBox(width: 4),
                      Text(
                        'Chỉ đọc',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.success,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.separated(
                controller: scrollController,
                itemCount: rows.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final entry = rows[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 155,
                          child: Text(
                            entry.key,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            entry.value,
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            if (!isSynthetic && onEditContact != null) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    onEditContact();
                  },
                  icon: const Icon(Icons.edit_rounded, size: 17),
                  label: const Text('Sửa thông tin liên hệ'),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
