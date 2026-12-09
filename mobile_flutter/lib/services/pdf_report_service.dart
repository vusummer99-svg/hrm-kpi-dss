import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/dss_result.dart';
import '../models/nhan_vien.dart';
import 'api_service.dart';

/// Dịch vụ tạo và xem trước/lưu/chia sẻ báo cáo PDF chuẩn A4 tiếng Việt cho toàn bộ vai trò.
class PdfReportService {
  static Future<_PdfAssets> _loadAssets() async {
    final regularData = await rootBundle.load('assets/fonts/arial.ttf');
    final boldData = await rootBundle.load('assets/fonts/arialbd.ttf');
    final regular = pw.Font.ttf(regularData);
    final bold = pw.Font.ttf(boldData);

    pw.MemoryImage? logo;
    try {
      final logoBytes = await rootBundle.load('assets/images/logo.png');
      logo = pw.MemoryImage(logoBytes.buffer.asUint8List());
    } catch (_) {
      logo = null;
    }

    return _PdfAssets(regular: regular, bold: bold, logo: logo);
  }

  static Future<void> _presentPdf(
    BuildContext context,
    String fileName,
    Future<Uint8List> Function() buildBytes, {
    bool saveToExportDir = true,
  }) async {
    try {
      final bytes = await buildBytes();
      if (saveToExportDir) {
        final diskRes = await ApiService().saveExportedPdfToDisk(
          bytes: bytes,
          fileName: fileName,
        );
        if (context.mounted && diskRes['success'] == true) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('✅ Đã xuất PDF tại: ${diskRes['savedPath']}'),
              backgroundColor: Colors.green,
            ),
          );
        }
      }
      if (!context.mounted) return;
      await Printing.layoutPdf(
        name: fileName,
        onLayout: (_) async => bytes,
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Không thể xuất PDF: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  static Future<void> previewExistingPdfBytes(
    BuildContext context, {
    required Uint8List bytes,
    required String fileName,
  }) async {
    await _presentPdf(
      context,
      fileName,
      () async => bytes,
      saveToExportDir: false,
    );
  }

  /// 1. Xuất Phiếu Kết Quả Đánh Giá Cá Nhân (KPI 60% - ASK 40% - 9-Box DSS) - Dành cho mọi vai trò
  static Future<void> exportPersonalDssPdf({
    required BuildContext context,
    required NhanVien user,
    required DssResult dss,
  }) async {
    await _presentPdf(
      context,
      'Phieu_Danh_Gia_DSS_${user.tenDangNhap}.pdf',
      () => buildPersonalDssPdfBytes(user: user, dss: dss),
    );
  }

  static Future<Uint8List> buildPersonalDssPdfBytes({
    required NhanVien user,
    required DssResult dss,
  }) async {
    final assets = await _loadAssets();
    final doc = pw.Document(
      theme: pw.ThemeData.withFont(base: assets.regular, bold: assets.bold),
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 28),
        footer: (ctx) => _buildFooter(assets, ctx),
        build: (ctx) => [
          _buildHeader(
            assets: assets,
            title: 'PHIẾU KẾT QUẢ ĐÁNH GIÁ HIỆU SUẤT & NĂNG LỰC (DSS)',
            subtitle: 'Hệ thống HRM KPI DSS • Mô hình KPI (60%) + ASK (40%) + Ma trận 9-Box',
            exporter: '${user.hoTen} (${user.tenDangNhap})',
          ),
          pw.SizedBox(height: 16),
          _sectionTitle(assets, 'I. THÔNG TIN NHÂN SỰ'),
          pw.SizedBox(height: 6),
          _infoBox(assets, [
            ['Họ và tên', user.hoTen],
            ['Tài khoản / Email', '${user.tenDangNhap} | ${user.email}'],
            ['Thâm niên công tác', user.thamNienHienThi],
            ['Kinh nghiệm', '${user.tongNamKinhNghiem} năm'],
          ]),
          pw.SizedBox(height: 16),
          _sectionTitle(assets, 'II. KẾT QUẢ CHẤM ĐIỂM & XẾP HẠNG NHÂN TÀI'),
          pw.SizedBox(height: 6),
          _buildTable(
            assets: assets,
            headers: ['Thành phần đánh giá', 'Trọng số', 'Điểm số', 'Ghi chú'],
            rows: [
              ['Hiệu suất công việc (KPI)', '60%', '${dss.tongDiemKpi.toStringAsFixed(2)} / 5.0', 'Đã khóa từ máy chấm công'],
              ['Khung năng lực (ASK)', '40%', '${dss.tongDiemNangLuc.toStringAsFixed(2)} / 5.0', 'Kiến thức - Kỹ năng - Thái độ'],
              ['Tổng điểm tổng hợp (DSS)', '100%', '${dss.diemDanhGiaChung.toStringAsFixed(2)} / 5.0', 'S = 0.6 * KPI + 0.4 * ASK'],
            ],
            columnWidths: {
              0: const pw.FlexColumnWidth(2.6),
              1: const pw.FixedColumnWidth(66),
              2: const pw.FixedColumnWidth(82),
              3: const pw.FlexColumnWidth(2.4),
            },
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.center,
              2: pw.Alignment.center,
              3: pw.Alignment.centerLeft,
            },
            boldLastRow: true,
          ),
          pw.SizedBox(height: 14),
          _highlightBox(
            assets: assets,
            title: 'Vị trí Ma trận 9-Box: ${dss.viTri9Box}',
            body: 'Đề xuất chính sách nhân tài (DSS): ${dss.deXuat}',
          ),
          pw.SizedBox(height: 32),
          _buildSignatureRow(assets, user.hoTen),
        ],
      ),
    );
    return doc.save();
  }

  /// 2. Xuất Biên Bản Thẩm Định & Chốt Điểm Cấp Dưới - Dành cho Trưởng phòng / BOD
  static Future<void> exportSubordinateReviewPdf({
    required BuildContext context,
    required Map<String, dynamic> evaluation,
    required NhanVien reviewer,
  }) async {
    final empName = evaluation['hoTen']?.toString() ?? 'Nhân viên';
    await _presentPdf(context, 'Bien_Ban_Tham_Dinh_$empName.pdf', () async {
      final assets = await _loadAssets();
      final doc = pw.Document(
        theme: pw.ThemeData.withFont(base: assets.regular, bold: assets.bold),
      );

      final role = evaluation['chucVu']?.toString() ?? 'Chuyên viên';
      final tenure = evaluation['thamNienChiTiet']?.toString() ?? '--';
      final iotScore = evaluation['iotDisciplineScore']?.toString() ?? '4.8';
      final iotRate = evaluation['iotRate']?.toString() ?? '96.0';
      final dssFinal = evaluation['diemQuanLyChot']?.toString() ?? '--';
      final box9 = evaluation['viTri9Box']?.toString() ?? 'Chưa phân loại';
      final empNote = evaluation['nhanXetTuCham']?.toString() ?? 'Không có';
      final mgrNote = evaluation['nhanXetQuanLy']?.toString() ?? 'Không có';

      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 28),
          footer: (ctx) => _buildFooter(assets, ctx),
          build: (ctx) => [
            _buildHeader(
              assets: assets,
              title: 'BIÊN BẢN THẨM ĐỊNH & CHỐT ĐIỂM ĐÁNH GIÁ (DSS)',
              subtitle: 'Phiếu đánh giá được Quản lý trực tiếp thẩm định độc lập & phê duyệt',
              exporter: '${reviewer.hoTen} (Người thẩm định)',
            ),
            pw.SizedBox(height: 16),
            _sectionTitle(assets, 'I. THÔNG TIN THẨM ĐỊNH'),
            pw.SizedBox(height: 6),
            _infoBox(assets, [
              ['Nhân sự được đánh giá', '$empName ($role)'],
              ['Thâm niên công tác', tenure],
              ['Chuyên cần (Khóa cứng)', '$iotScore / 5.0 (Đúng giờ $iotRate%)'],
              ['Điểm DSS chốt cuối cùng', '$dssFinal / 5.0 | Xếp loại: $box9'],
            ]),
            pw.SizedBox(height: 16),
            _sectionTitle(assets, 'II. NHẬN XÉT & ĐỊNH HƯỚNG'),
            pw.SizedBox(height: 6),
            _noteBox(assets, 'Ý kiến tự đánh giá của nhân viên', empNote),
            pw.SizedBox(height: 10),
            _noteBox(assets, 'Nhận xét & định hướng của Quản lý', mgrNote),
            pw.SizedBox(height: 32),
            _buildSignatureRow(
              assets,
              reviewer.hoTen,
              leftTitle: 'NGƯỜI THẨM ĐỊNH',
            ),
          ],
        ),
      );
      return doc.save();
    });
  }

  /// 3. Xuất Báo Cáo Điều Hành Tổng Hợp BOD (9-Box & Cảnh Báo AI) - Dành cho Giám đốc / Admin
  static Future<void> exportBodExecutivePdf({
    required BuildContext context,
    required NhanVien user,
    required Map<String, dynamic> matrix,
    required List<Map<String, dynamic>> risks,
    required int totalAssessed,
  }) async {
    await _presentPdf(context, 'Bao_Cao_Dieu_Hanh_BOD_DSS.pdf', () async {
      final assets = await _loadAssets();
      final doc = pw.Document(
        theme: pw.ThemeData.withFont(base: assets.regular, bold: assets.bold),
      );

      final matrixRows = matrix.entries.map((e) {
        final emps = (e.value is List) ? (e.value as List) : const [];
        final names = emps
            .map((x) => x is Map ? (x['hoTen']?.toString() ?? '') : x.toString())
            .where((s) => s.isNotEmpty)
            .take(8)
            .join(', ');
        return [
          e.key,
          '${emps.length}',
          names.isEmpty ? 'Chưa có nhân sự' : names,
        ];
      }).toList();

      final riskRows = risks.take(15).map((r) => [
            '#${r['idNhanVien'] ?? '--'}',
            r['hoTen']?.toString() ?? '--',
            '${r['tyLeRuiRo'] ?? '--'}%',
            r['mucDoCanhBao']?.toString() ?? '--',
            r['nguyenNhanChinh']?.toString() ?? '--',
          ]).toList();

      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(28, 26, 28, 28),
          footer: (ctx) => _buildFooter(assets, ctx),
          build: (ctx) => [
            _buildHeader(
              assets: assets,
              title: 'BÁO CÁO ĐIỀU HÀNH NHÂN TÀI & DỰ BÁO RỦI RO AI (BOD)',
              subtitle: 'Tổng số nhân sự đã đánh giá: $totalAssessed • Ma trận 9-Box & Random Forest',
              exporter: user.hoTen,
            ),
            pw.SizedBox(height: 14),
            _sectionTitle(assets, 'I. PHÂN BỔ NHÂN TÀI TRÊN MA TRẬN 9-BOX (DSS)'),
            pw.SizedBox(height: 6),
            _buildTable(
              assets: assets,
              headers: ['Nhóm 9-Box', 'SL', 'Nhân sự tiêu biểu'],
              rows: matrixRows.isEmpty ? [['Chưa có dữ liệu', '0', '--']] : matrixRows,
              columnWidths: {
                0: const pw.FlexColumnWidth(2.0),
                1: const pw.FixedColumnWidth(42),
                2: const pw.FlexColumnWidth(4.0),
              },
              cellAlignments: {
                0: pw.Alignment.centerLeft,
                1: pw.Alignment.center,
                2: pw.Alignment.centerLeft,
              },
            ),
            pw.SizedBox(height: 16),
            _sectionTitle(
              assets,
              'II. CẢNH BÁO NGUY CƠ NGHỈ VIỆC (MÔ HÌNH AI RANDOM FOREST)',
              color: PdfColors.red900,
            ),
            pw.SizedBox(height: 6),
            _buildTable(
              assets: assets,
              headers: ['Mã', 'Họ & Tên', 'Rủi ro', 'Mức độ', 'Nguyên nhân chính'],
              rows: riskRows.isEmpty ? [['--', 'Không có cảnh báo', '--', '--', '--']] : riskRows,
              columnWidths: {
                0: const pw.FixedColumnWidth(38),
                1: const pw.FlexColumnWidth(1.9),
                2: const pw.FixedColumnWidth(50),
                3: const pw.FixedColumnWidth(62),
                4: const pw.FlexColumnWidth(3.0),
              },
              cellAlignments: {
                0: pw.Alignment.center,
                1: pw.Alignment.centerLeft,
                2: pw.Alignment.center,
                3: pw.Alignment.center,
                4: pw.Alignment.centerLeft,
              },
            ),
            pw.SizedBox(height: 28),
            _buildSignatureRow(assets, user.hoTen),
          ],
        ),
      );
      return doc.save();
    });
  }

  /// 4. Xuất Bảng Kê Nhật Ký Chấm Công - Mọi vai trò
  static Future<void> exportIotLogsPdf({
    required BuildContext context,
    required NhanVien user,
    required List<Map<String, dynamic>> logs,
  }) async {
    await _presentPdf(context, 'Nhat_Ky_Cham_Cong.pdf', () async {
      final assets = await _loadAssets();
      final doc = pw.Document(
        theme: pw.ThemeData.withFont(base: assets.regular, bold: assets.bold),
      );

      final rows = logs.take(40).map((l) => [
            l['timestamp']?.toString() ?? '--',
            '#${l['employeeCode'] ?? '--'}',
            l['hoTen']?.toString() ?? '--',
            l['type']?.toString() ?? 'CHECK-IN',
            '${l['temperature'] ?? 26.5}°C / ${l['humidity'] ?? 60}%',
            l['status']?.toString() ?? '--',
          ]).toList();

      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(28, 26, 28, 28),
          footer: (ctx) => _buildFooter(assets, ctx),
          build: (ctx) => [
            _buildHeader(
              assets: assets,
              title: 'BẢNG KÊ NHẬT KÝ CHẤM CÔNG',
              subtitle: 'Dữ liệu đồng bộ tự động từ máy chấm công dùng khóa điểm chuyên cần KPI',
              exporter: user.hoTen,
            ),
            pw.SizedBox(height: 14),
            _sectionTitle(assets, 'CHI TIẾT LƯỢT CHẤM CÔNG (${rows.length} bản ghi)'),
            pw.SizedBox(height: 6),
            _buildTable(
              assets: assets,
              headers: ['Thời gian', 'Mã', 'Họ & Tên', 'Loại', 'Nhiệt/Ẩm', 'Trạng thái'],
              rows: rows.isEmpty ? [['--', '--', 'Chưa có dữ liệu', '--', '--', '--']] : rows,
              columnWidths: {
                0: const pw.FixedColumnWidth(96),
                1: const pw.FixedColumnWidth(40),
                2: const pw.FlexColumnWidth(2.1),
                3: const pw.FixedColumnWidth(66),
                4: const pw.FixedColumnWidth(76),
                5: const pw.FlexColumnWidth(1.5),
              },
              cellAlignments: {
                0: pw.Alignment.center,
                1: pw.Alignment.center,
                2: pw.Alignment.centerLeft,
                3: pw.Alignment.center,
                4: pw.Alignment.center,
                5: pw.Alignment.center,
              },
            ),
            pw.SizedBox(height: 28),
            _buildSignatureRow(assets, user.hoTen),
          ],
        ),
      );
      return doc.save();
    });
  }

  /// 5. Xuất Danh Sách Hồ Sơ Nhân Viên PDF
  static Future<void> exportEmployeesListPdf({
    required BuildContext context,
    required NhanVien user,
    required List<NhanVien> employees,
  }) async {
    await _presentPdf(context, 'Danh_Sach_Nhan_Su_HRM.pdf', () async {
      final assets = await _loadAssets();
      final doc = pw.Document(
        theme: pw.ThemeData.withFont(base: assets.regular, bold: assets.bold),
      );

      final isTruongPhong = user.idVaiTro == 3 ||
          user.tenDangNhap.toLowerCase() == 'truongphong';
      final reportTitle = isTruongPhong
          ? 'DANH SÁCH HỒ SƠ NHÂN VIÊN PHÒNG BAN'
          : 'DANH SÁCH HỒ SƠ NHÂN VIÊN TOÀN CÔNG TY';

      final rows = employees.map((e) {
        final dept = (e.tenPhongBan != null && e.tenPhongBan!.trim().isNotEmpty)
            ? e.tenPhongBan!.trim()
            : e.phongBanLabel;
        final pos = (e.tenChucVu != null && e.tenChucVu!.trim().isNotEmpty)
            ? e.tenChucVu!.trim()
            : 'Chưa cập nhật';
        return [
          '#${e.idNhanVien}',
          '${e.hoTen}\n@${e.tenDangNhap}',
          e.email,
          '$dept\n$pos',
          '${e.gioiTinh ?? "Nam"}, ${e.tuoi ?? 26}t',
          e.thamNienHienThi,
        ];
      }).toList();

      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(26, 26, 26, 28),
          footer: (ctx) => _buildFooter(assets, ctx),
          build: (ctx) => [
            _buildHeader(
              assets: assets,
              title: reportTitle,
              subtitle: 'Tổng số hồ sơ trong báo cáo: ${employees.length} nhân sự',
              exporter: user.hoTen,
            ),
            pw.SizedBox(height: 14),
            _sectionTitle(assets, 'BẢNG TỔNG HỢP HỒ SƠ NHÂN SỰ'),
            pw.SizedBox(height: 6),
            _buildTable(
              assets: assets,
              headers: ['Mã', 'Họ & Tên', 'Email', 'Phòng ban / Chức vụ', 'Giới/Tuổi', 'Thâm niên'],
              rows: rows.isEmpty ? [['--', 'Trống', '--', '--', '--', '--']] : rows,
              columnWidths: {
                0: const pw.FixedColumnWidth(32),
                1: const pw.FlexColumnWidth(1.8),
                2: const pw.FlexColumnWidth(2.0),
                3: const pw.FlexColumnWidth(2.0),
                4: const pw.FixedColumnWidth(54),
                5: const pw.FlexColumnWidth(1.4),
              },
              cellAlignments: {
                0: pw.Alignment.center,
                1: pw.Alignment.centerLeft,
                2: pw.Alignment.centerLeft,
                3: pw.Alignment.centerLeft,
                4: pw.Alignment.center,
                5: pw.Alignment.centerLeft,
              },
            ),
            pw.SizedBox(height: 28),
            _buildSignatureRow(assets, user.hoTen),
          ],
        ),
      );
      return doc.save();
    });
  }

  static final PdfColor _headerTint = PdfColor.fromInt(0xFFE0ECFF);
  static final PdfColor _stripeTint = PdfColor.fromInt(0xFFF8FAFC);
  static final PdfColor _labelTint = PdfColor.fromInt(0xFFF1F5F9);
  static final PdfColor _highlightTint = PdfColor.fromInt(0xFFEFF6FF);

  static pw.Widget _buildHeader({
    required _PdfAssets assets,
    required String title,
    required String subtitle,
    required String exporter,
  }) {
    final now = DateTime.now();
    final timeStr =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    final titleColumn = pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 10),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(font: assets.bold, fontSize: 13.5, color: PdfColors.blue900),
          ),
          pw.SizedBox(height: 3),
          pw.Text(
            subtitle,
            style: pw.TextStyle(font: assets.regular, fontSize: 9.2, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'Người xuất: $exporter   |   Thời gian: $timeStr',
            style: pw.TextStyle(font: assets.regular, fontSize: 8.5, color: PdfColors.grey600),
          ),
        ],
      ),
    );

    // Dùng Table vuông sắc nét (không ClipOval / borderRadius) để giữ nguyên bố cục khi mở bằng PDF viewer & Word.
    return pw.Table(
      tableWidth: pw.TableWidth.max,
      defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
      border: const pw.TableBorder(
        bottom: pw.BorderSide(color: PdfColors.blue900, width: 1.8),
      ),
      columnWidths: assets.logo != null
          ? {
              0: const pw.FixedColumnWidth(56),
              1: const pw.FlexColumnWidth(),
            }
          : {
              0: const pw.FlexColumnWidth(),
            },
      children: [
        pw.TableRow(
          children: [
            if (assets.logo != null)
              pw.Padding(
                padding: const pw.EdgeInsets.only(right: 12, bottom: 10),
                child: pw.Image(assets.logo!, width: 44, height: 44, fit: pw.BoxFit.contain),
              ),
            titleColumn,
          ],
        ),
      ],
    );
  }

  static pw.Widget _sectionTitle(
    _PdfAssets assets,
    String text, {
    PdfColor color = PdfColors.blue900,
  }) {
    return pw.Table(
      tableWidth: pw.TableWidth.max,
      border: pw.TableBorder(
        bottom: pw.BorderSide(color: color, width: 0.9),
      ),
      children: [
        pw.TableRow(
          children: [
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 4),
              child: pw.Text(
                text,
                style: pw.TextStyle(font: assets.bold, fontSize: 11, color: color),
              ),
            ),
          ],
        ),
      ],
    );
  }

  static pw.Widget _infoBox(_PdfAssets assets, List<List<String>> pairs) {
    return pw.Table(
      tableWidth: pw.TableWidth.max,
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.6),
      columnWidths: {
        0: const pw.FixedColumnWidth(165),
        1: const pw.FlexColumnWidth(),
      },
      children: pairs.map((p) {
        return pw.TableRow(
          children: [
            pw.Container(
              color: _labelTint,
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: pw.Text(
                p[0],
                style: pw.TextStyle(font: assets.bold, fontSize: 9.8, color: PdfColors.grey900),
              ),
            ),
            pw.Container(
              color: PdfColors.white,
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: pw.Text(
                p[1],
                style: pw.TextStyle(font: assets.regular, fontSize: 9.8, color: PdfColors.grey900),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  static pw.Widget _highlightBox({
    required _PdfAssets assets,
    required String title,
    required String body,
  }) {
    return pw.Table(
      tableWidth: pw.TableWidth.max,
      border: pw.TableBorder.all(color: PdfColors.blue400, width: 0.8),
      children: [
        pw.TableRow(
          decoration: pw.BoxDecoration(color: _highlightTint),
          children: [
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    title,
                    style: pw.TextStyle(font: assets.bold, fontSize: 11.2, color: PdfColors.blue900),
                  ),
                  pw.SizedBox(height: 5),
                  pw.Text(
                    body,
                    style: pw.TextStyle(font: assets.regular, fontSize: 10, color: PdfColors.grey900),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  static pw.Widget _noteBox(_PdfAssets assets, String label, String content) {
    return pw.Table(
      tableWidth: pw.TableWidth.max,
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.6),
      children: [
        pw.TableRow(
          decoration: pw.BoxDecoration(color: _labelTint),
          children: [
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: pw.Text(
                label,
                style: pw.TextStyle(font: assets.bold, fontSize: 9.8, color: PdfColors.blue900),
              ),
            ),
          ],
        ),
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfColors.white),
          children: [
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: pw.Text(
                content.trim().isEmpty ? 'Không có' : content,
                style: pw.TextStyle(font: assets.regular, fontSize: 9.8, color: PdfColors.grey900),
              ),
            ),
          ],
        ),
      ],
    );
  }

  static pw.Widget _buildTable({
    required _PdfAssets assets,
    required List<String> headers,
    required List<List<String>> rows,
    Map<int, pw.TableColumnWidth>? columnWidths,
    Map<int, pw.AlignmentGeometry>? cellAlignments,
    bool boldLastRow = false,
  }) {
    if (boldLastRow && rows.isNotEmpty) {
      return pw.Table(
        tableWidth: pw.TableWidth.max,
        border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.6),
        columnWidths: columnWidths,
        defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
        children: [
          pw.TableRow(
            decoration: pw.BoxDecoration(color: _headerTint),
            children: List.generate(headers.length, (i) {
              return pw.Container(
                alignment: pw.Alignment.center,
                padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                child: pw.Text(
                  headers[i],
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(font: assets.bold, fontSize: 9.5, color: PdfColors.blue900),
                ),
              );
            }),
          ),
          ...List.generate(rows.length, (rIdx) {
            final row = rows[rIdx];
            final isLast = rIdx == rows.length - 1;
            final bg = isLast
                ? _highlightTint
                : (rIdx.isOdd ? _stripeTint : PdfColors.white);
            return pw.TableRow(
              decoration: pw.BoxDecoration(color: bg),
              children: List.generate(headers.length, (cIdx) {
                final val = cIdx < row.length ? row[cIdx] : '';
                final align = cellAlignments?[cIdx] ?? pw.Alignment.centerLeft;
                return pw.Container(
                  alignment: align,
                  padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                  child: pw.Text(
                    val,
                    style: pw.TextStyle(
                      font: isLast ? assets.bold : assets.regular,
                      fontSize: 9.2,
                      color: isLast ? PdfColors.blue900 : PdfColors.grey900,
                    ),
                  ),
                );
              }),
            );
          }),
        ],
      );
    }

    return pw.TableHelper.fromTextArray(
      tableWidth: pw.TableWidth.max,
      headers: headers,
      data: rows,
      columnWidths: columnWidths,
      headerAlignment: pw.Alignment.center,
      cellAlignments: cellAlignments,
      headerStyle: pw.TextStyle(font: assets.bold, fontSize: 9.2, color: PdfColors.blue900),
      headerDecoration: pw.BoxDecoration(color: _headerTint),
      oddRowDecoration: pw.BoxDecoration(color: _stripeTint),
      cellStyle: pw.TextStyle(font: assets.regular, fontSize: 8.8, color: PdfColors.grey900),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.6),
    );
  }

  static pw.Widget _buildSignatureRow(
    _PdfAssets assets,
    String signerName, {
    String leftTitle = 'NGƯỜI LẬP BÁO CÁO',
    String rightTitle = 'XÁC NHẬN BAN GIÁM ĐỐC / HR',
  }) {
    return pw.Table(
      tableWidth: pw.TableWidth.max,
      border: const pw.TableBorder(),
      columnWidths: {
        0: const pw.FlexColumnWidth(1),
        1: const pw.FlexColumnWidth(1),
      },
      children: [
        pw.TableRow(
          children: [
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 8),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Text(
                    leftTitle,
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(font: assets.bold, fontSize: 9.8, color: PdfColors.grey900),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    '(Ký và ghi rõ họ tên)',
                    style: pw.TextStyle(font: assets.regular, fontSize: 8.5, color: PdfColors.grey600),
                  ),
                  pw.SizedBox(height: 44),
                  pw.Text(
                    signerName,
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(font: assets.bold, fontSize: 9.5, color: PdfColors.grey900),
                  ),
                ],
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 8),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Text(
                    rightTitle,
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(font: assets.bold, fontSize: 9.8, color: PdfColors.grey900),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    '(Ký, đóng dấu và ghi rõ họ tên)',
                    style: pw.TextStyle(font: assets.regular, fontSize: 8.5, color: PdfColors.grey600),
                  ),
                  pw.SizedBox(height: 44),
                  pw.Text(
                    '........................................',
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(font: assets.regular, fontSize: 9, color: PdfColors.grey600),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  static pw.Widget _buildFooter(_PdfAssets assets, pw.Context ctx) {
    return pw.Table(
      tableWidth: pw.TableWidth.max,
      border: const pw.TableBorder(
        top: pw.BorderSide(color: PdfColors.grey300, width: 0.6),
      ),
      columnWidths: {
        0: const pw.FlexColumnWidth(2),
        1: const pw.FlexColumnWidth(1),
      },
      children: [
        pw.TableRow(
          children: [
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 5),
              child: pw.Text(
                'Hệ thống HRM KPI DSS • Biểu mẫu xuất tự động',
                style: pw.TextStyle(font: assets.regular, fontSize: 8, color: PdfColors.grey600),
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 5),
              child: pw.Align(
                alignment: pw.Alignment.centerRight,
                child: pw.Text(
                  'Trang ${ctx.pageNumber} / ${ctx.pagesCount}',
                  style: pw.TextStyle(font: assets.regular, fontSize: 8, color: PdfColors.grey600),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PdfAssets {
  final pw.Font regular;
  final pw.Font bold;
  final pw.MemoryImage? logo;

  _PdfAssets({required this.regular, required this.bold, required this.logo});
}
