import 'package:material_ui/material_ui.dart';

import '../models/nhan_vien.dart';
import '../models/dss_result.dart';
import '../services/api_service.dart';
import '../services/pdf_report_service.dart';
import '../theme/app_theme.dart';

class ResultScreen extends StatefulWidget {
  final NhanVien user;
  final bool isReadOnlyPreview;

  const ResultScreen({
    super.key,
    required this.user,
    this.isReadOnlyPreview = false,
  });

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  final ApiService _api = ApiService();
  DssResult? _dss;
  double _weightKpi = 0.60;
  double _weightAsk = 0.40;
  bool _isLoading = true;

  bool get _isAdminRestricted =>
      widget.isReadOnlyPreview ||
      widget.user.idVaiTro == 1 ||
      widget.user.tenDangNhap.toLowerCase() == 'admin';

  @override
  void initState() {
    super.initState();
    if (_isAdminRestricted) {
      _isLoading = false;
    } else {
      _loadDss();
    }
  }

  Future<void> _loadDss() async {
    setState(() => _isLoading = true);
    try {
      final results = await Future.wait<dynamic>([
        _api.getDssResult(widget.user.idNhanVien),
        _api.getDssConfig(),
      ]);
      if (mounted) {
        final cfg = results[1] is Map
            ? Map<String, dynamic>.from(results[1] as Map)
            : <String, dynamic>{};
        setState(() {
          _dss = results[0] as DssResult?;
          _weightKpi = (cfg['trongSoKpi'] as num?)?.toDouble() ?? 0.60;
          _weightAsk = (cfg['trongSoAsk'] as num?)?.toDouble() ?? 0.40;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isAdminRestricted) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.visibility_outlined, size: 56, color: AppTheme.primary),
              SizedBox(height: 14),
              Text(
                'Chế độ xem thử (Chỉ đọc)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              SizedBox(height: 8),
              Text(
                'Tài khoản Quản trị viên (ADMIN) không có phiếu đánh giá KPI cá nhân và không truy cập dữ liệu DSS cá nhân.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_dss == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.assessment_outlined,
                size: 64,
                color: AppTheme.textMuted,
              ),
              const SizedBox(height: 16),
              const Text(
                'Chưa có dữ liệu DSS',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Hãy tự đánh giá hoặc chờ quản lý duyệt.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _loadDss,
                child: const Text('Làm mới'),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadDss,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Hero 9-Box Classification Banner
            _buildHeroBanner(),
            const SizedBox(height: 12),

            // Xuất Phiếu Đánh Giá PDF (Dành cho mọi vai trò)
            OutlinedButton.icon(
              onPressed: () => PdfReportService.exportPersonalDssPdf(
                context: context,
                user: widget.user,
                dss: _dss!,
              ),
              icon: const Icon(Icons.picture_as_pdf_rounded, color: AppTheme.primary),
              label: const Text(
                'Xuất PDF',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12),
                side: const BorderSide(color: AppTheme.primary),
                backgroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // DSS Talent Policy Recommendation
            _buildPolicyCard(),
            const SizedBox(height: 16),

            // ASK Competency Breakdown
            _buildCompetencyBreakdown(),
            const SizedBox(height: 16),

            // Visual 9-Box Matrix Grid
            _build9BoxMatrixVisualizer(),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroBanner() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F172A), Color(0xFF1E3A8A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          const Text(
            'XẾP HẠNG MA TRẬN NHÂN TÀI 9-BOX',
            style: TextStyle(
              color: Colors.white70,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _dss!.viTri9Box,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 18),

          // Scores Row
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _bannerScoreCol(
                  'KPI (${(_weightKpi * 100).round()}%)',
                  _dss!.tongDiemKpi.toStringAsFixed(1),
                  Colors.white,
                ),
                Container(height: 32, width: 1, color: Colors.white24),
                _bannerScoreCol(
                  'ASK (${(_weightAsk * 100).round()}%)',
                  _dss!.tongDiemNangLuc.toStringAsFixed(1),
                  Colors.white,
                ),
                Container(height: 32, width: 1, color: Colors.white24),
                _bannerScoreCol(
                  'Tổng Hợp DSS',
                  _dss!.diemDanhGiaChung.toStringAsFixed(2),
                  const Color(0xFF60A5FA),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bannerScoreCol(String label, String value, Color color) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w900,
            color: color,
          ),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Colors.white70),
        ),
      ],
    );
  }

  Widget _buildPolicyCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.workspace_premium_rounded,
                  color: AppTheme.primary,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Đề Xuất Chính Sách Nhân Tài (DSS)',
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
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.surfaceVariant,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.border),
              ),
              child: Text(
                _dss!.deXuat,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppTheme.textPrimary,
                  height: 1.4,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Thời điểm tính toán: ${_dss!.ngayTinhToan != null ? _dss!.ngayTinhToan!.substring(0, 10) : 'Gần nhất'}',
              style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompetencyBreakdown() {
    final kpi = _dss!.tongDiemKpi.clamp(0.0, 5.0);
    final ask = _dss!.tongDiemNangLuc.clamp(0.0, 5.0);
    final total = _dss!.diemDanhGiaChung.clamp(0.0, 5.0);
    final kpiPct = (_weightKpi * 100).round();
    final askPct = (_weightAsk * 100).round();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(
                  Icons.bar_chart_rounded,
                  color: AppTheme.secondary,
                  size: 22,
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Chi Tiết Điểm Thành Phần DSS',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _skillBar(
              'Hiệu suất KPI (Trọng số $kpiPct%)',
              kpi / 5.0,
              '${kpi.toStringAsFixed(2)} / 5.0',
              AppTheme.primary,
            ),
            const SizedBox(height: 12),
            _skillBar(
              'Năng lực ASK (Trọng số $askPct%)',
              ask / 5.0,
              '${ask.toStringAsFixed(2)} / 5.0',
              AppTheme.secondary,
            ),
            const SizedBox(height: 12),
            _skillBar(
              'Điểm tổng hợp DSS (mốc 9-Box: 3.0 / 4.0)',
              total / 5.0,
              '${total.toStringAsFixed(2)} / 5.0',
              AppTheme.success,
            ),
          ],
        ),
      ),
    );
  }

  Widget _skillBar(String title, double percent, String score, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              score,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: percent,
            minHeight: 8,
            backgroundColor: AppTheme.border,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }

  Widget _build9BoxMatrixVisualizer() {
    // 3x3 Grid
    // Y: Potential (High, Med, Low)
    // X: Performance (Low, Med, High)
    final boxes = [
      // Row 1: High Potential
      [
        'Enigma\n(Chưa phát huy)',
        'High Potential\n(Tiềm năng cao)',
        'Star\n(Ngôi sao)',
      ],
      // Row 2: Medium Potential
      [
        'Dilemma\n(Cần cải thiện)',
        'Core Player\n(Trụ cột)',
        'High Performer\n(Hiệu suất cao)',
      ],
      // Row 3: Low Potential
      [
        'Risk\n(Nguy cơ đào thải)',
        'Effective\n(Trung bình)',
        'Solid Professional\n(Chuyên môn tốt)',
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
                  Icons.grid_view_rounded,
                  color: AppTheme.info,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Vị Trí Trên Ma Trận 9-Box',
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
            const SizedBox(height: 4),
            const Text(
              'Trục tung: Tiềm năng (ASK) • Trục hoành: Hiệu suất (KPI)',
              style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
            ),
            const SizedBox(height: 14),

            Table(
              border: TableBorder.all(color: AppTheme.border, width: 1),
              children: boxes.map((row) {
                return TableRow(
                  children: row.map((boxName) {
                    final cleanName = boxName.replaceAll('\n', ' ');
                    final isCurrent = _dss!.viTri9Box.toLowerCase().contains(
                      cleanName.split('(')[0].trim().toLowerCase(),
                    );

                    return Container(
                      height: 64,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.all(4),
                      color: isCurrent
                          ? AppTheme.primary.withValues(alpha: 0.18)
                          : Colors.white,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (isCurrent)
                            const Text(
                              '📍 BẠN Ở ĐÂY',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w900,
                                color: AppTheme.primaryDark,
                              ),
                            ),
                          Text(
                            boxName,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: isCurrent
                                  ? FontWeight.w800
                                  : FontWeight.w500,
                              color: isCurrent
                                  ? AppTheme.primaryDark
                                  : AppTheme.textSecondary,
                            ),
                          ),
                        ],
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
}
