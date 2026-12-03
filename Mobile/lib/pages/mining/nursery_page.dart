import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import '../../services/nursery_service.dart';

class NurseryPage extends StatefulWidget {
  const NurseryPage({super.key});

  @override
  State<NurseryPage> createState() => _NurseryPageState();
}

class _NurseryPageState extends State<NurseryPage> with SingleTickerProviderStateMixin {
  static const Color _emerald = Color(0xFF059669);
  static const Color _navy = Color(0xFF0F172A);

  late TabController _tabCtrl;
  NurseryMasterBundle _masters = NurseryMasterBundle.defaultFallback();
  bool _loadingMasters = true;
  bool _submitting = false;

  final List<NurserySubmissionRecord> _submissions = [];

  // --- TAB 1: REVEGETASI (P0/P1/P2) ---
  DateTime _revDate = DateTime.now();
  NurseryIdName? _revPit;
  NurseryLocationMaster? _revLoc;
  NurseryIdName? _revPelaksana;
  final _revCrewCtrl = TextEditingController(text: 'Crew 1');
  final _revWorkersCtrl = TextEditingController(text: '10');
  final _revHoursCtrl = TextEditingController(text: '8.0');
  NurseryIdName? _revJobType;
  final _revLuasCtrl = TextEditingController();
  String _revCategoryFilter = 'Pionir';
  final List<_DynamicAssetRow> _revRows = [];

  // --- TAB 2: NURSERY HARIAN ---
  DateTime _nrsDate = DateTime.now();
  NurseryIdName? _nrsTxType;
  NurseryIdName? _nrsPelaksana;
  NurserySpeciesMaster? _nrsSpecies;
  NurseryLocationMaster? _nrsDestLoc;
  final _nrsQtyCtrl = TextEditingController();
  final _nrsNoteCtrl = TextEditingController();

