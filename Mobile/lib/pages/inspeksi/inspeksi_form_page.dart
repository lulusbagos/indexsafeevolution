import '../../utils/app_date_time_picker.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../models/inspection_hub_model.dart';
import '../../services/api.dart';
import '../../services/database.dart';
import '../../services/inspection_question_service.dart';
import '../../services/offline_sync_service.dart';
import '../../services/preference.dart';
import '../../utils/enums.dart';
import '../../widgets/sap_form_widgets.dart';
import '../../widgets/snackbar_msg.dart';
import '../../widgets/top_bar.dart';
import '../../widgets/professional_success_sheet.dart';

class InspeksiFormPage extends StatefulWidget {
  const InspeksiFormPage(this.module, {this.idx, this.editItem, super.key});

  final Module module;
  final int? idx;
  final InspectionReportItem? editItem;

  @override
  State<InspeksiFormPage> createState() => _InspeksiFormPageState();
}

class _CheckpointItem {
  final String key;
  final String moduleTitle;
  final String question;
  int score = 2; // 2: YA, 1: N/A, 0: TIDAK
  File? photo;
  String? remark;

  _CheckpointItem({
    required this.key,
    required this.moduleTitle,
    required this.question,
  });
}

class _CustomQuestion {
  final String id;
  final String question;
  final int optionType; // 2: YA/TIDAK, 3: YA/N/A/TIDAK
  int score;
  File? photo;
  String? remark;

  _CustomQuestion({
    required this.id,
    required this.question,
    this.optionType = 3,
    this.score = 2,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'question': question,
        'option_type': optionType,
        'score': score,
        'photo_path': photo?.path,
        'remark': remark,
      };
}

class _PjaCandidate {
  final int id;
  final String nik;
  final String nama;
  final String jabatan;
  final String departemen;
  final String perusahaan;
  final String? foto;

  const _PjaCandidate({
    required this.id,
    required this.nik,
    required this.nama,
    required this.jabatan,
    required this.departemen,
    required this.perusahaan,
    this.foto,
  });
}

class _InspeksiFormPageState extends State<InspeksiFormPage> {
  final _db = DatabaseService();
  final _api = ApiService();
  final _profile = PreferenceService.getProfile();

  // Controllers
  final _lokasiSpesifikCtrl = TextEditingController();
  final _detilLokasiCtrl = TextEditingController();
  final _catatanCtrl = TextEditingController();
  final _pjaSearchCtrl = TextEditingController();

  // Form State
  DateTime _tanggal = DateTime.now();
  TimeOfDay _waktu = TimeOfDay.now();
  String _jenisInspeksi = 'INSPEKSI TERENCANA (PLANNED)';
  String _area = '';
  String? _selectedBenchmark;
  List<String> _masterAreas = [];
  List<String> _benchmarksList = [];
  bool _isLoadingAreas = false;
  bool _isLoadingBenchmarks = false;
  bool _isSaving = false;
  VoidCallback? _onBenchmarksLoadedModal;
  VoidCallback? _onAreasLoadedModal;

  // PJA Selection
  _PjaCandidate? _selectedPja;
  List<_PjaCandidate> _pjaSearchResults = [];
  bool _isSearchingPja = false;
  List<_PjaCandidate> _areaAssignedPjas = [];
  bool _isLoadingAreaPjas = false;

  // 15 Standard Checkpoints dari Web /Inspection/Index
  List<_CheckpointItem> _checkpoints = [];

  // Dynamic Custom Questions (Standardisasi Form)
  final List<_CustomQuestion> _customQuestions = [];

  // Theme Colors
  static const Color primaryGreen = Color(0xFF0F766E); // Deep Teal / Emerald
  static const Color lightGreen = Color(0xFFECFDF5);
  static const Color borderGreen = Color(0xFFA7F3D0);

  final List<String> _defaultAreas = [
    'PIT AREA',
    'DISPOSAL AREA',
    'HAULING ROAD',
    'ROM STOCKPILE',
    'WORKSHOP',
    'WAREHOUSE',
    'PORT / JETTY',
    'CAMP / MESS',
    'OFFICE AREA',
    'FUEL STATION',
    'WATER TREATMENT',
    'EXPLORATION',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.module == Module.inspectionWeekly) {
      _jenisInspeksi = 'INSPEKSI MINGGUAN (WEEKLY)';
    }
    _initCheckpoints();
    if (widget.editItem != null) {
      _prefillFromEditItem(widget.editItem!);
    }
    _loadAreasFromMaster();
    if (widget.editItem == null) {
      _fillGpsFromDevice(silent: true);
    }
  }

  void _prefillFromEditItem(InspectionReportItem item) {
    final parsedDate = DateTime.tryParse(item.tanggal);
    if (parsedDate != null) _tanggal = parsedDate;
    final tParts = item.waktu.split(':');
    if (tParts.length >= 2) {
      final h = int.tryParse(tParts[0]);
      final m = int.tryParse(tParts[1]);
      if (h != null && m != null) {
        _waktu = TimeOfDay(hour: h.clamp(0, 23), minute: m.clamp(0, 59));
      }
    }
    if (item.jenisInspeksi.isNotEmpty) {
      _jenisInspeksi = item.jenisInspeksi;
    }
    _area = item.area;
    if (item.lokasi.isNotEmpty) {
      _selectedBenchmark = item.lokasi;
      _detilLokasiCtrl.text = item.lokasi;
    }
    if ((item.detilLokasi ?? '').isNotEmpty) {
      _lokasiSpesifikCtrl.text = item.detilLokasi!;
    }
    if ((item.catatan ?? '').isNotEmpty) {
      _catatanCtrl.text = item.catatan!;
    }
    if ((item.pja ?? '').isNotEmpty || (item.nikPja ?? '').isNotEmpty) {
      _selectedPja = _PjaCandidate(
        id: 0,
        nik: item.nikPja ?? '',
        nama: item.pja ?? '',
        jabatan: 'PJA',
        departemen: item.departemenPja ?? '',
        perusahaan: '',
      );
    }
    for (var cp in _checkpoints) {
      if (item.scores.containsKey(cp.key)) {
        cp.score = item.scores[cp.key]!;
      }
    }
  }

  @override
  void dispose() {
    _lokasiSpesifikCtrl.dispose();
    _detilLokasiCtrl.dispose();
    _catatanCtrl.dispose();
    _pjaSearchCtrl.dispose();
    super.dispose();
  }

  void _initCheckpoints() {
    _checkpoints = InspectionQuestionService.defaultQuestions
        .map((q) => _CheckpointItem(
              key: q.key,
              moduleTitle: q.moduleTitle,
              question: q.question,
            ))
        .toList();
    _loadDynamicCheckpoints();
  }

  Future<void> _loadDynamicCheckpoints() async {
    try {
      final dynamicQuestions =
          await InspectionQuestionService.instance.loadQuestions();
      if (!mounted) return;

      final existingScores = <String, int>{
        for (var c in _checkpoints) c.key: c.score
      };
      final existingPhotos = <String, File?>{
        for (var c in _checkpoints) c.key: c.photo
      };
      final existingRemarks = <String, String?>{
        for (var c in _checkpoints) c.key: c.remark
      };

      final updatedList = dynamicQuestions.where((q) => !q.isCustom).map((q) {
        final cp = _CheckpointItem(
          key: q.key,
          moduleTitle: q.moduleTitle,
          question: q.question,
        );
        if (existingScores.containsKey(q.key)) cp.score = existingScores[q.key]!;
        if (existingPhotos.containsKey(q.key)) cp.photo = existingPhotos[q.key];
        if (existingRemarks.containsKey(q.key)) cp.remark = existingRemarks[q.key];
        return cp;
      }).toList();

      if (updatedList.isNotEmpty) {
        setState(() {
          _checkpoints = updatedList;
        });
      }
    } catch (_) {}
  }

