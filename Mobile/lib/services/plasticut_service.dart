import 'dart:convert';
import 'package:dio/dio.dart';
import 'api.dart';

class PlasticutCompany {
  final int id;
  final String namaPerusahaan;
  final String emailHse;
  final String emailPjo;

  PlasticutCompany({
    required this.id,
    required this.namaPerusahaan,
    this.emailHse = '',
    this.emailPjo = '',
  });

  factory PlasticutCompany.fromJson(Map<String, dynamic> j) => PlasticutCompany(
        id: (j['id'] as num?)?.toInt() ?? 0,
        namaPerusahaan: j['namaPerusahaan']?.toString() ?? '',
        emailHse: j['emailHse']?.toString() ?? '',
        emailPjo: j['emailPjo']?.toString() ?? '',
      );
}

class PlasticutPlasticType {
  final String kode;
  final String nama;
  final String contoh;
  final bool isPirolisisFeed;

  const PlasticutPlasticType({
    required this.kode,
    required this.nama,
    required this.contoh,
    this.isPirolisisFeed = true,
  });

  factory PlasticutPlasticType.fromJson(Map<String, dynamic> j) => PlasticutPlasticType(
        kode: j['kode']?.toString() ?? '',
        nama: j['nama']?.toString() ?? '',
        contoh: j['contoh']?.toString() ?? '',
        isPirolisisFeed: j['isPirolisisFeed'] != false,
      );
}

class PlasticutMasterBundle {
  final List<PlasticutCompany> companies;
  final List<String> activeCompanies;
  final Map<String, List<String>> departmentsByCompany;
  final List<String> bokAreas;
  final List<String> pickupLocations;
  final List<PlasticutPlasticType> jenisPlastik;

  PlasticutMasterBundle({
    required this.companies,
    this.activeCompanies = const [],
    required this.departmentsByCompany,
    required this.bokAreas,
    required this.pickupLocations,
    this.jenisPlastik = const [],
  });

  factory PlasticutMasterBundle.fallback() => PlasticutMasterBundle(
        companies: const [],
        activeCompanies: const [],
        departmentsByCompany: const {},
        bokAreas: const [
          'Area Kantor',
          'Area Tempat Parkir/Taman/Jalan',
          'Area Ruang Tunggu',
          'Area Tempat Makan',
          'Sampah Kapal (Khusus Pelabuhan)',
          'Area Lain (sebutkan jika ada)',
        ],
        pickupLocations: const [
          'Kantor Utama / Main Office',
          'Mess & Camp Karyawan',
          'Kantin / Area Makan',
          'Workshop & Gudang',
          'Port / Pelabuhan',
          'TPS3R / Bank Sampah',
        ],
        jenisPlastik: const [
          PlasticutPlasticType(kode: 'PP', nama: 'Polypropylene', contoh: 'Gelas plastik, sedotan, tutup botol', isPirolisisFeed: true),
          PlasticutPlasticType(kode: 'LDPE', nama: 'Low-Density Polyethylene', contoh: 'Kantong plastik, plastik kemasan', isPirolisisFeed: true),
          PlasticutPlasticType(kode: 'HDPE', nama: 'High-Density Polyethylene', contoh: 'Jerigen, botol sampo/oli, pipa', isPirolisisFeed: true),
          PlasticutPlasticType(kode: 'PETE', nama: 'Polyethylene Terephthalate', contoh: 'Botol air mineral, botol minuman', isPirolisisFeed: false),
          PlasticutPlasticType(kode: 'PS', nama: 'Polystyrene', contoh: 'Styrofoam, wadah makanan sekali pakai', isPirolisisFeed: true),
        ],
      );
}

class PlasticutLaporanRecord {
  final int id;
  final String organisasi;
  final String departemen;
  final String lokasi;
  final String periode;
  final String target;
  final String sumberSampah;
  final String jenisPlastik;
  final double totalDikurangiKg;
  final String persentasePengurangan;
  final double kumpulJumlahKg;
  final String kumpulCaraPengolahan;
  final String kesimpulan;
  final String rekomendasi;
  final String dibuatOleh;
  final String status;
  final String createdAt;

  PlasticutLaporanRecord({
    required this.id,
    required this.organisasi,
    required this.departemen,
    required this.lokasi,
    required this.periode,
    required this.target,
    required this.sumberSampah,
    required this.jenisPlastik,
    required this.totalDikurangiKg,
    required this.persentasePengurangan,
    required this.kumpulJumlahKg,
    required this.kumpulCaraPengolahan,
    required this.kesimpulan,
    required this.rekomendasi,
    required this.dibuatOleh,
    required this.status,
    required this.createdAt,
  });

