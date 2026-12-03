import 'package:dio/dio.dart';
import 'api.dart';

class SlopeDisplay5Data {
  final bool success;
  final String dataSource;
  final double displacementThresholdMm;
  final bool rotaryAlarmActive;
  final SlopeSummary summary;
  final SlopeComparison comparison;
  final SlopeAiPrediction aiPrediction;
  final List<SlopeDevice> devices;
  final List<SlopeAlert> recentAlerts;
  final List<ExtensometerCoord> extensometerCoordinates;

  SlopeDisplay5Data({
    required this.success,
    required this.dataSource,
    required this.displacementThresholdMm,
    required this.rotaryAlarmActive,
    required this.summary,
    required this.comparison,
    required this.aiPrediction,
    required this.devices,
    required this.recentAlerts,
    required this.extensometerCoordinates,
  });

  factory SlopeDisplay5Data.fromJson(Map<String, dynamic> json) {
    return SlopeDisplay5Data(
      success: json['success'] == true,
      dataSource: json['dataSource']?.toString() ?? '',
      displacementThresholdMm: _toDouble(json['displacementThresholdMm'], 200),
      rotaryAlarmActive: json['rotaryAlarmActive'] == true,
      summary: SlopeSummary.fromJson(_asMap(json['summary'])),
      comparison: SlopeComparison.fromJson(_asMap(json['comparison'])),
      aiPrediction: SlopeAiPrediction.fromJson(_asMap(json['aiPrediction'])),
      devices: _asList(json['devices']).map((e) => SlopeDevice.fromJson(_asMap(e))).toList(),
      recentAlerts: _asList(json['recentAlerts']).map((e) => SlopeAlert.fromJson(_asMap(e))).toList(),
      extensometerCoordinates: _asList(json['extensometerCoordinates'])
          .map((e) => ExtensometerCoord.fromJson(_asMap(e)))
          .toList(),
    );
  }
}

class SlopeSummary {
  final int totalDevices;
  final int totalSensors;
  final int normalCount;
  final int warningCount;
  final int criticalCount;
  final String overallStatus;
  final String latestSync;
  final int minutesSinceSync;
  final double displacementThresholdMm;

  SlopeSummary({
    required this.totalDevices,
    required this.totalSensors,
    required this.normalCount,
    required this.warningCount,
    required this.criticalCount,
    required this.overallStatus,
    required this.latestSync,
    required this.minutesSinceSync,
    required this.displacementThresholdMm,
  });

  factory SlopeSummary.fromJson(Map<String, dynamic> json) {
    return SlopeSummary(
      totalDevices: _toInt(json['totalDevices']),
      totalSensors: _toInt(json['totalSensors']),
      normalCount: _toInt(json['normalCount']),
      warningCount: _toInt(json['warningCount']),
      criticalCount: _toInt(json['criticalCount']),
      overallStatus: json['overallStatus']?.toString() ?? 'NORMAL',
      latestSync: json['latestSync']?.toString() ?? '-',
      minutesSinceSync: _toInt(json['minutesSinceSync']),
      displacementThresholdMm: _toDouble(json['displacementThresholdMm'], 200),
    );
  }
}

class SlopeComparison {
  final String lastScanTime;
  final int secondsSinceLastScan;
  final int sensorsMovingUp;
  final int sensorsMovingDown;
  final int sensorsStable;
  final String maxDeltaSensorName;
  final double maxDeltaMm;
  final String summaryText;

  SlopeComparison({
    required this.lastScanTime,
    required this.secondsSinceLastScan,
    required this.sensorsMovingUp,
    required this.sensorsMovingDown,
    required this.sensorsStable,
    required this.maxDeltaSensorName,
    required this.maxDeltaMm,
    required this.summaryText,
  });

