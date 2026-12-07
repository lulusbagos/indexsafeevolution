import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'api.dart';
import 'preference.dart';

class ViolationReceiptPdfService {
  static String _pick(Map<String, dynamic> data, List<String> keys,
      {String fallback = '-'}) {
    for (final k in keys) {
      final v = data[k]?.toString().trim() ?? '';
      if (v.isNotEmpty && v != 'null') return v;
    }
    return fallback;
  }

  static Future<pw.MemoryImage?> _loadEvidencePhoto(
      Map<String, dynamic> data) async {
    final localPath = _pick(data, ['photoPath', 'photo_path'], fallback: '');
    if (localPath.isNotEmpty) {
      final f = File(localPath);
      if (await f.exists()) {
        try {
          final bytes = await f.readAsBytes();
          if (bytes.isNotEmpty) return pw.MemoryImage(bytes);
        } catch (_) {}
      }
    }

    final rawUrl = _pick(data, ['photo_url', 'photoUrl'], fallback: '');
    if (rawUrl.isNotEmpty) {
      try {
        final api = ApiService();
        final fullUrl = api.resolveImageUrl(rawUrl);
        if (fullUrl.isNotEmpty) {
          final resp = await api.dio.get<List<int>>(
            fullUrl,
            options: Options(
              responseType: ResponseType.bytes,
              receiveTimeout: const Duration(seconds: 8),
              sendTimeout: const Duration(seconds: 8),
            ),
          );
          if (resp.data != null && resp.data!.isNotEmpty) {
            return pw.MemoryImage(Uint8List.fromList(resp.data!));
          }
        }
      } catch (_) {}
    }
    return null;
  }

  static Future<String> create(Map<String, dynamic> data,
      {bool isOfflineQueue = false}) async {
    final doc = pw.Document();
    final now = DateTime.now();
    final idStr = _pick(data, ['id', 'violation_id'], fallback: '');
    final reference = idStr.isNotEmpty
        ? 'PLG-${idStr.padLeft(5, '0')}'
        : 'PLG-${now.millisecondsSinceEpoch.toString().substring(5)}';
    final activeProfile = PreferenceService.getProfile();
    final enforcerName = _pick(
      data,
      ['reported_by_name', 'enforcerName'],
      fallback: activeProfile?.namaLengkap ?? 'Petugas K3',
    );
    final enforcerNik = _pick(
      data,
      ['reported_by_nik', 'enforcerNik'],
      fallback: activeProfile?.noNik ?? '-',
    ).split('|').first.trim();
    final enforcerPosition = _pick(
      data,
      ['enforcerPosition'],
      fallback: activeProfile?.jabatan ?? activeProfile?.posisi ?? '-',
    );

    final statusRaw = isOfflineQueue
        ? 'OFFLINE'
        : _pick(data, ['status'], fallback: 'PENDING').toUpperCase();
    final totalApp = int.tryParse('${data['total_approvers'] ?? 0}') ?? 0;
    final approvedCount = int.tryParse('${data['approved_count'] ?? 0}') ?? 0;
    final rejectionReason =
        _pick(data, ['rejection_reason'], fallback: '');
    final approvers = (data['approvers'] is List)
        ? (data['approvers'] as List).whereType<Map>().toList()
        : <Map>[];

    final mbsLogo = pw.MemoryImage(
      (await rootBundle.load('assets/images/logo_mbs_pdf.png'))
          .buffer
          .asUint8List(),
    );
    final indeximLogo = pw.MemoryImage(
      (await rootBundle.load('assets/images/logo_indexim_pdf.png'))
          .buffer
          .asUint8List(),
    );
    final evidenceImage = await _loadEvidencePhoto(data);

    final createdAt = _pick(
      data,
      ['created_at', 'createdAt'],
      fallback:
          '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} '
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} WITA',
    );

