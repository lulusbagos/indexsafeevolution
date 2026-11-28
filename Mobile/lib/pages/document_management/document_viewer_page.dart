import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import '../../models/document_model.dart';
import '../../services/document_management_service.dart';
import '../../services/security_check_service.dart';

/// Halaman In-App Document Viewer resmi ONE EV / Indexsafe Evolution.
/// Memungkinkan pengguna melihat dan membaca dokumen PDF langsung di dalam aplikasi
/// sesuai kebijakan keamanan ONE EV:
/// - Hanya bisa melihat (Read-Only)
/// - Proteksi cetak dimatikan (No Print)
/// - Proteksi berbagi dimatikan (No Share)
/// - Proteksi tangkapan layar aktif via Android FLAG_SECURE (No Screenshot & No Screen Recording)
class DocumentViewerPage extends StatefulWidget {
  final DocumentItemModel doc;

  const DocumentViewerPage({super.key, required this.doc});

  @override
  State<DocumentViewerPage> createState() => _DocumentViewerPageState();
}

class _DocumentViewerPageState extends State<DocumentViewerPage> {
  final DocumentManagementService _service = DocumentManagementService.instance;

  bool _isLoading = true;
  String _loadingMessage = 'Menyiapkan berkas dokumen...';
  double _downloadProgress = 0.0;
  String? _errorMessage;

  Uint8List? _pdfBytes;

  bool get _isPdf => widget.doc.fileType.toLowerCase() == 'pdf';

  @override
  void initState() {
    super.initState();
    // 1. Kunci proteksi tangkapan layar & screen recording segera saat membuka dokumen (FLAG_SECURE)
    SecurityCheckService.enableSecureScreen();
    _loadDocument();
  }

  @override
  void dispose() {
    // 2. Kembalikan flag keamanan ke mode normal saat keluar dari penampil dokumen
    SecurityCheckService.disableSecureScreen();
    super.dispose();
  }

