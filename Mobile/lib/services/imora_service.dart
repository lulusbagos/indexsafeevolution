import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dio/dio.dart';

class ImoraPoint {
  final String name;
  final double latitude;
  final double longitude;
  final bool isOffice;

  String get areaType {
    final n = name.toUpperCase();
    if (n.contains('IPD') || n.contains('IN-PIT')) return 'In-Pit Dump';
    if (n.contains('WD') || n.contains('DISPOSAL')) return 'Disposal';
    if (n.contains('OFFICE')) return 'Office';
    return 'Pit';
  }

  String get description => '$areaType • PT Indexim Coalindo';

  ImoraPoint({
    required this.name,
    required this.latitude,
    required this.longitude,
    this.isOffice = false,
  });

  factory ImoraPoint.fromJson(Map<String, dynamic> json) {
    return ImoraPoint(
      name: (json['name'] ?? 'Titik Tambang').toString(),
      latitude: (json['latitude'] is num) ? (json['latitude'] as num).toDouble() : 0.0,
      longitude: (json['longitude'] is num) ? (json['longitude'] as num).toDouble() : 0.0,
      isOffice: json['isOffice'] == true || (json['name'] ?? '').toString().toUpperCase().contains('OFFICE'),
    );
  }
}

class ImoraHourlyData {
  final DateTime time;
  final double precipitation; // mm
  final int precipitationProbability; // %
  final double temperature; // °C
  final int relativeHumidity; // %
  final double windSpeed; // km/h
  final double windGusts; // km/h
  final int weatherCode;
  final String weatherDesc;
  String get weatherDescription => weatherDesc;
  final IconData weatherIcon;
  final Color weatherColor;

  ImoraHourlyData({
    required this.time,
    required this.precipitation,
    required this.precipitationProbability,
    required this.temperature,
    required this.relativeHumidity,
    required this.windSpeed,
    required this.windGusts,
    required this.weatherCode,
    required this.weatherDesc,
    required this.weatherIcon,
    required this.weatherColor,
  });

  static Map<String, dynamic> interpretWmo(int code) {
    if (code == 0) {
      return {'desc': 'Cerah', 'icon': Icons.wb_sunny_rounded, 'color': const Color(0xFFFBBF24)};
    }
    if (code == 1 || code == 2) {
      return {'desc': 'Cerah Berawan', 'icon': Icons.cloud_queue_rounded, 'color': const Color(0xFF38BDF8)};
    }
    if (code == 3) {
      return {'desc': 'Berawan Tebal', 'icon': Icons.cloud_rounded, 'color': const Color(0xFF94A3B8)};
    }
    if (code >= 51 && code <= 55) {
      return {'desc': 'Gerimis Ringan', 'icon': Icons.grain_rounded, 'color': const Color(0xFF00D2FF)};
    }
    if (code >= 61 && code <= 65) {
      return {'desc': 'Hujan', 'icon': Icons.water_drop_rounded, 'color': const Color(0xFF0284C7)};
    }
    if (code >= 80 && code <= 82) {
      return {'desc': 'Hujan Lebat', 'icon': Icons.thunderstorm_rounded, 'color': const Color(0xFFEF4444)};
    }
    if (code >= 95 && code <= 99) {
      return {'desc': 'Badai Petir', 'icon': Icons.flash_on_rounded, 'color': const Color(0xFFDC2626)};
    }
    return {'desc': 'Cerah Berawan', 'icon': Icons.cloud_queue_rounded, 'color': const Color(0xFF38BDF8)};
  }
}

class ImoraStationForecast {
  final ImoraPoint point;
  final List<ImoraHourlyData> hourly;
  final ImoraHourlyData current;
  final double maxPrecipitationToday;
  final int maxProbabilityToday;
  final double maxWindGustToday;
  final String alertLevel; // NORMAL, WASPADA, SIAGA, BAHAYA
  final Color alertColor;

  ImoraStationForecast({
    required this.point,
    required this.hourly,
    required this.current,
    required this.maxPrecipitationToday,
    required this.maxProbabilityToday,
    required this.maxWindGustToday,
    required this.alertLevel,
    required this.alertColor,
  });
}

class ImoraDashboardData {
  final List<ImoraStationForecast> stations;
  final String overallAlertLevel;
  final Color overallAlertColor;
  final String overallAlertTitle;
  final String overallAlertDesc;
  final int affectedStationsCount;
  final List<String> affectedStationNames;
  final double maxRainNow;
  final String maxRainNowLocation;
  final int siteMaxProbToday;
  final String siteMaxProbLocation;
  final double siteMaxRainRateToday;
  final String siteMaxRainRateLocation;
  final double avgTemperature;
  final DateTime lastUpdated;
  final List<Map<String, dynamic>> hourlyTimeline;

