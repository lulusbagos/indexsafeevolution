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
  final String fotoBuktiPath;

  PlasticutPickupRecord({
    required this.id,
    required this.tanggal,
    required this.tanggalDisplay,
    required this.perusahaanNama,
    required this.lokasiPengambilan,
    required this.statusDiambil,
    required this.keterangan,
    this.fotoBuktiPath = '',
  });

  factory PlasticutPickupRecord.fromJson(Map<String, dynamic> j) => PlasticutPickupRecord(
        id: (j['id'] as num?)?.toInt() ?? 0,
        tanggal: j['tanggal']?.toString() ?? '',
        tanggalDisplay: j['tanggalDisplay']?.toString() ?? '',
        perusahaanNama: j['perusahaanNama']?.toString() ?? '-',
        lokasiPengambilan: j['lokasiPengambilan']?.toString() ?? '-',
        statusDiambil: j['statusDiambil'] == true,
        keterangan: j['keterangan']?.toString() ?? '',
        fotoBuktiPath: j['fotoBuktiPath']?.toString() ?? '',
      );
}

class PlasticutPirolisisRecord {
  final int id;
  final String tanggal;
  final String tanggalDisplay;
  final int? perusahaanId;
  final String perusahaanNama;
  final String feedPlastik;
  final String jenisPlastik;
  final double hdpeKg;
  final double ldpeKg;
  final double ppKg;
  final double psKg;
  final double otherKg;
  final double totalPlastikKg;
  final double hasilSolarLiter;
  final double hasilMinyakLiter;
  final double hasilBensinLiter;
  final double hasilAirLiter;
  final double hasilKarbonKg;
  final double hasilTotalLiter;
  final double stockAwalLiter;
  final double digunakanLiter;
  final double stockAkhirLiter;
  final double stockAwalSolar;
  final double digunakanSolar;
  final double stockAkhirSolar;
  final double stockAwalBensin;
  final double digunakanBensin;
  final double stockAkhirBensin;
  final double stockAwalMinyak;
  final double digunakanMinyak;
  final double stockAkhirMinyak;
  final double stockAwalAir;
  final double digunakanAir;
  final double stockAkhirAir;
  final double stockAwalKarbon;
  final double digunakanKarbon;
  final double stockAkhirKarbon;
  final String keteranganPenggunaan;

  PlasticutPirolisisRecord({
    required this.id,
    required this.tanggal,
    required this.tanggalDisplay,
    this.perusahaanId,
    this.perusahaanNama = '',
    required this.feedPlastik,
    required this.jenisPlastik,
    this.hdpeKg = 0,
    this.ldpeKg = 0,
    this.ppKg = 0,
    this.psKg = 0,
    this.otherKg = 0,
    this.totalPlastikKg = 0,
    required this.hasilSolarLiter,
    required this.hasilMinyakLiter,
    required this.hasilBensinLiter,
    this.hasilAirLiter = 0,
    this.hasilKarbonKg = 0,
    required this.hasilTotalLiter,
    required this.stockAwalLiter,
    required this.digunakanLiter,
    required this.stockAkhirLiter,
    this.stockAwalSolar = 0,
    this.digunakanSolar = 0,
    this.stockAkhirSolar = 0,
    this.stockAwalBensin = 0,
    this.digunakanBensin = 0,
    this.stockAkhirBensin = 0,
    this.stockAwalMinyak = 0,
    this.digunakanMinyak = 0,
    this.stockAkhirMinyak = 0,
    this.stockAwalAir = 0,
    this.digunakanAir = 0,
    this.stockAkhirAir = 0,
    this.stockAwalKarbon = 0,
    this.digunakanKarbon = 0,
    this.stockAkhirKarbon = 0,
    required this.keteranganPenggunaan,
  });