  factory PlasticutLaporanRecord.fromJson(Map<String, dynamic> j) => PlasticutLaporanRecord(
        id: (j['id'] as num?)?.toInt() ?? 0,
        organisasi: j['organisasi']?.toString() ?? '-',
        departemen: j['departemen']?.toString() ?? '-',
        lokasi: j['lokasi']?.toString() ?? '-',
        periode: j['periode']?.toString() ?? '-',
        target: j['target']?.toString() ?? '-',
        sumberSampah: j['sumberSampah']?.toString() ?? '',
        jenisPlastik: j['jenisPlastik']?.toString() ?? '',
        totalDikurangiKg: (j['totalDikurangiKg'] as num?)?.toDouble() ?? 0,
        persentasePengurangan: j['persentasePengurangan']?.toString() ?? '0 %',
        kumpulJumlahKg: (j['kumpulJumlahKg'] as num?)?.toDouble() ?? 0,
        kumpulCaraPengolahan: j['kumpulCaraPengolahan']?.toString() ?? '',
        kesimpulan: j['kesimpulan']?.toString() ?? '',
        rekomendasi: j['rekomendasi']?.toString() ?? '',
        dibuatOleh: j['dibuatOleh']?.toString() ?? '-',
        status: j['status']?.toString() ?? 'pending_hse_approval',
        createdAt: j['createdAt']?.toString() ?? '',
      );
}

class PlasticutLogBokRecord {
  final int id;
  final String tanggal;
  final String tanggalDisplay;
  final String perusahaanNama;
  final String area;
  final String areaLain;
  final double sampahOrganikKg;
  final double sampahAnorganikKg;
  final double sampahResiduKg;
  final double totalSampahKg;
  final String kendaraanJenis;
  final String petugasNama;
  final String tujuanAkhir;

  PlasticutLogBokRecord({
    required this.id,
    required this.tanggal,
    required this.tanggalDisplay,
    required this.perusahaanNama,
    required this.area,
    required this.areaLain,
    required this.sampahOrganikKg,
    required this.sampahAnorganikKg,
    required this.sampahResiduKg,
    required this.totalSampahKg,
    required this.kendaraanJenis,
    required this.petugasNama,
    required this.tujuanAkhir,
  });

  factory PlasticutLogBokRecord.fromJson(Map<String, dynamic> j) => PlasticutLogBokRecord(
        id: (j['id'] as num?)?.toInt() ?? 0,
        tanggal: j['tanggal']?.toString() ?? '',
        tanggalDisplay: j['tanggalDisplay']?.toString() ?? '',
        perusahaanNama: j['perusahaanNama']?.toString() ?? '-',
        area: j['area']?.toString() ?? '-',
        areaLain: j['areaLain']?.toString() ?? '',
        sampahOrganikKg: (j['sampahOrganikKg'] as num?)?.toDouble() ?? 0,
        sampahAnorganikKg: (j['sampahAnorganikKg'] as num?)?.toDouble() ?? 0,
        sampahResiduKg: (j['sampahResiduKg'] as num?)?.toDouble() ?? 0,
        totalSampahKg: (j['totalSampahKg'] as num?)?.toDouble() ?? 0,
        kendaraanJenis: j['kendaraanJenis']?.toString() ?? '',
        petugasNama: j['petugasNama']?.toString() ?? '',
        tujuanAkhir: j['tujuanAkhir']?.toString() ?? '',
      );
}

class PlasticutPickupRecord {
  final int id;
  final String tanggal;
  final String tanggalDisplay;
  final String perusahaanNama;
  final String lokasiPengambilan;
  final bool statusDiambil;
  final String keterangan;

  PlasticutPickupRecord({
    required this.id,
    required this.tanggal,
    required this.tanggalDisplay,
    required this.perusahaanNama,
    required this.lokasiPengambilan,
    required this.statusDiambil,
    required this.keterangan,
  });

  factory PlasticutPickupRecord.fromJson(Map<String, dynamic> j) => PlasticutPickupRecord(
        id: (j['id'] as num?)?.toInt() ?? 0,
        tanggal: j['tanggal']?.toString() ?? '',
        tanggalDisplay: j['tanggalDisplay']?.toString() ?? '',
        perusahaanNama: j['perusahaanNama']?.toString() ?? '-',
        lokasiPengambilan: j['lokasiPengambilan']?.toString() ?? '-',
        statusDiambil: j['statusDiambil'] == true,
        keterangan: j['keterangan']?.toString() ?? '',
      );
}