  ImoraDashboardData({
    required this.stations,
    required this.overallAlertLevel,
    required this.overallAlertColor,
    required this.overallAlertTitle,
    required this.overallAlertDesc,
    required this.affectedStationsCount,
    required this.affectedStationNames,
    required this.maxRainNow,
    required this.maxRainNowLocation,
    required this.siteMaxProbToday,
    required this.siteMaxProbLocation,
    required this.siteMaxRainRateToday,
    required this.siteMaxRainRateLocation,
    required this.avgTemperature,
    required this.lastUpdated,
    required this.hourlyTimeline,
  });
}

class ImoraService {
  static const String _cacheKey = 'imora_cached_forecast_json';
  static const String _cacheTimeKey = 'imora_cached_forecast_timestamp';

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 10),
      headers: {
        'User-Agent': 'Indexsafe-Mobile/1.0',
      },
    ),
  );

  /// Mengambil data prakiraan cuaca & telemetri curah hujan IMORA
  Future<ImoraDashboardData> getDashboardData() async {
    final candidateUrls = [
      'https://imora.indexim.id/api/v1/forecast',
      'https://mbssap.indexim.id/EarlyWarning/GetForecast',
      'https://apimbs.indexim.id/api/imora/forecast',
    ];

    String? rawJson;

    for (final url in candidateUrls) {
      try {
        final res = await _dio.get(url);
        if (res.statusCode == 200 && res.data != null) {
          if (res.data is Map || res.data is List) {
            rawJson = jsonEncode(res.data);
          } else if (res.data is String) {
            rawJson = res.data as String;
          }
          if (rawJson != null && rawJson.isNotEmpty) {
            _saveToCache(rawJson);
            break;
          }
        }
      } catch (_) {
        // Coba url berikutnya
      }
    }

    // Jika seluruh url gagal, gunakan cache lokal perangkat
    rawJson ??= await _loadFromCache();

    if (rawJson == null || rawJson.isEmpty) {
      throw Exception('Data telemetri curah hujan IMORA tidak dapat diakses.');
    }

    return _parsePayload(rawJson);
  }

  Future<void> _saveToCache(String jsonStr) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cacheKey, jsonStr);
      await prefs.setInt(_cacheTimeKey, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
  }

  Future<String?> _loadFromCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_cacheKey);
    } catch (_) {
      return null;
    }
  }

  ImoraDashboardData _parsePayload(String jsonStr) {
    final root = jsonDecode(jsonStr);
    final results = (root['results'] as List?) ?? [];

    final nowUtc = DateTime.now().toUtc();
    final nowWita = nowUtc.add(const Duration(hours: 8)); // WITA UTC+8

    final List<ImoraStationForecast> stations = [];
    double tempSum = 0.0;
    int validTempCount = 0;

    double maxRainNow = 0.0;
    String maxRainNowLocation = '-';

    int siteMaxProbToday = 0;
    String siteMaxProbLocation = '-';

    double siteMaxRainRateToday = 0.0;
    String siteMaxRainRateLocation = '-';

    int warningPointsCount = 0;
    final List<String> affectedStationNames = [];

    // Parse setiap stasiun pantau (19 titik)
    for (final item in results) {
      if (item is! Map) continue;
      final pointJson = item['point'] as Map<String, dynamic>? ?? {};
      final forecastJson = item['forecast'] as Map<String, dynamic>? ?? {};
      final hourlyJson = forecastJson['hourly'] as Map<String, dynamic>? ?? {};

      final point = ImoraPoint.fromJson(pointJson);

      final List<String> timeStrings = ((hourlyJson['time'] as List?) ?? []).map((e) => e.toString()).toList();
      final List<num> precips = ((hourlyJson['precipitation'] as List?) ?? []).map((e) => (e is num ? e : 0.0)).toList();
      final List<num> probs = ((hourlyJson['precipitation_probability'] as List?) ?? []).map((e) => (e is num ? e : 0)).toList();
      final List<num> temps = ((hourlyJson['temperature_2m'] as List?) ?? []).map((e) => (e is num ? e : 0.0)).toList();
      final List<num> humidities = ((hourlyJson['relative_humidity_2m'] as List?) ?? []).map((e) => (e is num ? e : 0)).toList();
      final List<num> windSpeeds = ((hourlyJson['wind_speed_10m'] as List?) ?? []).map((e) => (e is num ? e : 0.0)).toList();
      final List<num> windGusts = ((hourlyJson['wind_gusts_10m'] as List?) ?? []).map((e) => (e is num ? e : 0.0)).toList();
      final List<num> weatherCodes = ((hourlyJson['weather_code'] as List?) ?? []).map((e) => (e is num ? e : 0)).toList();

      if (timeStrings.isEmpty) continue;

      // Temukan index jam berjalan saat ini di WITA
      int currentHourIdx = 0;
      final targetHourPrefix = '${nowWita.year}-${nowWita.month.toString().padLeft(2, '0')}-${nowWita.day.toString().padLeft(2, '0')}T${nowWita.hour.toString().padLeft(2, '0')}:00';
      final exactIdx = timeStrings.indexWhere((t) => t.startsWith(targetHourPrefix));
      if (exactIdx != -1) {
        currentHourIdx = exactIdx;
      } else {
        // Fallback terdekat
        int minDiff = 999999999;
        for (int i = 0; i < timeStrings.length; i++) {
          try {
            final t = DateTime.parse(timeStrings[i]);
            final diff = (t.difference(nowWita).inMinutes).abs();
            if (diff < minDiff) {
              minDiff = diff;
              currentHourIdx = i;
            }
          } catch (_) {}
        }
      }

      final List<ImoraHourlyData> hourlyList = [];
      for (int i = 0; i < timeStrings.length; i++) {
        final t = DateTime.tryParse(timeStrings[i]) ?? DateTime.now();
        final code = (i < weatherCodes.length) ? weatherCodes[i].toInt() : 0;
        final wmo = ImoraHourlyData.interpretWmo(code);

        hourlyList.add(
          ImoraHourlyData(
            time: t,
            precipitation: (i < precips.length) ? precips[i].toDouble() : 0.0,
            precipitationProbability: (i < probs.length) ? probs[i].toInt() : 0,
            temperature: (i < temps.length) ? temps[i].toDouble() : 0.0,
            relativeHumidity: (i < humidities.length) ? humidities[i].toInt() : 0,
            windSpeed: (i < windSpeeds.length) ? windSpeeds[i].toDouble() : 0.0,
            windGusts: (i < windGusts.length) ? windGusts[i].toDouble() : 0.0,
            weatherCode: code,
            weatherDesc: wmo['desc'] as String,
            weatherIcon: wmo['icon'] as IconData,
            weatherColor: wmo['color'] as Color,
          ),
        );
      }

      final currentHourly = (currentHourIdx < hourlyList.length)
          ? hourlyList[currentHourIdx]
          : (hourlyList.isNotEmpty ? hourlyList.first : _dummyHourly());

      // Akumulasi statistik site
      tempSum += currentHourly.temperature;
      validTempCount++;

      if (currentHourly.precipitation > maxRainNow) {
        maxRainNow = currentHourly.precipitation;
        maxRainNowLocation = point.name;
      }

      // Hitung sisa hari ini (maksimal probabilitas & curah hujan)
      final remainingHourlyToday = hourlyList.skip(currentHourIdx).take(24).toList();
      double maxPrecipToday = 0.0;
      int maxProbToday = 0;
      double maxGustToday = 0.0;

      for (final h in remainingHourlyToday) {
        if (h.precipitation > maxPrecipToday) maxPrecipToday = h.precipitation;
        if (h.precipitationProbability > maxProbToday) maxProbToday = h.precipitationProbability;
        if (h.windGusts > maxGustToday) maxGustToday = h.windGusts;
      }

      if (maxProbToday > siteMaxProbToday) {
        siteMaxProbToday = maxProbToday;
        siteMaxProbLocation = point.name;
      }
      if (maxPrecipToday > siteMaxRainRateToday) {
        siteMaxRainRateToday = maxPrecipToday;
        siteMaxRainRateLocation = point.name;
      }

      // Klasifikasi status alert stasiun
      String alertLevel = 'NORMAL';
      Color alertColor = const Color(0xFF10B981);

      if (currentHourly.precipitation >= 10.0 || maxPrecipToday >= 20.0 || currentHourly.weatherCode >= 95) {
        alertLevel = 'BAHAYA';
        alertColor = const Color(0xFFDC2626);
        warningPointsCount++;
        affectedStationNames.add(point.name);
      } else if (currentHourly.precipitation >= 4.0 || maxPrecipToday >= 10.0 || maxProbToday >= 80) {
        alertLevel = 'SIAGA';
        alertColor = const Color(0xFFEA580C);
        warningPointsCount++;
        affectedStationNames.add(point.name);
      } else if (currentHourly.precipitation > 0.5 || maxProbToday >= 60 || maxGustToday >= 35.0) {
        alertLevel = 'WASPADA';
        alertColor = const Color(0xFFD97706);
        warningPointsCount++;
        affectedStationNames.add(point.name);
      }

      stations.add(
        ImoraStationForecast(
          point: point,
          hourly: hourlyList,
          current: currentHourly,
          maxPrecipitationToday: maxPrecipToday,
          maxProbabilityToday: maxProbToday,
          maxWindGustToday: maxGustToday,
          alertLevel: alertLevel,
          alertColor: alertColor,
        ),
      );
    }

    final double avgTemp = validTempCount > 0 ? (tempSum / validTempCount) : 28.0;

    // Tentukan status peringatan keseluruhan area tambang
    String overallAlertLevel = 'AMAN';
    Color overallAlertColor = const Color(0xFF059669);
    String overallAlertTitle = 'KONDISI CUACA SITE: NORMAL & AMAN';
    String overallAlertDesc = 'Seluruh pit, hauling, dan disposal dalam parameter operasional kondusif.';

    if (maxRainNow >= 10.0 || siteMaxRainRateToday >= 25.0) {
      overallAlertLevel = 'BAHAYA';
      overallAlertColor = const Color(0xFFDC2626);
      overallAlertTitle = 'PERINGATAN DINI: HUJAN LEBAT OPERASIONAL';
      overallAlertDesc = 'Terdeteksi intensitas curah hujan $maxRainNow mm/jam di $maxRainNowLocation. Waspada licin, genangan sump, dan lereng pit.';
    } else if (maxRainNow >= 4.0 || siteMaxRainRateToday >= 10.0 || siteMaxProbToday >= 80) {
      overallAlertLevel = 'SIAGA';
      overallAlertColor = const Color(0xFFEA580C);
      overallAlertTitle = 'PERINGATAN DINI: POTENSI HUJAN TINGGI';
      overallAlertDesc = 'Probabilitas hujan $siteMaxProbToday% diperkirakan terjadi di $siteMaxProbLocation. Harap persiapan pompa dan jalan tambang.';
    } else if (maxRainNow > 0.5 || siteMaxProbToday >= 55) {
      overallAlertLevel = 'WASPADA';
      overallAlertColor = const Color(0xFFD97706);
      overallAlertTitle = 'PERINGATAN DINI: WASPADA CUACA BERAWAN / GERIMIS';
      overallAlertDesc = 'Terindikasi potensi gerimis/hujan ringan di $warningPointsCount titik tambang ($siteMaxProbLocation).';
    }

    // Bangun Timeline 24 Jam Rata-Rata/Puncak Seluruh Tambang
    final List<Map<String, dynamic>> hourlyTimeline = [];
    if (stations.isNotEmpty && stations.first.hourly.isNotEmpty) {
      for (int i = 0; i < 24 && i < stations.first.hourly.length; i++) {
        final time = stations.first.hourly[i].time;
        double maxRain = 0.0;
        int maxProb = 0;
        double maxGust = 0.0;
        int dominantCode = 0;

        for (final st in stations) {
          if (i < st.hourly.length) {
            final h = st.hourly[i];
            if (h.precipitation > maxRain) maxRain = h.precipitation;
            if (h.precipitationProbability > maxProb) maxProb = h.precipitationProbability;
            if (h.windGusts > maxGust) maxGust = h.windGusts;
            if (h.weatherCode > dominantCode) dominantCode = h.weatherCode;
          }
        }

        final wmo = ImoraHourlyData.interpretWmo(dominantCode);
        hourlyTimeline.add({
          'time': time,
          'hourStr': '${time.hour.toString().padLeft(2, '0')}:00',
          'maxRain': maxRain,
          'precipitation': maxRain,
          'maxProb': maxProb,
          'precipitation_probability': maxProb,
          'maxGust': maxGust,
          'weather_code': dominantCode,
          'desc': wmo['desc'],
          'icon': wmo['icon'],
          'color': wmo['color'],
        });
      }
    }

    return ImoraDashboardData(
      stations: stations,
      overallAlertLevel: overallAlertLevel,
      overallAlertColor: overallAlertColor,
      overallAlertTitle: overallAlertTitle,
      overallAlertDesc: overallAlertDesc,
      affectedStationsCount: warningPointsCount,
      affectedStationNames: affectedStationNames,
      maxRainNow: maxRainNow,
      maxRainNowLocation: maxRainNowLocation,
      siteMaxProbToday: siteMaxProbToday,
      siteMaxProbLocation: siteMaxProbLocation,
      siteMaxRainRateToday: siteMaxRainRateToday,
      siteMaxRainRateLocation: siteMaxRainRateLocation,
      avgTemperature: avgTemp,
      lastUpdated: DateTime.now(),
      hourlyTimeline: hourlyTimeline,
    );
  }

  ImoraHourlyData _dummyHourly() {
    final wmo = ImoraHourlyData.interpretWmo(0);
    return ImoraHourlyData(
      time: DateTime.now(),
      precipitation: 0.0,
      precipitationProbability: 0,
      temperature: 28.0,
      relativeHumidity: 75,
      windSpeed: 10.0,
      windGusts: 15.0,
      weatherCode: 0,
      weatherDesc: wmo['desc'] as String,
      weatherIcon: wmo['icon'] as IconData,
      weatherColor: wmo['color'] as Color,
    );
  }
}
