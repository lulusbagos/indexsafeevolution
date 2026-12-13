import 'dart:convert';
import 'package:dio/dio.dart';
import 'api.dart';

class NurserySpeciesMaster {
  final int spesiesId;
  final String kodeSpesies;
  final String namaSpesies;
  final String namaLatin;
  final String kategori;
  final String satuan;

  NurserySpeciesMaster({
    required this.spesiesId,
    required this.kodeSpesies,
    required this.namaSpesies,
    required this.namaLatin,
    required this.kategori,
    required this.satuan,
  });

  factory NurserySpeciesMaster.fromJson(Map<String, dynamic> j) => NurserySpeciesMaster(
        spesiesId: _toInt(j['spesiesId'] ?? j['spesies_id']),
        kodeSpesies: j['kodeSpesies']?.toString() ?? j['kode_spesies']?.toString() ?? '',
        namaSpesies: j['namaSpesies']?.toString() ?? j['nama_spesies']?.toString() ?? '',
        namaLatin: j['namaLatin']?.toString() ?? j['nama_latin']?.toString() ?? '',
        kategori: j['kategori']?.toString() ?? 'Pionir',
        satuan: j['satuan']?.toString() ?? 'Batang',
      );
}

class NurseryMaterialMaster {
  final int materialId;
  final String kodeMaterial;
  final String namaMaterial;
  final String kelas;
  final String satuan;

  NurseryMaterialMaster({
    required this.materialId,
    required this.kodeMaterial,
    required this.namaMaterial,
    required this.kelas,
    required this.satuan,
  });

  factory NurseryMaterialMaster.fromJson(Map<String, dynamic> j) => NurseryMaterialMaster(
        materialId: _toInt(j['materialId'] ?? j['material_id']),
        kodeMaterial: j['kodeMaterial']?.toString() ?? j['kode_material']?.toString() ?? '',
        namaMaterial: j['namaMaterial']?.toString() ?? j['nama_material']?.toString() ?? '',
        kelas: j['kelas']?.toString() ?? 'Pupuk',
        satuan: j['satuan']?.toString() ?? 'Kg',
      );
}

class NurseryLocationMaster {
  final int lokasiId;
  final int? pitId;
  final String kodePit;
  final String area;
  final String subArea;
  final String blok;
  final double luasStlHa;
  final String statusArea;

  NurseryLocationMaster({
    required this.lokasiId,
    this.pitId,
    required this.kodePit,
    required this.area,
    required this.subArea,
    required this.blok,
    required this.luasStlHa,
    required this.statusArea,
  });

  String get displayLabel {
    final parts = [if (kodePit.isNotEmpty) kodePit, area, if (subArea.isNotEmpty) subArea, if (blok.isNotEmpty) blok];
    return parts.join(' • ');
  }

  factory NurseryLocationMaster.fromJson(Map<String, dynamic> j) => NurseryLocationMaster(
        lokasiId: _toInt(j['lokasiId'] ?? j['lokasi_id']),
        pitId: j['pitId'] != null ? _toInt(j['pitId']) : (j['pit_id'] != null ? _toInt(j['pit_id']) : null),
        kodePit: j['kodePit']?.toString() ?? j['kode_pit']?.toString() ?? '',
        area: j['area']?.toString() ?? '',
        subArea: j['subArea']?.toString() ?? j['sub_area']?.toString() ?? '',
        blok: j['blok']?.toString() ?? '',
        luasStlHa: _toDouble(j['luasStlHa'] ?? j['luas_stl_ha']),
        statusArea: j['statusArea']?.toString() ?? j['status_area']?.toString() ?? '',
      );
}

class NurseryIdName {
  final int id;
  final String kode;
  final String nama;
  final String extra;

  NurseryIdName({required this.id, required this.kode, required this.nama, this.extra = ''});

  factory NurseryIdName.fromJson(Map<String, dynamic> j, String idKey, String codeKey, String nameKey, [String extraKey = '']) =>
      NurseryIdName(
        id: _toInt(j[idKey]),
        kode: j[codeKey]?.toString() ?? '',
        nama: j[nameKey]?.toString() ?? '',
        extra: extraKey.isNotEmpty ? (j[extraKey]?.toString() ?? '') : '',
      );
}