class PlasticutPirolisisRecord {
  final int id;
  final String tanggal;
  final String tanggalDisplay;
  final String feedPlastik;
  final String jenisPlastik;
  final double hasilSolarLiter;
  final double hasilMinyakLiter;
  final double hasilBensinLiter;
  final double hasilTotalLiter;
  final double stockAwalLiter;
  final double digunakanLiter;
  final double stockAkhirLiter;
  final String keteranganPenggunaan;

  PlasticutPirolisisRecord({
    required this.id,
    required this.tanggal,
    required this.tanggalDisplay,
    required this.feedPlastik,
    required this.jenisPlastik,
    required this.hasilSolarLiter,
    required this.hasilMinyakLiter,
    required this.hasilBensinLiter,
    required this.hasilTotalLiter,
    required this.stockAwalLiter,
    required this.digunakanLiter,
    required this.stockAkhirLiter,
    required this.keteranganPenggunaan,
  });

  factory PlasticutPirolisisRecord.fromJson(Map<String, dynamic> j) => PlasticutPirolisisRecord(
        id: (j['id'] as num?)?.toInt() ?? 0,
        tanggal: j['tanggal']?.toString() ?? '',
        tanggalDisplay: j['tanggalDisplay']?.toString() ?? '',
        feedPlastik: j['feedPlastik']?.toString() ?? '-',
        jenisPlastik: j['jenisPlastik']?.toString() ?? '-',
        hasilSolarLiter: (j['hasilSolarLiter'] as num?)?.toDouble() ?? 0,
        hasilMinyakLiter: (j['hasilMinyakLiter'] as num?)?.toDouble() ?? 0,
        hasilBensinLiter: (j['hasilBensinLiter'] as num?)?.toDouble() ?? 0,
        hasilTotalLiter: (j['hasilTotalLiter'] as num?)?.toDouble() ?? 0,
        stockAwalLiter: (j['stockAwalLiter'] as num?)?.toDouble() ?? 0,
        digunakanLiter: (j['digunakanLiter'] as num?)?.toDouble() ?? 0,
        stockAkhirLiter: (j['stockAkhirLiter'] as num?)?.toDouble() ?? 0,
        keteranganPenggunaan: j['keteranganPenggunaan']?.toString() ?? '',
      );
}

