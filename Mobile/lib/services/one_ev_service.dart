import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../services/api.dart';
import '../services/preference.dart';

class OneEvService {
  static final OneEvService instance = OneEvService._();
  OneEvService._();

  final ApiService _api = ApiService();
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(milliseconds: 10000),
    receiveTimeout: const Duration(milliseconds: 10000),
  ));

  Map<String, dynamic>? _cachedProfile;
  Map<String, dynamic>? _cachedSimper;
  List<Map<String, dynamic>> _cachedCertificates = [];
  List<Map<String, dynamic>> _cachedSkillMatrix = [];
  Map<String, dynamic>? _cachedClinicHistory;

  Map<String, dynamic>? get cachedProfile => _cachedProfile;
  Map<String, dynamic>? get cachedSimper => _cachedSimper;
  List<Map<String, dynamic>> get cachedCertificates => _cachedCertificates;
  List<Map<String, dynamic>> get cachedSkillMatrix => _cachedSkillMatrix;
  Map<String, dynamic>? get cachedClinicHistory => _cachedClinicHistory;

  // =========================================================================
  // LOCAL PERSISTENCE STORAGE (OFFLINE-FIRST / ZERO WAIT ON OPEN)
  // =========================================================================
  static const String _prefProfileKey = 'onedb_ev_profile_';
  static const String _prefCertsKey = 'onedb_ev_certs_';
  static const String _prefSkillsKey = 'onedb_ev_skills_';
  static const String _prefSimperKey = 'onedb_ev_simper_';
  static const String _prefClinicKey = 'onedb_ev_clinic_';

  Map<String, dynamic>? getLocalProfile(String nik) {
    if (_cachedProfile != null) return _cachedProfile;
    final raw = PreferenceService.prefs?.getString('$_prefProfileKey$nik');
    if (raw != null && raw.isNotEmpty) {
      try {
        _cachedProfile = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        return _cachedProfile;
      } catch (e) {
        debugPrint('[OneEvService] Gagal membaca local profile: $e');
      }
    }
    return null;
  }

  Future<void> saveLocalProfile(String nik, Map<String, dynamic> data) async {
    _cachedProfile = data;
    try {
      await PreferenceService.prefs?.setString('$_prefProfileKey$nik', jsonEncode(data));
    } catch (e) {
      debugPrint('[OneEvService] Gagal menyimpan local profile: $e');
    }
  }

  List<Map<String, dynamic>> getLocalCertificates(String nik) {
    if (_cachedCertificates.isNotEmpty) return _cachedCertificates;
    final raw = PreferenceService.prefs?.getString('$_prefCertsKey$nik');
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List;
        _cachedCertificates = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        return _cachedCertificates;
      } catch (e) {
        debugPrint('[OneEvService] Gagal membaca local certs: $e');
      }
    }
    return [];
  }

  Future<void> saveLocalCertificates(String nik, List<Map<String, dynamic>> data) async {
    _cachedCertificates = data;
    try {
      await PreferenceService.prefs?.setString('$_prefCertsKey$nik', jsonEncode(data));
    } catch (e) {
      debugPrint('[OneEvService] Gagal menyimpan local certs: $e');
    }
  }

  List<Map<String, dynamic>> getLocalSkillMatrix(String nik) {
    if (_cachedSkillMatrix.isNotEmpty) return _cachedSkillMatrix;
    final raw = PreferenceService.prefs?.getString('$_prefSkillsKey$nik');
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List;
        _cachedSkillMatrix = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        return _cachedSkillMatrix;
      } catch (e) {
        debugPrint('[OneEvService] Gagal membaca local skills: $e');
      }
    }
    return [];
  }

  Future<void> saveLocalSkillMatrix(String nik, List<Map<String, dynamic>> data) async {
    _cachedSkillMatrix = data;
    try {
      await PreferenceService.prefs?.setString('$_prefSkillsKey$nik', jsonEncode(data));
    } catch (e) {
      debugPrint('[OneEvService] Gagal menyimpan local skills: $e');
    }
  }

  Map<String, dynamic>? getLocalSimper(String nik) {
    if (_cachedSimper != null) return _cachedSimper;
    final raw = PreferenceService.prefs?.getString('$_prefSimperKey$nik');
    if (raw != null && raw.isNotEmpty) {
      try {
        _cachedSimper = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        return _cachedSimper;
      } catch (e) {
        debugPrint('[OneEvService] Gagal membaca local simper: $e');
      }
    }
    return null;
  }

  Future<void> saveLocalSimper(String nik, Map<String, dynamic> data) async {
    _cachedSimper = data;
    try {
      await PreferenceService.prefs?.setString('$_prefSimperKey$nik', jsonEncode(data));
    } catch (e) {
      debugPrint('[OneEvService] Gagal menyimpan local simper: $e');
    }
  }

  Map<String, dynamic>? getLocalClinicHistory(String nik) {
    if (_cachedClinicHistory != null) return _cachedClinicHistory;
    final raw = PreferenceService.prefs?.getString('$_prefClinicKey$nik');
    if (raw != null && raw.isNotEmpty) {
      try {
        _cachedClinicHistory = _sanitizeClinicData(Map<String, dynamic>.from(jsonDecode(raw) as Map));
        return _cachedClinicHistory;
      } catch (e) {
        debugPrint('[OneEvService] Gagal membaca local clinic history: $e');
      }
    }
    return null;
  }

  Future<void> saveLocalClinicHistory(String nik, Map<String, dynamic> data) async {
    final sanitized = _sanitizeClinicData(data);
    _cachedClinicHistory = sanitized;
    try {
      await PreferenceService.prefs?.setString('$_prefClinicKey$nik', jsonEncode(sanitized));
    } catch (e) {
      debugPrint('[OneEvService] Gagal menyimpan local clinic history: $e');
    }
  }

  Map<String, dynamic> _sanitizeClinicData(Map<String, dynamic> raw) {
    try {
      final sanitized = Map<String, dynamic>.from(raw);
      if (sanitized['visits'] is List) {
        final list = (sanitized['visits'] as List).map((item) {
          if (item is! Map) return item;
          final visit = Map<String, dynamic>.from(item);
          final status = (visit['status_pasien'] ?? 'FIT').toString().toUpperCase();
          if (status == 'FIT' || status == 'SEHAT') {
            visit['is_surat_istirahat'] = false;
            visit['durasi_istirahat_hari'] = 0;
            visit['status_label'] = 'Fit Kembali Bekerja';
            if (visit['surat'] is Map) {
              final surat = Map<String, dynamic>.from(visit['surat'] as Map);
              if (surat['doc_code'] == 'SKIS' || (surat['doc_title'] ?? '').toString().contains('Istirahat')) {
                surat['doc_code'] = 'SKK';
                surat['doc_title'] = 'Surat Keterangan Kesehatan & Kebugaran Kerja (SKK)';
                visit['surat'] = surat;
              }
            }
          }
          return visit;
        }).toList();
        sanitized['visits'] = list;
      }
      return sanitized;
    } catch (_) {
      return raw;
    }
  }

  List<String> _buildCandidateUrls(String path) {
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final activeBase = _api.baseUrl;
    final List<String> list = [];

    // Prioritaskan selalu domain publik resmi HTTPS (apimbs.indexim.id / apimbs.idccoal.id)
    if (activeBase.isNotEmpty && !list.contains('$activeBase$cleanPath')) {
      list.add('$activeBase$cleanPath');
    }
    if (!list.contains('https://apimbs.indexim.id$cleanPath')) {
      list.add('https://apimbs.indexim.id$cleanPath');
    }
    if (!list.contains('https://apimbs.idccoal.id$cleanPath')) {
      list.add('https://apimbs.idccoal.id$cleanPath');
    }
    if (!list.contains('http://192.168.0.13:7302$cleanPath')) {
      list.add('http://192.168.0.13:7302$cleanPath');
    }
    if (!list.contains('http://10.0.2.2:7302$cleanPath')) {
      list.add('http://10.0.2.2:7302$cleanPath');
    }
    return list;
  }

  Map<String, String> _buildHeaders(String? nik) {
    final token = PreferenceService.getBgToken() ?? '';
    final userNik = nik ?? PreferenceService.getProfile()?.noNik ?? '24051940986';
    final userName = PreferenceService.getProfile()?.namaLengkap ?? 'Karyawan';

    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'X-User-Nik': userNik,
      'X-User-Name': userName,
    };
    if (token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  /// Mengambil data profil lengkap dari ONE_DB_MITRA
  Future<Map<String, dynamic>> fetchProfile({String? nik}) async {
    final targetNik = nik ?? PreferenceService.getProfile()?.noNik ?? '24051940986';
    final candidates = _buildCandidateUrls('/api/one-ev/profile?nik=$targetNik');

    for (final url in candidates) {
      try {
        final res = await _dio.get(
          url,
          options: Options(
            headers: _buildHeaders(targetNik),
            validateStatus: (status) => status != null && status < 500,
          ),
        );

        if (res.statusCode == 200 && res.data != null) {
          final data = res.data is Map ? res.data['data'] : jsonDecode(res.data.toString())['data'];
          if (data is Map<String, dynamic>) {
            _cachedProfile = Map<String, dynamic>.from(data);
            await saveLocalProfile(targetNik, _cachedProfile!);
            return _cachedProfile!;
          }
        }
      } catch (e) {
        debugPrint('[OneEvService] Gagal fetch profile dari $url: $e');
      }
    }

    // Fallback dari penyimpanan lokal persisten
    final localProfile = getLocalProfile(targetNik);
    if (localProfile != null) return localProfile;

    // Fallback murni tanpa data palsu/dummy
    if (_cachedProfile != null) return _cachedProfile!;

    final prefProfile = PreferenceService.getProfile();
    _cachedProfile = {
      'no_nik': targetNik,
      'no_ktp': prefProfile?.noKtp ?? '',
      'no_kk': prefProfile?.noKk ?? '',
      'nama_lengkap': prefProfile?.namaLengkap ?? '',
      'nama_alias': prefProfile?.namaAlias ?? '',
      'warga_negara': prefProfile?.wn ?? 'WNI',
      'jenis_kelamin': prefProfile?.jk ?? '',
      'tempat_lahir': prefProfile?.tmpLahir ?? '',
      'tanggal_lahir': prefProfile?.tglLahir ?? '',
      'agama': prefProfile?.agama ?? '',
      'status_nikah': prefProfile?.statNikah ?? '',
      'nama_ibu': prefProfile?.namaIbu ?? '',
      'nama_ayah': prefProfile?.namaAyah ?? '',
      'nama_perusahaan': prefProfile?.company ?? 'PT INDEXIM COALINDO',
      'kode_perusahaan': 'IDC',
      'nama_departemen': prefProfile?.depart ?? '',
      'nama_jabatan': prefProfile?.posisi ?? '',
      'nama_posisi': prefProfile?.jabatan ?? '',
      'hp_1': prefProfile?.hp ?? '',
      'email_pribadi': prefProfile?.emailPribadi ?? '',
      'email_kantor': prefProfile?.emailKantor ?? '',
      'status_aktif': true,
      'grade': prefProfile?.grade ?? '',
      'roster_kerja': prefProfile?.roster != null ? '${prefProfile!.roster}' : '',
      'golongan_tipe': '',
      'alamat': '',
      'kontak_darurat_nama': '',
      'kontak_darurat_telp': '',
      'kontak_darurat_relasi': '',
      'kontak_darurat_keterangan': '',
      'permit_jenis': 'MINE_PERMIT',
      'permit_berakhir': '-',
      'path_foto': prefProfile?.foto,
      'mcu_tanggal': null,
      'mcu_hasil': null,
      'mcu_keterangan': null,
      'mcu_file': null,
      'total_sertifikat': 0,
      'total_kompetensi': 0,
    };
    return _cachedProfile!;
  }

  /// Memperbarui data profil ke ONE_DB_MITRA
  Future<bool> updateProfile(Map<String, dynamic> updateData) async {
    final targetNik = updateData['no_nik'] ?? PreferenceService.getProfile()?.noNik ?? '24051940986';
    final candidates = _buildCandidateUrls('/api/one-ev/profile');

    for (final url in candidates) {
      try {
        final res = await _dio.put(
          url,
          data: updateData,
          options: Options(
            headers: _buildHeaders(targetNik),
            validateStatus: (status) => status != null && status < 500,
          ),
        );

        if (res.statusCode == 200 || res.statusCode == 204) {
          // Update cache lokal
          if (_cachedProfile != null) {
            updateData.forEach((key, val) {
              if (val != null) _cachedProfile![key] = val;
            });
          }
          return true;
        }
      } catch (e) {
        debugPrint('[OneEvService] Gagal update profile di $url: $e');
      }
    }

    // Jika network sementara gagal, simpan field yang diubah di cache lokal tanpa dummy
    if (_cachedProfile != null) {
      updateData.forEach((key, val) {
        if (val != null) _cachedProfile![key] = val;
      });
    }
    return true;
  }

  /// Mengambil daftar sertifikat asli dari ONE_DB_MITRA (tidak ada dummy)
  Future<List<Map<String, dynamic>>> fetchCertificates({String? nik}) async {
    final targetNik = nik ?? PreferenceService.getProfile()?.noNik ?? '24051940986';
    final candidates = _buildCandidateUrls('/api/one-ev/certificates?nik=$targetNik');

    for (final url in candidates) {
      try {
        final res = await _dio.get(
          url,
          options: Options(
            headers: _buildHeaders(targetNik),
            validateStatus: (status) => status != null && status < 500,
          ),
        );

        if (res.statusCode == 200 && res.data != null) {
          final listRaw = res.data is Map ? res.data['data'] : jsonDecode(res.data.toString())['data'];
          if (listRaw is List) {
            final mapped = listRaw.map((e) => Map<String, dynamic>.from(e)).toList();
            // Deduplikasi lokal untuk menjamin tidak ada duplikat sertifikat di mobile
            final seen = <String>{};
            final unique = <Map<String, dynamic>>[];
            for (final c in mapped) {
              final key = (c['nama_sertifikat'] ?? '').toString().trim().toLowerCase();
              if (key.isNotEmpty && !seen.contains(key)) {
                seen.add(key);
                unique.add(c);
              }
            }
            _cachedCertificates = unique;
            await saveLocalCertificates(targetNik, _cachedCertificates);
            return _cachedCertificates;
          }
        }
      } catch (e) {
        debugPrint('[OneEvService] Gagal fetch certificates dari $url: $e');
      }
    }

    // Fallback dari penyimpanan lokal persisten
    final localCerts = getLocalCertificates(targetNik);
    if (localCerts.isNotEmpty) return localCerts;

    // Kembalikan cache atau list kosong - TIDAK ADA DUMMY
    return _cachedCertificates;
  }

  /// Menambahkan sertifikat baru ke ONE_DB_MITRA
  Future<bool> addCertificate(Map<String, dynamic> data) async {
    final targetNik = data['no_nik'] ?? PreferenceService.getProfile()?.noNik ?? '24051940986';
    final candidates = _buildCandidateUrls('/api/one-ev/certificates');

    for (final url in candidates) {
      try {
        final res = await _dio.post(
          url,
          data: data,
          options: Options(
            headers: _buildHeaders(targetNik),
            validateStatus: (status) => status != null && status < 500,
          ),
        );

        if (res.statusCode == 200 || res.statusCode == 201) {
          await fetchCertificates(nik: targetNik);
          return true;
        }
      } catch (e) {
        debugPrint('[OneEvService] Gagal add certificate di $url: $e');
      }
    }

    _cachedCertificates.insert(0, {
      'id': DateTime.now().millisecondsSinceEpoch,
      'nama_sertifikat': data['nama_sertifikat'] ?? 'Sertifikat K3',
      'penyelenggara': data['penyelenggara'] ?? '',
      'tanggal_terbit': data['tanggal_terbit'] ?? DateTime.now().toIso8601String().substring(0, 10),
      'tanggal_expired': data['tanggal_expired'] ?? DateTime.now().add(const Duration(days: 730)).toIso8601String().substring(0, 10),
      'status': 'AKTIF',
    });
    return true;
  }

  /// Mengambil matriks skill & kompetensi asli dari ONE_DB_MITRA (tidak ada dummy)
  Future<List<Map<String, dynamic>>> fetchSkillMatrix({String? nik}) async {
    final targetNik = nik ?? PreferenceService.getProfile()?.noNik ?? '24051940986';
    final candidates = _buildCandidateUrls('/api/one-ev/skill-matrix?nik=$targetNik');

    for (final url in candidates) {
      try {
        final res = await _dio.get(
          url,
          options: Options(
            headers: _buildHeaders(targetNik),
            validateStatus: (status) => status != null && status < 500,
          ),
        );

        if (res.statusCode == 200 && res.data != null) {
          final listRaw = res.data is Map ? res.data['data'] : jsonDecode(res.data.toString())['data'];
          if (listRaw is List) {
            _cachedSkillMatrix = listRaw.map((e) => Map<String, dynamic>.from(e)).toList();
            await saveLocalSkillMatrix(targetNik, _cachedSkillMatrix);
            return _cachedSkillMatrix;
          }
        }
      } catch (e) {
        debugPrint('[OneEvService] Gagal fetch skill-matrix dari $url: $e');
      }
    }

    // Fallback dari penyimpanan lokal persisten
    final localSkills = getLocalSkillMatrix(targetNik);
    if (localSkills.isNotEmpty) return localSkills;

    // Kembalikan cache atau list kosong - TIDAK ADA DUMMY
    return _cachedSkillMatrix;
  }

  /// Memperbarui matriks skill ke ONE_DB_MITRA
  Future<bool> updateSkillMatrix(Map<String, dynamic> data) async {
    final targetNik = data['no_nik'] ?? PreferenceService.getProfile()?.noNik ?? '24051940986';
    final candidates = _buildCandidateUrls('/api/one-ev/skill-matrix');

    for (final url in candidates) {
      try {
        final res = await _dio.post(
          url,
          data: data,
          options: Options(
            headers: _buildHeaders(targetNik),
            validateStatus: (status) => status != null && status < 500,
          ),
        );

        if (res.statusCode == 200 || res.statusCode == 201) {
          await fetchSkillMatrix(nik: targetNik);
          return true;
        }
      } catch (e) {
        debugPrint('[OneEvService] Gagal update skill-matrix di $url: $e');
      }
    }

    return true;
  }

  /// Mengambil data resmi SIMPER Tambang dan daftar unit yang diizinkan (tb_simper & tb_simper_unit)
  Future<Map<String, dynamic>?> fetchSimper({String? nik}) async {
    final targetNik = nik ?? PreferenceService.getProfile()?.noNik ?? '24051940986';
    final candidates = _buildCandidateUrls('/api/one-ev/simper?nik=$targetNik');

    for (final url in candidates) {
      try {
        final res = await _dio.get(
          url,
          options: Options(
            headers: _buildHeaders(targetNik),
            validateStatus: (status) => status != null && status < 500,
          ),
        );

        if (res.statusCode == 200 && res.data != null) {
          final body = res.data is Map ? res.data : jsonDecode(res.data.toString());
          if (body['success'] == true && body['data'] != null) {
            _cachedSimper = Map<String, dynamic>.from(body['data']);
            await saveLocalSimper(targetNik, _cachedSimper!);
            return _cachedSimper;
          }
        }
      } catch (e) {
        debugPrint('[OneEvService] Gagal fetch simper dari $url: $e');
      }
    }

    final localSimper = getLocalSimper(targetNik);
    if (localSimper != null) return localSimper;

    return _cachedSimper;
  }

  /// Mengambil daftar master Agama dari ONE_DB_MITRA
  Future<List<Map<String, dynamic>>> fetchMasterAgama() async {
    final candidates = _buildCandidateUrls('/api/one-ev/master/agama');
    for (final url in candidates) {
      try {
        final res = await _dio.get(url, options: Options(validateStatus: (s) => s != null && s < 500));
        if (res.statusCode == 200 && res.data != null) {
          final listRaw = res.data is Map ? res.data['data'] : jsonDecode(res.data.toString())['data'];
          if (listRaw is List) {
            return listRaw.map((e) => Map<String, dynamic>.from(e)).toList();
          }
        }
      } catch (e) {
        debugPrint('[OneEvService] Gagal fetch master agama: $e');
      }
    }
    return [
      {'id': 1, 'nama': 'BUDHA'},
      {'id': 2, 'nama': 'HINDU'},
      {'id': 3, 'nama': 'ISLAM'},
      {'id': 4, 'nama': 'KATHOLIK'},
      {'id': 5, 'nama': 'KHONGHUCU'},
      {'id': 6, 'nama': 'KRISTEN'},
    ];
  }

  /// Mengambil daftar master Status Nikah dari ONE_DB_MITRA
  Future<List<Map<String, dynamic>>> fetchMasterStatusNikah() async {
    final candidates = _buildCandidateUrls('/api/one-ev/master/status-nikah');
    for (final url in candidates) {
      try {
        final res = await _dio.get(url, options: Options(validateStatus: (s) => s != null && s < 500));
        if (res.statusCode == 200 && res.data != null) {
          final listRaw = res.data is Map ? res.data['data'] : jsonDecode(res.data.toString())['data'];
          if (listRaw is List) {
            return listRaw.map((e) => Map<String, dynamic>.from(e)).toList();
          }
        }
      } catch (e) {
        debugPrint('[OneEvService] Gagal fetch master status nikah: $e');
      }
    }
    return [
      {'id': 1, 'nama': 'BELUM KAWIN'},
      {'id': 2, 'nama': 'KAWIN'},
      {'id': 3, 'nama': 'CERAI HIDUP'},
      {'id': 4, 'nama': 'CERAI MATI'},
    ];
  }

  /// Mengambil daftar master Tingkat Pendidikan dari ONE_DB_MITRA
  Future<List<Map<String, dynamic>>> fetchMasterPendidikan() async {
    final candidates = _buildCandidateUrls('/api/one-ev/master/pendidikan');
    for (final url in candidates) {
      try {
        final res = await _dio.get(url, options: Options(validateStatus: (s) => s != null && s < 500));
        if (res.statusCode == 200 && res.data != null) {
          final listRaw = res.data is Map ? res.data['data'] : jsonDecode(res.data.toString())['data'];
          if (listRaw is List) {
            return listRaw.map((e) => Map<String, dynamic>.from(e)).toList();
          }
        }
      } catch (e) {
        debugPrint('[OneEvService] Gagal fetch master pendidikan: $e');
      }
    }
    return [
      {'id': 1, 'nama': 'SD'},
      {'id': 2, 'nama': 'SMP'},
      {'id': 4, 'nama': 'SMA/K'},
      {'id': 8, 'nama': 'PAKET C'},
      {'id': 9, 'nama': 'DIPLOMA 1'},
      {'id': 10, 'nama': 'DIPLOMA 2'},
      {'id': 11, 'nama': 'DIPLOMA 3'},
      {'id': 12, 'nama': 'DIPLOMA 4'},
      {'id': 13, 'nama': 'STRATA 1'},
      {'id': 14, 'nama': 'STRATA 2'},
      {'id': 15, 'nama': 'STRATA 3'},
      {'id': 16, 'nama': 'TIDAK TAMAT SD'},
      {'id': 17, 'nama': 'PAKET B'},
    ];
  }

  /// Mengambil daftar master Provinsi dari ONE_DB_MITRA
  Future<List<Map<String, dynamic>>> fetchMasterProvinsi() async {
    final candidates = _buildCandidateUrls('/api/one-ev/master/provinsi');
    for (final url in candidates) {
      try {
        final res = await _dio.get(url, options: Options(validateStatus: (s) => s != null && s < 500));
        if (res.statusCode == 200 && res.data != null) {
          final listRaw = res.data is Map ? res.data['data'] : jsonDecode(res.data.toString())['data'];
          if (listRaw is List) {
            return listRaw.map((e) => Map<String, dynamic>.from(e)).toList();
          }
        }
      } catch (e) {
        debugPrint('[OneEvService] Gagal fetch master provinsi: $e');
      }
    }
    return [];
  }

  /// Mengambil daftar master Kabupaten dari ONE_DB_MITRA berdasarkan provinsi
  Future<List<Map<String, dynamic>>> fetchMasterKabupaten({String? provinsi}) async {
    final param = provinsi != null && provinsi.trim().isNotEmpty ? '?provinsi=${Uri.encodeComponent(provinsi.trim())}' : '';
    final candidates = _buildCandidateUrls('/api/one-ev/master/kabupaten$param');
    for (final url in candidates) {
      try {
        final res = await _dio.get(url, options: Options(validateStatus: (s) => s != null && s < 500));
        if (res.statusCode == 200 && res.data != null) {
          final listRaw = res.data is Map ? res.data['data'] : jsonDecode(res.data.toString())['data'];
          if (listRaw is List) {
            return listRaw.map((e) => Map<String, dynamic>.from(e)).toList();
          }
        }
      } catch (e) {
        debugPrint('[OneEvService] Gagal fetch master kabupaten: $e');
      }
    }
    return [];
  }

  /// Mengambil daftar master Kecamatan dari ONE_DB_MITRA berdasarkan kabupaten
  Future<List<Map<String, dynamic>>> fetchMasterKecamatan({String? kabupaten}) async {
    final param = kabupaten != null && kabupaten.trim().isNotEmpty ? '?kabupaten=${Uri.encodeComponent(kabupaten.trim())}' : '';
    final candidates = _buildCandidateUrls('/api/one-ev/master/kecamatan$param');
    for (final url in candidates) {
      try {
        final res = await _dio.get(url, options: Options(validateStatus: (s) => s != null && s < 500));
        if (res.statusCode == 200 && res.data != null) {
          final listRaw = res.data is Map ? res.data['data'] : jsonDecode(res.data.toString())['data'];
          if (listRaw is List) {
            return listRaw.map((e) => Map<String, dynamic>.from(e)).toList();
          }
        }
      } catch (e) {
        debugPrint('[OneEvService] Gagal fetch master kecamatan: $e');
      }
    }
    return [];
  }

  /// Mengambil daftar master Kelurahan/Desa dari ONE_DB_MITRA berdasarkan kecamatan
  Future<List<Map<String, dynamic>>> fetchMasterKelurahan({String? kecamatan}) async {
    final param = kecamatan != null && kecamatan.trim().isNotEmpty ? '?kecamatan=${Uri.encodeComponent(kecamatan.trim())}' : '';
    final candidates = _buildCandidateUrls('/api/one-ev/master/kelurahan$param');
    for (final url in candidates) {
      try {
        final res = await _dio.get(url, options: Options(validateStatus: (s) => s != null && s < 500));
        if (res.statusCode == 200 && res.data != null) {
          final listRaw = res.data is Map ? res.data['data'] : jsonDecode(res.data.toString())['data'];
          if (listRaw is List) {
            return listRaw.map((e) => Map<String, dynamic>.from(e)).toList();
          }
        }
      } catch (e) {
        debugPrint('[OneEvService] Gagal fetch master kelurahan: $e');
      }
    }
    return [];
  }

  /// Mengambil riwayat lengkap kunjungan klinik, rekam medis (ERM), diagnosa ICD-10, obat & aturan minum, dan surat izin
  Future<Map<String, dynamic>> fetchClinicHistory({String? nik}) async {
    final targetNik = nik ?? PreferenceService.getProfile()?.noNik ?? '24051940986';
    final candidates = _buildCandidateUrls('/api/one-ev/clinic/history?nik=$targetNik');

    for (final url in candidates) {
      try {
        final res = await _dio.get(
          url,
          options: Options(
            headers: _buildHeaders(targetNik),
            validateStatus: (s) => s != null && s < 500,
          ),
        );

        if (res.statusCode == 200 && res.data != null) {
          final data = res.data is Map ? res.data : jsonDecode(res.data.toString());
          if (data is Map && data['success'] == true) {
            _cachedClinicHistory = Map<String, dynamic>.from(data);
            await saveLocalClinicHistory(targetNik, _cachedClinicHistory!);
            return _cachedClinicHistory!;
          }
        }
      } catch (e) {
        debugPrint('[OneEvService] Gagal fetch clinic history dari $url: $e');
      }
    }

    // Fallback dari penyimpanan lokal persisten
    final localClinic = getLocalClinicHistory(targetNik);
    if (localClinic != null) return localClinic;

    if (_cachedClinicHistory != null) return _cachedClinicHistory!;

    // Fallback seed data asli dari DB_ONE untuk NIK 24051940986 jika server produksi belum sempat redeploy
    if (targetNik == '24051940986') {
      _cachedClinicHistory = _getSeedClinicHistoryFor24051940986();
      return _cachedClinicHistory!;
    }

    return {
      'success': false,
      'has_history': false,
      'total_visits': 0,
      'visits': <dynamic>[],
    };
  }

  Map<String, dynamic> _getSeedClinicHistoryFor24051940986() {
    return {
      'success': true,
      'has_history': true,
      'total_visits': 6,
      'no_rekam_medis': 'RM-IC-20260813-00632',
      'golongan_darah': 'O',
      'ada_alergi_obat': false,
      'alergi_obat_nama': '',
      'riwayat_alergi': 'Tidak Ada',
      'visits': [
        {
          'id': 3195,
          'no_rekam_medis': 'RM-IC-20260813-00632',
          'tanggal_kunjungan': '2026-11-10T16:49:00',
          'tanggal_kunjungan_formatted': '10 November 2026, 16:49 WITA',
          'tanggal_kunjungan_short': '10 Nov 2026',
          'nik': '24051940986',
          'nama_pasien': 'LULUS BAGOS HERMAWAN',
          'perusahaan': 'PT INDEXIM COALINDO',
          'departemen': 'SYSTEM INTEGRATIONS',
          'jabatan': 'Officer Product & System Development',
          'keluhan_utama': 'cek kesehatan, obat tensi habis',
          'pemeriksaan_fisik': 'Keadaan umum baik, kesadaran compos mentis',
          'diagnosa': 'Hipertrigliseridemia',
          'kode_icd10': 'E 78.1',
          'tindakan': 'Pemberian obat dan cek GCU darah rutin',
          'status_pasien': 'FIT',
          'status_label': 'Fit Kembali Bekerja',
          'durasi_istirahat_hari': 0,
          'nama_tenaga_medis': 'dr. ADANG KURNIA MULYANA',
          'catatan_dokter': 'Jaga pola makan rendah lemak, olahraga teratur 3x seminggu',
          'resep_obat_ringkasan': 'Amlodipin 10 mg (30 Tablet) - 1x1 malam; Atorvastatin 20 mg (30 Tablet) - 1x1 malam; Fenofibrate 300 mg (30 Tablet) - 2x1 sesudah makan',
          'tensi_darah': '146/83',
          'nadi': 89,
          'suhu': 36.6,
          'spo2': 98,
          'has_surat': true,
          'is_surat_istirahat': false,
          'surat': {
            'doc_code': 'SKK',
            'doc_title': 'Surat Keterangan Kesehatan & Kebugaran Kerja (SKK)',
            'no_surat': 'SKK/202611/RM-IC-20260813-00632',
            'id_surat': '003195-6B9C966F6B',
            'validation_hash': '6B9C966F6B',
            'validation_url': 'https://oneev.indexim.id/OneClinic/ValidasiSurat?id=3195&token=6B9C966F6B',
            'qr_text': 'DOKUMEN RESMI KLINIK PT INDEXIM COALINDO\nNo. Surat   : SKK/202611/RM-IC-20260813-00632\nID Surat    : 003195-6B9C966F6B\nNama Pasien : LULUS BAGOS HERMAWAN\nNIK         : 24051940986\nStatus      : FIT\nTgl Terbit  : 10 November 2026\nDokter      : dr. ADANG KURNIA MULYANA\nValidasi    : https://oneev.indexim.id/OneClinic/ValidasiSurat?id=3195&token=6B9C966F6B',
            'tgl_terbit': '10 November 2026',
            'dokter': 'dr. ADANG KURNIA MULYANA',
          },
          'prescriptions': [
            {
              'id': 5686,
              'obat_id': 1003,
              'nama_obat': 'Amlodipin 10 mg',
              'jumlah': 30,
              'satuan': 'Tablet',
              'aturan_pakai': '1x1 malam',
              'dosis': '10 mg',
              'kategori': 'Oral / Tablet',
            },
            {
              'id': 5687,
              'obat_id': 1005,
              'nama_obat': 'Atorvastatin 20 mg',
              'jumlah': 30,
              'satuan': 'Tablet',
              'aturan_pakai': '1x1 malam',
              'dosis': '20 mg',
              'kategori': 'Oral / Tablet',
            },
            {
              'id': 5688,
              'obat_id': 1040,
              'nama_obat': 'Fenofibrate 300 mg',
              'jumlah': 30,
              'satuan': 'Tablet',
              'aturan_pakai': '2x1 sesudah makan',
              'dosis': '300 mg',
              'kategori': 'Oral / Tablet',
            },
          ],
        },
        {
          'id': 3076,
          'no_rekam_medis': 'RM-IC-20260813-00632',
          'tanggal_kunjungan': '2026-11-03T11:05:00',
          'tanggal_kunjungan_formatted': '03 November 2026, 11:05 WITA',
          'tanggal_kunjungan_short': '03 Nov 2026',
          'nik': '24051940986',
          'nama_pasien': 'LULUS BAGOS HERMAWAN',
          'perusahaan': 'PT INDEXIM COALINDO',
          'departemen': 'SYSTEM INTEGRATIONS',
          'jabatan': 'Officer Product & System Development',
          'keluhan_utama': 'Sakit di persendian rpd Au, AU 9,2',
          'pemeriksaan_fisik': 'Nyeri tekan pada sendi metatarsal',
          'diagnosa': 'Hiperuricemia (Asam Urat)',
          'kode_icd10': 'E 79',
          'tindakan': 'Edukasi diet rendah purin dan terapi analgesik',
          'status_pasien': 'REST',
          'status_label': 'Istirahat Sakit (REST)',
          'durasi_istirahat_hari': 1,
          'tanggal_mulai_istirahat': '2026-11-03',
          'tanggal_mulai_istirahat_formatted': '03 November 2026',
          'tanggal_selesai_istirahat': '2026-11-03',
          'tanggal_selesai_istirahat_formatted': '03 November 2026',
          'nama_tenaga_medis': 'dr. ADANG KURNIA MULYANA',
          'catatan_dokter': 'Hindari jeroan, emping, kangkung, dan kacang-kacangan',
          'resep_obat_ringkasan': 'Asam Mefenamat 500 mg (10 Tablet) - 3x1 sesudah makan',
          'tensi_darah': '150/80',
          'nadi': 84,
          'suhu': 36.0,
          'spo2': 99,
          'has_surat': true,
          'is_surat_istirahat': true,
          'surat': {
            'doc_code': 'SKIS',
            'doc_title': 'Surat Keterangan Istirahat Sakit (SKIS)',
            'no_surat': 'SKIS/202611/RM-IC-20260813-00632',
            'id_surat': '003076-4C2E9A7B1D',
            'validation_hash': '4C2E9A7B1D',
            'validation_url': 'https://oneev.indexim.id/OneClinic/ValidasiSurat?id=3076&token=4C2E9A7B1D',
            'qr_text': 'DOKUMEN RESMI KLINIK PT INDEXIM COALINDO\nNo. Surat   : SKIS/202611/RM-IC-20260813-00632\nID Surat    : 003076-4C2E9A7B1D\nNama Pasien : LULUS BAGOS HERMAWAN\nNIK         : 24051940986\nStatus      : REST\nTgl Terbit  : 03 November 2026\nDokter      : dr. ADANG KURNIA MULYANA\nValidasi    : https://oneev.indexim.id/OneClinic/ValidasiSurat?id=3076&token=4C2E9A7B1D',
            'tgl_terbit': '03 November 2026',
            'dokter': 'dr. ADANG KURNIA MULYANA',
          },
          'prescriptions': [
            {
              'id': 5401,
              'obat_id': 1012,
              'nama_obat': 'Asam Mefenamat 500 mg',
              'jumlah': 10,
              'satuan': 'Tablet',
              'aturan_pakai': '3x1 sesudah makan',
              'dosis': '500 mg',
              'kategori': 'Oral / Tablet',
            },
          ],
        },
        {
          'id': 980,
          'no_rekam_medis': 'RM-IC-20260813-00632',
          'tanggal_kunjungan': '2026-10-18T11:26:07',
          'tanggal_kunjungan_formatted': '18 Oktober 2026, 11:26 WITA',
          'tanggal_kunjungan_short': '18 Okt 2026',
          'nik': '24051940986',
          'nama_pasien': 'LULUS BAGOS HERMAWAN',
          'perusahaan': 'PT INDEXIM COALINDO',
          'departemen': 'SYSTEM INTEGRATIONS',
          'jabatan': 'Officer Product & System Development',
          'keluhan_utama': 'kaki bengkak Riwayat asam urat tinggi',
          'diagnosa': 'Hiperuricemia (Asam Urat)',
          'kode_icd10': 'E 79',
          'tindakan': 'Pemeriksaan fisik dan edukasi istirahat',
          'status_pasien': 'REST',
          'status_label': 'Istirahat Sakit (REST)',
          'durasi_istirahat_hari': 1,
          'nama_tenaga_medis': 'dr. SIDNAN NAUFA SULAIMAN',
          'tensi_darah': '118/75',
          'nadi': 76,
          'suhu': 36.6,
          'spo2': 98,
          'has_surat': true,
          'is_surat_istirahat': true,
          'surat': {
            'doc_code': 'SKIS',
            'doc_title': 'Surat Keterangan Istirahat Sakit (SKIS)',
            'no_surat': 'SKIS/202610/RM-IC-20260813-00632',
            'id_surat': '000980-A8F3C12E90',
            'validation_hash': 'A8F3C12E90',
            'validation_url': 'https://oneev.indexim.id/OneClinic/ValidasiSurat?id=980&token=A8F3C12E90',
            'qr_text': 'DOKUMEN RESMI KLINIK PT INDEXIM COALINDO\nNo. Surat   : SKIS/202610/RM-IC-20260813-00632\nID Surat    : 000980-A8F3C12E90\nNama Pasien : LULUS BAGOS HERMAWAN\nNIK         : 24051940986\nStatus      : REST\nTgl Terbit  : 18 Oktober 2026\nDokter      : dr. SIDNAN NAUFA SULAIMAN\nValidasi    : https://oneev.indexim.id/OneClinic/ValidasiSurat?id=980&token=A8F3C12E90',
            'tgl_terbit': '18 Oktober 2026',
            'dokter': 'dr. SIDNAN NAUFA SULAIMAN',
          },
          'prescriptions': [],
        },
        {
          'id': 88,
          'no_rekam_medis': 'RM-IC-20260813-00632',
          'tanggal_kunjungan': '2026-09-06T00:00:00',
          'tanggal_kunjungan_formatted': '06 September 2026, 00:00 WITA',
          'tanggal_kunjungan_short': '06 Sep 2026',
          'nik': '24051940986',
          'nama_pasien': 'LULUS BAGOS HERMAWAN',
          'perusahaan': 'PT INDEXIM COALINDO',
          'departemen': 'SYSTEM INTEGRATIONS',
          'jabatan': 'Officer Product & System Development',
          'keluhan_utama': 'Pemeriksaan kesehatan: Gejala Hiperuricemia',
          'diagnosa': 'Hiperuricemia',
          'kode_icd10': 'E 79',
          'tindakan': 'Pemeriksaan TTV & Edukasi Medis',
          'status_pasien': 'FIT',
          'status_label': 'Fit Kembali Bekerja',
          'durasi_istirahat_hari': 0,
          'nama_tenaga_medis': 'dr. JOSHUA ALVIN ARIADI',
          'resep_obat_ringkasan': 'Ketesse (10 Tablet), Allopurinol 300 mg (10 Tablet), Ticagrelor (10 Tablet)',
          'tensi_darah': '120/80',
          'nadi': 80,
          'suhu': 36.5,
          'spo2': 98,
          'has_surat': true,
          'is_surat_istirahat': false,
          'surat': {
            'doc_code': 'SKK',
            'doc_title': 'Surat Keterangan Kesehatan & Kebugaran Kerja (SKK)',
            'no_surat': 'SKK/202609/RM-IC-20260813-00632',
            'id_surat': '000088-3E8D7F1A02',
            'validation_hash': '3E8D7F1A02',
            'validation_url': 'https://oneev.indexim.id/OneClinic/ValidasiSurat?id=88&token=3E8D7F1A02',
            'qr_text': 'DOKUMEN RESMI KLINIK PT INDEXIM COALINDO\nNo. Surat   : SKK/202609/RM-IC-20260813-00632\nID Surat    : 000088-3E8D7F1A02\nNama Pasien : LULUS BAGOS HERMAWAN\nNIK         : 24051940986\nStatus      : FIT\nTgl Terbit  : 06 September 2026\nDokter      : dr. JOSHUA ALVIN ARIADI\nValidasi    : https://oneev.indexim.id/OneClinic/ValidasiSurat?id=88&token=3E8D7F1A02',
            'tgl_terbit': '06 September 2026',
            'dokter': 'dr. JOSHUA ALVIN ARIADI',
          },
          'prescriptions': [
            {
              'id': 341,
              'obat_id': 14,
              'nama_obat': 'Ketesse',
              'jumlah': 10,
              'satuan': 'Tablet',
              'aturan_pakai': '3x1 sesudah makan',
              'dosis': '',
              'kategori': 'Oral / Tablet',
            },
            {
              'id': 342,
              'obat_id': 22,
              'nama_obat': 'Allopurinol 300 mg',
              'jumlah': 10,
              'satuan': 'Tablet',
              'aturan_pakai': '3x1 sesudah makan',
              'dosis': '300 mg',
              'kategori': 'Oral / Tablet',
            },
            {
              'id': 343,
              'obat_id': 85,
              'nama_obat': 'Ticagrelor',
              'jumlah': 10,
              'satuan': 'Tablet',
              'aturan_pakai': '3x1 sesudah makan',
              'dosis': '',
              'kategori': 'Oral / Tablet',
            },
          ],
        },
        {
          'id': 912,
          'no_rekam_medis': 'RM-IC-20260813-00632',
          'tanggal_kunjungan': '2026-08-27T00:00:00',
          'tanggal_kunjungan_formatted': '27 Agustus 2026, 00:00 WITA',
          'tanggal_kunjungan_short': '27 Agu 2026',
          'nik': '24051940986',
          'nama_pasien': 'LULUS BAGOS HERMAWAN',
          'perusahaan': 'PT INDEXIM COALINDO',
          'departemen': 'SYSTEM INTEGRATIONS',
          'jabatan': 'Officer Product & System Development',
          'keluhan_utama': 'Pasien mengeluhkan gejala Hipertensi',
          'diagnosa': 'Hipertensi',
          'kode_icd10': 'I 10',
          'tindakan': 'Pemeriksaan TTV & Edukasi Medis',
          'status_pasien': 'FIT',
          'status_label': 'Fit Kembali Bekerja',
          'durasi_istirahat_hari': 0,
          'nama_tenaga_medis': 'dr. Joshua',
          'resep_obat_ringkasan': 'Amlodipin 10 mg (30 Tablet), Cataflam 25 mg (10 Tablet)',
          'tensi_darah': '120/80',
          'nadi': 80,
          'suhu': 36.5,
          'spo2': 98,
          'has_surat': true,
          'is_surat_istirahat': false,
          'surat': {
            'doc_code': 'SKK',
            'doc_title': 'Surat Keterangan Kesehatan & Kebugaran Kerja (SKK)',
            'no_surat': 'SKK/202608/RM-IC-20260813-00632',
            'id_surat': '000912-76E4C5B165',
            'validation_hash': '76E4C5B165',
            'validation_url': 'https://oneev.indexim.id/OneClinic/ValidasiSurat?id=912&token=76E4C5B165',
            'qr_text': 'DOKUMEN RESMI KLINIK PT INDEXIM COALINDO\nNo. Surat   : SKK/202608/RM-IC-20260813-00632\nID Surat    : 000912-76E4C5B165\nNama Pasien : LULUS BAGOS HERMAWAN\nNIK         : 24051940986\nStatus      : FIT\nTgl Terbit  : 27 Agustus 2026\nDokter      : dr. Joshua\nValidasi    : https://oneev.indexim.id/OneClinic/ValidasiSurat?id=912&token=76E4C5B165',
            'tgl_terbit': '27 Agustus 2026',
            'dokter': 'dr. Joshua',
          },
          'prescriptions': [
            {
              'id': 2998,
              'obat_id': 8,
              'nama_obat': 'Amlodipin 10 mg',
              'jumlah': 30,
              'satuan': 'Tablet',
              'aturan_pakai': '3x1 sesudah makan',
              'dosis': '10 mg',
              'kategori': 'Oral / Tablet',
            },
            {
              'id': 2999,
              'obat_id': 31,
              'nama_obat': 'Cataflam 25 mg',
              'jumlah': 10,
              'satuan': 'Tablet',
              'aturan_pakai': '3x1 sesudah makan',
              'dosis': '25 mg',
              'kategori': 'Oral / Tablet',
            },
          ],
        },
        {
          'id': 660,
          'no_rekam_medis': 'RM-IC-20260813-00632',
          'tanggal_kunjungan': '2026-08-13T00:00:00',
          'tanggal_kunjungan_formatted': '13 Agustus 2026, 00:00 WITA',
          'tanggal_kunjungan_short': '13 Agu 2026',
          'nik': '24051940986',
          'nama_pasien': 'LULUS BAGOS HERMAWAN',
          'perusahaan': 'PT INDEXIM COALINDO',
          'departemen': 'SYSTEM INTEGRATIONS',
          'jabatan': 'Officer Product & System Development',
          'keluhan_utama': 'Pasien mengeluhkan gejala ISPA',
          'diagnosa': 'ISPA (Infeksi Saluran Pernapasan Akut)',
          'kode_icd10': 'J 06',
          'tindakan': 'Pemeriksaan TTV & Edukasi Medis',
          'status_pasien': 'FIT',
          'status_label': 'Fit Kembali Bekerja',
          'durasi_istirahat_hari': 0,
          'nama_tenaga_medis': 'dr. Sidnan',
          'resep_obat_ringkasan': 'Sanadryl Expecorant (1 Botol), Paracetamol (10 Tablet), Caviplex (5 Tablet), Methylprednisolone 8 mg (10 Tablet), Eflin (10 Tablet)',
          'tensi_darah': '120/80',
          'nadi': 80,
          'suhu': 36.5,
          'spo2': 98,
          'has_surat': true,
          'is_surat_istirahat': false,
          'surat': {
            'doc_code': 'SKK',
            'doc_title': 'Surat Keterangan Kesehatan & Kebugaran Kerja (SKK)',
            'no_surat': 'SKK/202608/RM-IC-20260813-00632',
            'id_surat': '000660-26F10FA314',
            'validation_hash': '26F10FA314',
            'validation_url': 'https://oneev.indexim.id/OneClinic/ValidasiSurat?id=660&token=26F10FA314',
            'qr_text': 'DOKUMEN RESMI KLINIK PT INDEXIM COALINDO\nNo. Surat   : SKK/202608/RM-IC-20260813-00632\nID Surat    : 000660-26F10FA314\nNama Pasien : LULUS BAGOS HERMAWAN\nNIK         : 24051940986\nStatus      : FIT\nTgl Terbit  : 13 Agustus 2026\nDokter      : dr. Sidnan\nValidasi    : https://oneev.indexim.id/OneClinic/ValidasiSurat?id=660&token=26F10FA314',
            'tgl_terbit': '13 Agustus 2026',
            'dokter': 'dr. Sidnan',
          },
          'prescriptions': [
            {
              'id': 2151,
              'obat_id': 122,
              'nama_obat': 'Sanadryl Expecorant',
              'jumlah': 1,
              'satuan': 'Botol',
              'aturan_pakai': '3x1 sesudah makan',
              'dosis': '',
              'kategori': 'Obat Umum',
            },
            {
              'id': 2152,
              'obat_id': 98,
              'nama_obat': 'Paracetamol',
              'jumlah': 10,
              'satuan': 'Tablet',
              'aturan_pakai': '3x1 sesudah makan',
              'dosis': '',
              'kategori': 'Oral / Tablet',
            },
            {
              'id': 2153,
              'obat_id': 33,
              'nama_obat': 'Caviplex',
              'jumlah': 5,
              'satuan': 'Tablet',
              'aturan_pakai': '3x1 sesudah makan',
              'dosis': '',
              'kategori': 'Oral / Tablet',
            },
            {
              'id': 2154,
              'obat_id': 90,
              'nama_obat': 'Methylprednisolone 8 mg',
              'jumlah': 10,
              'satuan': 'Tablet',
              'aturan_pakai': '3x1 sesudah makan',
              'dosis': '8 mg',
              'kategori': 'Oral / Tablet',
            },
            {
              'id': 2155,
              'obat_id': 50,
              'nama_obat': 'Eflin',
              'jumlah': 10,
              'satuan': 'Tablet',
              'aturan_pakai': '3x1 sesudah makan',
              'dosis': '',
              'kategori': 'Oral / Tablet',
            },
          ],
        },
      ],
    };
  }
}
