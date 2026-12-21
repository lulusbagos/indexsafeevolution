import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../services/plasticut_service.dart';
import '../../services/preference.dart';

const Color _kNavy = Color(0xFF0F172A);
const Color _kTeal = Color(0xFF0D9488);
const Color _kEmerald = Color(0xFF059669);

class Plasticut3RPage extends StatefulWidget {
  const Plasticut3RPage({super.key});

  @override
  State<Plasticut3RPage> createState() => _Plasticut3RPageState();
}

class _Plasticut3RPageState extends State<Plasticut3RPage> {
  final _scrollCtrl = ScrollController();
  DateTime _tanggal = DateTime.now();
  final _namaKegiatanCtrl = TextEditingController();
  final _lokasiCtrl = TextEditingController();
  final _perusahaanCtrl = TextEditingController();
  final _pjCtrl = TextEditingController();
  final _periodeCtrl = TextEditingController();
  final _metodeCtrl = TextEditingController();
  final _lingkunganCtrl = TextEditingController();
  final _ekonomiCtrl = TextEditingController();
  final _sosialCtrl = TextEditingController();

  bool _isReduce = false;
  bool _isReuse = false;
  bool _isRecycle = true;

  final List<_SampahRowCtrl> _sampahRows = [_SampahRowCtrl()];
  final List<_HasilRowCtrl> _hasilRows = [_HasilRowCtrl()];

  bool _loading = true;
  bool _submitting = false;
  int? _editingId;
  List<Plasticut3RRecord> _records = [];

  static const _lokasiPresets = [
    'TPS3R',
    'Area Kantor',
    'Workshop',
    'Area Mess',
    'Nursery',
    'Port / Pelabuhan',
  ];

  static const _jenisSampahPresets = [
    'Botol Plastik (PET)',
    'Plastik Kemasan (LDPE/PP)',
    'Kardus / Kertas',
    'Sisa Makanan (Organik)',
    'Kayu / Palet',
    'Drum / Kaleng',
  ];

  @override
  void initState() {
    super.initState();
    final prof = PreferenceService.getProfile();
    _perusahaanCtrl.text = (prof?.company ?? '').trim().isNotEmpty
        ? prof!.company!.trim()
        : 'PT INDEXIM COALINDO';
    _pjCtrl.text = prof?.namaLengkap ?? '';
    _periodeCtrl.text = DateFormat('MMMM yyyy').format(_tanggal);
    _loadData();
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _namaKegiatanCtrl.dispose();
    _lokasiCtrl.dispose();
    _perusahaanCtrl.dispose();
    _pjCtrl.dispose();
    _periodeCtrl.dispose();
    _metodeCtrl.dispose();
    _lingkunganCtrl.dispose();
    _ekonomiCtrl.dispose();
    _sosialCtrl.dispose();
    for (final r in _sampahRows) {
      r.dispose();
    }
    for (final r in _hasilRows) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final list = await PlasticutService.fetch3R();
    if (!mounted) return;
    setState(() {
      _records = list;
      _loading = false;
    });
  }

  void _resetForm() {
    _editingId = null;
    _tanggal = DateTime.now();
    _namaKegiatanCtrl.clear();
    _lokasiCtrl.clear();
    _metodeCtrl.clear();
    _lingkunganCtrl.clear();
    _ekonomiCtrl.clear();
    _sosialCtrl.clear();
    _isReduce = false;
    _isReuse = false;
    _isRecycle = true;
    for (final r in _sampahRows) {
      r.dispose();
    }
    _sampahRows
      ..clear()
      ..add(_SampahRowCtrl());
    for (final r in _hasilRows) {
      r.dispose();
    }
    _hasilRows
      ..clear()
      ..add(_HasilRowCtrl());
    setState(() {});
  }

