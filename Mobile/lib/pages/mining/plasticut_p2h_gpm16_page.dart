import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../../services/plasticut_service.dart';
import '../../services/preference.dart';

const Color _kNavy = Color(0xFF0F172A);
const Color _kSky = Color(0xFF0284C7);
const Color _kEmerald = Color(0xFF059669);

class PlasticutP2hGpm16Page extends StatefulWidget {
  const PlasticutP2hGpm16Page({super.key});

  @override
  State<PlasticutP2hGpm16Page> createState() => _PlasticutP2hGpm16PageState();
}

class _PlasticutP2hGpm16PageState extends State<PlasticutP2hGpm16Page> {
  final _scrollCtrl = ScrollController();
  DateTime _tanggal = DateTime.now();
  final _operatorCtrl = TextEditingController();
  final _lokasiCtrl = TextEditingController(text: 'Area Pirolisis GPM 16');
  final _jamMulaiCtrl = TextEditingController(text: '08:00');
  final _jamSelesaiCtrl = TextEditingController(text: '16:00');
  final _foremanCtrl = TextEditingController();
  final _shiftCtrl = TextEditingController(text: 'Shift 1');
  final _catatanCtrl = TextEditingController();

  late List<_P2hCheckItem> _checklist;
  final List<_MonitorRowCtrl> _monitoringRows = [_MonitorRowCtrl(jam: '08:00')];

  bool _loading = true;
  bool _submitting = false;
  bool _onlyIssues = false;
  int? _editingId;
  File? _buktiFile;
  String _buktiUrl = '';
  List<PlasticutP2hGpm16Record> _records = [];

  @override
  void initState() {
    super.initState();
    final prof = PreferenceService.getProfile();
    _operatorCtrl.text = prof?.namaLengkap ?? '';
    _checklist = _defaultChecklist();
    _loadData();
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _operatorCtrl.dispose();
    _lokasiCtrl.dispose();
    _jamMulaiCtrl.dispose();
    _jamSelesaiCtrl.dispose();
    _foremanCtrl.dispose();
    _shiftCtrl.dispose();
    _catatanCtrl.dispose();
    for (final c in _checklist) {
      c.ketCtrl.dispose();
    }
    for (final m in _monitoringRows) {
      m.dispose();
    }
    super.dispose();
  }

