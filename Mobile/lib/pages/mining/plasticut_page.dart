import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../services/plasticut_service.dart';
import '../../services/preference.dart';
import 'plasticut_3r_page.dart';
import 'plasticut_p2h_gpm16_page.dart';

const Color _kEmerald = Color(0xFF059669);
const Color _kTeal = Color(0xFF0D9488);
const Color _kNavy = Color(0xFF0F172A);
const Color _kSky = Color(0xFF0284C7);
const Color _kAmber = Color(0xFFD97706);

class PlasticutPage extends StatefulWidget {
  const PlasticutPage({super.key});

  @override
  State<PlasticutPage> createState() => _PlasticutPageState();
}

class _PlasticutPageState extends State<PlasticutPage> {
  PlasticutMasterBundle _masters = PlasticutMasterBundle.fallback();
  bool _loading = true;

  List<PlasticutLaporanRecord> _laporanList = [];
  List<PlasticutLogBokRecord> _logBokList = [];
  List<PlasticutPickupRecord> _pickupList = [];
  List<PlasticutPirolisisRecord> _pirolisisList = [];
  List<Plasticut3RRecord> _threeRList = [];
  List<PlasticutP2hGpm16Record> _p2hList = [];

  int _selectedMonth = DateTime.now().month;
  int _selectedYear = DateTime.now().year;
  String _selectedCompanyFilter = '';

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    final results = await Future.wait([
      PlasticutService.fetchMasters(),
      PlasticutService.fetchLaporan(),
      PlasticutService.fetchLogBok(
        month: _selectedMonth,
        year: _selectedYear,
        perusahaan: _selectedCompanyFilter,
      ),
      PlasticutService.fetchPickup(month: _selectedMonth, year: _selectedYear),
      PlasticutService.fetchPirolisis(month: _selectedMonth, year: _selectedYear),
      PlasticutService.fetch3R(month: _selectedMonth, year: _selectedYear),
      PlasticutService.fetchP2hGpm16(month: _selectedMonth, year: _selectedYear),
    ]);
    if (!mounted) return;
    setState(() {
      _masters = results[0] as PlasticutMasterBundle;
      _laporanList = results[1] as List<PlasticutLaporanRecord>;
      _logBokList = results[2] as List<PlasticutLogBokRecord>;
      _pickupList = results[3] as List<PlasticutPickupRecord>;
      _pirolisisList = results[4] as List<PlasticutPirolisisRecord>;
      _threeRList = results[5] as List<Plasticut3RRecord>;
      _p2hList = results[6] as List<PlasticutP2hGpm16Record>;
      _loading = false;
    });
  }

  void _openSubPage(String title, String subtitle, Color accent, Widget child) {
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => Scaffold(
              backgroundColor: const Color(0xFFF8FAFC),
              appBar: AppBar(
                backgroundColor: Colors.white,
                elevation: 0,
                scrolledUnderElevation: 1,
                leading: IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: _kNavy),
                  onPressed: () => Navigator.of(context).pop(),
                ),
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _kNavy)),
                    Text(subtitle, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: accent, letterSpacing: 0.4)),
                  ],
                ),
                bottom: const PreferredSize(
                  preferredSize: Size.fromHeight(1),
                  child: Divider(height: 1, color: Color(0xFFE2E8F0)),
                ),
              ),
              body: child,
            ),
          ),
        )
        .then((_) => _loadAll());
  }

  @override
  Widget build(BuildContext context) {
    final menuItems = [
      (
        title: 'Aksi Lingkungan',
        subtitle: 'Formulir pengurangan plastik & dokumentasi',
        badge: '${_laporanList.length} Laporan',
        icon: Icons.eco_rounded,
        color: _kEmerald,
        onTap: () => _openSubPage(
          'Aksi Lingkungan',
          'FORMULIR PENGURANGAN PLASTIK',
          _kEmerald,
          _AksiLingkunganTab(masters: _masters, onSaved: _loadAll),
        ),
      ),
      (
        title: 'Logbook Sampah (BOK)',
        subtitle: 'Timbulan & pengangkutan sampah harian',
        badge: '${_logBokList.length} Data',
        icon: Icons.delete_sweep_rounded,
        color: _kTeal,
        onTap: () => _openSubPage(
          'Logbook Sampah (BOK)',
          'TIMBULAN & PENGANGKUTAN HARIAN',
          _kTeal,
          _InputHarianTab(masters: _masters, onSaved: _loadAll, initialMode: 0, lockedMode: true),
        ),
      ),
      (
        title: 'Titik Pengambilan Sampah',
        subtitle: 'Monitoring pickup area operasional',
        badge: '${_pickupList.length} Titik',
        icon: Icons.local_shipping_rounded,
        color: _kSky,
        onTap: () => _openSubPage(
          'Titik Pengambilan Sampah',
          'MATRIX PENGAMBILAN AREA',
          _kSky,
          _InputHarianTab(masters: _masters, onSaved: _loadAll, initialMode: 2, lockedMode: true),
        ),
      ),
      (
        title: 'Pirolisis BBM & Residu',
        subtitle: 'HDPE, LDPE, PP, PS, Other, BBM, Air & Karbon',
        badge: '${_pirolisisList.length} Batch',
        icon: Icons.local_fire_department_rounded,
        color: _kAmber,
        onTap: () => _openSubPage(
          'Pirolisis BBM & Residu',
          'DATABASE PENGOLAHAN PLASTIK BBM',
          _kAmber,
          _InputHarianTab(masters: _masters, onSaved: _loadAll, initialMode: 1, lockedMode: true),
        ),
      ),
      (
        title: 'Pemanfaatan Sampah 3R',
        subtitle: 'FM-01-ENV-51.049 • Reduce, Reuse, Recycle',
        badge: '${_threeRList.length} Form',
        icon: Icons.recycling_rounded,
        color: const Color(0xFF16A34A),
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const Plasticut3RPage()))
            .then((_) => _loadAll()),
      ),
      (
        title: 'P2H & Monitoring GPM 16',
        subtitle: 'FM-01-ENV-51.058 • Mesin Pirolisis Grade 1',
        badge: '${_p2hList.length} Inspeksi',
        icon: Icons.fact_check_rounded,
        color: const Color(0xFF0284C7),
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const PlasticutP2hGpm16Page()))
            .then((_) => _loadAll()),
      ),
      (
        title: 'Report Analisa & Rekap',
        subtitle: 'Rekapitulasi neraca, BOK, Pirolisis & PDF',
        badge: 'Analitik',
        icon: Icons.analytics_rounded,
        color: const Color(0xFF4F46E5),
        onTap: () => _openSubPage(
          'Report Analisa & Rekap',
          'DASHBOARD & EKSPOR DATA',
          const Color(0xFF4F46E5),
          _ReportAnalisaTab(
            masters: _masters,
            month: _selectedMonth,
            year: _selectedYear,
            companyFilter: _selectedCompanyFilter,
            laporanList: _laporanList,
            logBokList: _logBokList,
            pickupList: _pickupList,
            pirolisisList: _pirolisisList,
            onFilterChanged: (m, y, c) {
              setState(() {
                _selectedMonth = m;
                _selectedYear = y;
                _selectedCompanyFilter = c;
              });
              _loadAll();
            },
            onRefresh: _loadAll,
          ),
        ),
      ),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 1,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: _kNavy),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Plasticut & Pengelolaan Sampah',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: _kNavy),
            ),
            Text(
              'X-MINE ENVIRO • BOK, 3R & PIROLISIS',
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: _kTeal),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Muat Ulang',
            icon: const Icon(Icons.refresh_rounded, color: _kNavy),
            onPressed: _loadAll,
          ),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: Color(0xFFE2E8F0)),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _kTeal))
          : RefreshIndicator(
              onRefresh: _loadAll,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                children: [
                  Builder(builder: (_) {
                    final totalKg = _logBokList.fold<double>(0, (s, e) => s + e.totalSampahKg);
                    final totalBbm = _pirolisisList.fold<double>(0, (s, e) => s + e.hasilTotalLiter);
                    final totalAkt = _laporanList.length + _logBokList.length + _pickupList.length + _pirolisisList.length + _threeRList.length + _p2hList.length;
                    return Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                        boxShadow: const [
                          BoxShadow(color: Color(0x0A0F172A), blurRadius: 16, offset: Offset(0, 6)),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(13),
                                  gradient: const LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [_kEmerald, _kTeal],
                                  ),
                                ),
                                child: const Icon(Icons.eco_rounded, color: Colors.white, size: 22),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Ringkasan Pengelolaan Sampah',
                                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _kNavy),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      DateFormat('MMMM yyyy').format(DateTime(_selectedYear, _selectedMonth)),
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFECFDF5),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '$totalAkt Entri',
                                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: _kEmerald),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: const Color(0xFFE2E8F0)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('Sampah BOK', style: TextStyle(fontSize: 10, color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
                                      const SizedBox(height: 2),
                                      Text('${totalKg.toStringAsFixed(1)} Kg', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: _kTeal)),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: const Color(0xFFE2E8F0)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('Hasil BBM', style: TextStyle(fontSize: 10, color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
                                      const SizedBox(height: 2),
                                      Text('${totalBbm.toStringAsFixed(1)} L', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: _kAmber)),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: const Color(0xFFE2E8F0)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('P2H & 3R', style: TextStyle(fontSize: 10, color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
                                      const SizedBox(height: 2),
                                      Text('${_p2hList.length + _threeRList.length} Form', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: _kSky)),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }),
                  const SizedBox(height: 18),
                  const Padding(
                    padding: EdgeInsets.only(left: 2, bottom: 12),
                    child: Text(
                      'Modul Operasional & Input',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _kNavy),
                    ),
                  ),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 18,
                      childAspectRatio: 0.86,
                    ),
                    itemCount: 6,
                    itemBuilder: (context, idx) {
                      final m = menuItems[idx];
                      final countNum = int.tryParse(m.badge.split(' ').first) ?? 0;
                      return InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: m.onTap,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.start,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Container(
                                  width: 70,
                                  height: 70,
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.white,
                                    border: Border.all(color: const Color(0xFFE2E8F0)),
                                    boxShadow: [
                                      BoxShadow(
                                        color: m.color.withValues(alpha: 0.14),
                                        blurRadius: 14,
                                        offset: const Offset(0, 6),
                                      ),
                                    ],
                                  ),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          m.color.withValues(alpha: 0.85),
                                          m.color,
                                        ],
                                      ),
                                    ),
                                    child: Icon(m.icon, color: Colors.white, size: 26),
                                  ),
                                ),
                                if (countNum > 0)
                                  Positioned(
                                    top: -2,
                                    right: -4,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: _kNavy,
                                        borderRadius: BorderRadius.circular(999),
                                        border: Border.all(color: Colors.white, width: 1.5),
                                      ),
                                      child: Text(
                                        '$countNum',
                                        style: const TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              m.title,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: _kNavy,
                                height: 1.2,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 18),
                  const Padding(
                    padding: EdgeInsets.only(left: 2, bottom: 10),
                    child: Text(
                      'Analitik & Pelaporan',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _kNavy),
                    ),
                  ),
                  Builder(builder: (_) {
                    final r = menuItems.last;
                    return Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: r.onTap,
                        child: Ink(
                          padding: const EdgeInsets.all(15),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFFFFFFFF), Color(0xFFEEF2FF)],
                            ),
                            border: Border.all(color: const Color(0xFFC7D2FE)),
                            boxShadow: const [
                              BoxShadow(color: Color(0x0A4F46E5), blurRadius: 12, offset: Offset(0, 4)),
                            ],
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(
                                    colors: [Color(0xFF6366F1), Color(0xFF4F46E5)],
                                  ),
                                ),
                                child: Icon(r.icon, color: Colors.white, size: 22),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(r.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _kNavy)),
                                    const SizedBox(height: 2),
                                    Text(r.subtitle, style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF4F46E5),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Text('Buka', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Colors.white)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
    );
  }
}