  void _applySmartMetode() {
    final parts = <String>[];
    if (_isReduce) parts.add('Pengurangan penggunaan plastik sekali pakai di area operasional.');
    if (_isReuse) parts.add('Pemanfaatan kembali wadah/material layak pakai untuk kebutuhan operasional.');
    if (_isRecycle) parts.add('Pemilahan dan pengolahan sampah terpilah menjadi produk bernilai guna (kompos/BBM/kerajinan).');
    if (parts.isEmpty) return;
    setState(() {
      _metodeCtrl.text = parts.join(' ');
    });
  }

  Future<void> _submit() async {
    if (_namaKegiatanCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Nama Kegiatan wajib diisi.'),
        backgroundColor: Color(0xFFDC2626),
      ));
      return;
    }
    setState(() => _submitting = true);
    final sampahList = _sampahRows
        .where((r) => r.jenisCtrl.text.trim().isNotEmpty)
        .map((r) => {
              'jenis_sampah': r.jenisCtrl.text.trim(),
              'sumber_sampah': r.sumberCtrl.text.trim(),
              'satuan': r.satuanCtrl.text.trim().isEmpty ? 'Kg' : r.satuanCtrl.text.trim(),
              'jumlah': double.tryParse(r.jumlahCtrl.text.replaceAll(',', '.')) ?? 0,
            })
        .toList();
    final hasilList = _hasilRows
        .where((r) => r.hasilCtrl.text.trim().isNotEmpty)
        .map((r) => {
              'hasil_produk': r.hasilCtrl.text.trim(),
              'jumlah': r.jumlahCtrl.text.trim(),
              'keterangan': r.ketCtrl.text.trim(),
            })
        .toList();

    final payload = {
      'tanggal': DateFormat('yyyy-MM-dd').format(_tanggal),
      'namaKegiatan': _namaKegiatanCtrl.text.trim(),
      'lokasiKegiatan': _lokasiCtrl.text.trim(),
      'perusahaan': _perusahaanCtrl.text.trim(),
      'penanggungJawab': _pjCtrl.text.trim(),
      'periodePelaksanaan': _periodeCtrl.text.trim(),
      'isReduce': _isReduce,
      'isReuse': _isReuse,
      'isRecycle': _isRecycle,
      'jenisSampahJson': jsonEncode(sampahList),
      'metodePemanfaatan': _metodeCtrl.text.trim(),
      'hasilPemanfaatanJson': jsonEncode(hasilList),
      'manfaatLingkungan': _lingkunganCtrl.text.trim(),
      'manfaatEkonomi': _ekonomiCtrl.text.trim(),
      'manfaatSosial': _sosialCtrl.text.trim(),
    };
    final res = _editingId != null
        ? await PlasticutService.update3R(_editingId!, payload)
        : await PlasticutService.submit3R(payload);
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

  void _startEdit(Plasticut3RRecord rec) {
    for (final r in _sampahRows) {
      r.dispose();
    }
    _sampahRows.clear();
    if (rec.jenisSampah.isEmpty) {
      _sampahRows.add(_SampahRowCtrl());
    } else {
      for (final m in rec.jenisSampah) {
        final row = _SampahRowCtrl();
        row.jenisCtrl.text = m['jenis_sampah']?.toString() ?? '';
        row.sumberCtrl.text = m['sumber_sampah']?.toString() ?? '';
        row.satuanCtrl.text = m['satuan']?.toString() ?? 'Kg';
        row.jumlahCtrl.text = (m['jumlah'] ?? 0).toString();
        _sampahRows.add(row);
      }
    }

    for (final r in _hasilRows) {
      r.dispose();
    }
    _hasilRows.clear();
    if (rec.hasilPemanfaatan.isEmpty) {
      _hasilRows.add(_HasilRowCtrl());
    } else {
      for (final m in rec.hasilPemanfaatan) {
        final row = _HasilRowCtrl();
        row.hasilCtrl.text = m['hasil_produk']?.toString() ?? '';
        row.jumlahCtrl.text = m['jumlah']?.toString() ?? '';
        row.ketCtrl.text = m['keterangan']?.toString() ?? '';
        _hasilRows.add(row);
      }
    }

    setState(() {
      _editingId = rec.id;
      _tanggal = DateTime.tryParse(rec.tanggal) ?? DateTime.now();
      _namaKegiatanCtrl.text = rec.namaKegiatan;
      _lokasiCtrl.text = rec.lokasiKegiatan;
      _perusahaanCtrl.text = rec.perusahaan;
      _pjCtrl.text = rec.penanggungJawab;
      _periodeCtrl.text = rec.periodePelaksanaan;
      _isReduce = rec.isReduce;
      _isReuse = rec.isReuse;
      _isRecycle = rec.isRecycle;
      _metodeCtrl.text = rec.metodePemanfaatan;
      _lingkunganCtrl.text = rec.manfaatLingkungan;
      _ekonomiCtrl.text = rec.manfaatEkonomi;
      _sosialCtrl.text = rec.manfaatSosial;
    });
    _scrollCtrl.animateTo(0, duration: const Duration(milliseconds: 280), curve: Curves.easeOut);
  }

  Future<void> _confirmDelete(Plasticut3RRecord rec) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Form 3R?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        content: Text('Yakin menghapus "${rec.namaKegiatan}"?'),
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
      final ok = await PlasticutService.delete3R(rec.id);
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
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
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
          borderSide: const BorderSide(color: _kTeal, width: 1.5),
        ),
      );

  Widget _card({required String badge, required String title, Widget? trailing, required Widget child}) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: const [BoxShadow(color: Color(0x06000000), blurRadius: 8, offset: Offset(0, 2))],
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
                  decoration: BoxDecoration(
                    color: _kTeal.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(badge,
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _kTeal)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(title,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _kNavy)),
                ),
                if (trailing != null) trailing,
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      );

  Widget _build3rTile({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required bool selected,
    required VoidCallback onTap,
  }) =>
      Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(13),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
            decoration: BoxDecoration(
              color: selected ? color.withValues(alpha: 0.1) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: selected ? color : const Color(0xFFE2E8F0), width: selected ? 1.6 : 1),
            ),
            child: Column(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(icon, size: 22, color: selected ? color : const Color(0xFF64748B)),
                    if (selected)
                      Positioned(
                        right: -6,
                        top: -4,
                        child: Icon(Icons.check_circle_rounded, size: 13, color: color),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(title,
                    style: TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w800, color: selected ? color : _kNavy)),
                Text(subtitle,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 9.5, color: Color(0xFF64748B))),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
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
            Text('Pemanfaatan Sampah 3R',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _kNavy)),
            Text('FM-01-ENV-51.049 • REDUCE, REUSE, RECYCLE',
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: _kTeal)),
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
                  const Icon(Icons.edit_note_rounded, color: Color(0xFF0284C7), size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('Mode Edit Data 3R',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF0369A1))),
                  ),
                  TextButton(onPressed: _resetForm, child: const Text('Batal Edit')),
                ],
              ),
            ),
          _card(
            badge: 'A',
            title: 'Identitas Kegiatan',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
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
                    decoration: _deco('Tanggal Input'),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(DateFormat('dd MMM yyyy').format(_tanggal),
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        const Icon(Icons.calendar_today_rounded, size: 16, color: _kTeal),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(controller: _namaKegiatanCtrl, decoration: _deco('1. Nama Kegiatan *')),
                const SizedBox(height: 10),
                TextFormField(controller: _lokasiCtrl, decoration: _deco('2. Lokasi Kegiatan')),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _lokasiPresets
                      .map((loc) => ActionChip(
                            label: Text(loc, style: const TextStyle(fontSize: 10.5)),
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                            backgroundColor: const Color(0xFFF1F5F9),
                            onPressed: () => setState(() => _lokasiCtrl.text = loc),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 10),
                TextFormField(controller: _perusahaanCtrl, decoration: _deco('3. Perusahaan')),
                const SizedBox(height: 10),
                TextFormField(controller: _pjCtrl, decoration: _deco('4. Penanggung Jawab')),
                const SizedBox(height: 10),
                TextFormField(controller: _periodeCtrl, decoration: _deco('5. Periode Pelaksanaan')),
              ],
            ),
          ),
          _card(
            badge: 'B',
            title: 'Jenis Kegiatan 3R',
            child: Row(
              children: [
                _build3rTile(
                  title: 'Reduce',
                  subtitle: 'Pengurangan',
                  icon: Icons.compress_rounded,
                  color: const Color(0xFF0284C7),
                  selected: _isReduce,
                  onTap: () => setState(() => _isReduce = !_isReduce),
                ),
                const SizedBox(width: 8),
                _build3rTile(
                  title: 'Reuse',
                  subtitle: 'Guna Ulang',
                  icon: Icons.autorenew_rounded,
                  color: const Color(0xFFD97706),
                  selected: _isReuse,
                  onTap: () => setState(() => _isReuse = !_isReuse),
                ),
                const SizedBox(width: 8),
                _build3rTile(
                  title: 'Recycle',
                  subtitle: 'Daur Ulang',
                  icon: Icons.recycling_rounded,
                  color: _kEmerald,
                  selected: _isRecycle,
                  onTap: () => setState(() => _isRecycle = !_isRecycle),
                ),
              ],
            ),
          ),
          _card(
            badge: 'C',
            title: 'Jenis Sampah yang Dimanfaatkan',
            child: Column(
              children: [
                ..._sampahRows.asMap().entries.map((entry) {
                  final i = entry.key;
                  final r = entry.value;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Item #${i + 1}',
                                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _kTeal)),
                            if (_sampahRows.length > 1)
                              InkWell(
                                onTap: () => setState(() => _sampahRows.removeAt(i).dispose()),
                                child: const Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFDC2626)),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextFormField(controller: r.jenisCtrl, decoration: _deco('Jenis Sampah')),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: _jenisSampahPresets
                              .map((p) => ActionChip(
                                    label: Text(p, style: const TextStyle(fontSize: 10)),
                                    visualDensity: VisualDensity.compact,
                                    backgroundColor: Colors.white,
                                    onPressed: () => setState(() => r.jenisCtrl.text = p),
                                  ))
                              .toList(),
                        ),
                        const SizedBox(height: 8),
                        TextFormField(controller: r.sumberCtrl, decoration: _deco('Sumber Sampah')),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                value: ['Kg', 'Liter', 'Unit', 'Pcs'].contains(r.satuanCtrl.text)
                                    ? r.satuanCtrl.text
                                    : 'Kg',
                                decoration: _deco('Satuan'),
                                items: ['Kg', 'Liter', 'Unit', 'Pcs']
                                    .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                                    .toList(),
                                onChanged: (v) => setState(() => r.satuanCtrl.text = v ?? 'Kg'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextFormField(
                                controller: r.jumlahCtrl,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: _deco('Jumlah'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _sampahRows.add(_SampahRowCtrl())),
                    icon: const Icon(Icons.add_circle_outline_rounded, size: 18, color: _kTeal),
                    label: const Text('Tambah Jenis Sampah', style: TextStyle(color: _kTeal, fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ),
          _card(
            badge: 'D',
            title: 'Metode Pemanfaatan Sampah',
            trailing: TextButton.icon(
              onPressed: _applySmartMetode,
              icon: const Icon(Icons.auto_awesome_rounded, size: 15, color: _kTeal),
              label: const Text('Isi Cerdas', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _kTeal)),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            ),
            child: TextFormField(
              controller: _metodeCtrl,
              maxLines: 3,
              decoration: _deco('Uraikan metode pengolahan / pemanfaatan 3R...'),
            ),
          ),
          _card(
            badge: 'E',
            title: 'Hasil Pemanfaatan',
            child: Column(
              children: [
                ..._hasilRows.asMap().entries.map((entry) {
                  final i = entry.key;
                  final r = entry.value;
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
                            Text('Hasil #${i + 1}',
                                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _kTeal)),
                            if (_hasilRows.length > 1)
                              InkWell(
                                onTap: () => setState(() => _hasilRows.removeAt(i).dispose()),
                                child: const Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFDC2626)),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextFormField(controller: r.hasilCtrl, decoration: _deco('Hasil (Produk / Nilai)')),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(child: TextFormField(controller: r.jumlahCtrl, decoration: _deco('Jumlah'))),
                            const SizedBox(width: 8),
                            Expanded(child: TextFormField(controller: r.ketCtrl, decoration: _deco('Keterangan'))),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _hasilRows.add(_HasilRowCtrl())),
                    icon: const Icon(Icons.add_circle_outline_rounded, size: 18, color: _kTeal),
                    label: const Text('Tambah Hasil Pemanfaatan', style: TextStyle(color: _kTeal, fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ),
          _card(
            badge: 'F',
            title: 'Manfaat Kegiatan',
            child: Column(
              children: [
                TextFormField(controller: _lingkunganCtrl, decoration: _deco('Manfaat Lingkungan')),
                const SizedBox(height: 10),
                TextFormField(controller: _ekonomiCtrl, decoration: _deco('Manfaat Ekonomi')),
                const SizedBox(height: 10),
                TextFormField(controller: _sosialCtrl, decoration: _deco('Manfaat Sosial')),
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
              label: Text(_submitting ? 'Menyimpan...' : (_editingId != null ? 'Perbarui Form 3R' : 'Simpan Form 3R'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
              style: ElevatedButton.styleFrom(
                backgroundColor: _kEmerald,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text('Riwayat Form Pemanfaatan Sampah 3R',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _kNavy)),
          const SizedBox(height: 10),
          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(color: _kTeal)))
          else if (_records.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Center(
                child: Text('Belum ada data Form 3R.', style: TextStyle(color: Color(0xFF64748B), fontSize: 12.5)),
              ),
            )
          else
            ..._records.map((rec) {
              final tags = <String>[
                if (rec.isReduce) 'Reduce',
                if (rec.isReuse) 'Reuse',
                if (rec.isRecycle) 'Recycle',
              ];
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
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
                        Expanded(
                          child: Text(rec.namaKegiatan,
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: _kNavy)),
                        ),
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 18, color: Color(0xFF0284C7)),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () => _startEdit(rec),
                        ),
                        const SizedBox(width: 10),
                        IconButton(
                          icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFDC2626)),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () => _confirmDelete(rec),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text('${rec.tanggalDisplay} • ${rec.lokasiKegiatan} • ${rec.perusahaan}',
                        style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
                    if (tags.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        children: tags
                            .map((t) => Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFECFDF5),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(t,
                                      style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: _kEmerald)),
                                ))
                            .toList(),
                      ),
                    ],
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _SampahRowCtrl {
  final jenisCtrl = TextEditingController();
  final sumberCtrl = TextEditingController();
  final satuanCtrl = TextEditingController(text: 'Kg');
  final jumlahCtrl = TextEditingController(text: '0');

  void dispose() {
    jenisCtrl.dispose();
    sumberCtrl.dispose();
    satuanCtrl.dispose();
    jumlahCtrl.dispose();
  }
}

class _HasilRowCtrl {
  final hasilCtrl = TextEditingController();
  final jumlahCtrl = TextEditingController();
  final ketCtrl = TextEditingController();

  void dispose() {
    hasilCtrl.dispose();
    jumlahCtrl.dispose();
    ketCtrl.dispose();
  }
}