    final lat = data['latitude'];
    final lng = data['longitude'];
    final gpsText = (lat != null && lng != null)
        ? '${double.tryParse('$lat')?.toStringAsFixed(6) ?? lat}, ${double.tryParse('$lng')?.toStringAsFixed(6) ?? lng}'
        : '';

    final rows = <List<String>>[
      ['Nomor dokumen', reference],
      ['Waktu dibuat', createdAt],
      ['Pelapor / Penindak', '$enforcerName ($enforcerNik)'],
      ['Jabatan penindak', enforcerPosition],
      [
        'Karyawan',
        '${_pick(data, ['violator_name', 'violatorName'])} (${_pick(data, ['violator_nik', 'violatorNik'])})'
      ],
      ['Perusahaan', _pick(data, ['violator_company', 'violatorCompany'])],
      [
        'Departemen',
        _pick(data, ['violator_department', 'violatorDepartment'])
      ],
      ['Mine Permit', _pick(data, ['permit_number', 'permitNumber'])],
      [
        'Jenis pelanggaran',
        _pick(data, ['kriteriaNama', 'violation_type', 'violationType'])
      ],
      [
        'Tingkat sanksi',
        _pick(data, ['jenisPelanggaranNama', 'severity'])
      ],
      [
        'Lokasi kejadian',
        _pick(data, ['violation_location', 'violationLocation'],
            fallback: 'Area Tambang')
      ],
      if (gpsText.isNotEmpty) ['Koordinat GPS', gpsText],
      [
        'Uraian kejadian',
        _pick(data, ['violation_description', 'violationDescription'])
      ],
      ['Tindakan awal', _pick(data, ['action_taken', 'actionTaken'])],
    ];

    PdfColor bannerBg;
    PdfColor bannerBorder;
    PdfColor bannerAccent;
    String bannerTitle;
    String bannerSubtitle;