  Future<void> _loadDocument() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _downloadProgress = 0.0;
      _loadingMessage = 'Menghubungkan ke repositori aman ONE EV...';
    });

    try {
      // 1. Periksa apakah sudah ada di temporary cache lokal
      if (widget.doc.localPath != null && widget.doc.localPath!.isNotEmpty) {
        final cached = File(widget.doc.localPath!);
        if (await cached.exists() && await cached.length() > 0) {
          if (_isPdf) {
            final bytes = await cached.readAsBytes();
            if (mounted) {
              setState(() {
                _pdfBytes = bytes;
                _isLoading = false;
              });
              return;
            }
          } else {
            if (mounted) setState(() => _isLoading = false);
            return;
          }
        }
      }

      // 2. Unduh stream berkas on-demand ke memory / temporary cache
      final path = await _service.downloadFile(
        widget.doc,
        onProgress: (received, total) {
          if (mounted && total > 0) {
            setState(() {
              _downloadProgress = received / total;
              final recMb = (received / (1024 * 1024)).toStringAsFixed(1);
              final totMb = (total / (1024 * 1024)).toStringAsFixed(1);
              _loadingMessage = 'Memuat dokumen aman... $recMb MB / $totMb MB (${(_downloadProgress * 100).toInt()}%)';
            });
          }
        },
      );

      if (path != null && await File(path).exists()) {
        widget.doc.localPath = path;
        widget.doc.isDownloaded = true;

        if (_isPdf) {
          final bytes = await File(path).readAsBytes();
          if (mounted) {
            setState(() {
              _pdfBytes = bytes;
              _isLoading = false;
            });
          }
        } else {
          if (mounted) {
            setState(() {
              _isLoading = false;
            });
          }
        }
      } else {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _errorMessage = 'Gagal memuat dokumen dari server. Periksa koneksi internet Anda.';
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Terjadi kendala saat membuka dokumen: $e';
        });
      }
    }
  }

  void _showSecurityPolicyDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.shield_rounded, color: Color(0xFFDC2626), size: 22),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Proteksi Dokumen ONE EV',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Sesuai ketentuan dan standar kepatuhan informasi PT Indexim Coalindo:',
              style: TextStyle(fontSize: 12.5, color: Color(0xFF334155), height: 1.4),
            ),
            const SizedBox(height: 12),
            _buildPolicyItem(Icons.visibility_rounded, 'Hanya Baca (Read-Only)', 'Dokumen hanya dapat dibaca langsung di dalam aplikasi.'),
            _buildPolicyItem(Icons.print_disabled_rounded, 'Cetak Dinonaktifkan', 'Fungsi print dan ekspor berkas dinonaktifkan secara ketat.'),
            _buildPolicyItem(Icons.share_outlined, 'Berbagi Berkas Dilarang', 'Dokumen tidak dapat dibagikan keluar tanpa otorisasi.'),
            _buildPolicyItem(Icons.no_photography_rounded, 'Anti-Screenshot Aktif', 'Layar dilindungi perangkat keras (FLAG_SECURE) dari tangkapan layar.'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Mengerti', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF0284C7))),
          ),
        ],
      ),
    );
  }

  Widget _buildPolicyItem(IconData icon, String title, String desc) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: const Color(0xFFDC2626)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                Text(desc, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.doc.title.isNotEmpty ? widget.doc.title : widget.doc.fileName;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 1,
        leading: IconButton(
          icon: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: const Icon(Icons.arrow_back_ios_new_rounded, size: 16, color: Color(0xFF334155)),
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              '${widget.doc.fileType.toUpperCase()} • ${widget.doc.formattedSize} • Dokumen Terproteksi',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade600,
              ),
            ),
          ],
        ),
        actions: [
          // Security Read-Only Pill
          GestureDetector(
            onTap: _showSecurityPolicyDialog,
            behavior: HitTestBehavior.opaque,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_rounded, size: 12, color: Color(0xFFDC2626)),
                  SizedBox(width: 4),
                  Text(
                    'READ-ONLY',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFFDC2626),
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Info Kebijakan Keamanan',
            icon: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Icon(Icons.info_outline_rounded, size: 17, color: Color(0xFF64748B)),
            ),
            onPressed: _showSecurityPolicyDialog,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          // Banner Peringatan Keamanan & Anti-Screenshot
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: const BoxDecoration(
              color: Color(0xFFFFFBEB),
              border: Border(bottom: BorderSide(color: Color(0xFFFDE68A))),
            ),
            child: Row(
              children: [
                const Icon(Icons.security_rounded, size: 15, color: Color(0xFFD97706)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Proteksi Dokumen ONE EV: Hanya baca di aplikasi. Cetak, berbagi, dan tangkapan layar (screenshot) dilarang.',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.amber.shade900,
                      height: 1.25,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 76,
                height: 76,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: const CircularProgressIndicator(
                  strokeWidth: 3,
                  color: Color(0xFF0284C7),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                _loadingMessage,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1E293B),
                ),
              ),
              if (_downloadProgress > 0) ...[
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 220,
                    height: 6,
                    child: LinearProgressIndicator(
                      value: _downloadProgress,
                      backgroundColor: const Color(0xFFE2E8F0),
                      color: const Color(0xFF0284C7),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(
                  color: Color(0xFFFEE2E2),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 32),
              ),
              const SizedBox(height: 16),
              const Text(
                'Gagal Membuka Dokumen',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF1E293B)),
              ),
              const SizedBox(height: 8),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600, height: 1.4),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: _loadDocument,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Coba Lagi'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 0,
                ),
              ),
            ],
          ),
        ),
      );
    }

    // A. Preview Dokumen PDF langsung di dalam aplikasi (Tanpa Print, Tanpa Share, + Watermark)
    if (_isPdf && _pdfBytes != null) {
      return Stack(
        children: [
          PdfPreview(
            build: (format) => _pdfBytes!,
            allowPrinting: false,
            allowSharing: false,
            canChangePageFormat: false,
            canChangeOrientation: false,
            canDebug: false,
            actions: const [],
            pdfFileName: widget.doc.fileName,
            scrollViewDecoration: const BoxDecoration(
              color: Color(0xFFF1F5F9),
            ),
          ),
          // Watermark transparan perlindungan hak cipta & kepatuhan enterprise
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.05,
                child: Center(
                  child: Transform.rotate(
                    angle: -0.42,
                    child: const Text(
                      'PT INDEXIM COALINDO\nONE EV • DOKUMEN RAHASIA\nBACA SAJA - TIDAK UNTUK DISEBARKAN',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        color: Colors.black,
                        letterSpacing: 2.2,
                        height: 1.6,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    // B. Dokumen Non-PDF (DOCX, XLSX)
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFE2E8F0)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: const Icon(Icons.lock_rounded, color: Color(0xFFDC2626), size: 34),
              ),
              const SizedBox(height: 16),
              Text(
                widget.doc.title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'FORMAT ${widget.doc.fileType.toUpperCase()} • READ-ONLY DILINDUNGI',
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFDC2626),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Sesuai kebijakan keamanan ONE EV, berkas ini berstatus READ-ONLY dan dilarang untuk diekspor atau dibuka di aplikasi pihak ketiga guna mencegah kebocoran informasi perusahaan.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600, height: 1.45),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