  factory SlopeComparison.fromJson(Map<String, dynamic> json) {
    return SlopeComparison(
      lastScanTime: json['lastScanTime']?.toString() ?? '-',
      secondsSinceLastScan: _toInt(json['secondsSinceLastScan']),
      sensorsMovingUp: _toInt(json['sensorsMovingUp']),
      sensorsMovingDown: _toInt(json['sensorsMovingDown']),
      sensorsStable: _toInt(json['sensorsStable']),
      maxDeltaSensorName: json['maxDeltaSensorName']?.toString() ?? '-',
      maxDeltaMm: _toDouble(json['maxDeltaMm']),
      summaryText: json['summaryText']?.toString() ?? '-',
    );
  }
}

class SlopeAiPrediction {
  final double riskScore;
  final String riskLevel;
  final String creepRegime;
  final double accelerationRate;
  final String timeToFailureForecast;
  final String mostCriticalSensor;
  final double confidenceScore;
  final String aiRecommendation;
  final List<SlopeTopSensorPrediction> topSensorsPrediction;

  SlopeAiPrediction({
    required this.riskScore,
    required this.riskLevel,
    required this.creepRegime,
    required this.accelerationRate,
    required this.timeToFailureForecast,
    required this.mostCriticalSensor,
    required this.confidenceScore,
    required this.aiRecommendation,
    required this.topSensorsPrediction,
  });

  factory SlopeAiPrediction.fromJson(Map<String, dynamic> json) {
    return SlopeAiPrediction(
      riskScore: _toDouble(json['riskScore']),
      riskLevel: json['riskLevel']?.toString() ?? 'LOW',
      creepRegime: json['creepRegime']?.toString() ?? '-',
      accelerationRate: _toDouble(json['accelerationRate']),
      timeToFailureForecast: json['timeToFailureForecast']?.toString() ?? '-',
      mostCriticalSensor: json['mostCriticalSensor']?.toString() ?? '-',
      confidenceScore: _toDouble(json['confidenceScore']),
      aiRecommendation: json['aiRecommendation']?.toString() ?? '-',
      topSensorsPrediction: _asList(json['topSensorsPrediction'])
          .map((e) => SlopeTopSensorPrediction.fromJson(_asMap(e)))
          .toList(),
    );
  }
}

class SlopeTopSensorPrediction {
  final int sensorId;
  final String sensorName;
  final String deviceName;
  final double currentVelocity;
  final double acceleration;
  final double predictedDisplacementNext6H;
  final String trendDirection;
  final double riskProbability;

  SlopeTopSensorPrediction({
    required this.sensorId,
    required this.sensorName,
    required this.deviceName,
    required this.currentVelocity,
    required this.acceleration,
    required this.predictedDisplacementNext6H,
    required this.trendDirection,
    required this.riskProbability,
  });

  factory SlopeTopSensorPrediction.fromJson(Map<String, dynamic> json) {
    return SlopeTopSensorPrediction(
      sensorId: _toInt(json['sensorId']),
      sensorName: json['sensorName']?.toString() ?? '-',
      deviceName: json['deviceName']?.toString() ?? '',
      currentVelocity: _toDouble(json['currentVelocity']),
      acceleration: _toDouble(json['acceleration']),
      predictedDisplacementNext6H: _toDouble(json['predictedDisplacementNext6H']),
      trendDirection: json['trendDirection']?.toString() ?? 'STABLE',
      riskProbability: _toDouble(json['riskProbability']),
    );
  }
}

class SlopeDevice {
  final int deviceId;
  final String deviceCode;
  final String deviceName;
  final String siteLocation;
  final String status;
  final String lastReadingTs;
  final double maxDeltaPreviousScan;
  final String movementTrend;
  final List<SlopeSensor> sensors;

  SlopeDevice({
    required this.deviceId,
    required this.deviceCode,
    required this.deviceName,
    required this.siteLocation,
    required this.status,
    required this.lastReadingTs,
    required this.maxDeltaPreviousScan,
    required this.movementTrend,
    required this.sensors,
  });

