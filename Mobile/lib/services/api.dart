import 'dart:convert';



import 'dart:io';







import 'package:connectivity_plus/connectivity_plus.dart';



import 'package:dartz/dartz.dart';



import 'package:dio/dio.dart';



import 'package:flutter/foundation.dart';



import 'package:flutter/material.dart';







import '../models/auth_model.dart';



import '../models/incident_news_model.dart';



import '../models/notification_item_model.dart';



import '../models/popup_ad_model.dart';



import '../models/profile_model.dart';



import '../utils/globals.dart' as globals;



import 'database.dart';



import 'preference.dart';



import 'violation_receipt_pdf_service.dart';







class ApiService {



  // Release builds may only communicate with HTTPS endpoints. Local HTTP



  // endpoints are available exclusively to an explicitly opted-in debug build.



  static const List<String> _productionUrls = [



    'https://apimbs.indexim.id',



    'https://apimbs.idccoal.id',



  ];



  static const List<String> _developmentUrls = [



    'http://192.168.130.236:7302',



    'http://127.0.0.1:7302',



    'http://10.0.2.2:7302',



  ];



  static const String _configuredBaseUrl = String.fromEnvironment(



    'API_BASE_URL',



    defaultValue: 'https://apimbs.indexim.id',



  );



  static bool get _allowInsecureDevelopment => false;



  static bool _isHttpsUrl(String value) =>



      Uri.tryParse(value)?.scheme.toLowerCase() == 'https';



  static String _safeInitialBaseUrl() =>



      _isHttpsUrl(_configuredBaseUrl) || _allowInsecureDevelopment



          ? _configuredBaseUrl



          : _productionUrls.first;



  static String _activeBaseUrl = _safeInitialBaseUrl();

  static List<String> get _candidateUrls => [
        _activeBaseUrl,
        ..._productionUrls.where((url) => url != _activeBaseUrl),
        if (kDebugMode && _allowInsecureDevelopment)
          ..._developmentUrls,
      ];



  String get baseUrl => _activeBaseUrl;



  static String get activeBaseUrl => _activeBaseUrl;



  static List<String> buildCandidateUrls(String cleanPath) =>

      _buildCandidateUrls(cleanPath);







  /// Candidate URL generator untuk modul dengan fallback multi-endpoint



  static List<String> _buildCandidateUrls(String cleanPath) {
    final List<String> list = [];
    final normalizedPath = cleanPath.startsWith('/api/')
        ? cleanPath.substring(4)
        : (cleanPath == '/api' ? '' : cleanPath);

    void addTarget(String base) {
      final b = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
      final withApi = '$b/api$normalizedPath';
      final withoutApi = '$b$normalizedPath';

      final bool preferDirect = normalizedPath.startsWith('/tran/') ||
          normalizedPath.startsWith('/action/') ||
          normalizedPath.startsWith('/hazard/') ||
          normalizedPath.startsWith('/p2h') ||
          normalizedPath.startsWith('/detail/') ||
          normalizedPath.startsWith('/files');

      if (preferDirect) {
        if (!list.contains(withoutApi)) list.add(withoutApi);
        if (!list.contains(withApi)) list.add(withApi);
      } else {
        if (!list.contains(withApi)) list.add(withApi);
        if (!list.contains(withoutApi)) list.add(withoutApi);
      }
    }

    addTarget(_activeBaseUrl);
    for (final candidate in _candidateUrls) {
      if (candidate == _activeBaseUrl) continue;
      addTarget(candidate);
    }
    return list;
  }







  /// Khusus Special Permit: prioritaskan public endpoint terlebih dahulu



  static List<String> _buildSpecialPermitCandidateUrls(String cleanPath) {



    final List<String> list = [];



    void addTarget(String base) {



      final b = base.endsWith('/') ? base.substring(0, base.length - 1) : base;



      final withApi = '$b/api$cleanPath';



      final withoutApi = '$b$cleanPath';



      if (!list.contains(withApi)) list.add(withApi);



      if (!list.contains(withoutApi)) list.add(withoutApi);



    }







    for (final candidate in _candidateUrls) {



      addTarget(candidate);



    }



    return list;



  }







  static void _updateActiveBaseUrlFromTarget(String targetUrl) {



    for (final candidate in _candidateUrls) {



      if (targetUrl.startsWith(candidate)) {



        // Protect public production backend: Never permanently downgrade activeBaseUrl to localhost/LAN



        if (candidate.contains('127.0.0.1') ||



            candidate.contains('10.0.2.2') ||



            candidate.contains('192.168.')) {



          return;



        }



        if (_activeBaseUrl != candidate) {



          _activeBaseUrl = candidate;



          debugPrint('[ApiService] Updated activeBaseUrl to: ');



        }



        break;



      }



    }



  }







  String get fallbackHost {



    for (final candidate in _candidateUrls) {



      if (candidate != _activeBaseUrl) return candidate;



    }



    return _activeBaseUrl;



  }







  /// Aplikasi web MBS SAP adalah sumber aturan bisnis dan master Observasi.



  /// REST API Indexsafe tetap dipakai untuk modul yang sudah berbasis JWT.



  final mbsWebUrl = const String.fromEnvironment(



    'MBS_WEB_URL',



    defaultValue: 'https://mbssap.indexim.id',



  );







  bool get isLocalDev =>



      baseUrl.contains('192.168.') || baseUrl.contains('127.0.0.1');



  final company = 'IC';



  late Dio dio;







  ApiService() {



    dio = Dio(



      BaseOptions(



        baseUrl: '$_activeBaseUrl/api',



        headers: {



          'Accept': 'application/json',



          'Connection': 'Keep-Alive',



          'company': company,



        },



        contentType: Headers.jsonContentType,



        responseType: ResponseType.json,



        receiveDataWhenStatusError: true,



        connectTimeout: const Duration(seconds: 15),



        receiveTimeout: const Duration(seconds: 15),



      ),



    );







    dio.interceptors.add(



      InterceptorsWrapper(



        onRequest: (options, handler) {



          _restoreStoredToken();



          final token = getToken;



          if (token.isNotEmpty && !token.startsWith('offline_token_')) {



            options.headers['Authorization'] = 'Bearer $token';



          }



          final nik = (PreferenceService.getUser() ??



                  PreferenceService.getOfflineNik() ??



                  '')



              .trim();



          if (nik.isNotEmpty) {



            options.headers['X-User-Nik'] = nik;



          }



          return handler.next(options);



        },



        onError: (DioException err, ErrorInterceptorHandler handler) async {



          // 1. Silent Auto Re-login jika sesi kedaluwarsa (HTTP 401)



          if (err.response?.statusCode == 401 &&



              !err.requestOptions.path.contains('/login')) {



            final savedNik = (PreferenceService.getUser() ??



                    PreferenceService.getOfflineNik() ??



                    '')



                .trim();



            final savedPass = (PreferenceService.getPassword() ??



                    PreferenceService.getOfflinePassword() ??



                    '')



                .trim();







            if (savedNik.isNotEmpty && savedPass.isNotEmpty) {



              try {



                final loginDio = Dio(BaseOptions(



                  baseUrl: '$_activeBaseUrl/api',



                  connectTimeout: const Duration(seconds: 8),



                  receiveTimeout: const Duration(seconds: 10),



                ));



                final loginPayload = <String, dynamic>{



                  'email': savedNik,



                  'nik': savedNik,



                  'password': savedPass,



                  'app_version':



                      (globals.version.isNotEmpty) ? globals.version : '1.0.5',



                };



                final loginRes = await loginDio.post('/login',



                    data: json.encode(loginPayload));



                if (loginRes.statusCode == 200 && loginRes.data is Map) {



                  final newToken = loginRes.data['token']?.toString();



                  if (newToken != null && newToken.isNotEmpty) {



                    _token = newToken;



                    await PreferenceService.setAuth(AuthModel.fromJson(



                        Map<String, dynamic>.from(loginRes.data as Map)));



                    debugPrint(



                        '[ApiService] Silent auto re-login sukses! Token sesi berhasil diperbarui otomatis.');







                    // Retry request yang tadi gagal dengan token baru



                    final retryOptions = Options(



                      method: err.requestOptions.method,



                      headers:



                          Map<String, dynamic>.from(err.requestOptions.headers),



                      contentType: err.requestOptions.contentType,



                      responseType: err.requestOptions.responseType,



                    );



                    retryOptions.headers?['Authorization'] = 'Bearer $newToken';



                    final retryRes = await dio.request(



                      err.requestOptions.path,



                      data: err.requestOptions.data,



                      queryParameters: err.requestOptions.queryParameters,



                      options: retryOptions,



                    );



                    return handler.resolve(retryRes);



                  }



                }



              } catch (silentErr) {



                debugPrint(



                    '[ApiService] Silent auto re-login gagal: $silentErr');



              }



            }



          }



          final isFailoverError =



              err.type == DioExceptionType.connectionError ||



                  err.type == DioExceptionType.connectionTimeout ||



                  err.type == DioExceptionType.sendTimeout ||



                  err.type == DioExceptionType.receiveTimeout ||



                  (err.type == DioExceptionType.badResponse &&



                      (err.response?.statusCode == 500 ||



                          err.response?.statusCode == 502 ||



                          err.response?.statusCode == 503 ||



                          err.response?.statusCode == 504)) ||



                  (err.error != null &&



                      (err.error is SocketException ||



                          err.error is HandshakeException ||



                          err.error.toString().contains('CERTIFICATE') ||



                          err.error.toString().contains('Handshake')));







          if (isFailoverError) {



            for (final candidate in _candidateUrls) {



              if (candidate == _activeBaseUrl) continue;



              try {



                final options = Options(



                  method: err.requestOptions.method,



                  headers: err.requestOptions.headers,



                  contentType: err.requestOptions.contentType,



                  responseType: err.requestOptions.responseType,



                  receiveTimeout: const Duration(seconds: 5),



                  sendTimeout: const Duration(seconds: 5),



                );



                String pathOnly = err.requestOptions.path;



                if (pathOnly.startsWith('http://') ||



                    pathOnly.startsWith('https://')) {



                  pathOnly = pathOnly.replaceFirst(



                      RegExp(r'^https?://[^/]+(/api)?'), '');



                }



                if (!pathOnly.startsWith('/')) pathOnly = '/$pathOnly';



                final newUrl = '$candidate/api$pathOnly';



                final fallbackDio = Dio(BaseOptions(



                  connectTimeout: const Duration(seconds: 4),



                  receiveTimeout: const Duration(seconds: 6),



                ));



                final res = await fallbackDio.request(



                  newUrl,



                  data: err.requestOptions.data,



                  queryParameters: err.requestOptions.queryParameters,



                  options: options,



                );



                _activeBaseUrl = candidate;



                dio.options.baseUrl = '$_activeBaseUrl/api';



                debugPrint(



                    '[ApiService] Failover sukses! BaseUrl beralih ke: $_activeBaseUrl');



                return handler.resolve(res);



              } catch (_) {}



            }



          }



          return handler.next(err);



        },



      ),



    );



  }







  static String? _token;



  static String? _mbsSessionCookie;



  static Future<void>? _mbsSessionRefresh;







  static void _restoreStoredToken() {



    if (_token != null &&



        _token!.isNotEmpty &&



        !_token!.startsWith('offline_token_')) {



      return;



    }



    final saved =



        PreferenceService.getAuth()?.token ?? PreferenceService.getBgToken();



    if (saved != null &&



        saved.isNotEmpty &&



        !saved.startsWith('offline_token_')) {



      _token = saved;



    }



  }







  String get getToken {



    _restoreStoredToken();



    return _token ?? '';



  }







  set setToken(String token) {



    _token = token;



  }







  Future<String> getEmbedWebUrl({String type = 'display'}) async {



    try {



      final res = await dio.get('/config/embed-web');



      if (res.data != null && res.data is Map) {



        final data = res.data as Map;



        if (type == 'sap_report' && data['sap_report_url'] != null) {



          return data['sap_report_url'].toString();



        }



        if (type == 'global_report' && data['global_report_url'] != null) {



          return data['global_report_url'].toString();



        }



        if (data['display_url'] != null) {



          return data['display_url'].toString();



        }



        if (data['embed_url'] != null) {



          return data['embed_url'].toString();



        }



      }



    } catch (e) {



      debugPrint('[ApiService] Error fetching embed-web config: $e');



    }



    return 'https://mbssap.indexim.id/displaymobile';



  }







  /// Mengubah path gambar relatif (/uploads/iklan/...) menjadi URL absolut



  String resolveImageUrl(String imageUrl) {



    if (imageUrl.startsWith('http://') || imageUrl.startsWith('https://')) {



      return imageUrl;



    }



    final cleanBase = baseUrl.replaceAll(RegExp(r'/+$'), '');



    final cleanPath = imageUrl.replaceAll(RegExp(r'^/+'), '');



    return '$cleanBase/$cleanPath';



  }







  /// Mengambil data iklan/banner popup aktif dari backend



  Future<PopupAdModel?> getActivePopupAd() async {



    try {



      final res = await dio.get(



        '/ads/popup',



        options: Options(



          receiveTimeout: const Duration(seconds: 5),



          sendTimeout: const Duration(seconds: 5),



        ),



      );



      if (res.data != null && res.data is Map) {



        return PopupAdModel.fromJson(



            Map<String, dynamic>.from(res.data as Map));



      }



    } catch (e) {



      debugPrint('[ApiService] getActivePopupAd error: $e');



    }



    return null;



  }







