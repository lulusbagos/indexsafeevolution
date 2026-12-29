import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/inspection_hub_model.dart';

class SapReportShareService {
  static Future<pw.MemoryImage?> _loadPdfImage(String? rawPath) async {
    if (rawPath == null || rawPath.trim().isEmpty) return null;
    final path = rawPath.trim();
    try {
      if (path.startsWith('http://') || path.startsWith('https://')) {
        final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
        try {
          final req = await client.getUrl(Uri.parse(path));
          final res = await req.close();
          if (res.statusCode == 200) {
            final bytes = await _readAllBytes(res);
            if (bytes.isNotEmpty) return pw.MemoryImage(bytes);
          }
        } finally {
          client.close(force: true);
        }
      } else {
        final file = File(path);
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          if (bytes.isNotEmpty) return pw.MemoryImage(bytes);
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<Uint8List> _readAllBytes(HttpClientResponse res) async {
    final chunks = <int>[];
    await for (final chunk in res) {
      chunks.addAll(chunk);
    }
    return Uint8List.fromList(chunks);
  }

  static Future<void> _launchWhatsApp(String text) async {
    final encoded = Uri.encodeComponent(text);
    final whatsappUri = Uri.parse('whatsapp://send?text=$encoded');
    try {
      await launchUrl(whatsappUri, mode: LaunchMode.externalApplication);
      return;
    } catch (_) {}

    final webUri = Uri.parse('https://api.whatsapp.com/send?text=$encoded');
    await launchUrl(webUri, mode: LaunchMode.externalApplication);
  }

  static pw.Widget _pdfHeader({
    required String title,
    required String subtitle,
    required String refCode,
    required PdfColor accent,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(14),
      decoration: pw.BoxDecoration(
        color: accent,
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'PT INDEXIM COALINDO',
                  style: pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                    letterSpacing: 1,
                  ),
                ),
                pw.SizedBox(height: 3),
                pw.Text(
                  title,
                  style: pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 15,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  subtitle,
                  style: const pw.TextStyle(color: PdfColors.white, fontSize: 9),
                ),
              ],
            ),
          ),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: pw.BoxDecoration(
              color: PdfColors.white,
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Text(
              refCode,
              style: pw.TextStyle(
                color: accent,
                fontSize: 9.5,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _pdfMetaTable(List<List<String>> rows) {
    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
      columnWidths: const {
        0: pw.FlexColumnWidth(1.3),
        1: pw.FlexColumnWidth(2.7),
      },
      children: rows.map((r) {
        return pw.TableRow(
          children: [
            pw.Container(
              color: PdfColors.grey100,
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: pw.Text(
                r[0],
                style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.blueGrey800),
              ),
            ),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: pw.Text(
                r[1].isEmpty ? '-' : r[1],
                style: const pw.TextStyle(fontSize: 9, color: PdfColors.black),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  static pw.Widget _pdfFooter() {
    final printed = DateFormat('dd MMM yyyy, HH:mm').format(DateTime.now());
    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 16),
      padding: const pw.EdgeInsets.only(top: 8),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: PdfColors.grey300, width: 0.8)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'Indexsafe Evolution • PT Indexim Coalindo OHS System',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
          ),
          pw.Text(
            'Dicetak: $printed WITA',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
          ),
        ],
      ),
    );
  }

  static void _showUnifiedShareModal({
    required BuildContext context,
    required String title,
    required String subtitle,
    required Color accentColor,
    required VoidCallback onWhatsApp,
    required VoidCallback onSharePdf,
    required VoidCallback onPrintPdf,
  }) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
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
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.share_rounded, color: accentColor, size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: accentColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF25D366).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.chat_rounded, color: Color(0xFF25D366)),
                ),
                title: const Text(
                  'Kirim Ringkasan Teks ke WhatsApp',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
                subtitle: const Text(
                  'Format ringkas siap kirim ke grup atau atasan',
                  style: TextStyle(fontSize: 11, color: Colors.grey),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  Navigator.pop(ctx);
                  onWhatsApp();
                },
              ),
              const Divider(),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.picture_as_pdf_rounded, color: accentColor),
                ),
                title: const Text(
                  'Bagikan File PDF Lengkap',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
                subtitle: const Text(
                  'Kirim dokumen PDF resmi via WhatsApp / Email',
                  style: TextStyle(fontSize: 11, color: Colors.grey),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  Navigator.pop(ctx);
                  onSharePdf();
                },
              ),
              const Divider(),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF64748B).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.print_rounded, color: Color(0xFF64748B)),
                ),
                title: const Text(
                  'Cetak / Pratinjau PDF Langsung',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
                subtitle: const Text(
                  'Buka viewer cetak printer atau simpan dokumen',
                  style: TextStyle(fontSize: 11, color: Colors.grey),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  Navigator.pop(ctx);
                  onPrintPdf();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // 1. INSPEKSI K3
  // ===========================================================================
  static String formatInspectionWhatsApp(InspectionReportItem item) {
    final sb = StringBuffer();
    sb.writeln('📋 *LAPORAN INSPEKSI K3*');
    sb.writeln('*PT INDEXIM COALINDO*');
    sb.writeln('----------------------------------------');
    sb.writeln('🆔 *No. Laporan:* ${item.code.isNotEmpty ? item.code : '#INS-${item.id}'}');
    sb.writeln('📌 *Jenis Inspeksi:* ${item.jenisInspeksi}');
    sb.writeln('📅 *Tanggal & Waktu:* ${item.tanggal} • ${item.waktu} WITA');
    sb.writeln('📍 *Area / Lokasi:* ${item.area} • ${item.lokasi}');
    if (item.detilLokasi != null && item.detilLokasi!.trim().isNotEmpty) {
      sb.writeln('🔍 *Lokasi Spesifik:* ${item.detilLokasi}');
    }
    sb.writeln('----------------------------------------');
    sb.writeln('📊 *Kepatuhan (Compliance):* ${item.compliancePercent}%');
    sb.writeln('✅ *Sesuai:* ${item.totalCompliant} | ⚠️ *Temuan:* ${item.totalFindings} | Total: ${item.totalCheckpoints} poin');
    if (item.catatan != null && item.catatan!.trim().isNotEmpty) {
      sb.writeln('📝 *Catatan:* ${item.catatan!.trim()}');
    }
    sb.writeln('----------------------------------------');
    sb.writeln('👤 *Inspektor:* ${item.nama} (${item.nik})');
    if (item.pja != null && item.pja!.trim().isNotEmpty) {
      sb.writeln('👷 *PJA:* ${item.pja} (${item.departemenPja ?? '-'})');
    }
    sb.writeln('----------------------------------------');
    sb.writeln('_Dikirim via Aplikasi Mobile Indexsafe Evolution_');
    return sb.toString();
  }

  static Future<void> shareInspectionToWhatsApp(InspectionReportItem item) =>
      _launchWhatsApp(formatInspectionWhatsApp(item));

  static Future<Uint8List> generateInspectionPdfBytes(InspectionReportItem item) async {
    final pdf = pw.Document();
    final photo = await _loadPdfImage(item.image);
    final ref = item.code.isNotEmpty ? item.code : '#INS-${item.id}';
    final accent = PdfColor.fromHex('#0F766E');

    String scoreLabel(int s) => s == 2 ? 'SESUAI' : (s == 0 ? 'TEMUAN' : 'N/A');

    final evalRows = <List<String>>[];
    int idx = 1;
    item.scores.forEach((k, v) {
      evalRows.add(['$idx', k, scoreLabel(v)]);
      idx++;
    });
    for (final q in item.customQuestions) {
      final label = (q['question'] ?? q['title'] ?? q['label'] ?? 'Pemeriksaan Tambahan').toString();
      final sc = (q['score'] as num?)?.toInt() ?? 1;
      evalRows.add(['$idx', label, scoreLabel(sc)]);
      idx++;
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => [
          _pdfHeader(
            title: 'LAPORAN INSPEKSI K3',
            subtitle: item.jenisInspeksi,
            refCode: ref,
            accent: accent,
          ),
          pw.SizedBox(height: 14),
          _pdfMetaTable([
            ['Tanggal & Waktu', '${item.tanggal} • ${item.waktu} WITA'],
            ['Inspektor / Pelapor', '${item.nama} (${item.nik})'],
            ['Departemen', item.departemen ?? '-'],
            ['Area & Lokasi', '${item.area} • ${item.lokasi}'],
            if (item.detilLokasi != null && item.detilLokasi!.trim().isNotEmpty)
              ['Lokasi Spesifik', item.detilLokasi!],
            if (item.pja != null && item.pja!.trim().isNotEmpty)
              ['PJA / Pengawas', '${item.pja} (${item.departemenPja ?? '-'})'],
            [
              'Skor Kepatuhan',
              '${item.compliancePercent}% (Sesuai: ${item.totalCompliant}, Temuan: ${item.totalFindings}, Total: ${item.totalCheckpoints})',
            ],
            if (item.catatan != null && item.catatan!.trim().isNotEmpty)
              ['Catatan Inspeksi', item.catatan!],
          ]),
          if (evalRows.isNotEmpty) ...[
            pw.SizedBox(height: 14),
            pw.Text(
              'EVALUASI CHECKPOINT K3',
              style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold, color: accent),
            ),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
              headerDecoration: pw.BoxDecoration(color: accent),
              cellStyle: const pw.TextStyle(fontSize: 8.5),
              headers: ['No', 'Item Pemeriksaan', 'Status'],
              data: evalRows,
              columnWidths: const {
                0: pw.FixedColumnWidth(30),
                1: pw.FlexColumnWidth(4),
                2: pw.FixedColumnWidth(75),
              },
            ),
          ],
          if (photo != null) ...[
            pw.SizedBox(height: 14),
            pw.Text(
              'DOKUMENTASI FOTO BUKTI',
              style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold, color: accent),
            ),
            pw.SizedBox(height: 6),
            pw.Container(
              height: 200,
              width: double.infinity,
              decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey300)),
              child: pw.Image(photo, fit: pw.BoxFit.contain),
            ),
          ],
          _pdfFooter(),
        ],
      ),
    );
    return pdf.save();
  }

  static Future<void> shareInspectionPdf(InspectionReportItem item) async {
    final bytes = await generateInspectionPdfBytes(item);
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'Inspeksi_K3_${item.id}_${item.nik}.pdf',
    );
  }

  static Future<void> printInspectionPdf(InspectionReportItem item) async {
    final bytes = await generateInspectionPdfBytes(item);
    await Printing.layoutPdf(
      onLayout: (_) async => bytes,
      name: 'Inspeksi_K3_${item.id}',
    );
  }

  static void showInspectionShareModal(BuildContext context, InspectionReportItem item) {
    _showUnifiedShareModal(
      context: context,
      title: 'Bagikan Laporan Inspeksi',
      subtitle: '${item.jenisInspeksi} • Compliance ${item.compliancePercent}%',
      accentColor: const Color(0xFF0F766E),
      onWhatsApp: () => shareInspectionToWhatsApp(item),
      onSharePdf: () => shareInspectionPdf(item),
      onPrintPdf: () => printInspectionPdf(item),
    );
  }

  // ===========================================================================
  // 2. COACHING K3
  // ===========================================================================
  static List<String> _extractCoachingParticipants(Map<String, dynamic> item) {
    final names = <String>[];
    final raw = item['peserta_json'] ?? item['peserta'];
    dynamic decoded = raw;
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        decoded = jsonDecode(raw);
      } catch (_) {}
    }
    if (decoded is List) {
      for (final p in decoded) {
        if (p is Map) {
          final n = (p['nama_lengkap'] ?? p['nama'] ?? p['name'] ?? p['nik'] ?? '').toString().trim();
          if (n.isNotEmpty) names.add(n);
        } else if (p != null && p.toString().trim().isNotEmpty) {
          names.add(p.toString().trim());
        }
      }
    }
    return names;
  }

  static String formatCoachingWhatsApp(Map<String, dynamic> item) {
    final tema = (item['tema'] ?? item['title'] ?? item['judul'] ?? 'Coaching K3').toString();
    final date = (item['tanggal'] ?? item['date'] ?? '-').toString();
    final time = (item['waktu'] ?? item['time'] ?? '-').toString();
    final coach = (item['nama_coach'] ?? item['nama'] ?? '-').toString();
    final area = (item['area'] ?? '-').toString();
    final lokasi = (item['lokasi'] ?? '-').toString();
    final detil = (item['detil_lokasi'] ?? item['location_detail'] ?? '').toString();
    final komitmen = (item['komitmen'] ?? item['catatan'] ?? '-').toString();
    final feedback = (item['feedback'] ?? item['remark'] ?? '-').toString();
    final participants = _extractCoachingParticipants(item);

    final sb = StringBuffer();
    sb.writeln('🤝 *LAPORAN SAFETY COACHING*');
    sb.writeln('*PT INDEXIM COALINDO*');
    sb.writeln('----------------------------------------');
    sb.writeln('🏷️ *Tema:* $tema');
    sb.writeln('📅 *Waktu:* $date • $time WITA');
    sb.writeln('👤 *Coach / Pembina:* $coach');
    sb.writeln('📍 *Lokasi:* $area • $lokasi${detil.isNotEmpty ? ' ($detil)' : ''}');
    sb.writeln('👥 *Peserta (${participants.length} orang):* ${participants.isEmpty ? '-' : participants.join(', ')}');
    sb.writeln('----------------------------------------');
    sb.writeln('🎯 *Komitmen Bersama:*');
    sb.writeln(komitmen);
    sb.writeln('\n📝 *Catatan & Feedback:*');
    sb.writeln(feedback);
    sb.writeln('----------------------------------------');
    sb.writeln('_Dikirim via Aplikasi Mobile Indexsafe Evolution_');
    return sb.toString();
  }

  static Future<void> shareCoachingToWhatsApp(Map<String, dynamic> item) =>
      _launchWhatsApp(formatCoachingWhatsApp(item));

  static Future<Uint8List> generateCoachingPdfBytes(Map<String, dynamic> item) async {
    final pdf = pw.Document();
    final accent = PdfColor.fromHex('#7C3AED');
    final id = item['sync_id'] ?? item['id'] ?? '0';
    final tema = (item['tema'] ?? item['title'] ?? item['judul'] ?? 'Coaching K3').toString();
    final date = (item['tanggal'] ?? item['date'] ?? '-').toString();
    final time = (item['waktu'] ?? item['time'] ?? '-').toString();
    final coach = (item['nama_coach'] ?? item['nama'] ?? '-').toString();
    final area = (item['area'] ?? '-').toString();
    final lokasi = (item['lokasi'] ?? '-').toString();
    final detil = (item['detil_lokasi'] ?? item['location_detail'] ?? '').toString();
    final komitmen = (item['komitmen'] ?? item['catatan'] ?? '-').toString();
    final feedback = (item['feedback'] ?? item['remark'] ?? '-').toString();
    final participants = _extractCoachingParticipants(item);
    final photo = await _loadPdfImage((item['foto'] ?? item['image'] ?? item['foto_kegiatan'])?.toString());

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => [
          _pdfHeader(
            title: 'LAPORAN SAFETY COACHING',
            subtitle: tema,
            refCode: '#COACH-$id',
            accent: accent,
          ),
          pw.SizedBox(height: 14),
          _pdfMetaTable([
            ['Tema Coaching', tema],
            ['Tanggal & Waktu', '$date • $time WITA'],
            ['Pembina / Coach', coach],
            ['Area & Lokasi', '$area • $lokasi${detil.isNotEmpty ? ' ($detil)' : ''}'],
            ['Komitmen Bersama', komitmen],
            ['Catatan & Feedback', feedback],
          ]),
          pw.SizedBox(height: 14),
          pw.Text(
            'DAFTAR PESERTA COACHING (${participants.length} Orang)',
            style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold, color: accent),
          ),
          pw.SizedBox(height: 6),
          if (participants.isEmpty)
            pw.Text('Tidak ada rincian peserta tercatat.', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600))
          else
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
              headerDecoration: pw.BoxDecoration(color: accent),
              cellStyle: const pw.TextStyle(fontSize: 8.5),
              headers: ['No', 'Nama / NIK Peserta'],
              data: participants.asMap().entries.map((e) => ['${e.key + 1}', e.value]).toList(),
              columnWidths: const {
                0: pw.FixedColumnWidth(32),
                1: pw.FlexColumnWidth(4),
              },
            ),
          if (photo != null) ...[
            pw.SizedBox(height: 14),
            pw.Text(
              'DOKUMENTASI COACHING',
              style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold, color: accent),
            ),
            pw.SizedBox(height: 6),
            pw.Container(
              height: 200,
              width: double.infinity,
              decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey300)),
              child: pw.Image(photo, fit: pw.BoxFit.contain),
            ),
          ],
          _pdfFooter(),
        ],
      ),
    );
    return pdf.save();
  }

  static Future<void> shareCoachingPdf(Map<String, dynamic> item) async {
    final bytes = await generateCoachingPdfBytes(item);
    final id = item['sync_id'] ?? item['id'] ?? '0';
    await Printing.sharePdf(bytes: bytes, filename: 'Coaching_K3_$id.pdf');
  }

  static Future<void> printCoachingPdf(Map<String, dynamic> item) async {
    final bytes = await generateCoachingPdfBytes(item);
    final id = item['sync_id'] ?? item['id'] ?? '0';
    await Printing.layoutPdf(onLayout: (_) async => bytes, name: 'Coaching_K3_$id');
  }

  static void showCoachingShareModal(BuildContext context, Map<String, dynamic> item) {
    final tema = (item['tema'] ?? item['title'] ?? item['judul'] ?? 'Coaching K3').toString();
    _showUnifiedShareModal(
      context: context,
      title: 'Bagikan Laporan Coaching',
      subtitle: tema,
      accentColor: const Color(0xFF7C3AED),
      onWhatsApp: () => shareCoachingToWhatsApp(item),
      onSharePdf: () => shareCoachingPdf(item),
      onPrintPdf: () => printCoachingPdf(item),
    );
  }

  // ===========================================================================
  // 3. SAFETY TALK / BRIEFING K3
  // ===========================================================================
  static String formatSafetyTalkWhatsApp(Map<String, dynamic> item) {
    final judul = (item['judul'] ?? item['title'] ?? 'Safety Talk').toString();
    final date = (item['tanggal'] ?? item['date'] ?? '-').toString();
    final time = (item['waktu'] ?? item['time'] ?? '-').toString();
    final speaker = (item['nama'] ?? '-').toString();
    final nik = (item['nik'] ?? '-').toString();
    final area = (item['area'] ?? '-').toString();
    final lokasi = (item['lokasi'] ?? item['detil_lokasi'] ?? item['location_detail'] ?? '-').toString();
    final remark = (item['keterangan'] ?? item['remark'] ?? '-').toString();

    final sb = StringBuffer();
    sb.writeln('📢 *LAPORAN SAFETY TALK (K3)*');
    sb.writeln('*PT INDEXIM COALINDO*');
    sb.writeln('----------------------------------------');
    sb.writeln('🏷️ *Topik / Judul:* $judul');
    sb.writeln('📅 *Waktu:* $date • $time WITA');
    sb.writeln('👤 *Pemateri:* $speaker ($nik)');
    sb.writeln('📍 *Area / Lokasi:* $area • $lokasi');
    sb.writeln('----------------------------------------');
    sb.writeln('📝 *Notulen & Pembahasan:*');
    sb.writeln(remark.trim().isEmpty ? '-' : remark.trim());
    sb.writeln('----------------------------------------');
    sb.writeln('_Dikirim via Aplikasi Mobile Indexsafe Evolution_');
    return sb.toString();
  }

  static Future<void> shareSafetyTalkToWhatsApp(Map<String, dynamic> item) =>
      _launchWhatsApp(formatSafetyTalkWhatsApp(item));

  static Future<Uint8List> generateSafetyTalkPdfBytes(Map<String, dynamic> item) async {
    final pdf = pw.Document();
    final accent = PdfColor.fromHex('#E11D48');
    final id = item['sync_id'] ?? item['id'] ?? '0';
    final judul = (item['judul'] ?? item['title'] ?? 'Safety Talk').toString();
    final date = (item['tanggal'] ?? item['date'] ?? '-').toString();
    final time = (item['waktu'] ?? item['time'] ?? '-').toString();
    final speaker = (item['nama'] ?? '-').toString();
    final nik = (item['nik'] ?? '-').toString();
    final dept = (item['departemen'] ?? '-').toString();
    final area = (item['area'] ?? '-').toString();
    final lokasi = (item['lokasi'] ?? item['detil_lokasi'] ?? item['location_detail'] ?? '-').toString();
    final remark = (item['keterangan'] ?? item['remark'] ?? '-').toString();

    final fotoDiri = await _loadPdfImage((item['foto_diri'] ?? item['fotoDiri'] ?? item['self_image'])?.toString());
    final fotoKegiatan = await _loadPdfImage((item['foto_kegiatan'] ?? item['fotoKegiatan'] ?? item['event_image'])?.toString());

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => [
          _pdfHeader(
            title: 'LAPORAN SAFETY TALK',
            subtitle: judul,
            refCode: '#ST-$id',
            accent: accent,
          ),
          pw.SizedBox(height: 14),
          _pdfMetaTable([
            ['Topik / Judul', judul],
            ['Tanggal & Waktu', '$date • $time WITA'],
            ['Pemateri / Fasilitator', '$speaker ($nik)'],
            ['Departemen', dept],
            ['Area & Lokasi', '$area • $lokasi'],
            ['Notulen & Pembahasan', remark],
          ]),
          if (fotoDiri != null || fotoKegiatan != null) ...[
            pw.SizedBox(height: 14),
            pw.Text(
              'DOKUMENTASI FOTO LAPANGAN',
              style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold, color: accent),
            ),
            pw.SizedBox(height: 8),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                if (fotoDiri != null)
                  pw.Expanded(
                    child: pw.Column(
                      children: [
                        pw.Container(
                          height: 170,
                          decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey300)),
                          child: pw.Image(fotoDiri, fit: pw.BoxFit.contain),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text('Foto Pemateri', style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
                      ],
                    ),
                  ),
                if (fotoDiri != null && fotoKegiatan != null) pw.SizedBox(width: 10),
                if (fotoKegiatan != null)
                  pw.Expanded(
                    child: pw.Column(
                      children: [
                        pw.Container(
                          height: 170,
                          decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey300)),
                          child: pw.Image(fotoKegiatan, fit: pw.BoxFit.contain),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text('Foto Kegiatan', style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          _pdfFooter(),
        ],
      ),
    );
    return pdf.save();
  }

  static Future<void> shareSafetyTalkPdf(Map<String, dynamic> item) async {
    final bytes = await generateSafetyTalkPdfBytes(item);
    final id = item['sync_id'] ?? item['id'] ?? '0';
    await Printing.sharePdf(bytes: bytes, filename: 'Safety_Talk_$id.pdf');
  }

  static Future<void> printSafetyTalkPdf(Map<String, dynamic> item) async {
    final bytes = await generateSafetyTalkPdfBytes(item);
    final id = item['sync_id'] ?? item['id'] ?? '0';
    await Printing.layoutPdf(onLayout: (_) async => bytes, name: 'Safety_Talk_$id');
  }

  static void showSafetyTalkShareModal(BuildContext context, Map<String, dynamic> item) {
    final judul = (item['judul'] ?? item['title'] ?? 'Safety Talk').toString();
    _showUnifiedShareModal(
      context: context,
      title: 'Bagikan Laporan Safety Talk',
      subtitle: judul,
      accentColor: const Color(0xFFE11D48),
      onWhatsApp: () => shareSafetyTalkToWhatsApp(item),
      onSharePdf: () => shareSafetyTalkPdf(item),
      onPrintPdf: () => printSafetyTalkPdf(item),
    );
  }
}
