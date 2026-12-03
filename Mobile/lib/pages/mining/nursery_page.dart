import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import '../../services/nursery_service.dart';

const Color _kEmerald = Color(0xFF059669);
const Color _kNavy = Color(0xFF0F172A);
const Color _kSky = Color(0xFF0284C7);
const Color _kAmber = Color(0xFFD97706);

class NurseryPage extends StatefulWidget {
  const NurseryPage({super.key});

  @override
  State<NurseryPage> createState() => _NurseryPageState();
}

class _NurseryPageState extends State<NurseryPage> {
  NurseryMasterBundle _masters = NurseryMasterBundle.defaultFallback();
  List<NurseryCompanyOption> _companies = [];
  bool _loading = true;
  String _historyFilter = 'Semua';
  final List<NurserySubmissionRecord> _submissions = [];

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  Future<void> _loadInitial() async {
    final results = await Future.wait([
      NurseryService.fetchMasters(),
      NurseryService.fetchCompanies(),
      NurseryService.fetchRecentSubmissions(),
    ]);
    if (!mounted) return;
    setState(() {
      _masters = results[0] as NurseryMasterBundle;
      _companies = results[1] as List<NurseryCompanyOption>;
      _submissions
        ..clear()
        ..addAll(results[2] as List<NurserySubmissionRecord>);
      _loading = false;
    });
  }

  Future<void> _openForm(Widget page) async {
    final res = await Navigator.push<NurserySubmissionRecord>(
      context,
      MaterialPageRoute(builder: (_) => page),
    );
    if (res != null && mounted) {
      setState(() => _submissions.insert(0, res));
    }
  }

  List<NurserySubmissionRecord> get _filteredHistory {
    if (_historyFilter == 'Semua') return _submissions;
    return _submissions.where((s) => s.status.toLowerCase().contains(_historyFilter.toLowerCase())).toList();
  }

  @override
  Widget build(BuildContext context) {
    final pendingCount = _submissions.where((s) => s.status.contains('Pending')).length;
    final approvedCount = _submissions.where((s) => s.status.contains('Approved')).length;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: _kNavy),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Reklamasi & Nursery',
              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: _kNavy),
            ),
            Text(
              'ONE MONSTERA • X-MINE ENVIRO',
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: _kEmerald),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Muat Ulang',
            icon: const Icon(Icons.refresh_rounded, color: _kNavy),
            onPressed: _loadInitial,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _kEmerald))
          : RefreshIndicator(
              onRefresh: _loadInitial,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // Executive Summary Header Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF064E3B), Color(0xFF059669)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                          color: _kEmerald.withValues(alpha: 0.25),
                          blurRadius: 14,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(Icons.eco_rounded, color: Colors.white, size: 24),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Pelaporan Nursery & Revegetasi',
                                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: Colors.white),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    'Pilih jenis input laporan lapangan atau cek riwayat pengajuan',
                                    style: TextStyle(fontSize: 11, color: Color(0xFFD1FAE5)),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            _heroStat('Total Input', '${_submissions.length}'),
                            const SizedBox(width: 8),
                            _heroStat('Pending SPV', '$pendingCount'),
                            const SizedBox(width: 8),
                            _heroStat('Approved', '$approvedCount'),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 18),
                  const Text(
                    'Pilih Jenis Input',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: _kNavy),
                  ),
                  const SizedBox(height: 10),

                  _actionCard(
                    icon: Icons.forest_rounded,
                    color: _kEmerald,
                    title: 'Input Revegetasi (P0 / P1 / P2)',
                    subtitle: 'Penanaman Pionir, Primer, Covercrop & Pemeliharaan Blok STL',
                    badge: 'LAPANGAN',
                    onTap: () => _openForm(_RevegetasiFormPage(masters: _masters, companies: _companies)),
                  ),
                  const SizedBox(height: 10),
                  _actionCard(
                    icon: Icons.spa_rounded,
                    color: _kSky,
                    title: 'Input Nursery Harian',
                    subtitle: 'Produksi / Penyapihan, Bibit Keluar, Bibit Mati & Sensus',
                    badge: 'NURSERY',
                    onTap: () => _openForm(_NurseryTxFormPage(masters: _masters, companies: _companies)),
                  ),
                  const SizedBox(height: 10),
                  _actionCard(
                    icon: Icons.assignment_turned_in_rounded,
                    color: _kAmber,
                    title: 'Permintaan Bibit & Material',
                    subtitle: 'Pengajuan Non-Reklamasi, CSR, Penghijauan Camp & Kantor',
                    badge: 'REQUEST',
                    onTap: () => _openForm(_PermintaanBibitFormPage(masters: _masters, companies: _companies)),
                  ),

                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Riwayat Input Data',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: _kNavy),
                      ),
                      Text(
                        '${_filteredHistory.length} data',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: ['Semua', 'Pending SPV', 'Verified SPV', 'Approved', 'Draft'].map((f) {
                        final sel = _historyFilter == f;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(f),
                            selected: sel,
                            selectedColor: _kNavy,
                            backgroundColor: Colors.white,
                            labelStyle: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: sel ? Colors.white : const Color(0xFF475569),
                            ),
                            onSelected: (_) => setState(() => _historyFilter = f),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 10),

                  if (_filteredHistory.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: const Column(
                        children: [
                          Icon(Icons.inbox_rounded, size: 38, color: Color(0xFF94A3B8)),
                          SizedBox(height: 8),
                          Text(
                            'Belum ada riwayat input pada filter ini.\nPilih salah satu menu input di atas untuk memulai.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    )
                  else
                    ..._filteredHistory.map(_buildHistoryCard),
                ],
              ),
            ),
    );
  }

  Widget _heroStat(String label, String val) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFFD1FAE5), fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(val, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Colors.white)),
          ],
        ),
      ),
    );
  }

  Widget _actionCard({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required String badge,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: const [BoxShadow(color: Color(0x06000000), blurRadius: 8, offset: Offset(0, 2))],
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(badge, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: color)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _kNavy)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Color(0xFF94A3B8)),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryCard(NurserySubmissionRecord s) {
    Color badgeColor = _kAmber;
    if (s.status.contains('Approved')) badgeColor = _kEmerald;
    if (s.status.contains('Verified')) badgeColor = _kSky;
    if (s.status.contains('Draft')) badgeColor = const Color(0xFF64748B);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                decoration: BoxDecoration(
                  color: _kEmerald.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(s.modul, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: _kEmerald)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(s.tanggal, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(s.status, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: badgeColor)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(s.lokasi, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _kNavy)),
          const SizedBox(height: 2),
          Text(s.ringkasan, style: const TextStyle(fontSize: 11.5, color: Color(0xFF334155))),
          const SizedBox(height: 4),
          Text('Pelaksana: ${s.pelaksana} • ${s.id}', style: const TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8))),
        ],
      ),
    );
  }
}

