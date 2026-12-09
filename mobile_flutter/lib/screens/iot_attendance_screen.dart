import 'package:material_ui/material_ui.dart';

import '../models/nhan_vien.dart';
import '../services/api_service.dart';
import '../services/pdf_report_service.dart';
import '../theme/app_theme.dart';

class IotAttendanceScreen extends StatefulWidget {
  final NhanVien currentUser;
  const IotAttendanceScreen({super.key, required this.currentUser});

  @override
  State<IotAttendanceScreen> createState() => _IotAttendanceScreenState();
}

class _IotAttendanceScreenState extends State<IotAttendanceScreen> {
  final ApiService _api = ApiService();
  late final TextEditingController _pinController;
  bool _isPunching = false;
  bool _isLoadingLogs = true;
  String _lcdLine1 = 'MÁY CHẤM CÔNG';
  String _lcdLine2 = 'SẴN SÀNG CHẤM CÔNG';
  Color _lcdLedColor = Colors.grey;
  List<Map<String, dynamic>> _logs = [];
  List<Map<String, dynamic>> _deptLogs = [];
  bool _showDepartmentLogs = false;
  final List<Map<String, dynamic>> _offlineLogs = [];

  bool get _isAdminOrGiamDoc {
    final uname = widget.currentUser.tenDangNhap.toLowerCase();
    return widget.currentUser.idVaiTro == 1 ||
        widget.currentUser.idVaiTro == 2 ||
        uname == 'admin' ||
        uname == 'giamdoc' ||
        uname == 'bgd';
  }

  bool get _isTruongPhong {
    final uname = widget.currentUser.tenDangNhap.toLowerCase();
    return !_isAdminOrGiamDoc &&
        (widget.currentUser.idVaiTro == 3 || uname == 'truongphong');
  }

  bool get _canViewWideLogs => _isAdminOrGiamDoc || _isTruongPhong;

  String get _wideScopeLabel => _isAdminOrGiamDoc ? 'Toàn công ty' : 'Phòng ban';

  List<Map<String, dynamic>> get _visibleLogs =>
      (_canViewWideLogs && _showDepartmentLogs) ? _deptLogs : _logs;

  String get _myEmployeeCode => widget.currentUser.idNhanVien.toString();

  String get _displayPin => widget.currentUser.idNhanVien < 100
      ? '${1000 + widget.currentUser.idNhanVien}'
      : _myEmployeeCode;

  Set<String> get _allowedPins {
    final id = widget.currentUser.idNhanVien;
    return {
      '$id',
      '${100 + id}',
      '${1000 + id}',
      widget.currentUser.tenDangNhap.trim().toLowerCase(),
    };
  }

  @override
  void initState() {
    super.initState();
    _pinController = TextEditingController(text: _displayPin);
    _showDepartmentLogs = _isAdminOrGiamDoc;
    _loadLogs();
  }

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  void _pressKey(String char) {
    if (_isPunching) return;
    if (char == 'C') {
      _pinController.clear();
    } else if (char == '#') {
      _doPunchIn();
    } else {
      if (_pinController.text.length < 8) {
        _pinController.text += char;
      }
    }
  }