  factory PlasticutPirolisisRecord.fromJson(Map<String, dynamic> j) => PlasticutPirolisisRecord(
        id: (j['id'] as num?)?.toInt() ?? 0,
        tanggal: j['tanggal']?.toString() ?? '',
        tanggalDisplay: j['tanggalDisplay']?.toString() ?? '',
        perusahaanId: (j['perusahaanId'] as num?)?.toInt(),
        perusahaanNama: j['perusahaanNama']?.toString() ?? '',
        feedPlastik: j['feedPlastik']?.toString() ?? '-',
        jenisPlastik: j['jenisPlastik']?.toString() ?? '-',
        hdpeKg: (j['hdpeKg'] as num?)?.toDouble() ?? 0,
        ldpeKg: (j['ldpeKg'] as num?)?.toDouble() ?? 0,
        ppKg: (j['ppKg'] as num?)?.toDouble() ?? 0,
        psKg: (j['psKg'] as num?)?.toDouble() ?? 0,
        otherKg: (j['otherKg'] as num?)?.toDouble() ?? 0,
        totalPlastikKg: (j['totalPlastikKg'] as num?)?.toDouble() ?? 0,
        hasilSolarLiter: (j['hasilSolarLiter'] as num?)?.toDouble() ?? 0,
        hasilMinyakLiter: (j['hasilMinyakLiter'] as num?)?.toDouble() ?? 0,
        hasilBensinLiter: (j['hasilBensinLiter'] as num?)?.toDouble() ?? 0,
        hasilAirLiter: (j['hasilAirLiter'] as num?)?.toDouble() ?? 0,
        hasilKarbonKg: (j['hasilKarbonKg'] as num?)?.toDouble() ?? 0,
        hasilTotalLiter: (j['hasilTotalLiter'] as num?)?.toDouble() ?? 0,
        stockAwalLiter: (j['stockAwalLiter'] as num?)?.toDouble() ?? 0,
        digunakanLiter: (j['digunakanLiter'] as num?)?.toDouble() ?? 0,
        stockAkhirLiter: (j['stockAkhirLiter'] as num?)?.toDouble() ?? 0,
        stockAwalSolar: (j['stockAwalSolar'] as num?)?.toDouble() ?? 0,
        digunakanSolar: (j['digunakanSolar'] as num?)?.toDouble() ?? 0,
        stockAkhirSolar: (j['stockAkhirSolar'] as num?)?.toDouble() ?? 0,
        stockAwalBensin: (j['stockAwalBensin'] as num?)?.toDouble() ?? 0,
        digunakanBensin: (j['digunakanBensin'] as num?)?.toDouble() ?? 0,
        stockAkhirBensin: (j['stockAkhirBensin'] as num?)?.toDouble() ?? 0,
        stockAwalMinyak: (j['stockAwalMinyak'] as num?)?.toDouble() ?? 0,
        digunakanMinyak: (j['digunakanMinyak'] as num?)?.toDouble() ?? 0,
        stockAkhirMinyak: (j['stockAkhirMinyak'] as num?)?.toDouble() ?? 0,
        stockAwalAir: (j['stockAwalAir'] as num?)?.toDouble() ?? 0,
        digunakanAir: (j['digunakanAir'] as num?)?.toDouble() ?? 0,
        stockAkhirAir: (j['stockAkhirAir'] as num?)?.toDouble() ?? 0,
        stockAwalKarbon: (j['stockAwalKarbon'] as num?)?.toDouble() ?? 0,
        digunakanKarbon: (j['digunakanKarbon'] as num?)?.toDouble() ?? 0,
        stockAkhirKarbon: (j['stockAkhirKarbon'] as num?)?.toDouble() ?? 0,
        keteranganPenggunaan: j['keteranganPenggunaan']?.toString() ?? '',
      );
}

class Plasticut3RRecord {
  final int id;
  final String tanggal;
  final String tanggalDisplay;
  final String namaKegiatan;
  final String lokasiKegiatan;
  final String perusahaan;
  final String penanggungJawab;
  final String periodePelaksanaan;
  final bool isReduce;
  final bool isReuse;
  final bool isRecycle;
  final List<Map<String, dynamic>> jenisSampah;
  final String metodePemanfaatan;
  final List<Map<String, dynamic>> hasilPemanfaatan;
  final String manfaatLingkungan;
  final String manfaatEkonomi;
  final String manfaatSosial;