  Future<void> _loadAreasFromMaster({VoidCallback? onDone}) async {
    if (_isLoadingAreas) return;
    if (mounted) setState(() => _isLoadingAreas = true);

    final profile = PreferenceService.getProfile();
    final companyId = profile?.companyId ?? 1;

    try {
      final sqldb = await _db.database;

      // 1. Inisialisasi tabel SQLite tbl_m_benchmark lokal
      await sqldb.execute('''
        CREATE TABLE IF NOT EXISTS tbl_m_benchmark (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          perusahaan_id INTEGER,
          area_utama TEXT,
          nama_benchmark TEXT,
          created_by_nik TEXT,
          created_by_name TEXT,
          created_at TEXT
        )
      ''');

      // Bersihkan entri invalid CAMP EKSPLORASI jika ada
      await sqldb.execute(
          "DELETE FROM tbl_m_benchmark WHERE area_utama LIKE '%CAMP EKSPLORASI%' OR nama_benchmark = 'CAMP EKSPLORASI BLOCK CENTRAL'");

      // 2. Baca dari SQLite lokal (semua area yang tersimpan di tbl_m_benchmark & locations)
      final localAreas = await sqldb.rawQuery(
        "SELECT DISTINCT area_utama FROM tbl_m_benchmark WHERE area_utama IS NOT NULL AND area_utama != '' AND area_utama NOT LIKE '%CAMP EKSPLORASI%' ORDER BY area_utama",
      );

      List<String> locAreas = [];
      try {
        final locRows = await sqldb.rawQuery(
          "SELECT DISTINCT area FROM locations WHERE area IS NOT NULL AND area != '' ORDER BY area",
        );
        locAreas = locRows.map((e) => e['area'].toString().trim()).toList();
      } catch (_) {}

      final combinedLocal = {
        ...localAreas.map((e) => e['area_utama'].toString().trim()),
        ...locAreas,
      }.where((s) => s.isNotEmpty && !s.toUpperCase().contains('CAMP EKSPLORASI')).toSet().toList()..sort();

      if (combinedLocal.isNotEmpty && mounted) {
        setState(() {
          _masterAreas = combinedLocal;
          if (_area.isEmpty && _masterAreas.isNotEmpty) {
            _area = _masterAreas.first;
            _loadBenchmarksForArea(_area);
            _loadAreaPjas(_area);
          }
        });
        onDone?.call();
        _onAreasLoadedModal?.call();
      }

      // 3. Refresh dari server API tbl_m_benchmark sesuai perusahaan_id user login
      final serverAreas = await _api.getMasterAreas(perusahaanId: companyId);
      if (serverAreas.isNotEmpty && mounted) {
        final cleanServer = serverAreas
            .where((s) => !s.toUpperCase().contains('CAMP EKSPLORASI'))
            .toList();
        setState(() {
          _masterAreas = {..._masterAreas, ...cleanServer}.toList()..sort();
          if (_area.isEmpty && _masterAreas.isNotEmpty) {
            _area = _masterAreas.first;
            _loadBenchmarksForArea(_area);
            _loadAreaPjas(_area);
          }
        });
        onDone?.call();
        _onAreasLoadedModal?.call();

        // Simpan ke SQLite untuk mode offline
        final batch = sqldb.batch();
        for (final a in cleanServer) {
          batch.rawInsert(
            '''INSERT OR IGNORE INTO tbl_m_benchmark (perusahaan_id, area_utama, nama_benchmark, created_at)
               VALUES (?, ?, '', ?)''',
            [companyId, a, DateTime.now().toIso8601String()],
          );
        }
        await batch.commit(noResult: true);
      }
    } catch (e) {
      debugPrint('[InspeksiForm] Load areas: $e');
    } finally {
      if (mounted) {
        if (_masterAreas.isEmpty) {
          setState(() {
            _masterAreas = _defaultAreas;
            if (_area.isEmpty) _area = _defaultAreas.first;
          });
          _loadBenchmarksForArea(_area);
          _loadAreaPjas(_area);
        }
        setState(() => _isLoadingAreas = false);
      }
    }
  }

  Future<void> _loadBenchmarksForArea(String area,
      {VoidCallback? onDone}) async {
    final cleanArea = area.trim();
    if (cleanArea.isEmpty) {
      if (mounted) {
        setState(() {
          _benchmarksList = [];
          _isLoadingBenchmarks = false;
        });
      }
      onDone?.call();
      _onBenchmarksLoadedModal?.call();
      return;
    }

    if (mounted) setState(() => _isLoadingBenchmarks = true);
    final profile = PreferenceService.getProfile();
    final companyId = profile?.companyId ?? 1;

    try {
      final sqldb = await _db.database;

      // 1. Inisialisasi tabel SQLite jika belum ada
      await sqldb.execute('''
        CREATE TABLE IF NOT EXISTS tbl_m_benchmark (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          perusahaan_id INTEGER,
          area_utama TEXT,
          nama_benchmark TEXT,
          created_by_nik TEXT,
          created_by_name TEXT,
          created_at TEXT
        )
      ''');

      // 2. Baca cache lokal untuk area ini
      final localRows = await sqldb.rawQuery(
        "SELECT DISTINCT nama_benchmark FROM tbl_m_benchmark WHERE area_utama = ? AND nama_benchmark IS NOT NULL AND nama_benchmark != '' ORDER BY nama_benchmark",
        [cleanArea],
      );
      if (localRows.isNotEmpty && mounted) {
        setState(() {
          _benchmarksList = localRows
              .map((e) => e['nama_benchmark'].toString().trim())
              .where((s) => s.isNotEmpty)
              .toSet()
              .toList()
            ..sort();
          if (_benchmarksList.isNotEmpty &&
              (_selectedBenchmark == null ||
                  !_benchmarksList.contains(_selectedBenchmark))) {
            _selectedBenchmark = _benchmarksList.first;
            _detilLokasiCtrl.text = _selectedBenchmark!;
          }
        });
        onDone?.call();
        _onBenchmarksLoadedModal?.call();
      }

      // 3. Ambil dari server API tbl_m_benchmark sesuai perusahaan_id user login
      final serverBenchmarks =
          await _api.getBenchmarks(cleanArea, perusahaanId: companyId);
      if (serverBenchmarks.isNotEmpty && mounted) {
        setState(() {
          _benchmarksList = serverBenchmarks;
          if (_benchmarksList.isNotEmpty &&
              (_selectedBenchmark == null ||
                  !_benchmarksList.contains(_selectedBenchmark))) {
            _selectedBenchmark = _benchmarksList.first;
            _detilLokasiCtrl.text = _selectedBenchmark!;
          }
        });
        onDone?.call();
        _onBenchmarksLoadedModal?.call();

        // Simpan ke SQLite tbl_m_benchmark
        final batch = sqldb.batch();
        for (final b in serverBenchmarks) {
          batch.rawInsert(
            '''INSERT OR IGNORE INTO tbl_m_benchmark (perusahaan_id, area_utama, nama_benchmark, created_at)
               VALUES (?, ?, ?, ?)''',
            [companyId, cleanArea, b, DateTime.now().toIso8601String()],
          );
        }
        await batch.commit(noResult: true);
      }
    } catch (e) {
      debugPrint('[InspeksiForm] Load benchmarks: $e');
    } finally {
      if (mounted) setState(() => _isLoadingBenchmarks = false);
    }
  }

  Future<void> _saveNewCustomBenchmark(String name) async {
    final cleanName = name.trim().toUpperCase();
    if (cleanName.isEmpty) return;
    if (_area.isEmpty) {
      SnackBarMsg.warning(context, 'Pilih Area Utama terlebih dahulu.');
      return;
    }

    final existingMatch = _benchmarksList.firstWhere(
      (b) => b.trim().toUpperCase() == cleanName,
      orElse: () => '',
    );
    if (existingMatch.isNotEmpty) {
      setState(() {
        _selectedBenchmark = existingMatch;
        _detilLokasiCtrl.text = existingMatch;
      });
      if (mounted) {
        SnackBarMsg.info(
            context, 'Benchmark "$existingMatch" sudah terdaftar dan telah dipilih.');
      }
      return;
    }

    final profile = PreferenceService.getProfile();
    final userNik = profile?.noNik ?? '';
    final userName = profile?.namaLengkap ?? '';

    setState(() {
      _benchmarksList.add(cleanName);
      _benchmarksList.sort();
      _selectedBenchmark = cleanName;
      _detilLokasiCtrl.text = cleanName;
    });

    try {
      final sqldb = await _db.database;
      await sqldb.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_bm_area_name ON tbl_m_benchmark (area_utama, nama_benchmark);');
      await sqldb.rawInsert(
        '''INSERT OR IGNORE INTO tbl_m_benchmark (perusahaan_id, area_utama, nama_benchmark, created_by_nik, created_by_name, created_at)
           VALUES (?, ?, ?, ?, ?, ?)''',
        [
          1,
          _area,
          cleanName,
          userNik,
          userName,
          DateTime.now().toIso8601String()
        ],
      );
    } catch (_) {}

    try {
      final res = await _api.createBenchmark(
        areaUtama: _area,
        namaBenchmark: cleanName,
        perusahaanId: 1,
        createdByNik: userNik,
        createdByName: userName,
      );
      if (mounted) {
        if (res != null) {
          SnackBarMsg.success(
              context, 'Benchmark "$cleanName" berhasil disimpan!');
        } else {
          SnackBarMsg.info(
              context, 'Benchmark "$cleanName" tersimpan di HP (Mode Offline)');
        }
      }
    } catch (_) {}
  }

  void _fillGpsFromDevice({bool silent = false}) {
    fillGpsCoordinate(
      context,
      _detilLokasiCtrl,
      () => setState(() {}),
      silent: silent,
    );
  }

  void _selectSelfAsPja() {
    final profile = _profile;
    if (profile == null) return;
    final myNik = (profile.noNik ?? '').trim();
    final myNama = (profile.namaLengkap ?? '').trim();
    if (myNik.isEmpty && myNama.isEmpty) return;

    setState(() {
      _selectedPja = _PjaCandidate(
        id: profile.id ?? 0,
        nik: myNik,
        nama: myNama,
        jabatan: (profile.posisi ?? profile.jabatan ?? 'Foreman/Officer').toString(),
        departemen: (profile.depart ?? 'SYSTEM INTEGRATIONS').toString(),
        perusahaan: (profile.company ?? 'PT INDEXIM COALINDO').toString(),
        foto: profile.foto,
      );
      _pjaSearchResults = [];
      _pjaSearchCtrl.clear();
    });
  }

