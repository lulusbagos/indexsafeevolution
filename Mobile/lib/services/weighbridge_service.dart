import 'package:dio/dio.dart';
import 'api.dart';

class WeighbridgeTransaction {
  final String transactionNumber;
  final String? enteredDate;
  final String scaleName;
  final String vehicleName;
  final String accountName;
  final String materialName;
  final double grossWeight;
  final double tareWeight;
  final double netWeight;
  final String lokasi;
  final String source;
  final String dumping;
  final String operatorWb;

  WeighbridgeTransaction({
    required this.transactionNumber,
    this.enteredDate,
    required this.scaleName,
    required this.vehicleName,
    required this.accountName,
    required this.materialName,
    required this.grossWeight,
    required this.tareWeight,
    required this.netWeight,
    required this.lokasi,
    required this.source,
    required this.dumping,
    required this.operatorWb,
  });

  factory WeighbridgeTransaction.fromJson(Map<String, dynamic> json) {
    return WeighbridgeTransaction(
      transactionNumber: (json['transactionNumber'] ?? '-').toString(),
      enteredDate: json['enteredDate']?.toString(),
      scaleName: (json['scaleName'] ?? 'Scale 1').toString(),
      vehicleName: (json['vehicleName'] ?? '-').toString(),
      accountName: (json['accountName'] ?? '-').toString(),
      materialName: (json['materialName'] ?? 'CoalProd').toString(),
      grossWeight: json['grossWeight'] is num ? (json['grossWeight'] as num).toDouble() : 0.0,
      tareWeight: json['tareWeight'] is num ? (json['tareWeight'] as num).toDouble() : 0.0,
      netWeight: json['netWeight'] is num ? (json['netWeight'] as num).toDouble() : 0.0,
      lokasi: (json['lokasi'] ?? '-').toString(),
      source: (json['source'] ?? '-').toString(),
      dumping: (json['dumping'] ?? '-').toString(),
      operatorWb: (json['operatorWb'] ?? '-').toString(),
    );
  }
}

class WeighbridgeHourly {
  final String hour;
  final int trips;
  final double netTon;

  WeighbridgeHourly({required this.hour, required this.trips, required this.netTon});

  factory WeighbridgeHourly.fromJson(Map<String, dynamic> json) {
    return WeighbridgeHourly(
      hour: (json['hour'] ?? '').toString(),
      trips: json['trips'] is num ? (json['trips'] as num).toInt() : 0,
      netTon: json['netTon'] is num ? (json['netTon'] as num).toDouble() : 0.0,
    );
  }
}

class WeighbridgeGroupStat {
  final String name;
  final int trips;
  final double netTon;
  final double avgNet;
  final double sharePct;

  WeighbridgeGroupStat({
    required this.name,
    required this.trips,
    required this.netTon,
    this.avgNet = 0.0,
    this.sharePct = 0.0,
  });

  factory WeighbridgeGroupStat.fromJson(Map<String, dynamic> json) {
    final trips = json['trips'] is num ? (json['trips'] as num).toInt() : 0;
    final netTon = json['netTon'] is num ? (json['netTon'] as num).toDouble() : 0.0;
    return WeighbridgeGroupStat(
      name: (json['name'] ?? '-').toString(),
      trips: trips,
      netTon: netTon,
      avgNet: json['avgNet'] is num
          ? (json['avgNet'] as num).toDouble()
          : (trips > 0 ? netTon / trips : 0.0),
      sharePct: json['sharePct'] is num ? (json['sharePct'] as num).toDouble() : 0.0,
    );
  }
}

class WeighbridgeRouteStat {
  final String source;
  final String dumping;
  final int trips;
  final double netTon;
  final double grossTon;
  final double avgNet;
  final double sharePct;

  WeighbridgeRouteStat({
    required this.source,
    required this.dumping,
    required this.trips,
    required this.netTon,
    required this.grossTon,
    required this.avgNet,
    required this.sharePct,
  });

  factory WeighbridgeRouteStat.fromJson(Map<String, dynamic> json) {
    return WeighbridgeRouteStat(
      source: (json['source'] ?? '-').toString(),
      dumping: (json['dumping'] ?? '-').toString(),
      trips: json['trips'] is num ? (json['trips'] as num).toInt() : 0,
      netTon: json['netTon'] is num ? (json['netTon'] as num).toDouble() : 0.0,
      grossTon: json['grossTon'] is num ? (json['grossTon'] as num).toDouble() : 0.0,
      avgNet: json['avgNet'] is num ? (json['avgNet'] as num).toDouble() : 0.0,
      sharePct: json['sharePct'] is num ? (json['sharePct'] as num).toDouble() : 0.0,
    );
  }
}