// ============================================================================
// TAB 1: FORMULIR AKSI LINGKUNGAN (EXACT WEB STANDARD)
// ============================================================================

class _KegiatanRow {
  final TextEditingController namaCtrl = TextEditingController();
  final TextEditingController awalCtrl = TextEditingController();
  final TextEditingController kurangiCtrl = TextEditingController();
  final TextEditingController caraCtrl = TextEditingController();

  void dispose() {
    namaCtrl.dispose();
    awalCtrl.dispose();
    kurangiCtrl.dispose();
    caraCtrl.dispose();
  }
}

class _AksiLingkunganTab extends StatefulWidget {
  final PlasticutMasterBundle masters;
  final VoidCallback onSaved;

  const _AksiLingkunganTab({required this.masters, required this.onSaved});

  @override
  State<_AksiLingkunganTab> createState() => _AksiLingkunganTabState();
}

class _AksiLingkunganTabState extends State<_AksiLingkunganTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final _organisasiCtrl = TextEditingController();
  final _deptCtrl = TextEditingController();
  final _lokasiCtrl = TextEditingController();
  DateTime _periodeDate = DateTime.now();
  DateTime _targetDate = DateTime.now().add(const Duration(days: 30));

  final List<_KegiatanRow> _kegiatanRows = [_KegiatanRow()];

  final _altJenisCtrl = TextEditingController();
  final _altSebCtrl = TextEditingController();
  final _altSesCtrl = TextEditingController();

  final _kumpulKgCtrl = TextEditingController();
  final _sumberSampahCtrl = TextEditingController();
  final _jenisPlastikCtrl = TextEditingController();
  final _caraPengolahanCtrl = TextEditingController();

  final _kesimpulanCtrl = TextEditingController();
  final _rekomendasiCtrl = TextEditingController();

  final _emailCtrl = TextEditingController();
  final _dibuatOlehCtrl = TextEditingController();

  String? _dokLocalPath;
  String? _pendLocalPath;
  bool _submitting = false;
  int? _editingId;
  bool _loadingHistory = true;
  List<PlasticutLaporanRecord> _history = [];

  @override
  void initState() {
    super.initState();
    final prof = PreferenceService.getProfile();
    final comp = (prof?.company ?? '').trim();
    final dept = (prof?.depart ?? '').trim();
    _organisasiCtrl.text = comp.isNotEmpty ? comp : 'PT INDEXIM COALINDO';
    _deptCtrl.text = dept.isNotEmpty ? dept : '-';
    if (prof != null) {
      _dibuatOlehCtrl.text = prof.namaLengkap ?? '';
    }
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    setState(() => _loadingHistory = true);
    final list = await PlasticutService.fetchLaporan();
    if (!mounted) return;
    setState(() {
      _history = list;
      _loadingHistory = false;
    });
  }

  void _startEdit(PlasticutLaporanRecord rec) {
    setState(() {
      _editingId = rec.id;
      _organisasiCtrl.text = rec.organisasi;
      _deptCtrl.text = rec.departemen;
      _lokasiCtrl.text = rec.lokasi;
      _sumberSampahCtrl.text = rec.sumberSampah;
      _jenisPlastikCtrl.text = rec.jenisPlastik;
      _caraPengolahanCtrl.text = rec.kumpulCaraPengolahan;
      _kumpulKgCtrl.text = rec.kumpulJumlahKg.toString();
      _kesimpulanCtrl.text = rec.kesimpulan;
      _rekomendasiCtrl.text = rec.rekomendasi;
      _dibuatOlehCtrl.text = rec.dibuatOleh;
    });
  }

  Future<void> _confirmDeleteLaporan(PlasticutLaporanRecord rec) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Laporan Aksi?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        content: Text('Yakin menghapus laporan ${rec.organisasi} (${rec.lokasi})?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (yes == true) {
      final ok = await PlasticutService.deleteLaporan(rec.id);
      if (ok && mounted) {
        if (_editingId == rec.id) setState(() => _editingId = null);
        _loadHistory();
        widget.onSaved();
      }
    }
  }

  @override
  void dispose() {
    _organisasiCtrl.dispose();
    _deptCtrl.dispose();
    _lokasiCtrl.dispose();
    for (final r in _kegiatanRows) {
      r.dispose();
    }
    _altJenisCtrl.dispose();
    _altSebCtrl.dispose();
    _altSesCtrl.dispose();
    _kumpulKgCtrl.dispose();
    _sumberSampahCtrl.dispose();
    _jenisPlastikCtrl.dispose();
    _caraPengolahanCtrl.dispose();
    _kesimpulanCtrl.dispose();
    _rekomendasiCtrl.dispose();
    _emailCtrl.dispose();
    _dibuatOlehCtrl.dispose();
    super.dispose();
  }

  double get _totalDikurangi {
    double sum = 0;
    for (final r in _kegiatanRows) {
      sum += double.tryParse(r.kurangiCtrl.text.replaceAll(',', '.')) ?? 0;
    }
    return sum;
  }

  String get _persentasePengurangan {
    double awal = 0;
    for (final r in _kegiatanRows) {
      awal += double.tryParse(r.awalCtrl.text.replaceAll(',', '.')) ?? 0;
    }
    if (awal <= 0) return '0.00 %';
    return '${(_totalDikurangi / awal * 100).toStringAsFixed(2)} %';
  }

  Future<void> _pickPhoto(bool isDokumentasi) async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 80);
    if (picked == null) return;
    setState(() {
      if (isDokumentasi) {
        _dokLocalPath = picked.path;
      } else {
        _pendLocalPath = picked.path;
      }
    });
  }

  Future<void> _submit() async {
    if (_organisasiCtrl.text.trim().isEmpty) {
      _showSnack('Nama Organisasi/Instansi wajib terisi', isError: true);
      return;
    }
    for (int i = 0; i < _kegiatanRows.length; i++) {
      if (_kegiatanRows[i].namaCtrl.text.trim().isEmpty) {
        _showSnack('Harap isi Nama Kegiatan untuk baris #${i + 1}', isError: true);
        return;
      }
    }
    if (_dibuatOlehCtrl.text.trim().isEmpty) {
      _showSnack('Nama Terang (Dibuat oleh) wajib diisi', isError: true);
      return;
    }

    setState(() => _submitting = true);
    String? dokUrl;
    String? pendUrl;
    if (_dokLocalPath != null) {
      dokUrl = await PlasticutService.uploadPhoto(_dokLocalPath!, folder: 'dokumentasi');
    }
    if (_pendLocalPath != null) {
      pendUrl = await PlasticutService.uploadPhoto(_pendLocalPath!, folder: 'pendukung');
    }

    final payload = {
      'organisasi': _organisasiCtrl.text.trim(),
      'departemen': _deptCtrl.text.trim(),
      'lokasi': _lokasiCtrl.text.trim(),
      'periode': DateFormat('yyyy-MM-dd').format(_periodeDate),
      'target': DateFormat('yyyy-MM-dd').format(_targetDate),
      'sumberSampah': _sumberSampahCtrl.text.trim(),
      'jenisPlastik': _jenisPlastikCtrl.text.trim(),
      'kegiatan': _kegiatanRows
          .map((r) => {
                'kegiatanUmum': r.namaCtrl.text.trim(),
                'jumlahAwalKg': double.tryParse(r.awalCtrl.text.replaceAll(',', '.')) ?? 0,
                'jumlahDikurangiKg': double.tryParse(r.kurangiCtrl.text.replaceAll(',', '.')) ?? 0,
                'caraPengurangan': r.caraCtrl.text.trim(),
              })
          .toList(),
      'persentasePengurangan': _persentasePengurangan,
      'alternatifJenis': _altJenisCtrl.text.trim(),
      'alternatifJumlahSebelum': _altSebCtrl.text.trim(),
      'alternatifJumlahSesudah': _altSesCtrl.text.trim(),
      'kumpulJumlahKg': double.tryParse(_kumpulKgCtrl.text.replaceAll(',', '.')) ?? 0,
      'kumpulCaraPengolahan': _caraPengolahanCtrl.text.trim(),
      'kesimpulan': _kesimpulanCtrl.text.trim(),
      'rekomendasi': _rekomendasiCtrl.text.trim(),
      'dokumentasiPath': dokUrl ?? '',
      'dataPendukungPath': pendUrl ?? '',
      'dibuatOleh': _dibuatOlehCtrl.text.trim(),
      'emailPengirim': _emailCtrl.text.trim(),
    };

    final res = _editingId != null
        ? await PlasticutService.updateLaporan(_editingId!, payload)
        : await PlasticutService.submitLaporan(payload);
    if (!mounted) return;
    setState(() => _submitting = false);
    final ok = res['status'] == true;
    _showSnack(res['message']?.toString() ?? (ok ? 'Laporan berhasil disimpan.' : 'Gagal menyimpan laporan.'), isError: !ok);
    if (ok) {
      setState(() => _editingId = null);
      _loadHistory();
      widget.onSaved();
    }
  }

  void _showSnack(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: isError ? const Color(0xFFDC2626) : _kEmerald),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (_editingId != null)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFBFDBFE)),
            ),
            child: Row(
              children: [
                const Icon(Icons.edit_note_rounded, color: _kSky, size: 20),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Mode Edit Laporan Aksi',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF0369A1))),
                ),
                TextButton(
                  onPressed: () => setState(() => _editingId = null),
                  child: const Text('Batal'),
                ),
              ],
            ),
          ),
        _sectionCard(
          step: 'A',
          title: 'Informasi Umum',
          accent: _kTeal,
          child: Column(
            children: [
              TextFormField(
                controller: _organisasiCtrl,
                readOnly: true,
                decoration: _inputDeco('1. Nama Organisasi / Instansi').copyWith(
                  prefixIcon: const Icon(Icons.business_rounded, size: 18, color: _kTeal),
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _deptCtrl,
                readOnly: true,
                decoration: _inputDeco('2. Departemen / Subcon').copyWith(
                  prefixIcon: const Icon(Icons.account_tree_outlined, size: 18, color: _kTeal),
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(controller: _lokasiCtrl, decoration: _inputDeco('3. Lokasi')),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _datePickerBox('4. Periode Pelaporan', _periodeDate, (d) => setState(() => _periodeDate = d), context),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _datePickerBox('5. Target Selesai', _targetDate, (d) => setState(() => _targetDate = d), context),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          step: 'B',
          title: 'Detail Kegiatan Pengurangan',
          accent: _kEmerald,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ..._kegiatanRows.asMap().entries.map((e) {
                final idx = e.key;
                final r = e.value;
                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text('Kegiatan #${idx + 1}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _kNavy)),
                          const Spacer(),
                          if (_kegiatanRows.length > 1)
                            IconButton(
                              icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFDC2626)),
                              onPressed: () => setState(() {
                                r.dispose();
                                _kegiatanRows.removeAt(idx);
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: r.namaCtrl,
                        maxLines: 2,
                        decoration: _inputDeco('Nama Kegiatan *', hint: 'Contoh: Mengganti botol minum plastik dengan tumbler'),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: r.awalCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              onChanged: (_) => setState(() {}),
                              decoration: _inputDeco('Data Awal (kg)'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextFormField(
                              controller: r.kurangiCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              onChanged: (_) => setState(() {}),
                              decoration: _inputDeco('Dikurangi (kg)'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: r.caraCtrl,
                        maxLines: 2,
                        decoration: _inputDeco('Cara Pengurangan', hint: 'Jelaskan metode yang digunakan...'),
                      ),
                    ],
                  ),
                );
              }),
              if (_kegiatanRows.length < 6)
                TextButton.icon(
                  onPressed: () => setState(() => _kegiatanRows.add(_KegiatanRow())),
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 18, color: _kEmerald),
                  label: const Text('Tambah Kegiatan Pengurangan (Maks. 6)',
                      style: TextStyle(color: _kEmerald, fontWeight: FontWeight.w700)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          step: 'C',
          title: 'Penggunaan Alternatif Ramah Lingkungan',
          accent: _kSky,
          child: Column(
            children: [
              TextFormField(controller: _altJenisCtrl, decoration: _inputDeco('1. Jenis Alternatif', hint: 'Tas belanja kain, tumbler')),
              const SizedBox(height: 10),
              TextFormField(controller: _altSebCtrl, decoration: _inputDeco('2. Jumlah Penggunaan Sebelumnya')),
              const SizedBox(height: 10),
              TextFormField(controller: _altSesCtrl, decoration: _inputDeco('3. Jumlah Penggunaan Setelah Perubahan')),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          step: 'D',
          title: 'Pengumpulan & Pengolahan Sampah Plastik',
          accent: _kAmber,
          child: Column(
            children: [
              TextFormField(
                controller: _kumpulKgCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: _inputDeco('1. Jumlah Sampah Plastik Dikumpulkan (kg)'),
              ),
              const SizedBox(height: 10),
              TextFormField(controller: _sumberSampahCtrl, maxLines: 2, decoration: _inputDeco('2. Sumber Sampah Plastik')),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: widget.masters.jenisPlastik.any((p) => p.kode == _jenisPlastikCtrl.text)
                    ? _jenisPlastikCtrl.text
                    : null,
                isExpanded: true,
                decoration: _inputDeco('3. Pilih Cepat Jenis Plastik'),
                items: widget.masters.jenisPlastik
                    .map((p) => DropdownMenuItem(
                          value: p.kode,
                          child: Text('${p.kode} • ${p.nama}', overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (val) async {
                  if (val == null) return;
                  final found = widget.masters.jenisPlastik.firstWhere((p) => p.kode == val);
                  setState(() {
                    _jenisPlastikCtrl.text = '${found.kode} (${found.nama}) — ${found.contoh}';
                  });
                },
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _jenisPlastikCtrl,
                maxLines: 2,
                decoration: _inputDeco('Detail Jenis Sampah Plastik').copyWith(
                  suffixIcon: IconButton(
                    tooltip: 'Pilih Multi Jenis Plastik',
                    icon: const Icon(Icons.checklist_rounded, color: _kTeal, size: 20),
                    onPressed: () async {
                      final picked = await _showPlasticMultiPicker(
                        context,
                        widget.masters.jenisPlastik,
                        initialSelectedCodes: widget.masters.jenisPlastik
                            .where((p) => _jenisPlastikCtrl.text.contains(p.kode))
                            .map((p) => p.kode)
                            .toList(),
                      );
                      if (picked != null && picked.isNotEmpty) {
                        setState(() {
                          _jenisPlastikCtrl.text = picked.map((p) => '${p.kode} (${p.nama})').join(', ');
                        });
                      }
                    },
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(controller: _caraPengolahanCtrl, maxLines: 2, decoration: _inputDeco('4. Cara Pengolahan')),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          step: 'E',
          title: 'Hasil dan Dampak',
          accent: _kTeal,
          child: Row(
            children: [
              Expanded(
                child: _statBox('Total Dikurangi', '${_totalDikurangi.toStringAsFixed(2)} kg', _kEmerald),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _statBox('Persentase Pengurangan', _persentasePengurangan, _kSky),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          step: 'F',
          title: 'Kesimpulan & Rekomendasi',
          accent: _kNavy,
          child: Column(
            children: [
              TextFormField(controller: _kesimpulanCtrl, maxLines: 2, decoration: _inputDeco('1. Kesimpulan')),
              const SizedBox(height: 10),
              TextFormField(controller: _rekomendasiCtrl, maxLines: 2, decoration: _inputDeco('2. Rekomendasi')),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          step: 'G',
          title: 'Lampiran & Pernyataan',
          accent: _kTeal,
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickPhoto(true),
                      icon: const Icon(Icons.photo_camera_outlined, size: 17),
                      label: Text(_dokLocalPath != null ? 'Dokumentasi ✓' : 'Foto Dokumentasi',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickPhoto(false),
                      icon: const Icon(Icons.attach_file_rounded, size: 17),
                      label: Text(_pendLocalPath != null ? 'Data Pendukung ✓' : 'Data Pendukung',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
              if (_dokLocalPath != null || _pendLocalPath != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (_dokLocalPath != null)
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.file(File(_dokLocalPath!), height: 90, fit: BoxFit.cover),
                        ),
                      ),
                    if (_dokLocalPath != null && _pendLocalPath != null) const SizedBox(width: 8),
                    if (_pendLocalPath != null)
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.file(File(_pendLocalPath!), height: 90, fit: BoxFit.cover),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              TextFormField(controller: _emailCtrl, keyboardType: TextInputType.emailAddress, decoration: _inputDeco('Email Pengirim')),
              const SizedBox(height: 10),
              TextFormField(controller: _dibuatOlehCtrl, decoration: _inputDeco('Dibuat oleh (Nama Terang) *')),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ElevatedButton.icon(
          onPressed: _submitting ? null : _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: _kTeal,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          icon: const Icon(Icons.send_rounded, size: 18),
          label: Text(_submitting ? 'Menyimpan...' : (_editingId != null ? 'Perbarui Laporan Aksi' : 'Kirim Laporan Aksi Lingkungan'),
              style: const TextStyle(fontWeight: FontWeight.w800)),
        ),
        const SizedBox(height: 20),
        const Text('Riwayat Laporan Aksi Lingkungan',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _kNavy)),
        const SizedBox(height: 10),
        if (_loadingHistory)
          const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator(color: _kTeal)))
        else if (_history.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: const Center(
              child: Text('Belum ada riwayat laporan.', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
            ),
          )
        else
          ..._history.map((rec) => Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${rec.organisasi} • ${rec.departemen}',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: _kNavy)),
                          const SizedBox(height: 3),
                          Text('${rec.lokasi} • ${rec.totalDikurangiKg.toStringAsFixed(1)} Kg dikurangi',
                              style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 18, color: _kSky),
                      onPressed: () => _startEdit(rec),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFDC2626)),
                      onPressed: () => _confirmDeleteLaporan(rec),
                    ),
                  ],
                ),
              )),
        const SizedBox(height: 24),
      ],
    );
  }
}

// ============================================================================
// TAB 2: INPUT HARIAN (LOGBOOK SAMPAH BOK + KEGIATAN PIROLISIS + PICKUP MATRIX)
// ============================================================================

class _InputHarianTab extends StatefulWidget {
  final PlasticutMasterBundle masters;
  final VoidCallback onSaved;
  final int initialMode;
  final bool lockedMode;

  const _InputHarianTab({
    required this.masters,
    required this.onSaved,
    this.initialMode = 0,
    this.lockedMode = false,
  });

  @override
  State<_InputHarianTab> createState() => _InputHarianTabState();
}

class _InputHarianTabState extends State<_InputHarianTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  late int _subMode; // 0 = Logbook Sampah (BOK), 1 = Mesin Pirolisis, 2 = Titik Pickup
  bool _submitting = false;

  // BOK State
  DateTime _bokDate = DateTime.now();
  final _bokCompanyCtrl = TextEditingController();
  String? _bokArea;
  final _bokAreaLainCtrl = TextEditingController();
  final _bokOrgCtrl = TextEditingController(text: '0');
  final _bokAnorgCtrl = TextEditingController(text: '0');
  final _bokResCtrl = TextEditingController(text: '0');
  final _bokKendaraanCtrl = TextEditingController(text: 'Truk');
  final _bokPetugasCtrl = TextEditingController();
  final _bokTujuanCtrl = TextEditingController(text: 'TPS3R / Bank Sampah');

  // Pirolisis State
  DateTime _piroDate = DateTime.now();
  final _piroFeedCtrl = TextEditingController(text: 'HDPE, LDPE, PP, PS, OTHER');
  int? _piroPerusahaanId;
  String _piroPerusahaanNama = '';
  final _piroJenisCtrl = TextEditingController();
  final _piroHdpeCtrl = TextEditingController(text: '0');
  final _piroLdpeCtrl = TextEditingController(text: '0');
  final _piroPpCtrl = TextEditingController(text: '0');
  final _piroPsCtrl = TextEditingController(text: '0');
  final _piroOtherCtrl = TextEditingController(text: '0');
  final _piroSolarCtrl = TextEditingController(text: '0');
  final _piroMinyakCtrl = TextEditingController(text: '0');
  final _piroBensinCtrl = TextEditingController(text: '0');
  final _piroAirCtrl = TextEditingController(text: '0');
  final _piroKarbonCtrl = TextEditingController(text: '0');
  final _piroAwalSolarCtrl = TextEditingController(text: '0');
  final _piroDigSolarCtrl = TextEditingController(text: '0');
  final _piroAwalBensinCtrl = TextEditingController(text: '0');
  final _piroDigBensinCtrl = TextEditingController(text: '0');
  final _piroAwalMinyakCtrl = TextEditingController(text: '0');
  final _piroDigMinyakCtrl = TextEditingController(text: '0');
  final _piroAwalAirCtrl = TextEditingController(text: '0');
  final _piroDigAirCtrl = TextEditingController(text: '0');
  final _piroAwalKarbonCtrl = TextEditingController(text: '0');
  final _piroDigKarbonCtrl = TextEditingController(text: '0');
  final _piroKetCtrl = TextEditingController();

  // Pickup State
  DateTime _pickupDate = DateTime.now();
  final _pickupCompanyCtrl = TextEditingController();
  String? _pickupLoc;
  bool _pickupDiambil = true;
  final _pickupKetCtrl = TextEditingController();
  File? _pickupPhotoFile;
  String _pickupPhotoUrl = '';

  int? _editingBokId;
  int? _editingPiroId;
  int? _editingPickupId;
  bool _loadingHistory = true;
  List<PlasticutLogBokRecord> _bokHistory = [];
  List<PlasticutPirolisisRecord> _piroHistory = [];
  List<PlasticutPickupRecord> _pickupHistory = [];

  @override
  void initState() {
    super.initState();
    _subMode = widget.initialMode;
    final prof = PreferenceService.getProfile();
    final comp = (prof?.company ?? '').trim();
    final defaultComp = comp.isNotEmpty ? comp : 'PT INDEXIM COALINDO';
    _bokCompanyCtrl.text = defaultComp;
    _pickupCompanyCtrl.text = defaultComp;
    _piroPerusahaanNama = defaultComp;
    final matchedComp = widget.masters.companies.where(
      (c) => c.namaPerusahaan.trim().toLowerCase() == defaultComp.toLowerCase(),
    );
    if (matchedComp.isNotEmpty) {
      _piroPerusahaanId = matchedComp.first.id;
      _piroPerusahaanNama = matchedComp.first.namaPerusahaan;
    }
    _bokArea = widget.masters.bokAreas.isNotEmpty ? widget.masters.bokAreas.first : null;
    _pickupLoc = widget.masters.pickupLocations.isNotEmpty ? widget.masters.pickupLocations.first : null;
    if (prof != null) _bokPetugasCtrl.text = prof.namaLengkap ?? '';
    _loadInputHistory();
  }

  Future<void> _loadInputHistory() async {
    setState(() => _loadingHistory = true);
    final res = await Future.wait([
      PlasticutService.fetchLogBok(),
      PlasticutService.fetchPirolisis(),
      PlasticutService.fetchPickup(),
    ]);
    if (!mounted) return;
    setState(() {
      _bokHistory = res[0] as List<PlasticutLogBokRecord>;
      _piroHistory = res[1] as List<PlasticutPirolisisRecord>;
      _pickupHistory = res[2] as List<PlasticutPickupRecord>;
      _loadingHistory = false;
    });
  }

  @override
  void dispose() {
    _bokCompanyCtrl.dispose();
    _pickupCompanyCtrl.dispose();
    _bokAreaLainCtrl.dispose();
    _bokOrgCtrl.dispose();
    _bokAnorgCtrl.dispose();
    _bokResCtrl.dispose();
    _bokKendaraanCtrl.dispose();
    _bokPetugasCtrl.dispose();
    _bokTujuanCtrl.dispose();
    _piroFeedCtrl.dispose();
    _piroJenisCtrl.dispose();
    _piroHdpeCtrl.dispose();
    _piroLdpeCtrl.dispose();
    _piroPpCtrl.dispose();
    _piroPsCtrl.dispose();
    _piroOtherCtrl.dispose();
    _piroSolarCtrl.dispose();
    _piroMinyakCtrl.dispose();
    _piroBensinCtrl.dispose();
    _piroAirCtrl.dispose();
    _piroKarbonCtrl.dispose();
    _piroAwalSolarCtrl.dispose();
    _piroDigSolarCtrl.dispose();
    _piroAwalBensinCtrl.dispose();
    _piroDigBensinCtrl.dispose();
    _piroAwalMinyakCtrl.dispose();
    _piroDigMinyakCtrl.dispose();
    _piroAwalAirCtrl.dispose();
    _piroDigAirCtrl.dispose();
    _piroAwalKarbonCtrl.dispose();
    _piroDigKarbonCtrl.dispose();
    _piroKetCtrl.dispose();
    _pickupKetCtrl.dispose();
    super.dispose();
  }

  double _d(TextEditingController c) => double.tryParse(c.text.replaceAll(',', '.')) ?? 0;

  double get _bokTotal => _d(_bokOrgCtrl) + _d(_bokAnorgCtrl) + _d(_bokResCtrl);

  double get _piroTotalPlastikKg =>
      _d(_piroHdpeCtrl) + _d(_piroLdpeCtrl) + _d(_piroPpCtrl) + _d(_piroPsCtrl) + _d(_piroOtherCtrl);

  double get _piroTotal => _d(_piroSolarCtrl) + _d(_piroMinyakCtrl) + _d(_piroBensinCtrl);

  double get _piroStockAkhir {
    final awal = _d(_piroAwalSolarCtrl) + _d(_piroAwalBensinCtrl) + _d(_piroAwalMinyakCtrl);
    final dig = _d(_piroDigSolarCtrl) + _d(_piroDigBensinCtrl) + _d(_piroDigMinyakCtrl);
    final akhir = awal + _piroTotal - dig;
    return akhir < 0 ? 0 : akhir;
  }

  double get _piroYieldPct => _piroTotalPlastikKg > 0 ? (_piroTotal / _piroTotalPlastikKg) * 100 : 0;

  Widget _piroStockRow(String label, TextEditingController awalCtrl, TextEditingController digCtrl) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            SizedBox(
              width: 105,
              child: Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _kNavy)),
            ),
            Expanded(
              child: TextFormField(
                controller: awalCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                decoration: _inputDeco('Awal'),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: TextFormField(
                controller: digCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                decoration: _inputDeco('Pakai'),
              ),
            ),
          ],
        ),
      );

  Future<void> _submitBok() async {
    setState(() => _submitting = true);
    final payload = {
      'tanggal': DateFormat('yyyy-MM-dd').format(_bokDate),
      'perusahaanNama': _bokCompanyCtrl.text.trim(),
      'area': _bokArea ?? 'Area Kantor',
      'areaLain': _bokAreaLainCtrl.text.trim(),
      'sampahOrganikKg': double.tryParse(_bokOrgCtrl.text.replaceAll(',', '.')) ?? 0,
      'sampahAnorganikKg': double.tryParse(_bokAnorgCtrl.text.replaceAll(',', '.')) ?? 0,
      'sampahResiduKg': double.tryParse(_bokResCtrl.text.replaceAll(',', '.')) ?? 0,
      'kendaraanJenis': _bokKendaraanCtrl.text.trim(),
      'petugasNama': _bokPetugasCtrl.text.trim(),
      'tujuanAkhir': _bokTujuanCtrl.text.trim(),
    };
    final res = _editingBokId != null
        ? await PlasticutService.updateLogBok(_editingBokId!, payload)
        : await PlasticutService.submitLogBok(payload);
    if (!mounted) return;
    setState(() => _submitting = false);
    final ok = res['status'] == true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(res['message']?.toString() ?? ''), backgroundColor: ok ? _kEmerald : const Color(0xFFDC2626)),
    );
    if (ok) {
      setState(() => _editingBokId = null);
      _loadInputHistory();
      widget.onSaved();
    }
  }

  Future<void> _pickPiroCompany() async {
    final companies = widget.masters.companies;
    if (companies.isEmpty) return;
    String query = '';
    final picked = await showModalBottomSheet<PlasticutCompany>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final filtered = query.trim().isEmpty
              ? companies
              : companies
                  .where((c) => c.namaPerusahaan.toLowerCase().contains(query.trim().toLowerCase()))
                  .toList();
          return Container(
            height: MediaQuery.of(ctx).size.height * 0.72,
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
            ),
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(color: const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(4)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                  child: Row(
                    children: [
                      const Icon(Icons.business_rounded, color: _kAmber, size: 20),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Pilih Perusahaan Asal Sampah',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _kNavy),
                        ),
                      ),
                      Text(
                        '${filtered.length} perusahaan',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: TextField(
                    autofocus: true,
                    onChanged: (v) => setModalState(() => query = v),
                    decoration: _inputDeco('Cari nama perusahaan...').copyWith(
                      prefixIcon: const Icon(Icons.search_rounded, size: 18, color: _kAmber),
                    ),
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: filtered.isEmpty
                      ? const Center(
                          child: Text('Perusahaan tidak ditemukan.', style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B))),
                        )
                      : ListView.separated(
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => const Divider(height: 1, indent: 16, endIndent: 16),
                          itemBuilder: (_, i) {
                            final item = filtered[i];
                            final selected = item.namaPerusahaan.toLowerCase() == _piroPerusahaanNama.trim().toLowerCase();
                            return ListTile(
                              dense: true,
                              leading: CircleAvatar(
                                radius: 16,
                                backgroundColor: selected ? _kAmber : const Color(0xFFFEF3C7),
                                child: Icon(
                                  Icons.business_rounded,
                                  size: 16,
                                  color: selected ? Colors.white : _kAmber,
                                ),
                              ),
                              title: Text(
                                item.namaPerusahaan,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                                  color: _kNavy,
                                ),
                              ),
                              trailing: selected ? const Icon(Icons.check_circle_rounded, color: _kAmber, size: 20) : null,
                              onTap: () => Navigator.pop(ctx, item),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _piroPerusahaanId = picked.id;
        _piroPerusahaanNama = picked.namaPerusahaan;
      });
    }
  }

  Future<void> _submitPirolisis() async {
    if (_piroPerusahaanNama.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih perusahaan asal sampah terlebih dahulu.'),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }
    setState(() => _submitting = true);
    final payload = {
      'tanggal': DateFormat('yyyy-MM-dd').format(_piroDate),
      'perusahaanId': _piroPerusahaanId,
      'perusahaanNama': _piroPerusahaanNama.trim(),
      'feedPlastik': _piroFeedCtrl.text.trim(),
      'jenisPlastik': _piroJenisCtrl.text.trim(),
      'hdpeKg': _d(_piroHdpeCtrl),
      'ldpeKg': _d(_piroLdpeCtrl),
      'ppKg': _d(_piroPpCtrl),
      'psKg': _d(_piroPsCtrl),
      'otherKg': _d(_piroOtherCtrl),
      'hasilSolarLiter': _d(_piroSolarCtrl),
      'hasilMinyakLiter': _d(_piroMinyakCtrl),
      'hasilBensinLiter': _d(_piroBensinCtrl),
      'hasilAirLiter': _d(_piroAirCtrl),
      'hasilKarbonKg': _d(_piroKarbonCtrl),
      'stockAwalSolar': _d(_piroAwalSolarCtrl),
      'digunakanSolar': _d(_piroDigSolarCtrl),
      'stockAwalBensin': _d(_piroAwalBensinCtrl),
      'digunakanBensin': _d(_piroDigBensinCtrl),
      'stockAwalMinyak': _d(_piroAwalMinyakCtrl),
      'digunakanMinyak': _d(_piroDigMinyakCtrl),
      'stockAwalAir': _d(_piroAwalAirCtrl),
      'digunakanAir': _d(_piroDigAirCtrl),
      'stockAwalKarbon': _d(_piroAwalKarbonCtrl),
      'digunakanKarbon': _d(_piroDigKarbonCtrl),
      'keteranganPenggunaan': _piroKetCtrl.text.trim(),
    };
    final res = _editingPiroId != null
        ? await PlasticutService.updatePirolisis(_editingPiroId!, payload)
        : await PlasticutService.submitPirolisis(payload);
    if (!mounted) return;
    setState(() => _submitting = false);
    final ok = res['status'] == true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(res['message']?.toString() ?? ''), backgroundColor: ok ? _kEmerald : const Color(0xFFDC2626)),
    );
    if (ok) {
      setState(() => _editingPiroId = null);
      _loadInputHistory();
      widget.onSaved();
    }
  }

  Future<void> _submitPickup() async {
    setState(() => _submitting = true);
    String fotoUrl = _pickupPhotoUrl;
    if (_pickupPhotoFile != null) {
      final url = await PlasticutService.uploadPhoto(_pickupPhotoFile!.path, folder: 'pickup');
      if (url != null && url.isNotEmpty) fotoUrl = url;
    }
    final payload = {
      'tanggal': DateFormat('yyyy-MM-dd').format(_pickupDate),
      'perusahaanNama': _pickupCompanyCtrl.text.trim(),
      'lokasiPengambilan': _pickupLoc ?? 'Kantor Utama / Main Office',
      'statusDiambil': _pickupDiambil,
      'keterangan': _pickupKetCtrl.text.trim(),
      'fotoBuktiPath': fotoUrl,
    };
    final res = _editingPickupId != null
        ? await PlasticutService.updatePickup(_editingPickupId!, payload)
        : await PlasticutService.submitPickup(payload);
    if (!mounted) return;
    setState(() => _submitting = false);
    final ok = res['status'] == true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(res['message']?.toString() ?? ''), backgroundColor: ok ? _kEmerald : const Color(0xFFDC2626)),
    );
    if (ok) {
      setState(() {
        _editingPickupId = null;
        _pickupPhotoFile = null;
        _pickupPhotoUrl = '';
        _pickupKetCtrl.clear();
      });
      _loadInputHistory();
      widget.onSaved();
    }
  }

  void _startEditBok(PlasticutLogBokRecord rec) {
    setState(() {
      _editingBokId = rec.id;
      _bokDate = DateTime.tryParse(rec.tanggal) ?? DateTime.now();
      _bokCompanyCtrl.text = rec.perusahaanNama;
      _bokArea = widget.masters.bokAreas.contains(rec.area) ? rec.area : _bokArea;
      _bokAreaLainCtrl.text = rec.areaLain;
      _bokOrgCtrl.text = rec.sampahOrganikKg.toString();
      _bokAnorgCtrl.text = rec.sampahAnorganikKg.toString();
      _bokResCtrl.text = rec.sampahResiduKg.toString();
      _bokKendaraanCtrl.text = rec.kendaraanJenis;
      _bokPetugasCtrl.text = rec.petugasNama;
      _bokTujuanCtrl.text = rec.tujuanAkhir;
    });
  }

  void _startEditPiro(PlasticutPirolisisRecord rec) {
    setState(() {
      _editingPiroId = rec.id;
      _piroDate = DateTime.tryParse(rec.tanggal) ?? DateTime.now();
      _piroPerusahaanId = rec.perusahaanId;
      _piroPerusahaanNama = rec.perusahaanNama;
      _piroFeedCtrl.text = rec.feedPlastik;
      _piroJenisCtrl.text = rec.jenisPlastik;
      _piroHdpeCtrl.text = rec.hdpeKg.toString();
      _piroLdpeCtrl.text = rec.ldpeKg.toString();
      _piroPpCtrl.text = rec.ppKg.toString();
      _piroPsCtrl.text = rec.psKg.toString();
      _piroOtherCtrl.text = rec.otherKg.toString();
      _piroSolarCtrl.text = rec.hasilSolarLiter.toString();
      _piroBensinCtrl.text = rec.hasilBensinLiter.toString();
      _piroMinyakCtrl.text = rec.hasilMinyakLiter.toString();
      _piroAirCtrl.text = rec.hasilAirLiter.toString();
      _piroKarbonCtrl.text = rec.hasilKarbonKg.toString();
      _piroAwalSolarCtrl.text = rec.stockAwalSolar.toString();
      _piroDigSolarCtrl.text = rec.digunakanSolar.toString();
      _piroAwalBensinCtrl.text = rec.stockAwalBensin.toString();
      _piroDigBensinCtrl.text = rec.digunakanBensin.toString();
      _piroAwalMinyakCtrl.text = rec.stockAwalMinyak.toString();
      _piroDigMinyakCtrl.text = rec.digunakanMinyak.toString();
      _piroAwalAirCtrl.text = rec.stockAwalAir.toString();
      _piroDigAirCtrl.text = rec.digunakanAir.toString();
      _piroAwalKarbonCtrl.text = rec.stockAwalKarbon.toString();
      _piroDigKarbonCtrl.text = rec.digunakanKarbon.toString();
      _piroKetCtrl.text = rec.keteranganPenggunaan;
    });
  }

  void _startEditPickup(PlasticutPickupRecord rec) {
    setState(() {
      _editingPickupId = rec.id;
      _pickupDate = DateTime.tryParse(rec.tanggal) ?? DateTime.now();
      _pickupCompanyCtrl.text = rec.perusahaanNama;
      _pickupLoc = widget.masters.pickupLocations.contains(rec.lokasiPengambilan) ? rec.lokasiPengambilan : _pickupLoc;
      _pickupDiambil = rec.statusDiambil;
      _pickupKetCtrl.text = rec.keterangan;
      _pickupPhotoFile = null;
      _pickupPhotoUrl = rec.fotoBuktiPath;
    });
  }

  Future<void> _confirmDeleteItem(String title, Future<bool> Function() doDelete) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Data?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        content: Text('Yakin menghapus "$title"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (yes == true) {
      final ok = await doDelete();
      if (ok && mounted) {
        _loadInputHistory();
        widget.onSaved();
      }
    }
  }

  Future<void> _pickPickupPhoto(ImageSource src) async {
    final x = await ImagePicker().pickImage(source: src, imageQuality: 78, maxWidth: 1400);
    if (x != null && mounted) setState(() => _pickupPhotoFile = File(x.path));
  }

  Widget _buildModeSegment(int idx, IconData icon, String label, Color accent) {
    final selected = _subMode == idx;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _subMode = idx),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            color: selected ? accent : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            boxShadow: selected
                ? [BoxShadow(color: accent.withValues(alpha: 0.25), blurRadius: 6, offset: const Offset(0, 2))]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: selected ? Colors.white : const Color(0xFF64748B)),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: selected ? Colors.white : const Color(0xFF475569),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (!widget.lockedMode) ...[
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: const [BoxShadow(color: Color(0x06000000), blurRadius: 8, offset: Offset(0, 2))],
            ),
            child: Row(
              children: [
                _buildModeSegment(0, Icons.delete_sweep_rounded, 'Logbook BOK', _kTeal),
                _buildModeSegment(1, Icons.local_fire_department_rounded, 'Pirolisis', _kAmber),
                _buildModeSegment(2, Icons.local_shipping_rounded, 'Titik Pickup', _kSky),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (_subMode == 0)
          _sectionCard(
            step: '1',
            title: 'Logbook Timbulan & Pengangkutan Sampah',
            accent: _kTeal,
            child: Column(
              children: [
                _datePickerBox('Tanggal', _bokDate, (d) => setState(() => _bokDate = d), context),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _bokCompanyCtrl,
                  readOnly: true,
                  decoration: _inputDeco('Perusahaan').copyWith(
                    prefixIcon: const Icon(Icons.business_rounded, size: 18, color: _kTeal),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _bokArea,
                  isExpanded: true,
                  decoration: _inputDeco('Area *'),
                  items: widget.masters.bokAreas.map((a) => DropdownMenuItem(value: a, child: Text(a))).toList(),
                  onChanged: (v) => setState(() => _bokArea = v),
                ),
                if ((_bokArea ?? '').contains('Area Lain')) ...[
                  const SizedBox(height: 10),
                  TextFormField(controller: _bokAreaLainCtrl, decoration: _inputDeco('Keterangan Area Lain')),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _bokOrgCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setState(() {}),
                        decoration: _inputDeco('Organik (kg)'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        controller: _bokAnorgCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setState(() {}),
                        decoration: _inputDeco('Anorganik (kg)'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        controller: _bokResCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setState(() {}),
                        decoration: _inputDeco('Residu (kg)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _statBox('Total Sampah Harian', '${_bokTotal.toStringAsFixed(2)} kg', _kTeal),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: TextFormField(controller: _bokKendaraanCtrl, decoration: _inputDeco('Kendaraan Pengangkut'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextFormField(controller: _bokPetugasCtrl, decoration: _inputDeco('Petugas Pengangkut'))),
                  ],
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _bokTujuanCtrl,
                  decoration: _inputDeco('Tujuan Akhir (TPS3R / Bank Sampah / Rumah Kompos)'),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: ['TPS3R', 'Bank Sampah', 'Rumah Kompos', 'Pirolisis'].map((t) {
                      return ActionChip(
                        label: Text(t, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: _kTeal)),
                        backgroundColor: _kTeal.withValues(alpha: 0.08),
                        side: BorderSide(color: _kTeal.withValues(alpha: 0.25)),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => setState(() => _bokTujuanCtrl.text = t),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _submitting ? null : _submitBok,
                    style: ElevatedButton.styleFrom(backgroundColor: _kTeal, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 13)),
                    icon: const Icon(Icons.save_rounded, size: 18),
                    label: const Text('Simpan Logbook Sampah', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          )
        else if (_subMode == 1)
          _sectionCard(
            step: '2',
            title: 'Kegiatan Mesin Pirolisis',
            accent: _kAmber,
            child: Column(
              children: [
                _datePickerBox('Tanggal Operasi', _piroDate, (d) => setState(() => _piroDate = d), context),
                const SizedBox(height: 10),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _pickPiroCompany,
                  child: InputDecorator(
                    decoration: _inputDeco('Asal Sampah dari Perusahaan *').copyWith(
                      prefixIcon: const Icon(Icons.business_rounded, size: 18, color: _kAmber),
                      suffixIcon: const Icon(Icons.keyboard_arrow_down_rounded, color: Color(0xFF64748B)),
                    ),
                    child: Text(
                      _piroPerusahaanNama.isNotEmpty ? _piroPerusahaanNama : 'Pilih perusahaan asal sampah...',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: _piroPerusahaanNama.isNotEmpty ? FontWeight.w700 : FontWeight.w500,
                        color: _piroPerusahaanNama.isNotEmpty ? _kNavy : const Color(0xFF94A3B8),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: widget.masters.jenisPlastik.any((p) => p.kode == _piroFeedCtrl.text.trim())
                      ? _piroFeedCtrl.text.trim()
                      : null,
                  isExpanded: true,
                  decoration: _inputDeco('Pilih Feed Plastik (Cerdas)'),
                  items: widget.masters.jenisPlastik
                      .map((p) => DropdownMenuItem(
                            value: p.kode,
                            child: Text('${p.kode} — ${p.nama}', overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (val) {
                    if (val == null) return;
                    final found = widget.masters.jenisPlastik.firstWhere((p) => p.kode == val);
                    setState(() {
                      _piroFeedCtrl.text = found.kode;
                      _piroJenisCtrl.text = found.contoh;
                    });
                  },
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _piroFeedCtrl,
                  decoration: _inputDeco('Feed Plastik', hint: 'Contoh: PP, LDPE').copyWith(
                    suffixIcon: IconButton(
                      tooltip: 'Pilih Multi Feed Plastik',
                      icon: const Icon(Icons.checklist_rounded, color: _kAmber, size: 20),
                      onPressed: () async {
                        final picked = await _showPlasticMultiPicker(
                          context,
                          widget.masters.jenisPlastik,
                          initialSelectedCodes: widget.masters.jenisPlastik
                              .where((p) => _piroFeedCtrl.text.contains(p.kode))
                              .map((p) => p.kode)
                              .toList(),
                        );
                        if (picked != null && picked.isNotEmpty) {
                          setState(() {
                            _piroFeedCtrl.text = picked.map((p) => p.kode).join(', ');
                            _piroJenisCtrl.text = picked.map((p) => p.contoh).where((e) => e.isNotEmpty).join(', ');
                          });
                        }
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(controller: _piroJenisCtrl, maxLines: 2, decoration: _inputDeco('Jenis Plastik', hint: 'Gelas plastik, sedotan, plastik')),
                const SizedBox(height: 10),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('1. Bahan Baku Plastik per Kode (Kg)',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _kNavy)),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextFormField(controller: _piroHdpeCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}), decoration: _inputDeco('HDPE (Kg)'))),
                    const SizedBox(width: 6),
                    Expanded(child: TextFormField(controller: _piroLdpeCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}), decoration: _inputDeco('LDPE (Kg)'))),
                    const SizedBox(width: 6),
                    Expanded(child: TextFormField(controller: _piroPpCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}), decoration: _inputDeco('PP (Kg)'))),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextFormField(controller: _piroPsCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}), decoration: _inputDeco('PS (Kg)'))),
                    const SizedBox(width: 6),
                    Expanded(child: TextFormField(controller: _piroOtherCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}), decoration: _inputDeco('OTHER (Kg)'))),
                    const SizedBox(width: 6),
                    Expanded(child: _statBox('Total Plastik', '${_piroTotalPlastikKg.toStringAsFixed(2)} Kg', _kAmber)),
                  ],
                ),
                const SizedBox(height: 12),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('2. Hasil Produksi BBM & Residu',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _kNavy)),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextFormField(controller: _piroSolarCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}), decoration: _inputDeco('Solar (L)'))),
                    const SizedBox(width: 6),
                    Expanded(child: TextFormField(controller: _piroBensinCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}), decoration: _inputDeco('Bensin (L)'))),
                    const SizedBox(width: 6),
                    Expanded(child: TextFormField(controller: _piroMinyakCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}), decoration: _inputDeco('Minyak Tnh (L)'))),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextFormField(controller: _piroAirCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}), decoration: _inputDeco('Air (L)'))),
                    const SizedBox(width: 6),
                    Expanded(child: TextFormField(controller: _piroKarbonCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}), decoration: _inputDeco('Karbon Hitam (Kg)'))),
                  ],
                ),
                const SizedBox(height: 12),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('3. Inventory & Penggunaan per Jenis Output',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _kNavy)),
                ),
                const SizedBox(height: 8),
                _piroStockRow('Solar (L)', _piroAwalSolarCtrl, _piroDigSolarCtrl),
                _piroStockRow('Bensin (L)', _piroAwalBensinCtrl, _piroDigBensinCtrl),
                _piroStockRow('Minyak Tanah (L)', _piroAwalMinyakCtrl, _piroDigMinyakCtrl),
                _piroStockRow('Air (L)', _piroAwalAirCtrl, _piroDigAirCtrl),
                _piroStockRow('Karbon Hitam (Kg)', _piroAwalKarbonCtrl, _piroDigKarbonCtrl),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: _statBox('Total BBM', '${_piroTotal.toStringAsFixed(2)} L', _kAmber)),
                    const SizedBox(width: 6),
                    Expanded(child: _statBox('Rendemen BBM', '${_piroYieldPct.toStringAsFixed(1)}%', _kSky)),
                    const SizedBox(width: 6),
                    Expanded(child: _statBox('Stok Akhir BBM', '${_piroStockAkhir.toStringAsFixed(2)} L', _kEmerald)),
                  ],
                ),
                const SizedBox(height: 10),
                TextFormField(controller: _piroKetCtrl, decoration: _inputDeco('Keterangan Penggunaan')),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _submitting ? null : _submitPirolisis,
                    style: ElevatedButton.styleFrom(backgroundColor: _kAmber, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 13)),
                    icon: const Icon(Icons.local_fire_department_rounded, size: 18),
                    label: const Text('Simpan Data Pirolisis', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          )
        else
          _sectionCard(
            step: '3',
            title: 'Titik Pengambilan Sampah (Pickup)',
            accent: _kSky,
            child: Column(
              children: [
                _datePickerBox('Tanggal Pengambilan', _pickupDate, (d) => setState(() => _pickupDate = d), context),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _pickupCompanyCtrl,
                  readOnly: true,
                  decoration: _inputDeco('Perusahaan').copyWith(
                    prefixIcon: const Icon(Icons.business_rounded, size: 18, color: _kSky),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _pickupLoc,
                  isExpanded: true,
                  decoration: _inputDeco('Lokasi Pengambilan *'),
                  items: widget.masters.pickupLocations.map((l) => DropdownMenuItem(value: l, child: Text(l))).toList(),
                  onChanged: (v) => setState(() => _pickupLoc = v),
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Status Sudah Diambil', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _kNavy)),
                  value: _pickupDiambil,
                  activeThumbColor: _kEmerald,
                  onChanged: (v) => setState(() => _pickupDiambil = v),
                ),
                TextFormField(controller: _pickupKetCtrl, decoration: _inputDeco('Keterangan')),
                const SizedBox(height: 12),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Upload Bukti Pengambilan Sampah',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _kNavy)),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickPickupPhoto(ImageSource.camera),
                        icon: const Icon(Icons.camera_alt_rounded, size: 17, color: _kSky),
                        label: const Text('Kamera', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickPickupPhoto(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_rounded, size: 17, color: _kSky),
                        label: const Text('Galeri', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),
                if (_pickupPhotoFile != null) ...[
                  const SizedBox(height: 8),
                  Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.file(_pickupPhotoFile!, height: 140, width: double.infinity, fit: BoxFit.cover),
                      ),
                      Positioned(
                        top: 6,
                        right: 6,
                        child: InkWell(
                          onTap: () => setState(() => _pickupPhotoFile = null),
                          child: const CircleAvatar(
                            radius: 13,
                            backgroundColor: Color(0xFFDC2626),
                            child: Icon(Icons.close_rounded, size: 15, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _submitting ? null : _submitPickup,
                    style: ElevatedButton.styleFrom(backgroundColor: _kSky, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 13)),
                    icon: const Icon(Icons.local_shipping_rounded, size: 18),
                    label: Text(_editingPickupId != null ? 'Perbarui Titik Pickup' : 'Simpan Titik Pickup',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 18),
        Text(
          _subMode == 0
              ? 'Riwayat Logbook Sampah (BOK)'
              : (_subMode == 1 ? 'Riwayat Pirolisis BBM & Residu' : 'Riwayat Titik Pengambilan Sampah'),
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _kNavy),
        ),
        const SizedBox(height: 10),
        if (_loadingHistory)
          const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator(color: _kTeal)))
        else if (_subMode == 0) ...[
          if (_bokHistory.isEmpty)
            _emptyHistoryBox('Belum ada data Logbook BOK.')
          else
            ..._bokHistory.map((b) => _historyTile(
                  title: '${b.tanggalDisplay} • ${b.area}',
                  subtitle: '${b.perusahaanNama} • Total ${b.totalSampahKg.toStringAsFixed(1)} Kg',
                  onEdit: () => _startEditBok(b),
                  onDelete: () => _confirmDeleteItem('${b.tanggalDisplay} (${b.area})', () => PlasticutService.deleteLogBok(b.id)),
                )),
        ] else if (_subMode == 1) ...[
          if (_piroHistory.isEmpty)
            _emptyHistoryBox('Belum ada data Pirolisis BBM.')
          else
            ..._piroHistory.map((p) => _historyTile(
                  title: '${p.tanggalDisplay} • ${p.feedPlastik}',
                  subtitle: '${p.perusahaanNama.isNotEmpty ? '${p.perusahaanNama} • ' : ''}Total BBM: ${p.hasilTotalLiter.toStringAsFixed(1)} L • Stok Akhir: ${p.stockAkhirLiter.toStringAsFixed(1)} L',
                  onEdit: () => _startEditPiro(p),
                  onDelete: () => _confirmDeleteItem('Pirolisis ${p.tanggalDisplay}', () => PlasticutService.deletePirolisis(p.id)),
                )),
        ] else ...[
          if (_pickupHistory.isEmpty)
            _emptyHistoryBox('Belum ada data Titik Pengambilan.')
          else
            ..._pickupHistory.map((pk) => _historyTile(
                  title: '${pk.tanggalDisplay} • ${pk.lokasiPengambilan}',
                  subtitle: '${pk.statusDiambil ? 'Sudah Diambil' : 'Belum Diambil'}${pk.fotoBuktiPath.isNotEmpty ? ' • Foto Terlampir' : ''}',
                  onEdit: () => _startEditPickup(pk),
                  onDelete: () => _confirmDeleteItem('${pk.tanggalDisplay} (${pk.lokasiPengambilan})', () => PlasticutService.deletePickup(pk.id)),
                )),
        ],
      ],
    );
  }

  Widget _emptyHistoryBox(String msg) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Center(child: Text(msg, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)))),
      );

  Widget _historyTile({
    required String title,
    required String subtitle,
    required VoidCallback onEdit,
    required VoidCallback onDelete,
  }) =>
      Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: const [BoxShadow(color: Color(0x060F172A), blurRadius: 10, offset: Offset(0, 3))],
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDFA),
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(Icons.description_outlined, size: 19, color: _kTeal),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: _kNavy)),
                  const SizedBox(height: 3),
                  Text(subtitle, style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
                ],
              ),
            ),
            const SizedBox(width: 6),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onEdit,
              child: Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: const Color(0xFFE0F2FE),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.edit_outlined, size: 17, color: _kSky),
              ),
            ),
            const SizedBox(width: 6),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onDelete,
              child: Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEE2E2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.delete_outline_rounded, size: 17, color: Color(0xFFDC2626)),
              ),
            ),
          ],
        ),
      );
}

