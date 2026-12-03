import 'package:dio/dio.dart';
import 'api.dart';

class SeaWayVessel {
  final int unitId;
  final String unitCode;
  final String unitName;
  final String deviceIdno;
  final String unitType;
  final String unitDetail;
  final bool isActive;
  final String navStatus;
  final double? latitude;
  final double? longitude;
  final double speedKnots;
  final int headingDeg;
  final String? recordedAt;

  SeaWayVessel({
    required this.unitId,
    required this.unitCode,
    required this.unitName,
    required this.deviceIdno,
    required this.unitType,
    required this.unitDetail,
    required this.isActive,
    required this.navStatus,
    this.latitude,
    this.longitude,
    required this.speedKnots,
    required this.headingDeg,
    this.recordedAt,
  });

  factory SeaWayVessel.fromJson(Map<String, dynamic> json) {
    return SeaWayVessel(
      unitId: json['unitId'] is num ? (json['unitId'] as num).toInt() : 0,
      unitCode: (json['unitCode'] ?? '').toString(),
      unitName: (json['unitName'] ?? '').toString(),
      deviceIdno: (json['deviceIdno'] ?? '').toString(),
      unitType: (json['unitType'] ?? 'Merchant Vessel').toString(),
      unitDetail: (json['unitDetail'] ?? '').toString(),
      isActive: json['isActive'] == true,
      navStatus: (json['navStatus'] ?? 'Non-Aktif').toString(),
      latitude: json['latitude'] is num ? (json['latitude'] as num).toDouble() : null,
      longitude: json['longitude'] is num ? (json['longitude'] as num).toDouble() : null,
      speedKnots: json['speedKnots'] is num ? (json['speedKnots'] as num).toDouble() : 0.0,
      headingDeg: json['headingDeg'] is num ? (json['headingDeg'] as num).toInt() : 0,
      recordedAt: json['recordedAt']?.toString(),
    );
  }
}

class SeaWayVesselsResponse {
  final int total;
  final int activeCount;
  final int inactiveCount;
  final int movingCount;
  final int anchoredCount;
  final List<SeaWayVessel> vessels;

  SeaWayVesselsResponse({
    required this.total,
    required this.activeCount,
    required this.inactiveCount,
    required this.movingCount,
    required this.anchoredCount,
    required this.vessels,
  });

  factory SeaWayVesselsResponse.fromJson(Map<String, dynamic> json) {
    final sum = json['summary'] as Map<String, dynamic>? ?? {};
    return SeaWayVesselsResponse(
      total: sum['total'] is num ? (sum['total'] as num).toInt() : 0,
      activeCount: sum['activeCount'] is num ? (sum['activeCount'] as num).toInt() : 0,
      inactiveCount: sum['inactiveCount'] is num ? (sum['inactiveCount'] as num).toInt() : 0,
      movingCount: sum['movingCount'] is num ? (sum['movingCount'] as num).toInt() : 0,
      anchoredCount: sum['anchoredCount'] is num ? (sum['anchoredCount'] as num).toInt() : 0,
      vessels: (json['vessels'] as List? ?? [])
          .whereType<Map>()
          .map((e) => SeaWayVessel.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class SeaWayTrackPoint {
  final double latitude;
  final double longitude;
  final double speedKnots;
  final int headingDeg;
  final String recordedAt;

  SeaWayTrackPoint({
    required this.latitude,
    required this.longitude,
    required this.speedKnots,
    required this.headingDeg,
    required this.recordedAt,
  });

  factory SeaWayTrackPoint.fromJson(Map<String, dynamic> json) {
    return SeaWayTrackPoint(
      latitude: json['latitude'] is num ? (json['latitude'] as num).toDouble() : 0.0,
      longitude: json['longitude'] is num ? (json['longitude'] as num).toDouble() : 0.0,
      speedKnots: json['speedKnots'] is num ? (json['speedKnots'] as num).toDouble() : 0.0,
      headingDeg: json['headingDeg'] is num ? (json['headingDeg'] as num).toInt() : 0,
      recordedAt: (json['recordedAt'] ?? '').toString(),
    );
  }
}

class SeaWayTrackResponse {
  final int unitId;
  final int hours;
  final int totalRawPoints;
  final double distanceNm;
  final double maxSpeed;
  final double avgSpeed;
  final List<SeaWayTrackPoint> points;

  SeaWayTrackResponse({
    required this.unitId,
    required this.hours,
    required this.totalRawPoints,
    required this.distanceNm,
    required this.maxSpeed,
    required this.avgSpeed,
    required this.points,
  });

  factory SeaWayTrackResponse.fromJson(Map<String, dynamic> json) {
    return SeaWayTrackResponse(
      unitId: json['unitId'] is num ? (json['unitId'] as num).toInt() : 0,
      hours: json['hours'] is num ? (json['hours'] as num).toInt() : 24,
      totalRawPoints: json['totalRawPoints'] is num ? (json['totalRawPoints'] as num).toInt() : 0,
      distanceNm: json['distanceNm'] is num ? (json['distanceNm'] as num).toDouble() : 0.0,
      maxSpeed: json['maxSpeed'] is num ? (json['maxSpeed'] as num).toDouble() : 0.0,
      avgSpeed: json['avgSpeed'] is num ? (json['avgSpeed'] as num).toDouble() : 0.0,
      points: (json['points'] as List? ?? [])
          .whereType<Map>()
          .map((e) => SeaWayTrackPoint.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class SeaWayService {
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );

  Future<SeaWayVesselsResponse> getVessels({bool refresh = false}) async {
    final baseUrl = ApiService().baseUrl;
    final resp = await _dio.get(
      '$baseUrl/api/seaway/vessels',
      queryParameters: {if (refresh) 'refresh': true},
    );
    final body = resp.data;
    if (body is Map<String, dynamic> && body['status'] == true) {
      return SeaWayVesselsResponse.fromJson(body);
    }
    throw Exception(body is Map ? (body['message'] ?? 'Gagal memuat data kapal') : 'Respons tidak valid');
  }

  Future<SeaWayTrackResponse> getTrack(int unitId, {int hours = 24, bool refresh = false}) async {
    final baseUrl = ApiService().baseUrl;
    final resp = await _dio.get(
      '$baseUrl/api/seaway/track',
      queryParameters: {
        'unitId': unitId,
        'hours': hours,
        if (refresh) 'refresh': true,
      },
    );
    final body = resp.data;
    if (body is Map<String, dynamic> && body['status'] == true) {
      return SeaWayTrackResponse.fromJson(body);
    }
    throw Exception(body is Map ? (body['message'] ?? 'Gagal memuat histori kapal') : 'Respons tidak valid');
  }

  Future<List<Map<String, dynamic>>> getAllTracks({int hours = 24, bool refresh = false}) async {
    final baseUrl = ApiService().baseUrl;
    final resp = await _dio.get(
      '$baseUrl/api/seaway/tracks-all',
      queryParameters: {
        'hours': hours,
        if (refresh) 'refresh': true,
      },
    );
    final body = resp.data;
    if (body is Map<String, dynamic> && body['status'] == true) {
      return (body['tracks'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    throw Exception(body is Map ? (body['message'] ?? 'Gagal memuat histori seluruh kapal') : 'Respons tidak valid');
  }
}