  Future<Either<Map, AuthModel>> register(name, email, pswd) async {



    try {



      final con = await Connectivity().checkConnectivity();



      final hasNetwork = con.contains(ConnectivityResult.wifi) ||



          con.contains(ConnectivityResult.mobile) ||



          con.contains(ConnectivityResult.ethernet) ||



          con.contains(ConnectivityResult.vpn);







      var res = await dio.post('/register',



          data: json.encode(<String, dynamic>{



            'name': name,



            'email': email,



            'password': pswd,



            'password_confirmation': pswd,



          }));



      var data = AuthModel.fromJson(Map<String, dynamic>.from(res.data as Map));



      _token = data.token;



      return Right(data);



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, AuthModel>> login(user, pswd) async {



    try {



      var con = await Connectivity().checkConnectivity();



      if (con.contains(ConnectivityResult.wifi) == false &&



          con.contains(ConnectivityResult.mobile) == false &&



          con.contains(ConnectivityResult.ethernet) == false) {



        return const Left({'message': 'No internet access!'});



      }







      final userStr = user.toString().trim();



      final emailParam = userStr.toUpperCase().startsWith(company.toUpperCase())



          ? userStr.toUpperCase()



          : '$company$userStr';



      final nikParam = userStr.toUpperCase().startsWith(company.toUpperCase())



          ? userStr.substring(company.length)



          : userStr;







      final fcmToken = PreferenceService.getFcmToken();



      final appVersion =



          (globals.version.isNotEmpty) ? globals.version : '1.0.5';



      final loginPayload = <String, dynamic>{



        'email': emailParam,



        'nik': nikParam,



        'password': pswd,



        if (fcmToken != null && fcmToken.isNotEmpty) 'fcm_token': fcmToken,



        'app_version': appVersion,



      };







      late Response res;



      try {



        final loginDio = Dio(BaseOptions(



          baseUrl: '$baseUrl/api',



          headers: dio.options.headers,



          contentType: Headers.jsonContentType,



          responseType: ResponseType.json,



          connectTimeout: const Duration(seconds: 5),



          receiveTimeout: const Duration(seconds: 8),



        ));



        res = await loginDio.post('/login', data: json.encode(loginPayload));



      } on DioException catch (dioErr) {



        // If primary domain is unreachable, automatically fall back to secondary domain or candidates



        final isFailoverError =



            dioErr.type == DioExceptionType.connectionTimeout ||



                dioErr.type == DioExceptionType.connectionError ||



                dioErr.type == DioExceptionType.sendTimeout ||



                dioErr.type == DioExceptionType.receiveTimeout ||



                (dioErr.type == DioExceptionType.badResponse &&



                    (dioErr.response?.statusCode == 500 ||



                        dioErr.response?.statusCode == 502 ||



                        dioErr.response?.statusCode == 503 ||



                        dioErr.response?.statusCode == 504)) ||



                dioErr.type == DioExceptionType.unknown;







        if (isFailoverError) {



          bool succeeded = false;



          for (final candidate in _candidateUrls) {



            if (candidate == _activeBaseUrl) continue;



            try {



              final fallbackDio = Dio(BaseOptions(



                baseUrl: '$candidate/api',



                headers: dio.options.headers,



                contentType: Headers.jsonContentType,



                connectTimeout: const Duration(seconds: 4),



                receiveTimeout: const Duration(seconds: 6),



              ));



              res = await fallbackDio.post('/login',



                  data: json.encode(loginPayload));



              _activeBaseUrl = candidate;



              dio.options.baseUrl = '$_activeBaseUrl/api';



              debugPrint(



                  '[ApiService] Login failover sukses! BaseUrl beralih ke: $_activeBaseUrl');



              succeeded = true;



              break;



            } catch (_) {}



          }



          if (!succeeded) rethrow;



        } else {



          rethrow;



        }



      }







      var data = AuthModel.fromJson(Map<String, dynamic>.from(res.data as Map));



      _token = data.token;



      // Masuk juga ke MBS SAP agar master dan skenario Observasi yang dibaca



      // mobile persis berasal dari backend web resmi.



      await _loginMbsWeb(userStr, pswd.toString());



      return Right(data);



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<bool> updateFcmToken(String fcmToken) async {



    try {



      final appVersion =



          (globals.version.isNotEmpty) ? globals.version : '1.0.5';



      final res = await dio.post(



        '/auth/fcm-token',



        data: {



          'fcm_token': fcmToken,



          'app_version': appVersion,



        },



      );



      return res.statusCode == 200;



    } catch (e) {



      debugPrint('[ApiService] updateFcmToken error: $e');



      return false;



    }



  }







  Future<Map<String, dynamic>?> checkAppVersion() async {



    try {



      for (final candidate in _candidateUrls) {



        try {



          final client = Dio(BaseOptions(



            baseUrl: candidate,



            connectTimeout: const Duration(seconds: 4),



            receiveTimeout: const Duration(seconds: 4),



          ));



          final res = await client.get('/api/config/app-version');



          if (res.statusCode == 200 && res.data is Map) {



            return Map<String, dynamic>.from(res.data as Map);



          }



        } catch (_) {}



      }



    } catch (e) {



      debugPrint('[ApiService] checkAppVersion error: $e');



    }



    return null;



  }







  Future<Either<Map, Map>> resetPassword(String nik, String birthDate) async {



    try {



      var con = await Connectivity().checkConnectivity();



      if (con.contains(ConnectivityResult.wifi) == false &&



          con.contains(ConnectivityResult.mobile) == false &&



          con.contains(ConnectivityResult.ethernet) == false) {



        return const Left({'message': 'No internet access!'});



      }







      final payload = <String, dynamic>{



        'nik': nik.trim(),



        'birth_date': birthDate.trim(),



      };







      Response res;



      try {



        res = await dio.post('/reset-password', data: json.encode(payload));



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.type == DioExceptionType.unknown) {



          final fallbackHost =



              baseUrl.contains('192.168.') ? 'http://127.0.0.1:7302' : baseUrl;



          final fallbackDio = Dio(BaseOptions(



            baseUrl: '$fallbackHost/api',



            headers: dio.options.headers,



            contentType: Headers.jsonContentType,



            connectTimeout: const Duration(seconds: 4),



          ));



          res = await fallbackDio.post('/reset-password',



              data: json.encode(payload));



          dio.options.baseUrl = '$fallbackHost/api';



        } else {



          rethrow;



        }



      }







      return Right(Map<String, dynamic>.from(res.data as Map));



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map>> getActiveWebCampaign([String? nik]) async {



    final candidateUrls = _buildCandidateUrls('/web-campaign/active');



    final queryParams = (nik != null && nik.isNotEmpty) ? {'nik': nik} : null;







    for (final targetUrl in candidateUrls) {



      try {



        final client = Dio(BaseOptions(



          headers: {



            'Accept': 'application/json',



            if (nik != null && nik.isNotEmpty) 'X-User-Nik': nik,



            if (getToken.isNotEmpty) 'Authorization': 'Bearer $getToken',



          },



          contentType: Headers.jsonContentType,



          responseType: ResponseType.json,



          connectTimeout: const Duration(seconds: 3),



          receiveTimeout: const Duration(seconds: 4),



        ));







        final res = await client.get(



          targetUrl,



          queryParameters: queryParams,



        );







        if (res.statusCode != null &&



            res.statusCode! >= 200 &&



            res.statusCode! < 300) {



          if (res.data != null && res.data is Map) {



            _updateActiveBaseUrlFromTarget(targetUrl);



            return Right(Map<String, dynamic>.from(res.data as Map));



          }



        }



      } catch (_) {



        continue;



      }



    }



    return const Left(



        {'message': 'Tidak dapat menghubungi server web campaign'});



  }







  Future<Either<Map, Map>> logout() async {



    final token = getToken;



    if (token.isNotEmpty) {



      dio.options.headers['Authorization'] = 'Bearer $token';



    }



    try {



      final con = await Connectivity().checkConnectivity();



      final hasNetwork = con.contains(ConnectivityResult.wifi) ||



          con.contains(ConnectivityResult.mobile) ||



          con.contains(ConnectivityResult.ethernet) ||



          con.contains(ConnectivityResult.vpn);



      if (!hasNetwork) {



        return const Left({'message': 'No internet access!'});



      }







      var res = await dio.post('/logout');



      return Right(Map<String, dynamic>.from(res.data as Map));



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, ProfileModel>> getProfile() async {



    final token = getToken;



    if (token.isNotEmpty) {



      dio.options.headers['Authorization'] = 'Bearer $token';



    }



    try {



      var con = await Connectivity().checkConnectivity();



      if (con.contains(ConnectivityResult.wifi) == false &&



          con.contains(ConnectivityResult.mobile) == false) {



        return const Left({'message': 'No internet access!'});



      }







      var res = await dio.get('/profile');



      return Right(



          ProfileModel.fromJson(Map<String, dynamic>.from(res.data as Map)));



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map>> changeProfile(File? pict) async {



    final token = getToken;



    if (token.isNotEmpty) {



      dio.options.headers['Authorization'] = 'Bearer $token';



    }



    try {



      var con = await Connectivity().checkConnectivity();



      if (con.contains(ConnectivityResult.wifi) == false &&



          con.contains(ConnectivityResult.mobile) == false) {



        return const Left({'message': 'No internet access!'});



      }







      var res = await dio.post('/profile',



          data: FormData.fromMap({



            'foto': await MultipartFile.fromFile(pict!.path),



          }));



      return Right(Map<String, dynamic>.from(res.data as Map));



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map>> changePassword(oldPswd, newPswd) async {



    final token = getToken;



    if (token.isNotEmpty) {



      dio.options.headers['Authorization'] = 'Bearer $token';



    }



    try {



      var con = await Connectivity().checkConnectivity();



      if (con.contains(ConnectivityResult.wifi) == false &&



          con.contains(ConnectivityResult.mobile) == false) {



        return const Left({'message': 'No internet access!'});



      }







      var res = await dio.post('/change-password',



          data: json.encode(<String, dynamic>{



            'old_password': oldPswd,



            'new_password': newPswd,



            'new_password_confirmation': newPswd,



          }));



      return Right(Map<String, dynamic>.from(res.data as Map));



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map>> getMaster(name) async {



    if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {



      final token = getToken;



      if (token.isNotEmpty) {



        dio.options.headers['Authorization'] = 'Bearer $token';



      }



    } else {



      dio.options.headers.remove('Authorization');



    }



    try {



      var con = await Connectivity().checkConnectivity();



      if (con.contains(ConnectivityResult.wifi) == false &&



          con.contains(ConnectivityResult.mobile) == false) {



        return const Left({'message': 'No internet access!'});



      }







      // The offline scanner keeps the whole employee directory (metadata and



      // QR only). Employee records already exceed 10,000.



      final masterLimit = (name.toString().toLowerCase() == 'employee' ||



              name.toString().toLowerCase() == 'employees')



          ? 30000



          : 10000;



      final allTargets =



          _buildCandidateUrls('/master/$name?limit=$masterLimit');



      final targets = allTargets;



      final isEmployeeMaster = name.toString().toLowerCase() == 'employee' ||



          name.toString().toLowerCase() == 'employees';



      Map? fallbackEmployeeResponse;



      for (final url in targets) {



        try {



          final res = await dio.get(url);



          if (res.statusCode == 200 && res.data != null) {



            final normalized = res.data is List



                ? <String, dynamic>{'data': res.data}



                : Map<String, dynamic>.from(res.data as Map);



            final rows = normalized['data'];



            final hasPhysicalQr = rows is List &&



                rows.any((row) =>



                    row is Map &&



                    (row['qr_code'] ?? row['qrCode'] ?? '')



                        .toString()



                        .trim()



                        .isNotEmpty);



            // Production versions that predate QR-cache support still return



            // valid employee data, but cannot resolve physical cards offline.



            // Keep that response as a safe fallback while trying a reachable



            // newer backend (e.g. the local maintenance backend via ADB).



            if (isEmployeeMaster && !hasPhysicalQr) {



              fallbackEmployeeResponse ??= normalized;



              continue;



            }



            return Right(normalized);



          }



        } catch (_) {}



      }







      if (fallbackEmployeeResponse != null) {



        return Right(fallbackEmployeeResponse);



      }







      var res = await dio.get('/master/$name?limit=$masterLimit');



      if (res.data is List) {



        return Right({'data': res.data});



      }



      return Right(Map<String, dynamic>.from(res.data as Map));



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map>> getTran(name) async {
    final token = getToken;
    if (token.isNotEmpty) {
      dio.options.headers['Authorization'] = 'Bearer $token';
    }

    try {
      var con = await Connectivity().checkConnectivity();
      if (con.contains(ConnectivityResult.wifi) == false &&
          con.contains(ConnectivityResult.mobile) == false) {
        return const Left({'message': 'No internet access!'});
      }

      final cleanName = name.toString().startsWith('/') ? name.toString().substring(1) : name.toString();
      final sep = cleanName.contains('?') ? '&' : '?';
      final pathWithLimit = cleanName.contains('limit=') ? cleanName : '$cleanName${sep}limit=1000';
      final candidates = buildCandidateUrls('/tran/$pathWithLimit');
      Response? res;
      DioException? lastError;

      Response? fallbackRes;
      for (final targetUrl in candidates) {
        try {
          final candidateRes = await dio.get(targetUrl);
          if (candidateRes.statusCode != null &&
              candidateRes.statusCode! >= 200 &&
              candidateRes.statusCode! < 300) {
            if (pathWithLimit.contains('nik=')) {
              try {
                final expectedNik = Uri.parse('http://dummy/$pathWithLimit').queryParameters['nik']?.trim();
                if (expectedNik != null && expectedNik.isNotEmpty && candidateRes.data is Map) {
                  final list = candidateRes.data['data'];
                  if (list is List && list.isNotEmpty) {
                    final firstItem = list.first;
                    if (firstItem is Map) {
                      final itemNik = (firstItem['nik'] ?? firstItem['coach_nik'] ?? firstItem['nik_pja'] ?? '').toString().trim();
                      if (itemNik.isNotEmpty && itemNik != expectedNik) {
                        debugPrint('[getTran] $targetUrl returned data for $itemNik instead of requested $expectedNik. Skipping to next endpoint...');
                        fallbackRes = candidateRes;
                        continue;
                      }
                    }
                  }
                }
              } catch (_) {}
            }
            res = candidateRes;
            break;
          }
        } on DioException catch (e) {
          lastError = e;
          if (e.response?.statusCode == 404 ||
              (e.response?.statusCode != null && e.response!.statusCode! >= 500) ||
              e.type == DioExceptionType.connectionError ||
              e.type == DioExceptionType.connectionTimeout) {
            continue;
          }
          break;
        } catch (_) {
          continue;
        }
      }

      res ??= fallbackRes;
      if (res != null && res.data is Map) {
        return Right(Map<String, dynamic>.from(res.data as Map));
      }
      if (lastError != null) {
        return Left(errorHandler(lastError));
      }
      return const Left({'message': 'Gagal mengambil data dari server.'});
    } on DioException catch (err) {
      return Left(errorHandler(err));
    } catch (e) {
      return Left({'message': e.toString()});
    }
  }







  Future<Either<Map, Map>> getDetail(name) async {



    final token = getToken;



    if (token.isNotEmpty) {



      dio.options.headers['Authorization'] = 'Bearer $token';



    }



    try {



      var con = await Connectivity().checkConnectivity();



      if (con.contains(ConnectivityResult.wifi) == false &&



          con.contains(ConnectivityResult.mobile) == false) {



        return const Left({'message': 'No internet access!'});



      }







      var res = await dio.get('/detail/$name?limit=10000');



      return Right(Map<String, dynamic>.from(res.data as Map));



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map>> getAction(name) async {
    final token = getToken;
    if (token.isNotEmpty) {
      dio.options.headers['Authorization'] = 'Bearer $token';
    }

    try {
      var con = await Connectivity().checkConnectivity();
      if (con.contains(ConnectivityResult.wifi) == false &&
          con.contains(ConnectivityResult.mobile) == false) {
        return const Left({'message': 'No internet access!'});
      }

      final cleanName = name.toString().startsWith('/') ? name.toString().substring(1) : name.toString();
      final sep = cleanName.contains('?') ? '&' : '?';
      final pathWithLimit = cleanName.contains('limit=') ? cleanName : '$cleanName${sep}limit=1000';
      final candidates = buildCandidateUrls('/action/$pathWithLimit');
      Response? res;
      DioException? lastError;

      Response? fallbackRes;
      for (final targetUrl in candidates) {
        try {
          final candidateRes = await dio.get(targetUrl);
          if (candidateRes.statusCode != null &&
              candidateRes.statusCode! >= 200 &&
              candidateRes.statusCode! < 300) {
            if (pathWithLimit.contains('nik=')) {
              try {
                final expectedNik = Uri.parse('http://dummy/$pathWithLimit').queryParameters['nik']?.trim();
                if (expectedNik != null && expectedNik.isNotEmpty && candidateRes.data is Map) {
                  final list = candidateRes.data['data'];
                  if (list is List && list.isNotEmpty) {
                    final firstItem = list.first;
                    if (firstItem is Map) {
                      final itemNik = (firstItem['nik'] ?? firstItem['coach_nik'] ?? firstItem['nik_pja'] ?? '').toString().trim();
                      if (itemNik.isNotEmpty && itemNik != expectedNik) {
                        debugPrint('[getTran] $targetUrl returned data for $itemNik instead of requested $expectedNik. Skipping to next endpoint...');
                        fallbackRes = candidateRes;
                        continue;
                      }
                    }
                  }
                }
              } catch (_) {}
            }
            res = candidateRes;
            break;
          }
        } on DioException catch (e) {
          lastError = e;
          if (e.response?.statusCode == 404 ||
              (e.response?.statusCode != null && e.response!.statusCode! >= 500) ||
              e.type == DioExceptionType.connectionError ||
              e.type == DioExceptionType.connectionTimeout) {
            continue;
          }
          break;
        } catch (_) {
          continue;
        }
      }

      if (res != null && res.data is Map) {
        return Right(Map<String, dynamic>.from(res.data as Map));
      }
      if (lastError != null) {
        return Left(errorHandler(lastError));
      }
      return const Left({'message': 'Gagal mengambil data action plan.'});
    } on DioException catch (err) {
      return Left(errorHandler(err));
    } catch (e) {
      return Left({'message': e.toString()});
    }
  }







  Future<Either<Map, Map>> scanQr(String code,



      {String? scanType, double? lat, double? lng, double? acc}) async {



    final token = getToken;



    if (token.isNotEmpty) {



      dio.options.headers['Authorization'] = 'Bearer $token';



    }



    try {



      var con = await Connectivity().checkConnectivity();



      if (con.contains(ConnectivityResult.wifi) == false &&



          con.contains(ConnectivityResult.mobile) == false) {



        return const Left({'message': 'No internet access!'});



      }







      var res = await dio.post('$baseUrl/api/qr/scan',



          data: json.encode(<String, dynamic>{



            'code': code,



            'scanType': scanType ?? 'Auto',



            'latitude': lat,



            'longitude': lng,



            'accuracy': acc,



          }));



      return Right(Map<String, dynamic>.from(res.data as Map));



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Map<String, int>> getNotificationCounts() async {



    try {



      dio.options.headers['Authorization'] = 'Bearer $getToken';



      final fastOptions = Options(



        sendTimeout: const Duration(seconds: 4),



        receiveTimeout: const Duration(seconds: 4),



      );



      var res = await dio.get('/notifications/count', options: fastOptions);



      if (res.data is Map) {



        final m = res.data as Map;



        final unread = (m['unread_count'] as num?)?.toInt() ?? 0;



        final unactioned = (m['unactioned_count'] as num?)?.toInt() ?? 0;



        final total = (m['total_pending_count'] as num?)?.toInt() ??



            (unread + unactioned);



        return {



          'unread': unread,



          'unactioned': unactioned,



          'total': total,



        };



      }



      return {'unread': 0, 'unactioned': 0, 'total': 0};



    } catch (_) {



      return {'unread': 0, 'unactioned': 0, 'total': 0};



    }



  }







  Future<Either<Map, List<NotificationItemModel>>> getNotifications(



      {int limit = 100, int? sinceId, int months = 3}) async {



    try {



      dio.options.headers['Authorization'] = 'Bearer $getToken';



      final params = <String, dynamic>{'limit': limit, 'months': months};



      if (sinceId != null && sinceId > 0) {



        params['sinceId'] = sinceId;



      }



      final fastOptions = Options(



        sendTimeout: const Duration(seconds: 4),



        receiveTimeout: const Duration(seconds: 5),



      );



      var res = await dio.get('/notifications',



          queryParameters: params, options: fastOptions);



      if (res.data is Map && res.data['data'] is List) {



        final list = (res.data['data'] as List)



            .map((item) => NotificationItemModel.fromJson(



                Map<String, dynamic>.from(item as Map)))



            .toList();



        return Right(list);



      }



      return const Right([]);



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, bool>> markNotificationRead(int id) async {



    try {



      dio.options.headers['Authorization'] = 'Bearer $getToken';



      var res = await dio.post('/notifications/$id/read');



      return Right(res.statusCode == 200);



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, bool>> markNotificationActioned(int id) async {



    try {



      dio.options.headers['Authorization'] = 'Bearer $getToken';



      var res = await dio.post('/notifications/$id/action');



      return Right(res.statusCode == 200);



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, bool>> markAllNotificationsRead() async {



    try {



      dio.options.headers['Authorization'] = 'Bearer $getToken';



      var res = await dio.post('/notifications/read-all');



      return Right(res.statusCode == 200);



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, bool>> markAllNotificationsActioned() async {



    try {



      dio.options.headers['Authorization'] = 'Bearer $getToken';



      var res = await dio.post('/notifications/action-all');



      return Right(res.statusCode == 200);



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, NotificationItemModel>> createTestNotification() async {



    try {



      dio.options.headers['Authorization'] = 'Bearer $getToken';



      var res = await dio.post('/notifications/test');



      if (res.data is Map && res.data['data'] is Map) {



        return Right(NotificationItemModel.fromJson(



            Map<String, dynamic>.from(res.data['data'] as Map)));



      }



      return const Left({'message': 'Gagal membuat notifikasi uji coba'});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, List<IncidentNewsModel>>> getIncidents({



    int limit = 30,



    String? category,



    String? search,



    bool? isBanner,



    bool? isUpdate,



    int? sinceId,



  }) async {



    try {



      dio.options.headers['Authorization'] = 'Bearer $getToken';



      final params = <String, dynamic>{'limit': limit};



      if (category != null && category.isNotEmpty && category != 'Semua') {



        params['category'] = category;



      }



      if (search != null && search.isNotEmpty) {



        params['search'] = search;



      }



      if (isBanner != null) {



        params['is_banner'] = isBanner;



      }



      if (isUpdate != null) {



        params['is_update'] = isUpdate;



      }



      if (sinceId != null && sinceId > 0) {



        params['since_id'] = sinceId;



      }







      Response res;



      try {



        res = await dio.get('/incidents', queryParameters: params);



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost =



              baseUrl.contains('192.168.') ? 'http://127.0.0.1:7302' : baseUrl;



          final fallbackDio = Dio(BaseOptions(



            baseUrl: '$fallbackHost/api',



            headers: dio.options.headers,



            connectTimeout: const Duration(seconds: 4),



            receiveTimeout: const Duration(seconds: 6),



          ));



          res = await fallbackDio.get('/incidents', queryParameters: params);



        } else {



          rethrow;



        }



      }







      if (res.data is Map && res.data['data'] is List) {



        final list = (res.data['data'] as List)



            .map((item) => IncidentNewsModel.fromJson(



                Map<String, dynamic>.from(item as Map)))



            .toList();



        return Right(list);



      }



      return const Right([]);



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, List<IncidentNewsModel>>> getHomeBanners(



      {int limit = 5}) async {



    try {



      dio.options.headers['Authorization'] = 'Bearer $getToken';



      final params = <String, dynamic>{'limit': limit};







      Response res;



      try {



        res = await dio.get('/incidents/banners', queryParameters: params);



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost =



              baseUrl.contains('192.168.') ? 'http://127.0.0.1:7302' : baseUrl;



          final fallbackDio = Dio(BaseOptions(



            baseUrl: '$fallbackHost/api',



            headers: dio.options.headers,



            connectTimeout: const Duration(seconds: 4),



            receiveTimeout: const Duration(seconds: 6),



          ));



          res = await fallbackDio.get('/incidents/banners',



              queryParameters: params);



        } else {



          rethrow;



        }



      }







      if (res.data is Map && res.data['data'] is List) {



        final list = (res.data['data'] as List)



            .map((item) => IncidentNewsModel.fromJson(



                Map<String, dynamic>.from(item as Map)))



            .toList();



        return Right(list);



      }



      return const Right([]);



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>?>> getPopupAd() async {



    try {



      Response res;



      try {



        res = await dio.get('/ads/popup');



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost =



              baseUrl.contains('192.168.') ? 'http://127.0.0.1:7302' : baseUrl;



          final fallbackDio = Dio(BaseOptions(



            baseUrl: '$fallbackHost/api',



            headers: dio.options.headers,



            connectTimeout: const Duration(seconds: 4),



            receiveTimeout: const Duration(seconds: 6),



          ));



          res = await fallbackDio.get('/ads/popup');



        } else {



          rethrow;



        }



      }







      if (res.data is Map) {



        final data = res.data as Map;



        final hasAd = data['has_ad'] == true;



        if (hasAd && data['data'] != null && data['data'] is Map) {



          return Right(Map<String, dynamic>.from(data['data'] as Map));



        }



      }



      return const Right(null);



    } on DioException catch (err) {



      return Left(errorHandler(err));



    } catch (_) {



      return const Right(null);



    }



  }







  Future<Either<Map, IncidentNewsModel>> getLatestIncident() async {



    try {



      dio.options.headers['Authorization'] = 'Bearer $getToken';



      Response res;



      try {



        res = await dio.get('/incidents/latest');



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost =



              baseUrl.contains('192.168.') ? 'http://127.0.0.1:7302' : baseUrl;



          final fallbackDio = Dio(BaseOptions(



            baseUrl: '$fallbackHost/api',



            headers: dio.options.headers,



            connectTimeout: const Duration(seconds: 4),



            receiveTimeout: const Duration(seconds: 6),



          ));



          res = await fallbackDio.get('/incidents/latest');



        } else {



          rethrow;



        }



      }







      if (res.data is Map && res.data['data'] is Map) {



        return Right(IncidentNewsModel.fromJson(



            Map<String, dynamic>.from(res.data['data'] as Map)));



      }



      return const Left({'message': 'Data insiden tidak ditemukan'});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> getRosterInfo() async {



    try {



      final nik = (PreferenceService.getUser() ??



              PreferenceService.getOfflineNik() ??



              '')



          .trim();



      if (getToken.isNotEmpty) {



        dio.options.headers['Authorization'] = 'Bearer $getToken';



      }



      if (nik.isNotEmpty) {



        dio.options.headers['X-User-Nik'] = nik;



      }



      var res = await dio.get('/roster', queryParameters: {



        if (nik.isNotEmpty) 'nik': nik,



      });



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Format respons roster tidak valid'});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> saveRoster({



    int? id,



    required String tipeRoster,



    required String awalDinas,



    required String akhirDinas,



    String? awalCuti,



    String? akhirCuti,



    String? keterangan,



  }) async {



    try {



      dio.options.headers['Authorization'] = 'Bearer $getToken';



      var payload = {



        'id': id,



        'tipeRoster': tipeRoster,



        'awalDinas': awalDinas,



        'akhirDinas': akhirDinas,



        'awalCuti': awalCuti ?? akhirDinas,



        'akhirCuti': akhirCuti ?? akhirDinas,



        'keterangan': keterangan,



      };



      var res = await dio.post('/roster', data: payload);



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right(



          {'success': true, 'message': 'Roster berhasil disimpan'});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> deleteRoster(int id) async {



    try {



      dio.options.headers['Authorization'] = 'Bearer $getToken';



      var res = await dio.delete('/roster/$id');



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right(



          {'success': true, 'message': 'Roster berhasil dihapus'});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }









  Future<Either<Map, Map<String, dynamic>>> getRosterStatus() async {
    try {
      final nik = (PreferenceService.getUser() ?? PreferenceService.getOfflineNik() ?? '').trim();
      final token = getToken;
      if (token.isNotEmpty) {
        dio.options.headers['Authorization'] = 'Bearer $token';
      }
      if (nik.isNotEmpty) {
        dio.options.headers['X-User-Nik'] = nik;
      }

      Response? res;
      try {
        // Coba GET /roster terlebih dahulu (didukung penuh oleh server produksi live)
        res = await dio.get('/roster', queryParameters: {
          if (nik.isNotEmpty) 'nik': nik,
        });
      } on DioException catch (dioErr) {
        if (dioErr.response?.statusCode == 404 || dioErr.response?.statusCode == 405) {
          // Fallback ke /roster/status jika server versi baru
          res = await dio.get('/roster/status', queryParameters: {
            if (nik.isNotEmpty) 'nik': nik,
          });
        } else {
          rethrow;
        }
      }

      if (res.data is Map) {
        final data = Map<String, dynamic>.from(res.data as Map);

        // Jika server sudah menyertakan field hasConfiguredRoster
        if (data.containsKey('hasConfiguredRoster') && data['hasConfiguredRoster'] != null) {
          return Right(data);
        }

        // Kalkulasi fallback hasConfiguredRoster jika server belum menyertakan flag ini:
        // Karyawan dinyatakan sudah setting jika memiliki activeRoster atau roster terbaru belum kadaluarsa
        final today = DateTime.now();
        final todayDate = DateTime(today.year, today.month, today.day);

        bool hasConfigured = false;
        final activeRoster = data['activeRoster'];
        final latestRoster = data['latestRoster'];

        if (activeRoster != null && activeRoster is Map && activeRoster.isNotEmpty) {
          hasConfigured = true;
        } else if (latestRoster != null && latestRoster is Map && latestRoster['akhirCuti'] != null) {
          final akhirCutiStr = latestRoster['akhirCuti'].toString();
          final akhirCuti = DateTime.tryParse(akhirCutiStr);
          if (akhirCuti != null && !akhirCuti.isBefore(todayDate)) {
            hasConfigured = true;
          }
        } else if (data['history'] is List && (data['history'] as List).isNotEmpty) {
          for (final item in (data['history'] as List)) {
            if (item is Map) {
              final status = (item['status'] ?? item['approvalStatus'] ?? '').toString().toUpperCase();
              if (status == 'REJECTED') continue;
              final akhirCutiStr = (item['akhirCuti'] ?? '').toString();
              final akhirCuti = DateTime.tryParse(akhirCutiStr);
              if (akhirCuti != null && !akhirCuti.isBefore(todayDate)) {
                hasConfigured = true;
                break;
              }
            }
          }
        }

        data['hasConfiguredRoster'] = hasConfigured;
        return Right(data);
      }
      return const Left({'message': 'Format respons status roster tidak valid'});
    } on DioException catch (err) {
      return Left(errorHandler(err));
    }
  }

  Future<Either<Map, Map<String, dynamic>>> saveRosterWithReinduksi(
      Map<String, dynamic> payload) async {
    try {
      final nik = (PreferenceService.getUser() ?? PreferenceService.getOfflineNik() ?? '').trim();
      final token = getToken;
      if (token.isNotEmpty) {
        dio.options.headers['Authorization'] = 'Bearer $token';
      }
      if (nik.isNotEmpty) {
        dio.options.headers['X-User-Nik'] = nik;
      }

      Response? res;
      try {
        res = await dio.post('/roster/save-with-reinduksi',
            data: payload,
            queryParameters: {
              if (nik.isNotEmpty) 'nik': nik,
            });
      } on DioException catch (dioErr) {
        if (dioErr.response?.statusCode == 404 || dioErr.response?.statusCode == 405) {
          // Fallback ke POST /roster
          res = await dio.post('/roster',
              data: payload,
              queryParameters: {
                if (nik.isNotEmpty) 'nik': nik,
              });
        } else {
          rethrow;
        }
      }

      if (res.data is Map) {
        return Right(Map<String, dynamic>.from(res.data as Map));
      }
      return const Right(
          {'success': true, 'message': 'Roster dan Re-Induksi berhasil disimpan'});
    } on DioException catch (err) {
      return Left(errorHandler(err));
    }
  }

  Future<Either<Map, List<dynamic>>> getPendingReinduksiApprovals() async {
    try {
      final nik = (PreferenceService.getUser() ?? PreferenceService.getOfflineNik() ?? '').trim();
      final token = getToken;
      if (token.isNotEmpty) {
        dio.options.headers['Authorization'] = 'Bearer $token';
      }
      if (nik.isNotEmpty) {
        dio.options.headers['X-User-Nik'] = nik;
      }
      var res = await dio.get('/roster/reinduksi/pending-approvals', queryParameters: {
        if (nik.isNotEmpty) 'nik': nik,
      });
      if (res.data is Map && res.data['data'] is List) {
        return Right(res.data['data'] as List<dynamic>);
      }
      return const Right([]);
    } on DioException catch (err) {
      return Left(errorHandler(err));
    }
  }

  Future<Either<Map, Map<String, dynamic>>> getReinduksiDetail(int id) async {
    try {
      final nik = (PreferenceService.getUser() ?? PreferenceService.getOfflineNik() ?? '').trim();
      final token = getToken;
      if (token.isNotEmpty) {
        dio.options.headers['Authorization'] = 'Bearer $token';
      }
      if (nik.isNotEmpty) {
        dio.options.headers['X-User-Nik'] = nik;
      }
      var res = await dio.get('/roster/reinduksi/$id', queryParameters: {
        if (nik.isNotEmpty) 'nik': nik,
      });
      if (res.data is Map && res.data['data'] is Map) {
        return Right(Map<String, dynamic>.from(res.data['data'] as Map));
      }
      return const Left({'message': 'Data Re-Induksi tidak ditemukan'});
    } on DioException catch (err) {
      return Left(errorHandler(err));
    }
  }

  Future<Either<Map, Map<String, dynamic>>> actionReinduksi({
    required int reinduksiId,
    required String action,
    String? notes,
    String? signaturePengawas,
  }) async {
    try {
      final nik = (PreferenceService.getUser() ?? PreferenceService.getOfflineNik() ?? '').trim();
      final token = getToken;
      if (token.isNotEmpty) {
        dio.options.headers['Authorization'] = 'Bearer $token';
      }
      if (nik.isNotEmpty) {
        dio.options.headers['X-User-Nik'] = nik;
      }
      var res = await dio.post('/roster/reinduksi/action',
          data: {
            'reinduksiId': reinduksiId,
            'action': action,
            'notes': notes,
            'signaturePengawas': signaturePengawas,
          },
          queryParameters: {
            if (nik.isNotEmpty) 'nik': nik,
          });
      if (res.data is Map) {
        return Right(Map<String, dynamic>.from(res.data as Map));
      }
      return const Right({'success': true, 'message': 'Persetujuan berhasil diproses'});
    } on DioException catch (err) {
      return Left(errorHandler(err));
    }
  }

  Future<Either<Map, Map<String, dynamic>>> getSafeMapPoints(



      {int? month, int? year}) async {



    try {



      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {



        dio.options.headers['Authorization'] = 'Bearer $getToken';



      }



      Response res;



      try {



        res = await dio.get('/api/performance/safemap', queryParameters: {



          if (month != null) 'month': month,



          if (year != null) 'year': year,



        });



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.type == DioExceptionType.unknown ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost =



              baseUrl.contains('192.168.') ? 'http://127.0.0.1:7302' : baseUrl;



          final fallbackDio = Dio(BaseOptions(



            baseUrl: fallbackHost,



            headers: dio.options.headers,



            connectTimeout: const Duration(seconds: 4),



          ));



          res = await fallbackDio



              .get('/api/performance/safemap', queryParameters: {



            if (month != null) 'month': month,



            if (year != null) 'year': year,



          });



        } else {



          rethrow;



        }



      }



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> getDepartmentLeague({



    int? year,



    int? month,



    int? companyId,



  }) async {



    try {



      Response res;



      try {



        res = await dio.get('/performance/league', queryParameters: {



          if (month != null) 'month': month,



          if (year != null) 'year': year,



          if (companyId != null) 'companyId': companyId,



        });



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.type == DioExceptionType.unknown ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost =



              baseUrl.contains('192.168.') ? 'http://127.0.0.1:7302' : baseUrl;



          final fallbackDio = Dio(BaseOptions(



            baseUrl: '$fallbackHost/api',



            headers: dio.options.headers,



            connectTimeout: const Duration(seconds: 6),



          ));



          res = await fallbackDio.get('/performance/league', queryParameters: {



            if (month != null) 'month': month,



            if (year != null) 'year': year,



            if (companyId != null) 'companyId': companyId,



          });



        } else {



          rethrow;



        }



      }



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> getDepartmentSquad({



    String? nik,



    String? departmentName,



    int? year,



    int? month,



    int? companyId,



  }) async {



    try {



      Response res;



      final qParams = <String, dynamic>{



        if (nik != null && nik.isNotEmpty) 'nik': nik,



        if (departmentName != null && departmentName.isNotEmpty)



          'departmentName': departmentName,



        if (month != null) 'month': month,



        if (year != null) 'year': year,



        if (companyId != null) 'companyId': companyId,



      };



      try {



        res = await dio.get('/performance/department-squad',



            queryParameters: qParams);



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.type == DioExceptionType.unknown ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost =



              baseUrl.contains('192.168.') ? 'http://127.0.0.1:7302' : baseUrl;



          final fallbackDio = Dio(BaseOptions(



            baseUrl: '$fallbackHost/api',



            headers: dio.options.headers,



            connectTimeout: const Duration(seconds: 6),



          ));



          res = await fallbackDio.get('/performance/department-squad',



              queryParameters: qParams);



        } else {



          rethrow;



        }



      }



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> getActionTracker({



    String? nik,



    String? filter,



    String? status,



    String? type,



    String? search,



    String? startDate,



    String? endDate,



    int limit = 150,



  }) async {



    try {



      Response res;



      final qParams = <String, dynamic>{



        if (nik != null && nik.isNotEmpty) 'nik': nik,



        if (filter != null && filter.isNotEmpty) 'filter': filter,



        if (status != null && status.isNotEmpty) 'status': status,



        if (type != null && type.isNotEmpty) 'type': type,



        if (search != null && search.isNotEmpty) 'search': search,



        if (startDate != null && startDate.isNotEmpty) 'startDate': startDate,



        if (endDate != null && endDate.isNotEmpty) 'endDate': endDate,



        'limit': limit,



      };



      try {



        res = await dio.get('/performance/action-tracker',



            queryParameters: qParams);



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.type == DioExceptionType.unknown ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost =



              baseUrl.contains('192.168.') ? 'http://127.0.0.1:7302' : baseUrl;



          final fallbackDio = Dio(BaseOptions(



            baseUrl: '$fallbackHost/api',



            headers: dio.options.headers,



            connectTimeout: const Duration(seconds: 6),



          ));



          res = await fallbackDio.get('/performance/action-tracker',



              queryParameters: qParams);



        } else {



          rethrow;



        }



      }



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> updateActionPlan({



    required int id,



    required String status,



    String? pic,



    String? nikPic,



    String? departemenPic,



    String? rencanaPerbaikan,



    String? perbaikan,



    String? photoPath,



  }) async {



    try {



      _restoreStoredToken();



      final token = getToken;



      if (token.isNotEmpty) {



        dio.options.headers['Authorization'] = 'Bearer $token';



      }







      final mapData = <String, dynamic>{



        'id': id.toString(),



        'action_id': id.toString(),



        'status': status,



        if (pic != null) 'pic': pic,



        if (nikPic != null) ...{



          'nik_pic': nikPic,



          'nikPic': nikPic,



        },



        if (departemenPic != null) ...{



          'departemen_pic': departemenPic,



          'departemenPic': departemenPic,



        },



        if (rencanaPerbaikan != null) 'rencana_perbaikan': rencanaPerbaikan,



        if (perbaikan != null) 'perbaikan': perbaikan,



      };







      if (photoPath != null && photoPath.isNotEmpty) {



        mapData['repair_image'] = await MultipartFile.fromFile(



          photoPath,



          filename: 'repair_${DateTime.now().millisecondsSinceEpoch}.jpg',



        );



      }







      final formData = FormData.fromMap(mapData);



      Response res;



      try {



        res = await dio.post('/action/hazard', data: formData);



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.type == DioExceptionType.unknown ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost =



              baseUrl.contains('192.168.') ? 'http://127.0.0.1:7302' : baseUrl;



          final fallbackDio = Dio(BaseOptions(



            baseUrl: '$fallbackHost/api',



            headers: {



              ...dio.options.headers,



              if (token.isNotEmpty) 'Authorization': 'Bearer $token',



            },



            connectTimeout: const Duration(seconds: 10),



          ));



          final retryFormData = FormData.fromMap({



            ...mapData,



            if (photoPath != null && photoPath.isNotEmpty)



              'repair_image': await MultipartFile.fromFile(



                photoPath,



                filename: 'repair_${DateTime.now().millisecondsSinceEpoch}.jpg',



              ),



          });



          res = await fallbackDio.post('/action/hazard', data: retryFormData);



        } else {



          rethrow;



        }



      }



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (err) {



      debugPrint(



          '[ApiService] updateActionPlan DioException: ${err.message}, code=${err.response?.statusCode}, data=${err.response?.data}');



      return Left(errorHandler(err));



    } catch (e) {



      debugPrint('[ApiService] updateActionPlan Exception: $e');



      return Left({'message': 'Gagal memperbarui Action Plan: $e'});



    }



  }







  Future<Either<Map, Map<String, dynamic>>> reassignActionPlan({



    required int actionId,



    required String newNik,



    required String newNama,



    String? newDepartemen,



    required String keterangan,



  }) async {



    try {



      _restoreStoredToken();



      final token = getToken;



      if (token.isNotEmpty) {



        dio.options.headers['Authorization'] = 'Bearer $token';



      }







      final payload = {



        'action_id': actionId,



        'id': actionId,



        'new_nik': newNik,



        'new_nama': newNama,



        'new_departemen': newDepartemen ?? '',



        'keterangan': keterangan,



        'alasan': keterangan,



        'reassign_note': keterangan,



      };







      Response res;



      try {



        res = await dio.post('/action-plan/reassign', data: payload);



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.type == DioExceptionType.unknown ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost =



              baseUrl.contains('192.168.') ? 'http://127.0.0.1:7302' : baseUrl;



          final fallbackDio = Dio(BaseOptions(



            baseUrl: '$fallbackHost/api',



            headers: {



              ...dio.options.headers,



              if (token.isNotEmpty) 'Authorization': 'Bearer $token',



            },



            connectTimeout: const Duration(seconds: 10),



          ));



          res = await fallbackDio.post('/action-plan/reassign', data: payload);



        } else {



          rethrow;



        }



      }







      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (err) {



      debugPrint(



          '[ApiService] reassignActionPlan DioException: ${err.message}, code=${err.response?.statusCode}, data=${err.response?.data}');



      return Left(errorHandler(err));



    } catch (e) {



      debugPrint('[ApiService] reassignActionPlan Exception: $e');



      return Left({'message': 'Gagal mengalihkan Action Plan: $e'});



    }



  }







  Future<Either<Map, Map<String, dynamic>>> closeHazardFromSafeMap({



    required int id,



    required String action,



    String? photoPath,



  }) async {



    try {



      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {



        dio.options.headers['Authorization'] = 'Bearer $getToken';



      }



      var formData = FormData.fromMap({



        'id': id,



        'action': action,



        'perbaikan': action,



      });



      if (photoPath != null && photoPath.isNotEmpty) {



        formData.files.add(MapEntry(



          'foto_perbaikan',



          await MultipartFile.fromFile(photoPath),



        ));



      }



      Response res;



      try {



        res = await dio.post('/api/performance/safemap/close-hazard',



            data: formData);



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.type == DioExceptionType.unknown ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost =



              baseUrl.contains('192.168.') ? 'http://127.0.0.1:7302' : baseUrl;



          final fallbackDio = Dio(BaseOptions(



            baseUrl: fallbackHost,



            headers: dio.options.headers,



            connectTimeout: const Duration(seconds: 4),



          ));



          res = await fallbackDio.post('/api/performance/safemap/close-hazard',



              data: formData);



        } else {



          rethrow;



        }



      }



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> reportFakeHazard({



    required int id,



    required String reason,



    String? photoPath,



    double? latitude,



    double? longitude,



    double? distance,



  }) async {



    try {



      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {
        dio.options.headers['Authorization'] = 'Bearer $getToken';
      }



      final auth = PreferenceService.getAuth();



      final profile = PreferenceService.getProfile();



      final nik = profile?.noNik ?? PreferenceService.getOfflineNik() ?? '';



      final nama = profile?.namaLengkap ?? auth?.user?.name ?? '';



      final dept = profile?.depart ?? '';



      final comp = profile?.company ?? '';







      var formData = FormData.fromMap({



        'id': id,



        'hazard_id': id,



        'reason': reason,



        'alasan': reason,



        'reporter_nik': nik,



        'reporter_name': nama,



        'reporter_dept': dept,



        'reporter_company': comp,



        if (latitude != null) 'latitude': latitude,



        if (longitude != null) 'longitude': longitude,



        if (distance != null) 'distance': distance,



      });



      if (photoPath != null && photoPath.isNotEmpty) {



        formData.files.add(MapEntry(



          'photo',



          await MultipartFile.fromFile(photoPath),



        ));



      }



      Response res;



      try {



        res = await dio.post('/api/performance/safemap/report-fake',



            data: formData);



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.type == DioExceptionType.unknown ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost =



              baseUrl.contains('192.168.') ? 'http://127.0.0.1:7302' : baseUrl;



          final fallbackDio = Dio(BaseOptions(



            baseUrl: fallbackHost,



            headers: dio.options.headers,



            connectTimeout: const Duration(seconds: 4),



          ));



          res = await fallbackDio.post('/api/performance/safemap/report-fake',



              data: formData);



        } else {



          rethrow;



        }



      }



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> getHazardHub({



    String? filter,



    String? search,



  }) async {



    try {



      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {



        dio.options.headers['Authorization'] = 'Bearer $getToken';



      }



      final params = <String, dynamic>{};



      if (filter != null && filter.isNotEmpty) params['filter'] = filter;



      if (search != null && search.isNotEmpty) params['search'] = search;







      Response res;



      try {



        res = await dio.get('/hazard/hub', queryParameters: params);



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.type == DioExceptionType.unknown ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost = baseUrl.contains('192.168.')



              ? 'http://127.0.0.1:7302/api'



              : '$baseUrl/api';



          final fallbackDio = Dio(BaseOptions(



            baseUrl: fallbackHost,



            headers: dio.options.headers,



            connectTimeout: const Duration(seconds: 4),



          ));



          res = await fallbackDio.get('/hazard/hub', queryParameters: params);



        } else {



          rethrow;



        }



      }







      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> createHazardReport(



    Map<String, dynamic> fields, {



    File? fotoTemuan,



    File? fotoPerbaikan,



  }) async {



    try {



      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {



        dio.options.headers['Authorization'] = 'Bearer $getToken';



      }



      var formData = FormData.fromMap(fields);







      if (fotoTemuan != null && await fotoTemuan.exists()) {



        formData.files.add(MapEntry(



          'foto_temuan',



          await MultipartFile.fromFile(fotoTemuan.path),



        ));



      }



      if (fotoPerbaikan != null && await fotoPerbaikan.exists()) {



        formData.files.add(MapEntry(



          'foto_perbaikan',



          await MultipartFile.fromFile(fotoPerbaikan.path),



        ));



      }







      Response res;



      try {



        res = await dio.post('/hazard/create', data: formData);



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.type == DioExceptionType.unknown ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost = baseUrl.contains('192.168.')



              ? 'http://127.0.0.1:7302/api'



              : '$baseUrl/api';



          final fallbackDio = Dio(BaseOptions(



            baseUrl: fallbackHost,



            headers: dio.options.headers,



            connectTimeout: const Duration(seconds: 6),



          ));



          res = await fallbackDio.post('/hazard/create', data: formData);



        } else {



          rethrow;



        }



      }







      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> closeHazardDirect(



    int id,



    String tindakanPerbaikan, {



    String? closeMode,



    File? fotoPerbaikan,



  }) async {



    try {



      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {



        dio.options.headers['Authorization'] = 'Bearer $getToken';



      }



      var formDataMap = <String, dynamic>{



        'id': id.toString(),



        'tindakan_perbaikan': tindakanPerbaikan,



        'perbaikan': tindakanPerbaikan,



        'close_note': tindakanPerbaikan,



      };



      if (closeMode != null && closeMode.isNotEmpty) {



        formDataMap['close_mode'] = closeMode;



      }



      var formData = FormData.fromMap(formDataMap);







      if (fotoPerbaikan != null && await fotoPerbaikan.exists()) {



        formData.files.add(MapEntry(



          'foto_perbaikan',



          await MultipartFile.fromFile(fotoPerbaikan.path),



        ));



      }







      Response res;



      try {



        res = await dio.post('/hazard/close', data: formData);



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.type == DioExceptionType.unknown ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost = baseUrl.contains('192.168.')



              ? 'http://127.0.0.1:7302/api'



              : '$baseUrl/api';



          final fallbackDio = Dio(BaseOptions(



            baseUrl: fallbackHost,



            headers: dio.options.headers,



            connectTimeout: const Duration(seconds: 6),



          ));



          res = await fallbackDio.post('/hazard/close', data: formData);



        } else {



          rethrow;



        }



      }







      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> reassignHazardPja(



    int id,



    String newNik,



    String newNama,



    String newDept,



    String keterangan,



  ) async {



    try {



      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {



        dio.options.headers['Authorization'] = 'Bearer $getToken';



      }



      final payload = {



        'id': id,



        'newNik': newNik,



        'newNama': newNama,



        'newDepartemen': newDept,



        'keterangan': keterangan,



      };







      Response res;



      try {



        res = await dio.post('/hazard/reassign', data: jsonEncode(payload));



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.type == DioExceptionType.unknown ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost = baseUrl.contains('192.168.')



              ? 'http://127.0.0.1:7302/api'



              : '$baseUrl/api';



          final fallbackDio = Dio(BaseOptions(



            baseUrl: fallbackHost,



            headers: dio.options.headers,



            connectTimeout: const Duration(seconds: 6),



          ));



          res = await fallbackDio.post('/hazard/reassign',



              data: jsonEncode(payload));



        } else {



          rethrow;



        }



      }







      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> updateHazardReport(
    int id,
    Map<String, dynamic> fields, {
    File? fotoTemuan,
    File? fotoPerbaikan,
  }) async {
    try {
      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {
        dio.options.headers['Authorization'] = 'Bearer $getToken';
      }
      final formData = FormData.fromMap(fields);
      if (fotoTemuan != null && await fotoTemuan.exists()) {
        formData.files.add(MapEntry('foto_temuan', await MultipartFile.fromFile(fotoTemuan.path)));
      }
      if (fotoPerbaikan != null && await fotoPerbaikan.exists()) {
        formData.files.add(MapEntry('foto_perbaikan', await MultipartFile.fromFile(fotoPerbaikan.path)));
      }
      final res = await dio.put('/hazard/$id', data: formData);
      if (res.data is Map) {
        return Right(Map<String, dynamic>.from(res.data as Map));
      }
      return const Right({'status': true});
    } on DioException catch (err) {
      return Left(errorHandler(err));
    }
  }

  Future<bool> updateBbs(int syncId, Map<String, dynamic> values, {String? photoPath}) async {
    try {
      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {
        dio.options.headers['Authorization'] = 'Bearer $getToken';
      }
      final form = FormData.fromMap(values);
      if (photoPath != null && photoPath.isNotEmpty) {
        final f = File(photoPath);
        if (await f.exists()) {
          form.files.add(MapEntry('foto', await MultipartFile.fromFile(f.path)));
        }
      }
      final res = await dio.put('/tran/bbs/$syncId', data: form);
      return res.statusCode != null && res.statusCode! >= 200 && res.statusCode! < 300;
    } catch (_) {
      return false;
    }
  }

  Future<bool> deleteBbs(int syncId) async {
    try {
      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {
        dio.options.headers['Authorization'] = 'Bearer $getToken';
      }
      final res = await dio.delete('/tran/bbs/$syncId');
      return res.statusCode != null && res.statusCode! >= 200 && res.statusCode! < 300;
    } catch (_) {
      return false;
    }
  }

  Future<Either<Map, Map<String, dynamic>>> deleteHazardDirect(int id) async {



    try {



      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {



        dio.options.headers['Authorization'] = 'Bearer $getToken';



      }







      Response res;



      try {



        res = await dio.delete('/hazard/$id');



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.type == DioExceptionType.unknown ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost = baseUrl.contains('192.168.')



              ? 'http://127.0.0.1:7302/api'



              : '$baseUrl/api';



          final fallbackDio = Dio(BaseOptions(



            baseUrl: fallbackHost,



            headers: dio.options.headers,



            connectTimeout: const Duration(seconds: 4),



          ));



          res = await fallbackDio.delete('/hazard/$id');



        } else {



          rethrow;



        }



      }







      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, List<Map<String, dynamic>>>> searchPja(String query,
      {String? area, bool lintasPerusahaan = true}) async {
    try {
      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {
        dio.options.headers['Authorization'] = 'Bearer ';
      }

      final params = <String, dynamic>{
        'q': query,
        'lintasPerusahaan': lintasPerusahaan.toString(),
        if (area != null && area.trim().isNotEmpty) 'area': area.trim(),
      };







      Response res;



      try {



        res = await dio.get('/hazard/search-pja', queryParameters: params);



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.type == DioExceptionType.unknown ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost = baseUrl.contains('192.168.')



              ? 'http://127.0.0.1:7302/api'



              : '$baseUrl/api';



          final fallbackDio = Dio(BaseOptions(



            baseUrl: fallbackHost,



            headers: dio.options.headers,



            connectTimeout: const Duration(seconds: 4),



          ));



          res = await fallbackDio.get('/hazard/search-pja',



              queryParameters: params);



        } else {



          rethrow;



        }



      }







      if (res.data is Map && (res.data as Map)['data'] is List) {



        final list = ((res.data as Map)['data'] as List)



            .map((e) => Map<String, dynamic>.from(e as Map))



            .toList();



        return Right(list);



      }



      return const Right([]);



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> takeUpHazard(int id,



      {String? note}) async {



    try {



      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {



        dio.options.headers['Authorization'] = 'Bearer $getToken';



      }



      final payload = {



        'id': id,



        'note': note ?? '',



      };







      final res = await dio.post('/hazard/take-up', data: payload);



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({'success': true});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, List<Map<String, dynamic>>>> getSafeMapHazardPoints({



    int days = 30,



    bool onlyOpen = true,



    int limit = 80,



    double? lat,



    double? lon,



  }) async {



    try {



      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {



        dio.options.headers['Authorization'] = 'Bearer $getToken';



      }







      final params = <String, dynamic>{



        'days': days,



        'onlyOpen': onlyOpen,



        'limit': limit,



      };



      if (lat != null && lon != null) {



        params['userLat'] = lat;



        params['userLon'] = lon;



      }







      Response res;



      try {



        res = await dio.get('/performance/safemap', queryParameters: params);



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.type == DioExceptionType.unknown ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost = baseUrl.contains('192.168.')



              ? 'http://127.0.0.1:7302/api'



              : '$baseUrl/api';



          final fallbackDio = Dio(BaseOptions(



            baseUrl: fallbackHost,



            headers: dio.options.headers,



            connectTimeout: const Duration(seconds: 6),



          ));



          res = await fallbackDio.get('/performance/safemap',



              queryParameters: params);



        } else {



          rethrow;



        }



      }







      if (res.data is Map) {



        final dataMap = res.data['data'];



        if (dataMap is Map && dataMap['hazardPoints'] is List) {



          final list = (dataMap['hazardPoints'] as List)



              .map((e) => Map<String, dynamic>.from(e as Map))



              .toList();



          return Right(list);



        }



      }



      return const Right([]);



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> getHazardDetailById(int id) async {



    try {



      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {



        dio.options.headers['Authorization'] = 'Bearer $getToken';



      }







      Response res;



      try {



        res = await dio.get('/performance/safemap/hazard/$id');



      } on DioException catch (dioErr) {



        if (dioErr.type == DioExceptionType.connectionTimeout ||



            dioErr.type == DioExceptionType.connectionError ||



            dioErr.type == DioExceptionType.unknown ||



            dioErr.response?.statusCode == 404) {



          final fallbackHost = baseUrl.contains('192.168.')



              ? 'http://127.0.0.1:7302/api'



              : '$baseUrl/api';



          final fallbackDio = Dio(BaseOptions(



            baseUrl: fallbackHost,



            headers: dio.options.headers,



            connectTimeout: const Duration(seconds: 6),



          ));



          res = await fallbackDio.get('/performance/safemap/hazard/$id');



        } else {



          rethrow;



        }



      }







      if (res.data is Map && res.data['data'] is Map) {



        return Right(Map<String, dynamic>.from(res.data['data'] as Map));



      }



      return const Right({});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, List<dynamic>>> getAttendanceEvents() async {



    final token = getToken;



    if (token.isNotEmpty) {



      dio.options.headers['Authorization'] = 'Bearer $token';



    }



    try {



      var con = await Connectivity().checkConnectivity();



      if (con.contains(ConnectivityResult.wifi) == false &&



          con.contains(ConnectivityResult.mobile) == false &&



          con.contains(ConnectivityResult.ethernet) == false) {



        return const Left({'message': 'No internet access!'});



      }







      var res = await dio.get('/qr/events');



      if (res.data is Map && res.data['data'] is List) {



        return Right(res.data['data'] as List<dynamic>);



      }



      return const Right([]);



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> scanAttendanceQr({



    required String code,



    double? latitude,



    double? longitude,



    double? accuracy,



    String? scanType,



  }) async {



    final token = getToken;



    if (token.isNotEmpty) {



      dio.options.headers['Authorization'] = 'Bearer $token';



    }



    try {



      var con = await Connectivity().checkConnectivity();



      if (con.contains(ConnectivityResult.wifi) == false &&



          con.contains(ConnectivityResult.mobile) == false &&



          con.contains(ConnectivityResult.ethernet) == false &&



          con.contains(ConnectivityResult.vpn) == false) {



        return _scanQrFromOfflineCache(code, scanType);



      }







      final payload = <String, dynamic>{



        'code': code.trim(),



        'scanType': scanType ?? 'Absen Acara',



        'latitude': latitude,



        'longitude': longitude,



        'accuracy': accuracy,



      };







      var res = await dio.post('$baseUrl/api/qr/scan', data: json.encode(payload));



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (err) {



      // Koneksi bisa putus di lapangan setelah dataset lokal sudah tersedia.



      // Jangan menghalangi scan Mine Permit/SIMPER hanya karena API tidak aktif.



      final offline = await _scanQrFromOfflineCache(code, scanType);



      if (offline.isRight()) return offline;



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> _scanQrFromOfflineCache(



      String code, String? scanType) async {



    try {



      final db = DatabaseService();



      // Offline tidak pernah menjadi jalur bypass. Tanpa keputusan hak akses



      // dari server untuk akun yang sama, data lokal tidak boleh dibuka.



      final permissions = PreferenceService.getScanPermissions();



      if (permissions == null) {



        return const Right({



          'status': false,



          'actionType': 'Denied',



          'data': {'module': 'Pemindaian offline'},



          'message':



              'Akses pemindaian belum diverifikasi untuk akun ini. Sambungkan internet lalu masuk kembali.',



        });



      }



      final target = (scanType ?? '').toLowerCase();



      final wantsSimper = target.contains('simper');



      final wantsPermit = target.contains('permit') || target.contains('mine');



      final canScanPermit = permissions['can_scan_minepermit'] == true;



      final canScanSimper = permissions['can_scan_simper'] == true;







      Map<String, dynamic>? permit;



      Map<String, dynamic>? simper;



      if (!wantsSimper) permit = await db.getOfflinePermitByQr(code);



      if (!wantsPermit && permit == null) {



        simper = await db.getOfflineSimperByQr(code);



      }



      if (wantsSimper) simper = await db.getOfflineSimperByQr(code);



      if (wantsPermit) permit = await db.getOfflinePermitByQr(code);







      if (permit != null) {



        if (permit['is_employee_directory_only'] == true) {



          if (!canScanPermit && !canScanSimper) {



            return const Right({



              'status': false,



              'actionType': 'Denied',



              'data': {



                'module': 'Pemindaian data karyawan',



                'required_permission': 'Hak scan Mine Permit atau SIMPER',



              },



              'message':



                  'Anda tidak memiliki otorisasi untuk memindai data karyawan.',



            });



          }



          return Right({



            'status': true,



            'message': 'Data karyawan ditemukan dari master offline perangkat.',



            'actionType': 'EmployeeOffline',



            'data': permit,



          });



        }



        if (!canScanPermit) {



          return const Right({



            'status': false,



            'actionType': 'Denied',



            'data': {



              'module': 'Mine Permit',



              'required_permission': 'Hak scan Mine Permit',



            },



            'message':



                'Anda tidak memiliki otorisasi untuk memindai Mine Permit.',



          });



        }



        return Right({



          'status': true,



          'message': 'Mine Permit diverifikasi dari data offline perangkat.',



          'actionType': 'MinePermit',



          'data': permit,



        });



      }



      if (simper != null) {



        if (!canScanSimper) {



          return const Right({



            'status': false,



            'actionType': 'Denied',



            'data': {



              'module': 'SIMPER',



              'required_permission': 'Hak scan SIMPER',



            },



            'message': 'Anda tidak memiliki otorisasi untuk memindai SIMPER.',



          });



        }



        return Right({



          'status': true,



          'message': 'SIMPER diverifikasi dari data offline perangkat.',



          'actionType': 'Simper',



          'data': simper,



        });



      }







      final employee = await db.getOfflineEmployeeByQr(code);



      if (employee != null) {



        if (!canScanPermit && !canScanSimper) {



          return const Right({



            'status': false,



            'actionType': 'Denied',



            'message':



                'Anda tidak memiliki otorisasi untuk pemindaian data karyawan.',



          });



        }



        return Right({



          'status': true,



          'message': 'Data karyawan ditemukan dari master offline perangkat.',



          'actionType': 'EmployeeOffline',



          'data': employee,



        });



      }







      final permitCount = await db.getOfflinePermitCount();



      final simperCount = await db.getOfflineSimperCount();



      final hasCache = permitCount > 0 || simperCount > 0;



      return Left({



        'isOffline': true,



        'message': hasCache



            ? 'Kode tidak ditemukan pada data offline perangkat.'



            : 'Data offline Mine Permit/SIMPER belum tersimpan. Sambungkan internet lalu buka Sinkronisasi Data sekali untuk mengunduh data scan offline.',



      });



    } catch (e) {



      return const Left({



        'isOffline': true,



        'message':



            'Data offline belum siap. Sambungkan internet lalu lakukan Sinkronisasi Data.',



      });



    }



  }







  Future<Either<Map, List<dynamic>>> getSimperOfflineDataset({void Function(int count, int total)? onReceiveProgress}) async {



    final token = getToken;



    final headers = <String, dynamic>{



      'Accept': 'application/json',



      if (token.isNotEmpty && !token.startsWith('offline_token_'))



        'Authorization': 'Bearer $token',



    };



    // Ikuti endpoint aktif. Saat debug dengan API_BASE_URL lokal, dataset



    // wajib diambil dari backend lokal tersebut, bukan diam-diam dari



    // production. Release tanpa dart-define tetap memprioritaskan production.



    final targets = _buildCandidateUrls('/qr/simper/offline-dataset');



    for (final url in targets) {



      try {



        debugPrint('[ApiService] Mengunduh SIMPER offline dari: ' + url);



        final client = Dio(BaseOptions(



          headers: headers,



          connectTimeout: const Duration(seconds: 15),



          receiveTimeout: const Duration(seconds: 60),



          responseType: ResponseType.json,



        ));



        final res = await client.get(url, onReceiveProgress: onReceiveProgress);



        if (res.statusCode == 200 &&



            res.data is Map &&



            res.data['data'] is List) {



          final count = (res.data['data'] as List).length;



          debugPrint('[ApiService] Sukses mengunduh SIMPER offline dari ' +



              url +



              ' total: ' +



              count.toString());



          return Right(res.data['data'] as List<dynamic>);



        }



      } catch (e) {



        debugPrint(



            '[ApiService] Gagal SIMPER ' + url + ' error: ' + e.toString());



      }



    }



    return const Left({'message': 'Gagal mengunduh dataset SIMPER offline'});



  }







  Future<Either<Map, List<dynamic>>> getPermitOfflineDataset({void Function(int count, int total)? onReceiveProgress}) async {



    final token = getToken;



    final headers = <String, dynamic>{



      'Accept': 'application/json',



      if (token.isNotEmpty && !token.startsWith('offline_token_'))



        'Authorization': 'Bearer $token',



    };



    // Sama dengan SIMPER: hormati API_BASE_URL yang dipakai build debug.



    final targets = _buildCandidateUrls('/qr/permit/offline-dataset');



    for (final url in targets) {



      try {



        debugPrint('[ApiService] Mengunduh Permit offline dari: ' + url);



        final client = Dio(BaseOptions(



          headers: headers,



          connectTimeout: const Duration(seconds: 15),



          receiveTimeout: const Duration(seconds: 90),



          responseType: ResponseType.json,



        ));



        final res = await client.get(url, onReceiveProgress: onReceiveProgress);



        if (res.statusCode == 200 &&



            res.data is Map &&



            res.data['data'] is List) {



          final count = (res.data['data'] as List).length;



          debugPrint('[ApiService] Sukses mengunduh Permit offline dari ' +



              url +



              ' total: ' +



              count.toString());



          return Right(res.data['data'] as List<dynamic>);



        }



      } catch (e) {



        debugPrint(



            '[ApiService] Gagal Permit ' + url + ' error: ' + e.toString());



      }



    }



    return const Left(



        {'message': 'Gagal mengunduh dataset Mine Permit offline'});



  }







  Future<Either<Map, List<dynamic>>> getAttendanceHistory() async {



    final token = getToken;



    if (token.isNotEmpty) {



      dio.options.headers['Authorization'] = 'Bearer $token';



    }



    try {



      var con = await Connectivity().checkConnectivity();



      if (con.contains(ConnectivityResult.wifi) == false &&



          con.contains(ConnectivityResult.mobile) == false &&



          con.contains(ConnectivityResult.ethernet) == false) {



        return const Left({'message': 'No internet access!'});



      }







      var res = await dio.get('/qr/history');



      if (res.data is Map && res.data['data'] is List) {



        return Right(res.data['data'] as List<dynamic>);



      }



      return const Right([]);



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> getMyScanPermissions() async {



    final token = getToken;



    if (token.isNotEmpty) {



      dio.options.headers['Authorization'] = 'Bearer $token';



    }



    try {



      var con = await Connectivity().checkConnectivity();



      if (con.contains(ConnectivityResult.wifi) == false &&



          con.contains(ConnectivityResult.mobile) == false &&



          con.contains(ConnectivityResult.ethernet) == false) {



        return const Left({'message': 'No internet access!'});



      }







      final targets = _buildCandidateUrls('/api/qr/my-permissions');
      Response? res;
      for (final target in targets) {
        try {
          final candidateRes = await dio.get(
            target,
            options: Options(
              headers: {
                if (token.isNotEmpty) 'Authorization': 'Bearer $token',
              },
            ),
          );
          if (candidateRes.statusCode != null &&
              candidateRes.statusCode! >= 200 &&
              candidateRes.statusCode! < 300) {
            res = candidateRes;
            break;
          }
        } catch (_) {}
      }
      res ??= await dio.get('$baseUrl/api/qr/my-permissions');



      if (res.data is Map && res.data['data'] is Map) {



        final permissions = Map<String, dynamic>.from(res.data['data'] as Map);



        await PreferenceService.setScanPermissions(permissions);



        return Right(permissions);



      }



      return const Right({});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> getPermitViolationMaster() async {



    final token = getToken;



    if (token.isNotEmpty) {



      dio.options.headers['Authorization'] = 'Bearer $token';



    }



    try {



      var con = await Connectivity().checkConnectivity();



      if (con.contains(ConnectivityResult.wifi) == false &&



          con.contains(ConnectivityResult.mobile) == false &&



          con.contains(ConnectivityResult.ethernet) == false) {



        return const Left({'message': 'No internet access!'});



      }







      var res = await dio.get('/qr/permit/violation-master');



      if (res.data is Map && res.data['data'] is Map) {



        return Right(Map<String, dynamic>.from(res.data['data'] as Map));



      }



      return const Right({});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }







  Future<Either<Map, Map<String, dynamic>>> uploadPermitViolationPhoto(
      File file) async {
    final token = getToken;
    if (token.isNotEmpty) {
      dio.options.headers['Authorization'] = 'Bearer $token';
    }

    try {
      final fileName = file.path.split(Platform.pathSeparator).last;
      final formData = FormData.fromMap({
        'photo': await MultipartFile.fromFile(
          file.path,
          filename: fileName,
        ),
      });

      final res =
          await dio.post('/qr/permit/violation/upload-photo', data: formData);
      if (res.data is Map && res.data['status'] == true) {
        return Right(Map<String, dynamic>.from(res.data as Map));
      }
      return Left({
        'message': res.data?['message']?.toString() ??
            'Gagal mengunggah foto bukti penindakan.'
      });
    } on DioException catch (err) {
      return Left(errorHandler(err));
    } catch (e) {
      return Left({'message': 'Gagal memproses foto: $e'});
    }
  }

  Future<Either<Map, Map<String, dynamic>>> recordPermitViolation(
    Map<String, dynamic> payload, {
    File? photoFile,
    bool queueWhenOffline = true,
  }) async {
    final token = getToken;
    if (token.isNotEmpty) {
      dio.options.headers['Authorization'] = 'Bearer $token';
    }

    try {
      var con = await Connectivity().checkConnectivity();
      final isOffline = !con.any((r) =>
          r == ConnectivityResult.wifi ||
          r == ConnectivityResult.mobile ||
          r == ConnectivityResult.ethernet ||
          r == ConnectivityResult.vpn);

      if (isOffline) {
        if (photoFile != null) {
          payload['photoPath'] = photoFile.path;
        }
        if (queueWhenOffline) {
          return await _queueOfflinePermitViolation(payload);
        }
        return const Left({'message': 'Jaringan belum tersedia.'});
      }

      // Jika ada file foto dan belum terunggah, unggah terlebih dahulu
      if (photoFile != null &&
          (payload['photoUrl'] == null ||
              payload['photoUrl'].toString().isEmpty)) {
        try {
          final photoRes = await uploadPermitViolationPhoto(photoFile);
          photoRes.fold((_) {}, (data) {
            if (data['photo_url'] != null) {
              payload['photoUrl'] = data['photo_url'].toString();
            }
          });
        } catch (_) {}
      }

      var res =
          await dio.post('/qr/permit/violation', data: json.encode(payload));
      if (res.data is Map) {
        return Right(Map<String, dynamic>.from(res.data as Map));
      }
      return const Right({});
    } on DioException catch (err) {
      // Hanya gangguan jaringan yang boleh masuk antrean. Penolakan server
      // (403/401/validasi) harus tetap langsung ditampilkan ke pengguna.
      if (queueWhenOffline && err.response == null) {
        if (photoFile != null) {
          payload['photoPath'] = photoFile.path;
        }
        return _queueOfflinePermitViolation(payload);
      }
      return Left(errorHandler(err));
    } catch (e) {
      if (queueWhenOffline) {
        if (photoFile != null) {
          payload['photoPath'] = photoFile.path;
        }
        return _queueOfflinePermitViolation(payload);
      }
      return Left({'message': 'Terjadi kesalahan: $e'});
    }
  }

  Future<Either<Map, Map<String, dynamic>>> _queueOfflinePermitViolation(



      Map<String, dynamic> payload) async {



    final offlinePayload = Map<String, dynamic>.from(payload);



    try {



      offlinePayload['localReceiptPath'] =



          await ViolationReceiptPdfService.create(offlinePayload);



    } catch (_) {



      // Laporan tetap tidak boleh hilang hanya karena pembuatan PDF gagal.



    }



    final id = await DatabaseService().queueOfflineViolation(offlinePayload);



    if (id <= 0) {



      return const Left(



          {'message': 'Laporan belum dapat disimpan di perangkat. Coba lagi.'});



    }



    return Right({



      'status': true,



      'queuedOffline': true,



      'message':



          'Laporan tersimpan di perangkat dan akan dikirim otomatis saat jaringan tersedia.',



    });



  }







  Future<Either<Map, List<Map<String, dynamic>>>> getMyPermitViolations({int limit = 50}) async {



    final token = getToken;



    if (token.isNotEmpty) {



      dio.options.headers['Authorization'] = 'Bearer $token';



    }



    try {



      var res = await dio.get('/qr/permit/my-violations', queryParameters: {'limit': limit});



      if (res.data is Map && res.data['data'] is List) {



        final list = (res.data['data'] as List)



            .map((e) => Map<String, dynamic>.from(e as Map))



            .toList();



        return Right(list);



      }



      return const Right([]);



    } on DioException catch (err) {



      return Left(errorHandler(err));



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map, List<Map<String, dynamic>>>> getPendingPermitViolationApprovals({int limit = 50}) async {



    final token = getToken;



    if (token.isNotEmpty) {



      dio.options.headers['Authorization'] = 'Bearer $token';



    }



    try {



      var res = await dio.get('/qr/permit/pending-approvals', queryParameters: {'limit': limit});



      if (res.data is Map && res.data['data'] is List) {



        final list = (res.data['data'] as List)



            .map((e) => Map<String, dynamic>.from(e as Map))



            .toList();



        return Right(list);



      }



      return const Right([]);



    } on DioException catch (err) {



      return Left(errorHandler(err));



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }

  Future<Either<Map, List<Map<String, dynamic>>>> getPermitViolationApprovalHistory({int limit = 50}) async {
    final token = getToken;
    if (token.isNotEmpty) {
      dio.options.headers['Authorization'] = 'Bearer $token';
    }
    try {
      var res = await dio.get('/qr/permit/approval-history', queryParameters: {'limit': limit});
      if (res.data is Map && res.data['data'] is List) {
        final list = (res.data['data'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        return Right(list);
      }
      return const Right([]);
    } on DioException catch (err) {
      if (err.response?.statusCode == 404) {
        return const Right([]);
      }
      return Left(errorHandler(err));
    } catch (e) {
      return Left({'message': e.toString()});
    }
  }







  Future<Either<Map, Map<String, dynamic>>> getPermitViolationDetail(int id) async {



    final token = getToken;



    if (token.isNotEmpty) {



      dio.options.headers['Authorization'] = 'Bearer $token';



    }



    try {



      var res = await dio.get('/qr/permit/violation/');



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map, Map<String, dynamic>>> actionPermitViolationApproval(



    int violationId,



    String action, {



    String? notes,



  }) async {



    final token = getToken;



    if (token.isNotEmpty) {



      dio.options.headers['Authorization'] = 'Bearer $token';



    }



    try {



      var res = await dio.post('/qr/permit/violation/action', data: {



        'violationId': violationId,



        'action': action,



        'notes': notes,



      });



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map, Map<String, dynamic>>> recordPermitMovement(



      Map<String, dynamic> payload) async {



    final token = getToken;



    if (token.isNotEmpty) {



      dio.options.headers['Authorization'] = 'Bearer $token';



    }



    try {



      var con = await Connectivity().checkConnectivity();



      if (con.contains(ConnectivityResult.wifi) == false &&



          con.contains(ConnectivityResult.mobile) == false &&



          con.contains(ConnectivityResult.ethernet) == false) {



        return const Left({'message': 'No internet access!'});



      }







      var res =



          await dio.post('/qr/permit/movement', data: json.encode(payload));



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (err) {



      return Left(errorHandler(err));



    }



  }

  Future<String?> uploadGateMovementPhoto(File photoFile) async {
    final token = getToken;
    if (token.isNotEmpty) {
      dio.options.headers['Authorization'] = 'Bearer $token';
    }
    try {
      final formData = FormData.fromMap({
        'photo': await MultipartFile.fromFile(
          photoFile.path,
          filename: photoFile.path.split(Platform.pathSeparator).last,
        ),
      });
      final res = await dio.post('/qr/permit/movement/upload-photo', data: formData);
      if (res.data is Map && res.data['photo_url'] != null) {
        return res.data['photo_url'].toString();
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> getPermitMovements({
    String? nik,
    bool onlyDeviation = false,
    DateTime? startDate,
    DateTime? endDate,
    int limit = 200,
  }) async {
    final token = getToken;
    if (token.isNotEmpty) {
      dio.options.headers['Authorization'] = 'Bearer $token';
    }
    try {
      String fmtDate(DateTime d) =>
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final res = await dio.get('/qr/permit/movements', queryParameters: {
        if (nik != null && nik.trim().isNotEmpty) 'nik': nik.trim(),
        if (onlyDeviation) 'only_deviation': true,
        if (startDate != null) 'start_date': fmtDate(startDate),
        if (endDate != null) 'end_date': fmtDate(endDate),
        'limit': limit,
      });
      if (res.data is Map && res.data['data'] is List) {
        return (res.data['data'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  Future<List<String>> getLokasiGates() async {
    final token = getToken;
    if (token.isNotEmpty) {
      dio.options.headers['Authorization'] = 'Bearer $token';
    }
    try {
      final res = await dio.get('/qr/permit/gates');
      if (res.data is Map && res.data['data'] is List) {
        return (res.data['data'] as List)
            .whereType<Map>()
            .map((e) => (e['nama_gate'] ?? '').toString().trim())
            .where((s) => s.isNotEmpty)
            .toList();
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  Future<Either<Map, String>> addLokasiGate(String namaGate) async {
    final token = getToken;
    if (token.isNotEmpty) {
      dio.options.headers['Authorization'] = 'Bearer $token';
    }
    try {
      final res = await dio.post('/qr/permit/gates', data: {'namaGate': namaGate.trim()});
      if (res.data is Map && res.data['data'] is Map) {
        return Right((res.data['data']['nama_gate'] ?? namaGate.trim()).toString());
      }
      return Right(namaGate.trim().toUpperCase());
    } on DioException catch (err) {
      return Left(errorHandler(err));
    }
  }

  Future<List<String>> getMasterAreas({int? perusahaanId}) async {



    try {



      final res = await dio.get('/master/areas', queryParameters: {



        if (perusahaanId != null && perusahaanId > 0)



          'perusahaanId': perusahaanId,



      });



      if (res.data is List) {



        final list = (res.data as List)



            .map((e) =>



                (e is Map ? e['namaArea']?.toString() : e.toString()) ?? '')



            .where((s) => s.isNotEmpty)



            .toList();



        return list;



      }



    } catch (e) {



      debugPrint('[ApiService] Error fetching master areas: $e');



    }



    return [];



  }







  Dio _mbsDio() {



    final cookie = _mbsSessionCookie ?? PreferenceService.getMbsSessionCookie();



    return Dio(BaseOptions(



      baseUrl: mbsWebUrl,



      headers: {



        'Accept': 'application/json, text/html',



        if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,



      },



      responseType: ResponseType.plain,



      followRedirects: false,



      validateStatus: (status) => status != null && status < 500,



      connectTimeout: const Duration(seconds: 15),



      receiveTimeout: const Duration(seconds: 30),



    ));



  }







  String _csrfToken(String html) {



    return RegExp(



          r'name="__RequestVerificationToken"[^>]*value="([^"]+)"',



        ).firstMatch(html)?.group(1) ??



        '';



  }







  String _mergeMbsCookies(String? current, List<String>? setCookies) {



    final cookies = <String, String>{};



    if (current != null) {



      for (final value in current.split(';')) {



        final pair = value.trim();



        final pos = pair.indexOf('=');



        if (pos > 0) cookies[pair.substring(0, pos)] = pair;



      }



    }



    for (final header in setCookies ?? const <String>[]) {



      final firstPart = header.split(';').first.trim();



      final pos = firstPart.indexOf('=');



      if (pos > 0) cookies[firstPart.substring(0, pos)] = firstPart;



    }



    return cookies.values.join('; ');



  }







  Future<void> _loginMbsWeb(String user, String password) async {



    try {



      final client = _mbsDio();



      final page = await client.get<String>('/');



      final initialCookie = _mergeMbsCookies(



        _mbsSessionCookie ?? PreferenceService.getMbsSessionCookie(),



        page.headers.map['set-cookie'],



      );



      final csrf = _csrfToken(page.data ?? '');



      if (page.statusCode != 200 || csrf.isEmpty) return;







      final login = await client.post<String>('/',



          options: Options(headers: {



            'Cookie': initialCookie,



            Headers.contentTypeHeader: Headers.formUrlEncodedContentType,



          }),



          data: {



            'nrp': user.trim(),



            'password': password,



            'rememberMe': 'true',



            '__RequestVerificationToken': csrf,



          });



      if (login.statusCode != 302) return;



      final merged =



          _mergeMbsCookies(initialCookie, login.headers.map['set-cookie']);



      if (merged.isEmpty) return;



      _mbsSessionCookie = merged;



      await PreferenceService.setMbsSessionCookie(merged);



    } catch (e) {



      // Kegagalan sesi web tidak membatalkan login REST/offline. Master cache



      // dan API REST dipakai sebagai fallback sampai koneksi tersedia lagi.



      debugPrint('[ApiService] MBS web session unavailable: $e');



    }



  }







  Future<void> _ensureMbsWebSession() async {



    final existing =



        _mbsSessionCookie ?? PreferenceService.getMbsSessionCookie();



    if (existing != null && existing.isNotEmpty) {



      _mbsSessionCookie = existing;



      return;



    }



    // Akun lama mungkin tidak mengaktifkan "ingat saya", tetapi kredensial



    // offline tetap disimpan setelah login pertama. Keduanya sah untuk



    // membentuk ulang sesi MBS tanpa meminta pengguna login kembali.



    // Halaman BBS memuat beberapa master secara paralel. Satu proses login



    // yang dipakai bersama mencegah request saling menimpa cookie ASP.NET.



    _mbsSessionRefresh ??= () async {



      final user =



          PreferenceService.getUser() ?? PreferenceService.getOfflineNik();



      final password = PreferenceService.getPassword() ??



          PreferenceService.getOfflinePassword();



      if (user != null &&



          user.isNotEmpty &&



          password != null &&



          password.isNotEmpty) {



        await _loginMbsWeb(user, password);



      }



    }();



    try {



      await _mbsSessionRefresh;



    } finally {



      _mbsSessionRefresh = null;



    }



  }







  /// Sesi ini dipakai WebView untuk modul MBS yang kompleks agar tetap masuk



  /// dengan akun aplikasi tanpa meminta pengguna login kedua kali.



  Future<String?> getMbsWebSessionCookie() async {



    await _ensureMbsWebSession();



    return _mbsSessionCookie ?? PreferenceService.getMbsSessionCookie();



  }







  Future<void> _renewMbsWebSession() async {



    // Cookie ASP.NET dapat kedaluwarsa walaupun internet aktif. Kosongkan



    // salinan lama lalu bentuk sesi baru menggunakan kredensial login yang



    // tersimpan terenkripsi di perangkat.



    _mbsSessionCookie = null;



    await PreferenceService.setMbsSessionCookie('');



    await _ensureMbsWebSession();



  }







  bool _isMbsLoginPage(String html) {



    return html.contains('id="loginSplash"') ||



        html.contains("id='loginSplash'") ||



        html.contains('name="nrp"');



  }







  Future<Response<String>> _mbsGetWithSession(



    String path, {



    Map<String, dynamic>? queryParameters,



  }) async {



    await _ensureMbsWebSession();



    var response =



        await _mbsDio().get<String>(path, queryParameters: queryParameters);



    if (_isMbsLoginPage(response.data ?? '')) {



      await _renewMbsWebSession();



      response =



          await _mbsDio().get<String>(path, queryParameters: queryParameters);



    }



    return response;



  }







  dynamic _decodeMbsJson(dynamic raw) {



    if (raw is String) {



      // globalAreasList pada halaman Razor ditulis sebagai literal JavaScript



      // (`{ id: 1, namaArea: ... }`), bukan JSON dengan key ber-quote.



      // Normalisasi hanya key sederhana sebelum didecode.



      final normalized = raw.replaceAllMapped(



        RegExp(r'([\{,]\s*)([A-Za-z_][A-Za-z0-9_]*)\s*:'),



        (match) => '${match.group(1)}"${match.group(2)}":',



      );



      return jsonDecode(normalized);



    }



    return raw;



  }







  List<Map<String, dynamic>> _webEntries(List<dynamic> values, String nameKey) {



    return values



        .whereType<Map>()



        .map((item) {



          final value = Map<String, dynamic>.from(item);



          return <String, dynamic>{



            // Daftar area dari web memakai `id`, sementara perusahaan memakai



            // `Id`. Keduanya adalah kontrak MBS yang sah.



            'id':



                int.tryParse((value['id'] ?? value['Id'])?.toString() ?? '') ??



                    0,



            'name': value[nameKey]?.toString() ?? '',



          };



        })



        .where((item) => item['id'] != 0 && item['name'] != '')



        .toList();



  }







  Future<Map<String, dynamic>?> _getMbsObservationOptions(



      {int? perusahaanId}) async {



    await _ensureMbsWebSession();



    final cookie = _mbsSessionCookie ?? PreferenceService.getMbsSessionCookie();



    if (cookie == null || cookie.isEmpty) return null;



    try {



      final client = _mbsDio();



      final page = await client.get<String>('/Observation/Index');



      final html = page.data ?? '';



      if (page.statusCode != 200 || html.contains('id="loginSplash"')) {



        return null;



      }



      final areasJson =



          RegExp(r'var globalAreasList = (\[.*?\]);', dotAll: true)



              .firstMatch(html)



              ?.group(1);



      final companiesJson =



          RegExp(r'var globalCompaniesList = (\[.*?\]);', dotAll: true)



              .firstMatch(html)



              ?.group(1);



      final departmentsJson =



          RegExp(r'var globalCompanyDeptMap = (\{.*?\});', dotAll: true)



              .firstMatch(html)



              ?.group(1);



      if (areasJson == null ||



          companiesJson == null ||



          departmentsJson == null) {



        return null;



      }







      final areas = _webEntries(



          List<dynamic>.from(_decodeMbsJson(areasJson) as List), 'namaArea');



      final companies = _webEntries(



          List<dynamic>.from(_decodeMbsJson(companiesJson) as List), 'Nama');



      final departmentMap =



          Map<String, dynamic>.from(_decodeMbsJson(departmentsJson) as Map);







      List<String> targetDepts = [];



      if (perusahaanId != null && perusahaanId > 0) {



        final raw = departmentMap[perusahaanId.toString()];



        if (raw is List && raw.isNotEmpty) {



          targetDepts = raw



              .map((entry) => entry.toString().trim())



              .where((entry) => entry.isNotEmpty)



              .toList();



        }



      }



      if (targetDepts.isEmpty) {



        final departmentNames = <String>{};



        for (final raw in departmentMap.values) {



          if (raw is List) {



            departmentNames.addAll(raw



                .map((entry) => entry.toString().trim())



                .where((entry) => entry.isNotEmpty));



          }



        }



        targetDepts = departmentNames.toList()..sort();



      }







      final departments = targetDepts;



      final locations = <Map<String, dynamic>>[];



      final benchmarkResponses = await Future.wait(areas.map((area) async {



        try {



          final response = await client.get<String>('/Api/GetBenchmarks',



              queryParameters: {'areaUtama': area['name']});



          if (response.statusCode != 200) return const <Map<String, dynamic>>[];



          final items = _decodeMbsJson(response.data);



          if (items is! List) return const <Map<String, dynamic>>[];



          return items



              .whereType<Map>()



              .map((item) {



                final benchmark = Map<String, dynamic>.from(item);



                return <String, dynamic>{



                  'id': int.tryParse(benchmark['id']?.toString() ?? '') ?? 0,



                  'name': benchmark['namaBenchmark']?.toString() ?? '',



                  'area': area['name'],



                };



              })



              .where((item) => item['id'] != 0 && item['name'] != '')



              .toList();



        } catch (_) {



          return const <Map<String, dynamic>>[];



        }



      }));



      for (final rows in benchmarkResponses) {



        locations.addAll(rows);



      }







      const documents = [



        'Instruksi Kerja (IK)',



        'Job Safety Analysis (JSA)',



        'Prosedur Kerja (SOP)',



        'Lain-lain'



      ];



      const risks = [



        'Explosive',



        'Geotechnical',



        'Working at Height',



        'Isolation',



        'Lifting',



        'Traffic & Tyre',



        'Other'



      ];



      const levels = ['Rendah', 'Sedang', 'Tinggi', 'Ekstrim'];



      const subjects = [



        'Alat Pelindung Diri',



        'Peralatan',



        'Posisi Seseorang',



        'Prosedur Kerja',



        'Reaksi Seseorang'



      ];



      const results = ['Positive', 'Improvement', 'Violation'];



      List<Map<String, dynamic>> fixed(List<String> names) => List.generate(



          names.length, (index) => {'id': index + 1, 'name': names[index]});



      return {



        'areas': areas,



        'locations': locations,



        'companies': companies,



        'departments': fixed(departments),



        'companyDeptMap': departmentMap,



        'documents': fixed(documents),



        'criticalRisks': fixed(risks),



        'riskLevels': fixed(levels),



        'subjects': fixed(subjects),



        'results': fixed(results),



      };



    } catch (e) {



      debugPrint('[ApiService] MBS Observation master unavailable: $e');



      return null;



    }



  }







  /// Retrieves departments for a specific company matching web ObservationController.



  Future<List<String>> getDepartmentsByCompany(int companyId) async {



    if (companyId <= 0) return const [];







    // 1. Fast lookup from local cached options map



    final cached = PreferenceService.getObservationOptionsCache();



    if (cached != null && cached['companyDeptMap'] is Map) {



      final map = cached['companyDeptMap'] as Map;



      final raw = map[companyId.toString()];



      if (raw is List && raw.isNotEmpty) {



        return raw



            .map((e) => e.toString().trim())



            .where((e) => e.isNotEmpty)



            .toList();



      }



    }







    // 2. Query backend API



    try {



      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {



        dio.options.headers['Authorization'] = 'Bearer $getToken';



      }



      final res = await dio.get('/observation/departments',



          queryParameters: {'companyId': companyId});



      if (res.data is Map && res.data['data'] is List) {



        return (res.data['data'] as List)



            .map((e) => e.toString().trim())



            .where((e) => e.isNotEmpty)



            .toList();



      }



    } catch (e) {



      debugPrint('[ApiService] Backend /observation/departments error: $e');



    }







    // 3. Fallback: Query Web MBS



    try {



      final client = _mbsDio();



      final res = await client.get<String>(



          '/Observation/GetDepartmentsByCompany',



          queryParameters: {'companyId': companyId});



      if (res.statusCode == 200 && res.data != null) {



        final decoded = _decodeMbsJson(res.data);



        if (decoded is List) {



          return decoded



              .map((e) => e.toString().trim())



              .where((e) => e.isNotEmpty)



              .toList();



        }



      }



    } catch (_) {}







    return const [];



  }







  /// Options for Observasi are served from Backend API and MBS database.



  Future<Map<String, dynamic>?> getObservationOptions(



      {int? perusahaanId}) async {



    try {



      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {



        dio.options.headers['Authorization'] = 'Bearer $getToken';



      }



      final res = await dio.get('/observation/options', queryParameters: {



        if (perusahaanId != null && perusahaanId > 0)



          'perusahaanId': perusahaanId,



      });



      if (res.data is Map) {



        final data = Map<String, dynamic>.from(res.data as Map);



        await PreferenceService.setObservationOptionsCache(data);



        return data;



      }



    } catch (e) {



      debugPrint(



          '[ApiService] Backend /observation/options failed: $e, falling back to MBS Web');



    }







    final webData = await _getMbsObservationOptions(perusahaanId: perusahaanId);



    if (webData != null) {



      await PreferenceService.setObservationOptionsCache(webData);



      return webData;



    }



    return null;



  }







  Future<bool> _deleteObservationOnMbsWeb(int id) async {



    await _ensureMbsWebSession();



    final cookie = _mbsSessionCookie ?? PreferenceService.getMbsSessionCookie();



    if (cookie == null || cookie.isEmpty) return false;



    try {



      final client = _mbsDio();



      // Laporan bisa sudah terhapus melalui web MBS atau percobaan sebelumnya,



      // sementara cache SQLite HP belum sempat dibersihkan. Dalam kondisi itu



      // tujuan pengguna (menghapus laporan) sudah tercapai; izinkan caller



      // membersihkan salinan lokalnya juga.



      final existing = await client.get<String>('/Observation/GetData/$id');



      if (existing.statusCode == 404) return true;



      if (existing.statusCode != 200) return false;







      // ASP.NET Core MVC memvalidasi anti-forgery token untuk operasi hapus.



      final formPage = await client.get<String>('/Observation/Index');



      final csrf = _csrfToken(formPage.data ?? '');



      if (formPage.statusCode != 200 || csrf.isEmpty) return false;







      final response = await client.post<String>('/Observation/Delete/$id',



          options: Options(headers: {



            'Cookie': cookie,



            Headers.contentTypeHeader: Headers.formUrlEncodedContentType,



          }),



          data: {'__RequestVerificationToken': csrf});



      // Endpoint web me-redirect kembali ke daftar Observasi jika berhasil.



      return response.statusCode == 302 || response.statusCode == 303;



    } catch (e) {



      debugPrint('[ApiService] MBS Observation delete failed: $e');



      return false;



    }



  }







  Future<bool> deleteObservation(int id) async {



    final deletedOnMbs = await _deleteObservationOnMbsWeb(id);



    if (deletedOnMbs) return true;



    try {



      _restoreStoredToken();



      dio.options.headers['Authorization'] = 'Bearer $getToken';



      final res = await dio.delete('/tran/observation/$id');



      return res.data is Map && res.data['status'] == true;



    } catch (e) {



      debugPrint('[ApiService] Error deleting observation: $e');



      return false;



    }



  }







  Future<bool> updateObservation(int id, Map<String, dynamic> fields) async {



    final updatedOnMbs = await _updateObservationOnMbsWeb(id, fields);



    if (updatedOnMbs) return true;



    try {



      _restoreStoredToken();



      if (getToken.isEmpty) {



        debugPrint('[ApiService] Observation update blocked: no saved token.');



        return false;



      }



      dio.options.headers['Authorization'] = 'Bearer $getToken';



      final fallbackFields = Map<String, dynamic>.from(fields);



      final image = fallbackFields['image'];



      if (image is MultipartFile) fallbackFields['image'] = image.clone();



      final res = await dio.put('/tran/observation/$id',



          data: FormData.fromMap(fallbackFields));



      return res.data is Map && res.data['status'] == true;



    } catch (e) {



      debugPrint('[ApiService] Error updating observation: $e');



      return false;



    }



  }







  Future<bool> _updateObservationOnMbsWeb(int id, Map<String, dynamic> fields,



      {bool resolveMissingId = true}) async {



    await _ensureMbsWebSession();



    for (var attempt = 0; attempt < 2; attempt++) {



      final cookie =



          _mbsSessionCookie ?? PreferenceService.getMbsSessionCookie();



      if (cookie == null || cookie.isEmpty) return false;



      try {



        final client = _mbsDio();



        final formPage = await client.get<String>('/Observation/Index');



        final csrf = _csrfToken(formPage.data ?? '');



        final formHtml = formPage.data ?? '';



        if (formPage.statusCode != 200 ||



            csrf.isEmpty ||



            _isMbsLoginPage(formHtml)) {



          if (attempt == 0) {



            await _renewMbsWebSession();



            continue;



          }



          return false;



        }







        String value(String key) => fields[key]?.toString() ?? '';



        String result(String raw) {



          switch (raw.trim().toUpperCase()) {



            case 'P':



              return 'Positive';



            case 'I':



              return 'Improvement';



            case 'V':



              return 'Violation';



            default:



              return raw;



          }



        }







        final body = <String, dynamic>{



          'id': id.toString(),



          'tanggal': value('tanggal'),



          'waktuStr': value('waktu').isNotEmpty ? value('waktu') : '12:00',



          'Area': value('area'),



          'Lokasi': value('lokasi'),



          'DetilLokasi': value('detil_lokasi'),



          'KegiatanYangDiamati': value('kegiatan_yang_diamati'),



          'PerusahaanId': value('perusahaan_id'),



          'PerusahaanYangDiamati': value('perusahaan_yang_diamati'),



          'DepartemenYangDiamati': value('departemen_yang_diamati'),



          'DokumenPendukung': value('dokumen_pendukung'),



          'ResikoKritis': value('resiko_kritis'),



          'TingkatResiko': value('tingkat_resiko'),



          'PerihalYangDiamati': value('perihal_yang_diamati'),



          'hasilObservasiList': result(value('hasil_observasi')),



          'keteranganList': value('keterangan'),



          'HasilObservasi': result(value('hasil_observasi')),



          'Keterangan': value('keterangan'),



          '__RequestVerificationToken': csrf,



        };



        final image = fields['image'];



        // MultipartFile hanya dapat dikirim satu kali. Gunakan clone sehingga



        // percobaan ulang (setelah sesi/ID dipulihkan) selalu mendapat stream



        // file yang baru.



        if (image is MultipartFile) body['fotoList'] = image.clone();



        final response = await client.post<String>('/Observation/Create',



            options: Options(headers: {'Cookie': cookie}),



            data: FormData.fromMap(body));



        // Aksi MVC biasanya redirect ke daftar (302), namun beberapa versi



        // server mengembalikan halaman sukses langsung (200). Halaman validasi



        // tetap berisi form dan ringkasan error, sehingga jangan anggap itu



        // sebagai penyimpanan yang berhasil.



        if (response.statusCode == 302 || response.statusCode == 303) {



          final location = response.headers.value('location') ?? '';



          if (!location.contains('/Observation') && attempt == 0) {



            await _renewMbsWebSession();



            continue;



          }



          return location.contains('/Observation');



        }



        final responseText = response.data?.toLowerCase() ?? '';



        final succeeded = response.statusCode == 200 &&



            !responseText.contains("validation-summary-errors") &&



            !responseText.contains("gagal memperbarui") &&



            !responseText.contains("gagal menyimpan");



        if (succeeded) return true;



        if (response.statusCode == 404 && resolveMissingId) {



          final resolvedId = await _findMbsObservationId(fields);



          if (resolvedId != null && resolvedId != id) {



            debugPrint(



                '[ApiService] Recovered stale MBS observation ID $id -> $resolvedId');



            return await _updateObservationOnMbsWeb(resolvedId, fields,



                resolveMissingId: false);



          }



        }



        if (attempt == 0 && _isMbsLoginPage(response.data ?? '')) {



          await _renewMbsWebSession();



          continue;



        }



        debugPrint(



            '[ApiService] MBS Observation update rejected: ${response.statusCode}');



        return false;



      } catch (e) {



        if (attempt == 0) {



          await _renewMbsWebSession();



          continue;



        }



        debugPrint('[ApiService] MBS Observation update failed: $e');



        return false;



      }



    }



    return false;



  }







  String _matchMbsText(String value) =>



      value.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();







  /// Versi lama aplikasi sempat menyimpan ID REST yang sudah tidak ada di



  /// halaman MBS. Cari satu laporan yang cocok dari histori MBS agar edit



  /// pengguna tetap menuju baris laporan yang sebenarnya.



  Future<int?> _findMbsObservationId(Map<String, dynamic> fields) async {



    final cookie = _mbsSessionCookie ?? PreferenceService.getMbsSessionCookie();



    if (cookie == null || cookie.isEmpty) return null;



    try {



      final page = await _mbsDio().get<String>('/Observation/Index');



      if (page.statusCode != 200 || _isMbsLoginPage(page.data ?? '')) {



        return null;



      }



      final targetPoint =



          _matchMbsText(fields['perihal_yang_diamati']?.toString() ?? '');



      final targetRemark =



          _matchMbsText(fields['keterangan']?.toString() ?? '');



      if (targetPoint.isEmpty || targetRemark.isEmpty) return null;







      final cards = RegExp(



        r'editObservation\((\d+)\)[\s\S]*?<strong>Perihal:</strong>\s*([^<]+)[\s\S]*?<p[^>]*>\s*([^<]+?)\s*</p>',



        caseSensitive: false,



      ).allMatches(page.data ?? '');



      for (final card in cards) {



        final point = _matchMbsText(card.group(2) ?? '');



        final remark = _matchMbsText(card.group(3) ?? '');



        if (point == targetPoint && remark == targetRemark) {



          return int.tryParse(card.group(1) ?? '');



        }



      }



    } catch (e) {



      debugPrint('[ApiService] MBS ID recovery failed: $e');



    }



    return null;



  }







  Future<List<String>> getBenchmarks(String areaUtama,



      {int? perusahaanId}) async {



    try {



      _restoreStoredToken();



      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {



        final token = getToken;



        if (token.isNotEmpty) {



          dio.options.headers['Authorization'] = 'Bearer $token';



        }



      }



      final res = await dio.get('/master/benchmarks', queryParameters: {



        'areaUtama': areaUtama,



        if (perusahaanId != null && perusahaanId > 0)



          'perusahaanId': perusahaanId,



      });



      if (res.data is List) {



        final list = (res.data as List)



            .map((e) =>



                (e is Map ? e['namaBenchmark']?.toString() : e.toString()) ??



                '')



            .where((s) => s.isNotEmpty)



            .toList();



        return list;



      }



    } catch (e) {



      debugPrint('[ApiService] Error fetching benchmarks for $areaUtama: $e');



    }



    return [];



  }







  Future<Map<String, dynamic>?> createBenchmark({



    required String areaUtama,



    required String namaBenchmark,



    int? perusahaanId,



    String? createdByNik,



    String? createdByName,



  }) async {



    try {



      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {



        dio.options.headers['Authorization'] = 'Bearer $getToken';



      }



      final res = await dio.post('/master/benchmarks', data: {



        'areaUtama': areaUtama,



        'namaBenchmark': namaBenchmark,



        if (perusahaanId != null && perusahaanId > 0)



          'perusahaanId': perusahaanId,



        'createdByNik': createdByNik,



        'createdByName': createdByName,



      });



      if (res.data is Map) {



        return Map<String, dynamic>.from(res.data as Map);



      }



    } catch (e) {



      debugPrint('[ApiService] Error creating benchmark: $e');



    }



    return null;



  }







  Future<Map<String, dynamic>?> createArea({



    required String namaArea,



    String? createdByNik,



    String? createdByName,



  }) async {



    try {



      if (getToken.isNotEmpty && !getToken.startsWith('offline_token_')) {



        dio.options.headers['Authorization'] = 'Bearer $getToken';



      }



      final res = await dio.post('/master/areas', data: {



        'namaArea': namaArea,



        'createdByNik': createdByNik,



        'createdByName': createdByName,



      });



      if (res.data is Map) {



        return Map<String, dynamic>.from(res.data as Map);



      }



    } catch (e) {



      debugPrint('[ApiService] Error creating area: $e');



    }



    return null;



  }







  /// Membaca master dan riwayat Safety Talk langsung dari MBS SAP.  Modul ini



  /// memang dikelola oleh aplikasi web MBS, sehingga master lokal lama tidak



  /// boleh dijadikan sumber utama.



  Future<Map<String, dynamic>?> getSafetyTalkData() async {



    await _ensureMbsWebSession();



    try {



      final page = await _mbsDio().get<String>('/SafetyTalk/Index');



      final html = page.data ?? '';



      if (page.statusCode != 200 || _isMbsLoginPage(html)) return null;



      final rawAreas = RegExp(r'var globalAreasList = (\[.*?\]);', dotAll: true)



          .firstMatch(html)



          ?.group(1);



      if (rawAreas == null) return null;



      final areas = _webEntries(



        List<dynamic>.from(_decodeMbsJson(rawAreas) as List),



        'namaArea',



      );



      final talks = <Map<String, dynamic>>[];



      final cards = RegExp(



        r'<span[^>]*font-weight: 700; font-size: 14px[^>]*>\s*([^<]+?)\s*</span>[\s\S]*?bi-geo-alt-fill[^>]*></i>\s*([^<]+?)(?:\s*</span>)[\s\S]*?onclick="editSafetyTalk\((\d+)\)"',



        caseSensitive: false,



      ).allMatches(html);



      for (final card in cards) {



        talks.add({



          'id': int.tryParse(card.group(3) ?? '') ?? 0,



          'judul': card.group(1)?.trim() ?? '',



          'areaLokasi': card.group(2)?.trim() ?? '',



        });



      }



      return {'areas': areas, 'talks': talks};



    } catch (e) {



      debugPrint('[ApiService] MBS Safety Talk unavailable: $e');



      return null;



    }



  }







  Future<List<String>> getSafetyTalkBenchmarks(String area) async {



    if (area.trim().isEmpty) return const [];



    try {



      final res = await _mbsGetWithSession('/Api/GetBenchmarks',



          queryParameters: {'areaUtama': area});



      final decoded = _decodeMbsJson(res.data);



      if (res.statusCode != 200 || decoded is! List) return const [];



      return decoded



          .whereType<Map>()



          .map((item) => item['namaBenchmark']?.toString().trim() ?? '')



          .where((item) => item.isNotEmpty)



          .toList();



    } catch (e) {



      debugPrint('[ApiService] Safety Talk benchmark unavailable: $e');



      return const [];



    }



  }







  /// Master Coaching harus mengikuti halaman MBS, bukan bergantung pada



  /// salinan SQLite yang mungkin belum pernah tersinkron pada perangkat baru.



  Future<Map<String, dynamic>?> getCoachingOptions() async {



    try {



      // Area dan perusahaan di MBS adalah master bersama. Halaman Observasi



      // selalu menyertakan dua daftar lengkap ini, sedangkan beberapa versi



      // halaman Coaching hanya merendernya setelah JavaScript berjalan.



      final masterPage = await _mbsGetWithSession('/Observation/Index');



      final html = masterPage.data ?? '';



      if (masterPage.statusCode != 200 || _isMbsLoginPage(html)) return null;







      List<Map<String, dynamic>> readVariable(



        String source,



        List<String> names, {



        required String label,



      }) {



        for (final name in names) {



          final raw = RegExp('var\\s+$name\\s*=\\s*(\\[.*?\\]);',



                  dotAll: true, caseSensitive: false)



              .firstMatch(source)



              ?.group(1);



          if (raw == null) continue;



          try {



            final decoded = _decodeMbsJson(raw);



            if (decoded is List) {



              return _webEntries(List<dynamic>.from(decoded), label);



            }



          } catch (_) {}



        }



        return const [];



      }







      final areas = readVariable(html, ['globalAreasList'], label: 'namaArea');



      final companies =



          readVariable(html, ['globalCompaniesList'], label: 'Nama');



      final coachingPage = await _mbsGetWithSession('/Coaching/Index');



      final coachingHtml = coachingPage.data ?? '';



      var themes = readVariable(



        coachingHtml,



        ['globalCoachingThemes', 'coachingThemes', 'temaCoachingList'],



        label: 'name',



      );







      // Beberapa versi MBS menulis tema langsung sebagai <option>, bukan



      // variabel JavaScript. Ambil hanya select bertema coaching.



      if (themes.isEmpty) {



        final select = RegExp(



          r'<select[^>]*(?:tema|theme)[^>]*>([\s\S]*?)</select>',



          caseSensitive: false,



        ).firstMatch(coachingHtml)?.group(1);



        if (select != null) {



          final values = <Map<String, dynamic>>[];



          for (final option in RegExp(



                  r'''<option[^>]*value=["']?([^"' >]+)[^>]*>([\s\S]*?)</option>''',



                  caseSensitive: false)



              .allMatches(select)) {



            final id = int.tryParse(option.group(1) ?? '') ?? 0;



            final name =



                option.group(2)?.replaceAll(RegExp(r'<[^>]+>'), '').trim();



            if (id > 0 && name != null && name.isNotEmpty) {



              values.add({'id': id, 'name': name});



            }



          }



          themes = values;



        }



      }



      // Tema standar juga dipakai sebagai fallback offline oleh web lama.



      if (themes.isEmpty) {



        themes = const [



          {'id': 1, 'name': 'Sosialisasi'},



          {'id': 2, 'name': 'Sharing Knowledge'},



          {'id': 3, 'name': 'Pembinaan'},



        ];



      }



      if (areas.isEmpty && companies.isEmpty) return null;



      return {'areas': areas, 'companies': companies, 'themes': themes};



    } catch (e) {



      debugPrint('[ApiService] MBS Coaching master unavailable: $e');



      return null;



    }



  }







  Future<List<Map<String, dynamic>>?> getCoachingBenchmarks(String area) async {



    if (area.trim().isEmpty) return const [];



    try {



      final response = await _mbsGetWithSession('/Api/GetBenchmarks',



          queryParameters: {'areaUtama': area.trim()});



      final decoded = _decodeMbsJson(response.data);



      if (response.statusCode != 200 || decoded is! List) return null;



      return decoded



          .whereType<Map>()



          .map((raw) {



            final item = Map<String, dynamic>.from(raw);



            return <String, dynamic>{



              'id': int.tryParse(item['id']?.toString() ?? '') ?? 0,



              'name': item['namaBenchmark']?.toString().trim() ?? '',



            };



          })



          .where((item) => item['id'] != 0 && item['name']!.isNotEmpty)



          .toList();



    } catch (e) {



      debugPrint('[ApiService] MBS Coaching benchmark unavailable: $e');



      return null;



    }



  }







  Future<List<Map<String, dynamic>>?> searchCoachingEmployees(



      String query) async {



    if (query.trim().length < 2) return const [];



    try {



      final response = await _mbsGetWithSession('/Api/SearchEmployee',



          queryParameters: {'query': query.trim(), 'lintasPerusahaan': true});



      final decoded = _decodeMbsJson(response.data);



      if (response.statusCode != 200 || decoded is! List) return null;



      return decoded



          .whereType<Map>()



          .map((raw) {



            final item = Map<String, dynamic>.from(raw);



            return <String, dynamic>{



              'id': item['id'] ?? item['Id'] ?? item['nik'],



              'no_nik':



                  item['nik']?.toString() ?? item['noNik']?.toString() ?? '',



              'nama_lengkap':



                  item['nama']?.toString() ?? item['name']?.toString() ?? '',



              'posisi': item['jabatan']?.toString() ?? '',



              'departemen': item['departemen']?.toString() ?? '',



              'perusahaan': item['perusahaan']?.toString() ?? '',



            };



          })



          .where((item) => item['nama_lengkap']!.isNotEmpty)



          .toList();



    } catch (e) {



      debugPrint('[ApiService] MBS Coaching participant unavailable: $e');



      return null;



    }



  }







  /// Persis alur halaman BBS web: Detail Lokasi hanya berasal dari



  /// `/Api/GetBenchmarks?areaUtama=...`. Nilai `null` berarti permintaan



  /// gagal; daftar kosong berarti MBS memang belum mempunyai benchmark untuk



  /// area tersebut. Keduanya sengaja dibedakan agar UI tidak menyamarkan



  /// kegagalan koneksi sebagai master kosong.



  Future<List<String>?> getBbsBenchmarks(String area) async {



    if (area.trim().isEmpty) return const [];



    try {



      final response = await _mbsGetWithSession(



        '/Api/GetBenchmarks',



        queryParameters: {'areaUtama': area.trim()},



      );



      final decoded = _decodeMbsJson(response.data);



      if (response.statusCode != 200 || decoded is! List) return null;



      return decoded



          .whereType<Map>()



          .map((item) => item['namaBenchmark']?.toString().trim() ?? '')



          .where((item) => item.isNotEmpty)



          .toSet()



          .toList()



        ..sort();



    } catch (e) {



      debugPrint('[ApiService] BBS benchmark unavailable: $e');



      return null;



    }



  }







  /// Endpoint master yang sama dipakai halaman web BBS. Benchmark baru harus



  /// disimpan ke MBS, bukan hanya ditambahkan sementara di perangkat.



  Future<String?> createBbsBenchmark({



    required String areaUtama,



    required String namaBenchmark,



  }) async {



    await _ensureMbsWebSession();



    final area = areaUtama.trim();



    final name = namaBenchmark.trim();



    if (area.isEmpty || name.isEmpty) return null;



    try {



      final response = await _mbsDio().post<String>(



        '/Api/AddBenchmark',



        data: {



          'areaUtama': area,



          'namaBenchmark': name,



        },



        options: Options(



          contentType: Headers.formUrlEncodedContentType,



          headers: {'X-Requested-With': 'XMLHttpRequest'},



        ),



      );



      final decoded = _decodeMbsJson(response.data);



      if (response.statusCode != 200 && response.statusCode != 201) return null;



      if (decoded is Map) {



        final data = decoded['data'];



        if (data is Map && data['namaBenchmark'] != null) {



          return data['namaBenchmark'].toString();



        }



      }



      return name;



    } catch (e) {



      debugPrint('[ApiService] BBS benchmark create failed: $e');



      return null;



    }



  }







  Future<Map<String, dynamic>?> getSafetyTalk(int id) async {



    await _ensureMbsWebSession();



    try {



      final res = await _mbsDio().get<String>('/SafetyTalk/GetData/$id');



      if (res.statusCode != 200 || res.data == null) return null;



      final decoded = _decodeMbsJson(res.data);



      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;



    } catch (e) {



      debugPrint('[ApiService] Safety Talk detail unavailable: $e');



      return null;



    }



  }







  Future<bool> submitSafetyTalk(Map<String, dynamic> data) async {



    await _ensureMbsWebSession();



    for (var attempt = 0; attempt < 2; attempt++) {



      try {



        final client = _mbsDio();



        final page = await client.get<String>('/SafetyTalk/Index');



        final html = page.data ?? '';



        final csrf = _csrfToken(html);



        if (page.statusCode != 200 || csrf.isEmpty || _isMbsLoginPage(html)) {



          if (attempt == 0) {



            await _renewMbsWebSession();



            continue;



          }



          return false;



        }



        final body = <String, dynamic>{



          'id': data['id']?.toString() ?? '',



          'tanggal': data['tanggal'],



          'waktuStr': data['waktuStr'],



          'area': data['area'],



          'detilLokasi': data['detilLokasi'],



          'lokasi': data['lokasi'],



          'judul': data['judul'],



          'keterangan': data['keterangan'],



          '__RequestVerificationToken': csrf,



        };



        final selfPath = data['fotoDiri']?.toString();



        final eventPath = data['fotoKegiatan']?.toString();



        if (selfPath != null && selfPath.isNotEmpty) {



          body['fotoDiri'] = await MultipartFile.fromFile(selfPath);



        }



        if (eventPath != null && eventPath.isNotEmpty) {



          body['fotoKegiatan'] = await MultipartFile.fromFile(eventPath);



        }



        final res = await client.post<String>('/SafetyTalk/Submit',



            data: FormData.fromMap(body),



            options: Options(headers: {'X-Requested-With': 'XMLHttpRequest'}));



        if (res.statusCode == 200 || res.statusCode == 201) return true;



        if (attempt == 0 && _isMbsLoginPage(res.data ?? '')) {



          await _renewMbsWebSession();



          continue;



        }



        return false;



      } catch (e) {



        debugPrint('[ApiService] Safety Talk submit failed: $e');



        if (attempt == 0) {



          await _renewMbsWebSession();



          continue;



        }



      }



    }



    return false;



  }







  Future<bool> deleteSafetyTalk(int id) async {
    // 1. Try direct REST delete via candidate URLs
    final candidates = buildCandidateUrls('/tran/safety/$id');
    for (final targetUrl in candidates) {
      try {
        final res = await dio.delete(
          targetUrl,
          options: Options(
            headers: {
              if (getToken.isNotEmpty && !getToken.startsWith('offline_token_'))
                'Authorization': 'Bearer $getToken',
            },
          ),
        );
        if (res.statusCode != null && res.statusCode! >= 200 && res.statusCode! < 300) {
          return true;
        }
      } catch (_) {}
    }

    // 2. Fallback to MBS web session delete
    await _ensureMbsWebSession();
    try {
      final client = _mbsDio();
      final page = await client.get<String>('/SafetyTalk/Index');
      final csrf = _csrfToken(page.data ?? '');
      if (csrf.isEmpty) return false;

      final res = await client.post<String>('/SafetyTalk/Delete/$id',
          data: {
            '__RequestVerificationToken': csrf,
          },
          options: Options(contentType: Headers.formUrlEncodedContentType));
      return res.statusCode == 200 ||
          res.statusCode == 302 ||
          res.statusCode == 303;
    } catch (e) {
      debugPrint('[ApiService] Safety Talk delete failed: $e');
      return false;
    }
  }







  /// Master BBS wajib berasal dari MBS agar kategori dan butir perilaku di



  /// mobile selalu sama dengan halaman web.



  Future<List<Map<String, dynamic>>> getBbsCategories(String type) async {



    try {



      final res = await _mbsGetWithSession('/Bbs/GetCategories',



          queryParameters: {'type': type});



      final raw = _decodeMbsJson(res.data);



      return raw is List



          ? raw



              .whereType<Map>()



              .map((e) => Map<String, dynamic>.from(e))



              .toList()



          : const [];



    } catch (e) {



      debugPrint('[ApiService] BBS category unavailable: $e');



      return const [];



    }



  }







  Future<List<Map<String, dynamic>>> getBbsCompanies() async {



    try {



      final page = await _mbsGetWithSession('/Bbs/Index');



      final raw = RegExp(r'var globalCompaniesList = (\[.*?\]);', dotAll: true)



          .firstMatch(page.data ?? '')



          ?.group(1);



      if (raw == null) return const [];



      final decoded = _decodeMbsJson(raw);



      return decoded is List



          ? decoded



              .whereType<Map>()



              .map((row) => Map<String, dynamic>.from(row))



              .toList()



          : const [];



    } catch (e) {



      debugPrint('[ApiService] BBS company unavailable: $e');



      return const [];



    }



  }







  Future<List<Map<String, dynamic>>> getCompanies() async {



    try {



      final res = await dio.get('/companies');



      if (res.statusCode == 200 &&



          res.data is Map &&



          res.data['data'] is List) {



        return (res.data['data'] as List)



            .whereType<Map>()



            .map((e) => Map<String, dynamic>.from(e))



            .toList();



      }



    } catch (e) {



      debugPrint('[ApiService] getCompanies error: $e');



    }



    return const [];



  }







  Future<List<String>> getBbsAreas() async {



    try {



      final page = await _mbsGetWithSession('/Bbs/Index');



      final html = page.data ?? '';



      final serverRaw = RegExp(r'var serverAreas = (\[.*?\]);', dotAll: true)



          .firstMatch(html)



          ?.group(1);



      final standardRaw =



          RegExp(r'var defaultStandardAreas = (\[.*?\]);', dotAll: true)



              .firstMatch(html)



              ?.group(1);



      final names = <String>{};



      for (final raw in [serverRaw, standardRaw]) {



        final decoded = raw == null ? null : _decodeMbsJson(raw);



        if (decoded is List) {



          for (final row in decoded) {



            final name = row is Map



                ? (row['namaArea'] ??



                        row['NamaArea'] ??



                        row['name'] ??



                        row['Name'])



                    ?.toString()



                    .trim()



                : row?.toString().trim();



            if (name != null && name.isNotEmpty) {



              names.add(name);



            }



          }



        }



      }



      return names.toList()..sort();



    } catch (e) {



      debugPrint('[ApiService] BBS area unavailable: $e');



      return const [];



    }



  }







  Future<List<Map<String, dynamic>>> getBbsTopics(int categoryId) async {



    try {



      final res = await _mbsGetWithSession('/Bbs/GetTopics',



          queryParameters: {'categoryId': categoryId});



      final raw = _decodeMbsJson(res.data);



      return raw is List



          ? raw



              .whereType<Map>()



              .map((item) => Map<String, dynamic>.from(item))



              .toList()



          : const [];



    } catch (e) {



      debugPrint('[ApiService] BBS topic unavailable: $e');



      return const [];



    }



  }







  Future<List<Map<String, dynamic>>> getBbsBehaviors(int categoryId,



      {int? topicId}) async {



    try {



      final res = await _mbsGetWithSession('/Bbs/GetBehaviors',



          queryParameters: {



            'categoryId': categoryId,



            if (topicId != null) 'topicId': topicId



          });



      final raw = _decodeMbsJson(res.data);



      return raw is List



          ? raw



              .whereType<Map>()



              .map((e) => Map<String, dynamic>.from(e))



              .toList()



          : const [];



    } catch (e) {



      debugPrint('[ApiService] BBS behavior unavailable: $e');



      return const [];



    }



  }







  Future<List<Map<String, dynamic>>> searchBbsWorkers(String query,



      {int? companyId}) async {



    final cleanQ = query.trim();



    if (cleanQ.length < 2) return const [];







    // 1. Prioritize Backend API endpoint /api/bbs/workers (fast, includes PathFoto from vw_karyawan)



    try {



      final res = await dio.get(



        '/bbs/workers',



        queryParameters: {



          'q': cleanQ,



          if (companyId != null && companyId > 0) 'companyId': companyId,



        },



      );



      if (res.data is List) {



        return (res.data as List)



            .whereType<Map>()



            .map((item) => Map<String, dynamic>.from(item))



            .toList();



      }



    } catch (e) {



      debugPrint(



          '[ApiService] Backend /bbs/workers error, fallback to MBS: $e');



    }







    // 2. Fallback to Web MBS /Bbs/SearchWorker



    try {



      final res =



          await _mbsGetWithSession('/Bbs/SearchWorker', queryParameters: {



        'q': cleanQ,



        if (companyId != null && companyId > 0) 'companyId': companyId,



      });



      final raw = _decodeMbsJson(res.data);



      if (raw is List && raw.isNotEmpty) {



        return raw



            .whereType<Map>()



            .map((item) => Map<String, dynamic>.from(item))



            .toList();



      }



    } catch (e) {



      debugPrint('[ApiService] BBS worker search unavailable: $e');



    }







    // 3. Fallback to local SQLite database (offline support with photo)



    try {



      final db = await DatabaseService().database;



      final safeQ = '%$cleanQ%';



      final List<Map<String, Object?>> rows;



      if (companyId != null && companyId > 0) {



        rows = await db.rawQuery(



          '''



          SELECT no_nik as nik, nama_lengkap as nama, posisi as jabatan, departemen, perusahaan, company_id as perusahaanId, foto



          FROM employees



          WHERE (nama_lengkap LIKE ? OR no_nik LIKE ? OR nik LIKE ?)



          ORDER BY nama_lengkap ASC



          LIMIT 25



          ''',



          [safeQ, safeQ, safeQ],



        );



      } else {



        rows = await db.rawQuery(



          '''



          SELECT no_nik as nik, nama_lengkap as nama, posisi as jabatan, departemen, perusahaan, company_id as perusahaanId, foto



          FROM employees



          WHERE (nama_lengkap LIKE ? OR no_nik LIKE ? OR nik LIKE ?)



          ORDER BY nama_lengkap ASC



          LIMIT 25



          ''',



          [safeQ, safeQ, safeQ],



        );



      }



      return rows.map((r) => Map<String, dynamic>.from(r)).toList();



    } catch (e) {



      debugPrint('[ApiService] SQLite fallback error: $e');



    }







    return const [];



  }







  Future<bool> submitBbs(Map<String, dynamic> values,



      {String? photoPath}) async {



    await _ensureMbsWebSession();



    try {



      final client = _mbsDio();



      final page = await client.get<String>('/Bbs/Index');



      final csrf = _csrfToken(page.data ?? '');



      if (csrf.isEmpty || _isMbsLoginPage(page.data ?? '')) return false;



      final data = <String, dynamic>{



        ...values,



        '__RequestVerificationToken': csrf



      };



      final form = FormData();



      for (final entry in data.entries) {



        final value = entry.value;



        if (value is Iterable) {



          for (final item in value) {



            form.fields.add(MapEntry(entry.key, item.toString()));



          }



        } else {



          form.fields.add(MapEntry(entry.key, value.toString()));



        }



      }



      if (photoPath != null && photoPath.isNotEmpty) {



        form.files



            .add(MapEntry('foto', await MultipartFile.fromFile(photoPath)));



      }



      final result = await client.post<String>('/Bbs/Create', data: form);



      return result.statusCode == 200 ||



          result.statusCode == 302 ||



          result.statusCode == 303;



    } catch (e) {



      debugPrint('[ApiService] BBS submit failed: $e');



      return false;



    }



  }







  dynamic errorHandler(DioException err) {



    if (err.type == DioExceptionType.connectionTimeout ||



        err.type == DioExceptionType.sendTimeout ||



        err.type == DioExceptionType.receiveTimeout) {



      return <String, dynamic>{



        'message': 'Koneksi ke server timeout',



        'isOffline': true,



      };



    }







    if (err.type == DioExceptionType.connectionError) {



      return <String, dynamic>{



        'message': 'Tidak dapat terhubung ke server (Connection error)',



        'isOffline': true,



      };



    }







    if (err.type == DioExceptionType.badResponse) {



      final statusCode = err.response?.statusCode;



      if (statusCode == 401) {



        try {



          var res =



              Map<String, dynamic>.from(jsonDecode(err.response.toString()));



          if ((res['message'] ?? '') != '') {



            return <String, dynamic>{



              'message': res['message'],



              'isAuthError': true,



            };



          }



        } catch (_) {}



        return <String, dynamic>{



          'message':



              'Sesi login Anda telah berakhir (401 Unauthorized). Silakan logout dan login kembali.',



          'isAuthError': true,



        };



      }



      if (statusCode != null && statusCode >= 502 && statusCode <= 504) {



        return <String, dynamic>{



          'message': 'Server tidak dapat dijangkau ($statusCode)',



          'isOffline': true,



        };



      }



      try {



        var res =



            Map<String, dynamic>.from(jsonDecode(err.response.toString()));



        if ((res['message'] ?? '') != '') {



          return <String, dynamic>{'message': res['message']};



        }



        if ((res['detail'] ?? '') != '') {



          return <String, dynamic>{'message': res['detail']};



        }



        if ((res['password'] ?? '') != '' &&



            (res['password'] as List).isNotEmpty) {



          return <String, dynamic>{'message': res['password'][0]};



        }



      } catch (_) {}



    }







    if (err.response == null) {



      final msg = err.message?.toString() ?? 'Koneksi ke server terputus';



      return <String, dynamic>{



        'message': msg,



        'isOffline': true,



      };



    }







    try {



      return Map<String, dynamic>.from(jsonDecode(err.response.toString()));



    } catch (_) {



      return <String, dynamic>{



        'message': err.message?.toString() ?? 'Terjadi kesalahan sistem'



      };



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>>



      getSapQualityDashboard({



    String? nik,



    int? year,



    int? month,



  }) async {



    try {



      final query = <String, dynamic>{};



      if (nik != null && nik.isNotEmpty) query['nik'] = nik;



      if (year != null) query['year'] = year;



      if (month != null) query['month'] = month;







      final res = await dio.get('/performance/sap-quality-dashboard',



          queryParameters: query);



      if (res.statusCode == 200 && res.data != null) {



        return Right(Map<String, dynamic>.from(res.data));



      }



      return const Left({'message': 'Gagal mengambil data kualitas SAP.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  // ==================== DPA (Driver Performance Assessment) ====================



  Future<Response> _dpaRequest(



    String path, {



    String method = 'GET',



    dynamic data,



    Map<String, dynamic>? queryParameters,



  }) async {



    final cleanPath = path.startsWith('/') ? path : '/$path';



    final List<String> targets = _buildCandidateUrls(cleanPath);







    DioException? lastDioError;



    Exception? lastException;







    for (final targetUrl in targets) {



      try {



        final client = Dio(BaseOptions(



          headers: {



            'Accept': 'application/json',



            'Connection': 'Keep-Alive',



            'company': company,



            if (getToken.isNotEmpty && !getToken.startsWith('offline_token_'))



              'Authorization': 'Bearer $_token',



          },



          contentType: Headers.jsonContentType,



          responseType: ResponseType.json,



          connectTimeout: const Duration(seconds: 4),



          receiveTimeout: const Duration(seconds: 8),



        ));







        final res = await client.request(



          targetUrl,



          data: data,



          queryParameters: queryParameters,



          options: Options(method: method),



        );







        if (res.statusCode != null &&



            res.statusCode! >= 200 &&



            res.statusCode! < 300) {



          _updateActiveBaseUrlFromTarget(targetUrl);



          return res;



        }



      } on DioException catch (e) {



        lastDioError = e;



        if (e.response?.statusCode == 404 ||



            e.type == DioExceptionType.connectionTimeout ||



            e.type == DioExceptionType.connectionError ||



            e.type == DioExceptionType.unknown) {



          continue;



        }



        rethrow;



      } catch (e) {



        lastException = e is Exception ? e : Exception(e.toString());



      }



    }







    if (lastDioError != null) throw lastDioError;



    throw lastException ?? Exception('Gagal menghubungi server DPA');



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> getDpaList({



    String? nik,



    String? search,



    int page = 1,



    int pageSize = 50,



  }) async {



    try {



      final query = <String, dynamic>{



        'page': page,



        'pageSize': pageSize,



      };



      if (nik != null && nik.isNotEmpty) query['nik'] = nik;



      if (search != null && search.isNotEmpty) query['search'] = search;







      final res = await _dpaRequest('/dpa', queryParameters: query);



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal mengambil data penilaian driver.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> getDpaDetail(



      int id) async {



    try {



      final res = await _dpaRequest('/dpa/$id');



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left(



          {'message': 'Gagal mengambil detail penilaian driver.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, List<dynamic>>> searchDpaDriver(



      String query) async {



    try {



      final res = await _dpaRequest('/dpa/search-driver',



          queryParameters: {'query': query});



      if (res.data is List) {



        return Right(List<dynamic>.from(res.data as List));



      }



      return const Right([]);



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> addDpaDriver(



      String driverNama,



      {String? createdByNik}) async {



    try {



      final res = await _dpaRequest('/dpa/add-driver', method: 'POST', data: {



        'driverNama': driverNama,



        'createdByNik': createdByNik,



      });



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal menambahkan driver.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> saveDpaReport(



      Map<String, dynamic> data) async {



    try {



      final res = await _dpaRequest('/dpa', method: 'POST', data: data);



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal menyimpan penilaian driver.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> deleteDpaReport(



      int id) async {



    try {



      final res = await _dpaRequest('/dpa/$id', method: 'DELETE');



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  // ==================== FCI (Front Condition Index) ====================



  Future<Response> _fciRequest(



    String path, {



    String method = 'GET',



    dynamic data,



    Map<String, dynamic>? queryParameters,



  }) async {



    final cleanPath = path.startsWith('/') ? path : '/$path';



    final List<String> targets = _buildCandidateUrls(cleanPath);







    DioException? lastDioError;



    Exception? lastException;







    for (final targetUrl in targets) {



      try {



        final client = Dio(BaseOptions(



          headers: {



            'Accept': 'application/json',



            'Connection': 'Keep-Alive',



            'company': company,



            if (getToken.isNotEmpty && !getToken.startsWith('offline_token_'))



              'Authorization': 'Bearer $_token',



          },



          contentType: data is FormData



              ? 'multipart/form-data'



              : Headers.jsonContentType,



          responseType: ResponseType.json,



          connectTimeout: const Duration(seconds: 4),



          receiveTimeout: const Duration(seconds: 10),



        ));







        final res = await client.request(



          targetUrl,



          data: data,



          queryParameters: queryParameters,



          options: Options(method: method),



        );







        if (res.statusCode != null &&



            res.statusCode! >= 200 &&



            res.statusCode! < 300) {



          _updateActiveBaseUrlFromTarget(targetUrl);



          return res;



        }



      } on DioException catch (e) {



        lastDioError = e;



        if (e.response?.statusCode == 404 ||



            e.type == DioExceptionType.connectionTimeout ||



            e.type == DioExceptionType.connectionError ||



            e.type == DioExceptionType.unknown) {



          continue;



        }



        rethrow;



      } catch (e) {



        lastException = e is Exception ? e : Exception(e.toString());



      }



    }







    if (lastDioError != null) throw lastDioError;



    throw lastException ?? Exception('Gagal menghubungi server FCI');



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> getFciList({



    String? userNik,



    String? userNama,



    int? companyId,



    String? companyName,



    String? scope,



    String? search,



    String? pit,



    String? kategori,



    DateTime? startDate,



    DateTime? endDate,



    int page = 1,



    int pageSize = 50,



  }) async {



    try {



      final query = <String, dynamic>{



        'page': page,



        'pageSize': pageSize,



      };



      if (userNik != null && userNik.isNotEmpty) query['userNik'] = userNik;



      if (userNama != null && userNama.isNotEmpty) query['userNama'] = userNama;



      if (companyId != null && companyId > 0) query['companyId'] = companyId;



      if (companyName != null && companyName.isNotEmpty)



        query['companyName'] = companyName;



      if (scope != null && scope.isNotEmpty) query['scope'] = scope;



      if (search != null && search.isNotEmpty) query['search'] = search;



      if (pit != null && pit.isNotEmpty) query['pit'] = pit;



      if (kategori != null && kategori.isNotEmpty) query['kategori'] = kategori;



      if (startDate != null) query['startDate'] = startDate.toIso8601String();



      if (endDate != null) query['endDate'] = endDate.toIso8601String();







      final res = await _fciRequest('/fci', queryParameters: query);



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal mengambil data laporan FCI.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> getFciDetail(



      int id) async {



    try {



      final res = await _fciRequest('/fci/$id');



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal mengambil detail laporan FCI.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> saveFciReport(



      FormData data) async {



    try {



      final res = await _fciRequest('/fci', method: 'POST', data: data);



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal menyimpan laporan FCI.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> deleteFciReport(



      int id) async {



    try {



      final res = await _fciRequest('/fci/$id', method: 'DELETE');



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  // ==================== RCI (Road Condition Index) ====================



  Future<Response> _rciRequest(



    String path, {



    String method = 'GET',



    dynamic data,



    Map<String, dynamic>? queryParameters,



  }) async {



    final cleanPath = path.startsWith('/') ? path : '/$path';



    final List<String> targets = _buildCandidateUrls(cleanPath);







    DioException? lastDioError;



    Exception? lastException;







    for (final targetUrl in targets) {



      try {



        final client = Dio(BaseOptions(



          headers: {



            'Accept': 'application/json',



            'Connection': 'Keep-Alive',



            'company': company,



            if (getToken.isNotEmpty && !getToken.startsWith('offline_token_'))



              'Authorization': 'Bearer $_token',



          },



          contentType: data is FormData



              ? 'multipart/form-data'



              : Headers.jsonContentType,



          responseType: ResponseType.json,



          connectTimeout: const Duration(seconds: 4),



          receiveTimeout: const Duration(seconds: 10),



        ));







        final res = await client.request(



          targetUrl,



          data: data,



          queryParameters: queryParameters,



          options: Options(method: method),



        );







        if (res.statusCode != null &&



            res.statusCode! >= 200 &&



            res.statusCode! < 300) {



          _updateActiveBaseUrlFromTarget(targetUrl);



          return res;



        }



      } on DioException catch (e) {



        lastDioError = e;



        if (e.response?.statusCode == 404 ||



            e.type == DioExceptionType.connectionTimeout ||



            e.type == DioExceptionType.connectionError ||



            e.type == DioExceptionType.unknown) {



          continue;



        }



        rethrow;



      } catch (e) {



        lastException = e is Exception ? e : Exception(e.toString());



      }



    }







    if (lastDioError != null) throw lastDioError;



    throw lastException ?? Exception('Gagal menghubungi server RCI');



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> getRciList({



    String? userNik,



    String? userNama,



    int? companyId,



    String? companyName,



    String? scope,



    String? search,



    String? namaJalan,



    String? kategori,



    String? statusFilter,



    DateTime? startDate,



    DateTime? endDate,



    int page = 1,



    int pageSize = 50,



  }) async {



    try {



      final query = <String, dynamic>{



        'page': page,



        'pageSize': pageSize,



      };



      if (userNik != null && userNik.isNotEmpty) query['userNik'] = userNik;



      if (userNama != null && userNama.isNotEmpty) query['userNama'] = userNama;



      if (companyId != null && companyId > 0) query['companyId'] = companyId;



      if (companyName != null && companyName.isNotEmpty)



        query['companyName'] = companyName;



      if (scope != null && scope.isNotEmpty) query['scope'] = scope;



      if (search != null && search.isNotEmpty) query['search'] = search;



      if (namaJalan != null && namaJalan.isNotEmpty)



        query['namaJalan'] = namaJalan;



      if (kategori != null && kategori.isNotEmpty) query['kategori'] = kategori;



      if (statusFilter != null && statusFilter.isNotEmpty)



        query['statusFilter'] = statusFilter;



      if (startDate != null) query['startDate'] = startDate.toIso8601String();



      if (endDate != null) query['endDate'] = endDate.toIso8601String();







      final res = await _rciRequest('/rci', queryParameters: query);



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal mengambil data laporan RCI.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> getRciDetail(



      int id) async {



    try {



      final res = await _rciRequest('/rci/$id');



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal mengambil detail laporan RCI.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> saveRciReport(



      FormData data) async {



    try {



      final res = await _rciRequest('/rci', method: 'POST', data: data);



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal menyimpan laporan RCI.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> approveRciReport(



    int id, {



    required String nik,



    required String nama,



    required String role,



    String status = 'Approved',



    String? notes,



  }) async {



    try {



      final body = {



        'nik': nik,



        'nama': nama,



        'role': role,



        'status': status,



        if (notes != null && notes.isNotEmpty) 'notes': notes,



      };



      final res =



          await _rciRequest('/rci/$id/approve', method: 'POST', data: body);



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal menyetujui laporan RCI.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> deleteRciReport(



      int id) async {



    try {



      final res = await _rciRequest('/rci/$id', method: 'DELETE');



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<List<Map<String, dynamic>>> searchRciEmployees(



    String q, {



    int? companyId,



    String? companyName,



    int limit = 60,



  }) async {



    try {



      final res = await _rciRequest('/rci/search-employees', queryParameters: {



        if (q.trim().isNotEmpty) 'q': q.trim(),



        if (companyId != null && companyId > 0) 'companyId': companyId,



        if (companyName != null && companyName.isNotEmpty)



          'companyName': companyName,



        'limit': limit,



      });



      if (res.data is Map && res.data['data'] is List) {



        final list = res.data['data'] as List;



        return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();



      }



      return [];



    } catch (_) {



      return [];



    }



  }







  /// Search PIC employees who have SAP Target (bukan semua karyawan)



  Future<List<Map<String, dynamic>>?> searchFciPicEmployees(



    String query, {



    int? companyId,



    String? companyName,



    int limit = 100,



  }) async {



    try {



      final res = await dio.get(



        '/fci/pic-employees',



        queryParameters: {



          if (query.trim().isNotEmpty) 'query': query.trim(),



          if (companyId != null && companyId > 0) 'companyId': companyId,



          if (companyName != null && companyName.isNotEmpty)



            'companyName': companyName,



          'limit': limit,



        },



      );



      if (res.statusCode == 200 && res.data != null) {



        final data = res.data['data'];



        if (data is List) {



          return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();



        }



      }



      return null;



    } catch (e) {



      debugPrint('[ApiService] searchFciPicEmployees error: $e');



      return null;



    }



  }







  // ==================== DCI (Disposal Condition Index) ====================



  Future<Response> _dciRequest(



    String path, {



    String method = 'GET',



    dynamic data,



    Map<String, dynamic>? queryParameters,



  }) async {



    final cleanPath = path.startsWith('/') ? path : '/$path';



    final List<String> targets = _buildCandidateUrls(cleanPath);







    DioException? lastDioError;



    Exception? lastException;







    for (final targetUrl in targets) {



      try {



        final client = Dio(BaseOptions(



          headers: {



            'Accept': 'application/json',



            'Connection': 'Keep-Alive',



            'company': company,



            if (getToken.isNotEmpty && !getToken.startsWith('offline_token_'))



              'Authorization': 'Bearer $_token',



          },



          contentType: data is FormData



              ? 'multipart/form-data'



              : Headers.jsonContentType,



          responseType: ResponseType.json,



          connectTimeout: const Duration(seconds: 4),



          receiveTimeout: const Duration(seconds: 10),



        ));







        final res = await client.request(



          targetUrl,



          data: data,



          queryParameters: queryParameters,



          options: Options(method: method),



        );







        if (res.statusCode != null &&



            res.statusCode! >= 200 &&



            res.statusCode! < 300) {



          _updateActiveBaseUrlFromTarget(targetUrl);



          return res;



        }



      } on DioException catch (e) {



        lastDioError = e;



        if (e.response?.statusCode == 404 ||



            e.type == DioExceptionType.connectionTimeout ||



            e.type == DioExceptionType.connectionError ||



            e.type == DioExceptionType.unknown) {



          continue;



        }



        rethrow;



      } catch (e) {



        lastException = e is Exception ? e : Exception(e.toString());



      }



    }







    if (lastDioError != null) throw lastDioError;



    throw lastException ?? Exception('Gagal menghubungi server DCI');



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> getDciList({



    String? userNik,



    String? userNama,



    int? companyId,



    String? companyName,



    String? scope,



    String? search,



    String? disposal,



    String? kategori,



    DateTime? startDate,



    DateTime? endDate,



    int page = 1,



    int pageSize = 50,



  }) async {



    try {



      final query = <String, dynamic>{



        'page': page,



        'pageSize': pageSize,



      };



      if (userNik != null && userNik.isNotEmpty) query['userNik'] = userNik;



      if (userNama != null && userNama.isNotEmpty) query['userNama'] = userNama;



      if (companyId != null && companyId > 0) query['companyId'] = companyId;



      if (companyName != null && companyName.isNotEmpty)



        query['companyName'] = companyName;



      if (scope != null && scope.isNotEmpty) query['scope'] = scope;



      if (search != null && search.isNotEmpty) query['search'] = search;



      if (disposal != null && disposal.isNotEmpty) query['disposal'] = disposal;



      if (kategori != null && kategori.isNotEmpty) query['kategori'] = kategori;



      if (startDate != null) query['startDate'] = startDate.toIso8601String();



      if (endDate != null) query['endDate'] = endDate.toIso8601String();







      final res = await _dciRequest('/dci', queryParameters: query);



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal mengambil data laporan DCI.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> getDciDetail(



      int id) async {



    try {



      final res = await _dciRequest('/dci/$id');



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal mengambil detail laporan DCI.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> saveDciReport(



      FormData data) async {



    try {



      final res = await _dciRequest('/dci', method: 'POST', data: data);



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal menyimpan laporan DCI.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> deleteDciReport(



      int id) async {



    try {



      final res = await _dciRequest('/dci/$id', method: 'DELETE');



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> getDciSuggestions(



      {String? disposal}) async {



    try {



      final query = <String, dynamic>{};



      if (disposal != null && disposal.isNotEmpty) query['disposal'] = disposal;



      final res = await _dciRequest('/dci/suggestions', queryParameters: query);



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal mengambil saran rekomendasi DCI.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<List<Map<String, dynamic>>> searchDciEmployees(



    String q, {



    int? companyId,



    String? companyName,



    int limit = 60,



  }) async {



    try {



      final res = await _dciRequest('/dci/search-employees', queryParameters: {



        if (q.trim().isNotEmpty) 'q': q.trim(),



        if (companyId != null && companyId > 0) 'companyId': companyId,



        if (companyName != null && companyName.isNotEmpty)



          'companyName': companyName,



        'limit': limit,



      });



      if (res.data is Map && res.data['data'] is List) {



        final list = res.data['data'] as List;



        return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();



      }



      return [];



    } catch (_) {



      return [];



    }



  }







  // ==================== SPI (Sediment Pond Index) ====================



  Future<Response> _spiRequest(



    String path, {



    String method = 'GET',



    dynamic data,



    Map<String, dynamic>? queryParameters,



  }) =>



      _dciRequest(path.startsWith('/spi') ? path : '/spi$path',



          method: method, data: data, queryParameters: queryParameters);







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> getSpiList({



    String? userNik,



    String? userNama,



    int? companyId,



    String? companyName,



    String? scope,



    String? search,



    String? kolam,



    String? kategori,



    DateTime? startDate,



    DateTime? endDate,



    int page = 1,



    int pageSize = 50,



  }) async {



    try {



      final query = <String, dynamic>{



        'page': page,



        'pageSize': pageSize,



      };



      if (userNik != null && userNik.isNotEmpty) query['userNik'] = userNik;



      if (userNama != null && userNama.isNotEmpty) query['userNama'] = userNama;



      if (companyId != null && companyId > 0) query['companyId'] = companyId;



      if (companyName != null && companyName.isNotEmpty)



        query['companyName'] = companyName;



      if (scope != null && scope.isNotEmpty) query['scope'] = scope;



      if (search != null && search.isNotEmpty) query['search'] = search;



      if (kolam != null && kolam.isNotEmpty) query['kolam'] = kolam;



      if (kategori != null && kategori.isNotEmpty) query['kategori'] = kategori;



      if (startDate != null) query['startDate'] = startDate.toIso8601String();



      if (endDate != null) query['endDate'] = endDate.toIso8601String();







      final res = await _spiRequest('/spi', queryParameters: query);



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal mengambil data laporan SPI.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> getSpiDetail(



      int id) async {



    try {



      final res = await _spiRequest('/spi/$id');



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal mengambil detail laporan SPI.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> saveSpiReport(



      FormData data) async {



    try {



      final res = await _spiRequest('/spi', method: 'POST', data: data);



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal menyimpan laporan SPI.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> deleteSpiReport(



      int id) async {



    try {



      final res = await _spiRequest('/spi/$id', method: 'DELETE');



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>>



      getSpiSuggestions() async {



    try {



      final res = await _spiRequest('/spi/suggestions');



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal mengambil rekomendasi SPI.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  // ==================== GCI (Geotechnical Condition Index) ====================



  Future<Response> _gciRequest(



    String path, {



    String method = 'GET',



    dynamic data,



    Map<String, dynamic>? queryParameters,



  }) =>



      _dciRequest(path.startsWith('/gci') ? path : '/gci$path',



          method: method, data: data, queryParameters: queryParameters);







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> getGciList({



    String? userNik,



    String? userNama,



    int? companyId,



    String? companyName,



    String? scope,



    String? search,



    String? pit,



    String? areaType,



    String? kategori,



    String? tarpLevel,



    DateTime? startDate,



    DateTime? endDate,



    int page = 1,



    int pageSize = 50,



  }) async {



    try {



      final query = <String, dynamic>{



        'page': page,



        'pageSize': pageSize,



      };



      if (userNik != null && userNik.isNotEmpty) query['userNik'] = userNik;



      if (userNama != null && userNama.isNotEmpty) query['userNama'] = userNama;



      if (companyId != null && companyId > 0) query['companyId'] = companyId;



      if (companyName != null && companyName.isNotEmpty)



        query['companyName'] = companyName;



      if (scope != null && scope.isNotEmpty) query['scope'] = scope;



      if (search != null && search.isNotEmpty) query['search'] = search;



      if (pit != null && pit.isNotEmpty) query['pit'] = pit;



      if (areaType != null && areaType.isNotEmpty) query['areaType'] = areaType;



      if (kategori != null && kategori.isNotEmpty) query['kategori'] = kategori;



      if (tarpLevel != null && tarpLevel.isNotEmpty)



        query['tarpLevel'] = tarpLevel;



      if (startDate != null) query['startDate'] = startDate.toIso8601String();



      if (endDate != null) query['endDate'] = endDate.toIso8601String();







      final res = await _gciRequest('/gci', queryParameters: query);



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal mengambil data laporan GCI.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> getGciDetail(



      int id) async {



    try {



      final res = await _gciRequest('/gci/$id');



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal mengambil detail laporan GCI.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> saveGciReport(



      FormData data) async {



    try {



      final res = await _gciRequest('/gci', method: 'POST', data: data);



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal menyimpan laporan GCI.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> deleteGciReport(



      int id) async {



    try {



      final res = await _gciRequest('/gci/$id', method: 'DELETE');



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Right({});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>>



      getGciSuggestions() async {



    try {



      final res = await _gciRequest('/gci/suggestions');



      if (res.data is Map) {



        return Right(Map<String, dynamic>.from(res.data as Map));



      }



      return const Left({'message': 'Gagal mengambil saran rekomendasi GCI.'});



    } on DioException catch (e) {



      return Left(errorHandler(e) as Map<String, dynamic>);



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  // ==========================================



  // APPROVAL CENTER (BIMA - OHS)



  // ==========================================







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>>



      checkApprovalCenterStatus({String? nik}) async {



    try {



      final activeNik = (nik ??



              PreferenceService.getUser() ??



              PreferenceService.getProfile()?.noNik ??



              PreferenceService.getOfflineNik() ??



              '')



          .trim();



      final targets = _buildSpecialPermitCandidateUrls(



          '/approval-center/status?nik=$activeNik');







      Response? lastResponse;



      DioException? lastDioError;



      final fastOptions = Options(



        sendTimeout: const Duration(seconds: 3),



        receiveTimeout: const Duration(seconds: 4),



      );



      for (final url in targets) {



        try {



          final res = await dio.get(url, options: fastOptions).timeout(const Duration(seconds: 4));

          if (res.statusCode == 200 && res.data is Map) {
            _updateActiveBaseUrlFromTarget(url);
            return Right(Map<String, dynamic>.from(res.data as Map));
          }



          lastResponse = res;



        } on DioException catch (de) {



          lastDioError = de;



        } catch (_) {}



      }



      if (lastResponse != null && lastResponse.data is Map) {



        return Right(Map<String, dynamic>.from(lastResponse.data as Map));



      }



      if (lastDioError != null) {



        return Left(errorHandler(lastDioError) as Map<String, dynamic>);



      }



      return const Left({'message': 'Gagal memeriksa status approval BIMA'});



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>>



      getPendingApprovals({



    String? nik,



    String? module,



    int page = 1,



    int pageSize = 50,



  }) async {



    try {



      final activeNik = (nik ??



              PreferenceService.getUser() ??



              PreferenceService.getProfile()?.noNik ??



              PreferenceService.getOfflineNik() ??



              '')



          .trim();



      final query =



          'nik=$activeNik&module=${module ?? 'ALL'}&page=$page&pageSize=$pageSize';



      final targets =



          _buildSpecialPermitCandidateUrls('/approval-center/pending?$query');







      Response? lastResponse;



      DioException? lastDioError;



      final fastOptions = Options(



        sendTimeout: const Duration(seconds: 4),



        receiveTimeout: const Duration(seconds: 4),



      );



      for (final url in targets) {



        try {



          final res = await dio.get(url, options: fastOptions).timeout(const Duration(seconds: 4));

          if (res.statusCode == 200 && res.data is Map) {
            _updateActiveBaseUrlFromTarget(url);
            return Right(Map<String, dynamic>.from(res.data as Map));
          }



          lastResponse = res;



        } on DioException catch (de) {



          lastDioError = de;



        } catch (_) {}



      }



      if (lastResponse != null && lastResponse.data is Map) {



        return Right(Map<String, dynamic>.from(lastResponse.data as Map));



      }



      if (lastDioError != null) {



        return Left(errorHandler(lastDioError) as Map<String, dynamic>);



      }



      return const Left({'message': 'Gagal mengambil daftar approval'});



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> getMySubmissions({



    String? nik,



    String? module,



    int page = 1,



    int pageSize = 50,



  }) async {



    try {



      final activeNik = (nik ??



              PreferenceService.getUser() ??



              PreferenceService.getProfile()?.noNik ??



              PreferenceService.getOfflineNik() ??



              '')



          .trim();



      final query =



          'nik=$activeNik&module=${module ?? 'ALL'}&page=$page&pageSize=$pageSize';



      final targets = _buildSpecialPermitCandidateUrls(



          '/approval-center/submissions?$query');







      Response? lastResponse;



      DioException? lastDioError;



      final fastOptions = Options(



        sendTimeout: const Duration(seconds: 4),



        receiveTimeout: const Duration(seconds: 4),



      );



      for (final url in targets) {



        try {



          final res = await dio.get(url, options: fastOptions).timeout(const Duration(seconds: 4));

          if (res.statusCode == 200 && res.data is Map) {
            _updateActiveBaseUrlFromTarget(url);
            return Right(Map<String, dynamic>.from(res.data as Map));
          }



          lastResponse = res;



        } on DioException catch (de) {



          lastDioError = de;



        } catch (_) {}



      }



      if (lastResponse != null && lastResponse.data is Map) {



        return Right(Map<String, dynamic>.from(lastResponse.data as Map));



      }



      if (lastDioError != null) {



        return Left(errorHandler(lastDioError) as Map<String, dynamic>);



      }



      return const Left({'message': 'Gagal mengambil riwayat pengajuan'});



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> getApprovalDetail(



      int approvalId,



      {String? nik}) async {



    try {



      final activeNik = (nik ??



              PreferenceService.getUser() ??



              PreferenceService.getProfile()?.noNik ??



              PreferenceService.getOfflineNik() ??



              '')



          .trim();



      final targets = _buildSpecialPermitCandidateUrls(



          '/approval-center/detail/$approvalId?nik=$activeNik');



      Response? lastResponse;



      DioException? lastDioError;



      final fastOptions = Options(



        sendTimeout: const Duration(seconds: 4),



        receiveTimeout: const Duration(seconds: 4),



      );



      for (final url in targets) {



        try {



          final res = await dio.get(url, options: fastOptions).timeout(const Duration(seconds: 4));

          if (res.statusCode == 200 && res.data is Map) {
            _updateActiveBaseUrlFromTarget(url);
            return Right(Map<String, dynamic>.from(res.data as Map));
          }



          lastResponse = res;



        } on DioException catch (de) {



          lastDioError = de;



        } catch (_) {}



      }



      if (lastResponse != null && lastResponse.data is Map) {



        return Right(Map<String, dynamic>.from(lastResponse.data as Map));



      }



      if (lastDioError != null) {



        return Left(errorHandler(lastDioError) as Map<String, dynamic>);



      }



      return const Left({'message': 'Gagal mengambil detail approval'});



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>>



      postApprovalAction({



    required int approvalId,



    required String action,



    String? notes,



    String? userNik,



    String? userName,



  }) async {



    try {



      final activeNik = (userNik ??



              PreferenceService.getUser() ??



              PreferenceService.getProfile()?.noNik ??



              PreferenceService.getOfflineNik() ??



              '')



          .trim();



      final activeName = userName ??



          PreferenceService.getProfile()?.namaLengkap ??



          PreferenceService.getAuth()?.user?.name ??



          '';



      final payload = {



        'approvalId': approvalId,



        'action': action,



        'notes': notes,



        'userNik': activeNik,



        'userName': activeName,



      };







      final targets =



          _buildSpecialPermitCandidateUrls('/approval-center/action');



      Response? lastResponse;



      DioException? lastDioError;



      final fastOptions = Options(



        sendTimeout: const Duration(seconds: 4),



        receiveTimeout: const Duration(seconds: 4),



      );



      for (final url in targets) {



        try {



          final res = await dio.post(url, data: payload, options: fastOptions);



          if (res.statusCode == 200 && res.data is Map) {



            return Right(Map<String, dynamic>.from(res.data as Map));



          }



          lastResponse = res;



        } on DioException catch (de) {



          lastDioError = de;



        } catch (_) {}



      }



      if (lastResponse != null && lastResponse.data is Map) {



        return Right(Map<String, dynamic>.from(lastResponse.data as Map));



      }



      if (lastDioError != null) {



        return Left(errorHandler(lastDioError) as Map<String, dynamic>);



      }



      return const Left({'message': 'Gagal mengirim tindakan approval'});



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>>



      processBatchApprovalAction({



    required List<int> approvalIds,



    required String action,



    String? notes,



  }) async {



    try {



      final user = PreferenceService.getUser();



      final profile = PreferenceService.getProfile();



      final activeNik =



          (user ?? profile?.noNik ?? PreferenceService.getOfflineNik() ?? '')



              .trim();



      final activeName = profile?.namaLengkap ?? '';







      final payload = {



        'approvalIds': approvalIds,



        'action': action,



        'notes': notes,



        'userNik': activeNik,



        'userName': activeName,



      };







      final targets =



          _buildSpecialPermitCandidateUrls('/approval-center/batch-action');



      Response? lastResponse;



      DioException? lastDioError;



      final fastOptions = Options(



        sendTimeout: const Duration(seconds: 5),



        receiveTimeout: const Duration(seconds: 5),



      );



      for (final url in targets) {



        try {



          final res = await dio.post(url, data: payload, options: fastOptions);



          if (res.statusCode == 200 && res.data is Map) {



            return Right(Map<String, dynamic>.from(res.data as Map));



          }



          lastResponse = res;



        } on DioException catch (de) {



          lastDioError = de;



        } catch (_) {}



      }



      if (lastResponse != null && lastResponse.data is Map) {



        return Right(Map<String, dynamic>.from(lastResponse.data as Map));



      }



      if (lastDioError != null) {



        return Left(errorHandler(lastDioError) as Map<String, dynamic>);



      }



      return const Left({'message': 'Gagal memproses batch approval'});



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  // ==========================================



  // SPECIAL PERMIT FOLLOW-UP & HIGH RISK ALERT



  // ==========================================







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>> getSpecialPermits({



    String? status,



    String? search,



  }) async {



    try {



      final profile = PreferenceService.getProfile();



      final user = PreferenceService.getUser();



      final activeNik =



          (user ?? profile?.noNik ?? PreferenceService.getOfflineNik() ?? '')



              .trim();







      final queryParams = <String>[];



      if (activeNik.isNotEmpty) queryParams.add('nik=$activeNik');



      if (status != null && status.isNotEmpty)



        queryParams.add('status=${Uri.encodeComponent(status)}');



      if (search != null && search.isNotEmpty)



        queryParams.add('search=${Uri.encodeComponent(search)}');



      final query = queryParams.isNotEmpty ? '?${queryParams.join('&')}' : '';







      final targets =



          _buildSpecialPermitCandidateUrls('/special-permit/list$query');



      Response? lastResponse;



      DioException? lastDioError;



      final fastOptions = Options(



        sendTimeout: const Duration(seconds: 4),



        receiveTimeout: const Duration(seconds: 4),



      );



      for (final url in targets) {



        try {



          final res = await dio.get(url, options: fastOptions).timeout(const Duration(seconds: 4));

          if (res.statusCode == 200 && res.data is Map) {
            _updateActiveBaseUrlFromTarget(url);
            return Right(Map<String, dynamic>.from(res.data as Map));
          }



          lastResponse = res;



        } on DioException catch (de) {



          lastDioError = de;



        } catch (_) {}



      }



      if (lastResponse != null && lastResponse.data is Map) {



        return Right(Map<String, dynamic>.from(lastResponse.data as Map));



      }



      if (lastDioError != null) {



        return Left(errorHandler(lastDioError) as Map<String, dynamic>);



      }



      return const Left({'message': 'Gagal mengambil data special permit'});



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>>



      getSpecialPermitDetail(String permitId) async {



    try {



      final targets =



          _buildSpecialPermitCandidateUrls('/special-permit/detail/$permitId');



      Response? lastResponse;



      DioException? lastDioError;



      final fastOptions = Options(



        sendTimeout: const Duration(seconds: 4),



        receiveTimeout: const Duration(seconds: 4),



      );



      for (final url in targets) {



        try {



          final res = await dio.get(url, options: fastOptions).timeout(const Duration(seconds: 4));

          if (res.statusCode == 200 && res.data is Map) {
            _updateActiveBaseUrlFromTarget(url);
            return Right(Map<String, dynamic>.from(res.data as Map));
          }



          lastResponse = res;



        } on DioException catch (de) {



          lastDioError = de;



        } catch (_) {}



      }



      if (lastResponse != null && lastResponse.data is Map) {



        return Right(Map<String, dynamic>.from(lastResponse.data as Map));



      }



      if (lastDioError != null) {



        return Left(errorHandler(lastDioError) as Map<String, dynamic>);



      }



      return const Left({'message': 'Gagal mengambil detail special permit'});



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>>



      createSpecialPermitFollowup(



    Map<String, dynamic> payload,



  ) async {



    try {



      final user = PreferenceService.getUser();



      final profile = PreferenceService.getProfile();



      final activeNik =



          (user ?? profile?.noNik ?? PreferenceService.getOfflineNik() ?? '')



              .trim();



      final activeName = profile?.namaLengkap ?? '';







      if ((payload['inspectorNik'] == null ||



              payload['inspectorNik'].toString().isEmpty) &&



          activeNik.isNotEmpty) {



        payload['inspectorNik'] = activeNik;



      }



      if ((payload['inspectorName'] == null ||



              payload['inspectorName'].toString().isEmpty) &&



          activeName.isNotEmpty) {



        payload['inspectorName'] = activeName;



      }







      final targets =



          _buildSpecialPermitCandidateUrls('/special-permit/followup');



      Response? lastResponse;



      DioException? lastDioError;



      final fastOptions = Options(



        sendTimeout: const Duration(seconds: 5),



        receiveTimeout: const Duration(seconds: 5),



      );



      for (final url in targets) {



        try {



          final res = await dio.post(url, data: payload, options: fastOptions);



          if (res.statusCode == 200 && res.data is Map) {



            return Right(Map<String, dynamic>.from(res.data as Map));



          }



          lastResponse = res;



        } on DioException catch (de) {



          lastDioError = de;



        } catch (_) {}



      }



      if (lastResponse != null && lastResponse.data is Map) {



        return Right(Map<String, dynamic>.from(lastResponse.data as Map));



      }



      if (lastDioError != null) {



        return Left(errorHandler(lastDioError) as Map<String, dynamic>);



      }



      return const Left(



          {'message': 'Gagal menyimpan follow-up special permit'});



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>>



      getSpecialPermitAlerts() async {



    try {



      final profile = PreferenceService.getProfile();



      final user = PreferenceService.getUser();



      final activeNik =



          (user ?? profile?.noNik ?? PreferenceService.getOfflineNik() ?? '')



              .trim();







      final targets = _buildSpecialPermitCandidateUrls(



          '/special-permit/alerts?nik=$activeNik');



      Response? lastResponse;



      DioException? lastDioError;



      final fastOptions = Options(



        sendTimeout: const Duration(seconds: 4),



        receiveTimeout: const Duration(seconds: 4),



      );



      for (final url in targets) {



        try {



          final res = await dio.get(url, options: fastOptions).timeout(const Duration(seconds: 4));

          if (res.statusCode == 200 && res.data is Map) {
            _updateActiveBaseUrlFromTarget(url);
            return Right(Map<String, dynamic>.from(res.data as Map));
          }



          lastResponse = res;



        } on DioException catch (de) {



          lastDioError = de;



        } catch (_) {}



      }



      if (lastResponse != null && lastResponse.data is Map) {



        return Right(Map<String, dynamic>.from(lastResponse.data as Map));



      }



      if (lastDioError != null) {



        return Left(errorHandler(lastDioError) as Map<String, dynamic>);



      }



      return const Left({'message': 'Gagal mengambil alert special permit'});



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<Either<Map<String, dynamic>, Map<String, dynamic>>>



      reassignSpecialPermitInspector({



    required String permitId,



    required String newInspectorNik,



    required String newInspectorName,



    String? reason,



  }) async {



    try {



      final payload = {



        'specialPermitId': permitId,



        'newInspectorNik': newInspectorNik,



        'newInspectorName': newInspectorName,



        'reason': reason ?? 'Dialihkan oleh PJO',



      };







      final targets =



          _buildSpecialPermitCandidateUrls('/special-permit/reassign');



      Response? lastResponse;



      DioException? lastDioError;



      final fastOptions = Options(



        sendTimeout: const Duration(seconds: 4),



        receiveTimeout: const Duration(seconds: 4),



      );



      for (final url in targets) {



        try {



          final res = await dio.post(url, data: payload, options: fastOptions);



          if (res.statusCode == 200 && res.data is Map) {



            return Right(Map<String, dynamic>.from(res.data as Map));



          }



          lastResponse = res;



        } on DioException catch (de) {



          lastDioError = de;



        } catch (_) {}



      }



      if (lastResponse != null && lastResponse.data is Map) {



        return Right(Map<String, dynamic>.from(lastResponse.data as Map));



      }



      if (lastDioError != null) {



        return Left(errorHandler(lastDioError) as Map<String, dynamic>);



      }



      return const Left({'message': 'Gagal mengalihkan penugasan inspeksi'});



    } catch (e) {



      return Left({'message': e.toString()});



    }



  }







  Future<List<Map<String, dynamic>>> searchMasterEmployees(String query) async {



    try {



      final targets = _buildCandidateUrls(



          '/master/employees?query=${Uri.encodeComponent(query)}&limit=30');



      for (final url in targets) {



        try {



          final res = await dio.get(url);



          if (res.statusCode == 200 && res.data != null) {



            final raw = res.data is Map



                ? (res.data['data'] as List<dynamic>?)



                : (res.data as List<dynamic>?);



            if (raw != null) {



              return raw



                  .map((e) => Map<String, dynamic>.from(e as Map))



                  .toList();



            }



          }



        } catch (_) {}



      }



    } catch (_) {}



    return [];



  }







  Future<List<Map<String, dynamic>>> searchInspectors(String query) async {



    try {



      final targets = _buildSpecialPermitCandidateUrls(



          '/special-permit/inspectors?query=${Uri.encodeComponent(query)}');



      final fastOptions = Options(



        sendTimeout: const Duration(seconds: 4),



        receiveTimeout: const Duration(seconds: 4),



      );



      for (final url in targets) {



        try {



          final res = await dio.get(url, options: fastOptions);



          if (res.statusCode == 200 && res.data != null) {



            final raw = res.data is Map



                ? (res.data['data'] as List<dynamic>?)



                : (res.data as List<dynamic>?);



            if (raw != null) {



              return raw



                  .map((e) => Map<String, dynamic>.from(e as Map))



                  .toList();



            }



          }



        } catch (_) {}



      }



    } catch (_) {}



    return [];



  }

  /// Ambil daftar kode menu yang diizinkan untuk NIK tertentu dari backend
  Future<List<String>?> getMenuAccess(String nik) async {
    final cleanNik = nik.trim();
    if (cleanNik.isEmpty) return null;

    for (final url in _buildCandidateUrls('/menu-access')) {
      try {
        final resp = await dio.get(
          url,
          queryParameters: {'nik': cleanNik},
          options: Options(
            sendTimeout: const Duration(seconds: 8),
            receiveTimeout: const Duration(seconds: 10),
          ),
        );
        final data = resp.data;
        if (data is Map && data['status'] == true && data['allowedMenus'] is List) {
          final list = (data['allowedMenus'] as List)
              .map((e) => e.toString().trim().toUpperCase())
              .where((e) => e.isNotEmpty)
              .toList();
          await PreferenceService.setCachedMenuAccess(cleanNik, list);
          return list;
        }
      } catch (e) {
        debugPrint('[MenuAccess] Error fetching from $url: $e');
      }
    }
    return null;
  }

  /// Ambil data Permit & SIMPER langsung berdasarkan NIK (fallback jika /profile belum memuat permit)
  Future<Map<String, dynamic>?> getPermitSimper(String nik) async {
    final cleanNik = Uri.encodeComponent(nik.trim());
    if (cleanNik.isEmpty) return null;

    for (final url in _buildCandidateUrls('/permit-simper/$cleanNik')) {
      try {
        final resp = await dio.get(
          url,
          options: Options(
            sendTimeout: const Duration(seconds: 8),
            receiveTimeout: const Duration(seconds: 10),
          ),
        );
        if (resp.data is Map) {
          return Map<String, dynamic>.from(resp.data as Map);
        }
      } catch (e) {
        debugPrint('[PermitSimper] Error fetching from $url: $e');
      }
    }
    return null;
  }



}



