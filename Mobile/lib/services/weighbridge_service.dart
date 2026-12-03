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
  final double sharePct;

  WeighbridgeGroupStat({
    required this.name,
    required this.trips,
    required this.netTon,
    this.sharePct = 0.0,
  });

  factory WeighbridgeGroupStat.fromJson(Map<String, dynamic> json) {
    return WeighbridgeGroupStat(
      name: (json['name'] ?? '-').toString(),
      trips: json['trips'] is num ? (json['trips'] as num).toInt() : 0,
      netTon: json['netTon'] is num ? (json['netTon'] as num).toDouble() : 0.0,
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
}