// ============================================================================
// TAB 3: REPORT ANALISA (OUTPUT SESUAI 4 FILE EXCEL + PDF EXPORT)
// ============================================================================

class _ReportAnalisaTab extends StatefulWidget {
  final PlasticutMasterBundle masters;
  final int month;
  final int year;
  final String companyFilter;
  final List<PlasticutLaporanRecord> laporanList;
  final List<PlasticutLogBokRecord> logBokList;
  final List<PlasticutPickupRecord> pickupList;
  final List<PlasticutPirolisisRecord> pirolisisList;
  final void Function(int month, int year, String company) onFilterChanged;
  final VoidCallback onRefresh;

  const _ReportAnalisaTab({
    required this.masters,
    required this.month,
    required this.year,
    required this.companyFilter,
    required this.laporanList,
    required this.logBokList,
    required this.pickupList,
    required this.pirolisisList,
    required this.onFilterChanged,
    required this.onRefresh,
  });

  @override
  State<_ReportAnalisaTab> createState() => _ReportAnalisaTabState();
}

class _ReportAnalisaTabState extends State<_ReportAnalisaTab> {
  // 0: Pirolisis, 1: Anorganik, 2: Organik, 3: Residu, 4: Laporan Aksi
  int _reportType = 0;

  static const _monthNames = [
    'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
    'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember',
  ];