class PlasticutService {
  static Map<String, dynamic> _asMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.trim().startsWith('{')) {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    }
    return {};
  }

  static List<dynamic> _asList(dynamic raw) {
    if (raw is List) return raw;
    return const [];
  }

  static Future<PlasticutMasterBundle> fetchMasters() async {
    try {
      final resp = await ApiService().dio.get('/plasticut/masters');
      final map = _asMap(resp.data);
      if (map['status'] != true) return PlasticutMasterBundle.fallback();

      final companies = _asList(map['companies'])
          .map((e) => PlasticutCompany.fromJson(_asMap(e)))
          .toList();
      final deptRaw = _asMap(map['departmentsByCompany']);
      final depts = <String, List<String>>{};
      deptRaw.forEach((k, v) {
        depts[k] = _asList(v).map((e) => e.toString()).toList();
      });
      final areas = _asList(map['bokAreas']).map((e) => e.toString()).toList();
      final locs = _asList(map['pickupLocations']).map((e) => e.toString()).toList();
      final active = _asList(map['activeCompanies']).map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
      final plastics = _asList(map['jenisPlastik'])
          .map((e) => PlasticutPlasticType.fromJson(_asMap(e)))
          .where((p) => p.kode.isNotEmpty)
          .toList();

      return PlasticutMasterBundle(
        companies: companies,
        activeCompanies: active,
        departmentsByCompany: depts,
        bokAreas: areas.isNotEmpty ? areas : PlasticutMasterBundle.fallback().bokAreas,
        pickupLocations: locs.isNotEmpty ? locs : PlasticutMasterBundle.fallback().pickupLocations,
        jenisPlastik: plastics.isNotEmpty ? plastics : PlasticutMasterBundle.fallback().jenisPlastik,
      );
    } catch (_) {
      return PlasticutMasterBundle.fallback();
    }
  }

  static Future<String?> uploadPhoto(String filePath, {String folder = 'laporan'}) async {
    try {
      final form = FormData.fromMap({
        'folder': folder,
        'foto': await MultipartFile.fromFile(filePath),
      });
      final resp = await ApiService().dio.post('/plasticut/upload-photo', data: form);
      final map = _asMap(resp.data);
      if (map['status'] == true) {
        return map['url']?.toString() ?? map['path']?.toString();
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static Future<List<PlasticutLaporanRecord>> fetchLaporan() async {
    try {
      final resp = await ApiService().dio.get('/plasticut/laporan');
      final map = _asMap(resp.data);
      return _asList(map['data']).map((e) => PlasticutLaporanRecord.fromJson(_asMap(e))).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<Map<String, dynamic>> submitLaporan(Map<String, dynamic> payload) async {
    try {
      final resp = await ApiService().dio.post('/plasticut/laporan', data: payload);
      return _asMap(resp.data);
    } catch (e) {
      return {'status': false, 'message': 'Gagal menyimpan laporan: $e'};
    }
  }

  static Future<bool> deleteLaporan(int id) async {
    try {
      final resp = await ApiService().dio.delete('/plasticut/laporan/$id');
      return _asMap(resp.data)['status'] == true;
    } catch (_) {
      return false;
    }
  }

  static Future<List<PlasticutLogBokRecord>> fetchLogBok({int? month, int? year, String? perusahaan}) async {
    try {
      final resp = await ApiService().dio.get('/plasticut/log-bok', queryParameters: {
        if (month != null) 'month': month,
        if (year != null) 'year': year,
        if (perusahaan != null && perusahaan.isNotEmpty) 'perusahaan': perusahaan,
      });
      final map = _asMap(resp.data);
      return _asList(map['data']).map((e) => PlasticutLogBokRecord.fromJson(_asMap(e))).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<Map<String, dynamic>> submitLogBok(Map<String, dynamic> payload) async {
    try {
      final resp = await ApiService().dio.post('/plasticut/log-bok', data: payload);
      return _asMap(resp.data);
    } catch (e) {
      return {'status': false, 'message': 'Gagal menyimpan Logbook: $e'};
    }
  }

  static Future<bool> deleteLogBok(int id) async {
    try {
      final resp = await ApiService().dio.delete('/plasticut/log-bok/$id');
      return _asMap(resp.data)['status'] == true;
    } catch (_) {
      return false;
    }
  }

  static Future<List<PlasticutPickupRecord>> fetchPickup({int? month, int? year}) async {
    try {
      final resp = await ApiService().dio.get('/plasticut/pickup', queryParameters: {
        if (month != null) 'month': month,
        if (year != null) 'year': year,
      });
      final map = _asMap(resp.data);
      return _asList(map['data']).map((e) => PlasticutPickupRecord.fromJson(_asMap(e))).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<Map<String, dynamic>> submitPickup(Map<String, dynamic> payload) async {
    try {
      final resp = await ApiService().dio.post('/plasticut/pickup', data: payload);
      return _asMap(resp.data);
    } catch (e) {
      return {'status': false, 'message': 'Gagal menyimpan data pickup: $e'};
    }
  }

  static Future<bool> deletePickup(int id) async {
    try {
      final resp = await ApiService().dio.delete('/plasticut/pickup/$id');
      return _asMap(resp.data)['status'] == true;
    } catch (_) {
      return false;
    }
  }

  static Future<List<PlasticutPirolisisRecord>> fetchPirolisis({int? month, int? year}) async {
    try {
      final resp = await ApiService().dio.get('/plasticut/pirolisis', queryParameters: {
        if (month != null) 'month': month,
        if (year != null) 'year': year,
      });
      final map = _asMap(resp.data);
      return _asList(map['data']).map((e) => PlasticutPirolisisRecord.fromJson(_asMap(e))).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<Map<String, dynamic>> submitPirolisis(Map<String, dynamic> payload) async {
    try {
      final resp = await ApiService().dio.post('/plasticut/pirolisis', data: payload);
      return _asMap(resp.data);
    } catch (e) {
      return {'status': false, 'message': 'Gagal menyimpan data Pirolisis: $e'};
    }
  }

  static Future<bool> deletePirolisis(int id) async {
    try {
      final resp = await ApiService().dio.delete('/plasticut/pirolisis/$id');
      return _asMap(resp.data)['status'] == true;
    } catch (_) {
      return false;
    }
  }
}