  bool _isMyLog(Map<String, dynamic> log) {
    final myId = widget.currentUser.idNhanVien;
    final myIdStr = myId.toString();
    final myUser = widget.currentUser.tenDangNhap.trim().toLowerCase();
    final myName = widget.currentUser.hoTen.trim().toLowerCase();

    final code = (log['employeeCode'] ?? log['maNhanVien'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    if (code.isNotEmpty) {
      return code == myIdStr ||
          code == myUser ||
          code == '${100 + myId}' ||
          code == '${1000 + myId}';
    }

    final idVal = (log['idNhanVien'] ?? '').toString().trim();
    if (idVal.isNotEmpty) {
      return idVal == myIdStr;
    }

    final name = (log['hoTen'] ?? '').toString().trim().toLowerCase();
    return name.isNotEmpty && name == myName;
  }

  bool _isLogOnTime(Map<String, dynamic> log) {
    final trangThai = (log['trangThai'] ?? '').toString().toUpperCase();
    if (trangThai == 'ON_TIME') return true;
    if (trangThai == 'LATE') return false;

    final lateVal = log['lateMinutes'];
    final statusUpper = (log['status'] ?? '').toString().toUpperCase();
    if (statusUpper.contains('ĐÚNG GIỜ') || statusUpper.contains('DUNG GIO')) {
      return true;
    }
    if (statusUpper.contains('TRỄ') ||
        statusUpper.contains('MUỘN') ||
        statusUpper.contains('SỚM')) {
      return false;
    }
    if (lateVal is num) return lateVal <= 0;
    return true;
  }

  String _formatStatusBadge(Map<String, dynamic> log, bool isOntime) {
    final rawStatus = (log['status'] ?? '').toString().trim();
    final lateVal = log['lateMinutes'];
    if (isOntime) return 'Đúng giờ';
    if (lateVal is num && lateVal > 0) return 'Đi trễ ${lateVal.toInt()}p';
    if (rawStatus.toUpperCase().contains('VỀ SỚM')) return 'Về sớm';
    if (rawStatus.isNotEmpty && rawStatus.length <= 18) return rawStatus;
    return 'Đi muộn';
  }

  String _formatLogTime(Map<String, dynamic> log) {
    final ts = (log['timestamp'] ?? log['thoiGian'] ?? '').toString().trim();
    return ts.isEmpty ? '--' : ts;
  }

  String _formatLogType(Map<String, dynamic> log) {
    final type = (log['type'] ?? '').toString().trim().toUpperCase();
    if (type.isNotEmpty) return type;
    final loai = (log['loai'] ?? '').toString().trim().toUpperCase();
    if (loai == 'OUT') return 'CHECK-OUT';
    return 'CHECK-IN';
  }

  Future<void> _loadLogs() async {
    if (mounted) {
      setState(() => _isLoadingLogs = true);
    }
    final allLogs = await _api.getIotLogs();
    final personal = allLogs.where(_isMyLog).toList();
    if (mounted) {
      setState(() {
        _logs = [..._offlineLogs, ...personal];
        _deptLogs = _canViewWideLogs ? [..._offlineLogs, ...allLogs] : [];
        _isLoadingLogs = false;
      });
    }
  }

  Future<void> _doPunchIn() async {
    if (_isPunching) return;
    final enteredPin = _pinController.text.trim();
    final myName = widget.currentUser.hoTen;

    if (enteredPin.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Vui lòng nhập mã PIN cá nhân ($_displayPin).'),
          backgroundColor: AppTheme.warning,
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    if (!_allowedPins.contains(enteredPin.toLowerCase())) {
      setState(() {
        _lcdLine1 = 'SAI MÃ CÁ NHÂN!';
        _lcdLine2 = 'KHÔNG ĐƯỢC CHẤM HỘ';
        _lcdLedColor = Colors.redAccent;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Không thể chấm công mã khác. Mã cá nhân của bạn là $_displayPin (hoặc $_myEmployeeCode).',
          ),
          backgroundColor: AppTheme.danger,
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }

    setState(() {
      _isPunching = true;
      _lcdLine1 = 'ĐANG XÁC THỰC...';
      _lcdLine2 = 'MÃ PIN: $enteredPin';
      _lcdLedColor = Colors.amber;
    });

    final res = await _api.submitIotAttendance(
      _myEmployeeCode,
      hoTen: myName,
    );

    if (!mounted) return;

    if (res['success'] == false) {
      final errMsg = (res['message'] ?? 'Không thể chấm công.').toString();
      setState(() {
        _isPunching = false;
        _lcdLine1 = res['offline'] == true ? 'MẤT KẾT NỐI SERVER' : 'CHẤM CÔNG BỊ TỪ CHỐI';
        _lcdLine2 = res['forbidden'] == true
            ? 'KHÔNG ĐÚNG QUYỀN'
            : (res['offline'] == true ? 'KIỂM TRA MẠNG' : 'THỬ LẠI SAU');
        _lcdLedColor = Colors.redAccent;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(errMsg),
          backgroundColor: AppTheme.danger,
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }

    final isOntime = _isLogOnTime(res);
    final rawStatus = (res['status'] ?? '').toString().trim();
    final isOffline = res['offline'] == true;

    if (isOffline) {
      _offlineLogs.insert(0, {
        'employeeCode': _myEmployeeCode,
        'hoTen': myName,
        'timestamp': res['timestamp'] ?? res['thoiGian'] ?? '--',
        'type': res['type'] ?? 'CHECK-IN',
        'lateMinutes': 0,
        'status': 'ĐÚNG GIỜ (NGOẠI TUYẾN)',
        'trangThai': 'ON_TIME',
      });
    }

    setState(() {
      _isPunching = false;
      _lcdLine1 = isOntime ? 'XIN CHÀO: $myName' : 'ĐÃ GHI NHẬN: $myName';
      _lcdLine2 = rawStatus.isNotEmpty
          ? rawStatus.toUpperCase()
          : (isOntime ? 'CHẤM CÔNG HỢP LỆ!' : 'ĐÃ GHI NHẬN ĐI MUỘN');
      _lcdLedColor = isOntime ? Colors.greenAccent : Colors.amberAccent;
    });

    await _loadLogs();
    if (!mounted) return;

    final msg = (res['message'] ?? res['thongBao'] ?? 'Chấm công thành công!')
        .toString();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$myName: $msg'),
        backgroundColor: isOntime ? AppTheme.success : AppTheme.warning,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.currentUser;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Máy chấm công'),
        actions: [
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_rounded),
            tooltip: 'Xuất PDF nhật ký',
            onPressed: _isLoadingLogs
                ? null
                : () => PdfReportService.exportIotLogsPdf(
                      context: context,
                      user: user,
                      logs: _visibleLogs,
                    ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Làm mới',
            onPressed: _isLoadingLogs ? null : _loadLogs,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadLogs,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Màn hình trạng thái máy chấm công
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.blueAccent.withValues(alpha: 0.45),
                    width: 1.6,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.blueAccent.withValues(alpha: 0.12),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.developer_board,
                              color: Colors.blueAccent,
                              size: 18,
                            ),
                            SizedBox(width: 8),
                            Text(
                              'MÁY CHẤM CÔNG ĐIỆN TỬ',
                              style: TextStyle(
                                color: Colors.blueAccent,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: _lcdLedColor,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: _lcdLedColor,
                                blurRadius: 6,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF022C22),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF059669)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _lcdLine1,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              color: Color(0xFF34D399),
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.2,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _lcdLine2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              color: Color(0xFF34D399),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // Thẻ chấm công cá nhân (khóa cứng theo tài khoản đang đăng nhập)
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: AppTheme.border),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Chấm công cá nhân',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 20,
                              backgroundColor: AppTheme.primary.withValues(
                                alpha: 0.14,
                              ),
                              child: Text(
                                user.initials,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.primary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    user.hoTen,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '@${user.tenDangNhap} • Mã PIN: $_displayPin',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.verified_user_outlined,
                              size: 18,
                              color: AppTheme.primary,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _pinController,
                              keyboardType: TextInputType.number,
                              onSubmitted: (_) => _doPunchIn(),
                              decoration: InputDecoration(
                                labelText: 'Mã PIN cá nhân',
                                hintText: 'Nhập $_displayPin',
                                prefixIcon: const Icon(Icons.pin_rounded),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton.icon(
                            onPressed: _isPunching ? null : _doPunchIn,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.primary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            icon: _isPunching
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(
                                    Icons.fingerprint_rounded,
                                    size: 20,
                                  ),
                            label: const Text(
                              'Chấm công',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Bàn phím nhập mã:',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.textMuted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Column(
                        children: [
                          ['1', '2', '3', 'A'],
                          ['4', '5', '6', 'B'],
                          ['7', '8', '9', 'C'],
                          ['*', '0', '#', 'D'],
                        ].map((row) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: row.map((k) {
                                return Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 3,
                                    ),
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 9,
                                        ),
                                        backgroundColor: k == '#'
                                            ? AppTheme.primary.withValues(
                                                alpha: 0.1,
                                              )
                                            : (k == 'C'
                                                ? Colors.red.withValues(
                                                    alpha: 0.1,
                                                  )
                                                : Colors.white),
                                      ),
                                      onPressed: () => _pressKey(k),
                                      child: Text(
                                        k,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: k == '#'
                                              ? AppTheme.primary
                                              : (k == 'C'
                                                  ? Colors.red
                                                  : AppTheme.textPrimary),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // Nhật ký chấm công cá nhân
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
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.history_rounded,
                                color: AppTheme.primary,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                (_isTruongPhong && _showDepartmentLogs)
                                    ? 'Nhật ký phòng ban'
                                    : 'Nhật ký cá nhân',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            '${_visibleLogs.length} lượt',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.textMuted,
                            ),
                          ),
                        ],
                      ),
                      if (_canViewWideLogs) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            ChoiceChip(
                              label: Text('Cá nhân (${_logs.length})', style: const TextStyle(fontSize: 12)),
                              selected: !_showDepartmentLogs,
                              onSelected: (v) {
                                if (v) setState(() => _showDepartmentLogs = false);
                              },
                            ),
                            const SizedBox(width: 8),
                            ChoiceChip(
                              label: Text('$_wideScopeLabel (${_deptLogs.length})', style: const TextStyle(fontSize: 12)),
                              selected: _showDepartmentLogs,
                              onSelected: (v) {
                                if (v) setState(() => _showDepartmentLogs = true);
                              },
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 10),
                      const Divider(height: 1),
                      if (_isLoadingLogs)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (_visibleLogs.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          child: Center(
                            child: Text(
                              (_canViewWideLogs && _showDepartmentLogs)
                                  ? (_isAdminOrGiamDoc
                                      ? 'Chưa có lượt chấm công nào toàn công ty hôm nay.'
                                      : 'Chưa có lượt chấm công nào trong phòng ban hôm nay.')
                                  : 'Bạn chưa có lượt chấm công nào hôm nay.',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ),
                        )
                      else
                        ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _visibleLogs.length,
                          separatorBuilder: (ctx, i) =>
                              const Divider(height: 1),
                          itemBuilder: (ctx, i) {
                            final log = _visibleLogs[i];
                            final isOntime = _isLogOnTime(log);
                            final statusColor =
                                isOntime ? AppTheme.success : AppTheme.warning;
                            final rawName = (log['hoTen'] ?? '').toString();
                            final isMine = _isMyLog(log);
                            final displayName = isMine &&
                                    (rawName.isEmpty ||
                                        rawName.startsWith('Nhân viên Mã #') ||
                                        rawName.startsWith('Nhân viên #'))
                                ? user.hoTen
                                : (rawName.isNotEmpty
                                    ? rawName
                                    : 'Nhân viên #${log['employeeCode'] ?? ''}');

                            return ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 2,
                              ),
                              leading: CircleAvatar(
                                radius: 16,
                                backgroundColor: statusColor.withValues(
                                  alpha: 0.14,
                                ),
                                child: Icon(
                                  isOntime
                                      ? Icons.check_circle_outline
                                      : Icons.access_time_rounded,
                                  color: statusColor,
                                  size: 18,
                                ),
                              ),
                              title: Text(
                                displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              subtitle: Text(
                                '${_formatLogTime(log)} • ${_formatLogType(log)}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                              trailing: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: statusColor.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  _formatStatusBadge(log, isOntime),
                                  style: TextStyle(
                                    color: statusColor,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