  Future<void> _exportPdf() async {
    final doc = pw.Document();
    final periodText = '${_monthNames[widget.month - 1]} ${widget.year}';

    if (_reportType == 0) {
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4.landscape,
          build: (_) => [
            pw.Text('LAPORAN KEGIATAN MESIN PIROLISIS', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
            pw.Text('Periode: $periodText', style: const pw.TextStyle(fontSize: 10)),
            pw.SizedBox(height: 10),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
              cellStyle: const pw.TextStyle(fontSize: 8),
              headers: ['Tanggal', 'Perusahaan', 'Feed Plastik', 'Jenis Plastik', 'Solar', 'Minyak', 'Bensin', 'Total', 'Stock Awal', 'Digunakan', 'Stock Akhir', 'Keterangan'],
              data: widget.pirolisisList
                  .map((p) => [
                        p.tanggalDisplay,
                        p.perusahaanNama.isNotEmpty ? p.perusahaanNama : '-',
                        p.feedPlastik,
                        p.jenisPlastik,
                        p.hasilSolarLiter.toStringAsFixed(1),
                        p.hasilMinyakLiter.toStringAsFixed(1),
                        p.hasilBensinLiter.toStringAsFixed(1),
                        p.hasilTotalLiter.toStringAsFixed(1),
                        p.stockAwalLiter.toStringAsFixed(1),
                        p.digunakanLiter.toStringAsFixed(1),
                        p.stockAkhirLiter.toStringAsFixed(1),
                        p.keteranganPenggunaan,
                      ])
                  .toList(),
            ),
          ],
        ),
      );
    } else {
      final jenisLabel = _reportType == 1
          ? 'Anorganik (kg/hari)'
          : (_reportType == 2 ? 'Organik (kg/hari)' : 'Residu (kg/hari)');
      final rows = widget.logBokList.where((b) {
        if (_reportType == 1) return b.sampahAnorganikKg > 0;
        if (_reportType == 2) return b.sampahOrganikKg > 0;
        return b.sampahResiduKg > 0;
      }).toList();

      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          build: (_) => [
            pw.Text('Pencatatan Pengangkutan Sampah Terpilah', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
            pw.Text('Periode: $periodText • Perusahaan: ${widget.companyFilter.isEmpty ? "PT INDEXIM COALINDO" : widget.companyFilter}',
                style: const pw.TextStyle(fontSize: 9.5)),
            pw.SizedBox(height: 10),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
              cellStyle: const pw.TextStyle(fontSize: 8),
              headers: ['No', 'Tanggal', jenisLabel, 'Kendaraan', 'Petugas', 'Tujuan Akhir'],
              data: rows.asMap().entries.map((e) {
                final b = e.value;
                final val = _reportType == 1
                    ? b.sampahAnorganikKg
                    : (_reportType == 2 ? b.sampahOrganikKg : b.sampahResiduKg);
                return [
                  '${e.key + 1}',
                  b.tanggalDisplay,
                  val.toStringAsFixed(2),
                  b.kendaraanJenis.isNotEmpty ? b.kendaraanJenis : '-',
                  b.petugasNama.isNotEmpty ? b.petugasNama : '-',
                  b.tujuanAkhir.isNotEmpty ? b.tujuanAkhir : '-',
                ];
              }).toList(),
            ),
            pw.SizedBox(height: 24),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(children: [
                  pw.Text('Dibuat Oleh,', style: const pw.TextStyle(fontSize: 8.5)),
                  pw.SizedBox(height: 28),
                  pw.Text('Aminah Iriani', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                  pw.Text('SPV Environmental', style: const pw.TextStyle(fontSize: 8)),
                ]),
                pw.Column(children: [
                  pw.Text('Diperiksa Oleh,', style: const pw.TextStyle(fontSize: 8.5)),
                  pw.SizedBox(height: 28),
                  pw.Text('Albertus Arief Wibisono', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                  pw.Text('SPT Environmental', style: const pw.TextStyle(fontSize: 8)),
                ]),
                pw.Column(children: [
                  pw.Text('Disetujui Oleh,', style: const pw.TextStyle(fontSize: 8.5)),
                  pw.SizedBox(height: 28),
                  pw.Text('Aristya Ferdian', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                  pw.Text('Manager Environmental', style: const pw.TextStyle(fontSize: 8)),
                ]),
              ],
            ),
          ],
        ),
      );
    }

    await Printing.sharePdf(
      bytes: await doc.save(),
      filename: 'Plasticut_Report_${widget.month}_${widget.year}.pdf',
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalOrg = widget.logBokList.fold<double>(0, (s, e) => s + e.sampahOrganikKg);
    final totalAnorg = widget.logBokList.fold<double>(0, (s, e) => s + e.sampahAnorganikKg);
    final totalRes = widget.logBokList.fold<double>(0, (s, e) => s + e.sampahResiduKg);
    final totalBbm = widget.pirolisisList.fold<double>(0, (s, e) => s + e.hasilTotalLiter);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Filter Card
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE2E8F0))),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: widget.month,
                      decoration: _inputDeco('Bulan'),
                      items: List.generate(12, (i) => DropdownMenuItem(value: i + 1, child: Text(_monthNames[i]))),
                      onChanged: (v) {
                        if (v != null) widget.onFilterChanged(v, widget.year, widget.companyFilter);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: widget.year,
                      decoration: _inputDeco('Tahun'),
                      items: [2025, 2026, 2027, 2028].map((y) => DropdownMenuItem(value: y, child: Text('$y'))).toList(),
                      onChanged: (v) {
                        if (v != null) widget.onFilterChanged(widget.month, v, widget.companyFilter);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: (widget.companyFilter.isEmpty ||
                              widget.masters.activeCompanies.contains(widget.companyFilter))
                          ? widget.companyFilter
                          : '',
                      isExpanded: true,
                      decoration: _inputDeco('Perusahaan'),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('Semua Perusahaan')),
                        ...widget.masters.activeCompanies.map((c) => DropdownMenuItem(value: c, child: Text(c))),
                      ],
                      onChanged: (v) => widget.onFilterChanged(widget.month, widget.year, v ?? ''),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: _exportPdf,
                    style: ElevatedButton.styleFrom(backgroundColor: _kNavy, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14)),
                    icon: const Icon(Icons.picture_as_pdf_rounded, size: 17),
                    label: const Text('PDF', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // KPI Summary Strip
        Row(
          children: [
            Expanded(child: _statBox('Anorganik', '${totalAnorg.toStringAsFixed(1)} kg', _kSky)),
            const SizedBox(width: 6),
            Expanded(child: _statBox('Organik', '${totalOrg.toStringAsFixed(1)} kg', _kEmerald)),
            const SizedBox(width: 6),
            Expanded(child: _statBox('Residu', '${totalRes.toStringAsFixed(1)} kg', _kAmber)),
            const SizedBox(width: 6),
            Expanded(child: _statBox('Hasil BBM', '${totalBbm.toStringAsFixed(1)} L', const Color(0xFF7C3AED))),
          ],
        ),
        const SizedBox(height: 12),

        // Report Selector Chips (sesuai 4 Excel + Rekap Aksi)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _reportChip(0, 'Mesin Pirolisis', _kAmber),
              const SizedBox(width: 6),
              _reportChip(1, 'Sampah Anorganik', _kSky),
              const SizedBox(width: 6),
              _reportChip(2, 'Sampah Organik', _kEmerald),
              const SizedBox(width: 6),
              _reportChip(3, 'Sampah Residu', const Color(0xFF64748B)),
              const SizedBox(width: 6),
              _reportChip(4, 'Laporan Aksi (${widget.laporanList.length})', _kTeal),
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (_reportType == 0) _buildPirolisisTable() else if (_reportType <= 3) _buildSampahTable() else _buildLaporanAksiList(),
      ],
    );
  }

  Widget _reportChip(int idx, String label, Color color) {
    final sel = _reportType == idx;
    return ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: sel ? Colors.white : _kNavy)),
      selected: sel,
      selectedColor: color,
      onSelected: (_) => setState(() => _reportType = idx),
    );
  }

  Widget _buildPirolisisTable() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE2E8F0))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('LAPORAN KEGIATAN MESIN PIROLISIS', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: _kNavy)),
          Text('Bulan ${_monthNames[widget.month - 1]} ${widget.year}', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
          const SizedBox(height: 10),
          if (widget.pirolisisList.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(child: Text('Belum ada data Pirolisis pada periode ini.', style: TextStyle(fontSize: 12, color: Color(0xFF64748B)))),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
                columnSpacing: 14,
                columns: const [
                  DataColumn(label: Text('Tanggal', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                  DataColumn(label: Text('Perusahaan', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                  DataColumn(label: Text('Feed Plastik', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                  DataColumn(label: Text('Jenis Plastik', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                  DataColumn(label: Text('Solar (L)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                  DataColumn(label: Text('Minyak (L)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                  DataColumn(label: Text('Bensin (L)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                  DataColumn(label: Text('Total (L)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                  DataColumn(label: Text('Stock Awal', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                  DataColumn(label: Text('Digunakan', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                  DataColumn(label: Text('Stock Akhir', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                  DataColumn(label: Text('Keterangan', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                  DataColumn(label: Text('Aksi', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                ],
                rows: widget.pirolisisList.map((p) {
                  return DataRow(cells: [
                    DataCell(Text(p.tanggalDisplay, style: const TextStyle(fontSize: 11))),
                    DataCell(Text(p.perusahaanNama.isNotEmpty ? p.perusahaanNama : '-', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _kNavy))),
                    DataCell(Text(p.feedPlastik, style: const TextStyle(fontSize: 11))),
                    DataCell(Text(p.jenisPlastik, style: const TextStyle(fontSize: 11))),
                    DataCell(Text(p.hasilSolarLiter.toStringAsFixed(1), style: const TextStyle(fontSize: 11))),
                    DataCell(Text(p.hasilMinyakLiter.toStringAsFixed(1), style: const TextStyle(fontSize: 11))),
                    DataCell(Text(p.hasilBensinLiter.toStringAsFixed(1), style: const TextStyle(fontSize: 11))),
                    DataCell(Text(p.hasilTotalLiter.toStringAsFixed(1), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _kAmber))),
                    DataCell(Text(p.stockAwalLiter.toStringAsFixed(1), style: const TextStyle(fontSize: 11))),
                    DataCell(Text(p.digunakanLiter.toStringAsFixed(1), style: const TextStyle(fontSize: 11))),
                    DataCell(Text(p.stockAkhirLiter.toStringAsFixed(1), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _kEmerald))),
                    DataCell(Text(p.keteranganPenggunaan, style: const TextStyle(fontSize: 11))),
                    DataCell(IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, size: 16, color: Color(0xFFDC2626)),
                      onPressed: () async {
                        await PlasticutService.deletePirolisis(p.id);
                        widget.onRefresh();
                      },
                    )),
                  ]);
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSampahTable() {
    final jenisLabel = _reportType == 1
        ? 'Anorganik (kg/hari)'
        : (_reportType == 2 ? 'Organik (kg/hari)' : 'Residu (kg/hari)');
    final rows = widget.logBokList.where((b) {
      if (_reportType == 1) return b.sampahAnorganikKg > 0;
      if (_reportType == 2) return b.sampahOrganikKg > 0;
      return b.sampahResiduKg > 0;
    }).toList();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE2E8F0))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Pencatatan Pengangkutan Sampah Terpilah', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: _kNavy)),
          Text('${_monthNames[widget.month - 1]} ${widget.year} • ${widget.companyFilter.isEmpty ? "PT INDEXIM COALINDO" : widget.companyFilter}',
              style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
          const SizedBox(height: 10),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(child: Text('Belum ada data pengangkutan pada periode ini.', style: TextStyle(fontSize: 12, color: Color(0xFF64748B)))),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
                columnSpacing: 14,
                columns: [
                  const DataColumn(label: Text('No', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                  const DataColumn(label: Text('Tanggal', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                  DataColumn(label: Text(jenisLabel, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                  const DataColumn(label: Text('Area', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                  const DataColumn(label: Text('Kendaraan', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                  const DataColumn(label: Text('Petugas', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                  const DataColumn(label: Text('Tujuan Akhir', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                  const DataColumn(label: Text('Aksi', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                ],
                rows: rows.asMap().entries.map((e) {
                  final b = e.value;
                  final val = _reportType == 1
                      ? b.sampahAnorganikKg
                      : (_reportType == 2 ? b.sampahOrganikKg : b.sampahResiduKg);
                  return DataRow(cells: [
                    DataCell(Text('${e.key + 1}', style: const TextStyle(fontSize: 11))),
                    DataCell(Text(b.tanggalDisplay, style: const TextStyle(fontSize: 11))),
                    DataCell(Text(val.toStringAsFixed(2), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _kNavy))),
                    DataCell(Text(b.area, style: const TextStyle(fontSize: 11))),
                    DataCell(Text(b.kendaraanJenis.isNotEmpty ? b.kendaraanJenis : '-', style: const TextStyle(fontSize: 11))),
                    DataCell(Text(b.petugasNama.isNotEmpty ? b.petugasNama : '-', style: const TextStyle(fontSize: 11))),
                    DataCell(Text(b.tujuanAkhir.isNotEmpty ? b.tujuanAkhir : '-', style: const TextStyle(fontSize: 11))),
                    DataCell(IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, size: 16, color: Color(0xFFDC2626)),
                      onPressed: () async {
                        await PlasticutService.deleteLogBok(b.id);
                        widget.onRefresh();
                      },
                    )),
                  ]);
                }).toList(),
              ),
            ),
          const Divider(height: 22),
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(child: Text('Dibuat Oleh:\nAminah Iriani\n(SPV Environmental)', style: TextStyle(fontSize: 9.5, color: Color(0xFF475569)))),
              Expanded(child: Text('Diperiksa Oleh:\nAlbertus Arief Wibisono\n(SPT Environmental)', style: TextStyle(fontSize: 9.5, color: Color(0xFF475569)))),
              Expanded(child: Text('Disetujui Oleh:\nAristya Ferdian\n(Manager Environmental)', style: TextStyle(fontSize: 9.5, color: Color(0xFF475569)))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLaporanAksiList() {
    if (widget.laporanList.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Belum ada Laporan Aksi Lingkungan.', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
        ),
      );
    }
    return Column(
      children: widget.laporanList.map((l) {
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE2E8F0))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('${l.organisasi} • ${l.departemen}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _kNavy)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFDC2626)),
                    onPressed: () async {
                      await PlasticutService.deleteLaporan(l.id);
                      widget.onRefresh();
                    },
                  ),
                ],
              ),
              Text('Lokasi: ${l.lokasi} • Periode: ${l.periode}', style: const TextStyle(fontSize: 11, color: Color(0xFF475569))),
              const SizedBox(height: 4),
              Text(
                'Dikurangi: ${l.totalDikurangiKg.toStringAsFixed(2)} kg (${l.persentasePengurangan}) • Dikumpulkan: ${l.kumpulJumlahKg.toStringAsFixed(2)} kg',
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _kEmerald),
              ),
              Text('Dibuat oleh: ${l.dibuatOleh} (${l.createdAt})', style: const TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8))),
            ],
          ),
        );
      }).toList(),
    );
  }
}

// ============================================================================
// SHARED UI HELPERS
// ============================================================================

InputDecoration _inputDeco(String label, {String? hint}) => InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _kTeal, width: 1.5)),
    );

Widget _sectionCard({required String step, required String title, required Color accent, required Widget child}) {
  return Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0xFFE2E8F0)),
      boxShadow: const [BoxShadow(color: Color(0x080F172A), blurRadius: 14, offset: Offset(0, 4))],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(7)),
              child: Text(step, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: accent)),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _kNavy))),
          ],
        ),
        const SizedBox(height: 12),
        child,
      ],
    ),
  );
}

Widget _statBox(String label, String value, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color)),
          const SizedBox(height: 2),
          Text(value, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: color)),
        ],
      ),
    );

