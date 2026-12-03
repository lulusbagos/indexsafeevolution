import 'package:dio/dio.dart';
import 'api.dart';

class SparingTrendPoint {
  final String time;
  final double value;

  SparingTrendPoint({required this.time, required this.value});

  factory SparingTrendPoint.fromJson(Map<String, dynamic> json) {
    return SparingTrendPoint(
      time: (json['time'] ?? '').toString(),
      value: (json['value'] is num) ? (json['value'] as num).toDouble() : 0.0,
    );
  }
}

class SparingDeviceReading {
  final String uid;
  final String name;
  final String location;
  final bool isActive;
  final double? ph;
  final double? tss;
  final double? cod;
  final double? nh3n;
  final double? debit;
  final double? temp;
  final String? receivedAt;

  SparingDeviceReading({
    required this.uid,
    required this.name,
    required this.location,
    required this.isActive,
    this.ph,
    this.tss,
    this.cod,
    this.nh3n,
    this.debit,
    this.temp,
    this.receivedAt,
  });

  factory SparingDeviceReading.fromJson(Map<String, dynamic> json) {
    final latest = json['latest'] as Map<String, dynamic>?;
    return SparingDeviceReading(
      uid: (json['uid'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      location: (json['location'] ?? '-').toString(),
      isActive: json['isActive'] == true,
      ph: latest?['ph'] is num ? (latest!['ph'] as num).toDouble() : null,
      tss: latest?['tss'] is num ? (latest!['tss'] as num).toDouble() : null,
      cod: latest?['cod'] is num ? (latest!['cod'] as num).toDouble() : null,
      nh3n: latest?['nh3n'] is num ? (latest!['nh3n'] as num).toDouble() : null,
      debit: latest?['debit'] is num ? (latest!['debit'] as num).toDouble() : null,
      temp: latest?['temp'] is num ? (latest!['temp'] as num).toDouble() : null,
      receivedAt: latest?['receivedAt']?.toString(),
    );
  }
}

class SparingMetricComparison {
  final double? manual;
  final double? sensor;
  final double? deviation;
  final double? deviationPct;

  SparingMetricComparison({
    this.manual,
    this.sensor,
    this.deviation,
    this.deviationPct,
  });

  factory SparingMetricComparison.fromJson(Map<String, dynamic>? json) {
    if (json == null) return SparingMetricComparison();
    return SparingMetricComparison(
      manual: json['manual'] is num ? (json['manual'] as num).toDouble() : null,
      sensor: json['sensor'] is num ? (json['sensor'] as num).toDouble() : null,
      deviation: json['deviation'] is num ? (json['deviation'] as num).toDouble() : null,
      deviationPct: json['deviationPct'] is num ? (json['deviationPct'] as num).toDouble() : null,
    );
  }
}

class SparingManualEntry {
  final int id;
  final String date;
  final String location;
  final double? ph;
  final double? tss;
  final double? debitOutlet;
  final double? rainfall;
  final double? pemakaianCao;
  final double? stockCao;
  final double? stockNaoh;
  final double? stockAl2so43;
  final String? remarks;
  final String createdBy;
  final double? deviationPh;
  final double? deviationTss;
  final double? deviationDebit;

  SparingManualEntry({
    required this.id,
    required this.date,
    required this.location,
    this.ph,
    this.tss,
    this.debitOutlet,
    this.rainfall,
    this.pemakaianCao,
    this.stockCao,
    this.stockNaoh,
    this.stockAl2so43,
    this.remarks,
    required this.createdBy,
    this.deviationPh,
    this.deviationTss,
    this.deviationDebit,
  });

  factory SparingManualEntry.fromJson(Map<String, dynamic> json) {
    return SparingManualEntry(
      id: (json['id'] is num) ? (json['id'] as num).toInt() : 0,
      date: (json['date'] ?? '').toString(),
      location: (json['location'] ?? '').toString(),
      ph: json['ph'] is num ? (json['ph'] as num).toDouble() : null,
      tss: json['tss'] is num ? (json['tss'] as num).toDouble() : null,
      debitOutlet: json['debitOutlet'] is num ? (json['debitOutlet'] as num).toDouble() : null,
      rainfall: json['rainfall'] is num ? (json['rainfall'] as num).toDouble() : null,
      pemakaianCao: json['pemakaianCao'] is num ? (json['pemakaianCao'] as num).toDouble() : null,
      stockCao: json['stockCao'] is num ? (json['stockCao'] as num).toDouble() : null,
      stockNaoh: json['stockNaoh'] is num ? (json['stockNaoh'] as num).toDouble() : null,
      stockAl2so43: json['stockAl2so43'] is num ? (json['stockAl2so43'] as num).toDouble() : null,
      remarks: json['remarks']?.toString(),
      createdBy: (json['createdBy'] ?? '').toString(),
      deviationPh: json['deviationPh'] is num ? (json['deviationPh'] as num).toDouble() : null,
      deviationTss: json['deviationTss'] is num ? (json['deviationTss'] as num).toDouble() : null,
      deviationDebit: json['deviationDebit'] is num ? (json['deviationDebit'] as num).toDouble() : null,
    );
  }
}

class SparingDashboardData {
  final double? phValue;
  final double? phTemp;
  final String? phTime;
  final double? tssValue;
  final double? tssTemp;
  final String? tssTime;
  final double? flowRate;
  final double? flowTemp;
  final double? waterLevel;
  final double? cumulativeFlow;
  final String? flowTime;
  final double? mudValue;
  final String? mudTime;

  final List<SparingTrendPoint> phTrend;
  final List<SparingTrendPoint> tssTrend;
  final List<SparingTrendPoint> flowTrend;
  final List<SparingTrendPoint> mudTrend;

  final List<SparingDeviceReading> sparingDevices;
  final List<String> locations;

  final String? comparisonDate;
  final String? comparisonLocation;
  final String? comparisonCreatedBy;
  final SparingMetricComparison? comparisonPh;
  final SparingMetricComparison? comparisonTss;
  final SparingMetricComparison? comparisonDebit;

  final List<SparingManualEntry> manualEntries;

  SparingDashboardData({
    this.phValue,
    this.phTemp,
    this.phTime,
    this.tssValue,
    this.tssTemp,
    this.tssTime,
    this.flowRate,
    this.flowTemp,
    this.waterLevel,
    this.cumulativeFlow,
    this.flowTime,
    this.mudValue,
    this.mudTime,
    required this.phTrend,
    required this.tssTrend,
    required this.flowTrend,
    required this.mudTrend,
    required this.sparingDevices,
    required this.locations,
    this.comparisonDate,
    this.comparisonLocation,
    this.comparisonCreatedBy,
    this.comparisonPh,
    this.comparisonTss,
    this.comparisonDebit,
    required this.manualEntries,
  });

  factory SparingDashboardData.fromJson(Map<String, dynamic> json) {
    final live = json['liveSensors'] as Map<String, dynamic>? ?? {};
    final ph = live['ph'] as Map<String, dynamic>?;
    final tss = live['tss'] as Map<String, dynamic>?;
    final flow = live['flow'] as Map<String, dynamic>?;
    final mud = live['mud'] as Map<String, dynamic>?;

    final trends = json['trends'] as Map<String, dynamic>? ?? {};
    List<SparingTrendPoint> parseTrend(String key) {
      final list = trends[key] as List? ?? [];
      return list
          .whereType<Map>()
          .map((e) => SparingTrendPoint.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }

    final comp = json['comparison'] as Map<String, dynamic>?;

    return SparingDashboardData(
      phValue: ph?['value'] is num ? (ph!['value'] as num).toDouble() : null,
      phTemp: ph?['temperature'] is num ? (ph!['temperature'] as num).toDouble() : null,
      phTime: ph?['timeReceived']?.toString(),
      tssValue: tss?['value'] is num ? (tss!['value'] as num).toDouble() : null,
      tssTemp: tss?['temperature'] is num ? (tss!['temperature'] as num).toDouble() : null,
      tssTime: tss?['timeReceived']?.toString(),
      flowRate: flow?['flowRate'] is num ? (flow!['flowRate'] as num).toDouble() : null,
      flowTemp: flow?['temperature'] is num ? (flow!['temperature'] as num).toDouble() : null,
      waterLevel: flow?['waterLevel'] is num ? (flow!['waterLevel'] as num).toDouble() : null,
      cumulativeFlow: flow?['cumulativeFlow'] is num ? (flow!['cumulativeFlow'] as num).toDouble() : null,
      flowTime: flow?['timeReceived']?.toString(),
      mudValue: mud?['value'] is num ? (mud!['value'] as num).toDouble() : null,
      mudTime: mud?['createdAt']?.toString(),
      phTrend: parseTrend('ph'),
      tssTrend: parseTrend('tss'),
      flowTrend: parseTrend('flow'),
      mudTrend: parseTrend('mud'),
      sparingDevices: (json['sparingDevices'] as List? ?? [])
          .whereType<Map>()
          .map((e) => SparingDeviceReading.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      locations: (json['locations'] as List? ?? []).map((e) => e.toString()).toList(),
      comparisonDate: comp?['manualDate']?.toString(),
      comparisonLocation: comp?['manualLocation']?.toString(),
      comparisonCreatedBy: comp?['createdBy']?.toString(),
      comparisonPh: comp != null ? SparingMetricComparison.fromJson(comp['ph'] as Map<String, dynamic>?) : null,
      comparisonTss: comp != null ? SparingMetricComparison.fromJson(comp['tss'] as Map<String, dynamic>?) : null,
      comparisonDebit: comp != null ? SparingMetricComparison.fromJson(comp['debit'] as Map<String, dynamic>?) : null,
      manualEntries: (json['manualEntries'] as List? ?? [])
          .whereType<Map>()
          .map((e) => SparingManualEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class SparingService {
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );

  Future<SparingDashboardData> getDashboard({String? location, int limit = 30}) async {
    final baseUrl = ApiService().baseUrl;
    final resp = await _dio.get(
      '$baseUrl/api/sparing/dashboard',
      queryParameters: {
        if (location != null && location.isNotEmpty && location != 'Semua') 'location': location,
        'limit': limit,
      },
    );

    final body = resp.data;
    if (body is Map<String, dynamic> && body['status'] == true) {
      return SparingDashboardData.fromJson(body);
    }
    throw Exception(body is Map ? (body['message'] ?? 'Gagal memuat data SPARING') : 'Respons tidak valid');
  }

  Future<void> submitManualEntry({
    required String date,
    required String location,
    double? ph,
    double? tss,
    double? debitOutlet,
    double? rainfall,
    double? pemakaianCao,
    double? stockCao,
    double? stockNaoh,
    double? stockAl2so43,
    String? remarks,
    String? createdBy,
  }) async {
    final baseUrl = ApiService().baseUrl;
    final resp = await _dio.post(
      '$baseUrl/api/sparing/manual',
      data: {
        'date': date,
        'location': location,
        'ph': ph,
        'tss': tss,
        'debitOutlet': debitOutlet,
        'rainfall': rainfall,
        'pemakaianCao': pemakaianCao,
        'stockCao': stockCao,
        'stockNaoh': stockNaoh,
        'stockAl2so43': stockAl2so43,
        'remarks': remarks,
        'createdBy': createdBy,
      },
    );

    final body = resp.data;
    if (body is! Map || body['status'] != true) {
      throw Exception(body is Map ? (body['message'] ?? 'Gagal menyimpan data') : 'Gagal menyimpan data');
    }
  }
}