class NurseryMasterBundle {
  final List<NurserySpeciesMaster> species;
  final List<NurseryMaterialMaster> materials;
  final List<NurseryIdName> pits;
  final List<NurseryLocationMaster> locations;
  final List<NurseryIdName> contractors;
  final List<NurseryIdName> jobTypes;
  final List<NurseryIdName> txTypes;
  final bool fromFallback;

  NurseryMasterBundle({
    required this.species,
    required this.materials,
    required this.pits,
    required this.locations,
    required this.contractors,
    required this.jobTypes,
    required this.txTypes,
    this.fromFallback = false,
  });

  factory NurseryMasterBundle.fromJson(Map<String, dynamic> j) => NurseryMasterBundle(
        species: _asList(j['species']).map((e) => NurserySpeciesMaster.fromJson(_asMap(e))).toList(),
        materials: _asList(j['materials']).map((e) => NurseryMaterialMaster.fromJson(_asMap(e))).toList(),
        pits: _asList(j['pits']).map((e) => NurseryIdName.fromJson(_asMap(e), 'pitId', 'kodePit', 'namaPit')).toList(),
        locations: _asList(j['locations']).map((e) => NurseryLocationMaster.fromJson(_asMap(e))).toList(),
        contractors: _asList(j['contractors']).map((e) => NurseryIdName.fromJson(_asMap(e), 'pelaksanaId', 'kodePelaksana', 'namaPelaksana', 'tipe')).toList(),
        jobTypes: _asList(j['jobTypes']).map((e) => NurseryIdName.fromJson(_asMap(e), 'pekerjaanId', 'kodePekerjaan', 'namaPekerjaan', 'tahap')).toList(),
        txTypes: _asList(j['txTypes']).map((e) => NurseryIdName.fromJson(_asMap(e), 'jenisTxId', 'kodeTx', 'namaTx', 'arah')).toList(),
      );