Widget _datePickerBox(String label, DateTime value, ValueChanged<DateTime> onPicked, BuildContext context) => InkWell(
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: value,
          firstDate: DateTime(2024),
          lastDate: DateTime(2030),
        );
        if (picked != null) onPicked(picked);
      },
      child: InputDecorator(
        decoration: _inputDeco(label),
        child: Row(
          children: [
            const Icon(Icons.calendar_today_rounded, size: 15, color: _kTeal),
            const SizedBox(width: 8),
            Text(DateFormat('dd MMM yyyy').format(value), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _kNavy)),
          ],
        ),
      ),
    );

Future<List<PlasticutPlasticType>?> _showPlasticMultiPicker(
  BuildContext context,
  List<PlasticutPlasticType> options, {
  List<String> initialSelectedCodes = const [],
}) async {
  final selected = <String>{...initialSelectedCodes};
  return showModalBottomSheet<List<PlasticutPlasticType>>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (ctx) => StatefulBuilder(
      builder: (_, setModalState) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 12),
            const Text('Pilih Jenis Sampah Plastik', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _kNavy)),
            const SizedBox(height: 4),
            const Text('Bisa memilih lebih dari satu jenis plastik', style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
            const SizedBox(height: 10),
            ...options.map((p) {
              final checked = selected.contains(p.kode);
              return CheckboxListTile(
                value: checked,
                activeColor: _kTeal,
                contentPadding: EdgeInsets.zero,
                title: Text('${p.kode} • ${p.nama}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _kNavy)),
                subtitle: Text(p.contoh, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                onChanged: (v) => setModalState(() {
                  if (v == true) {
                    selected.add(p.kode);
                  } else {
                    selected.remove(p.kode);
                  }
                }),
              );
            }),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: _kTeal, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 12)),
                onPressed: () {
                  final res = options.where((p) => selected.contains(p.kode)).toList();
                  Navigator.of(ctx).pop(res);
                },
                child: const Text('Terapkan Pilihan', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
