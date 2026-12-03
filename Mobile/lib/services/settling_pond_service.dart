import 'package:dio/dio.dart';
import 'api.dart';

class SettlingPondDailyCheck {
  final int id;
  final String checkDate;
  final String shift;
  final String location;
  final String tanggulStatus;
  final String spillwayStatus;
  final String sedimenLevel;
  final String pompaDosingStatus;
  final String overallStatus;
  final double? waterElevation;
  final double? mudThicknessPct;
  final String? notes;
  final String createdBy;

  SettlingPondDailyCheck({
    required this.id,
    required this.checkDate,
    required this.shift,
    required this.location,
    required this.tanggulStatus,
    required this.spillwayStatus,
    required this.sedimenLevel,
    required this.pompaDosingStatus,
    required this.overallStatus,
    this.waterElevation,
    this.mudThicknessPct,
    this.notes,
    required this.createdBy,
  });

  factory SettlingPondDailyCheck.fromJson(Map<String, dynamic> json) {
    return SettlingPondDailyCheck(
      id: json['id'] is num ? (json['id'] as num).toInt() : 0,
      checkDate: (json['checkDate'] ?? '').toString(),
      shift: (json['shift'] ?? 'Shift 1').toString(),
      location: (json['location'] ?? '').toString(),
      tanggulStatus: (json['tanggulStatus'] ?? 'Aman').toString(),
      spillwayStatus: (json['spillwayStatus'] ?? 'Normal').toString(),
      sedimenLevel: (json['sedimenLevel'] ?? '< 50% (Aman)').toString(),
      pompaDosingStatus: (json['pompaDosingStatus'] ?? 'Siap / Normal').toString(),
      overallStatus: (json['overallStatus'] ?? 'AMAN').toString(),
      waterElevation: json['waterElevation'] is num ? (json['waterElevation'] as num).toDouble() : null,
      mudThicknessPct: json['mudThicknessPct'] is num ? (json['mudThicknessPct'] as num).toDouble() : null,
      notes: json['notes']?.toString(),
      createdBy: (json['createdBy'] ?? '').toString(),
    );
  }
}

class SettlingPondItem {
  final String location;
  final String status;
  final String? lastManualDate;
  final double? ph;
  final double? tss;
  final double? debitOutlet;
  final double? rainfall;
  final double? pemakaianCao;
  final double? stockCao;
  final double? stockNaoh;
  final double? stockAlum;
  final SettlingPondDailyCheck? latestCheck;

  SettlingPondItem({
    required this.location,
    required this.status,
    this.lastManualDate,
    this.ph,
    this.tss,
    this.debitOutlet,
    this.rainfall,
    this.pemakaianCao,
    this.stockCao,
    this.stockNaoh,
    this.stockAlum,
    this.latestCheck,
  });

  factory SettlingPondItem.fromJson(Map<String, dynamic> json) {
    final lc = json['latestCheck'] as Map<String, dynamic>?;
    return SettlingPondItem(
      location: (json['location'] ?? '').toString(),
      status: (json['status'] ?? 'AMAN').toString(),
      lastManualDate: json['lastManualDate']?.toString(),
      ph: json['ph'] is num ? (json['ph'] as num).toDouble() : null,
      tss: json['tss'] is num ? (json['tss'] as num).toDouble() : null,
      debitOutlet: json['debitOutlet'] is num ? (json['debitOutlet'] as num).toDouble() : null,
      rainfall: json['rainfall'] is num ? (json['rainfall'] as num).toDouble() : null,
      pemakaianCao: json['pemakaianCao'] is num ? (json['pemakaianCao'] as num).toDouble() : null,
      stockCao: json['stockCao'] is num ? (json['stockCao'] as num).toDouble() : null,
      stockNaoh: json['stockNaoh'] is num ? (json['stockNaoh'] as num).toDouble() : null,
      stockAlum: json['stockAlum'] is num ? (json['stockAlum'] as num).toDouble() : null,
      latestCheck: lc != null ? SettlingPondDailyCheck.fromJson(lc) : null,
    );
  }
}

class SettlingPondDashboardData {
  final int totalPonds;
  final int amanCount;
  final int attentionCount;
  final double? liveMud;
  final String? liveMudTime;
  final double? liveWaterLevel;
  final List<String> locations;
  final List<SettlingPondItem> ponds;
  final List<SettlingPondDailyCheck> dailyChecks;

  SettlingPondDashboardData({
    required this.totalPonds,
    required this.amanCount,
    required this.attentionCount,
    this.liveMud,
    this.liveMudTime,
    this.liveWaterLevel,
    required this.locations,
    required this.ponds,
    required this.dailyChecks,
  });

  factory SettlingPondDashboardData.fromJson(Map<String, dynamic> json) {
    final sum = json['summary'] as Map<String, dynamic>? ?? {};
    return SettlingPondDashboardData(
      totalPonds: (sum['totalPonds'] is num) ? (sum['totalPonds'] as num).toInt() : 0,
      amanCount: (sum['amanCount'] is num) ? (sum['amanCount'] as num).toInt() : 0,
      attentionCount: (sum['attentionCount'] is num) ? (sum['attentionCount'] as num).toInt() : 0,
      liveMud: sum['liveMud'] is num ? (sum['liveMud'] as num).toDouble() : null,
      liveMudTime: sum['liveMudTime']?.toString(),
      liveWaterLevel: sum['liveWaterLevel'] is num ? (sum['liveWaterLevel'] as num).toDouble() : null,
      locations: (json['locations'] as List? ?? []).map((e) => e.toString()).toList(),
      ponds: (json['ponds'] as List? ?? [])
          .whereType<Map>()
          .map((e) => SettlingPondItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      dailyChecks: (json['dailyChecks'] as List? ?? [])
          .whereType<Map>()
          .map((e) => SettlingPondDailyCheck.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class SettlingPondService {
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );

  Future<SettlingPondDashboardData> getDashboard({String? location, int limit = 30}) async {
    final baseUrl = ApiService().baseUrl;
    final resp = await _dio.get(
      '$baseUrl/api/settling-pond/dashboard',
      queryParameters: {
        if (location != null && location.isNotEmpty && location != 'Semua') 'location': location,
        'limit': limit,
      },
    );
    final body = resp.data;
    if (body is Map<String, dynamic> && body['status'] == true) {
      return SettlingPondDashboardData.fromJson(body);
    }
    throw Exception(body is Map ? (body['message'] ?? 'Gagal memuat data Settling Pond') : 'Respons tidak valid');
  }

  Future<void> submitDailyCheck({
    required String checkDate,
    required String shift,
    required String location,
    required String tanggulStatus,
    required String spillwayStatus,
    required String sedimenLevel,
    required String pompaDosingStatus,
    double? waterElevation,
    double? mudThicknessPct,
    String? notes,
    String? createdBy,
  }) async {
    final baseUrl = ApiService().baseUrl;
    final resp = await _dio.post(
      '$baseUrl/api/settling-pond/daily-check',
      data: {
        'checkDate': checkDate,
        'shift': shift,
        'location': location,
        'tanggulStatus': tanggulStatus,
        'spillwayStatus': spillwayStatus,
        'sedimenLevel': sedimenLevel,
        'pompaDosingStatus': pompaDosingStatus,
        'waterElevation': waterElevation,
        'mudThicknessPct': mudThicknessPct,
        'notes': notes,
        'createdBy': createdBy,
      },
    );
    final body = resp.data;
    if (body is! Map || body['status'] != true) {
      throw Exception(body is Map ? (body['message'] ?? 'Gagal menyimpan daily check') : 'Gagal menyimpan daily check');
    }
  }
}