  static NurseryMasterBundle defaultFallback() => NurseryMasterBundle(
        fromFallback: true,
        species: [
          NurserySpeciesMaster(spesiesId: 1, kodeSpesies: 'SP-SGNL', namaSpesies: 'Sengon Laut', namaLatin: 'Paraserianthes falcataria', kategori: 'Pionir', satuan: 'Batang'),
          NurserySpeciesMaster(spesiesId: 2, kodeSpesies: 'SP-SGNB', namaSpesies: 'Sengon Buto', namaLatin: 'Enterolobium cyclocarpum', kategori: 'Pionir', satuan: 'Batang'),
          NurserySpeciesMaster(spesiesId: 3, kodeSpesies: 'SP-TRMB', namaSpesies: 'Trambesi', namaLatin: 'Samanea saman', kategori: 'Pionir', satuan: 'Batang'),
          NurserySpeciesMaster(spesiesId: 4, kodeSpesies: 'SP-TURI', namaSpesies: 'Turi', namaLatin: 'Sesbania grandiflora', kategori: 'Pionir', satuan: 'Batang'),
          NurserySpeciesMaster(spesiesId: 5, kodeSpesies: 'SP-JOHR', namaSpesies: 'Johar', namaLatin: 'Cassia siamea', kategori: 'Pionir', satuan: 'Batang'),
          NurserySpeciesMaster(spesiesId: 6, kodeSpesies: 'SP-KTPG', namaSpesies: 'Ketapang', namaLatin: 'Terminalia catappa', kategori: 'Pionir', satuan: 'Batang'),
          NurserySpeciesMaster(spesiesId: 7, kodeSpesies: 'SP-WARU', namaSpesies: 'Waru', namaLatin: 'Hibiscus tiliaceus', kategori: 'Pionir', satuan: 'Batang'),
          NurserySpeciesMaster(spesiesId: 8, kodeSpesies: 'SP-JABN', namaSpesies: 'Jabon', namaLatin: 'Anthocephalus cadamba', kategori: 'Pionir', satuan: 'Batang'),
          NurserySpeciesMaster(spesiesId: 9, kodeSpesies: 'SP-BLSA', namaSpesies: 'Balsa', namaLatin: 'Ochroma pyramidale', kategori: 'Pionir', satuan: 'Batang'),
          NurserySpeciesMaster(spesiesId: 17, kodeSpesies: 'SP-SNGK', namaSpesies: 'Sungkai', namaLatin: 'Peronema canescens', kategori: 'Primer', satuan: 'Batang'),
          NurserySpeciesMaster(spesiesId: 18, kodeSpesies: 'SP-MHNI', namaSpesies: 'Mahoni', namaLatin: 'Swietenia macrophylla', kategori: 'Primer', satuan: 'Batang'),
          NurserySpeciesMaster(spesiesId: 19, kodeSpesies: 'SP-GHRU', namaSpesies: 'Gaharu', namaLatin: 'Aquilaria malaccensis', kategori: 'Primer', satuan: 'Batang'),
          NurserySpeciesMaster(spesiesId: 23, kodeSpesies: 'SP-MNGG', namaSpesies: 'Mangga', namaLatin: 'Mangifera indica', kategori: 'Fruits', satuan: 'Batang'),
        ],
        materials: [
          NurseryMaterialMaster(materialId: 1, kodeMaterial: 'MAT-KMPS', namaMaterial: 'Kompos Curah (Bokashi)', kelas: 'Pupuk', satuan: 'Kg'),
          NurseryMaterialMaster(materialId: 2, kodeMaterial: 'MAT-DOLM', namaMaterial: 'Kapur Dolomite', kelas: 'Pupuk', satuan: 'Kg'),
          NurseryMaterialMaster(materialId: 3, kodeMaterial: 'MAT-NPK', namaMaterial: 'Pupuk NPK', kelas: 'Pupuk', satuan: 'Kg'),
          NurseryMaterialMaster(materialId: 4, kodeMaterial: 'MAT-TSP', namaMaterial: 'Pupuk TSP', kelas: 'Pupuk', satuan: 'Kg'),
          NurseryMaterialMaster(materialId: 5, kodeMaterial: 'MAT-RP', namaMaterial: 'Pupuk Rock Phosphate (RP)', kelas: 'Pupuk', satuan: 'Kg'),
          NurseryMaterialMaster(materialId: 6, kodeMaterial: 'MAT-AJIR', namaMaterial: 'Ajir Bambu / Kayu', kelas: 'Media', satuan: 'Batang'),
          NurseryMaterialMaster(materialId: 7, kodeMaterial: 'MAT-POLY', namaMaterial: 'Polybag Pembibitan', kelas: 'Media', satuan: 'Lembar'),
        ],
        pits: [
          NurseryIdName(id: 1, kode: 'T2', nama: 'Pit T2'),
          NurseryIdName(id: 2, kode: 'T3', nama: 'Pit T3'),
          NurseryIdName(id: 3, kode: 'T4', nama: 'Pit T4'),
          NurseryIdName(id: 4, kode: 'T6', nama: 'Pit T6'),
          NurseryIdName(id: 5, kode: 'NON-PIT', nama: 'Non-Pit / Camp & Office'),
        ],
        locations: [
          NurseryLocationMaster(lokasiId: 1, pitId: 1, kodePit: 'T2', area: 'In Pit Dump T2', subArea: 'IPDT2 tahap 1', blok: 'R15', luasStlHa: 1.76, statusArea: 'PPKH'),
          NurseryLocationMaster(lokasiId: 2, pitId: 3, kodePit: 'T4', area: '- Waste Dump 08', subArea: 'WD8 RL 230', blok: 'W06', luasStlHa: 3.88, statusArea: 'PPKH'),
          NurseryLocationMaster(lokasiId: 3, pitId: 4, kodePit: 'T6', area: '- Waste Dump 09', subArea: 'Gemoy RL 220', blok: 'C13', luasStlHa: 1.44, statusArea: 'PPKH'),
          NurseryLocationMaster(lokasiId: 4, pitId: 1, kodePit: 'T2', area: '- Waste Dump 03', subArea: 'WD3C RL 210-230', blok: 'C1', luasStlHa: 1.70, statusArea: 'APL'),
        ],
        contractors: [
          NurseryIdName(id: 1, kode: 'ATAM', nama: 'PT. ATAM', extra: 'Kontraktor'),
          NurseryIdName(id: 2, kode: 'IPM', nama: 'Nursery IPM', extra: 'Internal'),
          NurseryIdName(id: 3, kode: 'KPP', nama: 'PT. KPP', extra: 'Kontraktor'),
          NurseryIdName(id: 4, kode: 'UDU', nama: 'PT. UDU', extra: 'Kontraktor'),
        ],
        jobTypes: [
          NurseryIdName(id: 1, kode: 'PKJ-PIONIR', nama: 'Pioneer (Penanaman Pionir)', extra: 'P0'),
          NurseryIdName(id: 2, kode: 'PKJ-PRIMER', nama: 'Primer (Penanaman Primer / Pengayaan)', extra: 'P0'),
          NurseryIdName(id: 3, kode: 'PKJ-LCC', nama: 'Penebaran Covercrop (LCC)', extra: 'P0'),
          NurseryIdName(id: 6, kode: 'PKJ-P1-SULAM', nama: 'Penyulaman (P1)', extra: 'P1'),
          NurseryIdName(id: 7, kode: 'PKJ-P1-SIANG', nama: 'Penyiangan / Pendangiran (P1)', extra: 'P1'),
          NurseryIdName(id: 8, kode: 'PKJ-P1-PUPUK', nama: 'Pemupukan Lanjutan (P1)', extra: 'P1'),
          NurseryIdName(id: 9, kode: 'PKJ-P2-MAINT', nama: 'Pemeliharaan Lanjutan (P2)', extra: 'P2'),
        ],
        txTypes: [
          NurseryIdName(id: 1, kode: 'TX-PROD', nama: 'Produksi / Penyapihan Bibit Baru', extra: 'IN'),
          NurseryIdName(id: 2, kode: 'TX-KELUAR-REK', nama: 'Bibit Keluar - Reklamasi Tambang', extra: 'OUT'),
          NurseryIdName(id: 3, kode: 'TX-KELUAR-NON', nama: 'Bibit Keluar - Distribusi Non-Reklamasi / CSR', extra: 'OUT'),
          NurseryIdName(id: 4, kode: 'TX-MATI', nama: 'Bibit Mati / Afkir', extra: 'DEAD'),
          NurseryIdName(id: 5, kode: 'TX-OPNAME', nama: 'Sensus / Stock Opname Bulanan', extra: 'OPNAME'),
        ],
      );
}