  Plasticut3RRecord({
    required this.id,
    required this.tanggal,
    required this.tanggalDisplay,
    required this.namaKegiatan,
    required this.lokasiKegiatan,
    required this.perusahaan,
    required this.penanggungJawab,
    required this.periodePelaksanaan,
    required this.isReduce,
    required this.isReuse,
    required this.isRecycle,
    required this.jenisSampah,
    required this.metodePemanfaatan,
    required this.hasilPemanfaatan,
    required this.manfaatLingkungan,
    required this.manfaatEkonomi,
    required this.manfaatSosial,
  });

  static List<Map<String, dynamic>> _parseListJson(dynamic raw) {
    try {
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is List) {
        return decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } catch (_) {}
    return [];
  }

  factory Plasticut3RRecord.fromJson(Map<String, dynamic> j) => Plasticut3RRecord(
        id: (j['id'] as num?)?.toInt() ?? 0,
        tanggal: j['tanggal']?.toString() ?? '',
        tanggalDisplay: j['tanggalDisplay']?.toString() ?? '',
        namaKegiatan: j['namaKegiatan']?.toString() ?? '-',
        lokasiKegiatan: j['lokasiKegiatan']?.toString() ?? '-',
        perusahaan: j['perusahaan']?.toString() ?? '-',
        penanggungJawab: j['penanggungJawab']?.toString() ?? '-',
        periodePelaksanaan: j['periodePelaksanaan']?.toString() ?? '-',
        isReduce: j['isReduce'] == true,
        isReuse: j['isReuse'] == true,
        isRecycle: j['isRecycle'] == true,
        jenisSampah: _parseListJson(j['jenisSampahJson']),
        metodePemanfaatan: j['metodePemanfaatan']?.toString() ?? '',
        hasilPemanfaatan: _parseListJson(j['hasilPemanfaatanJson']),
        manfaatLingkungan: j['manfaatLingkungan']?.toString() ?? '',
        manfaatEkonomi: j['manfaatEkonomi']?.toString() ?? '',
        manfaatSosial: j['manfaatSosial']?.toString() ?? '',
      );
}

class PlasticutP2hGpm16Record {
  final int id;
  final String tanggalPemeriksaan;
  final String tanggalDisplay;
  final String namaOperator;
  final String lokasiArea;
  final String jamMulai;
  final String jamSelesai;
  final String foreman;
  final String shift;
  final List<Map<String, dynamic>> checklist;
  final List<Map<String, dynamic>> monitoring;
  final int totalBaik;
  final int totalTidak;
  final String statusKelayakan;
  final String catatanRekap;
  final String fotoBuktiPath;

  PlasticutP2hGpm16Record({
    required this.id,
    required this.tanggalPemeriksaan,
    required this.tanggalDisplay,
    required this.namaOperator,
    required this.lokasiArea,
    required this.jamMulai,
    required this.jamSelesai,
    required this.foreman,
    required this.shift,
    required this.checklist,
    required this.monitoring,
    required this.totalBaik,
    required this.totalTidak,
    required this.statusKelayakan,
    required this.catatanRekap,
    this.fotoBuktiPath = '',
  });