  factory SlopeDevice.fromJson(Map<String, dynamic> json) {
    return SlopeDevice(
      deviceId: _toInt(json['deviceId']),
      deviceCode: json['deviceCode']?.toString() ?? '',
      deviceName: json['deviceName']?.toString() ?? '',
      siteLocation: json['siteLocation']?.toString() ?? '',
      status: json['status']?.toString() ?? 'NORMAL',
      lastReadingTs: json['lastReadingTs']?.toString() ?? '-',
      maxDeltaPreviousScan: _toDouble(json['maxDeltaPreviousScan']),
      movementTrend: json['movementTrend']?.toString() ?? 'STABLE',
      sensors: _asList(json['sensors']).map((e) => SlopeSensor.fromJson(_asMap(e))).toList(),
    );
  }
}

class SlopeSensor {
  final int sensorId;
  final int sensorSlot;
  final String sensorCode;
  final String sensorName;
  final String sensorTypeName;
  final String unitSuffix;
  final String locationDesc;
  final double baselineValue;
  final double latestValue;
  final double deltaValue;
  final double accumulativeDisplacement;
  final double lateralDisplacement;
  final double velocityPerHour;
  final double velocityPerDay;
  final double? thresholdVelocity;
  final double thresholdAccumulative;
  final String alertStatus;
  final String latestTs;
  final int minutesSinceLastReading;
  final double previousValue;
  final double deltaPreviousScan;
  final String movementTrend;
  final String uniqueId;
  final String extensoId;
  final String area;
  final String locationCoord;
  final double? coordinateN;
  final double? coordinateE;

  SlopeSensor({
    required this.sensorId,
    required this.sensorSlot,
    required this.sensorCode,
    required this.sensorName,
    required this.sensorTypeName,
    required this.unitSuffix,
    required this.locationDesc,
    required this.baselineValue,
    required this.latestValue,
    required this.deltaValue,
    required this.accumulativeDisplacement,
    required this.lateralDisplacement,
    required this.velocityPerHour,
    required this.velocityPerDay,
    this.thresholdVelocity,
    required this.thresholdAccumulative,
    required this.alertStatus,
    required this.latestTs,
    required this.minutesSinceLastReading,
    required this.previousValue,
    required this.deltaPreviousScan,
    required this.movementTrend,
    required this.uniqueId,
    required this.extensoId,
    required this.area,
    required this.locationCoord,
    this.coordinateN,
    this.coordinateE,
  });

  factory SlopeSensor.fromJson(Map<String, dynamic> json) {
    return SlopeSensor(
      sensorId: _toInt(json['sensorId']),
      sensorSlot: _toInt(json['sensorSlot']),
      sensorCode: json['sensorCode']?.toString() ?? '',
      sensorName: json['sensorName']?.toString() ?? '',
      sensorTypeName: json['sensorTypeName']?.toString() ?? 'Displacement',
      unitSuffix: json['unitSuffix']?.toString() ?? 'mm',
      locationDesc: json['locationDesc']?.toString() ?? '',
      baselineValue: _toDouble(json['baselineValue']),
      latestValue: _toDouble(json['latestValue']),
      deltaValue: _toDouble(json['deltaValue']),
      accumulativeDisplacement: _toDouble(json['accumulativeDisplacement']),
      lateralDisplacement: _toDouble(json['lateralDisplacement']),
      velocityPerHour: _toDouble(json['velocityPerHour']),
      velocityPerDay: _toDouble(json['velocityPerDay']),
      thresholdVelocity: json['thresholdVelocity'] != null ? _toDouble(json['thresholdVelocity']) : null,
      thresholdAccumulative: _toDouble(json['thresholdAccumulative'], 200),
      alertStatus: json['alertStatus']?.toString() ?? 'NORMAL',
      latestTs: json['latestTs']?.toString() ?? '-',
      minutesSinceLastReading: _toInt(json['minutesSinceLastReading']),
      previousValue: _toDouble(json['previousValue']),
      deltaPreviousScan: _toDouble(json['deltaPreviousScan']),
      movementTrend: json['movementTrend']?.toString() ?? 'STABLE',
      uniqueId: json['uniqueId']?.toString() ?? '',
      extensoId: json['extensoId']?.toString() ?? '',
      area: json['area']?.toString() ?? '-',
      locationCoord: json['locationCoord']?.toString() ?? '-',
      coordinateN: json['coordinateN'] != null ? _toDouble(json['coordinateN']) : null,
      coordinateE: json['coordinateE'] != null ? _toDouble(json['coordinateE']) : null,
    );
  }
}