class NurseryRequestItemDetail {
  final int reqDetailId;
  final String jenisAset;
  final String itemName;
  final double jumlahDiminta;
  final double? jumlahAktual;
  final String satuan;
  final String catatanRevisi;

  NurseryRequestItemDetail({
    required this.reqDetailId,
    required this.jenisAset,
    required this.itemName,
    required this.jumlahDiminta,
    this.jumlahAktual,
    required this.satuan,
    this.catatanRevisi = '',
  });

  factory NurseryRequestItemDetail.fromJson(Map<String, dynamic> j) => NurseryRequestItemDetail(
        reqDetailId: _toInt(j['reqDetailId']),
        jenisAset: j['jenisAset']?.toString() ?? '',
        itemName: j['itemName']?.toString() ?? 'Item',
        jumlahDiminta: _toDouble(j['jumlahDiminta']),
        jumlahAktual: j['jumlahAktual'] != null ? _toDouble(j['jumlahAktual']) : null,
        satuan: j['satuan']?.toString() ?? '',
        catatanRevisi: j['catatanRevisi']?.toString() ?? '',
      );
}

class NurseryDelegationLogItem {
  final String role;
  final String from;
  final String to;
  final String by;
  final String reason;
  final String at;

  NurseryDelegationLogItem({
    required this.role,
    required this.from,
    required this.to,
    required this.by,
    required this.reason,
    required this.at,
  });

  factory NurseryDelegationLogItem.fromJson(Map<String, dynamic> j) => NurseryDelegationLogItem(
        role: j['role']?.toString() ?? '',
        from: j['from']?.toString() ?? '',
        to: j['to']?.toString() ?? '',
        by: j['by']?.toString() ?? '',
        reason: j['reason']?.toString() ?? '',
        at: j['at']?.toString() ?? '',
      );
}