  Future<void> _loadAreaPjas(String area) async {
    final cleanArea = area.trim();
    if (cleanArea.isEmpty) {
      if (mounted) setState(() => _areaAssignedPjas = []);
      return;
    }
    if (mounted) setState(() => _isLoadingAreaPjas = true);
    try {
      final res = await _api.searchPja('', area: cleanArea, lintasPerusahaan: true);
      res.fold(
        (_) {
          if (mounted) setState(() => _isLoadingAreaPjas = false);
        },
        (data) {
          if (mounted) {
            final list = data.map((e) {
              final nik = e['nik']?.toString().trim() ?? '';
              final nama = e['nama']?.toString().trim() ?? '';
              final foto = (e['foto'] ?? e['pathFoto'] ?? e['path_foto'])?.toString().trim();
              return _PjaCandidate(
                id: (e['id'] as num?)?.toInt() ?? 0,
                nik: nik,
                nama: nama,
                jabatan: (e['jabatan'] ?? e['posisi'])?.toString().trim() ?? '',
                departemen: (e['departemen'] ?? e['depart'])?.toString().trim() ?? '',
                perusahaan: e['perusahaan']?.toString().trim() ?? 'Mitra Kerja',
                foto: (foto != null && foto.isNotEmpty) ? foto : null,
              );
            }).toList();
            setState(() {
              _isLoadingAreaPjas = false;
              _areaAssignedPjas = list;
            });
          }
        },
      );
    } catch (_) {
      if (mounted) setState(() => _isLoadingAreaPjas = false);
    }
  }

  Future<void> _searchPja(String query) async {
    final cleanQ = query.trim();
    if (cleanQ.isEmpty) {
      if (mounted) {
        setState(() {
          _pjaSearchResults = _areaAssignedPjas;
          _isSearchingPja = false;
        });
      }
      return;
    }

    setState(() => _isSearchingPja = true);

    try {
      final db = await _db.database;
      final safeQ = cleanQ.replaceAll("'", "''");
      final List<_PjaCandidate> results = [];
      final Set<String> seenNiks = {};

      // 1. Current user profile match / shortcut
      final profile = _profile;
      if (profile != null) {
        final myNik = (profile.noNik ?? '').trim();
        final myNama = (profile.namaLengkap ?? '').trim();
        final myDept = (profile.depart ?? 'GENERAL').trim();
        final myJab = (profile.posisi ?? profile.jabatan ?? 'Pengawas').trim();
        final myComp = (profile.company ?? 'PT INDEXIM COALINDO').trim();

        final qLower = cleanQ.toLowerCase();
        // Check exact match, partial match, and fuzzy extra-zero typo (e.g. 240519400986 vs 24051940986)
        final strippedZeroQ = cleanQ.replaceAll('00', '0');
        final digitsOnly = cleanQ.replaceAll(RegExp(r'\D'), '');
        final myNikDigits = myNik.replaceAll(RegExp(r'\D'), '');

        final matchMyProfile = myNik.toLowerCase().contains(qLower) ||
            myNama.toLowerCase().contains(qLower) ||
            myDept.toLowerCase().contains(qLower) ||
            (strippedZeroQ.isNotEmpty && myNik.toLowerCase().contains(strippedZeroQ.toLowerCase())) ||
            (digitsOnly.isNotEmpty && myNikDigits.isNotEmpty && (digitsOnly.contains(myNikDigits) || myNikDigits.contains(digitsOnly)));

        if (matchMyProfile && myNik.isNotEmpty && seenNiks.add(myNik.toLowerCase())) {
          results.add(_PjaCandidate(
            id: profile.id ?? 0,
            nik: myNik,
            nama: myNama,
            jabatan: myJab,
            departemen: myDept,
            perusahaan: myComp,
            foto: profile.foto,
          ));
        }
      }

      // 2. Query local SQLite table 'employees'
      // Support stripped double zero for typo tolerance (e.g. 240519400986 vs 24051940986)
      final strippedQ = safeQ.replaceAll('00', '0');
      final String sql = '''
        SELECT id, 
               COALESCE(no_nik, nik, '') as emp_nik, 
               COALESCE(nama_lengkap, nama, '') as emp_nama, 
               COALESCE(departemen, depart, 'GENERAL') as emp_dept, 
               COALESCE(jabatan, posisi, 'Karyawan') as emp_jab, 
               COALESCE(perusahaan, 'PT INDEXIM COALINDO') as emp_perush,
               COALESCE(foto, '') as emp_foto
        FROM employees 
        WHERE (
          no_nik LIKE '%$safeQ%' 
          OR no_nik LIKE '%$strippedQ%'
          OR nama_lengkap LIKE '%$safeQ%' 
          OR depart LIKE '%$safeQ%' 
          OR departemen LIKE '%$safeQ%' 
          OR jabatan LIKE '%$safeQ%' 
          OR posisi LIKE '%$safeQ%'
        )
        ORDER BY nama_lengkap ASC 
        LIMIT 50
      ''';

      try {
        final rows = await db.rawQuery(sql);
        for (var r in rows) {
          final nik = (r['emp_nik'] ?? r['no_nik'] ?? r['nik'] ?? '').toString().trim();
          final nama = (r['emp_nama'] ?? r['nama_lengkap'] ?? r['nama'] ?? '').toString().trim();
          final foto = (r['emp_foto'] ?? r['foto'])?.toString().trim();
          if (nik.isNotEmpty && nama.isNotEmpty && seenNiks.add(nik.toLowerCase())) {
            results.add(_PjaCandidate(
              id: (r['id'] as num?)?.toInt() ?? 0,
              nik: nik,
              nama: nama,
              jabatan: (r['emp_jab'] ?? r['jabatan'] ?? r['posisi'])?.toString().trim() ?? 'Karyawan',
              departemen: (r['emp_dept'] ?? r['departemen'] ?? r['depart'])?.toString().trim() ?? 'GENERAL',
              perusahaan: (r['emp_perush'] ?? r['perusahaan'])?.toString().trim() ?? 'PT INDEXIM COALINDO',
              foto: (foto != null && foto.isNotEmpty) ? foto : null,
            ));
          }
        }
      } catch (e) {
        debugPrint('[InspeksiForm] SQLite employee query error: $e');
      }

      // 3. Fallback: Search from past inspections and hazards in SQLite
      if (results.length < 5) {
        try {
          final pastInsp = await db.rawQuery(
            "SELECT DISTINCT nik_pja, pja, departemen_pja FROM inspection_trans WHERE nik_pja IS NOT NULL AND nik_pja != '' LIMIT 30"
          );
          for (var r in pastInsp) {
            final nik = (r['nik_pja'] ?? '').toString().trim();
            final nama = (r['pja'] ?? '').toString().trim();
            if (nik.isNotEmpty && nama.isNotEmpty) {
              final strippedZeroQ = cleanQ.replaceAll('00', '0');
              final match = nik.toLowerCase().contains(cleanQ.toLowerCase()) ||
                  nama.toLowerCase().contains(cleanQ.toLowerCase()) ||
                  (strippedZeroQ.isNotEmpty && nik.toLowerCase().contains(strippedZeroQ.toLowerCase()));
              if (match && seenNiks.add(nik.toLowerCase())) {
                results.add(_PjaCandidate(
                  id: 0,
                  nik: nik,
                  nama: nama,
                  jabatan: 'Pengawas Lapangan',
                  departemen: (r['departemen_pja'] ?? 'OPERASIONAL').toString(),
                  perusahaan: 'PT INDEXIM COALINDO',
                ));
              }
            }
          }
        } catch (_) {}
      }

      // 4. Online API search fallback (if online)
      if (results.length < 5 && cleanQ.isNotEmpty) {
        try {
          final res = await _api.searchPja(cleanQ, area: _area, lintasPerusahaan: true);
          res.fold((_) {}, (serverData) {
            for (final item in serverData) {
              final nik = item['nik']?.toString().trim() ?? '';
              final nama = item['nama']?.toString().trim() ?? '';
              final foto = (item['foto'] ?? item['pathFoto'] ?? item['path_foto'])?.toString().trim();
              if (nik.isNotEmpty && nama.isNotEmpty && seenNiks.add(nik.toLowerCase())) {
                results.add(_PjaCandidate(
                  id: (item['id'] as num?)?.toInt() ?? 0,
                  nik: nik,
                  nama: nama,
                  jabatan: (item['jabatan'] ?? item['posisi'])?.toString().trim() ?? '',
                  departemen: (item['departemen'] ?? item['depart'])?.toString().trim() ?? '',
                  perusahaan: item['perusahaan']?.toString().trim() ?? 'Mitra Kerja',
                  foto: (foto != null && foto.isNotEmpty) ? foto : null,
                ));
              }
            }
          });
        } catch (_) {}
      }

      if (mounted) setState(() => _pjaSearchResults = results);
    } catch (_) {
      if (mounted) setState(() => _pjaSearchResults = []);
    } finally {
      if (mounted) setState(() => _isSearchingPja = false);
    }
  }