    if (statusRaw == 'APPROVED') {
      bannerBg = PdfColor.fromInt(0xFFECFDF5);
      bannerBorder = PdfColor.fromInt(0xFF6EE7B7);
      bannerAccent = PdfColor.fromInt(0xFF059669);
      bannerTitle = 'DISETUJUI PJA • RESMI TERCATAT DI SISTEM';
      bannerSubtitle =
          'Seluruh PJA / Pengawas Lapangan telah menyetujui laporan pelanggaran ini.';
    } else if (statusRaw == 'REJECTED') {
      bannerBg = PdfColor.fromInt(0xFFFEF2F2);
      bannerBorder = PdfColor.fromInt(0xFFFCA5A5);
      bannerAccent = PdfColor.fromInt(0xFFDC2626);
      bannerTitle = 'DITOLAK OLEH PJA';
      bannerSubtitle = rejectionReason.isNotEmpty
          ? 'Alasan: $rejectionReason'
          : 'Laporan pelanggaran ini ditolak oleh PJA.';
    } else if (statusRaw == 'OFFLINE') {
      bannerBg = PdfColor.fromInt(0xFFEAF7F2);
      bannerBorder = PdfColor.fromInt(0xFF9CD8C4);
      bannerAccent = PdfColor.fromInt(0xFF0E8B6A);
      bannerTitle = 'LAPORAN TERSIMPAN DI PERANGKAT';
      bannerSubtitle =
          'Bukti ini dibuat saat laporan belum tersinkron ke server. Data akan dikirim otomatis saat koneksi tersedia.';
    } else {
      bannerBg = PdfColor.fromInt(0xFFFFFBEB);
      bannerBorder = PdfColor.fromInt(0xFFFCD34D);
      bannerAccent = PdfColor.fromInt(0xFFD97706);
      bannerTitle = totalApp > 0
          ? 'MENUNGGU PERSETUJUAN PJA ($approvedCount/$totalApp)'
          : 'MENUNGGU PERSETUJUAN PJA';
      bannerSubtitle =
          'Laporan sudah tercatat dan diteruskan ke PJA. Bukti PDF ini sah dibagikan sebelum maupun sesudah persetujuan PJA.';
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(34, 28, 34, 30),
        header: (_) => pw.Column(
          children: [
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.SizedBox(
                  width: 52,
                  height: 58,
                  child: pw.Image(mbsLogo, fit: pw.BoxFit.contain),
                ),
                pw.Expanded(
                  child: pw.Column(
                    children: [
                      pw.Text('BUKTI PENCATATAN PELANGGARAN K3',
                          textAlign: pw.TextAlign.center,
                          style: pw.TextStyle(
                            fontSize: 15,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColor.fromInt(0xFF102A43),
                          )),
                      pw.SizedBox(height: 3),
                      pw.Text('PT Indexim Coalindo • MBS Safety Compliance',
                          style: pw.TextStyle(
                            fontSize: 8.5,
                            color: PdfColor.fromInt(0xFF527184),
                          )),
                    ],
                  ),
                ),
                pw.SizedBox(
                  width: 106,
                  height: 42,
                  child: pw.Image(indeximLogo, fit: pw.BoxFit.contain),
                ),
              ],
            ),
            pw.SizedBox(height: 11),
            pw.Container(height: 3, color: PdfColor.fromInt(0xFF0E8B6A)),
            pw.SizedBox(height: 14),
          ],
        ),
        footer: (context) => pw.Container(
          padding: const pw.EdgeInsets.only(top: 10),
          decoration: const pw.BoxDecoration(
            border: pw.Border(top: pw.BorderSide(color: PdfColors.blueGrey100)),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('Dokumen resmi • Indexsafe Evolution',
                  style: const pw.TextStyle(
                      fontSize: 7.5, color: PdfColors.blueGrey600)),
              pw.Text(
                  'Halaman ${context.pageNumber} dari ${context.pagesCount}',
                  style: const pw.TextStyle(
                      fontSize: 7.5, color: PdfColors.blueGrey600)),
            ],
          ),
        ),
        build: (_) => [
          pw.Container(
            width: double.infinity,
            padding:
                const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: pw.BoxDecoration(
              color: bannerBg,
              borderRadius: pw.BorderRadius.circular(7),
              border: pw.Border.all(color: bannerBorder),
            ),
            child: pw.Row(
              children: [
                pw.Container(
                  width: 24,
                  height: 24,
                  alignment: pw.Alignment.center,
                  decoration: pw.BoxDecoration(
                    color: bannerAccent,
                    shape: pw.BoxShape.circle,
                  ),
                  child: pw.Text(
                      statusRaw == 'APPROVED'
                          ? 'V'
                          : (statusRaw == 'REJECTED' ? 'X' : '!'),
                      style: pw.TextStyle(
                          color: PdfColors.white,
                          fontSize: 13,
                          fontWeight: pw.FontWeight.bold)),
                ),
                pw.SizedBox(width: 10),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(bannerTitle,
                          style: pw.TextStyle(
                              fontSize: 9,
                              color: bannerAccent,
                              fontWeight: pw.FontWeight.bold)),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        bannerSubtitle,
                        style: const pw.TextStyle(
                            fontSize: 8.5, color: PdfColors.blueGrey700),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 16),
          pw.Text('RINGKASAN PELANGGARAN',
              style: pw.TextStyle(
                  fontSize: 10,
                  color: PdfColor.fromInt(0xFF0E8B6A),
                  fontWeight: pw.FontWeight.bold,
                  letterSpacing: 0.8)),
          pw.SizedBox(height: 7),
          pw.Table.fromTextArray(
            headers: const ['Rincian', 'Informasi'],
            data: rows,
            headerStyle: pw.TextStyle(
              fontSize: 8.5,
              color: PdfColors.white,
              fontWeight: pw.FontWeight.bold,
            ),
            headerDecoration:
                pw.BoxDecoration(color: PdfColor.fromInt(0xFF102A43)),
            cellStyle:
                const pw.TextStyle(fontSize: 8.8, color: PdfColors.blueGrey800),
            cellPadding:
                const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6.5),
            cellAlignment: pw.Alignment.centerLeft,
            oddRowDecoration:
                const pw.BoxDecoration(color: PdfColors.blueGrey50),
            border: pw.TableBorder.all(color: PdfColors.blueGrey100, width: .6),
            columnWidths: {0: const pw.FixedColumnWidth(118)},
          ),
          if (approvers.isNotEmpty) ...[
            pw.SizedBox(height: 16),
            pw.Text('STATUS PERSETUJUAN PJA LAPANGAN',
                style: pw.TextStyle(
                    fontSize: 10,
                    color: PdfColor.fromInt(0xFF0E8B6A),
                    fontWeight: pw.FontWeight.bold,
                    letterSpacing: 0.8)),
            pw.SizedBox(height: 7),
            pw.Table.fromTextArray(
              headers: const ['Nama PJA', 'NIK', 'Status', 'Waktu / Catatan'],
              data: approvers.map((app) {
                final st =
                    (app['status'] ?? 'PENDING').toString().toUpperCase();
                final stLabel = st == 'APPROVED'
                    ? 'Disetujui'
                    : (st == 'REJECTED' ? 'Ditolak' : 'Menunggu');
                final note = (app['notes'] ?? '').toString().trim();
                final at = (app['action_at'] ?? '').toString().trim();
                final info = [if (at.isNotEmpty) at, if (note.isNotEmpty) note]
                    .join(' • ');
                return [
                  (app['approver_name'] ?? app['nama'] ?? 'PJA').toString(),
                  (app['approver_nik'] ?? app['nik'] ?? '-').toString(),
                  stLabel,
                  info.isEmpty ? '-' : info,
                ];
              }).toList(),
              headerStyle: pw.TextStyle(
                fontSize: 8.5,
                color: PdfColors.white,
                fontWeight: pw.FontWeight.bold,
              ),
              headerDecoration:
                  pw.BoxDecoration(color: PdfColor.fromInt(0xFF102A43)),
              cellStyle: const pw.TextStyle(
                  fontSize: 8.5, color: PdfColors.blueGrey800),
              cellPadding:
                  const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              border:
                  pw.TableBorder.all(color: PdfColors.blueGrey100, width: .6),
            ),
          ],
          if (evidenceImage != null) ...[
            pw.SizedBox(height: 16),
            pw.Text('FOTO BUKTI PELANGGARAN',
                style: pw.TextStyle(
                    fontSize: 10,
                    color: PdfColor.fromInt(0xFF0E8B6A),
                    fontWeight: pw.FontWeight.bold,
                    letterSpacing: 0.8)),
            pw.SizedBox(height: 8),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                border:
                    pw.Border.all(color: PdfColors.blueGrey200, width: 0.8),
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Container(
                    height: 240,
                    child: pw.Image(evidenceImage, fit: pw.BoxFit.contain),
                  ),
                  pw.SizedBox(height: 5),
                  pw.Text(
                    'Dokumentasi Bukti Pelanggaran • $reference',
                    style: const pw.TextStyle(
                        fontSize: 8, color: PdfColors.blueGrey600),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
    final dir = await getApplicationDocumentsDirectory();
    final folder = Directory('${dir.path}/violation_receipts');
    if (!await folder.exists()) await folder.create(recursive: true);
    final file = File('${folder.path}/$reference.pdf');
    await file.writeAsBytes(await doc.save(), flush: true);
    return file.path;
  }

  static Future<void> createAndShare(Map<String, dynamic> data,
      {bool isOfflineQueue = false}) async {
    final path = await create(data, isOfflineQueue: isOfflineQueue);
    await share(path);
  }

  static Future<void> share(String path) async {
    final file = File(path);
    if (!await file.exists()) return;
    await Printing.sharePdf(
      bytes: await file.readAsBytes(),
      filename: file.uri.pathSegments.last,
    );
  }
}