class NurserySubmissionRecord {
  final int recordId;
  final String id;
  final String modul;
  final String tanggal;
  final String lokasi;
  final String ringkasan;
  final String status;
  final String pelaksana;
  final String spvNik;
  final String spvNama;
  final String approvedBy;
  final String approvedSuptBy;
  final String approvedMgrBy;
  final String team;
  final String aktivitasTambahan;
  final String kategoriTx;
  final String detailTx;
  final String jenisItem;
  final String aktivitasJson;
  final String fotoDokumentasiJson;
  final String createdByNik;
  final String createdByNama;
  final String createdAtStr;
  final String approvedAt;
  final String catatanApproval;
  final String picLapanganNik;
  final String picLapanganNama;
  final String assignedAt;
  final String fotoSerahTerima;
  final String catatanLapangan;
  final String confirmedByNik;
  final String confirmedByNama;
  final String confirmedAt;
  final String cancelledByNama;
  final String cancelledAt;
  final String catatanCancel;
  final List<NurseryDelegationLogItem> delegationLog;
  final List<NurseryRequestItemDetail> details;

  NurserySubmissionRecord({
    this.recordId = 0,
    required this.id,
    required this.modul,
    required this.tanggal,
    required this.lokasi,
    required this.ringkasan,
    required this.status,
    required this.pelaksana,
    this.spvNik = '',
    this.spvNama = '',
    this.approvedBy = '',
    this.approvedSuptBy = '',
    this.approvedMgrBy = '',
    this.team = '',
    this.aktivitasTambahan = '',
    this.kategoriTx = '',
    this.detailTx = '',
    this.jenisItem = '',
    this.aktivitasJson = '',
    this.fotoDokumentasiJson = '',
    this.createdByNik = '',
    this.createdByNama = '',
    this.createdAtStr = '',
    this.approvedAt = '',
    this.catatanApproval = '',
    this.picLapanganNik = '',
    this.picLapanganNama = '',
    this.assignedAt = '',
    this.fotoSerahTerima = '',
    this.catatanLapangan = '',
    this.confirmedByNik = '',
    this.confirmedByNama = '',
    this.confirmedAt = '',
    this.cancelledByNama = '',
    this.cancelledAt = '',
    this.catatanCancel = '',
    this.delegationLog = const [],
    this.details = const [],
  });

  factory NurserySubmissionRecord.fromJson(Map<String, dynamic> j) {
    List<NurseryDelegationLogItem> logs = [];
    final rawLog = j['delegationLog'];
    if (rawLog is String && rawLog.trim().startsWith('[')) {
      try {
        final decoded = jsonDecode(rawLog);
        if (decoded is List) {
          logs = decoded.map((e) => NurseryDelegationLogItem.fromJson(_asMap(e))).toList();
        }
      } catch (_) {}
    } else if (rawLog is List) {
      logs = rawLog.map((e) => NurseryDelegationLogItem.fromJson(_asMap(e))).toList();
    }

    return NurserySubmissionRecord(
      recordId: _toInt(j['recordId']),
      id: j['id']?.toString() ?? '',
      modul: j['modul']?.toString() ?? '',
      tanggal: j['tanggal']?.toString() ?? '-',
      lokasi: j['lokasi']?.toString() ?? '-',
      ringkasan: j['ringkasan']?.toString() ?? '-',
      status: j['status']?.toString() ?? 'Pending SPV',
      pelaksana: j['pelaksana']?.toString() ?? '-',
      spvNik: j['spvNik']?.toString() ?? '',
      spvNama: j['spvNama']?.toString() ?? '',
      approvedBy: j['approvedBy']?.toString() ?? '',
      approvedSuptBy: j['approvedSuptBy']?.toString() ?? '',
      approvedMgrBy: j['approvedMgrBy']?.toString() ?? '',
      team: j['team']?.toString() ?? '',
      aktivitasTambahan: j['aktivitasTambahan']?.toString() ?? '',
      kategoriTx: j['kategoriTx']?.toString() ?? '',
      detailTx: j['detailTx']?.toString() ?? '',
      jenisItem: j['jenisItem']?.toString() ?? '',
      aktivitasJson: j['aktivitasJson']?.toString() ?? '',
      fotoDokumentasiJson: j['fotoDokumentasiJson']?.toString() ?? '',
      createdByNik: j['createdByNik']?.toString() ?? '',
      createdByNama: j['createdByNama']?.toString() ?? '',
      createdAtStr: j['createdAtStr']?.toString() ?? '',
      approvedAt: j['approvedAt']?.toString() ?? '',
      catatanApproval: j['catatanApproval']?.toString() ?? '',
      picLapanganNik: j['picLapanganNik']?.toString() ?? '',
      picLapanganNama: j['picLapanganNama']?.toString() ?? '',
      assignedAt: j['assignedAt']?.toString() ?? '',
      fotoSerahTerima: j['fotoSerahTerima']?.toString() ?? '',
      catatanLapangan: j['catatanLapangan']?.toString() ?? '',
      confirmedByNik: j['confirmedByNik']?.toString() ?? '',
      confirmedByNama: j['confirmedByNama']?.toString() ?? '',
      confirmedAt: j['confirmedAt']?.toString() ?? '',
      cancelledByNama: j['cancelledByNama']?.toString() ?? '',
      cancelledAt: j['cancelledAt']?.toString() ?? '',
      catatanCancel: j['catatanCancel']?.toString() ?? '',
      delegationLog: logs,
      details: _asList(j['details']).map((e) => NurseryRequestItemDetail.fromJson(_asMap(e))).toList(),
    );
  }
}