  factory PlasticutP2hGpm16Record.fromJson(Map<String, dynamic> j) => PlasticutP2hGpm16Record(
        id: (j['id'] as num?)?.toInt() ?? 0,
        tanggalPemeriksaan: j['tanggalPemeriksaan']?.toString() ?? '',
        tanggalDisplay: j['tanggalDisplay']?.toString() ?? '',
        namaOperator: j['namaOperator']?.toString() ?? '-',
        lokasiArea: j['lokasiArea']?.toString() ?? '-',
        jamMulai: j['jamMulai']?.toString() ?? '',
        jamSelesai: j['jamSelesai']?.toString() ?? '',
        foreman: j['foreman']?.toString() ?? '',
        shift: j['shift']?.toString() ?? '',
        checklist: Plasticut3RRecord._parseListJson(j['checklistJson']),
        monitoring: Plasticut3RRecord._parseListJson(j['monitoringJson']),
        totalBaik: (j['totalBaik'] as num?)?.toInt() ?? 0,
        totalTidak: (j['totalTidak'] as num?)?.toInt() ?? 0,
        statusKelayakan: j['statusKelayakan']?.toString() ?? 'LAYAK',
        catatanRekap: j['catatanRekap']?.toString() ?? '',
        fotoBuktiPath: j['fotoBuktiPath']?.toString() ?? '',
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

  static Future<Map<String, dynamic>> updateLaporan(int id, Map<String, dynamic> payload) async {
    try {
      final resp = await ApiService().dio.put('/plasticut/laporan/$id', data: payload);
      return _asMap(resp.data);
    } catch (e) {
      return {'status': false, 'message': 'Gagal memperbarui laporan: $e'};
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

  static Future<Map<String, dynamic>> updateLogBok(int id, Map<String, dynamic> payload) async {
    try {
      final resp = await ApiService().dio.put('/plasticut/log-bok/$id', data: payload);
      return _asMap(resp.data);
    } catch (e) {
      return {'status': false, 'message': 'Gagal memperbarui Logbook: $e'};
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

  static Future<Map<String, dynamic>> updatePickup(int id, Map<String, dynamic> payload) async {
    try {
      final resp = await ApiService().dio.put('/plasticut/pickup/$id', data: payload);
      return _asMap(resp.data);
    } catch (e) {
      return {'status': false, 'message': 'Gagal memperbarui data pickup: $e'};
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

  static Future<Map<String, dynamic>> updatePirolisis(int id, Map<String, dynamic> payload) async {
    try {
      final resp = await ApiService().dio.put('/plasticut/pirolisis/$id', data: payload);
      return _asMap(resp.data);
    } catch (e) {
      return {'status': false, 'message': 'Gagal memperbarui data Pirolisis: $e'};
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

  static Future<List<Plasticut3RRecord>> fetch3R({int? month, int? year}) async {
    try {
      final resp = await ApiService().dio.get('/plasticut/3r', queryParameters: {
        if (month != null) 'month': month,
        if (year != null) 'year': year,
      });
      final map = _asMap(resp.data);
      return _asList(map['data']).map((e) => Plasticut3RRecord.fromJson(_asMap(e))).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<Map<String, dynamic>> submit3R(Map<String, dynamic> payload) async {
    try {
      final resp = await ApiService().dio.post('/plasticut/3r', data: payload);
      return _asMap(resp.data);
    } catch (e) {
      return {'status': false, 'message': 'Gagal menyimpan Form 3R: $e'};
    }
  }

  static Future<Map<String, dynamic>> update3R(int id, Map<String, dynamic> payload) async {
    try {
      final resp = await ApiService().dio.put('/plasticut/3r/$id', data: payload);
      return _asMap(resp.data);
    } catch (e) {
      return {'status': false, 'message': 'Gagal memperbarui Form 3R: $e'};
    }
  }

  static Future<bool> delete3R(int id) async {
    try {
      final resp = await ApiService().dio.delete('/plasticut/3r/$id');
      return _asMap(resp.data)['status'] == true;
    } catch (_) {
      return false;
    }
  }

  static Future<List<PlasticutP2hGpm16Record>> fetchP2hGpm16({int? month, int? year}) async {
    try {
      final resp = await ApiService().dio.get('/plasticut/p2h-gpm16', queryParameters: {
        if (month != null) 'month': month,
        if (year != null) 'year': year,
      });
      final map = _asMap(resp.data);
      return _asList(map['data']).map((e) => PlasticutP2hGpm16Record.fromJson(_asMap(e))).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<Map<String, dynamic>> submitP2hGpm16(Map<String, dynamic> payload) async {
    try {
      final resp = await ApiService().dio.post('/plasticut/p2h-gpm16', data: payload);
      return _asMap(resp.data);
    } catch (e) {
      return {'status': false, 'message': 'Gagal menyimpan P2H GPM 16: $e'};
    }
  }

  static Future<Map<String, dynamic>> updateP2hGpm16(int id, Map<String, dynamic> payload) async {
    try {
      final resp = await ApiService().dio.put('/plasticut/p2h-gpm16/$id', data: payload);
      return _asMap(resp.data);
    } catch (e) {
      return {'status': false, 'message': 'Gagal memperbarui P2H GPM 16: $e'};
    }
  }

  static Future<bool> deleteP2hGpm16(int id) async {
    try {
      final resp = await ApiService().dio.delete('/plasticut/p2h-gpm16/$id');
      return _asMap(resp.data)['status'] == true;
    } catch (_) {
      return false;
    }
  }
}