class SlopeAlert {
  final int alertId;
  final String deviceName;
  final String siteLocation;
  final String sensorName;
  final String alertLevel;
  final String metricType;
  final double measuredValue;
  final double thresholdValue;
  final String alertMessage;
  final String readingTs;

  SlopeAlert({
    required this.alertId,
    required this.deviceName,
    required this.siteLocation,
    required this.sensorName,
    required this.alertLevel,
    required this.metricType,
    required this.measuredValue,
    required this.thresholdValue,
    required this.alertMessage,
    required this.readingTs,
  });

  factory SlopeAlert.fromJson(Map<String, dynamic> json) {
    return SlopeAlert(
      alertId: _toInt(json['alertId']),
      deviceName: json['deviceName']?.toString() ?? '',
      siteLocation: json['siteLocation']?.toString() ?? '',
      sensorName: json['sensorName']?.toString() ?? '',
      alertLevel: json['alertLevel']?.toString() ?? 'NORMAL',
      metricType: json['metricType']?.toString() ?? '',
      measuredValue: _toDouble(json['measuredValue']),
      thresholdValue: _toDouble(json['thresholdValue']),
      alertMessage: json['alertMessage']?.toString() ?? '',
      readingTs: json['readingTs']?.toString() ?? '-',
    );
  }
}

class ExtensometerCoord {
  final int no;
  final String uniqueId;
  final String extensoId;
  final String area;
  final String location;
  final double n;
  final double e;

  ExtensometerCoord({
    required this.no,
    required this.uniqueId,
    required this.extensoId,
    required this.area,
    required this.location,
    required this.n,
    required this.e,
  });

  factory ExtensometerCoord.fromJson(Map<String, dynamic> json) {
    return ExtensometerCoord(
      no: _toInt(json['no']),
      uniqueId: json['uniqueId']?.toString() ?? '',
      extensoId: json['extensoId']?.toString() ?? '',
      area: json['area']?.toString() ?? '',
      location: json['location']?.toString() ?? '',
      n: _toDouble(json['n']),
      e: _toDouble(json['e']),
    );
  }
}

Map<String, dynamic> _asMap(dynamic v) => v is Map<String, dynamic> ? v : (v is Map ? Map<String, dynamic>.from(v) : {});
List<dynamic> _asList(dynamic v) => v is List ? v : const [];
int _toInt(dynamic v, [int fallback = 0]) => v is int ? v : int.tryParse(v?.toString() ?? '') ?? fallback;
double _toDouble(dynamic v, [double fallback = 0.0]) =>
    v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '') ?? fallback;

class SlopeStabilityService {
  static Future<SlopeDisplay5Data> fetchDisplay5({bool refresh = false}) async {
    try {
      final resp = await ApiService().dio.get(
        '/api/slope-stability/display5',
        queryParameters: refresh ? {'refresh': true} : null,
      );
      if (resp.data is Map<String, dynamic>) {
        return SlopeDisplay5Data.fromJson(resp.data as Map<String, dynamic>);
      }
      if (resp.data is Map) {
        return SlopeDisplay5Data.fromJson(Map<String, dynamic>.from(resp.data as Map));
      }
      throw Exception('Format data Slope Stability tidak valid');
    } on DioException catch (e) {
      final msg = e.response?.data is Map ? (e.response?.data['message']?.toString() ?? e.message) : e.message;
      throw Exception(msg ?? 'Gagal mengambil data Slope Stability');
    }
  }
}