class NurseryCompanyOption {
  final int id;
  final String kode;
  final String nama;

  NurseryCompanyOption({required this.id, required this.kode, required this.nama});

  factory NurseryCompanyOption.fromJson(Map<String, dynamic> j) => NurseryCompanyOption(
        id: _toInt(j['id'] ?? j['Id']),
        kode: j['kode']?.toString() ?? j['Kode']?.toString() ?? '',
        nama: j['nama']?.toString() ?? j['Nama']?.toString() ?? j['namaPerusahaan']?.toString() ?? '',
      );
}

class NurseryEmployeeOption {
  final String nik;
  final String nama;
  final String jabatan;
  final String departemen;
  final String perusahaan;
  final int companyId;

  NurseryEmployeeOption({
    required this.nik,
    required this.nama,
    required this.jabatan,
    required this.departemen,
    required this.perusahaan,
    this.companyId = 0,
  });

  factory NurseryEmployeeOption.fromJson(Map<String, dynamic> j) => NurseryEmployeeOption(
        nik: j['nik']?.toString() ?? '',
        nama: j['nama']?.toString() ?? '',
        jabatan: j['jabatan']?.toString() ?? '',
        departemen: j['departemen']?.toString() ?? '',
        perusahaan: j['perusahaan']?.toString() ?? '',
        companyId: _toInt(j['companyId']),
      );
}

Map<String, dynamic> _asMap(dynamic v) => v is Map<String, dynamic> ? v : (v is Map ? Map<String, dynamic>.from(v) : {});
List<dynamic> _asList(dynamic v) => v is List ? v : const [];
int _toInt(dynamic v, [int fb = 0]) => v is int ? v : int.tryParse(v?.toString() ?? '') ?? fb;
double _toDouble(dynamic v, [double fb = 0.0]) => v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '') ?? fb;

class NurseryService {
  static Future<NurseryMasterBundle> fetchMasters() async {
    try {
      final resp = await ApiService().dio.get('/nursery/masters');
      if (resp.data is Map && resp.data['status'] == true) {
        return NurseryMasterBundle.fromJson(_asMap(resp.data['data']));
      }
    } catch (_) {}
    return NurseryMasterBundle.defaultFallback();
  }

  static Future<List<NurseryCompanyOption>> fetchCompanies() async {
    try {
      final raw = await ApiService().getCompanies();
      final list = raw
          .map((e) => NurseryCompanyOption.fromJson(e))
          .where((c) => c.nama.isNotEmpty)
          .toList();
      if (list.isNotEmpty) return list;
    } catch (_) {}
    return [
      NurseryCompanyOption(id: 1, kode: 'IC', nama: 'PT. INDEXIM COALINDO'),
      NurseryCompanyOption(id: 2, kode: 'ATAM', nama: 'PT. ATAM'),
      NurseryCompanyOption(id: 3, kode: 'KPP', nama: 'PT. KPP'),
      NurseryCompanyOption(id: 4, kode: 'UDU', nama: 'PT. UDU'),
    ];
  }