  Future<void> _pickImageForCheckpoint(_CheckpointItem item) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 14),
              const Text('Unggah Foto Bukti Temuan',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A))),
              const SizedBox(height: 4),
              const Text(
                  'Wajib menyertakan foto kondisi tidak sesuai untuk temuan K3',
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
              const SizedBox(height: 16),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(10)),
                  child: const Icon(Icons.camera_alt_rounded,
                      color: Color(0xFF2563EB)),
                ),
                title: const Text('Kamera Lapangan',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                subtitle: const Text('Ambil foto langsung di lokasi temuan',
                    style: TextStyle(fontSize: 11)),
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
              const Divider(height: 1),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(10)),
                  child: const Icon(Icons.photo_library_rounded,
                      color: Color(0xFF16A34A)),
                ),
                title: const Text('Galeri Gambar',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                subtitle: const Text('Pilih dari media penyimpanan perangkat',
                    style: TextStyle(fontSize: 11)),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );

    if (source != null) {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: source, imageQuality: 70);
      if (picked != null) {
        setState(() => item.photo = File(picked.path));
      }
    }
  }

  Future<void> _pickImageForCustomQuestion(_CustomQuestion cq) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 14),
              const Text('Unggah Foto Bukti Pertanyaan',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A))),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(Icons.camera_alt_rounded,
                    color: Color(0xFF2563EB)),
                title: const Text('Kamera Lapangan',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_rounded,
                    color: Color(0xFF16A34A)),
                title: const Text('Galeri Gambar',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );

    if (source != null) {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: source, imageQuality: 70);
      if (picked != null) {
        setState(() => cq.photo = File(picked.path));
      }
    }
  }

  void _showAreaPickerModal() {
    if (_masterAreas.isEmpty) {
      _loadAreasFromMaster();
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        String filter = '';
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            _onAreasLoadedModal = () {
              if (modalCtx.mounted) setModalState(() {});
            };
            final filtered = _masterAreas
                .where((a) => a.toLowerCase().contains(filter.toLowerCase()))
                .toList();

            return Container(
              height: MediaQuery.of(context).size.height * 0.85,
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                children: [
                  const SizedBox(height: 12),
                  Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                          color: const Color(0xFFCBD5E1),
                          borderRadius: BorderRadius.circular(2))),
                  const SizedBox(height: 14),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Pilih Area Utama',
                              style: TextStyle(
                                  color: Color(0xFF0F172A),
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold),
                            ),
                            SizedBox(height: 2),
                            Text('Pilih area standar yang terdaftar di sistem',
                                style: TextStyle(
                                    color: Color(0xFF64748B), fontSize: 12)),
                          ],
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(modalCtx),
                          icon: const Icon(Icons.close_rounded,
                              color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: TextField(
                        onChanged: (val) => setModalState(() => filter = val),
                        decoration: const InputDecoration(
                          hintText: 'Cari atau ketik nama area...',
                          hintStyle:
                              TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
                          prefixIcon: Icon(Icons.search_rounded,
                              color: Color(0xFF64748B), size: 20),
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                        ),
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: _isLoadingAreas
                        ? const Center(
                            child: Padding(
                              padding: EdgeInsets.all(24),
                              child: CircularProgressIndicator(color: primaryGreen),
                            ),
                          )
                        : filtered.isEmpty
                            ? const Center(
                                child: Text('Area standar tidak ditemukan',
                                    style: TextStyle(color: Color(0xFF94A3B8))))
                            : ListView.separated(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 8),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) =>
                          const Divider(color: Color(0xFFF1F5F9), height: 1),
                      itemBuilder: (ctx, idx) {
                        final a = filtered[idx];
                        final isSel = a == _area;
                        return ListTile(
                          onTap: () {
                            setState(() {
                              _area = a;
                              _selectedBenchmark = null;
                            });
                            _loadBenchmarksForArea(a);
                            _loadAreaPjas(a);
                            Navigator.pop(modalCtx);
                          },
                          leading: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: isSel
                                  ? primaryGreen
                                  : const Color(0xFFF1F5F9),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(Icons.layers_rounded,
                                size: 18,
                                color: isSel
                                    ? Colors.white
                                    : const Color(0xFF64748B)),
                          ),
                          title: Text(a,
                              style: TextStyle(
                                  fontWeight:
                                      isSel ? FontWeight.bold : FontWeight.w600,
                                  fontSize: 13,
                                  color: isSel
                                      ? primaryGreen
                                      : const Color(0xFF0F172A))),
                          trailing: isSel
                              ? const Icon(Icons.check_rounded,
                                  color: primaryGreen, size: 20)
                              : null,
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    ).then((_) => _onAreasLoadedModal = null);
  }

  void _showBenchmarkPickerModal() {
    if (_benchmarksList.isEmpty && _area.isNotEmpty) {
      _loadBenchmarksForArea(_area);
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        String filter = '';
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            _onBenchmarksLoadedModal = () {
              if (modalCtx.mounted) setModalState(() {});
            };
            final filtered = _benchmarksList
                .where((b) => b.toLowerCase().contains(filter.toLowerCase()))
                .toList();
            final hasExactMatch = _benchmarksList
                .any((b) => b.toLowerCase() == filter.trim().toLowerCase());
            final canAddCustom = filter.trim().isNotEmpty && !hasExactMatch;

            return Container(
              height: MediaQuery.of(context).size.height * 0.85,
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                children: [
                  const SizedBox(height: 12),
                  Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                          color: const Color(0xFFCBD5E1),
                          borderRadius: BorderRadius.circular(2))),
                  const SizedBox(height: 14),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Detail Lokasi / Benchmark',
                                  style: TextStyle(
                                      color: Color(0xFF0F172A),
                                      fontSize: 17,
                                      fontWeight: FontWeight.bold)),
                              const SizedBox(height: 2),
                              Text('Area: $_area',
                                  style: const TextStyle(
                                      color: primaryGreen,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(modalCtx),
                          icon: const Icon(Icons.close_rounded,
                              color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: TextField(
                        onChanged: (val) => setModalState(() => filter = val),
                        decoration: const InputDecoration(
                          hintText: 'Cari atau ketik benchmark baru...',
                          hintStyle:
                              TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
                          prefixIcon: Icon(Icons.search_rounded,
                              color: Color(0xFF64748B), size: 20),
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                        ),
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (canAddCustom)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                      child: InkWell(
                        onTap: () async {
                          await _saveNewCustomBenchmark(filter);
                          if (modalCtx.mounted) Navigator.pop(modalCtx);
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFECFDF5),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFA7F3D0)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.add_location_alt_rounded,
                                  color: primaryGreen, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                    'Simpan Titik Benchmark Baru: "$filter"',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                        color: primaryGreen)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  Expanded(
                    child: _isLoadingBenchmarks
                        ? const Center(
                            child: Padding(
                              padding: EdgeInsets.all(24),
                              child: CircularProgressIndicator(color: primaryGreen),
                            ),
                          )
                        : _benchmarksList.isEmpty
                            ? const Center(
                                child: Padding(
                                  padding: EdgeInsets.all(20),
                                  child: Text(
                                    'Belum ada data benchmark di area ini.\nKetik nama titik di atas untuk menambahkan.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        fontSize: 12, color: Color(0xFF94A3B8)),
                                  ),
                                ),
                              )
                            : ListView.separated(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 8),
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const Divider(
                                color: Color(0xFFF1F5F9), height: 1),
                            itemBuilder: (ctx, idx) {
                              final b = filtered[idx];
                              final isSel = b == _selectedBenchmark;
                              return ListTile(
                                onTap: () {
                                  setState(() {
                                    _selectedBenchmark = b;
                                    _detilLokasiCtrl.text = b;
                                  });
                                  Navigator.pop(modalCtx);
                                },
                                leading: Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: isSel
                                        ? primaryGreen
                                        : const Color(0xFFF1F5F9),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(Icons.place_rounded,
                                      size: 18,
                                      color: isSel
                                          ? Colors.white
                                          : const Color(0xFF64748B)),
                                ),
                                title: Text(b,
                                    style: TextStyle(
                                        fontWeight: isSel
                                            ? FontWeight.bold
                                            : FontWeight.w600,
                                        fontSize: 13,
                                        color: isSel
                                            ? primaryGreen
                                            : const Color(0xFF0F172A))),
                                trailing: isSel
                                    ? const Icon(Icons.check_rounded,
                                        color: primaryGreen, size: 20)
                                    : null,
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    ).then((_) => _onBenchmarksLoadedModal = null);
  }

  Future<void> _showAddCustomQuestionDialog() async {
    final qCtrl = TextEditingController();
    int optionType = 3;

    final res = await showDialog<({String question, int optionType})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.add_task_rounded, color: primaryGreen),
              SizedBox(width: 10),
              Expanded(
                child: Text('Tambah Pertanyaan Kustom',
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Pertanyaan / Checkpoint Baru',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF334155))),
              const SizedBox(height: 6),
              TextField(
                controller: qCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  hintText: 'Misal: Apakah APD khusus ketinggian tersedia?',
                  hintStyle:
                      const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  contentPadding: const EdgeInsets.all(12),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                ),
                style: const TextStyle(fontSize: 13),
                autofocus: true,
              ),
              const SizedBox(height: 14),
              const Text('Tipe Pilihan Jawaban',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF334155))),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => setDialogState(() => optionType = 3),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: optionType == 3
                              ? primaryGreen
                              : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                              color: optionType == 3
                                  ? primaryGreen
                                  : const Color(0xFFCBD5E1)),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '3 Pilihan\n(YA, N/A, TIDAK)',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: optionType == 3
                                ? Colors.white
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: InkWell(
                      onTap: () => setDialogState(() => optionType = 2),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: optionType == 2
                              ? primaryGreen
                              : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                              color: optionType == 2
                                  ? primaryGreen
                                  : const Color(0xFFCBD5E1)),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '2 Pilihan\n(YA, TIDAK)',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: optionType == 2
                                ? Colors.white
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: const Text('Batal',
                  style: TextStyle(color: Color(0xFF64748B))),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryGreen,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () {
                if (qCtrl.text.trim().isEmpty) return;
                Navigator.pop(dialogCtx,
                    (question: qCtrl.text.trim(), optionType: optionType));
              },
              child: const Text('Tambahkan',
                  style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );

    if (res != null) {
      final cqId = 'custom_${DateTime.now().millisecondsSinceEpoch}';
      setState(() {
        _customQuestions.add(
          _CustomQuestion(
            id: cqId,
            question: res.question,
            optionType: res.optionType,
            score: 2,
          ),
        );
      });

      InspectionQuestionService.instance.createQuestion(
        question: res.question,
        moduleTitle: 'Pertanyaan Kustom Lapangan',
        isCustom: true,
      );
    }
  }

  Future<void> _submitInspection() async {
    // 1. Validasi Area
    if (_area.trim().isEmpty) {
      SnackBarMsg.danger(context, 'Harap pilih Area Utama terlebih dahulu.');
      return;
    }

    // 2. Validasi PJA
    if (_selectedPja == null || _selectedPja!.nik.trim().isEmpty || _selectedPja!.nik == '-' || _selectedPja!.nik == 'MANUAL') {
      SnackBarMsg.danger(
          context, 'Penanggung Jawab Area (PJA) wajib dipilih dari karyawan yang terdaftar di sistem.');
      return;
    }

    // 3. Validasi foto jika ada temuan (skor 0 / TIDAK)
    for (var cp in _checkpoints) {
      if (cp.score == 0 && cp.photo == null) {
        SnackBarMsg.danger(context,
            'Temuan pada "${cp.question}" wajib melampirkan foto bukti kondisi.');
        return;
      }
    }

    for (var cq in _customQuestions) {
      if (cq.score == 0 && cq.photo == null) {
        SnackBarMsg.danger(context,
            'Temuan pada pertanyaan kustom wajib melampirkan foto bukti kondisi.');
        return;
      }
    }

    setState(() => _isSaving = true);

    try {
      final db = await _db.database;
      final profileId = _profile?.id ?? 0;
      final nowStr = DateTime.now().toIso8601String();

      final pjaName = _selectedPja!.nama;
      final pjaNik = _selectedPja!.nik;
      final pjaDept = _selectedPja!.departemen;
      final pjaId = _selectedPja!.id;

      // Kumpulkan skor checkpoint
      final Map<String, dynamic> payload = {
        'jenis_inspeksi': _jenisInspeksi,
        'area': _area,
        'lokasi': _selectedBenchmark ?? _detilLokasiCtrl.text.trim(),
        'lokasi_spesifik': _lokasiSpesifikCtrl.text.trim(),
        'catatan': _catatanCtrl.text.trim(),
        'pja': pjaName,
        'nik_pja': pjaNik,
        'departemen_pja': pjaDept,
        'custom_questions': _customQuestions.map((q) => q.toJson()).toList(),
      };

      // Pastikan semua kolom inspection_trans ada di SQLite lokal sebelum insert
      final requiredColumns = [
        'tanggal',
        'waktu',
        'detil_lokasi',
        'catatan',
        'jenis_inspeksi',
        'area',
        'lokasi',
        'pja',
        'nik_pja',
        'departemen_pja',
        'pja_id',
        'payload_json',
        'image',
        'date',
        'time',
        'location_detail',
        'remark',
        'title',
        'q1_1', 'q1_2', 'q1_3',
        'q2_1', 'q2_2', 'q2_3',
        'q3_1', 'q3_2', 'q3_3',
        'q4_1', 'q4_2', 'q4_3',
        'q5_1', 'q5_2', 'q5_3',
      ];
      await _db.ensureColumnsExist('inspection_trans', requiredColumns);

      final tanggalFormatted = DateFormat('yyyy-MM-dd').format(_tanggal);
      final waktuFormatted =
          '${_waktu.hour.toString().padLeft(2, '0')}:${_waktu.minute.toString().padLeft(2, '0')}';
      final lokasiFormatted = _selectedBenchmark ?? _detilLokasiCtrl.text.trim();
      final detilLokasiFormatted = _lokasiSpesifikCtrl.text.trim();
      final catatanFormatted = _catatanCtrl.text.trim();

      final Map<String, dynamic> insertValues = {
        'employee_id': profileId,
        'tanggal': tanggalFormatted,
        'date': tanggalFormatted,
        'waktu': waktuFormatted,
        'time': waktuFormatted,
        'jenis_inspeksi': _jenisInspeksi,
        'title': '$_jenisInspeksi: $_area',
        'area': _area,
        'lokasi': lokasiFormatted,
        'detil_lokasi': detilLokasiFormatted,
        'location_detail': detilLokasiFormatted,
        'pja': pjaName,
        'nik_pja': pjaNik,
        'departemen_pja': pjaDept,
        'pja_id': pjaId,
        'catatan': catatanFormatted,
        'remark': catatanFormatted,
        'payload_json': jsonEncode(payload),
        'created_at': nowStr,
        'sync_id': null, // Mode Offline
        'status': 0, // In Progress
      };

      // Tambahkan nilai q1_1 ... q5_3
      for (var cp in _checkpoints) {
        insertValues['q${cp.key}'] = cp.score.toString();
      }

      // Ambil foto temuan pertama jika ada untuk disimpan sebagai cover foto
      File? primaryPhoto;
      for (var cp in _checkpoints) {
        if (cp.photo != null) {
          primaryPhoto = cp.photo;
          break;
        }
      }
      if (primaryPhoto == null) {
        for (var cq in _customQuestions) {
          if (cq.photo != null) {
            primaryPhoto = cq.photo;
            break;
          }
        }
      }
      if (primaryPhoto != null) {
        insertValues['image'] = primaryPhoto.path;
      }

      if (widget.editItem != null) {
        final edit = widget.editItem!;
        if (edit.isOfflinePending) {
          await _db.update('inspection_trans', insertValues, edit.id);
          if (!mounted) return;
          setState(() => _isSaving = false);
          SnackBarMsg.success(context, 'Draft inspeksi berhasil diperbarui.');
          Navigator.pop(context, true);
          return;
        } else {
          final updateBody = <String, dynamic>{
            'tanggal': tanggalFormatted,
            'waktu': waktuFormatted,
            'area': _area,
            'lokasi': lokasiFormatted,
            'detil_lokasi': detilLokasiFormatted,
            'jenis_inspeksi': _jenisInspeksi,
            'pja': pjaName,
            'nik_pja': pjaNik,
            'departemen_pja': pjaDept,
            'catatan': catatanFormatted,
          };
          for (var cp in _checkpoints) {
            updateBody['q${cp.key}'] = cp.score;
          }
          await _api.dio.put('/tran/inspection/${edit.id}', data: updateBody);
          final localUpdate = Map<String, dynamic>.from(insertValues)
            ..['id'] = edit.id
            ..['sync_id'] = edit.id;
          final db = await _db.database;
          await db.update(
            'inspection_trans',
            localUpdate,
            where: 'id = ? OR sync_id = ?',
            whereArgs: [edit.id, edit.id],
          );
          if (!mounted) return;
          setState(() => _isSaving = false);
          SnackBarMsg.success(context, 'Laporan inspeksi berhasil diperbarui.');
          Navigator.pop(context, true);
          return;
        }
      }

      final insertedId = await _db.insert('inspection_trans', insertValues);
      if (insertedId <= 0) {
        throw Exception('Gagal menyimpan data ke database lokal SQLite.');
      }

      if (!mounted) return;
      setState(() => _isSaving = false);

      // Trigger sync jika online
      OfflineSyncService.instance.syncNow();

      _showSuccessDialog(insertedId);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      SnackBarMsg.danger(context, 'Gagal menyimpan laporan inspeksi: $e');
    }
  }

  void _showSuccessDialog(int localId) async {
    final profile = PreferenceService.getProfile();
    await showProfessionalSuccessSheet(
      context: context,
      title: 'Laporan Inspeksi Berhasil Disimpan!',
      subtitle:
          'Hasil checklist inspeksi tersimpan di perangkat dan siap dikirim saat terhubung ke internet.',
      referenceNumber: 'INSP-${localId.toString().padLeft(5, '0')}',
      accentColor: primaryGreen,
      icon: Icons.fact_check_rounded,
      isOffline: true,
      statusBadgeText: 'TERSIMPAN DI PERANGKAT',
      receiptItems: [
        SuccessReceiptItem(
            label: 'Jenis Inspeksi',
            value: widget.module.name.toUpperCase(),
            isHighlight: true),
        SuccessReceiptItem(
            label: 'Area Inspeksi',
            value: _area.isNotEmpty ? _area : 'Area Tambang'),
        SuccessReceiptItem(
            label: 'Auditor / Pemeriksa',
            value:
                '${profile?.namaLengkap ?? "Auditor"} (${profile?.noNik ?? "-"})'),
        SuccessReceiptItem(
            label: 'Penanggung Jawab (PJA)',
            value: _selectedPja != null ? '${_selectedPja!.nama} (${_selectedPja!.nik})' : '-'),
        SuccessReceiptItem(
            label: 'Butir Checklist',
            value:
                '${_checkpoints.length + _customQuestions.length} Item Pemeriksaan'),
      ],
      primaryButtonText: 'Kembali ke Hub Inspeksi',
    );
    if (mounted) Navigator.pop(context, true);
  }

  // --- UI BUILDER METHODS SAMA PERSIS DENGAN HAZARD CREATE PAGE ---

  Widget _buildSectionCard({
    required String stepNumber,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    required List<Widget> children,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section Header
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                    border:
                        Border.all(color: accentColor.withValues(alpha: 0.3)),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    stepNumber,
                    style: TextStyle(
                      color: accentColor,
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(icon, size: 14, color: accentColor),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              title,
                              style: TextStyle(
                                color: accentColor,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: const TextStyle(
                            color: Color(0xFF64748B), fontSize: 10.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDatePicker(
      {required String label,
      required DateTime date,
      required VoidCallback onTap}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label,
                style: const TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 12,
                    fontWeight: FontWeight.w600)),
            const Text('Aktual',
                style: TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500)),
          ],
        ),
        const SizedBox(height: 6),
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                const Icon(Icons.calendar_month_rounded,
                    color: primaryGreen, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    DateFormat('dd/MM/yyyy').format(date),
                    style: const TextStyle(
                        color: Color(0xFF0F172A),
                        fontSize: 12,
                        fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTimePicker(
      {required String label,
      required TimeOfDay time,
      required VoidCallback onTap}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(
                color: Color(0xFF0F172A),
                fontSize: 12,
                fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                const Icon(Icons.schedule_rounded,
                    color: primaryGreen, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
                    style: const TextStyle(
                        color: Color(0xFF0F172A),
                        fontSize: 12,
                        fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFormProgressBanner() {
    int totalSteps = 4;
    int completed = 0;
    final List<String> missing = [];

    // 1. Lokasi & Area
    if (_area.isNotEmpty) {
      completed++;
    } else {
      missing.add('Area');
    }

    // 2. PJA
    if (_selectedPja != null && _selectedPja!.nik.trim().isNotEmpty && _selectedPja!.nik != '-' && _selectedPja!.nik != 'MANUAL') {
      completed++;
    } else {
      missing.add('PJA');
    }

    // 3. Evaluasi Checkpoints (apakah semua temuan tidak ada yang belum ada foto)
    bool photosComplete = true;
    for (var c in _checkpoints) {
      if (c.score == 0 && c.photo == null) {
        photosComplete = false;
        break;
      }
    }
    if (photosComplete) {
      completed++;
    } else {
      missing.add('Foto Bukti Temuan');
    }

    // 4. Checklist dijawab
    completed++; // default 15 pertanyaan sudah memiliki nilai default

    final double pct = completed / totalSteps;
    final Color barColor = pct >= 1.0
        ? primaryGreen
        : (pct >= 0.5 ? const Color(0xFF0284C7) : const Color(0xFFEA580C));

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(
                    pct >= 1.0
                        ? Icons.check_circle_rounded
                        : Icons.pending_actions_rounded,
                    color: barColor,
                    size: 16,
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    'Kelengkapan Formulir Inspeksi',
                    style: TextStyle(
                      color: Color(0xFF0F172A),
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: barColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${(pct * 100).toInt()}%',
                  style: TextStyle(
                    color: barColor,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: pct,
              minHeight: 5,
              backgroundColor: const Color(0xFFE2E8F0),
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
          if (missing.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Belum lengkap: ${missing.join(', ')}',
              style: const TextStyle(
                  color: Color(0xFFDC2626),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(
        inputDecorationTheme: const InputDecorationTheme(
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          filled: false,
          fillColor: Colors.transparent,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: const TopBar(title: 'Safety Inspeksi'),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header Card Identik dengan Hazard Create Page
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF64748B).withValues(alpha: 0.04),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: lightGreen,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: borderGreen),
                      ),
                      child: const Icon(Icons.assignment_turned_in_rounded,
                          color: primaryGreen, size: 24),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Formulir Pemeriksaan Inspeksi',
                            style: TextStyle(
                                color: Color(0xFF0F172A),
                                fontSize: 14,
                                fontWeight: FontWeight.bold),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Evaluasi kepatuhan operasional K3 dan pantau temuan di lapangan.',
                            style: TextStyle(
                                color: Color(0xFF64748B), fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // Form Progress Indicator
              _buildFormProgressBanner(),

              // SECTION 1: Waktu & Lokasi Pemeriksaan
              _buildSectionCard(
                stepNumber: '1',
                title: 'WAKTU & LOKASI PEMERIKSAAN',
                subtitle: 'Titik koordinat satelit dan area kerja inspeksi',
                icon: Icons.location_on_rounded,
                accentColor: const Color(0xFF0284C7),
                children: [
                  // Tanggal & Waktu
                  Row(
                    children: [
                      Expanded(
                        child: _buildDatePicker(
                          label: 'Tanggal Inspeksi',
                          date: _tanggal,
                          onTap: () async {
                            final picked = await AppDateTimePicker.showDatePickerDialog(
                              context: context,
                              initialDate: _tanggal,
                              restrict3DaysBack: true,
                            );
                            if (picked != null) {
                              setState(() => _tanggal = picked);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildTimePicker(
                          label: 'Waktu Inspeksi',
                          time: _waktu,
                          onTap: () async {
                            final picked = await AppDateTimePicker.showTimePickerDialog(
                              context: context,
                              initialTime: _waktu,
                            );
                            if (picked != null) setState(() => _waktu = picked);
                          },
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 14),

                  // Jenis Inspeksi Segmented Pills
                  const Text('JENIS INSPEKSI *',
                      style: TextStyle(
                          color: Color(0xFF0F172A),
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      'INSPEKSI TERENCANA (PLANNED)',
                      'INSPEKSI MINGGUAN (WEEKLY)',
                      'INSPEKSI TIDAK TERENCANA',
                      'PEMERIKSAAN ALAT KERJA',
                      'INSPEKSI K3 LAPANGAN',
                    ].map((j) {
                      final isSel = _jenisInspeksi == j;
                      return InkWell(
                        onTap: () => setState(() => _jenisInspeksi = j),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color:
                                isSel ? primaryGreen : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: isSel
                                    ? primaryGreen
                                    : const Color(0xFFE2E8F0)),
                          ),
                          child: Text(
                            j,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight:
                                  isSel ? FontWeight.bold : FontWeight.w500,
                              color: isSel
                                  ? Colors.white
                                  : const Color(0xFF475569),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),

                  const SizedBox(height: 14),

                  // Area Utama Picker Modal
                  const Text('AREA UTAMA *',
                      style: TextStyle(
                          color: Color(0xFF0F172A),
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5)),
                  const SizedBox(height: 6),
                  InkWell(
                    onTap: _showAreaPickerModal,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: _area.isNotEmpty
                                ? const Color(0xFFBAE6FD)
                                : const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.layers_rounded,
                              color: Color(0xFF0284C7), size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _area.isNotEmpty ? _area : 'Pilih Area Utama...',
                              style: TextStyle(
                                color: _area.isNotEmpty
                                    ? const Color(0xFF0F172A)
                                    : const Color(0xFF94A3B8),
                                fontSize: 13,
                                fontWeight: _area.isNotEmpty
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                          const Icon(Icons.keyboard_arrow_down_rounded,
                              color: Color(0xFF64748B)),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 14),

                  // Detail Lokasi / Benchmark
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('DETAIL LOKASI / BENCHMARK *',
                          style: TextStyle(
                              color: Color(0xFF0F172A),
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.5)),
                      if (_area.isNotEmpty)
                        Text(
                          '${_benchmarksList.length} titik',
                          style: const TextStyle(
                              fontSize: 11, color: Color(0xFF64748B)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  InkWell(
                    onTap: _showBenchmarkPickerModal,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: _detilLokasiCtrl.text.isNotEmpty
                                ? const Color(0xFFBAE6FD)
                                : const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.place_rounded,
                              color: Color(0xFF0284C7), size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _detilLokasiCtrl.text.isNotEmpty
                                  ? _detilLokasiCtrl.text
                                  : 'Pilih atau buat titik benchmark...',
                              style: TextStyle(
                                color: _detilLokasiCtrl.text.isNotEmpty
                                    ? const Color(0xFF0F172A)
                                    : const Color(0xFF94A3B8),
                                fontSize: 13,
                                fontWeight: _detilLokasiCtrl.text.isNotEmpty
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                          const Icon(Icons.keyboard_arrow_down_rounded,
                              color: Color(0xFF64748B)),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 14),

                  // Koordinat Satelit GPS Aktual
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: const Color(0xFFE0F2FE),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.my_location_rounded,
                              color: Color(0xFF0284C7), size: 20),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Koordinat Satelit Perangkat',
                                  style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF0F172A))),
                              const SizedBox(height: 2),
                              Text(
                                _detilLokasiCtrl.text.startsWith('-') ||
                                        _detilLokasiCtrl.text.contains('.')
                                    ? _detilLokasiCtrl.text
                                    : 'GPS Aktual terdeteksi',
                                style: const TextStyle(
                                    fontSize: 10.5, color: Color(0xFF64748B)),
                              ),
                            ],
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => _fillGpsFromDevice(silent: false),
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('Update GPS',
                              style: TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.bold)),
                          style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFF0284C7)),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // Lokasi Spesifik
                  const Text('LOKASI SPESIFIK / DETAIL KERJA',
                      style: TextStyle(
                          color: Color(0xFF0F172A),
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5)),
                  const SizedBox(height: 6),
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: TextField(
                      controller: _lokasiSpesifikCtrl,
                      decoration: const InputDecoration(
                        hintText:
                            'Misal: Area Front Loading 02, Sisi Timur Pit',
                        hintStyle:
                            TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
                        border: InputBorder.none,
                      ),
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),

              // SECTION 2: Penanggung Jawab Area (PJA)
              _buildSectionCard(
                stepNumber: '2',
                title: 'PENANGGUNG JAWAB AREA (PJA)',
                subtitle:
                    'Delegasi pengawas yang bertanggung jawab di lokasi kerja',
                icon: Icons.person_pin_rounded,
                accentColor: primaryGreen,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.verified_user_rounded, size: 14, color: primaryGreen),
                            SizedBox(width: 6),
                            Text('Wajib Karyawan Terdaftar',
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF334155))),
                          ],
                        ),
                      ),
                      const Spacer(),
                      if (_selectedPja == null && _profile != null)
                        InkWell(
                          onTap: _selectSelfAsPja,
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: lightGreen,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: borderGreen),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.person_add_alt_1_rounded, size: 14, color: primaryGreen),
                                SizedBox(width: 5),
                                Text('Pilih Saya Sendiri',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: primaryGreen)),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (_selectedPja != null)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: lightGreen,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: borderGreen),
                      ),
                      child: Row(
                        children: [
                          SapEmployeeAvatar(
                            photo: _selectedPja!.foto,
                            name: _selectedPja!.nama,
                            nik: _selectedPja!.nik,
                            radius: 20,
                            fallbackBg: primaryGreen,
                            fallbackFg: Colors.white,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(_selectedPja!.nama,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                        color: Color(0xFF0F172A))),
                                const SizedBox(height: 2),
                                Text(
                                    '${_selectedPja!.nik} • ${_selectedPja!.departemen}',
                                    style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF64748B))),
                                Text(_selectedPja!.perusahaan,
                                    style: const TextStyle(
                                        fontSize: 10.5,
                                        color: primaryGreen,
                                        fontWeight: FontWeight.w600)),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded,
                                color: Color(0xFFDC2626), size: 20),
                            onPressed: () {
                              setState(() => _selectedPja = null);
                              _pjaSearchResults = [];
                              _pjaSearchCtrl.clear();
                            },
                          ),
                        ],
                      ),
                    )
                  else ...[
                    if (_isLoadingAreaPjas)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: primaryGreen,
                                ),
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Memuat PJA Area Utama...',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else if (_areaAssignedPjas.isNotEmpty) ...[
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFA7F3D0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.verified_user_rounded,
                                    size: 16, color: primaryGreen),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'PJA AREA UTAMA (${_area.toUpperCase()})',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF0F766E),
                                      letterSpacing: 0.3,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: primaryGreen,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '${_areaAssignedPjas.length} Terdaftar',
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: _areaAssignedPjas.map((p) {
                                return ActionChip(
                                  avatar: const CircleAvatar(
                                    backgroundColor: primaryGreen,
                                    child: Icon(Icons.person_rounded,
                                        size: 14, color: Colors.white),
                                  ),
                                  label: Text(
                                    '${p.nama} (${p.nik})',
                                    style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF0F172A)),
                                  ),
                                  backgroundColor: Colors.white,
                                  side: const BorderSide(
                                      color: Color(0xFF86EFAC)),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(20)),
                                  elevation: 1,
                                  shadowColor: Colors.black12,
                                  onPressed: () {
                                    setState(() {
                                      _selectedPja = p;
                                      _pjaSearchCtrl.clear();
                                      _pjaSearchResults.clear();
                                    });
                                  },
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              '💡 Klik nama di atas untuk memilih langsung, atau cari karyawan lain di bawah.',
                              style: TextStyle(
                                  fontSize: 10.5,
                                  color: Color(0xFF047857),
                                  fontStyle: FontStyle.italic),
                            ),
                          ],
                        ),
                      ),
                    ],
                    Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: TextField(
                        controller: _pjaSearchCtrl,
                        onChanged: _searchPja,
                        decoration: InputDecoration(
                          hintText: 'Cari nama atau NIK pengawas / PJA terdaftar...',
                          hintStyle: const TextStyle(
                              fontSize: 13, color: Color(0xFF94A3B8)),
                          icon: const Icon(Icons.search_rounded,
                              color: primaryGreen, size: 20),
                          border: InputBorder.none,
                          suffixIcon: _isSearchingPja
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: Padding(
                                      padding: EdgeInsets.all(12),
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2, color: primaryGreen)))
                              : (_pjaSearchCtrl.text.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.close_rounded, size: 18, color: Color(0xFF94A3B8)),
                                      onPressed: () {
                                        _pjaSearchCtrl.clear();
                                        _searchPja('');
                                      },
                                    )
                                  : null),
                        ),
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    if (_pjaSearchResults.isEmpty &&
                        _pjaSearchCtrl.text.trim().isNotEmpty &&
                        !_isSearchingPja) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFFECACA)),
                        ),
                        child: Column(
                          children: [
                            const Text(
                              'Karyawan / PJA tidak ditemukan. Wajib memilih karyawan yang terdaftar di sistem.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFFDC2626),
                                  fontWeight: FontWeight.w600),
                            ),
                            if (_profile != null) ...[
                              const SizedBox(height: 8),
                              OutlinedButton.icon(
                                onPressed: _selectSelfAsPja,
                                icon: const Icon(Icons.person_pin_rounded, size: 16, color: primaryGreen),
                                label: Text(
                                  'Gunakan Saya: ${_profile?.namaLengkap ?? ''} (${_profile?.noNik ?? ''})',
                                  style: const TextStyle(fontSize: 11, color: primaryGreen, fontWeight: FontWeight.bold),
                                ),
                                style: OutlinedButton.styleFrom(
                                  side: const BorderSide(color: primaryGreen),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    if (_pjaSearchResults.isNotEmpty &&
                        _pjaSearchCtrl.text.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        constraints: const BoxConstraints(maxHeight: 250),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.04),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: _pjaSearchResults.length,
                          separatorBuilder: (_, __) => const Divider(
                              height: 1, color: Color(0xFFF1F5F9)),
                          itemBuilder: (ctx, idx) {
                            final p = _pjaSearchResults[idx];
                            return ListTile(
                              dense: true,
                              leading: SapEmployeeAvatar(
                                photo: p.foto,
                                name: p.nama,
                                nik: p.nik,
                                radius: 18,
                                fallbackBg: const Color(0xFFDCFCE7),
                                fallbackFg: primaryGreen,
                              ),
                              title: Text(p.nama,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12.5)),
                              subtitle: Text('${p.nik} • ${p.departemen} • ${p.perusahaan}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 11, color: Color(0xFF64748B))),
                              onTap: () {
                                setState(() {
                                  _selectedPja = p;
                                  _pjaSearchResults = [];
                                  _pjaSearchCtrl.clear();
                                });
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                ],
              ),

              // SECTION 3: CHECKLIST EVALUASI K3 (15 POIN STANDAR)
              _buildSectionCard(
                stepNumber: '3',
                title: 'CHECKLIST EVALUASI K3 (15 POIN)',
                subtitle: 'Evaluasi 5 modul standar K3 operasional (Web MBS)',
                icon: Icons.checklist_rounded,
                accentColor: const Color(0xFFEA580C),
                children: [
                  const Text(
                    'Pilih YA jika sesuai, N/A jika tidak berlaku, atau TIDAK jika ditemukan penyimpangan (wajib sertakan foto).',
                    style: TextStyle(
                        fontSize: 11, color: Color(0xFF64748B), height: 1.4),
                  ),
                  const SizedBox(height: 14),

                  // Daftar 15 Checkpoint terkelompok per modul
                  ..._buildGroupedCheckpoints(),
                ],
              ),

              // SECTION 4: STANDARDISASI & PERTANYAAN KUSTOM
              _buildSectionCard(
                stepNumber: '4',
                title: 'STANDARDISASI FORM INSPEKSI',
                subtitle:
                    'Fitur dinamis tambah pertanyaan custom lapangan seperti di web',
                icon: Icons.tune_rounded,
                accentColor: const Color(0xFF7C3AED),
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F3FF),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFDDD6FE)),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.lightbulb_outline_rounded,
                            color: Color(0xFF7C3AED), size: 22),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Perlu item evaluasi khusus? Anda dapat membuat form pertanyaan tambahan yang langsung tersimpan di laporan.',
                            style: TextStyle(
                                fontSize: 11,
                                color: Color(0xFF5B21B6),
                                height: 1.3),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_customQuestions.isNotEmpty) ...[
                    ..._customQuestions
                        .map((cq) => _buildCustomQuestionItem(cq)),
                    const SizedBox(height: 8),
                  ],
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF7C3AED),
                      side: const BorderSide(color: Color(0xFF7C3AED)),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      minimumSize: const Size(double.infinity, 44),
                    ),
                    icon:
                        const Icon(Icons.add_circle_outline_rounded, size: 20),
                    label: const Text('Tambah Pertanyaan Kustom',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 13)),
                    onPressed: _showAddCustomQuestionDialog,
                  ),
                ],
              ),

              // SECTION 5: CATATAN AKHIR & PENGIRIMAN
              _buildSectionCard(
                stepNumber: '5',
                title: 'CATATAN AKHIR & PENGIRIMAN',
                subtitle:
                    'Catatan umum, rekomendasi perbaikan & simpan draf offline',
                icon: Icons.send_rounded,
                accentColor: const Color(0xFF10B981),
                children: [
                  const Text('CATATAN TEMUAN / REKOMENDASI',
                      style: TextStyle(
                          color: Color(0xFF0F172A),
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5)),
                  const SizedBox(height: 6),
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      controller: _catatanCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        hintText:
                            'Tuliskan catatan umum, temuan khusus, atau saran perbaikan tindak lanjut...',
                        hintStyle:
                            TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8)),
                        border: InputBorder.none,
                      ),
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  const SizedBox(height: 18),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryGreen,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(double.infinity, 50),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                      elevation: 3,
                    ),
                    onPressed: _isSaving ? null : _submitInspection,
                    child: _isSaving
                        ? const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white)),
                              SizedBox(width: 10),
                              Text('Menyimpan Laporan...'),
                            ],
                          )
                        : const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.check_circle_rounded, size: 20),
                              SizedBox(width: 8),
                              Text('KIRIM LAPORAN INSPEKSI',
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.5,
                                      letterSpacing: 0.5)),
                            ],
                          ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildGroupedCheckpoints() {
    final List<Widget> widgets = [];
    String? currentModule;

    for (int i = 0; i < _checkpoints.length; i++) {
      final cp = _checkpoints[i];
      if (currentModule != cp.moduleTitle) {
        currentModule = cp.moduleTitle;
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 8),
            child: Row(
              children: [
                Container(
                  width: 4,
                  height: 16,
                  decoration: BoxDecoration(
                      color: primaryGreen,
                      borderRadius: BorderRadius.circular(2)),
                ),
                const SizedBox(width: 8),
                Text(
                  currentModule,
                  style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: Color(0xFF0F172A)),
                ),
              ],
            ),
          ),
        );
      }

      widgets.add(_buildCheckpointCard(cp, i + 1));
      widgets.add(const SizedBox(height: 10));
    }

    return widgets;
  }

  Widget _buildCheckpointCard(_CheckpointItem cp, int number) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color:
              cp.score == 0 ? const Color(0xFFFECACA) : const Color(0xFFE2E8F0),
          width: cp.score == 0 ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: primaryGreen.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text('$number',
                    style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: primaryGreen)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  cp.question,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                      color: Color(0xFF0F172A),
                      height: 1.3),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Pilihan Jawaban 3 Pill Buttons
          Row(
            children: [
              Expanded(
                child: _buildAnswerPill(
                  label: 'YA',
                  score: 2,
                  currentScore: cp.score,
                  activeColor: primaryGreen,
                  onTap: () => setState(() => cp.score = 2),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildAnswerPill(
                  label: 'N/A',
                  score: 1,
                  currentScore: cp.score,
                  activeColor: const Color(0xFF64748B),
                  onTap: () => setState(() => cp.score = 1),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildAnswerPill(
                  label: 'TIDAK',
                  score: 0,
                  currentScore: cp.score,
                  activeColor: const Color(0xFFDC2626),
                  onTap: () => setState(() => cp.score = 0),
                ),
              ),
            ],
          ),

          // Jika TIDAK (Temuan K3): Tampilkan Box Upload Foto dan Catatan Perbaikan
          if (cp.score == 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFCA5A5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.warning_amber_rounded,
                          color: Color(0xFFDC2626), size: 16),
                      SizedBox(width: 6),
                      Text('Temuan K3 - Wajib Sertakan Bukti Foto',
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                              color: Color(0xFFB91C1C))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (cp.photo != null)
                    Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.file(cp.photo!,
                              height: 120,
                              width: double.infinity,
                              fit: BoxFit.cover),
                        ),
                        Positioned(
                          top: 4,
                          right: 4,
                          child: InkWell(
                            onTap: () => setState(() => cp.photo = null),
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: const BoxDecoration(
                                  color: Colors.black54,
                                  shape: BoxShape.circle),
                              child: const Icon(Icons.close_rounded,
                                  size: 16, color: Colors.white),
                            ),
                          ),
                        ),
                      ],
                    )
                  else
                    InkWell(
                      onTap: () => _pickImageForCheckpoint(cp),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: const Color(0xFFFCA5A5),
                              style: BorderStyle.solid),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.camera_alt_rounded,
                                color: Color(0xFFDC2626), size: 18),
                            SizedBox(width: 6),
                            Text('Ambil / Pilih Foto Bukti',
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 11.5,
                                    color: Color(0xFFDC2626))),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: TextField(
                      onChanged: (v) => cp.remark = v,
                      decoration: const InputDecoration(
                        hintText: 'Rencana tindakan perbaikan temuan ini...',
                        hintStyle:
                            TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                        border: InputBorder.none,
                      ),
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCustomQuestionItem(_CustomQuestion cq) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF5FF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE9D5FF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                    color: const Color(0xFF7C3AED),
                    borderRadius: BorderRadius.circular(6)),
                child: const Text('KUSTOM',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(cq.question,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                        color: Color(0xFF0F172A))),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded,
                    color: Color(0xFFDC2626), size: 18),
                onPressed: () => setState(() => _customQuestions.remove(cq)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _buildAnswerPill(
                  label: 'YA',
                  score: 2,
                  currentScore: cq.score,
                  activeColor: primaryGreen,
                  onTap: () => setState(() => cq.score = 2),
                ),
              ),
              if (cq.optionType == 3) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: _buildAnswerPill(
                    label: 'N/A',
                    score: 1,
                    currentScore: cq.score,
                    activeColor: const Color(0xFF64748B),
                    onTap: () => setState(() => cq.score = 1),
                  ),
                ),
              ],
              const SizedBox(width: 8),
              Expanded(
                child: _buildAnswerPill(
                  label: 'TIDAK',
                  score: 0,
                  currentScore: cq.score,
                  activeColor: const Color(0xFFDC2626),
                  onTap: () => setState(() => cq.score = 0),
                ),
              ),
            ],
          ),
          if (cq.score == 0) ...[
            const SizedBox(height: 8),
            if (cq.photo != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.file(cq.photo!,
                    height: 100, width: double.infinity, fit: BoxFit.cover),
              )
            else
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFDC2626),
                  side: const BorderSide(color: Color(0xFFFCA5A5)),
                  minimumSize: const Size(double.infinity, 36),
                ),
                icon: const Icon(Icons.camera_alt_rounded, size: 16),
                label: const Text('Foto Bukti Temuan Kustom',
                    style: TextStyle(fontSize: 11)),
                onPressed: () => _pickImageForCustomQuestion(cq),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildAnswerPill({
    required String label,
    required int score,
    required int currentScore,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    final isSel = currentScore == score;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: isSel ? activeColor : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSel ? activeColor : const Color(0xFFCBD5E1),
            width: isSel ? 1.5 : 1,
          ),
          boxShadow: isSel
              ? [
                  BoxShadow(
                    color: activeColor.withValues(alpha: 0.25),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: isSel ? Colors.white : const Color(0xFF64748B),
          ),
        ),
      ),
    );
  }
}