class WeighbridgeSeamStat {
  final String seam;
  final int trips;
  final double netTon;
  final double grossTon;
  final double avgNet;
  final double sharePct;

  WeighbridgeSeamStat({
    required this.seam,
    required this.trips,
    required this.netTon,
    required this.grossTon,
    required this.avgNet,
    required this.sharePct,
  });

  factory WeighbridgeSeamStat.fromJson(Map<String, dynamic> json) {
    return WeighbridgeSeamStat(
      seam: (json['seam'] ?? '-').toString(),
      trips: json['trips'] is num ? (json['trips'] as num).toInt() : 0,
      netTon: json['netTon'] is num ? (json['netTon'] as num).toDouble() : 0.0,
      grossTon: json['grossTon'] is num ? (json['grossTon'] as num).toDouble() : 0.0,
      avgNet: json['avgNet'] is num ? (json['avgNet'] as num).toDouble() : 0.0,
      sharePct: json['sharePct'] is num ? (json['sharePct'] as num).toDouble() : 0.0,
    );
  }
}

class WeighbridgeDashboardData {
  final String date;
  final WeighbridgeTransaction? latestWeighing;
  final double totalNetTon;
  final double totalGrossTon;
  final int totalTrips;
  final double avgNetPerTrip;
  final int activeTrucks;
  final List<WeighbridgeHourly> hourlyTrend;
  final List<WeighbridgeGroupStat> byContractor;
  final List<WeighbridgeGroupStat> byScale;
  final List<WeighbridgeGroupStat> byDumping;
  final List<WeighbridgeRouteStat> byRoute;
  final List<WeighbridgeSeamStat> bySeam;
  final List<WeighbridgeTransaction> recentTransactions;

  WeighbridgeDashboardData({
    required this.date,
    this.latestWeighing,
    required this.totalNetTon,
    required this.totalGrossTon,
    required this.totalTrips,
    required this.avgNetPerTrip,
    required this.activeTrucks,
    required this.hourlyTrend,
    required this.byContractor,
    required this.byScale,
    required this.byDumping,
    this.byRoute = const [],
    this.bySeam = const [],
    required this.recentTransactions,
  });