  static Future<List<NurseryEmployeeOption>> searchEmployees(
    String query, {
    int? companyId,
    String? companyName,
    bool envOnly = false,
  }) async {
    try {
      final resp = await ApiService().dio.get(
        '/nursery/employees',
        queryParameters: {
          if (query.trim().isNotEmpty) 'query': query.trim(),
          if (companyId != null && companyId > 0) 'companyId': companyId,
          if (companyName != null && companyName.isNotEmpty) 'companyName': companyName,
          if (envOnly) 'envOnly': true,
          'limit': 50,
        },
      );
      final raw = resp.data is Map ? resp.data['data'] : resp.data;
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((e) => NurseryEmployeeOption.fromJson(Map<String, dynamic>.from(e)))
            .where((e) => e.nama.isNotEmpty)
            .toList();
      }
    } catch (_) {}
    return [];
  }

  static Future<List<NurserySubmissionRecord>> fetchRecentSubmissions({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    try {
      String fmt(DateTime d) =>
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final resp = await ApiService().dio.get(
        '/nursery/submissions',
        queryParameters: {
          if (startDate != null) 'startDate': fmt(startDate),
          if (endDate != null) 'endDate': fmt(endDate),
        },
      );
      if (resp.data is Map && resp.data['status'] == true) {
        return _asList(resp.data['data'])
            .map((e) => NurserySubmissionRecord.fromJson(_asMap(e)))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  static Future<Map<String, dynamic>> submitRevegetasi(Map<String, dynamic> payload) async {
    try {
      final resp = await ApiService().dio.post('/nursery/revegetasi', data: payload);
      return _asMap(resp.data);
    } on DioException catch (e) {
      final msg = e.response?.data is Map ? e.response?.data['message']?.toString() : e.message;
      throw Exception(msg ?? 'Gagal menyimpan laporan revegetasi');
    }
  }

  static Future<String?> uploadPhoto(String filePath, {String folder = 'revegetasi'}) async {
    try {
      final form = FormData.fromMap({
        'folder': folder,
        'foto': await MultipartFile.fromFile(filePath),
      });
      final resp = await ApiService().dio.post('/nursery/upload-photo', data: form);
      final map = _asMap(resp.data);
      return map['url']?.toString();
    } catch (_) {
      return null;
    }
  }

  static Future<String?> uploadFile(String filePath, {String folder = 'stl'}) async {
    try {
      final form = FormData.fromMap({
        'folder': folder,
        'file': await MultipartFile.fromFile(filePath),
      });
      final resp = await ApiService().dio.post('/nursery/upload-file', data: form);
      final map = _asMap(resp.data);
      return map['url']?.toString();
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>> submitStl(Map<String, dynamic> payload) async {
    try {
      final resp = await ApiService().dio.post('/nursery/stl', data: payload);
      return _asMap(resp.data);
    } on DioException catch (e) {
      final msg = e.response?.data is Map ? e.response?.data['message']?.toString() : e.message;
      throw Exception(msg ?? 'Gagal menyimpan data STL');
    }
  }

  static Future<Map<String, dynamic>> submitNurseryTx(Map<String, dynamic> payload) async {
    try {
      final resp = await ApiService().dio.post('/nursery/daily-tx', data: payload);
      return _asMap(resp.data);
    } on DioException catch (e) {
      final msg = e.response?.data is Map ? e.response?.data['message']?.toString() : e.message;
      throw Exception(msg ?? 'Gagal menyimpan transaksi nursery');
    }
  }

  static Future<Map<String, dynamic>> submitPermintaanBibit(Map<String, dynamic> payload) async {
    try {
      final resp = await ApiService().dio.post('/nursery/permintaan-bibit', data: payload);
      return _asMap(resp.data);
    } on DioException catch (e) {
      final msg = e.response?.data is Map ? e.response?.data['message']?.toString() : e.message;
      throw Exception(msg ?? 'Gagal mengajukan permintaan bibit');
    }
  }

  static Future<Map<String, dynamic>> approveSubmission({
    required String modul,
    required int recordId,
    required String documentNo,
    required String action,
    String? catatan,
    String? picLapanganNik,
    String? picLapanganNama,
  }) async {
    try {
      final resp = await ApiService().dio.post('/nursery/approve', data: {
        'modul': modul,
        'recordId': recordId,
        'documentNo': documentNo,
        'action': action,
        if (catatan != null && catatan.isNotEmpty) 'catatan': catatan,
        if (picLapanganNik != null && picLapanganNik.isNotEmpty) 'picLapanganNik': picLapanganNik,
        if (picLapanganNama != null && picLapanganNama.isNotEmpty) 'picLapanganNama': picLapanganNama,
      });
      return _asMap(resp.data);
    } on DioException catch (e) {
      final msg = e.response?.data is Map ? e.response?.data['message']?.toString() : e.message;
      throw Exception(msg ?? 'Gagal memproses approval');
    }
  }

  static Future<Map<String, dynamic>> updateSubmission({
    required String modul,
    required int recordId,
    String? catatan,
    bool submitDraft = false,
  }) async {
    try {
      final resp = await ApiService().dio.put(
        '/nursery/submission/${Uri.encodeComponent(modul)}/$recordId',
        data: {
          if (catatan != null) 'catatan': catatan,
          'submitDraft': submitDraft,
        },
      );
      return _asMap(resp.data);
    } catch (e) {
      return {'status': false, 'message': 'Gagal memperbarui data: $e'};
    }
  }

  static Future<bool> deleteSubmission(String modul, int recordId) async {
    try {
      final resp = await ApiService().dio.delete('/nursery/submission/${Uri.encodeComponent(modul)}/$recordId');
      final map = _asMap(resp.data);
      return map['status'] == true;
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, dynamic>> delegatePermintaan({
    required int recordId,
    required String role, // 'SPV' or 'FIELD'
    required String targetNik,
    required String targetNama,
    String? reason,
  }) async {
    try {
      final resp = await ApiService().dio.post('/nursery/delegate', data: {
        'recordId': recordId,
        'role': role,
        'targetNik': targetNik,
        'targetNama': targetNama,
        if (reason != null && reason.isNotEmpty) 'reason': reason,
      });
      return _asMap(resp.data);
    } on DioException catch (e) {
      final msg = e.response?.data is Map ? e.response?.data['message']?.toString() : e.message;
      throw Exception(msg ?? 'Gagal mengalihkan penugasan');
    }
  }

  static Future<Map<String, dynamic>> cancelPermintaan({
    required int recordId,
    String? reason,
  }) async {
    try {
      final resp = await ApiService().dio.post('/nursery/cancel', data: {
        'recordId': recordId,
        if (reason != null && reason.isNotEmpty) 'reason': reason,
      });
      return _asMap(resp.data);
    } on DioException catch (e) {
      final msg = e.response?.data is Map ? e.response?.data['message']?.toString() : e.message;
      throw Exception(msg ?? 'Gagal membatalkan pengajuan');
    }
  }

  static Future<Map<String, dynamic>> confirmFieldFulfillment({
    required int recordId,
    required String fotoPath,
    required List<Map<String, dynamic>> items,
    String? catatanLapangan,
  }) async {
    try {
      final formData = FormData.fromMap({
        'recordId': recordId.toString(),
        if (catatanLapangan != null && catatanLapangan.isNotEmpty) 'catatanLapangan': catatanLapangan,
        'itemsJson': jsonEncode(items),
        'foto_serah_terima': await MultipartFile.fromFile(fotoPath, filename: 'serah_terima_${DateTime.now().millisecondsSinceEpoch}.jpg'),
      });
      final resp = await ApiService().dio.post('/nursery/confirm-field', data: formData);
      return _asMap(resp.data);
    } on DioException catch (e) {
      final msg = e.response?.data is Map ? e.response?.data['message']?.toString() : e.message;
      throw Exception(msg ?? 'Gagal mengonfirmasi realisasi lapangan');
    }
  }
}