  // --- TAB 3: PERMINTAAN BIBIT & MATERIAL ---
  final _reqNameCtrl = TextEditingController();
  String _reqCategory = 'Kontraktor Internal';
  final _reqCompanyCtrl = TextEditingController();
  final _reqPhoneCtrl = TextEditingController();
  final _reqEmailCtrl = TextEditingController();
  String _reqProgram = 'Penghijauan Area Kantor / Camp';
  final _reqLocCtrl = TextEditingController();
  final _reqLuasCtrl = TextEditingController();
  final _reqCoordCtrl = TextEditingController();
  DateTime _reqPickupDate = DateTime.now().add(const Duration(days: 3));
  final _reqTransportCtrl = TextEditingController();
  final List<_DynamicAssetRow> _reqRows = [];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
    _initData();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _revCrewCtrl.dispose();
    _revWorkersCtrl.dispose();
    _revHoursCtrl.dispose();
    _revLuasCtrl.dispose();
    _nrsQtyCtrl.dispose();
    _nrsNoteCtrl.dispose();
    _reqNameCtrl.dispose();
    _reqCompanyCtrl.dispose();
    _reqPhoneCtrl.dispose();
    _reqEmailCtrl.dispose();
    _reqLocCtrl.dispose();
    _reqLuasCtrl.dispose();
    _reqCoordCtrl.dispose();
    _reqTransportCtrl.dispose();
    for (final r in _revRows) {
      r.qtyCtrl.dispose();
    }
    for (final r in _reqRows) {
      r.qtyCtrl.dispose();
    }
    super.dispose();
  }

  Future<void> _initData() async {
    final bundle = await NurseryService.fetchMasters();
    final subs = await NurseryService.fetchRecentSubmissions();
    if (!mounted) return;
    setState(() {
      _masters = bundle;
      _loadingMasters = false;
      _submissions.clear();
      _submissions.addAll(subs);

      _revPit = bundle.pits.isNotEmpty ? bundle.pits.first : null;
      _revLoc = _filteredRevLocations.isNotEmpty ? _filteredRevLocations.first : null;
      _revPelaksana = bundle.contractors.isNotEmpty ? bundle.contractors.first : null;
      _revJobType = bundle.jobTypes.isNotEmpty ? bundle.jobTypes.first : null;

      _nrsTxType = bundle.txTypes.isNotEmpty ? bundle.txTypes.first : null;
      _nrsPelaksana = bundle.contractors.length > 1 ? bundle.contractors[1] : (bundle.contractors.isNotEmpty ? bundle.contractors.first : null);
      _nrsSpecies = bundle.species.isNotEmpty ? bundle.species.first : null;

      if (_revRows.isEmpty && bundle.species.isNotEmpty) {
        _revRows.add(_DynamicAssetRow(isMaterial: false, species: bundle.species.first));
      }
      if (_reqRows.isEmpty && bundle.species.isNotEmpty) {
        _reqRows.add(_DynamicAssetRow(isMaterial: false, species: bundle.species.first));
      }
    });
  }

  List<NurseryLocationMaster> get _filteredRevLocations {
    if (_revPit == null) return _masters.locations;
    final list = _masters.locations.where((l) => l.pitId == _revPit!.id || l.kodePit == _revPit!.kode).toList();
    return list.isNotEmpty ? list : _masters.locations;
  }

  int _isoWeek(DateTime d) {
    final firstJan = DateTime(d.year, 1, 1);
    final days = d.difference(firstJan).inDays;
    return ((days + firstJan.weekday) / 7).ceil().clamp(1, 53);
  }

  Future<void> _pickDate(DateTime current, ValueChanged<DateTime> onPicked) async {
    final res = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2024),
      lastDate: DateTime(2030),
    );
    if (res != null) onPicked(res);
  }

  Future<void> _fillGpsCoord() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.deniedForever || perm == LocationPermission.denied) {
        _showSnack('Izin lokasi belum diberikan', isError: true);
        return;
      }
      final pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
      setState(() {
        _reqCoordCtrl.text = '${pos.latitude.toStringAsFixed(6)}, ${pos.longitude.toStringAsFixed(6)}';
      });
    } catch (e) {
      _showSnack('Gagal mengambil koordinat GPS: $e', isError: true);
    }
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? const Color(0xFFDC2626) : _emerald,
      ),
    );
  }

  Future<void> _submitRevegetasi({bool isDraft = false}) async {
    if (_revLoc == null || _revJobType == null) {
      _showSnack('Pilih lokasi blok & jenis pekerjaan terlebih dahulu', isError: true);
      return;
    }
    final luas = double.tryParse(_revLuasCtrl.text.replaceAll(',', '.')) ?? 0;
    final details = _revRows
        .where((r) => (double.tryParse(r.qtyCtrl.text) ?? 0) > 0)
        .map((r) => {
              'spesiesId': r.isMaterial ? null : r.species?.spesiesId,
              'materialId': r.isMaterial ? r.material?.materialId : null,
              'namaItem': r.isMaterial ? r.material?.namaMaterial : r.species?.namaSpesies,
              'jumlah': double.tryParse(r.qtyCtrl.text) ?? 0,
              'satuan': r.isMaterial ? (r.material?.satuan ?? 'Kg') : (r.species?.satuan ?? 'Batang'),
            })
        .toList();

    if (details.isEmpty && luas <= 0) {
      _showSnack('Isi luas pekerjaan (Ha) atau minimal 1 rincian bibit/material', isError: true);
      return;
    }

    final totalQty = details.fold<double>(0, (a, b) => a + ((b['jumlah'] as num?)?.toDouble() ?? 0));
    final payload = {
      'tanggal': DateFormat('yyyy-MM-dd').format(_revDate),
      'weekNo': _isoWeek(_revDate),
      'lokasiId': _revLoc!.lokasiId,
      'pelaksanaId': _revPelaksana?.id,
      'crew': _revCrewCtrl.text.trim(),
      'jumlahPekerja': int.tryParse(_revWorkersCtrl.text) ?? 0,
      'jamKerja': double.tryParse(_revHoursCtrl.text) ?? 8.0,
      'pekerjaanId': _revJobType!.id,
      'luasDikerjakanHa': luas,
      'statusApproval': isDraft ? 'Draft' : 'Pending SPV',
      'details': details,
    };

    setState(() => _submitting = true);
    String finalStatus = isDraft ? 'Draft' : 'Pending SPV';
    bool savedToServer = false;
    try {
      await NurseryService.submitRevegetasi(payload);
      savedToServer = true;
    } catch (_) {
      // Backend endpoint will be wired next; keep local preview record
    }

    if (!mounted) return;
    setState(() {
      _submitting = false;
      _submissions.insert(
        0,
        NurserySubmissionRecord(
          id: 'REV-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}',
          modul: 'Revegetasi',
          tanggal: DateFormat('dd MMM yyyy').format(_revDate),
          lokasi: _revLoc!.displayLabel,
          ringkasan: '${_revJobType!.nama} • ${luas.toStringAsFixed(2)} Ha • ${totalQty.toStringAsFixed(0)} item',
          status: finalStatus,
          pelaksana: _revPelaksana?.nama ?? '-',
        ),
      );
      _revLuasCtrl.clear();
      for (final r in _revRows) {
        r.qtyCtrl.clear();
      }
    });

    _showSnack(
      savedToServer
          ? 'Laporan Revegetasi berhasil dikirim ($finalStatus)'
          : 'Tersimpan di antrean lokal ($finalStatus — siap sinkron saat backend aktif)',
    );
    _tabCtrl.animateTo(3);
  }

  Future<void> _submitNurseryTx() async {
    final qty = int.tryParse(_nrsQtyCtrl.text) ?? 0;
    if (_nrsTxType == null || _nrsSpecies == null || qty <= 0) {
      _showSnack('Pilih jenis transaksi, spesies, dan isi jumlah > 0', isError: true);
      return;
    }

    final payload = {
      'tanggal': DateFormat('yyyy-MM-dd').format(_nrsDate),
      'weekNo': _isoWeek(_nrsDate),
      'bulan': _nrsDate.month,
      'tahun': _nrsDate.year,
      'jenisTxId': _nrsTxType!.id,
      'pelaksanaId': _nrsPelaksana?.id,
      'spesiesId': _nrsSpecies!.spesiesId,
      'jumlah': qty,
      'lokasiId': _nrsDestLoc?.lokasiId,
      'keterangan': _nrsNoteCtrl.text.trim(),
      'statusApproval': 'Pending SPV',
    };

    setState(() => _submitting = true);
    bool savedToServer = false;
    try {
      await NurseryService.submitNurseryTx(payload);
      savedToServer = true;
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _submitting = false;
      _submissions.insert(
        0,
        NurserySubmissionRecord(
          id: 'NRS-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}',
          modul: 'Nursery',
          tanggal: DateFormat('dd MMM yyyy').format(_nrsDate),
          lokasi: _nrsDestLoc?.displayLabel ?? 'Nursery IPM',
          ringkasan: '${_nrsTxType!.nama} • ${_nrsSpecies!.namaSpesies} ($qty ${_nrsSpecies!.satuan})',
          status: 'Pending SPV',
          pelaksana: _nrsPelaksana?.nama ?? 'Nursery IPM',
        ),
      );
      _nrsQtyCtrl.clear();
      _nrsNoteCtrl.clear();
    });

    _showSnack(
      savedToServer
          ? 'Transaksi Nursery berhasil dikirim ke SPV'
          : 'Tersimpan di antrean lokal (siap sinkron saat backend aktif)',
    );
    _tabCtrl.animateTo(3);
  }

  Future<void> _submitPermintaan() async {
    if (_reqNameCtrl.text.trim().isEmpty || _reqLocCtrl.text.trim().isEmpty) {
      _showSnack('Nama pemohon dan rencana lokasi tanam wajib diisi', isError: true);
      return;
    }
    final details = _reqRows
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
      _showSnack('Isi minimal 1 item permintaan bibit atau material', isError: true);
      return;
    }

    final payload = {
      'namaPemohon': _reqNameCtrl.text.trim(),
      'kategoriPemohon': _reqCategory,
      'perusahaanInstansi': _reqCompanyCtrl.text.trim(),
      'noHp': _reqPhoneCtrl.text.trim(),
      'email': _reqEmailCtrl.text.trim(),
      'kategoriProgram': _reqProgram,
      'rencanaLokasi': _reqLocCtrl.text.trim(),
      'estimasiLuasHa': double.tryParse(_reqLuasCtrl.text.replaceAll(',', '.')) ?? 0,
      'titikKoordinat': _reqCoordCtrl.text.trim(),
      'tanggalRencanaAmbil': DateFormat('yyyy-MM-dd').format(_reqPickupDate),
      'kebutuhanAngkut': _reqTransportCtrl.text.trim(),
      'details': details,
    };

    setState(() => _submitting = true);
    bool savedToServer = false;
    try {
      await NurseryService.submitPermintaanBibit(payload);
      savedToServer = true;
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _submitting = false;
      _submissions.insert(
        0,
        NurserySubmissionRecord(
          id: 'REQ-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}',
          modul: 'Permintaan Bibit',
          tanggal: DateFormat('dd MMM yyyy').format(DateTime.now()),
          lokasi: _reqLocCtrl.text.trim(),
          ringkasan: '${_reqNameCtrl.text.trim()} • ${details.length} item ($_reqProgram)',
          status: 'Pending SPV',
          pelaksana: _reqCompanyCtrl.text.trim().isNotEmpty ? _reqCompanyCtrl.text.trim() : _reqCategory,
        ),
      );
      _reqLocCtrl.clear();
      _reqLuasCtrl.clear();
      _reqTransportCtrl.clear();
      for (final r in _reqRows) {
        r.qtyCtrl.clear();
      }
    });

    _showSnack(
      savedToServer
          ? 'Permintaan bibit berhasil diajukan ke SPV'
          : 'Permintaan tersimpan di antrean lokal (siap sinkron saat backend aktif)',
    );
    _tabCtrl.animateTo(3);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: _navy),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Reklamasi & Nursery',
              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: _navy),
            ),
            Text(
              'ONE MONSTERA • Input & Monitoring',
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: _emerald),
            ),
          ],
        ),
        actions: [
          if (_masters.fromFallback)
            Container(
              margin: const EdgeInsets.only(right: 12),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                'Mode Master Lokal',
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFFB45309)),
              ),
            ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          indicatorColor: _emerald,
          indicatorWeight: 3,
          labelColor: _emerald,
          unselectedLabelColor: const Color(0xFF64748B),
          labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
          tabs: [
            const Tab(text: 'Input Revegetasi'),
            const Tab(text: 'Input Nursery'),
            const Tab(text: 'Permintaan Bibit'),
            Tab(text: 'Riwayat (${_submissions.length})'),
          ],
        ),
      ),
      body: _loadingMasters
          ? const Center(child: CircularProgressIndicator(color: _emerald))
          : TabBarView(
              controller: _tabCtrl,
              children: [
                _buildRevegetasiTab(),
                _buildNurseryTxTab(),
                _buildPermintaanTab(),
                _buildRiwayatTab(),
              ],
            ),
    );
  }

  Widget _buildRevegetasiTab() {
    final locs = _filteredRevLocations;
    final filteredSpecies = _masters.species.where((s) => s.kategori == _revCategoryFilter).toList();

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _sectionCard(
          title: 'A. Identitas Waktu & Lokasi',
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: _dateTile(
                      label: 'Tanggal',
                      date: _revDate,
                      onTap: () => _pickDate(_revDate, (d) => setState(() => _revDate = d)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: _infoBadgeBox('Week (Auto)', 'W${_isoWeek(_revDate)} • ${_revDate.year}'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<NurseryIdName>(
                initialValue: _revPit,
                decoration: _inputDeco('Pit'),
                items: _masters.pits.map((p) => DropdownMenuItem(value: p, child: Text(p.nama))).toList(),
                onChanged: (v) {
                  setState(() {
                    _revPit = v;
                    final next = _filteredRevLocations;
                    _revLoc = next.isNotEmpty ? next.first : null;
                  });
                },
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<NurseryLocationMaster>(
                initialValue: locs.contains(_revLoc) ? _revLoc : (locs.isNotEmpty ? locs.first : null),
                isExpanded: true,
                decoration: _inputDeco('Area / Sub-Area / Blok STL'),
                items: locs
                    .map((l) => DropdownMenuItem(
                          value: l,
                          child: Text(l.displayLabel, overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (v) => setState(() => _revLoc = v),
              ),
              if (_revLoc != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFA7F3D0)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Luas STL Blok: ${_revLoc!.luasStlHa.toStringAsFixed(2)} Ha',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF065F46)),
                      ),
                      Text(
                        'Status: ${_revLoc!.statusArea.isNotEmpty ? _revLoc!.statusArea : "PPKH"}',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _emerald),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          title: 'B. Pelaksana & Manpower',
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<NurseryIdName>(
                      initialValue: _revPelaksana,
                      isExpanded: true,
                      decoration: _inputDeco('Pelaksana'),
                      items: _masters.contractors.map((c) => DropdownMenuItem(value: c, child: Text(c.nama))).toList(),
                      onChanged: (v) => setState(() => _revPelaksana = v),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _revCrewCtrl,
                      decoration: _inputDeco('Crew / Tim'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _revWorkersCtrl,
                      keyboardType: TextInputType.number,
                      decoration: _inputDeco('Jumlah Pekerja'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _revHoursCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: _inputDeco('Jam Kerja'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          title: 'C. Detail Pekerjaan & Rincian Spesies',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<NurseryIdName>(
                initialValue: _revJobType,
                isExpanded: true,
                decoration: _inputDeco('Jenis Pekerjaan'),
                items: _masters.jobTypes
                    .map((j) => DropdownMenuItem(value: j, child: Text('${j.extra} • ${j.nama}')))
                    .toList(),
                onChanged: (v) => setState(() => _revJobType = v),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _revLuasCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: _inputDeco('Luas Pekerjaan (Ha)', hint: 'Contoh: 0.93'),
              ),
              const SizedBox(height: 12),
              Row(
                children: ['Pionir', 'Primer', 'Fruits'].map((cat) {
                  final sel = _revCategoryFilter == cat;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(cat),
                      selected: sel,
                      selectedColor: _emerald,
                      labelStyle: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: sel ? Colors.white : _navy),
                      onSelected: (_) => setState(() => _revCategoryFilter = cat),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),
              ..._revRows.asMap().entries.map((entry) {
                final idx = entry.key;
                final row = entry.value;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: DropdownButtonFormField<NurserySpeciesMaster>(
                          initialValue: filteredSpecies.contains(row.species)
                              ? row.species
                              : (filteredSpecies.isNotEmpty ? filteredSpecies.first : _masters.species.first),
                          isExpanded: true,
                          decoration: _inputDeco('Spesies #${idx + 1}'),
                          items: (filteredSpecies.isNotEmpty ? filteredSpecies : _masters.species)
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
                          decoration: _inputDeco('Jumlah', hint: 'Btg'),
                        ),
                      ),
                      if (_revRows.length > 1)
                        IconButton(
                          icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFEF4444), size: 20),
                          onPressed: () => setState(() {
                            row.qtyCtrl.dispose();
                            _revRows.removeAt(idx);
                          }),
                        ),
                    ],
                  ),
                );
              }),
              TextButton.icon(
                onPressed: () {
                  final sp = filteredSpecies.isNotEmpty ? filteredSpecies.first : _masters.species.first;
                  setState(() => _revRows.add(_DynamicAssetRow(isMaterial: false, species: sp)));
                },
                icon: const Icon(Icons.add_circle_outline_rounded, size: 18, color: _emerald),
                label: const Text('Tambah Baris Spesies', style: TextStyle(color: _emerald, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _submitting ? null : () => _submitRevegetasi(isDraft: true),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  side: const BorderSide(color: Color(0xFFCBD5E1)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Simpan Draft', style: TextStyle(fontWeight: FontWeight.w700, color: _navy)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: ElevatedButton.icon(
                onPressed: _submitting ? null : () => _submitRevegetasi(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _emerald,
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
    );
  }

  Widget _buildNurseryTxTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _sectionCard(
          title: 'Transaksi Harian Nursery (Produksi / Keluar / Mati)',
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: _dateTile(
                      label: 'Tanggal Transaksi',
                      date: _nrsDate,
                      onTap: () => _pickDate(_nrsDate, (d) => setState(() => _nrsDate = d)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: _infoBadgeBox('Week', 'W${_isoWeek(_nrsDate)}'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<NurseryIdName>(
                initialValue: _nrsTxType,
                isExpanded: true,
                decoration: _inputDeco('Jenis Transaksi'),
                items: _masters.txTypes
                    .map((t) => DropdownMenuItem(value: t, child: Text('[${t.extra}] ${t.nama}')))
                    .toList(),
                onChanged: (v) => setState(() => _nrsTxType = v),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<NurseryIdName>(
                initialValue: _nrsPelaksana,
                isExpanded: true,
                decoration: _inputDeco('Pelaksana / Tim Nursery'),
                items: _masters.contractors.map((c) => DropdownMenuItem(value: c, child: Text(c.nama))).toList(),
                onChanged: (v) => setState(() => _nrsPelaksana = v),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<NurserySpeciesMaster>(
                initialValue: _nrsSpecies,
                isExpanded: true,
                decoration: _inputDeco('Nama Spesies Bibit'),
                items: _masters.species
                    .map((s) => DropdownMenuItem(value: s, child: Text('${s.namaSpesies} (${s.kategori})')))
                    .toList(),
                onChanged: (v) => setState(() => _nrsSpecies = v),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _nrsQtyCtrl,
                keyboardType: TextInputType.number,
                decoration: _inputDeco('Jumlah Bibit (${_nrsSpecies?.satuan ?? "Batang"})', hint: 'Contoh: 250'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<NurseryLocationMaster?>(
                initialValue: _nrsDestLoc,
                isExpanded: true,
                decoration: _inputDeco('Lokasi Tujuan (Opsional bila Bibit Keluar)'),
                items: [
                  const DropdownMenuItem<NurseryLocationMaster?>(value: null, child: Text('Nursery IPM (Internal)')),
                  ..._masters.locations.map((l) => DropdownMenuItem(value: l, child: Text(l.displayLabel))),
                ],
                onChanged: (v) => setState(() => _nrsDestLoc = v),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _nrsNoteCtrl,
                maxLines: 2,
                decoration: _inputDeco('Keterangan / Penyebab Mati / Catatan'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        ElevatedButton.icon(
          onPressed: _submitting ? null : _submitNurseryTx,
          style: ElevatedButton.styleFrom(
            backgroundColor: _emerald,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
          label: const Text('Simpan Transaksi Nursery', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
      ],
    );
  }

  Widget _buildPermintaanTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _sectionCard(
          title: 'A. Identitas Pemohon',
          child: Column(
            children: [
              TextFormField(controller: _reqNameCtrl, decoration: _inputDeco('Nama Pemohon *')),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _reqCategory,
                decoration: _inputDeco('Kategori Pemohon'),
                items: const ['Kontraktor Internal', 'Internal Camp / Office', 'CSR / Eksternal']
                    .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                    .toList(),
                onChanged: (v) => setState(() => _reqCategory = v ?? _reqCategory),
              ),
              const SizedBox(height: 10),
              TextFormField(controller: _reqCompanyCtrl, decoration: _inputDeco('Perusahaan / Instansi')),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _reqPhoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: _inputDeco('No HP / WA'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _reqEmailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      decoration: _inputDeco('Email'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          title: 'B. Tujuan Program & Lokasi Penanaman',
          child: Column(
            children: [
              DropdownButtonFormField<String>(
                initialValue: _reqProgram,
                decoration: _inputDeco('Kategori Program'),
                items: const ['Penghijauan Area Kantor / Camp', 'CSR / Penghijauan Desa', 'Rehabilitasi Fasilitas Tambang']
                    .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                    .toList(),
                onChanged: (v) => setState(() => _reqProgram = v ?? _reqProgram),
              ),
              const SizedBox(height: 10),
              TextFormField(controller: _reqLocCtrl, decoration: _inputDeco('Rencana Lokasi Penanaman *')),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _reqLuasCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: _inputDeco('Estimasi Luas (Ha)'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      controller: _reqCoordCtrl,
                      decoration: _inputDeco('Titik Koordinat').copyWith(
                        suffixIcon: IconButton(
                          tooltip: 'Ambil GPS',
                          icon: const Icon(Icons.my_location_rounded, color: _emerald, size: 18),
                          onPressed: _fillGpsCoord,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          title: 'C. Rincian Permintaan Bibit & Material',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ..._reqRows.asMap().entries.map((entry) {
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
                            selectedColor: _emerald,
                            labelStyle: TextStyle(fontSize: 11, color: !row.isMaterial ? Colors.white : _navy),
                            onSelected: (_) => setState(() {
                              row.isMaterial = false;
                              row.species ??= _masters.species.first;
                            }),
                          ),
                          const SizedBox(width: 6),
                          ChoiceChip(
                            label: const Text('Pupuk / Material'),
                            selected: row.isMaterial,
                            selectedColor: const Color(0xFF0284C7),
                            labelStyle: TextStyle(fontSize: 11, color: row.isMaterial ? Colors.white : _navy),
                            onSelected: (_) => setState(() {
                              row.isMaterial = true;
                              row.material ??= _masters.materials.first;
                            }),
                          ),
                          const Spacer(),
                          if (_reqRows.length > 1)
                            IconButton(
                              icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFEF4444), size: 20),
                              onPressed: () => setState(() {
                                row.qtyCtrl.dispose();
                                _reqRows.removeAt(idx);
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
                                    initialValue: row.material ?? _masters.materials.first,
                                    isExpanded: true,
                                    decoration: _inputDeco('Nama Material'),
                                    items: _masters.materials
                                        .map((m) => DropdownMenuItem(value: m, child: Text(m.namaMaterial)))
                                        .toList(),
                                    onChanged: (v) => setState(() => row.material = v),
                                  )
                                : DropdownButtonFormField<NurserySpeciesMaster>(
                                    initialValue: row.species ?? _masters.species.first,
                                    isExpanded: true,
                                    decoration: _inputDeco('Nama Spesies'),
                                    items: _masters.species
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
                              decoration: _inputDeco(
                                'Jumlah',
                                hint: row.isMaterial ? (row.material?.satuan ?? 'Kg') : 'Btg',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
              TextButton.icon(
                onPressed: () => setState(
                  () => _reqRows.add(_DynamicAssetRow(isMaterial: false, species: _masters.species.first)),
                ),
                icon: const Icon(Icons.add_circle_outline_rounded, size: 18, color: _emerald),
                label: const Text('Tambah Item Permintaan', style: TextStyle(color: _emerald, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          title: 'D. Jadwal Pengambilan',
          child: Column(
            children: [
              _dateTile(
                label: 'Tanggal Rencana Pengambilan',
                date: _reqPickupDate,
                onTap: () => _pickDate(_reqPickupDate, (d) => setState(() => _reqPickupDate = d)),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _reqTransportCtrl,
                decoration: _inputDeco('Kebutuhan Angkut / Catatan Tambahan'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        ElevatedButton.icon(
          onPressed: _submitting ? null : _submitPermintaan,
          style: ElevatedButton.styleFrom(
            backgroundColor: _navy,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          icon: const Icon(Icons.send_rounded, size: 18),
          label: const Text('Ajukan Permintaan (Kirim ke SPV)', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _buildRiwayatTab() {
    if (_submissions.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Belum ada data input pada sesi ini.\nSilakan input melalui tab Revegetasi, Nursery, atau Permintaan Bibit.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: _submissions.length,
      itemBuilder: (_, idx) {
        final s = _submissions[idx];
        Color badgeColor = const Color(0xFFD97706);
        if (s.status.contains('Approved')) badgeColor = _emerald;
        if (s.status.contains('Draft')) badgeColor = const Color(0xFF64748B);
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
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
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: _emerald.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(s.modul, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: _emerald)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(s.tanggal, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(s.status, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: badgeColor)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(s.lokasi, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _navy)),
              const SizedBox(height: 2),
              Text(s.ringkasan, style: const TextStyle(fontSize: 12, color: Color(0xFF334155))),
              const SizedBox(height: 4),
              Text('Pelaksana: ${s.pelaksana} • ID: ${s.id}', style: const TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8))),
            ],
          ),
        );
      },
    );
  }

  Widget _sectionCard({required String title, required Widget child}) {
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
          Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: _navy)),
          const Divider(height: 18),
          child,
        ],
      ),
    );
  }

  Widget _dateTile({required String label, required DateTime date, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: InputDecorator(
        decoration: _inputDeco(label),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(DateFormat('dd MMM yyyy').format(date), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            const Icon(Icons.calendar_today_rounded, size: 16, color: _emerald),
          ],
        ),
      ),
    );
  }

  Widget _infoBadgeBox(String label, String val) {
    return InputDecorator(
      decoration: _inputDeco(label),
      child: Text(val, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _emerald)),
    );
  }

  InputDecoration _inputDeco(String label, {String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _emerald, width: 1.5)),
    );
  }
}

class _DynamicAssetRow {
  bool isMaterial;
  NurserySpeciesMaster? species;
  NurseryMaterialMaster? material;
  final TextEditingController qtyCtrl = TextEditingController();

  _DynamicAssetRow({required this.isMaterial, this.species});
}