  factory WeighbridgeDashboardData.fromJson(Map<String, dynamic> json) {
    final sum = json['summary'] as Map<String, dynamic>? ?? {};
    final latest = json['latestWeighing'] as Map<String, dynamic>?;
    return WeighbridgeDashboardData(
      date: (json['date'] ?? '').toString(),
      latestWeighing: latest != null ? WeighbridgeTransaction.fromJson(latest) : null,
      totalNetTon: sum['totalNetTon'] is num ? (sum['totalNetTon'] as num).toDouble() : 0.0,
      totalGrossTon: sum['totalGrossTon'] is num ? (sum['totalGrossTon'] as num).toDouble() : 0.0,
      totalTrips: sum['totalTrips'] is num ? (sum['totalTrips'] as num).toInt() : 0,
      avgNetPerTrip: sum['avgNetPerTrip'] is num ? (sum['avgNetPerTrip'] as num).toDouble() : 0.0,
      activeTrucks: sum['activeTrucks'] is num ? (sum['activeTrucks'] as num).toInt() : 0,
      hourlyTrend: (json['hourlyTrend'] as List? ?? [])
          .whereType<Map>()
          .map((e) => WeighbridgeHourly.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      byContractor: (json['byContractor'] as List? ?? [])
          .whereType<Map>()
          .map((e) => WeighbridgeGroupStat.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      byScale: (json['byScale'] as List? ?? [])
          .whereType<Map>()
          .map((e) => WeighbridgeGroupStat.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      byDumping: (json['byDumping'] as List? ?? [])
          .whereType<Map>()
          .map((e) => WeighbridgeGroupStat.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      byRoute: (json['byRoute'] as List? ?? [])
          .whereType<Map>()
          .map((e) => WeighbridgeRouteStat.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      bySeam: (json['bySeam'] as List? ?? [])
          .whereType<Map>()
          .map((e) => WeighbridgeSeamStat.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      recentTransactions: (json['recentTransactions'] as List? ?? [])
          .whereType<Map>()
          .map((e) => WeighbridgeTransaction.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class WeighbridgeService {
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 25),
    ),
  );

  Future<WeighbridgeDashboardData> getDashboard({String? date, bool refresh = false}) async {
    final baseUrl = ApiService().baseUrl;
    final resp = await _dio.get(
      '$baseUrl/api/weighbridge/dashboard',
      queryParameters: {
        if (date != null && date.isNotEmpty) 'date': date,
        if (refresh) 'refresh': true,
      },
    );
    final body = resp.data;
    if (body is Map<String, dynamic> && body['status'] == true) {
      return WeighbridgeDashboardData.fromJson(body);
    }
    throw Exception(body is Map ? (body['message'] ?? 'Gagal memuat data timbangan') : 'Respons tidak valid');
  }

  Future<WeighbridgeReportData> getReports({String? date, String? month, bool refresh = false}) async {
    final baseUrl = ApiService().baseUrl;
    final resp = await _dio.get(
      '$baseUrl/api/weighbridge/reports',
      queryParameters: {
        if (date != null && date.isNotEmpty) 'date': date,
        if (month != null && month.isNotEmpty) 'month': month,
        if (refresh) 'refresh': true,
      },
    );
    final body = resp.data;
    if (body is Map<String, dynamic> && body['status'] == true) {
      return WeighbridgeReportData.fromJson(body);
    }
    throw Exception(body is Map ? (body['message'] ?? 'Gagal memuat report timbangan') : 'Respons tidak valid');
  }
}

class WeighbridgeComplianceSummary {
  final int validTrips;
  final int voidTrips;
  final double validRatePct;
  final int autoTrips;
  final int manualTrips;
  final double autoRatePct;
  final int underloadTrips;
  final int optimalTrips;
  final int overloadTrips;
  final double minNet;
  final double maxNet;
  final double avgNet;
  final double totalNet;
  final double totalGross;

  WeighbridgeComplianceSummary({
    required this.validTrips,
    required this.voidTrips,
    required this.validRatePct,
    required this.autoTrips,
    required this.manualTrips,
    required this.autoRatePct,
    required this.underloadTrips,
    required this.optimalTrips,
    required this.overloadTrips,
    required this.minNet,
    required this.maxNet,
    required this.avgNet,
    required this.totalNet,
    required this.totalGross,
  });

  factory WeighbridgeComplianceSummary.fromJson(Map<String, dynamic> json) {
    return WeighbridgeComplianceSummary(
      validTrips: json['validTrips'] is num ? (json['validTrips'] as num).toInt() : 0,
      voidTrips: json['voidTrips'] is num ? (json['voidTrips'] as num).toInt() : 0,
      validRatePct: json['validRatePct'] is num ? (json['validRatePct'] as num).toDouble() : 100.0,
      autoTrips: json['autoTrips'] is num ? (json['autoTrips'] as num).toInt() : 0,
      manualTrips: json['manualTrips'] is num ? (json['manualTrips'] as num).toInt() : 0,
      autoRatePct: json['autoRatePct'] is num ? (json['autoRatePct'] as num).toDouble() : 100.0,
      underloadTrips: json['underloadTrips'] is num ? (json['underloadTrips'] as num).toInt() : 0,
      optimalTrips: json['optimalTrips'] is num ? (json['optimalTrips'] as num).toInt() : 0,
      overloadTrips: json['overloadTrips'] is num ? (json['overloadTrips'] as num).toInt() : 0,
      minNet: json['minNet'] is num ? (json['minNet'] as num).toDouble() : 0.0,
      maxNet: json['maxNet'] is num ? (json['maxNet'] as num).toDouble() : 0.0,
      avgNet: json['avgNet'] is num ? (json['avgNet'] as num).toDouble() : 0.0,
      totalNet: json['totalNet'] is num ? (json['totalNet'] as num).toDouble() : 0.0,
      totalGross: json['totalGross'] is num ? (json['totalGross'] as num).toDouble() : 0.0,
    );
  }
}

class WeighbridgePeriodReportRow {
  final String label;
  final int trips;
  final double netTon;
  final double grossTon;
  final double avgNet;
  final int manualTrips;
  final int voidTrips;
  final int activeUnits;

  WeighbridgePeriodReportRow({
    required this.label,
    required this.trips,
    required this.netTon,
    required this.grossTon,
    required this.avgNet,
    required this.manualTrips,
    required this.voidTrips,
    this.activeUnits = 0,
  });

  factory WeighbridgePeriodReportRow.fromJson(Map<String, dynamic> json) {
    return WeighbridgePeriodReportRow(
      label: (json['label'] ?? '-').toString(),
      trips: json['trips'] is num ? (json['trips'] as num).toInt() : 0,
      netTon: json['netTon'] is num ? (json['netTon'] as num).toDouble() : 0.0,
      grossTon: json['grossTon'] is num ? (json['grossTon'] as num).toDouble() : 0.0,
      avgNet: json['avgNet'] is num ? (json['avgNet'] as num).toDouble() : 0.0,
      manualTrips: json['manualTrips'] is num ? (json['manualTrips'] as num).toInt() : 0,
      voidTrips: json['voidTrips'] is num ? (json['voidTrips'] as num).toInt() : 0,
      activeUnits: json['activeUnits'] is num ? (json['activeUnits'] as num).toInt() : 0,
    );
  }
}

class WeighbridgeTopUnit {
  final String unit;
  final String contractor;
  final int trips;
  final double netTon;

  WeighbridgeTopUnit({
    required this.unit,
    required this.contractor,
    required this.trips,
    required this.netTon,
  });

  factory WeighbridgeTopUnit.fromJson(Map<String, dynamic> json) {
    return WeighbridgeTopUnit(
      unit: (json['unit'] ?? '-').toString(),
      contractor: (json['contractor'] ?? '-').toString(),
      trips: json['trips'] is num ? (json['trips'] as num).toInt() : 0,
      netTon: json['netTon'] is num ? (json['netTon'] as num).toDouble() : 0.0,
    );
  }
}

class WeighbridgeReportData {
  final String date;
  final String month;
  final WeighbridgeComplianceSummary compliance;
  final List<WeighbridgePeriodReportRow> hourlyReport;
  final List<WeighbridgePeriodReportRow> dailyReport;
  final List<WeighbridgePeriodReportRow> monthlyReport;
  final List<WeighbridgeTopUnit> topUnits;
  final List<WeighbridgeGroupStat> byMaterial;
  final List<WeighbridgeSeamStat> bySeamDay;
  final List<WeighbridgeSeamStat> bySeamMonth;
  final List<WeighbridgeRouteStat> byRouteDay;
  final List<WeighbridgeRouteStat> byRouteMonth;

  WeighbridgeReportData({
    required this.date,
    required this.month,
    required this.compliance,
    required this.hourlyReport,
    required this.dailyReport,
    required this.monthlyReport,
    required this.topUnits,
    required this.byMaterial,
    this.bySeamDay = const [],
    this.bySeamMonth = const [],
    this.byRouteDay = const [],
    this.byRouteMonth = const [],
  });

  factory WeighbridgeReportData.fromJson(Map<String, dynamic> json) {
    List<WeighbridgePeriodReportRow> parseRows(String key) {
      return (json[key] as List? ?? [])
          .whereType<Map>()
          .map((e) => WeighbridgePeriodReportRow.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }

    return WeighbridgeReportData(
      date: (json['date'] ?? '').toString(),
      month: (json['month'] ?? '').toString(),
      compliance: WeighbridgeComplianceSummary.fromJson(
        json['compliance'] as Map<String, dynamic>? ?? {},
      ),
      hourlyReport: parseRows('hourlyReport'),
      dailyReport: parseRows('dailyReport'),
      monthlyReport: parseRows('monthlyReport'),
      topUnits: (json['topUnits'] as List? ?? [])
          .whereType<Map>()
          .map((e) => WeighbridgeTopUnit.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      byMaterial: (json['byMaterial'] as List? ?? [])
          .whereType<Map>()
          .map((e) => WeighbridgeGroupStat.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      bySeamDay: (json['bySeamDay'] as List? ?? [])
          .whereType<Map>()
          .map((e) => WeighbridgeSeamStat.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      bySeamMonth: (json['bySeamMonth'] as List? ?? [])
          .whereType<Map>()
          .map((e) => WeighbridgeSeamStat.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      byRouteDay: (json['byRouteDay'] as List? ?? [])
          .whereType<Map>()
          .map((e) => WeighbridgeRouteStat.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      byRouteMonth: (json['byRouteMonth'] as List? ?? [])
          .whereType<Map>()
          .map((e) => WeighbridgeRouteStat.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}