// ============================================================================
// SHARED SEARCHABLE PICKERS (PERUSAHAAN & KARYAWAN / CREW)
// ============================================================================

Future<NurseryCompanyOption?> _showCompanySearchSheet(
  BuildContext context,
  List<NurseryCompanyOption> companies,
) {
  String q = '';
  return showModalBottomSheet<NurseryCompanyOption>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) {
        final filtered = companies.where((c) {
          if (q.isEmpty) return true;
          final ql = q.toLowerCase();
          return c.nama.toLowerCase().contains(ql) || c.kode.toLowerCase().contains(ql);
        }).toList();
        return DraggableScrollableSheet(
          initialChildSize: 0.65,
          maxChildSize: 0.9,
          minChildSize: 0.4,
          expand: false,
          builder: (_, ctrl) => Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(color: const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Pilih Perusahaan Pelaksana', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: _kNavy)),
                const SizedBox(height: 10),
                TextField(
                  autofocus: true,
                  onChanged: (v) => setSheetState(() => q = v),
                  decoration: _sharedInputDeco('Cari nama atau kode perusahaan...').copyWith(
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  ),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: ListView.builder(
                    controller: ctrl,
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final c = filtered[i];
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: _kEmerald.withValues(alpha: 0.12),
                          child: const Icon(Icons.business_rounded, color: _kEmerald, size: 18),
                        ),
                        title: Text(c.nama, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                        subtitle: c.kode.isNotEmpty ? Text('Kode: ${c.kode}', style: const TextStyle(fontSize: 11)) : null,
                        onTap: () => Navigator.of(ctx).pop(c),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<NurseryEmployeeOption?> _showEmployeeSearchSheet(BuildContext context, {String title = 'Cari Karyawan / Crew'}) {
  return showModalBottomSheet<NurseryEmployeeOption>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => _EmployeeSearchSheetContent(title: title),
  );
}

class _EmployeeSearchSheetContent extends StatefulWidget {
  final String title;
  const _EmployeeSearchSheetContent({required this.title});

  @override
  State<_EmployeeSearchSheetContent> createState() => _EmployeeSearchSheetContentState();
}

class _EmployeeSearchSheetContentState extends State<_EmployeeSearchSheetContent> {
  List<NurseryEmployeeOption> _items = [];
  bool _loading = true;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _search('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _search(String q) async {
    setState(() => _loading = true);
    final res = await NurseryService.searchEmployees(q);
    if (!mounted) return;
    setState(() {
      _items = res;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      maxChildSize: 0.92,
      minChildSize: 0.45,
      expand: false,
      builder: (_, ctrl) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(color: const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 12),
            Text(widget.title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: _kNavy)),
            const SizedBox(height: 10),
            TextField(
              autofocus: true,
              onChanged: (v) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 320), () => _search(v));
              },
              decoration: _sharedInputDeco('Ketik NIK, Nama, atau Perusahaan...').copyWith(
                prefixIcon: const Icon(Icons.person_search_rounded, size: 20),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(color: _kEmerald))
                  : _items.isEmpty
                      ? const Center(
                          child: Text('Karyawan tidak ditemukan.', style: TextStyle(color: Color(0xFF64748B))),
                        )
                      : ListView.builder(
                          controller: ctrl,
                          itemCount: _items.length,
                          itemBuilder: (_, i) {
                            final e = _items[i];
                            return ListTile(
                              leading: CircleAvatar(
                                backgroundColor: _kSky.withValues(alpha: 0.12),
                                child: const Icon(Icons.person_rounded, color: _kSky, size: 18),
                              ),
                              title: Text(e.nama, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                              subtitle: Text('${e.nik} • ${e.jabatan} • ${e.perusahaan}', style: const TextStyle(fontSize: 11)),
                              onTap: () => Navigator.of(context).pop(e),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// FORM 1: INPUT REVEGETASI (P0 / P1 / P2)
// ============================================================================

class _RevegetasiFormPage extends StatefulWidget {
  final NurseryMasterBundle masters;
  final List<NurseryCompanyOption> companies;
  const _RevegetasiFormPage({required this.masters, required this.companies});

  @override
  State<_RevegetasiFormPage> createState() => _RevegetasiFormPageState();
}

class _RevegetasiFormPageState extends State<_RevegetasiFormPage> {
  DateTime _date = DateTime.now();
  NurseryIdName? _pit;
  NurseryLocationMaster? _loc;
  NurseryCompanyOption? _selectedCompany;
  final List<NurseryEmployeeOption> _crewMembers = [];
  final _workersCtrl = TextEditingController(text: '10');
  final _hoursCtrl = TextEditingController(text: '8.0');
  NurseryIdName? _jobType;
  final _luasCtrl = TextEditingController();
  String _speciesCat = 'Pionir';
  final List<_DynamicAssetRow> _rows = [];
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _pit = widget.masters.pits.isNotEmpty ? widget.masters.pits.first : null;
    _loc = _filteredLocs.isNotEmpty ? _filteredLocs.first : null;
    _selectedCompany = widget.companies.isNotEmpty ? widget.companies.first : null;
    _jobType = widget.masters.jobTypes.isNotEmpty ? widget.masters.jobTypes.first : null;
    if (widget.masters.species.isNotEmpty) {
      _rows.add(_DynamicAssetRow(isMaterial: false, species: widget.masters.species.first));
    }
  }

  @override
  void dispose() {
    _workersCtrl.dispose();
    _hoursCtrl.dispose();
    _luasCtrl.dispose();
    for (final r in _rows) {
      r.qtyCtrl.dispose();
    }
    super.dispose();
  }

  List<NurseryLocationMaster> get _filteredLocs {
    if (_pit == null) return widget.masters.locations;
    final list = widget.masters.locations.where((l) => l.pitId == _pit!.id || l.kodePit == _pit!.kode).toList();
    return list.isNotEmpty ? list : widget.masters.locations;
  }

  int _isoWeek(DateTime d) {
    final firstJan = DateTime(d.year, 1, 1);
    return ((d.difference(firstJan).inDays + firstJan.weekday) / 7).ceil().clamp(1, 53);
  }

  Future<void> _addCrewMember() async {
    final emp = await _showEmployeeSearchSheet(context, title: 'Pilih Crew / Karyawan');
    if (emp != null && !_crewMembers.any((c) => c.nik == emp.nik)) {
      setState(() {
        _crewMembers.add(emp);
        _workersCtrl.text = '${_crewMembers.length}';
      });
    }
  }

  Future<void> _submit({bool isDraft = false}) async {
    if (_loc == null || _jobType == null || _selectedCompany == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lengkapi lokasi blok, perusahaan pelaksana, dan jenis pekerjaan'), backgroundColor: Color(0xFFDC2626)),
      );
      return;
    }
    final luas = double.tryParse(_luasCtrl.text.replaceAll(',', '.')) ?? 0;
    final details = _rows
        .where((r) => (double.tryParse(r.qtyCtrl.text) ?? 0) > 0)
        .map((r) => {
              'spesiesId': r.species?.spesiesId,
              'namaItem': r.species?.namaSpesies,
              'jumlah': double.tryParse(r.qtyCtrl.text) ?? 0,
              'satuan': r.species?.satuan ?? 'Batang',
            })
        .toList();

    if (details.isEmpty && luas <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Isi luas pekerjaan (Ha) atau minimal 1 rincian spesies'), backgroundColor: Color(0xFFDC2626)),
      );
      return;
    }

    final totalQty = details.fold<double>(0, (a, b) => a + ((b['jumlah'] as num?)?.toDouble() ?? 0));
    final crewText = _crewMembers.isNotEmpty
        ? _crewMembers.map((c) => '${c.nama} (${c.nik})').join(', ')
        : 'Crew Lapangan';

    setState(() => _submitting = true);
    try {
      await NurseryService.submitRevegetasi({
        'tanggal': DateFormat('yyyy-MM-dd').format(_date),
        'weekNo': _isoWeek(_date),
        'lokasiId': _loc!.lokasiId,
        'perusahaan': _selectedCompany!.nama,
        'crew': crewText,
        'jumlahPekerja': int.tryParse(_workersCtrl.text) ?? 0,
        'jamKerja': double.tryParse(_hoursCtrl.text) ?? 8.0,
        'pekerjaanId': _jobType!.id,
        'luasDikerjakanHa': luas,
        'statusApproval': isDraft ? 'Draft' : 'Pending SPV',
        'details': details,
      });
    } catch (_) {}

    if (!mounted) return;
    Navigator.of(context).pop(
      NurserySubmissionRecord(
        id: 'REV-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}',
        modul: 'Revegetasi',
        tanggal: DateFormat('dd MMM yyyy').format(_date),
        lokasi: _loc!.displayLabel,
        ringkasan: '${_jobType!.nama} • ${luas.toStringAsFixed(2)} Ha • ${totalQty.toStringAsFixed(0)} btg',
        status: isDraft ? 'Draft' : 'Pending SPV',
        pelaksana: _selectedCompany!.nama,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final locs = _filteredLocs;
    final spList = widget.masters.species.where((s) => s.kategori == _speciesCat).toList();

    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: _kNavy,
        title: const Text('Input Revegetasi (P0/P1/P2)', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _formCard(
            'A. Waktu & Lokasi Blok STL',
            Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: _dateSelector('Tanggal', _date, (d) => setState(() => _date = d), context),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: InputDecorator(
                        decoration: _sharedInputDeco('Week'),
                        child: Text('W${_isoWeek(_date)} • ${_date.year}', style: const TextStyle(fontWeight: FontWeight.w800, color: _kEmerald)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<NurseryIdName>(
                  initialValue: _pit,
                  decoration: _sharedInputDeco('Pit'),
                  items: widget.masters.pits.map((p) => DropdownMenuItem(value: p, child: Text(p.nama))).toList(),
                  onChanged: (v) => setState(() {
                    _pit = v;
                    _loc = _filteredLocs.isNotEmpty ? _filteredLocs.first : null;
                  }),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<NurseryLocationMaster>(
                  initialValue: locs.contains(_loc) ? _loc : (locs.isNotEmpty ? locs.first : null),
                  isExpanded: true,
                  decoration: _sharedInputDeco('Area / Sub-Area / Blok STL'),
                  items: locs.map((l) => DropdownMenuItem(value: l, child: Text(l.displayLabel, overflow: TextOverflow.ellipsis))).toList(),
                  onChanged: (v) => setState(() => _loc = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _formCard(
            'B. Pelaksana (Perusahaan) & Crew (Karyawan)',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _pickerField(
                  label: 'Perusahaan Pelaksana *',
                  value: _selectedCompany?.nama ?? 'Ketuk untuk cari perusahaan...',
                  icon: Icons.business_rounded,
                  onTap: () async {
                    final res = await _showCompanySearchSheet(context, widget.companies);
                    if (res != null) setState(() => _selectedCompany = res);
                  },
                ),
                const SizedBox(height: 10),
                _pickerField(
                  label: 'Tambah Crew dari Data Karyawan',
                  value: _crewMembers.isEmpty ? 'Ketuk untuk cari NIK / Nama karyawan...' : '${_crewMembers.length} karyawan dipilih',
                  icon: Icons.person_search_rounded,
                  onTap: _addCrewMember,
                ),
                if (_crewMembers.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _crewMembers
                        .map((c) => Chip(
                              label: Text('${c.nama} (${c.nik})', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                              deleteIcon: const Icon(Icons.close_rounded, size: 16),
                              onDeleted: () => setState(() {
                                _crewMembers.remove(c);
                                _workersCtrl.text = '${_crewMembers.length}';
                              }),
                            ))
                        .toList(),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _workersCtrl,
                        keyboardType: TextInputType.number,
                        decoration: _sharedInputDeco('Jumlah Pekerja'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _hoursCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: _sharedInputDeco('Jam Kerja'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _formCard(
            'C. Detail Pekerjaan & Spesies',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<NurseryIdName>(
                  initialValue: _jobType,
                  isExpanded: true,
                  decoration: _sharedInputDeco('Jenis Pekerjaan'),
                  items: widget.masters.jobTypes.map((j) => DropdownMenuItem(value: j, child: Text('${j.extra} • ${j.nama}'))).toList(),
                  onChanged: (v) => setState(() => _jobType = v),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _luasCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: _sharedInputDeco('Luas Pekerjaan (Ha)', hint: 'Contoh: 0.93'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: ['Pionir', 'Primer', 'Fruits'].map((cat) {
                    final sel = _speciesCat == cat;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(cat),
                        selected: sel,
                        selectedColor: _kEmerald,
                        labelStyle: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: sel ? Colors.white : _kNavy),
                        onSelected: (_) => setState(() => _speciesCat = cat),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 8),
                ..._rows.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final row = entry.value;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: DropdownButtonFormField<NurserySpeciesMaster>(
                            initialValue: spList.contains(row.species)
                                ? row.species
                                : (spList.isNotEmpty ? spList.first : widget.masters.species.first),
                            isExpanded: true,
                            decoration: _sharedInputDeco('Spesies #${idx + 1}'),
                            items: (spList.isNotEmpty ? spList : widget.masters.species)
                                .map((s) => DropdownMenuItem(value: s, child: Text(s.namaSpesies)))
                                .toList(),
                            onChanged: (v) => setState(() => row.species = v),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextFormField(
                            controller: row.qtyCtrl,
                            keyboardType: TextInputType.number,
                            decoration: _sharedInputDeco('Jumlah', hint: 'Btg'),
                          ),
                        ),
                        if (_rows.length > 1)
                          IconButton(
                            icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFEF4444), size: 20),
                            onPressed: () => setState(() {
                              row.qtyCtrl.dispose();
                              _rows.removeAt(idx);
                            }),
                          ),
                      ],
                    ),
                  );
                }),
                TextButton.icon(
                  onPressed: () => setState(() => _rows.add(_DynamicAssetRow(isMaterial: false, species: spList.isNotEmpty ? spList.first : widget.masters.species.first))),
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 18, color: _kEmerald),
                  label: const Text('Tambah Baris Spesies', style: TextStyle(color: _kEmerald, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _submitting ? null : () => _submit(isDraft: true),
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                  child: const Text('Simpan Draft', style: TextStyle(fontWeight: FontWeight.w700, color: _kNavy)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: ElevatedButton.icon(
                  onPressed: _submitting ? null : () => _submit(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _kEmerald,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.send_rounded, size: 18),
                  label: const Text('Submit ke SPV', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}

// ============================================================================
// FORM 2: INPUT NURSERY HARIAN
// ============================================================================

class _NurseryTxFormPage extends StatefulWidget {
  final NurseryMasterBundle masters;
  final List<NurseryCompanyOption> companies;
  const _NurseryTxFormPage({required this.masters, required this.companies});

  @override
  State<_NurseryTxFormPage> createState() => _NurseryTxFormPageState();
}

class _NurseryTxFormPageState extends State<_NurseryTxFormPage> {
  DateTime _date = DateTime.now();
  NurseryIdName? _txType;
  NurseryCompanyOption? _company;
  NurseryEmployeeOption? _pic;
  NurserySpeciesMaster? _species;
  NurseryLocationMaster? _destLoc;
  final _qtyCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _txType = widget.masters.txTypes.isNotEmpty ? widget.masters.txTypes.first : null;
    _company = widget.companies.isNotEmpty ? widget.companies.first : null;
    _species = widget.masters.species.isNotEmpty ? widget.masters.species.first : null;
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final qty = int.tryParse(_qtyCtrl.text) ?? 0;
    if (_txType == null || _species == null || qty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih jenis transaksi, spesies, dan isi jumlah > 0'), backgroundColor: Color(0xFFDC2626)),
      );
      return;
    }
    setState(() => _submitting = true);
    try {
      await NurseryService.submitNurseryTx({
        'tanggal': DateFormat('yyyy-MM-dd').format(_date),
        'jenisTxId': _txType!.id,
        'perusahaan': _company?.nama,
        'picNik': _pic?.nik,
        'spesiesId': _species!.spesiesId,
        'jumlah': qty,
        'lokasiId': _destLoc?.lokasiId,
        'keterangan': _noteCtrl.text.trim(),
      });
    } catch (_) {}

    if (!mounted) return;
    Navigator.of(context).pop(
      NurserySubmissionRecord(
        id: 'NRS-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}',
        modul: 'Nursery',
        tanggal: DateFormat('dd MMM yyyy').format(_date),
        lokasi: _destLoc?.displayLabel ?? 'Nursery IPM',
        ringkasan: '${_txType!.nama} • ${_species!.namaSpesies} ($qty ${_species!.satuan})',
        status: 'Pending SPV',
        pelaksana: _company?.nama ?? 'Nursery IPM',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: _kNavy,
        title: const Text('Input Nursery Harian', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _formCard(
            'Data Transaksi Nursery',
            Column(
              children: [
                _dateSelector('Tanggal Transaksi', _date, (d) => setState(() => _date = d), context),
                const SizedBox(height: 10),
                DropdownButtonFormField<NurseryIdName>(
                  initialValue: _txType,
                  isExpanded: true,
                  decoration: _sharedInputDeco('Jenis Transaksi'),
                  items: widget.masters.txTypes.map((t) => DropdownMenuItem(value: t, child: Text('[${t.extra}] ${t.nama}'))).toList(),
                  onChanged: (v) => setState(() => _txType = v),
                ),
                const SizedBox(height: 10),
                _pickerField(
                  label: 'Perusahaan Pelaksana',
                  value: _company?.nama ?? 'Pilih perusahaan...',
                  icon: Icons.business_rounded,
                  onTap: () async {
                    final res = await _showCompanySearchSheet(context, widget.companies);
                    if (res != null) setState(() => _company = res);
                  },
                ),
                const SizedBox(height: 10),
                _pickerField(
                  label: 'PIC / Crew Pengawas (Karyawan)',
                  value: _pic != null ? '${_pic!.nama} (${_pic!.nik})' : 'Ketuk untuk cari karyawan...',
                  icon: Icons.person_search_rounded,
                  onTap: () async {
                    final res = await _showEmployeeSearchSheet(context, title: 'Pilih PIC Nursery');
                    if (res != null) setState(() => _pic = res);
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<NurserySpeciesMaster>(
                  initialValue: _species,
                  isExpanded: true,
                  decoration: _sharedInputDeco('Nama Spesies Bibit'),
                  items: widget.masters.species.map((s) => DropdownMenuItem(value: s, child: Text('${s.namaSpesies} (${s.kategori})'))).toList(),
                  onChanged: (v) => setState(() => _species = v),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _qtyCtrl,
                  keyboardType: TextInputType.number,
                  decoration: _sharedInputDeco('Jumlah (${_species?.satuan ?? "Batang"})', hint: 'Contoh: 250'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<NurseryLocationMaster?>(
                  initialValue: _destLoc,
                  isExpanded: true,
                  decoration: _sharedInputDeco('Lokasi Tujuan (Opsional)'),
                  items: [
                    const DropdownMenuItem<NurseryLocationMaster?>(value: null, child: Text('Nursery IPM (Internal)')),
                    ...widget.masters.locations.map((l) => DropdownMenuItem(value: l, child: Text(l.displayLabel))),
                  ],
                  onChanged: (v) => setState(() => _destLoc = v),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _noteCtrl,
                  maxLines: 2,
                  decoration: _sharedInputDeco('Keterangan / Catatan'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: _submitting ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: _kSky,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
            label: const Text('Submit Transaksi Nursery', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// FORM 3: PERMINTAAN BIBIT & MATERIAL
// ============================================================================

class _PermintaanBibitFormPage extends StatefulWidget {
  final NurseryMasterBundle masters;
  final List<NurseryCompanyOption> companies;
  const _PermintaanBibitFormPage({required this.masters, required this.companies});

  @override
  State<_PermintaanBibitFormPage> createState() => _PermintaanBibitFormPageState();
}

class _PermintaanBibitFormPageState extends State<_PermintaanBibitFormPage> {
  final _nameCtrl = TextEditingController();
  final _companyCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _locCtrl = TextEditingController();
  final _luasCtrl = TextEditingController();
  final _coordCtrl = TextEditingController();
  String _program = 'Penghijauan Area Kantor / Camp';
  DateTime _pickupDate = DateTime.now().add(const Duration(days: 3));
  final List<_DynamicAssetRow> _rows = [];
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    if (widget.masters.species.isNotEmpty) {
      _rows.add(_DynamicAssetRow(isMaterial: false, species: widget.masters.species.first));
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _companyCtrl.dispose();
    _phoneCtrl.dispose();
    _locCtrl.dispose();
    _luasCtrl.dispose();
    _coordCtrl.dispose();
    for (final r in _rows) {
      r.qtyCtrl.dispose();
    }
    super.dispose();
  }

  Future<void> _fillGps() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
      final pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
      setState(() => _coordCtrl.text = '${pos.latitude.toStringAsFixed(6)}, ${pos.longitude.toStringAsFixed(6)}');
    } catch (_) {}
  }

  Future<void> _submit() async {
    if (_nameCtrl.text.trim().isEmpty || _locCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nama pemohon dan rencana lokasi wajib diisi'), backgroundColor: Color(0xFFDC2626)),
      );
      return;
    }
    final details = _rows
        .where((r) => (double.tryParse(r.qtyCtrl.text) ?? 0) > 0)
        .map((r) => {
              'jenisAset': r.isMaterial ? 'Pupuk & Kompos' : 'Bibit ${r.species?.kategori ?? "Pionir"}',
              'spesiesId': r.isMaterial ? null : r.species?.spesiesId,
              'materialId': r.isMaterial ? r.material?.materialId : null,
              'jumlahDiminta': double.tryParse(r.qtyCtrl.text) ?? 0,
              'satuan': r.isMaterial ? (r.material?.satuan ?? 'Kg') : (r.species?.satuan ?? 'Batang'),
            })
        .toList();

    if (details.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Isi minimal 1 item permintaan bibit atau material'), backgroundColor: Color(0xFFDC2626)),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      await NurseryService.submitPermintaanBibit({
        'namaPemohon': _nameCtrl.text.trim(),
        'perusahaanInstansi': _companyCtrl.text.trim(),
        'noHp': _phoneCtrl.text.trim(),
        'kategoriProgram': _program,
        'rencanaLokasi': _locCtrl.text.trim(),
        'estimasiLuasHa': double.tryParse(_luasCtrl.text.replaceAll(',', '.')) ?? 0,
        'titikKoordinat': _coordCtrl.text.trim(),
        'tanggalRencanaAmbil': DateFormat('yyyy-MM-dd').format(_pickupDate),
        'details': details,
      });
    } catch (_) {}

    if (!mounted) return;
    Navigator.of(context).pop(
      NurserySubmissionRecord(
        id: 'REQ-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}',
        modul: 'Permintaan Bibit',
        tanggal: DateFormat('dd MMM yyyy').format(DateTime.now()),
        lokasi: _locCtrl.text.trim(),
        ringkasan: '${_nameCtrl.text.trim()} • ${details.length} item ($_program)',
        status: 'Pending SPV',
        pelaksana: _companyCtrl.text.trim().isNotEmpty ? _companyCtrl.text.trim() : 'Internal',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: _kNavy,
        title: const Text('Permintaan Bibit & Material', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _formCard(
            'A. Identitas Pemohon & Perusahaan',
            Column(
              children: [
                TextFormField(
                  controller: _nameCtrl,
                  decoration: _sharedInputDeco('Nama Pemohon *').copyWith(
                    suffixIcon: IconButton(
                      tooltip: 'Cari dari Karyawan',
                      icon: const Icon(Icons.person_search_rounded, color: _kEmerald, size: 20),
                      onPressed: () async {
                        final emp = await _showEmployeeSearchSheet(context, title: 'Pilih Pemohon (Karyawan)');
                        if (emp != null) {
                          setState(() {
                            _nameCtrl.text = emp.nama;
                            if (emp.perusahaan.isNotEmpty) _companyCtrl.text = emp.perusahaan;
                          });
                        }
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _companyCtrl,
                  decoration: _sharedInputDeco('Perusahaan / Instansi').copyWith(
                    suffixIcon: IconButton(
                      tooltip: 'Pilih dari Tabel Perusahaan',
                      icon: const Icon(Icons.business_rounded, color: _kEmerald, size: 20),
                      onPressed: () async {
                        final comp = await _showCompanySearchSheet(context, widget.companies);
                        if (comp != null) setState(() => _companyCtrl.text = comp.nama);
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(controller: _phoneCtrl, keyboardType: TextInputType.phone, decoration: _sharedInputDeco('No HP / WA')),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _formCard(
            'B. Lokasi & Program Penanaman',
            Column(
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _program,
                  decoration: _sharedInputDeco('Kategori Program'),
                  items: const ['Penghijauan Area Kantor / Camp', 'CSR / Penghijauan Desa', 'Rehabilitasi Fasilitas Tambang']
                      .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                      .toList(),
                  onChanged: (v) => setState(() => _program = v ?? _program),
                ),
                const SizedBox(height: 10),
                TextFormField(controller: _locCtrl, decoration: _sharedInputDeco('Rencana Lokasi Penanaman *')),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _luasCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: _sharedInputDeco('Luas (Ha)'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: TextFormField(
                        controller: _coordCtrl,
                        decoration: _sharedInputDeco('Koordinat').copyWith(
                          suffixIcon: IconButton(
                            icon: const Icon(Icons.my_location_rounded, color: _kEmerald, size: 18),
                            onPressed: _fillGps,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _dateSelector('Tanggal Rencana Pengambilan', _pickupDate, (d) => setState(() => _pickupDate = d), context),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _formCard(
            'C. Rincian Permintaan Bibit / Material',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ..._rows.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final row = entry.value;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            ChoiceChip(
                              label: const Text('Bibit'),
                              selected: !row.isMaterial,
                              selectedColor: _kEmerald,
                              labelStyle: TextStyle(fontSize: 11, color: !row.isMaterial ? Colors.white : _kNavy),
                              onSelected: (_) => setState(() {
                                row.isMaterial = false;
                                row.species ??= widget.masters.species.first;
                              }),
                            ),
                            const SizedBox(width: 6),
                            ChoiceChip(
                              label: const Text('Pupuk / Material'),
                              selected: row.isMaterial,
                              selectedColor: _kSky,
                              labelStyle: TextStyle(fontSize: 11, color: row.isMaterial ? Colors.white : _kNavy),
                              onSelected: (_) => setState(() {
                                row.isMaterial = true;
                                row.material ??= widget.masters.materials.first;
                              }),
                            ),
                            const Spacer(),
                            if (_rows.length > 1)
                              IconButton(
                                icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFEF4444), size: 20),
                                onPressed: () => setState(() {
                                  row.qtyCtrl.dispose();
                                  _rows.removeAt(idx);
                                }),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: row.isMaterial
                                  ? DropdownButtonFormField<NurseryMaterialMaster>(
                                      initialValue: row.material ?? widget.masters.materials.first,
                                      isExpanded: true,
                                      decoration: _sharedInputDeco('Nama Material'),
                                      items: widget.masters.materials.map((m) => DropdownMenuItem(value: m, child: Text(m.namaMaterial))).toList(),
                                      onChanged: (v) => setState(() => row.material = v),
                                    )
                                  : DropdownButtonFormField<NurserySpeciesMaster>(
                                      initialValue: row.species ?? widget.masters.species.first,
                                      isExpanded: true,
                                      decoration: _sharedInputDeco('Nama Spesies'),
                                      items: widget.masters.species.map((s) => DropdownMenuItem(value: s, child: Text(s.namaSpesies))).toList(),
                                      onChanged: (v) => setState(() => row.species = v),
                                    ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
                              child: TextFormField(
                                controller: row.qtyCtrl,
                                keyboardType: TextInputType.number,
                                decoration: _sharedInputDeco('Jumlah', hint: row.isMaterial ? (row.material?.satuan ?? 'Kg') : 'Btg'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
                TextButton.icon(
                  onPressed: () => setState(() => _rows.add(_DynamicAssetRow(isMaterial: false, species: widget.masters.species.first))),
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 18, color: _kEmerald),
                  label: const Text('Tambah Item Permintaan', style: TextStyle(color: _kEmerald, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: _submitting ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: _kAmber,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(Icons.send_rounded, size: 18),
            label: const Text('Ajukan Permintaan ke SPV', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}

// ============================================================================
// UI HELPERS
// ============================================================================

Widget _formCard(String title, Widget child) {
  return Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: _kNavy)),
        const Divider(height: 18),
        child,
      ],
    ),
  );
}

Widget _pickerField({
  required String label,
  required String value,
  required IconData icon,
  required VoidCallback onTap,
}) {
  return InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(10),
    child: InputDecorator(
      decoration: _sharedInputDeco(label),
      child: Row(
        children: [
          Icon(icon, size: 18, color: _kEmerald),
          const SizedBox(width: 8),
          Expanded(
            child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          ),
          const Icon(Icons.search_rounded, size: 18, color: Color(0xFF64748B)),
        ],
      ),
    ),
  );
}

Widget _dateSelector(String label, DateTime current, ValueChanged<DateTime> onPicked, BuildContext context) {
  return InkWell(
    onTap: () async {
      final res = await showDatePicker(
        context: context,
        initialDate: current,
        firstDate: DateTime(2024),
        lastDate: DateTime(2030),
      );
      if (res != null) onPicked(res);
    },
    borderRadius: BorderRadius.circular(10),
    child: InputDecorator(
      decoration: _sharedInputDeco(label),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(DateFormat('dd MMM yyyy').format(current), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const Icon(Icons.calendar_today_rounded, size: 16, color: _kEmerald),
        ],
      ),
    ),
  );
}

InputDecoration _sharedInputDeco(String label, {String? hint}) {
  return InputDecoration(
    labelText: label,
    hintText: hint,
    labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
    filled: true,
    fillColor: const Color(0xFFF8FAFC),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _kEmerald, width: 1.5)),
  );
}

class _DynamicAssetRow {
  bool isMaterial;
  NurserySpeciesMaster? species;
  NurseryMaterialMaster? material;
  final TextEditingController qtyCtrl = TextEditingController();

  _DynamicAssetRow({required this.isMaterial, this.species});
}
