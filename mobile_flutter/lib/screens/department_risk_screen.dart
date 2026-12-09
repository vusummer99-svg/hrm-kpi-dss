import 'package:material_ui/material_ui.dart';

import '../models/nhan_vien.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';

/// Màn hình cảnh báo nguy cơ nghỉ việc (Model 1 - Random Forest) lọc theo phòng ban cho Trưởng phòng.
/// Tuyệt đối không hiển thị Model 3 (Thiên vị/trù dập) hay Model 4 (Cảm xúc toàn công ty).
class DepartmentRiskScreen extends StatefulWidget {
  final NhanVien currentUser;
  const DepartmentRiskScreen({super.key, required this.currentUser});

  @override
  State<DepartmentRiskScreen> createState() => _DepartmentRiskScreenState();
}

class _DepartmentRiskScreenState extends State<DepartmentRiskScreen> {
  final ApiService _api = ApiService();
  bool _isLoading = true;
  List<Map<String, dynamic>> _risks = [];
  String _filter = 'ALL'; // ALL, HIGH, MEDIUM, LOW

  bool get _isAllowed {
    final uname = widget.currentUser.tenDangNhap.toLowerCase();
    return widget.currentUser.idVaiTro == 3 ||
        widget.currentUser.idVaiTro == 2 ||
        uname == 'truongphong' ||
        uname == 'giamdoc' ||
        uname == 'bgd';
  }

  @override
  void initState() {
    super.initState();
    if (_isAllowed) {
      _loadRisks();
    } else {
      _isLoading = false;
    }
  }

  Future<void> _loadRisks() async {
    setState(() => _isLoading = true);
    final data = await _api.getAllAiRisks();
    if (mounted) {
      setState(() {
        _risks = data;
        _isLoading = false;
      });
    }
  }

  Color _levelColor(String level) {
    switch (level.toUpperCase()) {
      case 'HIGH':
        return AppTheme.danger;
      case 'MEDIUM':
        return AppTheme.warning;
      default:
        return AppTheme.success;
    }
  }

  String _levelLabel(String level) {
    switch (level.toUpperCase()) {
      case 'HIGH':
        return 'CAO';
      case 'MEDIUM':
        return 'TRUNG BÌNH';
      default:
        return 'THẤP';
    }
  }

  String _deptTitle(int? idPhongBan) {
    switch (idPhongBan) {
      case 1:
        return 'Khối CNTT';
      case 2:
        return 'Kinh Doanh';
      case 3:
        return 'Nhân Sự';
      case 4:
        return 'Kế Toán';
      case 5:
        return 'Vận Hành';
      default:
        return 'Phòng ban của bạn';
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_isAllowed) {
      return Scaffold(
        appBar: AppBar(title: const Text('Cảnh báo phòng ban')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline_rounded, size: 56, color: AppTheme.danger),
                SizedBox(height: 12),
                Text(
                  'Không có quyền truy cập',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 6),
                Text(
                  'Chức năng cảnh báo nguy cơ nghỉ việc theo phòng ban chỉ dành cho Trưởng phòng và Ban Giám đốc.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final highCount = _risks
        .where((r) => (r['mucDoCanhBao'] ?? '').toString().toUpperCase() == 'HIGH')
        .length;
    final medCount = _risks
        .where((r) => (r['mucDoCanhBao'] ?? '').toString().toUpperCase() == 'MEDIUM')
        .length;

    final filtered = _filter == 'ALL'
        ? _risks
        : _risks
            .where((r) => (r['mucDoCanhBao'] ?? '').toString().toUpperCase() == _filter)
            .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cảnh báo phòng ban'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Làm mới',
            onPressed: _isLoading ? null : _loadRisks,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadRisks,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF0F172A), Color(0xFF1E3A8A)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'DỰ BÁO NGHỈ VIỆC (RANDOM FOREST)',
                          style: TextStyle(
                            color: Colors.amber.shade300,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.7,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Phạm vi: ${_deptTitle(widget.currentUser.idPhongBan)}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Dữ liệu được lọc trực tiếp từ Backend theo phòng ban bạn quản lý.',
                          style: TextStyle(color: Colors.white70, fontSize: 11.5),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            _summaryPill('Tổng: ${_risks.length}', Colors.white24),
                            _summaryPill('Nguy cơ cao: $highCount', AppTheme.danger.withValues(alpha: 0.45)),
                            _summaryPill('Trung bình: $medCount', AppTheme.warning.withValues(alpha: 0.45)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _filterChip('Tất cả (${_risks.length})', 'ALL'),
                        const SizedBox(width: 8),
                        _filterChip('Cao ($highCount)', 'HIGH'),
                        const SizedBox(width: 8),
                        _filterChip('Trung bình ($medCount)', 'MEDIUM'),
                        const SizedBox(width: 8),
                        _filterChip('Thấp', 'LOW'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (filtered.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(28),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: const Text(
                        'Chưa có cảnh báo phù hợp trong phòng ban của bạn.',
                        style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                      ),
                    )
                  else
                    ...filtered.map(_buildRiskCard),
                ],
              ),
            ),
    );
  }

  Widget _summaryPill(String text, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
      child: Text(
        text,
        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _filterChip(String label, String value) {
    final selected = _filter == value;
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: selected,
      onSelected: (_) => setState(() => _filter = value),
    );
  }

  Widget _buildRiskCard(Map<String, dynamic> item) {
    final level = (item['mucDoCanhBao'] ?? 'LOW').toString().toUpperCase();
    final color = _levelColor(level);
    final rate = item['tyLeRuiRo'] ?? 0;
    final name = item['hoTen']?.toString() ?? 'Nhân viên #${item['idNhanVien']}';
    final reason = item['nguyenNhanChinh']?.toString() ?? 'Các chỉ số nhân sự đang ổn định.';

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: color.withValues(alpha: 0.3)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: color.withValues(alpha: 0.14),
              child: Text(
                '#${item['idNhanVien'] ?? ''}',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: color),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '$rate% • ${_levelLabel(level)}',
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: color),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    reason,
                    style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary, height: 1.35),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