  List<_P2hCheckItem> _defaultChecklist() => [
        _P2hCheckItem(1, 'A. KESELAMATAN & AREA KERJA', 'APD lengkap dipakai (masker, sarung tangan, safety shoes, safety glasses, pakaian safety)', true),
        _P2hCheckItem(2, 'A. KESELAMATAN & AREA KERJA', 'APAR tersedia, mudah dijangkau, dan siap pakai', true),
        _P2hCheckItem(3, 'A. KESELAMATAN & AREA KERJA', 'Area sekitar mesin bersih dan bebas bahan mudah terbakar', true),
        _P2hCheckItem(4, 'A. KESELAMATAN & AREA KERJA', 'Ventilasi area kerja memadai', false),
        _P2hCheckItem(5, 'A. KESELAMATAN & AREA KERJA', 'Jalur menuju mesin dan jalur darurat tidak terhalang', false),
        _P2hCheckItem(6, 'B. LISTRIK & PANEL KONTROL', 'Sumber listrik utama baik dan grounding terpasang', true),
        _P2hCheckItem(7, 'B. LISTRIK & PANEL KONTROL', 'Kabel power dan panel kontrol tidak rusak/tidak basah', false),
        _P2hCheckItem(8, 'B. LISTRIK & PANEL KONTROL', 'Lampu indikator standby menyala dan display monitor berfungsi', false),
        _P2hCheckItem(9, 'B. LISTRIK & PANEL KONTROL', 'Alarm berfungsi (tidak ada alarm aktif sebelum operasi)', false),
        _P2hCheckItem(10, 'C. SISTEM LPG & KOMPOR', 'Suplai LPG tersedia (tabung penuh) dan sudah ditimbang', false),
        _P2hCheckItem(11, 'C. SISTEM LPG & KOMPOR', 'Tidak ada kebocoran pada tabung, regulator, selang, dan sambungan LPG', true),
        _P2hCheckItem(12, 'C. SISTEM LPG & KOMPOR', 'Kompor/burner bersih, lubang api dan spuyer tidak tersumbat', false),
        _P2hCheckItem(13, 'D. REAKTOR & JALUR PROSES', 'Reaktor kosong, bersih dari residu, black carbon, dan kerak', true),
        _P2hCheckItem(14, 'D. REAKTOR & JALUR PROSES', 'Seal/paking penutup reaktor dalam kondisi baik (tidak retak/menipis)', true),
        _P2hCheckItem(15, 'D. REAKTOR & JALUR PROSES', 'Penutup reaktor terpasang rapat, baut kencang', false),
        _P2hCheckItem(16, 'D. REAKTOR & JALUR PROSES', 'Tabung cyclone, pipa gas, dan kondensor tidak tersumbat', false),
        _P2hCheckItem(17, 'D. REAKTOR & JALUR PROSES', 'Sensor temperatur dan tekanan terbaca normal', true),
        _P2hCheckItem(18, 'D. REAKTOR & JALUR PROSES', 'Safety valve dalam kondisi baik', false),
        _P2hCheckItem(19, 'D. REAKTOR & JALUR PROSES', 'Kran-kran tabung (solar, bensin, separator, gas buang) dalam kondisi tertutup', false),
        _P2hCheckItem(20, 'E. SISTEM PENDINGIN', 'Air pada bak air cukup dan tidak panas', false),
        _P2hCheckItem(21, 'E. SISTEM PENDINGIN', 'Pompa air, radiator, dan kipas pendingin berfungsi', true),
        _P2hCheckItem(22, 'F. BAHAN BAKU', 'Sampah plastik kering dan bersih', false),
        _P2hCheckItem(23, 'F. BAHAN BAKU', 'Jenis plastik sesuai (HDPE, LDPE, PP, PS, Other) — tidak ada PVC & PET', true),
        _P2hCheckItem(24, 'F. BAHAN BAKU', 'Berat bahan baku sesuai kapasitas (maks. 20 kg/batch) dan sudah ditimbang', false),
      ];

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final list = await PlasticutService.fetchP2hGpm16();
    if (!mounted) return;
    setState(() {
      _records = list;
      _loading = false;
    });
  }

  int get _totalBaik => _checklist.where((c) => c.baik).length;
  int get _totalTidak => _checklist.where((c) => !c.baik).length;
  bool get _hasCriticalFail => _checklist.any((c) => c.kritis && !c.baik);

  Future<void> _submit() async {
    if (_operatorCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Nama Operator wajib diisi.'),
        backgroundColor: Color(0xFFDC2626),
      ));
      return;
    }
    setState(() => _submitting = true);
    String uploadedUrl = _buktiUrl;
    if (_buktiFile != null) {
      final url = await PlasticutService.uploadPhoto(_buktiFile!.path, folder: 'p2h');
      if (url != null && url.isNotEmpty) uploadedUrl = url;
    }
    final chkJson = jsonEncode(_checklist
        .map((c) => {
              'no': c.no,
              'kategori': c.kategori,
              'item': c.item,
              'kritis': c.kritis,
              'status': c.baik ? 'BAIK' : 'TIDAK',
              'keterangan': c.ketCtrl.text.trim(),
            })
        .toList());
    final monJson = jsonEncode(_monitoringRows
        .asMap()
        .entries
        .map((e) => {
              'no': e.key + 1,
              'jam': e.value.jamCtrl.text.trim(),
              'temp_reaktor': e.value.tempCtrl.text.trim(),
              'tekanan_reaktor': e.value.tekReaktorCtrl.text.trim(),
              'tekanan_lpg': e.value.tekLpgCtrl.text.trim(),
              'kondisi_pendingin': e.value.pendinginCtrl.text.trim(),
            })
        .toList());

    final statusKelayakan = _hasCriticalFail ? 'TIDAK LAYAK' : 'LAYAK';
    final payload = {
      'tanggalPemeriksaan': DateFormat('yyyy-MM-dd').format(_tanggal),
      'namaOperator': _operatorCtrl.text.trim(),
      'lokasiArea': _lokasiCtrl.text.trim(),
      'jamMulai': _jamMulaiCtrl.text.trim(),
      'jamSelesai': _jamSelesaiCtrl.text.trim(),
      'foreman': _foremanCtrl.text.trim(),
      'shift': _shiftCtrl.text.trim(),
      'checklistJson': chkJson,
      'monitoringJson': monJson,
      'totalBaik': _totalBaik,
      'totalTidak': _totalTidak,
      'statusKelayakan': statusKelayakan,
      'catatanRekap': _catatanCtrl.text.trim(),
      'fotoBuktiPath': uploadedUrl,
    };
    final res = _editingId != null
        ? await PlasticutService.updateP2hGpm16(_editingId!, payload)
        : await PlasticutService.submitP2hGpm16(payload);
    if (!mounted) return;
    setState(() => _submitting = false);
    final ok = res['status'] == true;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(res['message']?.toString() ?? (ok ? 'Berhasil disimpan' : 'Gagal menyimpan')),
      backgroundColor: ok ? _kEmerald : const Color(0xFFDC2626),
    ));
    if (ok) {
      _resetForm();
      _loadData();
    }
  }

  Future<void> _pickPhoto(ImageSource src) async {
    final x = await ImagePicker().pickImage(source: src, imageQuality: 78, maxWidth: 1400);
    if (x != null && mounted) setState(() => _buktiFile = File(x.path));
  }

  void _resetForm() {
    _editingId = null;
    _tanggal = DateTime.now();
    _buktiFile = null;
    _buktiUrl = '';
    _catatanCtrl.clear();
    for (final c in _checklist) {
      c.baik = true;
      c.ketCtrl.clear();
    }
    for (final m in _monitoringRows) {
      m.dispose();
    }
    _monitoringRows
      ..clear()
      ..add(_MonitorRowCtrl(jam: '08:00'));
    setState(() {});
  }

  void _addNextMonitorRow() {
    String nextJam = '09:00';
    if (_monitoringRows.isNotEmpty) {
      final last = _monitoringRows.last.jamCtrl.text.trim();
      final parts = last.split(':');
      final hr = int.tryParse(parts.first) ?? 8;
      nextJam = '${((hr + 1) % 24).toString().padLeft(2, '0')}:00';
    }
    setState(() => _monitoringRows.add(_MonitorRowCtrl(jam: nextJam)));
  }

  void _startEdit(PlasticutP2hGpm16Record rec) {
    for (final m in _monitoringRows) {
      m.dispose();
    }
    _monitoringRows.clear();
    if (rec.monitoring.isEmpty) {
      _monitoringRows.add(_MonitorRowCtrl(jam: '08:00'));
    } else {
      for (final m in rec.monitoring) {
        final row = _MonitorRowCtrl(jam: m['jam']?.toString() ?? '08:00');
        row.tempCtrl.text = m['temp_reaktor']?.toString() ?? '';
        row.tekReaktorCtrl.text = m['tekanan_reaktor']?.toString() ?? '';
        row.tekLpgCtrl.text = m['tekanan_lpg']?.toString() ?? '';
        row.pendinginCtrl.text = m['kondisi_pendingin']?.toString() ?? 'Normal';
        _monitoringRows.add(row);
      }
    }
    setState(() {
      _editingId = rec.id;
      _tanggal = DateTime.tryParse(rec.tanggalPemeriksaan) ?? DateTime.now();
      _operatorCtrl.text = rec.namaOperator;
      _lokasiCtrl.text = rec.lokasiArea;
      _jamMulaiCtrl.text = rec.jamMulai;
      _jamSelesaiCtrl.text = rec.jamSelesai;
      _foremanCtrl.text = rec.foreman;
      _shiftCtrl.text = rec.shift;
      _catatanCtrl.text = rec.catatanRekap;
      _buktiFile = null;
      _buktiUrl = rec.fotoBuktiPath;
      for (final item in _checklist) {
        final match = rec.checklist.where((c) => (c['no'] as num?)?.toInt() == item.no).toList();
        if (match.isNotEmpty) {
          item.baik = match.first['status']?.toString().toUpperCase() != 'TIDAK';
          item.ketCtrl.text = match.first['keterangan']?.toString() ?? '';
        }
      }
    });
    _scrollCtrl.animateTo(0, duration: const Duration(milliseconds: 280), curve: Curves.easeOut);
  }

  Future<void> _confirmDelete(PlasticutP2hGpm16Record rec) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus P2H GPM 16?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        content: Text('Yakin menghapus pemeriksaan ${rec.tanggalDisplay} (${rec.namaOperator})?'),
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
      final ok = await PlasticutService.deleteP2hGpm16(rec.id);
      if (ok && mounted) {
        if (_editingId == rec.id) _resetForm();
        _loadData();
      }
    }
  }

  InputDecoration _deco(String label) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: const BorderSide(color: _kSky, width: 1.5),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final grouped = <String, List<_P2hCheckItem>>{};
    for (final c in _checklist) {
      grouped.putIfAbsent(c.kategori, () => []).add(c);
    }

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
            Text('P2H & Monitoring GPM 16',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _kNavy)),
            Text('FM-01-ENV-51.058 • MESIN PIROLISIS GRADE 1',
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: _kSky)),
          ],
        ),
        actions: [
          IconButton(icon: const Icon(Icons.refresh_rounded, color: _kNavy), onPressed: _loadData),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: Color(0xFFE2E8F0)),
        ),
      ),
      body: ListView(
        controller: _scrollCtrl,
        padding: const EdgeInsets.all(14),
        children: [
          if (_editingId != null)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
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
                    child: Text('Mode Edit P2H GPM 16',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF0369A1))),
                  ),
                  TextButton(onPressed: _resetForm, child: const Text('Batal Edit')),
                ],
              ),
            ),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Identitas Pemeriksaan & Operasi',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _kNavy)),
                const SizedBox(height: 12),
                InkWell(
                  onTap: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: _tanggal,
                      firstDate: DateTime(2024),
                      lastDate: DateTime(2030),
                    );
                    if (d != null) setState(() => _tanggal = d);
                  },
                  child: InputDecorator(
                    decoration: _deco('Tanggal Pemeriksaan'),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(DateFormat('dd MMM yyyy').format(_tanggal),
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        const Icon(Icons.calendar_today_rounded, size: 16, color: _kSky),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(controller: _operatorCtrl, decoration: _deco('Nama Operator *')),
                const SizedBox(height: 10),
                TextFormField(controller: _lokasiCtrl, decoration: _deco('Lokasi / Area')),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: TextFormField(controller: _jamMulaiCtrl, decoration: _deco('Jam Mulai'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextFormField(controller: _jamSelesaiCtrl, decoration: _deco('Jam Selesai'))),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: TextFormField(controller: _shiftCtrl, decoration: _deco('Shift'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextFormField(controller: _foremanCtrl, decoration: _deco('Foreman'))),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Status Summary Banner
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _hasCriticalFail ? const Color(0xFFFEF2F2) : const Color(0xFFECFDF5),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _hasCriticalFail ? const Color(0xFFFECACA) : const Color(0xFFA7F3D0)),
            ),
            child: Row(
              children: [
                Icon(
                  _hasCriticalFail ? Icons.warning_amber_rounded : Icons.verified_rounded,
                  color: _hasCriticalFail ? const Color(0xFFDC2626) : _kEmerald,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _hasCriticalFail
                        ? 'TIDAK LAYAK OPERASI — Ada item kritis (*) berstatus TIDAK.'
                        : 'LAYAK OPERASI • Baik: $_totalBaik / ${_checklist.length} | Tidak: $_totalTidak',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: _hasCriticalFail ? const Color(0xFFDC2626) : _kEmerald,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => setState(() {
                    for (final c in _checklist) {
                      c.baik = true;
                    }
                  }),
                  icon: const Icon(Icons.done_all_rounded, size: 16, color: _kEmerald),
                  label: const Text('Tandai Semua Baik', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _kEmerald)),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFFA7F3D0)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: Text('Bermasalah ($_totalTidak)', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                selected: _onlyIssues,
                selectedColor: const Color(0xFFFEE2E2),
                onSelected: (v) => setState(() => _onlyIssues = v),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...grouped.entries.map((section) {
            final visibleItems = _onlyIssues ? section.value.where((c) => !c.baik).toList() : section.value;
            if (visibleItems.isEmpty) return const SizedBox.shrink();
            return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(section.key,
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _kSky)),
                    const Divider(height: 16),
                    ...visibleItems.map((item) => Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: item.baik ? const Color(0xFFF8FAFC) : const Color(0xFFFEF2F2),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: item.baik ? const Color(0xFFE2E8F0) : const Color(0xFFFECACA)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${item.no}. ${item.item}${item.kritis ? ' *' : ''}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: item.kritis && !item.baik ? const Color(0xFFDC2626) : _kNavy,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      InkWell(
                                        borderRadius: BorderRadius.circular(8),
                                        onTap: () => setState(() => item.baik = true),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                          decoration: BoxDecoration(
                                            color: item.baik ? _kEmerald : Colors.white,
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(color: item.baik ? _kEmerald : const Color(0xFFCBD5E1)),
                                          ),
                                          child: Text('Baik',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800,
                                                color: item.baik ? Colors.white : const Color(0xFF64748B),
                                              )),
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      InkWell(
                                        borderRadius: BorderRadius.circular(8),
                                        onTap: () => setState(() => item.baik = false),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                          decoration: BoxDecoration(
                                            color: !item.baik ? const Color(0xFFDC2626) : Colors.white,
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(color: !item.baik ? const Color(0xFFDC2626) : const Color(0xFFCBD5E1)),
                                          ),
                                          child: Text('Tidak',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800,
                                                color: !item.baik ? Colors.white : const Color(0xFF64748B),
                                              )),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              if (!item.baik) ...[
                                const SizedBox(height: 8),
                                TextFormField(
                                  controller: item.ketCtrl,
                                  decoration: _deco('Keterangan / Temuan'),
                                ),
                              ],
                            ],
                          ),
                        )),
                  ],
                ),
              );
          }),
          // Monitoring Proses
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Monitoring Proses Pirolisis (Berkala)',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _kNavy)),
                const SizedBox(height: 10),
                ..._monitoringRows.asMap().entries.map((entry) {
                  final i = entry.key;
                  final m = entry.value;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Log #${i + 1}',
                                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _kSky)),
                            if (_monitoringRows.length > 1)
                              InkWell(
                                onTap: () => setState(() => _monitoringRows.removeAt(i).dispose()),
                                child: const Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFDC2626)),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(child: TextFormField(controller: m.jamCtrl, decoration: _deco('Jam'))),
                            const SizedBox(width: 8),
                            Expanded(child: TextFormField(controller: m.tempCtrl, decoration: _deco('Temp Reaktor (°C)'))),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(child: TextFormField(controller: m.tekReaktorCtrl, decoration: _deco('Tekanan Reaktor'))),
                            const SizedBox(width: 8),
                            Expanded(child: TextFormField(controller: m.tekLpgCtrl, decoration: _deco('Tekanan LPG (psi)'))),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextFormField(controller: m.pendinginCtrl, decoration: _deco('Kondisi Air Pendingin / Paraf')),
                      ],
                    ),
                  );
                }),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _addNextMonitorRow,
                    icon: const Icon(Icons.add_circle_outline_rounded, size: 18, color: _kSky),
                    label: const Text('Tambah Baris Monitoring (+1 Jam)', style: TextStyle(color: _kSky, fontWeight: FontWeight.w700)),
                  ),
                ),
                const SizedBox(height: 6),
                TextFormField(controller: _catatanCtrl, maxLines: 2, decoration: _deco('Catatan Rekapitulasi')),
                const SizedBox(height: 12),
                const Text('Upload Bukti Foto P2H',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _kNavy)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickPhoto(ImageSource.camera),
                        icon: const Icon(Icons.camera_alt_rounded, size: 17, color: _kSky),
                        label: const Text('Kamera', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickPhoto(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_rounded, size: 17, color: _kSky),
                        label: const Text('Galeri', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),
                if (_buktiFile != null || _buktiUrl.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: _buktiFile != null
                            ? Image.file(_buktiFile!, height: 140, width: double.infinity, fit: BoxFit.cover)
                            : Container(
                                height: 52,
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF0F9FF),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFFBAE6FD)),
                                ),
                                child: const Row(
                                  children: [
                                    Icon(Icons.verified_rounded, color: _kSky, size: 18),
                                    SizedBox(width: 8),
                                    Expanded(child: Text('Foto bukti P2H terlampir', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _kNavy))),
                                  ],
                                ),
                              ),
                      ),
                      Positioned(
                        top: 6,
                        right: 6,
                        child: InkWell(
                          onTap: () => setState(() {
                            _buktiFile = null;
                            _buktiUrl = '';
                          }),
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
              ],
            ),
          ),
          SizedBox(
            height: 48,
            child: ElevatedButton.icon(
              onPressed: _submitting ? null : _submit,
              icon: _submitting
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.save_rounded, size: 18),
              label: Text(_submitting ? 'Menyimpan...' : (_editingId != null ? 'Perbarui P2H GPM 16' : 'Simpan P2H & Monitoring GPM 16'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
              style: ElevatedButton.styleFrom(
                backgroundColor: _kSky,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text('Riwayat P2H & Monitoring GPM 16',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _kNavy)),
          const SizedBox(height: 10),
          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(color: _kSky)))
          else if (_records.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Center(
                child: Text('Belum ada data P2H GPM 16.', style: TextStyle(color: Color(0xFF64748B), fontSize: 12.5)),
              ),
            )
          else
            ..._records.map((rec) {
              final layak = rec.statusKelayakan.toUpperCase() == 'LAYAK';
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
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
                          Text('${rec.tanggalDisplay} • ${rec.namaOperator}',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: _kNavy)),
                          const SizedBox(height: 4),
                          Text('${rec.lokasiArea} • Baik: ${rec.totalBaik} | Tidak: ${rec.totalTidak}',
                              style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
                          if (rec.fotoBuktiPath.isNotEmpty)
                            const Padding(
                              padding: EdgeInsets.only(top: 4),
                              child: Row(
                                children: [
                                  Icon(Icons.photo_camera_rounded, size: 13, color: _kSky),
                                  SizedBox(width: 4),
                                  Text('Foto bukti terlampir', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: _kSky)),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: layak ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        rec.statusKelayakan,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: layak ? _kEmerald : const Color(0xFFDC2626),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 18, color: Color(0xFF0284C7)),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () => _startEdit(rec),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFDC2626)),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () => _confirmDelete(rec),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _P2hCheckItem {
  final int no;
  final String kategori;
  final String item;
  final bool kritis;
  bool baik = true;
  final TextEditingController ketCtrl = TextEditingController();

  _P2hCheckItem(this.no, this.kategori, this.item, this.kritis);
}

class _MonitorRowCtrl {
  final TextEditingController jamCtrl;
  final TextEditingController tempCtrl = TextEditingController();
  final TextEditingController tekReaktorCtrl = TextEditingController();
  final TextEditingController tekLpgCtrl = TextEditingController();
  final TextEditingController pendinginCtrl = TextEditingController(text: 'Normal');

  _MonitorRowCtrl({String jam = ''}) : jamCtrl = TextEditingController(text: jam);

  void dispose() {
    jamCtrl.dispose();
    tempCtrl.dispose();
    tekReaktorCtrl.dispose();
    tekLpgCtrl.dispose();
    pendinginCtrl.dispose();
  }
}
