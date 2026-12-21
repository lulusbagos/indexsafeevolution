import 'package:dio/dio.dart';
import 'dart:async';
import 'dart:convert';

import 'dart:io';

import 'dart:ui';

import 'package:connectivity_plus/connectivity_plus.dart';

import 'package:flutter/material.dart';

import 'package:flutter/services.dart';

import 'package:geolocator/geolocator.dart';

import 'package:intl/intl.dart';

import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:permission_handler/permission_handler.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'package:qr_flutter/qr_flutter.dart';

import 'package:sqflite/sqflite.dart';

import 'package:url_launcher/url_launcher.dart';
import 'package:image_picker/image_picker.dart';



import '../services/api.dart';

import '../services/database.dart';

import '../services/preference.dart';

import 'login_page.dart';

import 'violation_queue_page.dart';
import '../services/violation_receipt_pdf_service.dart';

import '../widgets/professional_success_sheet.dart';

import '../widgets/sap_form_widgets.dart';



class ScanPage extends StatefulWidget {

  const ScanPage({super.key});



  @override

  State<ScanPage> createState() => _ScanPageState();

}



class _ScanPageState extends State<ScanPage>

    with SingleTickerProviderStateMixin {

  int _selectedTab = 0; // 0: Pindai QR, 1: Acara, 2: Pelanggaran
  bool _hasViolationHistory = false;
  int _violationBadgeCount = 0;
  int _pendingPjaCount = 0;

  final ApiService _api = ApiService();
  final DatabaseService _db = DatabaseService();



  // Camera & Scanner State

  MobileScannerController? _scannerController;

  bool _hasCameraPermission = false;

  bool _isPermissionChecking = true;

  bool _isTorchOn = false;

  bool _isProcessingScan = false;

  // CameraX rejects a second start while its first start/stop transition is

  // still in flight. Keep every camera transition behind one small gate.

  bool _isCameraTransition = false;

  double _zoomScale = 0.0; // 0.0 to 1.0

  double _zoomScaleAtGestureStart = 0.0;

  final String _selectedScanTarget =

      'auto'; // 'auto', 'permit', 'event', 'vehicle'



  // User Scan Permissions (from Web Admin)

  bool _canScanAcara = false;

  bool _canScanMinePermit = false;

  bool _canScanPermitPelanggaran = false;

  bool _canScanPermitKeluarMasuk = false;

  bool _canScanSimper = false;

  bool _canScanCommissioning = false;

  bool _canScanSpecialPermit = false;

  bool _canScanOther = false;



  // Event List State & Search

  bool _isLoadingEvents = false;

  List<Map<String, dynamic>> _events = [];

  String _eventFilter = 'all'; // 'all', 'today', 'ongoing', 'attended'

  String? _eventsErrorMessage;

  final TextEditingController _eventSearchCtrl = TextEditingController();

  String _eventSearchQuery = '';



  // Animation for laser scan line

  late AnimationController _animController;

  late Animation<double> _laserAnimation;



  @override

  void initState() {

    super.initState();

    _animController = AnimationController(

      vsync: this,

      duration: const Duration(milliseconds: 2200),

    )..repeat(reverse: true);



    _laserAnimation = Tween<double>(begin: 0.05, end: 0.95).animate(

      CurvedAnimation(parent: _animController, curve: Curves.easeInOut),

    );



    _checkPermissionAndInit();

    _loadMyPermissions();

    _loadEvents();

    _upgradeOfflineQrDatasetIfNeeded();

  }



  Future<void> _upgradeOfflineQrDatasetIfNeeded() async {

    // V7 refreshes the complete physical-card QR cache from the online

    // master-data endpoint, while photos stay out of the offline cache.

    const requiredVersion = 7;

    if ((PreferenceService.prefs?.getInt('offlineQrDatasetVersion') ?? 0) >=

        requiredVersion) {

      return;

    }

    final updated = await _refreshOfflineScanDataset(silent: true);

    if (updated) {

      await PreferenceService.prefs

          ?.setInt('offlineQrDatasetVersion', requiredVersion);

    }

  }



  @override

  void dispose() {

    _eventSearchCtrl.dispose();

    _animController.dispose();

    _scannerController?.dispose();

    super.dispose();

  }



  Future<void> _checkPermissionAndInit() async {

    setState(() => _isPermissionChecking = true);

    final status = await Permission.camera.status;

    if (status.isGranted) {

      _initScanner();

      setState(() {

        _hasCameraPermission = true;

        _isPermissionChecking = false;

      });

    } else {

      final req = await Permission.camera.request();

      if (req.isGranted) {

        _initScanner();

        setState(() {

          _hasCameraPermission = true;

          _isPermissionChecking = false;

        });

      } else {

        setState(() {

          _hasCameraPermission = false;

          _isPermissionChecking = false;

        });

      }

    }



    if (mounted && _hasCameraPermission) {

      WidgetsBinding.instance.addPostFrameCallback((_) {

        _startScannerSafely();

      });

    }

  }



  void _initScanner() {

    _scannerController?.dispose();

    _scannerController = MobileScannerController(

      detectionSpeed: DetectionSpeed.noDuplicates,

      facing: CameraFacing.back,

      torchEnabled: false,

      autoStart: false,

    );

  }



  Future<void> _startScannerSafely() async {

    final controller = _scannerController;

    if (!mounted ||

        !_hasCameraPermission ||

        controller == null ||

        _isCameraTransition ||

        controller.value.isRunning) {

      return;

    }

    _isCameraTransition = true;

    try {

      await controller.start();

    } catch (_) {

      // A lifecycle callback may win the race with this call. The next

      // explicit retry will start the preview; never expose plugin errors.

    } finally {

      _isCameraTransition = false;

    }

  }



  Future<void> _stopScannerSafely() async {

    final controller = _scannerController;

    if (controller == null ||

        _isCameraTransition ||

        !controller.value.isRunning) {

      return;

    }

    _isCameraTransition = true;

    try {

      await controller.stop();

    } catch (_) {

      // Stopping an already-stopped preview is harmless.

    } finally {

      _isCameraTransition = false;

    }

  }



  Future<void> _loadMyPermissions() async {

    final res = await _api.getMyScanPermissions();

    if (!mounted) return;

    res.fold(

      (_) {

        // Saat offline, gunakan hak yang terakhir dikonfirmasi server untuk

        // NIK yang sama. Jika tidak ada cache, semua aksi sensitif tetap mati.

        final cached = PreferenceService.getScanPermissions();

        if (cached == null) return;

        setState(() {

          _canScanAcara = cached['can_scan_acara'] == true;

          _canScanMinePermit = cached['can_scan_minepermit'] == true;

          _canScanPermitPelanggaran =

              cached['can_scan_permit_pelanggaran'] == true;

          _canScanPermitKeluarMasuk =

              cached['can_scan_permit_keluar_masuk'] == true;

          _canScanSimper = cached['can_scan_simper'] == true;

          _canScanCommissioning = cached['can_scan_commissioning'] == true;

          _canScanSpecialPermit = cached['can_scan_special_permit'] == true;

          _canScanOther = cached['can_scan_other'] == true;

        });

      },

      (data) {

        setState(() {

          _canScanAcara = data['can_scan_acara'] ?? true;

          _canScanMinePermit = data['can_scan_minepermit'] ?? false;

          _canScanPermitPelanggaran =

              data['can_scan_permit_pelanggaran'] ?? false;

          _canScanPermitKeluarMasuk =

              data['can_scan_permit_keluar_masuk'] ?? false;

          _canScanSimper = data['can_scan_simper'] ?? false;

          _canScanCommissioning = data['can_scan_commissioning'] ?? false;

          _canScanSpecialPermit = data['can_scan_special_permit'] ?? false;

          _canScanOther = data['can_scan_other'] ?? false;

        });
        _checkViolationAccessOrHistory();

      },

    );

  }

  Future<void> _checkViolationAccessOrHistory() async {
    try {
      int offlineCount = 0;
      try {
        final pending = await _db.getOfflineViolationHistory();
        offlineCount = pending.where((e) => e['is_synced'] != 1).length;
      } catch (_) {}

      int myCount = 0;
      int pendingPjaCount = 0;
      int historyPjaCount = 0;
      try {
        final myRes = await _api.getMyPermitViolations(limit: 5);
        myRes.fold((_) {}, (list) => myCount = list.length);
      } catch (_) {}
      try {
        final pjaRes = await _api.getPendingPermitViolationApprovals(limit: 20);
        pjaRes.fold((_) {}, (list) => pendingPjaCount = list.length);
      } catch (_) {}
      try {
        final histRes = await _api.getPermitViolationApprovalHistory(limit: 1);
        histRes.fold((_) {}, (list) => historyPjaCount = list.length);
      } catch (_) {}

      if (mounted) {
        setState(() {
          _hasViolationHistory =
              offlineCount > 0 || myCount > 0 || pendingPjaCount > 0 || historyPjaCount > 0;
          _pendingPjaCount = pendingPjaCount;
          _violationBadgeCount = pendingPjaCount + offlineCount;
          if (_selectedTab == 2 &&
              !_canScanPermitPelanggaran &&
              !_hasViolationHistory) {
            _selectedTab = 1;
          }
        });
      }
    } catch (_) {}
  }



  Future<void> _loadEvents() async {

    if (!mounted) return;

    setState(() {

      _isLoadingEvents = true;

      _eventsErrorMessage = null;

    });



    final res = await _api.getAttendanceEvents();

    if (!mounted) return;



    res.fold(

      (err) {

        setState(() {

          _isLoadingEvents = false;

          _eventsErrorMessage =

              err['message']?.toString() ?? 'Gagal memuat daftar acara.';

        });

      },

      (data) {

        final list =

            data.map((e) => Map<String, dynamic>.from(e as Map)).toList();

        setState(() {

          _events = list;

          _isLoadingEvents = false;

        });

      },

    );

  }



  Future<bool> _refreshOfflineScanDataset({bool silent = false}) async {

    final employeeRes = await _api.getMaster('employee');

    final permitRes = await _api.getPermitOfflineDataset();

    final simperRes = await _api.getSimperOfflineDataset();

    var employees = 0;

    var permits = 0;

    var simpers = 0;

    await employeeRes.fold((_) async {}, (response) async {

      final items =

          response['data'] is List ? response['data'] as List : <dynamic>[];

      final db = await DatabaseService().database;

      final batch = db.batch();

      for (final item in items) {

        if (item is! Map) continue;

        final map = Map<String, dynamic>.from(item);

        final id = map['id'];

        if (id == null) continue;

        final nik = (map['no_nik'] ?? map['nik'] ?? id).toString();

        batch.insert(

            'employees',

            {

              'id': id is num ? id.toInt() : int.tryParse(id.toString()) ?? 0,

              'no_nik': nik,

              'nama_lengkap':

                  (map['nama_lengkap'] ?? map['nama'])?.toString() ?? '',

              'depart': (map['departemen'] ?? map['depart'])?.toString() ?? '',

              'departemen':

                  (map['departemen'] ?? map['depart'])?.toString() ?? '',

              'posisi': (map['posisi'] ?? map['jabatan'])?.toString() ?? '',

              'jabatan': (map['jabatan'] ?? map['posisi'])?.toString() ?? '',

              'perusahaan':

                  (map['perusahaan'] ?? map['company'])?.toString() ?? '',

              'company_id': map['company_id'] ?? map['companyId'] ?? 0,

              // Avoid employee-photo downloads in the offline scanner cache.

              'foto': '',

              'qr_code': (map['qr_code'] ?? map['qrCode'])?.toString() ?? '',

              'qr_encrypt': map['qr_encrypt']?.toString() ?? '',

              'qr_decrypt': map['qr_decrypt']?.toString() ?? '',

            },

            conflictAlgorithm: ConflictAlgorithm.replace);

        employees++;

      }

      await batch.commit(noResult: true);

    });

    await permitRes.fold((_) async {}, (items) async {

      permits = await DatabaseService().saveOfflinePermits(items);

    });

    await simperRes.fold((_) async {}, (items) async {

      simpers = await DatabaseService().saveOfflineSimpers(items);

    });

    final success = employees > 0 || permits > 0 || simpers > 0;

    if (!mounted) return success;

    if (!silent) {

      ScaffoldMessenger.of(context).showSnackBar(SnackBar(

        content: Text(success

            ? 'Data scan diperbarui: $employees karyawan, $permits Mine Permit, dan $simpers SIMPER.'

            : 'Data scan belum dapat diperbarui. Periksa koneksi internet.'),

        backgroundColor:

            success ? const Color(0xFF047857) : const Color(0xFFB45309),

      ));

    }

    return success;

  }



  Future<Position?> _getCurrentLocation() async {

    try {

      final serviceEnabled = await Geolocator.isLocationServiceEnabled();

      if (!serviceEnabled) return null;



      var perm = await Geolocator.checkPermission();

      if (perm == LocationPermission.denied) {

        perm = await Geolocator.requestPermission();

        if (perm == LocationPermission.denied ||

            perm == LocationPermission.deniedForever) {

          return null;

        }

      }

      return await Geolocator.getCurrentPosition(

        desiredAccuracy: LocationAccuracy.medium,

        timeLimit: const Duration(seconds: 4),

      );

    } catch (_) {

      return null;

    }

  }



  int? _extractDaysLeft(Map<String, dynamic>? data) {

    if (data == null) return null;

    final raw = data['days_left'];

    if (raw is num) return raw.toInt();

    if (raw != null) {

      final p = int.tryParse(raw.toString());

      if (p != null) return p;

    }



    final dateCandidates = [

      data['masa_aktif_permit'],

      data['simper_masa_berlaku'],

      data['masa_berlaku'],

      data['berakhir_kerja'],

    ];



    for (final candidate in dateCandidates) {

      if (candidate == null) continue;

      final str = candidate.toString().trim();

      if (str.isEmpty || str == '-') continue;

      try {

        DateTime? dt;

        if (str.contains('-')) {

          final p = str.split('-');

          if (p.length == 3) {

            if (p[0].length == 4) {

              dt = DateTime.tryParse(str);

            } else {

              dt = DateTime.tryParse(

                  '${p[2]}-${p[1].padLeft(2, '0')}-${p[0].padLeft(2, '0')}');

            }

          }

        } else if (str.contains('/')) {

          final p = str.split('/');

          if (p.length == 3) {

            if (p[2].length == 4) {

              dt = DateTime.tryParse(

                  '${p[2]}-${p[1].padLeft(2, '0')}-${p[0].padLeft(2, '0')}');

            }

          }

        }

        if (dt != null) {

          final now = DateTime.now();

          final today = DateTime(now.year, now.month, now.day);

          final target = DateTime(dt.year, dt.month, dt.day);

          return target.difference(today).inDays;

        }

      } catch (_) {}

    }

    return null;

  }



  int? _extractSimperDaysLeft(Map<String, dynamic>? data) {

    if (data == null) return null;

    if (data['has_simper'] != true &&

        (data['simper_nomor'] == null || data['simper_nomor'] == '-')) {

      return null;

    }

    final raw = data['simper_days_left'];

    if (raw is num) return raw.toInt();

    if (raw != null) {

      final p = int.tryParse(raw.toString());

      if (p != null) return p;

    }



    final rawDate = data['simper_masa_berlaku']?.toString() ?? '';

    if (rawDate.isNotEmpty && rawDate != '-') {

      try {

        DateTime? dt;

        if (rawDate.contains('-')) {

          final p = rawDate.split('-');

          if (p.length == 3) {

            if (p[0].length == 4) {

              dt = DateTime.tryParse(rawDate);

            } else {

              dt = DateTime.tryParse(

                  '${p[2]}-${p[1].padLeft(2, '0')}-${p[0].padLeft(2, '0')}');

            }

          }

        } else if (rawDate.contains('/')) {

          final p = rawDate.split('/');

          if (p.length == 3) {

            if (p[2].length == 4) {

              dt = DateTime.tryParse(

                  '${p[2]}-${p[1].padLeft(2, '0')}-${p[0].padLeft(2, '0')}');

            }

          }

        }

        if (dt != null) {

          final now = DateTime.now();

          final today = DateTime(now.year, now.month, now.day);

          final target = DateTime(dt.year, dt.month, dt.day);

          return target.difference(today).inDays;

        }

      } catch (_) {}

    }

    return null;

  }



  Future<void> _triggerWarningVibration() async {

    try {

      // 3 getaran berurutan yang terasa jelas di perangkat fisik (pattern peringatan K3)

      for (int i = 0; i < 3; i++) {

        await HapticFeedback.heavyImpact();

        await HapticFeedback.vibrate();

        if (i < 2) {

          await Future.delayed(const Duration(milliseconds: 250));

        }

      }

    } catch (_) {

      try {

        await HapticFeedback.vibrate();

      } catch (_) {}

    }

  }



  Future<void> _onDetectQr(BarcodeCapture capture) async {

    if (_isProcessingScan) return;

    final barcode = capture.barcodes.firstOrNull;

    if (barcode == null ||

        barcode.rawValue == null ||

        barcode.rawValue!.trim().isEmpty) {

      return;

    }



    final rawCode = barcode.rawValue!.trim();

    setState(() => _isProcessingScan = true);

    HapticFeedback.mediumImpact();



    // Hentikan camera sementara agar tidak frame-spam atau freeze di latar belakang

    await _stopScannerSafely();



    if (!mounted) return;

    ScaffoldMessenger.of(context).hideCurrentSnackBar();



    Position? pos;

    try {

      pos = await _getCurrentLocation();

    } catch (_) {}



    final res = await _api.scanAttendanceQr(

      code: rawCode,

      latitude: pos?.latitude,

      longitude: pos?.longitude,

      accuracy: pos?.accuracy,

      scanType: _getScanTypeParam(),

    );



    if (!mounted) return;

    ScaffoldMessenger.of(context).hideCurrentSnackBar();



    await res.fold(

      (err) async {

        final errMsg = err['message']?.toString() ??

            'QR tidak valid atau server bermasalah.';

        final isAuth = err['isAuthError'] == true ||

            errMsg.toLowerCase().contains('sesi login') ||

            errMsg.toLowerCase().contains('401');

        await _showResultDialog(

          isSuccess: false,

          title: 'Pemindaian Belum Berhasil',

          message: errMsg,

          actionType: isAuth ? 'AuthError' : 'Error',

        );

      },

      (data) async {

        final isSuccess = data['status'] == true;

        final msg = data['message']?.toString() ?? '';

        final actionType = data['actionType']?.toString() ?? 'Attendance';

        final payload = data['data'] is Map

            ? Map<String, dynamic>.from(data['data'] as Map)

            : null;



        // Cek apakah masa aktif permit / SIMPER kurang dari 30 hari atau sudah kadaluarsa

        if (isSuccess &&

            payload != null &&

            (actionType == 'MinePermit' || actionType == 'Simper')) {

          final daysLeft = _extractDaysLeft(payload);

          final bool hasSimper = payload['has_simper'] == true;

          final simperDaysLeft =

              hasSimper ? _extractSimperDaysLeft(payload) : null;



          final bool isPermitExpired = daysLeft != null && daysLeft < 0;

          final bool isSimperExpired =

              hasSimper && simperDaysLeft != null && simperDaysLeft < 0;

          final bool isExpired = payload['is_expired'] == true ||

              isPermitExpired ||

              isSimperExpired;



          // HANYA getar jika masa aktif permit <= 30 hari atau SIMPER aktif <= 30 hari

          final bool isPermitWarning30Days =

              daysLeft != null && daysLeft <= 30 && daysLeft >= 0;

          final bool isSimperWarning30Days = hasSimper &&

              simperDaysLeft != null &&

              simperDaysLeft <= 30 &&

              simperDaysLeft >= 0;



          if (isExpired || isPermitWarning30Days || isSimperWarning30Days) {

            // Getarkan perangkat seketika saat terdeteksi masa aktif < 30 hari

            _triggerWarningVibration();

          }

        }



        if (actionType == 'MinePermit' && isSuccess && payload != null) {

          await _showResultDialog(

            isSuccess: true,

            title: 'Mine Permit Terverifikasi',

            message: msg.isNotEmpty

                ? msg

                : 'Data identitas karyawan & permit valid.',

            actionType: 'MinePermit',

            data: payload,

          );

        } else if (actionType == 'Simper' && isSuccess && payload != null) {

          await _showResultDialog(

            isSuccess: true,

            title: 'SIMPER Terverifikasi',

            message:

                msg.isNotEmpty ? msg : 'Data SIMPER & unit kewenangan valid.',

            actionType: 'Simper',

            data: payload,

          );

        } else if (actionType == 'EmployeeOffline' &&

            isSuccess &&

            payload != null) {

          await _showResultDialog(

            isSuccess: true,

            title: 'Data Karyawan Ditemukan',

            message: msg.isNotEmpty

                ? msg

                : 'Identitas karyawan tersedia pada master offline.',

            actionType: 'EmployeeOffline',

            data: payload,

          );

        } else if (actionType == 'Denied') {

          // Penolakan akses perlu terasa jelas, tanpa mengganggu proses kamera.

          _triggerWarningVibration();

          await _showResultDialog(

            isSuccess: false,

            title: 'Otorisasi Terbatas',

            message: msg,

            actionType: 'Denied',

            data: payload,

          );

        } else if (actionType == 'UnrecognizedQr' || actionType == 'General') {

          await _showResultDialog(

            isSuccess: false,

            title: payload?['is_url'] == true

                ? 'Tautan Web Terdeteksi'

                : 'Kode di Luar Sistem',

            message: msg,

            actionType: 'UnrecognizedQr',

            data: payload,

          );

        } else {

          await _showResultDialog(

            isSuccess: isSuccess,

            title: isSuccess

                ? (actionType == 'Vehicle'

                    ? 'Unit Kendaraan Ditemukan'

                    : 'Presensi Berhasil')

                : 'Informasi Pemindaian',

            message: msg,

            actionType: actionType,

            data: payload,

          );

        }



        // Refresh event list to update attendance state

        _loadEvents();

      },

    );



    // Setelah modal sheet ditutup (Back HP, tombol Tutup, atau swipe down):

    // Reset flag dan hidupkan kembali scanner kamera!

    if (mounted) {

      setState(() => _isProcessingScan = false);

      await Future.delayed(const Duration(milliseconds: 350));

      if (mounted) {

        await _startScannerSafely();

      }

    }

  }



  String _getScanTypeParam() {

    switch (_selectedScanTarget) {

      case 'permit':

        return 'Mine Permit';

      case 'event':

        return 'Absen Acara';

      case 'vehicle':

        return 'Vehicle';

      default:

        return 'Auto';

    }

  }



  Future<void> _showResultDialog({

    required bool isSuccess,

    required String title,

    required String message,

    required String actionType,

    Map<String, dynamic>? data,

  }) async {

    await showModalBottomSheet<void>(

      context: context,

      isScrollControlled: true,

      backgroundColor: Colors.transparent,

      builder: (ctx) {

        final isAttendance = actionType == 'Attendance';

        final isMinePermit = actionType == 'MinePermit';

        final isSimper = actionType == 'Simper';

        final isEmployeeOffline = actionType == 'EmployeeOffline';

        final isVehicle = actionType == 'Vehicle';

        final isDenied = actionType == 'Denied';



        // Akses ditolak memiliki sheet khusus yang lebih ringkas dan mudah dipahami.

        if (isDenied) {

          return _buildAuthorizationDeniedSheet(ctx, data);

        }

        final isDuplicate = data?['is_duplicate'] == true;

        final isLate = data?['is_late'] == true;

        final eventName = data?['event_name']?.toString() ?? '';

        final eventLocation = data?['event_location']?.toString() ?? '';

        final attendeeName = data?['attendee_name']?.toString() ??

            data?['nama']?.toString() ??

            '';

        final attendeeNik =

            data?['attendee_nik']?.toString() ?? data?['nik']?.toString() ?? '';

        final scanTime = data?['scan_at']?.toString() ??

            data?['recorded_at']?.toString() ??

            '';



        Color primaryColor;

        IconData iconData;

        String statusBadgeText;



        final daysLeft = _extractDaysLeft(data);

        final bool hasSimper = data?['has_simper'] == true;

        final simperDaysLeft = hasSimper ? _extractSimperDaysLeft(data) : null;



        final bool isPermitExpired = daysLeft != null && daysLeft < 0;

        final bool isSimperExpired =

            hasSimper && simperDaysLeft != null && simperDaysLeft < 0;

        final isExpiredPermit = (isMinePermit || isSimper) &&

            (data?['is_expired'] == true || isPermitExpired || isSimperExpired);



        final bool isPermitExpiring =

            daysLeft != null && daysLeft <= 30 && daysLeft >= 0;

        final bool isSimperExpiring = hasSimper &&

            simperDaysLeft != null &&

            simperDaysLeft <= 30 &&

            simperDaysLeft >= 0;

        final bool isExpiringSoon = (isMinePermit || isSimper) &&

            !isExpiredPermit &&

            (isPermitExpiring || isSimperExpiring);



        // Strict permissions from backend scan payload, falling back to local fetched state

        final bool canPelanggaran =

            data != null && data.containsKey('can_input_pelanggaran')

                ? (data['can_input_pelanggaran'] == true)

                : _canScanPermitPelanggaran;

        final bool canKeluarMasuk =

            data != null && data.containsKey('can_input_keluar_masuk')

                ? (data['can_input_keluar_masuk'] == true)

                : _canScanPermitKeluarMasuk;



        final isUnrecognized = actionType == 'UnrecognizedQr';



        if (isDenied) {

          primaryColor =

              const Color(0xFFD97706); // Warm Amber 600 - Elegan K3 Security

          iconData = Icons.admin_panel_settings_rounded;

          statusBadgeText = 'OTORISASI TERBATAS';

        } else if (isUnrecognized) {

          primaryColor =

              const Color(0xFF64748B); // Slate 500 - Informatif Luar Sistem

          iconData = data?['is_url'] == true

              ? Icons.language_rounded

              : Icons.qr_code_2_rounded;

          statusBadgeText =

              data?['is_url'] == true ? 'TAUTAN EKSTERNAL' : 'DI LUAR SISTEM';

        } else if (isMinePermit) {

          if (isExpiredPermit) {

            primaryColor = const Color(0xFFEF4444);

            iconData = Icons.warning_amber_rounded;

            statusBadgeText = isPermitExpired

                ? 'MINE PERMIT KADALUARSA'

                : 'SIMPER KADALUARSA';

          } else if (isExpiringSoon) {

            primaryColor = const Color(0xFFF59E0B); // Amber Warning K3

            iconData = Icons.warning_amber_rounded;

            if (isPermitExpiring) {

              statusBadgeText = 'MASA AKTIF < 30 HARI ($daysLeft HARI LAGI)';

            } else {

              statusBadgeText = 'SIMPER < 30 HARI ($simperDaysLeft HARI LAGI)';

            }

          } else {

            primaryColor = const Color(0xFF10B981);

            iconData = Icons.verified_user_rounded;

            statusBadgeText = 'MINE PERMIT AKTIF';

          }

        } else if (isSimper) {

          if (isExpiredPermit) {

            primaryColor = const Color(0xFFEF4444);

            iconData = Icons.warning_amber_rounded;

            statusBadgeText = 'SIMPER KADALUARSA';

          } else if (isExpiringSoon) {

            primaryColor = const Color(0xFFF59E0B); // Amber Warning K3

            iconData = Icons.warning_amber_rounded;

            final d = daysLeft ?? 0;

            statusBadgeText = 'MASA BERLAKU < 30 HARI ($d HARI LAGI)';

          } else {

            primaryColor = const Color(0xFF0D9488);

            iconData = Icons.drive_eta_rounded;

            statusBadgeText = 'SIMPER AKTIF';

          }

        } else if (isVehicle) {

          primaryColor = const Color(0xFFF59E0B);

          iconData = Icons.directions_car_filled_rounded;

          statusBadgeText = 'UNIT KENDARAAN TERDETEKSI';

        } else if (isEmployeeOffline) {

          primaryColor = const Color(0xFF0D9488);

          iconData = Icons.badge_rounded;

          statusBadgeText = 'DATA KARYAWAN OFFLINE';

        } else if (!isSuccess) {

          primaryColor = const Color(0xFFEF4444);

          iconData = Icons.cancel_rounded;

          statusBadgeText = 'GAGAL';

        } else if (isDuplicate) {

          primaryColor = const Color(0xFF0284C7);

          iconData = Icons.info_rounded;

          statusBadgeText = 'SUDAH TERCATAT';

        } else if (isLate) {

          primaryColor = const Color(0xFFF59E0B);

          iconData = Icons.access_time_filled_rounded;

          statusBadgeText = 'TERLAMBAT (TOLERANSI)';

        } else {

          primaryColor = const Color(0xFF10B981);

          iconData = Icons.check_circle_rounded;

          statusBadgeText = 'TEPAT WAKTU';

        }



        final bottomPadding = MediaQuery.of(ctx).padding.bottom;



        return Container(

          constraints: BoxConstraints(

            maxHeight: MediaQuery.of(ctx).size.height * 0.92,

          ),

          decoration: const BoxDecoration(

            color: Colors.white,

            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),

          ),

          padding: EdgeInsets.fromLTRB(20, 16, 20, bottomPadding + 24),

          child: SingleChildScrollView(

            physics: const BouncingScrollPhysics(),

            child: Column(

              mainAxisSize: MainAxisSize.min,

              children: [

                // Drag Indicator

                Container(

                  width: 44,

                  height: 5,

                  decoration: BoxDecoration(

                    color: Colors.grey.shade300,

                    borderRadius: BorderRadius.circular(10),

                  ),

                ),

                const SizedBox(height: 18),



                // Status Icon

                Container(

                  width: 64,

                  height: 64,

                  decoration: BoxDecoration(

                    color: primaryColor.withValues(alpha: .14),

                    shape: BoxShape.circle,

                  ),

                  child: Icon(iconData, size: 40, color: primaryColor),

                ),

                const SizedBox(height: 14),



                Text(

                  title,

                  textAlign: TextAlign.center,

                  style: const TextStyle(

                    fontSize: 20,

                    fontWeight: FontWeight.w900,

                    color: Color(0xFF0F172A),

                    letterSpacing: -0.3,

                  ),

                ),

                const SizedBox(height: 6),



                // Status Badge

                Container(

                  padding:

                      const EdgeInsets.symmetric(horizontal: 14, vertical: 5),

                  decoration: BoxDecoration(

                    color: primaryColor.withValues(alpha: .12),

                    borderRadius: BorderRadius.circular(20),

                    border: Border.all(

                        color: primaryColor.withValues(alpha: .3), width: 1.2),

                  ),

                  child: Text(

                    statusBadgeText,

                    style: TextStyle(

                      fontSize: 11.5,

                      fontWeight: FontWeight.w900,

                      letterSpacing: 0.5,

                      color: primaryColor,

                    ),

                  ),

                ),

                const SizedBox(height: 10),



                Text(

                  message,

                  textAlign: TextAlign.center,

                  style: const TextStyle(

                    fontSize: 13,

                    color: Color(0xFF64748B),

                    height: 1.4,

                  ),

                ),

                const SizedBox(height: 16),



                // Warning Banner jika masa aktif < 30 hari atau kadaluarsa (Perangkat Bergetar)

                if (isExpiringSoon || isExpiredPermit) ...[

                  Container(

                    width: double.infinity,

                    padding: const EdgeInsets.symmetric(

                        horizontal: 14, vertical: 10),

                    margin: const EdgeInsets.only(bottom: 16),

                    decoration: BoxDecoration(

                      color: (isExpiredPermit

                              ? const Color(0xFFEF4444)

                              : const Color(0xFFF59E0B))

                          .withValues(alpha: .12),

                      borderRadius: BorderRadius.circular(14),

                      border: Border.all(

                        color: (isExpiredPermit

                                ? const Color(0xFFEF4444)

                                : const Color(0xFFF59E0B))

                            .withValues(alpha: .35),

                        width: 1.2,

                      ),

                    ),

                    child: Row(

                      children: [

                        Icon(

                          isExpiredPermit

                              ? Icons.cancel_rounded

                              : Icons.vibration_rounded,

                          size: 22,

                          color: isExpiredPermit

                              ? const Color(0xFFEF4444)

                              : const Color(0xFFD97706),

                        ),

                        const SizedBox(width: 10),

                        Expanded(

                          child: Text(

                            isExpiredPermit

                                ? 'Peringatan: Masa aktif permit atau SIMPER telah KADALUARSA! Harap segera perpanjang.'

                                : (isPermitExpiring

                                    ? 'Peringatan Getar: Masa aktif Mine Permit tersisa $daysLeft hari (< 30 hari). Segera lakukan perpanjangan izin kerja!'

                                    : 'Peringatan Getar: Masa berlaku SIMPER tersisa $simperDaysLeft hari (< 30 hari). Segera perpanjang SIMPER!'),

                            style: TextStyle(

                              fontSize: 12,

                              fontWeight: FontWeight.w700,

                              color: isExpiredPermit

                                  ? const Color(0xFFB91C1C)

                                  : const Color(0xFFB45309),

                              height: 1.35,

                            ),

                          ),

                        ),

                      ],

                    ),

                  ),

                ],



                // Detail Card if attendance event

                if (isAttendance && eventName.isNotEmpty) ...[

                  Container(

                    width: double.infinity,

                    padding: const EdgeInsets.all(16),

                    decoration: BoxDecoration(

                      color: const Color(0xFFF8FAFC),

                      borderRadius: BorderRadius.circular(18),

                      border: Border.all(color: const Color(0xFFE2E8F0)),

                    ),

                    child: Column(

                      crossAxisAlignment: CrossAxisAlignment.start,

                      children: [

                        Row(

                          crossAxisAlignment: CrossAxisAlignment.start,

                          children: [

                            const Icon(Icons.event_note_rounded,

                                size: 18, color: Color(0xFF0284C7)),

                            const SizedBox(width: 8),

                            Expanded(

                              child: Text(

                                eventName,

                                style: const TextStyle(

                                  fontSize: 14,

                                  fontWeight: FontWeight.w800,

                                  color: Color(0xFF0F172A),

                                ),

                              ),

                            ),

                          ],

                        ),

                        if (eventLocation.isNotEmpty) ...[

                          const SizedBox(height: 8),

                          Row(

                            children: [

                              const Icon(Icons.place_outlined,

                                  size: 16, color: Color(0xFF64748B)),

                              const SizedBox(width: 8),

                              Expanded(

                                child: Text(

                                  eventLocation,

                                  style: const TextStyle(

                                    fontSize: 12,

                                    color: Color(0xFF475569),

                                    fontWeight: FontWeight.w500,

                                  ),

                                ),

                              ),

                            ],

                          ),

                        ],

                        const Divider(height: 22, color: Color(0xFFE2E8F0)),

                        Row(

                          mainAxisAlignment: MainAxisAlignment.spaceBetween,

                          children: [

                            Column(

                              crossAxisAlignment: CrossAxisAlignment.start,

                              children: [

                                const Text('Peserta',

                                    style: TextStyle(

                                        fontSize: 11,

                                        color: Color(0xFF94A3B8))),

                                const SizedBox(height: 2),

                                Text(

                                  attendeeName.isNotEmpty

                                      ? attendeeName

                                      : 'Saya',

                                  style: const TextStyle(

                                      fontSize: 13,

                                      fontWeight: FontWeight.w700,

                                      color: Color(0xFF1E293B)),

                                ),

                                if (attendeeNik.isNotEmpty)

                                  Text('NIK: $attendeeNik',

                                      style: const TextStyle(

                                          fontSize: 11,

                                          color: Color(0xFF64748B))),

                              ],

                            ),

                            if (scanTime.isNotEmpty)

                              Column(

                                crossAxisAlignment: CrossAxisAlignment.end,

                                children: [

                                  const Text('Waktu Presensi',

                                      style: TextStyle(

                                          fontSize: 11,

                                          color: Color(0xFF94A3B8))),

                                  const SizedBox(height: 2),

                                  Text(

                                    _formatDateTime(scanTime),

                                    style: const TextStyle(

                                        fontSize: 12,

                                        fontWeight: FontWeight.w700,

                                        color: Color(0xFF1E293B)),

                                  ),

                                ],

                              ),

                          ],

                        ),

                      ],

                    ),

                  ),

                  const SizedBox(height: 24),

                ],



                // Detail Card if Mine Permit

                if (isEmployeeOffline && data != null) ...[

                  _buildOfflineEmployeeResultCard(data),

                  const SizedBox(height: 22),

                ],



                // Detail Card if Mine Permit

                if (isMinePermit && data != null) ...[

                  _buildMinePermitResultCard(data),

                  const SizedBox(height: 22),

                ],



                // Detail Card if SIMPER

                if (isSimper && data != null) ...[

                  _buildSimperResultCard(data),

                  const SizedBox(height: 22),

                ],



                // Detail Card if Vehicle Unit

                if (isVehicle && data != null) ...[

                  Container(

                    width: double.infinity,

                    padding: const EdgeInsets.all(16),

                    decoration: BoxDecoration(

                      color: const Color(0xFFF8FAFC),

                      borderRadius: BorderRadius.circular(18),

                      border: Border.all(color: const Color(0xFFE2E8F0)),

                    ),

                    child: Column(

                      crossAxisAlignment: CrossAxisAlignment.start,

                      children: [

                        Row(

                          mainAxisAlignment: MainAxisAlignment.spaceBetween,

                          children: [

                            Text(

                              data['no_lambung']?.toString() ?? '-',

                              style: const TextStyle(

                                  fontSize: 18,

                                  fontWeight: FontWeight.w900,

                                  color: Color(0xFF0F172A)),

                            ),

                            Container(

                              padding: const EdgeInsets.symmetric(

                                  horizontal: 10, vertical: 4),

                              decoration: BoxDecoration(

                                color: const Color(0xFFF59E0B)

                                    .withValues(alpha: .12),

                                borderRadius: BorderRadius.circular(10),

                              ),

                              child: const Text('COMMISSIONING',

                                  style: TextStyle(

                                      fontSize: 10,

                                      fontWeight: FontWeight.w800,

                                      color: Color(0xFFF59E0B))),

                            ),

                          ],

                        ),

                        const Divider(height: 20, color: Color(0xFFE2E8F0)),

                        Row(

                          mainAxisAlignment: MainAxisAlignment.spaceBetween,

                          children: [

                            Column(

                              crossAxisAlignment: CrossAxisAlignment.start,

                              children: [

                                const Text('Jenis Unit',

                                    style: TextStyle(

                                        fontSize: 10,

                                        color: Color(0xFF94A3B8))),

                                Text(data['jenis']?.toString() ?? '-',

                                    style: const TextStyle(

                                        fontSize: 12,

                                        fontWeight: FontWeight.w700,

                                        color: Color(0xFF334155))),

                              ],

                            ),

                            Column(

                              crossAxisAlignment: CrossAxisAlignment.end,

                              children: [

                                const Text('Merek',

                                    style: TextStyle(

                                        fontSize: 10,

                                        color: Color(0xFF94A3B8))),

                                Text(data['merek']?.toString() ?? '-',

                                    style: const TextStyle(

                                        fontSize: 12,

                                        fontWeight: FontWeight.w700,

                                        color: Color(0xFF334155))),

                              ],

                            ),

                          ],

                        ),

                      ],

                    ),

                  ),

                  const SizedBox(height: 24),

                ],



                // Detail Card if Denied (Otorisasi Terbatas)

                if (isDenied) ...[

                  _buildDeniedCard(data),

                  const SizedBox(height: 22),

                ],



                // Detail Card if Unrecognized / External QR (Di Luar Sistem)

                if (isUnrecognized) ...[

                  _buildUnrecognizedQrCard(data),

                  const SizedBox(height: 22),

                ],



                // Actions for Mine Permit & SIMPER

                if ((isMinePermit || isSimper) && data != null) ...[

                  if (_canScanPermitPelanggaran &&

                      data['hierarchy_violation_allowed'] == false) ...[

                    Container(

                      width: double.infinity,

                      padding: const EdgeInsets.symmetric(

                          horizontal: 14, vertical: 10),

                      margin: const EdgeInsets.only(bottom: 12),

                      decoration: BoxDecoration(

                        color: const Color(0xFFFEF2F2),

                        borderRadius: BorderRadius.circular(12),

                        border: Border.all(color: const Color(0xFFFECACA)),

                      ),

                      child: Row(

                        children: [

                          const Icon(Icons.shield_outlined,

                              size: 16, color: Color(0xFFDC2626)),

                          const SizedBox(width: 8),

                          Expanded(

                            child: Text(

                              data['hierarchy_restriction_reason']

                                      ?.toString() ??

                                  'Otorisasi Terbatas: Tidak dapat mencatat pelanggaran terhadap karyawan perusahaan induk (Parent Company).',

                              style: const TextStyle(

                                  fontSize: 11,

                                  color: Color(0xFF991B1B),

                                  height: 1.35,

                                  fontWeight: FontWeight.w600),

                            ),

                          ),

                        ],

                      ),

                    ),

                  ],

                  if (canKeluarMasuk && canPelanggaran) ...[

                    Row(

                      children: [

                        Expanded(

                          child: ElevatedButton.icon(

                            style: ElevatedButton.styleFrom(

                              backgroundColor: const Color(0xFFF0FDFA),

                              foregroundColor: const Color(0xFF0F766E),

                              padding: const EdgeInsets.symmetric(vertical: 12),

                              elevation: 0,

                              side: const BorderSide(color: Color(0xFF99F6E4), width: 1.1),

                              shape: RoundedRectangleBorder(

                                  borderRadius: BorderRadius.circular(11)),

                            ),

                            onPressed: () {

                              Navigator.pop(ctx);

                              _showInputGateLogSheet(data);

                            },

                            icon: const Icon(Icons.door_sliding_outlined,

                                size: 18),

                            label: const Text(

                              'Keluar Masuk',

                              style: TextStyle(

                                  fontWeight: FontWeight.w800, fontSize: 13),

                            ),

                          ),

                        ),

                        const SizedBox(width: 10),

                        Expanded(

                          child: ElevatedButton.icon(

                            style: ElevatedButton.styleFrom(

                              backgroundColor: const Color(0xFFFEF2F2),

                              foregroundColor: const Color(0xFFB91C1C),

                              padding: const EdgeInsets.symmetric(vertical: 12),

                              elevation: 0,

                              side: const BorderSide(color: Color(0xFFFECACA), width: 1.1),

                              shape: RoundedRectangleBorder(

                                  borderRadius: BorderRadius.circular(11)),

                            ),

                            onPressed: () {

                              Navigator.pop(ctx);

                              _showInputViolationSheet(data);

                            },

                            icon: const Icon(Icons.report_problem_rounded,

                                size: 18),

                            label: const Text(

                              'Pelanggaran K3',

                              style: TextStyle(

                                  fontWeight: FontWeight.w800, fontSize: 13),

                            ),

                          ),

                        ),

                      ],

                    ),

                    const SizedBox(height: 10),

                  ] else if (canKeluarMasuk) ...[

                    SizedBox(

                      width: double.infinity,

                      child: ElevatedButton.icon(

                        style: ElevatedButton.styleFrom(

                          backgroundColor: const Color(0xFF0D9488),

                          foregroundColor: Colors.white,

                          padding: const EdgeInsets.symmetric(vertical: 14),

                          elevation: 0,

                          shape: RoundedRectangleBorder(

                              borderRadius: BorderRadius.circular(14)),

                        ),

                        onPressed: () {

                          Navigator.pop(ctx);

                          _showInputGateLogSheet(data);

                        },

                        icon: const Icon(Icons.door_sliding_outlined, size: 19),

                        label: const Text(

                          'Input Keluar Masuk',

                          style: TextStyle(

                              fontWeight: FontWeight.w800, fontSize: 13.5),

                        ),

                      ),

                    ),

                    const SizedBox(height: 10),

                  ] else if (canPelanggaran) ...[

                    SizedBox(

                      width: double.infinity,

                      child: ElevatedButton.icon(

                        style: ElevatedButton.styleFrom(

                          backgroundColor: const Color(0xFFDC2626),

                          foregroundColor: Colors.white,

                          padding: const EdgeInsets.symmetric(vertical: 14),

                          elevation: 0,

                          shape: RoundedRectangleBorder(

                              borderRadius: BorderRadius.circular(14)),

                        ),

                        onPressed: () {

                          Navigator.pop(ctx);

                          _showInputViolationSheet(data);

                        },

                        icon:

                            const Icon(Icons.report_problem_rounded, size: 19),

                        label: const Text(

                          'Catat Pelanggaran K3',

                          style: TextStyle(

                              fontWeight: FontWeight.w800, fontSize: 13.5),

                        ),

                      ),

                    ),

                    const SizedBox(height: 10),

                  ],

                  Row(

                    children: [

                      Expanded(

                        child: OutlinedButton(

                          style: OutlinedButton.styleFrom(

                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(

                                borderRadius: BorderRadius.circular(11)),

                            side: const BorderSide(

                                color: Color(0xFFCBD5E1), width: 1.1),

                          ),

                          onPressed: () => Navigator.pop(ctx),

                          child: const Text(

                            'Tutup',

                            style: TextStyle(

                                fontSize: 13,
                                fontWeight: FontWeight.w800,

                                color: Color(0xFF475569)),

                          ),

                        ),

                      ),

                      const SizedBox(width: 10),

                      Expanded(

                        child: ElevatedButton.icon(

                          style: ElevatedButton.styleFrom(

                            backgroundColor: const Color(0xFF0F172A),

                            foregroundColor: Colors.white,

                            padding: const EdgeInsets.symmetric(vertical: 12),

                            elevation: 0,

                            shape: RoundedRectangleBorder(

                                borderRadius: BorderRadius.circular(11)),

                          ),

                          onPressed: () {

                            Navigator.pop(ctx);

                            _startScannerSafely();

                          },

                          icon: const Icon(Icons.qr_code_scanner_rounded,

                              size: 18),

                          label: const Text(

                            'Pindai Lagi',

                            style: TextStyle(fontWeight: FontWeight.w800),

                          ),

                        ),

                      ),

                    ],

                  ),

                ] else if (actionType == 'Attendance') ...[

                  Row(

                    children: [

                      Expanded(

                        child: OutlinedButton(

                          style: OutlinedButton.styleFrom(

                            padding: const EdgeInsets.symmetric(vertical: 14),

                            shape: RoundedRectangleBorder(

                                borderRadius: BorderRadius.circular(14)),

                            side: const BorderSide(color: Color(0xFFCBD5E1)),

                          ),

                          onPressed: () {

                            Navigator.pop(ctx);

                            setState(() => _selectedTab = 1); // Buka tab acara

                          },

                          child: const Text(

                            'Lihat Acara',

                            style: TextStyle(

                                fontWeight: FontWeight.w700,

                                color: Color(0xFF334155)),

                          ),

                        ),

                      ),

                      const SizedBox(width: 12),

                      Expanded(

                        child: ElevatedButton(

                          style: ElevatedButton.styleFrom(

                            backgroundColor: const Color(0xFF0284C7),

                            foregroundColor: Colors.white,

                            padding: const EdgeInsets.symmetric(vertical: 14),

                            elevation: 0,

                            shape: RoundedRectangleBorder(

                                borderRadius: BorderRadius.circular(14)),

                          ),

                          onPressed: () => Navigator.pop(ctx),

                          child: const Text('Selesai',

                              style: TextStyle(fontWeight: FontWeight.w800)),

                        ),

                      ),

                    ],

                  ),

                ] else if (actionType == 'AuthError') ...[

                  Row(

                    children: [

                      Expanded(

                        child: OutlinedButton(

                          style: OutlinedButton.styleFrom(

                            padding: const EdgeInsets.symmetric(vertical: 14),

                            shape: RoundedRectangleBorder(

                                borderRadius: BorderRadius.circular(14)),

                            side: const BorderSide(color: Color(0xFFCBD5E1)),

                          ),

                          onPressed: () => Navigator.pop(ctx),

                          child: const Text('Tutup',

                              style: TextStyle(

                                  fontWeight: FontWeight.w700,

                                  color: Color(0xFF475569))),

                        ),

                      ),

                      const SizedBox(width: 12),

                      Expanded(

                        child: ElevatedButton.icon(

                          style: ElevatedButton.styleFrom(

                            backgroundColor: const Color(0xFF2563EB),

                            foregroundColor: Colors.white,

                            padding: const EdgeInsets.symmetric(vertical: 14),

                            elevation: 0,

                            shape: RoundedRectangleBorder(

                                borderRadius: BorderRadius.circular(14)),

                          ),

                          onPressed: () async {

                            Navigator.pop(ctx);

                            await PreferenceService.removeAuth();

                            if (mounted) {

                              Navigator.pushAndRemoveUntil(

                                context,

                                MaterialPageRoute(

                                    builder: (_) => const LoginPage()),

                                (route) => false,

                              );

                            }

                          },

                          icon: const Icon(Icons.login_rounded, size: 18),

                          label: const Text('Login Ulang',

                              style: TextStyle(fontWeight: FontWeight.w800)),

                        ),

                      ),

                    ],

                  ),

                ] else ...[

                  Row(

                    children: [

                      Expanded(

                        child: OutlinedButton(

                          style: OutlinedButton.styleFrom(

                            padding: const EdgeInsets.symmetric(vertical: 14),

                            shape: RoundedRectangleBorder(

                                borderRadius: BorderRadius.circular(14)),

                            side: const BorderSide(color: Color(0xFFCBD5E1)),

                          ),

                          onPressed: () => Navigator.pop(ctx),

                          child: const Text('Tutup',

                              style: TextStyle(

                                  fontWeight: FontWeight.w700,

                                  color: Color(0xFF475569))),

                        ),

                      ),

                      const SizedBox(width: 12),

                      Expanded(

                        child: ElevatedButton.icon(

                          style: ElevatedButton.styleFrom(

                            backgroundColor: const Color(0xFF0284C7),

                            foregroundColor: Colors.white,

                            padding: const EdgeInsets.symmetric(vertical: 14),

                            elevation: 0,

                            shape: RoundedRectangleBorder(

                                borderRadius: BorderRadius.circular(14)),

                          ),

                          onPressed: () {

                            Navigator.pop(ctx);

                            _startScannerSafely();

                          },

                          icon: const Icon(Icons.qr_code_scanner_rounded,

                              size: 18),

                          label: const Text('Pindai Ulang',

                              style: TextStyle(fontWeight: FontWeight.w800)),

                        ),

                      ),

                    ],

                  ),

                ],

              ],

            ),

          ),

        );

      },

    );

  }



  Widget _buildAuthorizationDeniedSheet(

      BuildContext sheetContext, Map<String, dynamic>? data) {

    final module = data?['module']?.toString() ?? 'Verifikasi dokumen';

    final requiredPermission = data?['required_permission']?.toString() ?? '';



    return SafeArea(

      top: false,

      child: Container(

        decoration: const BoxDecoration(

          color: Colors.white,

          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),

        ),

        padding: EdgeInsets.fromLTRB(

          20,

          12,

          20,

          MediaQuery.of(sheetContext).padding.bottom + 20,

        ),

        child: Column(

          mainAxisSize: MainAxisSize.min,

          children: [

            Container(

              width: 42,

              height: 4,

              decoration: BoxDecoration(

                color: const Color(0xFFE2E8F0),

                borderRadius: BorderRadius.circular(8),

              ),

            ),

            const SizedBox(height: 24),

            Container(

              width: 68,

              height: 68,

              decoration: const BoxDecoration(

                color: Color(0xFFFFF7ED),

                shape: BoxShape.circle,

              ),

              child: const Icon(Icons.lock_person_outlined,

                  size: 32, color: Color(0xFFEA580C)),

            ),

            const SizedBox(height: 16),

            const Text(

              'Akses belum diizinkan',

              textAlign: TextAlign.center,

              style: TextStyle(

                fontSize: 21,

                fontWeight: FontWeight.w900,

                color: Color(0xFF0F172A),

                letterSpacing: -0.35,

              ),

            ),

            const SizedBox(height: 8),

            const Text(

              'Maaf, Anda tidak memiliki otorisasi untuk melakukan pemindaian data ini.',

              textAlign: TextAlign.center,

              style: TextStyle(

                fontSize: 13,

                color: Color(0xFF64748B),

                height: 1.45,

              ),

            ),

            const SizedBox(height: 18),

            Container(

              width: double.infinity,

              padding: const EdgeInsets.all(14),

              decoration: BoxDecoration(

                color: const Color(0xFFF8FAFC),

                borderRadius: BorderRadius.circular(16),

                border: Border.all(color: const Color(0xFFE2E8F0)),

              ),

              child: Row(

                crossAxisAlignment: CrossAxisAlignment.start,

                children: [

                  Container(

                    width: 34,

                    height: 34,

                    decoration: BoxDecoration(

                      color: const Color(0xFFFFEDD5),

                      borderRadius: BorderRadius.circular(10),

                    ),

                    child: const Icon(Icons.info_outline_rounded,

                        size: 19, color: Color(0xFFEA580C)),

                  ),

                  const SizedBox(width: 10),

                  Expanded(

                    child: Column(

                      crossAxisAlignment: CrossAxisAlignment.start,

                      children: [

                        Text(module,

                            maxLines: 1,

                            overflow: TextOverflow.ellipsis,

                            style: const TextStyle(

                              fontSize: 13,

                              fontWeight: FontWeight.w800,

                              color: Color(0xFF0F172A),

                            )),

                        const SizedBox(height: 3),

                        const Text(

                          'Minta Administrator HSE/K3 atau pengawas Anda untuk mengaktifkan hak akses pemindaian akun ini.',

                          style: TextStyle(

                            fontSize: 11.5,

                            color: Color(0xFF64748B),

                            height: 1.35,

                          ),

                        ),

                        if (requiredPermission.isNotEmpty &&

                            requiredPermission != '-') ...[

                          const SizedBox(height: 9),

                          Text(

                            'Izin yang diperlukan: $requiredPermission',

                            maxLines: 1,

                            overflow: TextOverflow.ellipsis,

                            style: const TextStyle(

                              fontSize: 10.5,

                              color: Color(0xFF475569),

                              fontWeight: FontWeight.w700,

                            ),

                          ),

                        ],

                      ],

                    ),

                  ),

                ],

              ),

            ),

            const SizedBox(height: 20),

            Row(children: [

              Expanded(

                child: OutlinedButton(

                  onPressed: () => Navigator.pop(sheetContext),

                  style: OutlinedButton.styleFrom(

                    foregroundColor: const Color(0xFF475569),

                    side: const BorderSide(color: Color(0xFFCBD5E1)),

                    padding: const EdgeInsets.symmetric(vertical: 14),

                    shape: RoundedRectangleBorder(

                        borderRadius: BorderRadius.circular(13)),

                  ),

                  child: const Text('Tutup',

                      style: TextStyle(fontWeight: FontWeight.w800)),

                ),

              ),

              const SizedBox(width: 10),

              Expanded(

                child: ElevatedButton.icon(

                  onPressed: () {

                    Navigator.pop(sheetContext);

                    _startScannerSafely();

                  },

                  style: ElevatedButton.styleFrom(

                    elevation: 0,

                    backgroundColor: const Color(0xFF2563EB),

                    foregroundColor: Colors.white,

                    padding: const EdgeInsets.symmetric(vertical: 14),

                    shape: RoundedRectangleBorder(

                        borderRadius: BorderRadius.circular(13)),

                  ),

                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),

                  label: const Text('Pindai ulang',

                      style: TextStyle(fontWeight: FontWeight.w800)),

                ),

              ),

            ]),

          ],

        ),

      ),

    );

  }



  Widget _buildDeniedCard(Map<String, dynamic>? data) {

    final module = data?['module']?.toString() ?? 'Modul K3 Terbatas';

    final perm = data?['required_permission']?.toString() ?? '-';



    return Container(

      width: double.infinity,

      padding: const EdgeInsets.all(16),

      decoration: BoxDecoration(

        color: const Color(0xFFFFFBEB),

        borderRadius: BorderRadius.circular(18),

        border: Border.all(color: const Color(0xFFFDE68A)),

      ),

      child: Column(

        crossAxisAlignment: CrossAxisAlignment.start,

        children: [

          Row(

            children: [

              Container(

                padding: const EdgeInsets.all(7),

                decoration: BoxDecoration(

                  color: const Color(0xFFD97706).withValues(alpha: .15),

                  shape: BoxShape.circle,

                ),

                child: const Icon(Icons.shield_outlined,

                    size: 18, color: Color(0xFFD97706)),

              ),

              const SizedBox(width: 10),

              Expanded(

                child: Column(

                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [

                    Text(

                      module,

                      style: const TextStyle(

                          fontSize: 13,

                          fontWeight: FontWeight.w800,

                          color: Color(0xFF92400E)),

                    ),

                    const SizedBox(height: 1),

                    const Text(

                      'Otorisasi Keamanan Akses K3',

                      style: TextStyle(fontSize: 11, color: Color(0xFFB45309)),

                    ),

                  ],

                ),

              ),

            ],

          ),

          const SizedBox(height: 12),

          const Divider(height: 1, color: Color(0xFFFDE68A)),

          const SizedBox(height: 12),

          const Text(

            'Petunjuk Permohonan Akses:',

            style: TextStyle(

                fontSize: 11.5,

                fontWeight: FontWeight.bold,

                color: Color(0xFF78350F)),

          ),

          const SizedBox(height: 4),

          const Text(

            'Fitur pemindaian ini memerlukan wewenang verifikasi operasional. Hubungi Administrator HSE/K3 atau Pengawas Departemen Anda untuk mengaktifkan izin akun Anda di menu Manajemen User Scan.',

            style:

                TextStyle(fontSize: 11, color: Color(0xFF92400E), height: 1.45),

          ),

          if (perm != '-') ...[

            const SizedBox(height: 8),

            Container(

              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),

              decoration: BoxDecoration(

                color: Colors.white.withValues(alpha: .8),

                borderRadius: BorderRadius.circular(8),

                border: Border.all(color: const Color(0xFFFDE68A)),

              ),

              child: Row(

                mainAxisSize: MainAxisSize.min,

                children: [

                  const Icon(Icons.vpn_key_outlined,

                      size: 12, color: Color(0xFFB45309)),

                  const SizedBox(width: 5),

                  Text(

                    'Izin Terkait: $perm',

                    style: const TextStyle(

                        fontSize: 10.5,

                        fontWeight: FontWeight.w700,

                        color: Color(0xFF78350F),

                        fontFamily: 'monospace'),

                  ),

                ],

              ),

            ),

          ],

        ],

      ),

    );

  }



  Widget _buildUnrecognizedQrCard(Map<String, dynamic>? data) {

    final rawContent = data?['raw_content']?.toString() ?? '-';

    final category = data?['category']?.toString() ?? 'Kode Di Luar Sistem';

    final hint = data?['hint']?.toString() ??

        'Pastikan Anda memindai kode QR resmi operasional PT Indexim Coalindo.';

    final isUrl = data?['is_url'] == true;



    return Container(

      width: double.infinity,

      padding: const EdgeInsets.all(16),

      decoration: BoxDecoration(

        color: const Color(0xFFF8FAFC),

        borderRadius: BorderRadius.circular(18),

        border: Border.all(color: const Color(0xFFE2E8F0)),

      ),

      child: Column(

        crossAxisAlignment: CrossAxisAlignment.start,

        children: [

          Row(

            mainAxisAlignment: MainAxisAlignment.spaceBetween,

            children: [

              Row(

                children: [

                  Icon(

                    isUrl ? Icons.language_rounded : Icons.qr_code_2_rounded,

                    size: 17,

                    color: const Color(0xFF64748B),

                  ),

                  const SizedBox(width: 6),

                  Text(

                    category,

                    style: const TextStyle(

                        fontSize: 12,

                        fontWeight: FontWeight.w800,

                        color: Color(0xFF334155)),

                  ),

                ],

              ),

              InkWell(

                onTap: () {

                  Clipboard.setData(ClipboardData(text: rawContent));

                  ScaffoldMessenger.of(context).showSnackBar(

                    const SnackBar(

                      content: Text('Isi kode berhasil disalin ke clipboard.'),

                      duration: Duration(seconds: 2),

                    ),

                  );

                },

                borderRadius: BorderRadius.circular(6),

                child: const Padding(

                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),

                  child: Row(

                    children: [

                      Icon(Icons.copy_rounded,

                          size: 12, color: Color(0xFF0284C7)),

                      SizedBox(width: 3),

                      Text(

                        'Salin',

                        style: TextStyle(

                            fontSize: 11,

                            fontWeight: FontWeight.bold,

                            color: Color(0xFF0284C7)),

                      ),

                    ],

                  ),

                ),

              ),

            ],

          ),

          const SizedBox(height: 10),

          Container(

            width: double.infinity,

            padding: const EdgeInsets.all(10),

            decoration: BoxDecoration(

              color: Colors.white,

              borderRadius: BorderRadius.circular(10),

              border: Border.all(color: const Color(0xFFCBD5E1)),

            ),

            child: Text(

              rawContent,

              style: const TextStyle(

                fontSize: 11.5,

                fontFamily: 'monospace',

                color: Color(0xFF1E293B),

              ),

              maxLines: 4,

              overflow: TextOverflow.ellipsis,

            ),

          ),

          const SizedBox(height: 10),

          Row(

            crossAxisAlignment: CrossAxisAlignment.start,

            children: [

              const Icon(Icons.info_outline_rounded,

                  size: 13, color: Color(0xFF64748B)),

              const SizedBox(width: 5),

              Expanded(

                child: Text(

                  hint,

                  style: const TextStyle(

                      fontSize: 10.5, color: Color(0xFF64748B), height: 1.35),

                ),

              ),

            ],

          ),

          if (isUrl) ...[

            const SizedBox(height: 12),

            SizedBox(

              width: double.infinity,

              child: OutlinedButton.icon(

                style: OutlinedButton.styleFrom(

                  foregroundColor: const Color(0xFF0284C7),

                  side: const BorderSide(color: Color(0xFF0284C7)),

                  padding: const EdgeInsets.symmetric(vertical: 9),

                  shape: RoundedRectangleBorder(

                      borderRadius: BorderRadius.circular(10)),

                ),

                onPressed: () async {

                  final uri = Uri.tryParse(rawContent);

                  if (uri != null) {

                    await launchUrl(uri, mode: LaunchMode.externalApplication);

                  }

                },

                icon: const Icon(Icons.open_in_new_rounded, size: 14),

                label: const Text(

                  'Buka Tautan di Browser',

                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),

                ),

              ),

            ),

          ],

        ],

      ),

    );

  }



  Widget _buildOfflineEmployeeResultCard(Map<String, dynamic> data) {

    final nama = data['nama']?.toString().trim();

    final nik = (data['nik'] ?? data['employee_id'] ?? '-').toString();

    final jabatan = (data['jabatan'] ?? data['posisi'] ?? '-').toString();

    final departemen = data['departemen']?.toString() ?? '-';

    final perusahaan = data['perusahaan']?.toString() ?? '-';



    return Container(

      width: double.infinity,

      padding: const EdgeInsets.all(16),

      decoration: BoxDecoration(

        color: const Color(0xFFF0FDFA),

        borderRadius: BorderRadius.circular(18),

        border: Border.all(color: const Color(0xFF99F6E4)),

      ),

      child: Column(

        crossAxisAlignment: CrossAxisAlignment.start,

        children: [

          Row(

            children: [

              Container(

                width: 42,

                height: 42,

                decoration: BoxDecoration(

                  color: const Color(0xFFCCFBF1),

                  borderRadius: BorderRadius.circular(13),

                ),

                child: const Icon(Icons.person_rounded,

                    color: Color(0xFF0D9488), size: 23),

              ),

              const SizedBox(width: 12),

              Expanded(

                child: Column(

                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [

                    Text(

                      nama == null || nama.isEmpty ? 'Karyawan' : nama,

                      maxLines: 2,

                      overflow: TextOverflow.ellipsis,

                      style: const TextStyle(

                        fontSize: 17,

                        fontWeight: FontWeight.w900,

                        color: Color(0xFF0F172A),

                      ),

                    ),

                    const SizedBox(height: 2),

                    Text('NIK: $nik',

                        style: const TextStyle(

                            fontSize: 12,

                            color: Color(0xFF0D9488),

                            fontWeight: FontWeight.w800)),

                  ],

                ),

              ),

            ],

          ),

          const SizedBox(height: 14),

          const Divider(height: 1, color: Color(0xFF99F6E4)),

          const SizedBox(height: 12),

          _offlineEmployeeField(Icons.work_outline_rounded, 'Jabatan', jabatan),

          const SizedBox(height: 9),

          _offlineEmployeeField(

              Icons.account_tree_outlined, 'Departemen', departemen),

          const SizedBox(height: 9),

          _offlineEmployeeField(

              Icons.business_outlined, 'Perusahaan', perusahaan),

          const SizedBox(height: 13),

          Container(

            width: double.infinity,

            padding: const EdgeInsets.all(10),

            decoration: BoxDecoration(

              color: Colors.white.withValues(alpha: .72),

              borderRadius: BorderRadius.circular(11),

            ),

            child: const Text(

              'Identitas cocok dengan master offline. Status Mine Permit perlu diverifikasi saat perangkat kembali online.',

              style: TextStyle(

                  fontSize: 11.5, height: 1.35, color: Color(0xFF475569)),

            ),

          ),

        ],

      ),

    );

  }



  Widget _offlineEmployeeField(IconData icon, String label, String value) {

    return Row(

      crossAxisAlignment: CrossAxisAlignment.start,

      children: [

        Icon(icon, size: 16, color: const Color(0xFF0D9488)),

        const SizedBox(width: 9),

        Expanded(

          child: Text('$label\n$value',

              style: const TextStyle(

                  fontSize: 12, height: 1.35, color: Color(0xFF334155))),

        ),

      ],

    );

  }



  Widget _buildMinePermitResultCard(Map<String, dynamic> data) {

    final nomor = data['nomor']?.toString() ?? '-';

    final nama = data['nama']?.toString() ?? '-';

    final nik = data['nik']?.toString() ?? '-';

    final perusahaan = data['perusahaan']?.toString() ?? '-';

    final departemen = data['departemen']?.toString() ?? '-';

    final jabatan =

        (data['jabatan']?.toString() ?? data['posisi']?.toString() ?? '-')

            .trim();

    final tanggal = data['tanggal']?.toString() ?? '-';

    final masaAktif = data['masa_aktif_permit']?.toString() ?? '-';

    final berakhirKerja = data['berakhir_kerja']?.toString() ?? '-';

    final pengajuan = data['pengajuan']?.toString() ?? 'REGULER';

    final status = data['status']?.toString() ?? 'PRINTED';

    final daysLeft = _extractDaysLeft(data) ??

        (data['days_left'] is int

            ? data['days_left'] as int

            : int.tryParse(data['days_left']?.toString() ?? '0') ?? 0);

    final isExpired = data['is_expired'] == true || daysLeft < 0;

    final isWarning = !isExpired && daysLeft <= 30;

    final rawAkses = data['akses_lokasi']?.toString() ?? '';

    final zones = rawAkses

        .split(RegExp(r'[,;|\s]+'))

        .map((z) => z.trim())

        .where((z) => z.isNotEmpty)

        .toList();



    // Hasil scan harus terasa seperti dokumen resmi, bukan panel teknis.

    return _buildCleanCredentialCard(

      data: data,

      credentialType: 'MINE PERMIT',

      credentialNumber: nomor,

      name: nama,

      nik: nik,

      company: perusahaan,

      department: departemen,

      position: jabatan,

      issuedDate: tanggal,

      validUntil: masaAktif,

      status: status,

      daysLeft: daysLeft,

      isExpired: isExpired,

      isWarning: isWarning,

      zones: zones,

      units: const [],

      extraLabel: data['has_simper'] == true

          ? 'SIMPER ${data['is_simper_active'] == true ? 'aktif' : 'tercatat'}'

          : null,

    );



    return Container(

      width: double.infinity,

      decoration: BoxDecoration(

        color: Colors.white,

        borderRadius: BorderRadius.circular(22),

        border: Border.all(

          color: isExpired

              ? const Color(0xFFFECACA)

              : (isWarning ? const Color(0xFFFDE68A) : const Color(0xFFE2E8F0)),

          width: 1,

        ),

        boxShadow: [

          BoxShadow(

            color: const Color(0xFF0F172A).withValues(alpha: .08),

            blurRadius: 16,

            offset: const Offset(0, 6),

          ),

        ],

      ),

      child: Column(

        crossAxisAlignment: CrossAxisAlignment.start,

        children: [

          // Header Bar with Mine Badge & Status

          Container(

            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),

            decoration: BoxDecoration(

              gradient: LinearGradient(

                colors: isExpired

                    ? [const Color(0xFF991B1B), const Color(0xFF7F1D1D)]

                    : (isWarning

                        ? [const Color(0xFFB45309), const Color(0xFF92400E)]

                        : [const Color(0xFF065F46), const Color(0xFF047857)]),

                begin: Alignment.topLeft,

                end: Alignment.bottomRight,

              ),

              borderRadius:

                  const BorderRadius.vertical(top: Radius.circular(20)),

              border: Border(

                bottom: BorderSide(

                  color: isExpired

                      ? const Color(0xFFFCA5A5)

                      : (isWarning

                          ? const Color(0xFFFCD34D)

                          : const Color(0xFF34D399)),

                  width: 1.5,

                ),

              ),

            ),

            child: Row(

              mainAxisAlignment: MainAxisAlignment.spaceBetween,

              children: [

                Expanded(

                  child: Row(

                    children: [

                      Icon(

                        isExpired

                            ? Icons.warning_rounded

                            : (isWarning

                                ? Icons.notification_important_rounded

                                : Icons.verified_user_rounded),

                        size: 18,

                        color: Colors.white,

                      ),

                      const SizedBox(width: 8),

                      Flexible(

                        child: Text(

                          perusahaan.toUpperCase(),

                          overflow: TextOverflow.ellipsis,

                          style: const TextStyle(

                            fontSize: 12,

                            fontWeight: FontWeight.w900,

                            letterSpacing: 0.6,

                            color: Colors.white,

                          ),

                        ),

                      ),

                    ],

                  ),

                ),

                Container(

                  padding:

                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),

                  decoration: BoxDecoration(

                    color: Colors.black.withValues(alpha: .35),

                    borderRadius: BorderRadius.circular(12),

                    border: Border.all(color: Colors.white, width: 1.2),

                  ),

                  child: Text(

                    isExpired

                        ? 'EXPIRED'

                        : (isWarning ? '< 30 HARI' : status.toUpperCase()),

                    style: const TextStyle(

                      fontSize: 10.5,

                      fontWeight: FontWeight.w900,

                      color: Colors.white,

                      letterSpacing: 0.6,

                    ),

                  ),

                ),

              ],

            ),

          ),



          Padding(

            padding: const EdgeInsets.all(16),

            child: Column(

              crossAxisAlignment: CrossAxisAlignment.start,

              children: [

                // Nomor Permit Badge

                Container(

                  width: double.infinity,

                  padding:

                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),

                  decoration: BoxDecoration(

                    color: const Color(0xFFF8FAFC),

                    borderRadius: BorderRadius.circular(12),

                    border: Border.all(color: const Color(0xFFE2E8F0)),

                  ),

                  child: Row(

                    mainAxisAlignment: MainAxisAlignment.spaceBetween,

                    children: [

                      Row(

                        children: [

                          const Icon(Icons.badge_outlined,

                              size: 19, color: Color(0xFF2563EB)),

                          const SizedBox(width: 8),

                          Text(

                            nomor.isNotEmpty && nomor != '-'

                                ? nomor

                                : 'NO PERMIT TIDAK TERDATA',

                            style: const TextStyle(

                              fontSize: 14,

                              fontWeight: FontWeight.w900,

                              color: Color(0xFF0F172A),

                              letterSpacing: 0.5,

                            ),

                          ),

                        ],

                      ),

                      Container(

                        padding: const EdgeInsets.symmetric(

                            horizontal: 8, vertical: 3),

                        decoration: BoxDecoration(

                          color: const Color(0xFFEFF6FF),

                          borderRadius: BorderRadius.circular(6),

                          border: Border.all(color: const Color(0xFFBFDBFE)),

                        ),

                        child: Text(

                          pengajuan,

                          style: const TextStyle(

                            fontSize: 10.5,

                            fontWeight: FontWeight.w900,

                            color: Color(0xFF2563EB),

                          ),

                        ),

                      ),

                    ],

                  ),

                ),

                const SizedBox(height: 14),



                // Employee Identity with Real Photo & Zoom Preview

                Builder(

                  builder: (context) {

                    final photoUrl = data['photo_url']?.toString() ?? '';

                    final fullPhotoUrl = photoUrl.startsWith('http')

                        ? photoUrl

                        : photoUrl.isNotEmpty

                            ? '${_api.baseUrl}$photoUrl'

                            : '';

                    final noHp = data['no_hp']?.toString() ?? '-';

                    final email = data['email']?.toString() ?? '-';

                    final gender = data['jenis_kelamin']?.toString() ?? '-';



                    return Column(

                      crossAxisAlignment: CrossAxisAlignment.start,

                      children: [

                        Row(

                          crossAxisAlignment: CrossAxisAlignment.start,

                          children: [

                            // Photo Squircle with tap to preview

                            GestureDetector(

                              onTap: () {

                                HapticFeedback.lightImpact();

                                _showPhotoPreviewDialog(

                                  context: context,

                                  photoUrl: fullPhotoUrl,

                                  name: nama,

                                  nik: nik,

                                  company: perusahaan,

                                  job: jabatan,

                                );

                              },

                              child: Stack(

                                children: [

                                  Container(

                                    width: 66,

                                    height: 66,

                                    decoration: BoxDecoration(

                                      color: const Color(0xFF1E293B),

                                      borderRadius: BorderRadius.circular(16),

                                      border: Border.all(

                                        color: isExpired

                                            ? const Color(0xFFEF4444)

                                            : const Color(0xFF38BDF8),

                                        width: 2.2,

                                      ),

                                      boxShadow: [

                                        BoxShadow(

                                          color: (isExpired

                                                  ? const Color(0xFFEF4444)

                                                  : const Color(0xFF38BDF8))

                                              .withValues(alpha: .35),

                                          blurRadius: 12,

                                          offset: const Offset(0, 3),

                                        ),

                                      ],

                                    ),

                                    child: ClipRRect(

                                      borderRadius: BorderRadius.circular(14),

                                      child: fullPhotoUrl.isNotEmpty

                                          ? Image.network(

                                              fullPhotoUrl,

                                              fit: BoxFit.cover,

                                              loadingBuilder:

                                                  (ctx, child, loading) {

                                                if (loading == null)

                                                  return child;

                                                return const Center(

                                                  child: SizedBox(

                                                    width: 18,

                                                    height: 18,

                                                    child:

                                                        CircularProgressIndicator(

                                                      strokeWidth: 2,

                                                      color: Color(0xFF38BDF8),

                                                    ),

                                                  ),

                                                );

                                              },

                                              errorBuilder:

                                                  (ctx, error, stack) {

                                                return Center(

                                                  child: Text(

                                                    nama.isNotEmpty

                                                        ? nama[0].toUpperCase()

                                                        : '?',

                                                    style: const TextStyle(

                                                      fontSize: 26,

                                                      fontWeight:

                                                          FontWeight.w900,

                                                      color: Colors.white,

                                                    ),

                                                  ),

                                                );

                                              },

                                            )

                                          : Center(

                                              child: Text(

                                                nama.isNotEmpty

                                                    ? nama[0].toUpperCase()

                                                    : '?',

                                                style: const TextStyle(

                                                  fontSize: 26,

                                                  fontWeight: FontWeight.w900,

                                                  color: Colors.white,

                                                ),

                                              ),

                                            ),

                                    ),

                                  ),

                                  // Zoom badge hint

                                  Positioned(

                                    bottom: 0,

                                    right: 0,

                                    child: Container(

                                      padding: const EdgeInsets.all(3.5),

                                      decoration: const BoxDecoration(

                                        color: Color(0xFF0284C7),

                                        shape: BoxShape.circle,

                                      ),

                                      child: const Icon(

                                        Icons.zoom_in_rounded,

                                        size: 12,

                                        color: Colors.white,

                                      ),

                                    ),

                                  ),

                                ],

                              ),

                            ),

                            const SizedBox(width: 14),

                            Expanded(

                              child: Column(

                                crossAxisAlignment: CrossAxisAlignment.start,

                                children: [

                                  Text(

                                    nama,

                                    style: const TextStyle(

                                      fontSize: 17,

                                      fontWeight: FontWeight.w900,

                                      color: Colors.white,

                                      letterSpacing: 0.2,

                                    ),

                                  ),

                                  const SizedBox(height: 4),

                                  Row(

                                    children: [

                                      Text(

                                        'NIK: $nik',

                                        style: const TextStyle(

                                          fontSize: 13,

                                          fontWeight: FontWeight.w900,

                                          color: Color(0xFF38BDF8),

                                        ),

                                      ),

                                      if (departemen.isNotEmpty &&

                                          departemen != '-') ...[

                                        const Text(' • ',

                                            style: TextStyle(

                                                color: Color(0xFF94A3B8),

                                                fontWeight: FontWeight.w900)),

                                        Flexible(

                                          child: Text(

                                            departemen,

                                            overflow: TextOverflow.ellipsis,

                                            style: const TextStyle(

                                                fontSize: 12,

                                                color: Color(0xFFF1F5F9),

                                                fontWeight: FontWeight.w700),

                                          ),

                                        ),

                                      ],

                                    ],

                                  ),

                                  if (jabatan.isNotEmpty && jabatan != '-') ...[

                                    const SizedBox(height: 3),

                                    Text(

                                      jabatan,

                                      style: const TextStyle(

                                          fontSize: 13,

                                          color: Colors.white,

                                          fontWeight: FontWeight.w800),

                                    ),

                                  ],

                                ],

                              ),

                            ),

                          ],

                        ),



                        // Contact & Gender Row if available

                        if ((noHp.isNotEmpty && noHp != '-') ||

                            (email.isNotEmpty && email != '-') ||

                            (gender.isNotEmpty && gender != '-')) ...[

                          const SizedBox(height: 12),

                          Container(

                            padding: const EdgeInsets.symmetric(

                                horizontal: 10, vertical: 8),

                            decoration: BoxDecoration(

                              color: const Color(0xFF1E293B),

                              borderRadius: BorderRadius.circular(10),

                              border:

                                  Border.all(color: const Color(0xFF475569)),

                            ),

                            child: Row(

                              children: [

                                if (noHp.isNotEmpty && noHp != '-') ...[

                                  const Icon(Icons.phone_iphone_rounded,

                                      size: 14, color: Color(0xFF38BDF8)),

                                  const SizedBox(width: 5),

                                  Text(noHp,

                                      style: const TextStyle(

                                          fontSize: 12,

                                          color: Colors.white,

                                          fontWeight: FontWeight.w800)),

                                  const SizedBox(width: 12),

                                ],

                                if (gender.isNotEmpty && gender != '-') ...[

                                  const Icon(Icons.person_outline_rounded,

                                      size: 14, color: Color(0xFF38BDF8)),

                                  const SizedBox(width: 4),

                                  Text(gender,

                                      style: const TextStyle(

                                          fontSize: 11.5,

                                          color: Color(0xFFE2E8F0),

                                          fontWeight: FontWeight.w700)),

                                  const SizedBox(width: 12),

                                ],

                                if (email.isNotEmpty && email != '-') ...[

                                  const Icon(Icons.mail_outline_rounded,

                                      size: 14, color: Color(0xFF38BDF8)),

                                  const SizedBox(width: 4),

                                  Flexible(

                                    child: Text(

                                      email,

                                      overflow: TextOverflow.ellipsis,

                                      style: const TextStyle(

                                          fontSize: 11,

                                          color: Color(0xFFE2E8F0),

                                          fontWeight: FontWeight.w600),

                                    ),

                                  ),

                                ],

                              ],

                            ),

                          ),

                        ],

                      ],

                    );

                  },

                ),

                const SizedBox(height: 16),



                // Masa Aktif & Validity Details Grid

                Container(

                  padding: const EdgeInsets.all(12),

                  decoration: BoxDecoration(

                    color: const Color(0xFF1E293B),

                    borderRadius: BorderRadius.circular(14),

                    border:

                        Border.all(color: const Color(0xFF475569), width: 1.2),

                  ),

                  child: Column(

                    children: [

                      Row(

                        children: [

                          Expanded(

                            child: _buildPermitDateItem(

                              label: 'Tanggal Terbit',

                              value: _formatDateOnly(tanggal),

                              icon: Icons.event_available_rounded,

                              iconColor: const Color(0xFF38BDF8),

                            ),

                          ),

                          Container(

                              width: 1,

                              height: 38,

                              color: const Color(0xFF475569)),

                          Expanded(

                            child: _buildPermitDateItem(

                              label: 'Masa Aktif Permit',

                              value: _formatDateOnly(masaAktif),

                              icon: isExpired

                                  ? Icons.event_busy_rounded

                                  : Icons.verified_rounded,

                              iconColor: isExpired

                                  ? const Color(0xFFEF4444)

                                  : const Color(0xFF34D399),

                              isHighlight: true,

                              highlightColor: isExpired

                                  ? const Color(0xFFEF4444)

                                  : const Color(0xFF34D399),

                            ),

                          ),

                        ],

                      ),

                      const Divider(height: 18, color: Color(0xFF475569)),

                      Row(

                        mainAxisAlignment: MainAxisAlignment.spaceBetween,

                        children: [

                          Row(

                            children: [

                              Icon(

                                isExpired

                                    ? Icons.timer_off_outlined

                                    : (isWarning

                                        ? Icons.notification_important_rounded

                                        : Icons.timer_outlined),

                                size: 15,

                                color: isExpired

                                    ? const Color(0xFFF87171)

                                    : (isWarning

                                        ? const Color(0xFFFBBF24)

                                        : const Color(0xFF34D399)),

                              ),

                              const SizedBox(width: 6),

                              Text(

                                isExpired

                                    ? 'Kedaluwarsa (${daysLeft.abs()} hari lalu)'

                                    : (isWarning

                                        ? 'Sisa Masa Aktif: $daysLeft hari (Segera Habis)'

                                        : 'Sisa Masa Aktif: $daysLeft hari'),

                                style: TextStyle(

                                  fontSize: 12,

                                  fontWeight: FontWeight.w900,

                                  color: isExpired

                                      ? const Color(0xFFF87171)

                                      : (isWarning

                                          ? const Color(0xFFFBBF24)

                                          : const Color(0xFF34D399)),

                                ),

                              ),

                            ],

                          ),

                          if (berakhirKerja.isNotEmpty && berakhirKerja != '-')

                            Text(

                              'Kontrak: ${_formatDateOnly(berakhirKerja)}',

                              style: const TextStyle(

                                  fontSize: 11,

                                  color: Color(0xFFE2E8F0),

                                  fontWeight: FontWeight.w700),

                            ),

                        ],

                      ),

                    ],

                  ),

                ),

                const SizedBox(height: 16),



                // Connected SIMPER Section (if available)

                if (data['has_simper'] == true) ...[

                  Container(

                    width: double.infinity,

                    padding: const EdgeInsets.all(12),

                    decoration: BoxDecoration(

                      color: const Color(0xFF1E293B),

                      borderRadius: BorderRadius.circular(14),

                      border: Border.all(

                        color: data['is_simper_active'] == true

                            ? const Color(0xFF0EA5E9)

                            : const Color(0xFFEF4444),

                        width: 1.5,

                      ),

                    ),

                    child: Column(

                      crossAxisAlignment: CrossAxisAlignment.start,

                      children: [

                        Row(

                          mainAxisAlignment: MainAxisAlignment.spaceBetween,

                          children: [

                            const Row(

                              children: [

                                Icon(Icons.drive_eta_rounded,

                                    size: 17, color: Color(0xFF38BDF8)),

                                SizedBox(width: 6),

                                Text(

                                  'SIMPER TERDAFTAR',

                                  style: TextStyle(

                                    fontSize: 11.5,

                                    fontWeight: FontWeight.w900,

                                    letterSpacing: 0.8,

                                    color: Color(0xFF38BDF8),

                                  ),

                                ),

                              ],

                            ),

                            Container(

                              padding: const EdgeInsets.symmetric(

                                  horizontal: 8, vertical: 3),

                              decoration: BoxDecoration(

                                color: (data['is_simper_active'] == true

                                        ? const Color(0xFF10B981)

                                        : const Color(0xFFEF4444))

                                    .withValues(alpha: .25),

                                borderRadius: BorderRadius.circular(6),

                                border: Border.all(

                                  color: data['is_simper_active'] == true

                                      ? const Color(0xFF34D399)

                                      : const Color(0xFFF87171),

                                  width: 1,

                                ),

                              ),

                              child: Text(

                                data['is_simper_active'] == true

                                    ? 'SIMPER AKTIF'

                                    : 'EXPIRED',

                                style: TextStyle(

                                  fontSize: 10,

                                  fontWeight: FontWeight.w900,

                                  color: data['is_simper_active'] == true

                                      ? const Color(0xFF34D399)

                                      : const Color(0xFFF87171),

                                ),

                              ),

                            ),

                          ],

                        ),

                        const SizedBox(height: 10),

                        Row(

                          children: [

                            Expanded(

                              child: Column(

                                crossAxisAlignment: CrossAxisAlignment.start,

                                children: [

                                  const Text('No. SIMPER',

                                      style: TextStyle(

                                          fontSize: 10.5,

                                          color: Color(0xFFCBD5E1),

                                          fontWeight: FontWeight.w600)),

                                  const SizedBox(height: 2),

                                  Text(

                                    data['simper_nomor']?.toString() ?? '-',

                                    style: const TextStyle(

                                        fontSize: 13,

                                        fontWeight: FontWeight.w900,

                                        color: Colors.white),

                                  ),

                                ],

                              ),

                            ),

                            Expanded(

                              child: Column(

                                crossAxisAlignment: CrossAxisAlignment.start,

                                children: [

                                  const Text('Jenis SIM & No',

                                      style: TextStyle(

                                          fontSize: 10.5,

                                          color: Color(0xFFCBD5E1),

                                          fontWeight: FontWeight.w600)),

                                  const SizedBox(height: 2),

                                  Text(

                                    '${data['jenis_sim'] ?? '-'} (${data['nomor_sim'] ?? '-'})',

                                    style: const TextStyle(

                                        fontSize: 12,

                                        fontWeight: FontWeight.w800,

                                        color: Colors.white),

                                  ),

                                ],

                              ),

                            ),

                          ],

                        ),

                        const SizedBox(height: 8),

                        Row(

                          children: [

                            const Icon(Icons.event_outlined,

                                size: 13, color: Color(0xFF38BDF8)),

                            const SizedBox(width: 5),

                            Text(

                              'Masa Berlaku SIMPER: ${_formatDateOnly(data['simper_masa_berlaku']?.toString() ?? '-')}',

                              style: const TextStyle(

                                  fontSize: 11,

                                  color: Color(0xFFE2E8F0),

                                  fontWeight: FontWeight.w700),

                            ),

                          ],

                        ),

                      ],

                    ),

                  ),

                  const SizedBox(height: 16),

                ],



                // Zonasi Akses Tambang - Desain Jelas, Informatif & Berstandar K3

                _buildZonasiAksesSection(zones),

              ],

            ),

          ),

        ],

      ),

    );

  }



  Widget _buildSimperResultCard(Map<String, dynamic> data) {

    final nomor =

        (data['nomor']?.toString() ?? data['simper_nomor']?.toString() ?? '-')

            .trim();

    final nama = (data['nama']?.toString() ?? '-').trim();

    final nik =

        (data['employee_id']?.toString() ?? data['nik']?.toString() ?? '-')

            .trim();

    final perusahaan =

        (data['perusahaan']?.toString() ?? 'PT INDEXIM COALINDO').trim();

    final departemen = (data['departemen']?.toString() ?? '-').trim();

    final jabatan =

        (data['jabatan']?.toString() ?? data['posisi']?.toString() ?? '-')

            .trim();

    final jenisSimper =

        (data['jenis_simper']?.toString() ?? 'SIMPER').toUpperCase().trim();

    final jenisSim = (data['jenis_sim']?.toString() ?? '-').trim();

    final nomorSim = (data['nomor_sim']?.toString() ?? '-').trim();

    final masaBerlaku = (data['masa_berlaku']?.toString() ?? '-').trim();

    final expiredDate = (data['expired_date']?.toString() ?? '-').trim();

    final status = (data['status']?.toString() ?? 'PRINTED').trim();

    final kacamata =

        (data['kacamata']?.toString() ?? 'TIDAK').toUpperCase().trim();

    final bool wajibKacamata = kacamata.contains('WAJIB') || kacamata == 'YA';

    final nilaiTeori =

        data['nilai_teori'] != null ? data['nilai_teori'].toString() : '-';

    final nilaiPraktek =

        data['nilai_praktek'] != null ? data['nilai_praktek'].toString() : '-';

    final bool ketentuanHauling = data['ketentuan_hauling'] == true;

    final int daysLeft = _extractDaysLeft(data) ??

        (data['days_left'] is int

            ? data['days_left'] as int

            : int.tryParse(data['days_left']?.toString() ?? '0') ?? 0);

    final bool isExpired = data['is_expired'] == true || daysLeft < 0;

    final bool isWarning = !isExpired && daysLeft <= 30;



    final rawUnits =

        data['units'] as List? ?? data['simper_units'] as List? ?? [];

    final List<Map<String, dynamic>> units = rawUnits.map((u) {

      if (u is Map<String, dynamic>) return u;

      if (u is Map) return Map<String, dynamic>.from(u);

      return <String, dynamic>{};

    }).toList();



    return _buildCleanCredentialCard(

      data: data,

      credentialType: 'SIMPER',

      credentialNumber: nomor,

      name: nama,

      nik: nik,

      company: perusahaan,

      department: departemen,

      position: jabatan,

      issuedDate: expiredDate,

      validUntil: masaBerlaku,

      status: status,

      daysLeft: daysLeft,

      isExpired: isExpired,

      isWarning: isWarning,

      zones: const [],

      units: units,

      extraLabel: 'SIM $jenisSim${nomorSim != '-' ? ' • $nomorSim' : ''}',

    );



    return Container(

      width: double.infinity,

      decoration: BoxDecoration(

        color: const Color(0xFF0F172A),

        borderRadius: BorderRadius.circular(22),

        border: Border.all(

          color: isExpired

              ? const Color(0xFFEF4444)

              : (isWarning ? const Color(0xFFF59E0B) : const Color(0xFF0D9488)),

          width: 1.8,

        ),

        boxShadow: [

          BoxShadow(

            color: (isExpired

                    ? const Color(0xFFEF4444)

                    : (isWarning

                        ? const Color(0xFFF59E0B)

                        : const Color(0xFF0D9488)))

                .withValues(alpha: .28),

            blurRadius: 20,

            offset: const Offset(0, 6),

          ),

        ],

      ),

      child: Column(

        crossAxisAlignment: CrossAxisAlignment.start,

        children: [

          // Header Bar

          Container(

            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),

            decoration: BoxDecoration(

              gradient: LinearGradient(

                colors: isExpired

                    ? [const Color(0xFF991B1B), const Color(0xFF7F1D1D)]

                    : (isWarning

                        ? [const Color(0xFFB45309), const Color(0xFF92400E)]

                        : [const Color(0xFF0F766E), const Color(0xFF115E59)]),

                begin: Alignment.topLeft,

                end: Alignment.bottomRight,

              ),

              borderRadius:

                  const BorderRadius.vertical(top: Radius.circular(20)),

              border: Border(

                bottom: BorderSide(

                  color: isExpired

                      ? const Color(0xFFFCA5A5)

                      : (isWarning

                          ? const Color(0xFFFCD34D)

                          : const Color(0xFF2DD4BF)),

                  width: 1.5,

                ),

              ),

            ),

            child: Row(

              mainAxisAlignment: MainAxisAlignment.spaceBetween,

              children: [

                Expanded(

                  child: Row(

                    children: [

                      Icon(

                        isExpired

                            ? Icons.warning_rounded

                            : (isWarning

                                ? Icons.notification_important_rounded

                                : Icons.drive_eta_rounded),

                        size: 18,

                        color: Colors.white,

                      ),

                      const SizedBox(width: 8),

                      Flexible(

                        child: Text(

                          perusahaan.toUpperCase(),

                          overflow: TextOverflow.ellipsis,

                          style: const TextStyle(

                            fontSize: 12,

                            fontWeight: FontWeight.w900,

                            letterSpacing: 0.6,

                            color: Colors.white,

                          ),

                        ),

                      ),

                    ],

                  ),

                ),

                Container(

                  padding:

                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),

                  decoration: BoxDecoration(

                    color: Colors.black.withValues(alpha: .35),

                    borderRadius: BorderRadius.circular(12),

                    border: Border.all(color: Colors.white, width: 1.2),

                  ),

                  child: Text(

                    isExpired

                        ? 'EXPIRED'

                        : (isWarning ? '< 30 HARI' : status.toUpperCase()),

                    style: const TextStyle(

                      fontSize: 10.5,

                      fontWeight: FontWeight.w900,

                      color: Colors.white,

                      letterSpacing: 0.6,

                    ),

                  ),

                ),

              ],

            ),

          ),



          Padding(

            padding: const EdgeInsets.all(16),

            child: Column(

              crossAxisAlignment: CrossAxisAlignment.start,

              children: [

                // Nomor SIMPER Badge

                Container(

                  width: double.infinity,

                  padding:

                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),

                  decoration: BoxDecoration(

                    color: const Color(0xFF134E4A).withValues(alpha: 0.4),

                    borderRadius: BorderRadius.circular(12),

                    border:

                        Border.all(color: const Color(0xFF14B8A6), width: 1.5),

                  ),

                  child: Row(

                    mainAxisAlignment: MainAxisAlignment.spaceBetween,

                    children: [

                      Row(

                        children: [

                          const Icon(Icons.badge_rounded,

                              size: 19, color: Color(0xFF2DD4BF)),

                          const SizedBox(width: 8),

                          Text(

                            nomor.isNotEmpty && nomor != '-'

                                ? nomor

                                : 'NO SIMPER TIDAK TERDATA',

                            style: const TextStyle(

                              fontSize: 14,

                              fontWeight: FontWeight.w900,

                              color: Colors.white,

                              letterSpacing: 0.5,

                            ),

                          ),

                        ],

                      ),

                      Container(

                        padding: const EdgeInsets.symmetric(

                            horizontal: 8, vertical: 3),

                        decoration: BoxDecoration(

                          color: const Color(0xFF0F766E).withValues(alpha: .4),

                          borderRadius: BorderRadius.circular(6),

                          border: Border.all(

                              color: const Color(0xFF2DD4BF), width: 1),

                        ),

                        child: Text(

                          'SIMPER $jenisSimper',

                          style: const TextStyle(

                            fontSize: 10.5,

                            fontWeight: FontWeight.w900,

                            color: Color(0xFF2DD4BF),

                          ),

                        ),

                      ),

                    ],

                  ),

                ),

                const SizedBox(height: 14),



                // Employee Identity with Photo & Zoom Preview

                Builder(

                  builder: (context) {

                    final photoUrl = data['photo_url']?.toString() ??

                        data['foto']?.toString() ??

                        '';

                    final fullPhotoUrl = photoUrl.startsWith('http')

                        ? photoUrl

                        : photoUrl.isNotEmpty

                            ? '${_api.baseUrl}$photoUrl'

                            : '';

                    final noHp = data['no_hp']?.toString() ?? '-';

                    final email = data['email']?.toString() ?? '-';

                    final gender = data['jenis_kelamin']?.toString() ?? '-';



                    return Column(

                      crossAxisAlignment: CrossAxisAlignment.start,

                      children: [

                        Row(

                          crossAxisAlignment: CrossAxisAlignment.start,

                          children: [

                            GestureDetector(

                              onTap: () {

                                HapticFeedback.lightImpact();

                                _showPhotoPreviewDialog(

                                  context: context,

                                  photoUrl: fullPhotoUrl,

                                  name: nama,

                                  nik: nik,

                                  company: perusahaan,

                                  job: jabatan,

                                );

                              },

                              child: Stack(

                                children: [

                                  Container(

                                    width: 66,

                                    height: 66,

                                    decoration: BoxDecoration(

                                      color: const Color(0xFF1E293B),

                                      borderRadius: BorderRadius.circular(16),

                                      border: Border.all(

                                        color: isExpired

                                            ? const Color(0xFFEF4444)

                                            : const Color(0xFF14B8A6),

                                        width: 2.2,

                                      ),

                                    ),

                                    child: ClipRRect(

                                      borderRadius: BorderRadius.circular(14),

                                      child: fullPhotoUrl.isNotEmpty

                                          ? Image.network(

                                              fullPhotoUrl,

                                              fit: BoxFit.cover,

                                              loadingBuilder:

                                                  (ctx, child, loading) {

                                                if (loading == null)

                                                  return child;

                                                return const Center(

                                                  child: SizedBox(

                                                    width: 18,

                                                    height: 18,

                                                    child:

                                                        CircularProgressIndicator(

                                                      strokeWidth: 2,

                                                      color: Color(0xFF14B8A6),

                                                    ),

                                                  ),

                                                );

                                              },

                                              errorBuilder:

                                                  (ctx, error, stack) {

                                                return Center(

                                                  child: Text(

                                                    nama.isNotEmpty

                                                        ? nama[0].toUpperCase()

                                                        : '?',

                                                    style: const TextStyle(

                                                      fontSize: 26,

                                                      fontWeight:

                                                          FontWeight.w900,

                                                      color: Colors.white,

                                                    ),

                                                  ),

                                                );

                                              },

                                            )

                                          : Center(

                                              child: Text(

                                                nama.isNotEmpty

                                                    ? nama[0].toUpperCase()

                                                    : '?',

                                                style: const TextStyle(

                                                  fontSize: 26,

                                                  fontWeight: FontWeight.w900,

                                                  color: Colors.white,

                                                ),

                                              ),

                                            ),

                                    ),

                                  ),

                                  Positioned(

                                    bottom: 0,

                                    right: 0,

                                    child: Container(

                                      padding: const EdgeInsets.all(4),

                                      decoration: BoxDecoration(

                                        color: isExpired

                                            ? const Color(0xFFEF4444)

                                            : const Color(0xFF0D9488),

                                        shape: BoxShape.circle,

                                        border: Border.all(

                                            color: Colors.white, width: 1.5),

                                      ),

                                      child: const Icon(

                                        Icons.zoom_in_rounded,

                                        size: 11,

                                        color: Colors.white,

                                      ),

                                    ),

                                  ),

                                ],

                              ),

                            ),

                            const SizedBox(width: 14),

                            Expanded(

                              child: Column(

                                crossAxisAlignment: CrossAxisAlignment.start,

                                children: [

                                  Text(

                                    nama.toUpperCase(),

                                    style: const TextStyle(

                                      fontSize: 15,

                                      fontWeight: FontWeight.w900,

                                      color: Colors.white,

                                      letterSpacing: -0.2,

                                    ),

                                  ),

                                  const SizedBox(height: 3),

                                  Row(

                                    children: [

                                      Text(

                                        'NIK: $nik',

                                        style: const TextStyle(

                                          fontSize: 12,

                                          fontWeight: FontWeight.w800,

                                          color: Color(0xFF2DD4BF),

                                        ),

                                      ),

                                      const SizedBox(width: 6),

                                      const Text('•',

                                          style: TextStyle(

                                              color: Color(0xFF64748B))),

                                      const SizedBox(width: 6),

                                      Flexible(

                                        child: Text(

                                          departemen.toUpperCase(),

                                          overflow: TextOverflow.ellipsis,

                                          style: const TextStyle(

                                            fontSize: 11.5,

                                            fontWeight: FontWeight.w700,

                                            color: Color(0xFFCBD5E1),

                                          ),

                                        ),

                                      ),

                                    ],

                                  ),

                                  const SizedBox(height: 2),

                                  Text(

                                    jabatan.toUpperCase(),

                                    style: const TextStyle(

                                      fontSize: 12,

                                      fontWeight: FontWeight.w700,

                                      color: Color(0xFF94A3B8),

                                    ),

                                  ),

                                ],

                              ),

                            ),

                          ],

                        ),

                        const SizedBox(height: 10),

                        // Contact Strip

                        Container(

                          width: double.infinity,

                          padding: const EdgeInsets.symmetric(

                              horizontal: 10, vertical: 6),

                          decoration: BoxDecoration(

                            color: const Color(0xFF1E293B),

                            borderRadius: BorderRadius.circular(10),

                          ),

                          child: Row(

                            mainAxisAlignment: MainAxisAlignment.spaceBetween,

                            children: [

                              Row(

                                children: [

                                  const Icon(Icons.phone_android_rounded,

                                      size: 12, color: Color(0xFF2DD4BF)),

                                  const SizedBox(width: 5),

                                  Text(noHp,

                                      style: const TextStyle(

                                          fontSize: 11,

                                          color: Colors.white,

                                          fontWeight: FontWeight.w600)),

                                ],

                              ),

                              Row(

                                children: [

                                  const Icon(Icons.person_outline_rounded,

                                      size: 12, color: Color(0xFF2DD4BF)),

                                  const SizedBox(width: 4),

                                  Text(gender,

                                      style: const TextStyle(

                                          fontSize: 11,

                                          color: Colors.white,

                                          fontWeight: FontWeight.w600)),

                                ],

                              ),

                              Flexible(

                                child: Row(

                                  mainAxisSize: MainAxisSize.min,

                                  children: [

                                    const Icon(Icons.email_outlined,

                                        size: 12, color: Color(0xFF2DD4BF)),

                                    const SizedBox(width: 5),

                                    Flexible(

                                      child: Text(

                                        email,

                                        overflow: TextOverflow.ellipsis,

                                        style: const TextStyle(

                                            fontSize: 11,

                                            color: Colors.white,

                                            fontWeight: FontWeight.w600),

                                      ),

                                    ),

                                  ],

                                ),

                              ),

                            ],

                          ),

                        ),

                      ],

                    );

                  },

                ),

                const SizedBox(height: 14),



                // SIM & Examination Detail Box

                Container(

                  width: double.infinity,

                  padding: const EdgeInsets.all(12),

                  decoration: BoxDecoration(

                    color: const Color(0xFF1E293B),

                    borderRadius: BorderRadius.circular(14),

                    border: Border.all(color: const Color(0xFF334155)),

                  ),

                  child: Column(

                    children: [

                      // SIM Row

                      Row(

                        mainAxisAlignment: MainAxisAlignment.spaceBetween,

                        children: [

                          Row(

                            children: [

                              const Icon(Icons.credit_card_rounded,

                                  size: 16, color: Color(0xFF2DD4BF)),

                              const SizedBox(width: 6),

                              Text(

                                'SIM $jenisSim',

                                style: const TextStyle(

                                    fontSize: 13,

                                    fontWeight: FontWeight.w900,

                                    color: Colors.white),

                              ),

                              const SizedBox(width: 6),

                              Text(

                                '($nomorSim)',

                                style: const TextStyle(

                                    fontSize: 11.5,

                                    color: Color(0xFF94A3B8),

                                    fontWeight: FontWeight.w700),

                              ),

                            ],

                          ),

                          Container(

                            padding: const EdgeInsets.symmetric(

                                horizontal: 8, vertical: 3),

                            decoration: BoxDecoration(

                              color: wajibKacamata

                                  ? const Color(0xFFF59E0B)

                                      .withValues(alpha: .18)

                                  : const Color(0xFF10B981)

                                      .withValues(alpha: .18),

                              borderRadius: BorderRadius.circular(8),

                              border: Border.all(

                                color: wajibKacamata

                                    ? const Color(0xFFF59E0B)

                                    : const Color(0xFF10B981),

                                width: 1,

                              ),

                            ),

                            child: Row(

                              mainAxisSize: MainAxisSize.min,

                              children: [

                                Icon(

                                  wajibKacamata

                                      ? Icons.visibility_rounded

                                      : Icons.check_circle_outline_rounded,

                                  size: 11,

                                  color: wajibKacamata

                                      ? const Color(0xFFF59E0B)

                                      : const Color(0xFF10B981),

                                ),

                                const SizedBox(width: 4),

                                Text(

                                  wajibKacamata

                                      ? 'WAJIB KACAMATA'

                                      : 'BEBAS KACAMATA',

                                  style: TextStyle(

                                    fontSize: 9.5,

                                    fontWeight: FontWeight.w900,

                                    color: wajibKacamata

                                        ? const Color(0xFFF59E0B)

                                        : const Color(0xFF10B981),

                                  ),

                                ),

                              ],

                            ),

                          ),

                        ],

                      ),

                      const Divider(height: 16, color: Color(0xFF334155)),



                      // Validity & Scores Grid

                      Row(

                        children: [

                          Expanded(

                            child: _buildPermitDateItem(

                              label: 'Masa Berlaku SIMPER',

                              value: _formatDateOnly(

                                  masaBerlaku.isNotEmpty && masaBerlaku != '-'

                                      ? masaBerlaku

                                      : expiredDate),

                              icon: Icons.event_available_rounded,

                              iconColor: isExpired

                                  ? const Color(0xFFEF4444)

                                  : const Color(0xFF2DD4BF),

                              isHighlight: true,

                              highlightColor: isExpired

                                  ? const Color(0xFFEF4444)

                                  : const Color(0xFF2DD4BF),

                            ),

                          ),

                          Container(

                              width: 1,

                              height: 32,

                              color: const Color(0xFF334155)),

                          Expanded(

                            child: _buildPermitDateItem(

                              label: 'Masa Berlaku SIM',

                              value: _formatDateOnly(

                                  expiredDate.isNotEmpty && expiredDate != '-'

                                      ? expiredDate

                                      : masaBerlaku),

                              icon: Icons.verified_rounded,

                              iconColor: const Color(0xFF38BDF8),

                            ),

                          ),

                        ],

                      ),

                      const SizedBox(height: 10),

                      Row(

                        children: [

                          Expanded(

                            child: _buildPermitDateItem(

                              label: 'Nilai Ujian',

                              value:

                                  'Teori: $nilaiTeori • Praktek: $nilaiPraktek',

                              icon: Icons.fact_check_rounded,

                              iconColor: const Color(0xFFF59E0B),

                            ),

                          ),

                          Container(

                              width: 1,

                              height: 32,

                              color: const Color(0xFF334155)),

                          Expanded(

                            child: _buildPermitDateItem(

                              label: 'Jalur Hauling',

                              value: ketentuanHauling

                                  ? 'DIIJINKAN'

                                  : 'TIDAK DIIJINKAN',

                              icon: Icons.alt_route_rounded,

                              iconColor: ketentuanHauling

                                  ? const Color(0xFF10B981)

                                  : const Color(0xFF94A3B8),

                            ),

                          ),

                        ],

                      ),

                      const SizedBox(height: 10),

                      // Countdown strip

                      Container(

                        width: double.infinity,

                        padding: const EdgeInsets.symmetric(

                            horizontal: 10, vertical: 6),

                        decoration: BoxDecoration(

                          color: (isExpired

                                  ? const Color(0xFFEF4444)

                                  : (isWarning

                                      ? const Color(0xFFF59E0B)

                                      : const Color(0xFF0D9488)))

                              .withValues(alpha: .12),

                          borderRadius: BorderRadius.circular(8),

                          border: Border.all(

                            color: (isExpired

                                    ? const Color(0xFFEF4444)

                                    : (isWarning

                                        ? const Color(0xFFF59E0B)

                                        : const Color(0xFF0D9488)))

                                .withValues(alpha: .3),

                          ),

                        ),

                        child: Row(

                          mainAxisAlignment: MainAxisAlignment.spaceBetween,

                          children: [

                            Row(

                              children: [

                                Icon(

                                  isExpired

                                      ? Icons.cancel_outlined

                                      : (isWarning

                                          ? Icons.notification_important_rounded

                                          : Icons.timer_outlined),

                                  size: 13,

                                  color: isExpired

                                      ? const Color(0xFFEF4444)

                                      : (isWarning

                                          ? const Color(0xFFFBBF24)

                                          : const Color(0xFF2DD4BF)),

                                ),

                                const SizedBox(width: 6),

                                Text(

                                  isExpired

                                      ? 'Status SIMPER: Kadaluarsa'

                                      : (isWarning

                                          ? 'Sisa Masa Aktif: $daysLeft hari (Segera Habis)'

                                          : 'Sisa Masa Aktif: $daysLeft hari'),

                                  style: TextStyle(

                                    fontSize: 11,

                                    fontWeight: FontWeight.w800,

                                    color: isExpired

                                        ? const Color(0xFFEF4444)

                                        : (isWarning

                                            ? const Color(0xFFFBBF24)

                                            : const Color(0xFF2DD4BF)),

                                  ),

                                ),

                              ],

                            ),

                            Text(

                              'Status: $status',

                              style: const TextStyle(

                                  fontSize: 10.5,

                                  color: Color(0xFF94A3B8),

                                  fontWeight: FontWeight.w700),

                            ),

                          ],

                        ),

                      ),

                    ],

                  ),

                ),

                const SizedBox(height: 16),



                // DAFTAR UNIT & KEWENANGAN OPERASI (tb_simper_unit)

                Row(

                  mainAxisAlignment: MainAxisAlignment.spaceBetween,

                  children: [

                    Row(

                      children: [

                        const Icon(Icons.commute_rounded,

                            size: 15, color: Color(0xFF2DD4BF)),

                        const SizedBox(width: 6),

                        Text(

                          'KEWENANGAN OPERASI UNIT (${units.length})',

                          style: const TextStyle(

                            fontSize: 11,

                            fontWeight: FontWeight.w900,

                            letterSpacing: 0.8,

                            color: Color(0xFF2DD4BF),

                          ),

                        ),

                      ],

                    ),

                  ],

                ),

                const SizedBox(height: 8),



                if (units.isEmpty)

                  Container(

                    width: double.infinity,

                    padding: const EdgeInsets.all(12),

                    decoration: BoxDecoration(

                      color: const Color(0xFF1E293B),

                      borderRadius: BorderRadius.circular(12),

                      border: Border.all(color: const Color(0xFF334155)),

                    ),

                    child: const Text(

                      'Tidak ada unit kendaraan / alat berat yang terdaftar pada SIMPER ini.',

                      textAlign: TextAlign.center,

                      style: TextStyle(

                          fontSize: 11.5,

                          color: Color(0xFF94A3B8),

                          fontWeight: FontWeight.w600),

                    ),

                  )

                else

                  Column(

                    children: units.map((u) {

                      final unitName = (u['kendaraan']?.toString() ?? '-')

                          .toUpperCase()

                          .trim();

                      final kewenangan = (u['kewenangan']?.toString() ?? 'FULL')

                          .toUpperCase()

                          .trim();

                      final classification =

                          (u['equipment_classification']?.toString() ??

                                  u['equipment_type']?.toString() ??

                                  'UNIT')

                              .toUpperCase()

                              .trim();

                      final jamMin = u['jam_min'] ?? 0;

                      final jamAktual = u['jam_aktual'] ?? 0;



                      // Authority Badge Styling

                      Color badgeBg;

                      Color badgeBorder;

                      Color badgeText;

                      if (kewenangan == 'RESTRICTED') {

                        badgeBg = const Color(0xFF78350F).withValues(alpha: .5);

                        badgeBorder = const Color(0xFFF59E0B);

                        badgeText = const Color(0xFFFDE68A);

                      } else if (kewenangan == 'PROBATION') {

                        badgeBg = const Color(0xFF1E3A8A).withValues(alpha: .5);

                        badgeBorder = const Color(0xFF38BDF8);

                        badgeText = const Color(0xFFBAE6FD);

                      } else {

                        badgeBg = const Color(0xFF065F46).withValues(alpha: .5);

                        badgeBorder = const Color(0xFF10B981);

                        badgeText = const Color(0xFFA7F3D0);

                      }



                      // Unit Icon

                      IconData unitIcon = Icons.directions_car_rounded;

                      Color iconColor = const Color(0xFF2DD4BF);

                      final isHe = classification.contains('HEAVY') ||

                          unitName.contains('DOZER') ||

                          unitName.contains('EXCAVATOR') ||

                          unitName.contains('CRANE') ||

                          unitName.contains('LOADER') ||

                          unitName.contains('GRADER') ||

                          unitName.contains('TRUCK');

                      if (isHe) {

                        unitIcon = Icons.construction_rounded;

                        iconColor = const Color(0xFFF59E0B);

                      }



                      return Container(

                        margin: const EdgeInsets.only(bottom: 8),

                        padding: const EdgeInsets.symmetric(

                            horizontal: 12, vertical: 10),

                        decoration: BoxDecoration(

                          color: const Color(0xFF1E293B),

                          borderRadius: BorderRadius.circular(12),

                          border: Border.all(color: const Color(0xFF334155)),

                        ),

                        child: Row(

                          children: [

                            Container(

                              width: 38,

                              height: 38,

                              decoration: BoxDecoration(

                                color: iconColor.withValues(alpha: .14),

                                borderRadius: BorderRadius.circular(10),

                                border: Border.all(

                                    color: iconColor.withValues(alpha: .3)),

                              ),

                              child: Icon(unitIcon, size: 20, color: iconColor),

                            ),

                            const SizedBox(width: 12),

                            Expanded(

                              child: Column(

                                crossAxisAlignment: CrossAxisAlignment.start,

                                children: [

                                  Text(

                                    unitName,

                                    style: const TextStyle(

                                      fontSize: 13,

                                      fontWeight: FontWeight.w900,

                                      color: Colors.white,

                                    ),

                                  ),

                                  const SizedBox(height: 2),

                                  Text(

                                    '$classification • Min: $jamMin Jam | Aktual: $jamAktual Jam',

                                    style: const TextStyle(

                                      fontSize: 10.5,

                                      fontWeight: FontWeight.w600,

                                      color: Color(0xFF94A3B8),

                                    ),

                                  ),

                                ],

                              ),

                            ),

                            const SizedBox(width: 8),

                            Container(

                              padding: const EdgeInsets.symmetric(

                                  horizontal: 9, vertical: 4),

                              decoration: BoxDecoration(

                                color: badgeBg,

                                borderRadius: BorderRadius.circular(8),

                                border:

                                    Border.all(color: badgeBorder, width: 1.2),

                              ),

                              child: Text(

                                kewenangan,

                                style: TextStyle(

                                  fontSize: 10.5,

                                  fontWeight: FontWeight.w900,

                                  letterSpacing: 0.5,

                                  color: badgeText,

                                ),

                              ),

                            ),

                          ],

                        ),

                      );

                    }).toList(),

                  ),

              ],

            ),

          ),

        ],

      ),

    );

  }



  Widget _buildCleanCredentialCard({

    required Map<String, dynamic> data,

    required String credentialType,

    required String credentialNumber,

    required String name,

    required String nik,

    required String company,

    required String department,

    required String position,

    required String issuedDate,

    required String validUntil,

    required String status,

    required int daysLeft,

    required bool isExpired,

    required bool isWarning,

    required List<String> zones,

    required List<Map<String, dynamic>> units,

    String? extraLabel,

  }) {

    final Color stateColor = isExpired

        ? const Color(0xFFDC2626)

        : (isWarning ? const Color(0xFFD97706) : const Color(0xFF059669));

    final Color stateBackground = isExpired

        ? const Color(0xFFFEF2F2)

        : (isWarning ? const Color(0xFFFFFBEB) : const Color(0xFFECFDF5));

    final photoUrl = (data['photo_url'] ?? data['foto'] ?? '').toString();
    final violationCount6m = int.tryParse('${data['violation_count_6m'] ?? 0}') ?? 0;

    final isLocalPhoto = photoUrl.isNotEmpty && File(photoUrl).existsSync();

    final fullPhotoUrl = isLocalPhoto

        ? photoUrl

        : photoUrl.startsWith('http')

            ? photoUrl

            : photoUrl.isNotEmpty

                ? '${_api.baseUrl}$photoUrl'

                : '';

    final phone = data['no_hp']?.toString() ?? '';

    final email = data['email']?.toString() ?? '';



    Widget infoCell(String label, String value, IconData icon,

        {Color? valueColor}) {

      return Expanded(

        child: Padding(

          padding: const EdgeInsets.symmetric(horizontal: 4),

          child: Column(

            crossAxisAlignment: CrossAxisAlignment.start,

            children: [

              Row(children: [

                Icon(icon, size: 14, color: const Color(0xFF64748B)),

                const SizedBox(width: 5),

                Expanded(

                  child: Text(label,

                      overflow: TextOverflow.ellipsis,

                      style: const TextStyle(

                          fontSize: 10,

                          color: Color(0xFF64748B),

                          fontWeight: FontWeight.w600)),

                ),

              ]),

              const SizedBox(height: 5),

              Text(value,

                  maxLines: 2,

                  overflow: TextOverflow.ellipsis,

                  style: TextStyle(

                      fontSize: 12,

                      color: valueColor ?? const Color(0xFF0F172A),

                      fontWeight: FontWeight.w800)),

            ],

          ),

        ),

      );

    }



    return Container(

      width: double.infinity,

      decoration: BoxDecoration(

        color: Colors.white,

        borderRadius: BorderRadius.circular(20),

        border: Border.all(color: const Color(0xFFE2E8F0)),

        boxShadow: const [

          BoxShadow(

              color: Color(0x140F172A), blurRadius: 18, offset: Offset(0, 6)),

        ],

      ),

      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

        Container(

          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),

          decoration: BoxDecoration(

            color: stateBackground,

            borderRadius: const BorderRadius.vertical(top: Radius.circular(19)),

            border: Border(

                bottom: BorderSide(color: stateColor.withValues(alpha: .18))),

          ),

          child: Row(children: [

            Container(

              width: 34,

              height: 34,

              decoration: BoxDecoration(

                  color: stateColor.withValues(alpha: .12),

                  shape: BoxShape.circle),

              child: Icon(

                  isExpired

                      ? Icons.error_outline_rounded

                      : Icons.verified_user_outlined,

                  color: stateColor,

                  size: 19),

            ),

            const SizedBox(width: 10),

            Expanded(

              child: Text(

                  company.isEmpty || company == '-'

                      ? 'PT INDEXIM COALINDO'

                      : company,

                  maxLines: 1,

                  overflow: TextOverflow.ellipsis,

                  style: const TextStyle(

                      fontSize: 12,

                      color: Color(0xFF0F172A),

                      fontWeight: FontWeight.w800)),

            ),

            const SizedBox(width: 8),

            Container(

              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),

              decoration: BoxDecoration(

                  color: Colors.white,

                  borderRadius: BorderRadius.circular(20),

                  border: Border.all(color: stateColor.withValues(alpha: .35))),

              child: Text(

                  isExpired

                      ? 'TIDAK AKTIF'

                      : (isWarning ? 'SEGERA HABIS' : 'AKTIF'),

                  style: TextStyle(

                      fontSize: 9.5,

                      color: stateColor,

                      fontWeight: FontWeight.w900)),

            ),

          ]),

        ),

        Padding(

          padding: const EdgeInsets.all(16),

          child:

              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

            Row(children: [

              const Icon(Icons.badge_outlined,

                  size: 18, color: Color(0xFF2563EB)),

              const SizedBox(width: 7),

              Expanded(

                  child: Text(

                      credentialNumber.isEmpty || credentialNumber == '-'

                          ? 'NOMOR BELUM TERDATA'

                          : credentialNumber,

                      overflow: TextOverflow.ellipsis,

                      style: const TextStyle(

                          fontSize: 15,

                          color: Color(0xFF0F172A),

                          fontWeight: FontWeight.w900))),

              Container(

                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),

                decoration: BoxDecoration(

                    color: const Color(0xFFEFF6FF),

                    borderRadius: BorderRadius.circular(7)),

                child: Text(credentialType,

                    style: const TextStyle(

                        fontSize: 9.5,

                        color: Color(0xFF2563EB),

                        fontWeight: FontWeight.w900)),

              ),

            ]),

            const SizedBox(height: 16),

            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [

              GestureDetector(

                onTap: () => _showPhotoPreviewDialog(

                    context: context,

                    photoUrl: fullPhotoUrl,

                    name: name,

                    nik: nik,

                    company: company,

                    job: position),

                child: Container(

                  width: 64,

                  height: 64,

                  decoration: BoxDecoration(

                      color: const Color(0xFFEFF6FF),

                      borderRadius: BorderRadius.circular(16),

                      border: Border.all(color: const Color(0xFFBFDBFE))),

                  child: ClipRRect(

                    borderRadius: BorderRadius.circular(15),

                    child: fullPhotoUrl.isNotEmpty

                        ? (isLocalPhoto

                            ? Image.file(File(fullPhotoUrl), fit: BoxFit.cover)

                            : Image.network(fullPhotoUrl,

                                fit: BoxFit.cover,

                                errorBuilder: (_, __, ___) => Center(

                                    child: Text(

                                        name.isNotEmpty

                                            ? name[0].toUpperCase()

                                            : '?',

                                        style: const TextStyle(

                                            fontSize: 24,

                                            color: Color(0xFF2563EB),

                                            fontWeight: FontWeight.w800)))))

                        : Center(

                            child: Text(

                                name.isNotEmpty ? name[0].toUpperCase() : '?',

                                style: const TextStyle(

                                    fontSize: 24,

                                    color: Color(0xFF2563EB),

                                    fontWeight: FontWeight.w800))),

                  ),

                ),

              ),

              const SizedBox(width: 12),

              Expanded(

                  child: Column(

                      crossAxisAlignment: CrossAxisAlignment.start,

                      children: [

                    Text(

                        name.isEmpty || name == '-'

                            ? 'Nama tidak tersedia'

                            : name,

                        maxLines: 2,

                        overflow: TextOverflow.ellipsis,

                        style: const TextStyle(

                            fontSize: 17,

                            color: Color(0xFF0F172A),

                            fontWeight: FontWeight.w900)),

                    const SizedBox(height: 3),

                    Text('NIK: $nik',

                        overflow: TextOverflow.ellipsis,

                        style: const TextStyle(

                            fontSize: 12,

                            color: Color(0xFF2563EB),

                            fontWeight: FontWeight.w800)),

                    if (department.isNotEmpty && department != '-')

                      Text(department,

                          maxLines: 1,

                          overflow: TextOverflow.ellipsis,

                          style: const TextStyle(

                              fontSize: 11.5,

                              color: Color(0xFF64748B),

                              fontWeight: FontWeight.w600)),

                    if (position.isNotEmpty && position != '-')

                      Text(position,

                          maxLines: 1,

                          overflow: TextOverflow.ellipsis,

                          style: const TextStyle(

                              fontSize: 11.5,

                              color: Color(0xFF475569),

                              fontWeight: FontWeight.w700)),

                    if (violationCount6m > 0) ...[
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 2,
                        runSpacing: 2,
                        children: List.generate(
                          violationCount6m,
                          (_) => const Icon(
                            Icons.star_rounded,
                            size: 16,
                            color: Color(0xFFF59E0B),
                          ),
                        ),
                      ),
                    ],

                  ])),

            ]),

            if (phone.isNotEmpty || email.isNotEmpty) ...[

              const SizedBox(height: 14),

              Container(

                width: double.infinity,

                padding:

                    const EdgeInsets.symmetric(horizontal: 11, vertical: 9),

                decoration: BoxDecoration(

                    color: const Color(0xFFF8FAFC),

                    borderRadius: BorderRadius.circular(11),

                    border: Border.all(color: const Color(0xFFE2E8F0))),

                child: Wrap(spacing: 14, runSpacing: 5, children: [

                  if (phone.isNotEmpty && phone != '-')

                    _cleanContact(Icons.phone_iphone_rounded, phone),

                  if (email.isNotEmpty && email != '-')

                    _cleanContact(Icons.mail_outline_rounded, email),

                ]),

              ),

            ],

            const SizedBox(height: 14),

            Container(

              width: double.infinity,

              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),

              decoration: BoxDecoration(

                  color: const Color(0xFFF8FAFC),

                  borderRadius: BorderRadius.circular(13),

                  border: Border.all(color: const Color(0xFFE2E8F0))),

              child: Row(children: [

                infoCell('Tanggal terbit', _formatDateOnly(issuedDate),

                    Icons.event_outlined),

                Container(width: 1, height: 42, color: const Color(0xFFE2E8F0)),

                infoCell('Berlaku hingga', _formatDateOnly(validUntil),

                    Icons.verified_outlined,

                    valueColor: stateColor),

              ]),

            ),

            const SizedBox(height: 10),

            Container(

              width: double.infinity,

              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),

              decoration: BoxDecoration(

                  color: stateBackground,

                  borderRadius: BorderRadius.circular(10)),

              child: Row(children: [

                Icon(isExpired ? Icons.error_outline : Icons.schedule_outlined,

                    size: 16, color: stateColor),

                const SizedBox(width: 7),

                Expanded(

                    child: Text(

                        isExpired

                            ? 'Dokumen sudah kedaluwarsa'

                            : (isWarning

                                ? 'Masa berlaku akan segera berakhir'

                                : 'Sisa masa aktif: $daysLeft hari'),

                        style: TextStyle(

                            fontSize: 11.5,

                            color: stateColor,

                            fontWeight: FontWeight.w800))),

                Text(status.toUpperCase(),

                    style: const TextStyle(

                        fontSize: 10,

                        color: Color(0xFF64748B),

                        fontWeight: FontWeight.w700)),

              ]),

            ),

            if (extraLabel != null) ...[

              const SizedBox(height: 12),

              _cleanSection(

                  label: extraLabel,

                  icon: Icons.fact_check_outlined,

                  color: const Color(0xFF2563EB)),

            ],

            if (units.isNotEmpty) ...[

              const SizedBox(height: 16),

              const Text('Unit yang diizinkan',

                  style: TextStyle(

                      fontSize: 13,

                      color: Color(0xFF0F172A),

                      fontWeight: FontWeight.w900)),

              const SizedBox(height: 8),

              ...units.map((unit) => _cleanUnitTile(unit)),

            ],

            if (zones.isNotEmpty) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Akses Area Operasional',
                      style: TextStyle(
                        fontSize: 13,
                        color: Color(0xFF0F172A),
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Text(
                      '${zones.length} Zona',
                      style: const TextStyle(
                        fontSize: 10,
                        color: Color(0xFF475569),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: zones.map((zone) {
                    final style = _zoneStyleFor(zone);
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: style.bg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: style.border, width: style.tag != null ? 1.3 : 1.0),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(style.icon, size: 14, color: style.text),
                          const SizedBox(width: 5),
                          Text(
                            zone,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: style.text,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (style.tag != null) ...[
                            const SizedBox(width: 5),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: style.text.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                style.tag!,
                                style: TextStyle(
                                  fontSize: 8.5,
                                  color: style.text,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.3,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.only(top: 12),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: Material(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(13),
                child: InkWell(
                  borderRadius: BorderRadius.circular(13),
                  onTap: () => _sharePermitPdf(
                    company: company,
                    credentialNumber: credentialNumber,
                    name: name,
                    nik: nik,
                    department: department,
                    position: position,
                    phone: phone,
                    email: email,
                    status: status,
                    issuedDate: issuedDate,
                    validUntil: validUntil,
                    daysLeft: daysLeft,
                    isExpired: isExpired,
                    zones: zones,
                    units: units,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEE2E2),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.picture_as_pdf_rounded,
                            size: 18,
                            color: Color(0xFFDC2626),
                          ),
                        ),
                        const SizedBox(width: 11),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Dokumen Verifikasi (PDF)',
                                style: TextStyle(
                                  fontSize: 12.2,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              SizedBox(height: 1),
                              Text(
                                'Ekspor & bagikan ke aplikasi lain',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: Color(0xFF64748B),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F172A),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.share_outlined, size: 17, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          ]),

        ),

      ]),

    );

  }

  ({Color bg, Color border, Color text, IconData icon, String? tag}) _zoneStyleFor(String zone) {
    final z = zone.toLowerCase();
    if (z.contains('handak') || z.contains('gudang') || z.contains('explosive') || z.contains('magazin')) {
      return (
        bg: const Color(0xFFFEF2F2),
        border: const Color(0xFFFCA5A5),
        text: const Color(0xFFB91C1C),
        icon: Icons.warning_amber_rounded,
        tag: 'KHUSUS',
      );
    }
    if (z.contains('peledak') || z.contains('blast')) {
      return (
        bg: const Color(0xFFFFFBEB),
        border: const Color(0xFFFCD34D),
        text: const Color(0xFFB45309),
        icon: Icons.crisis_alert_rounded,
        tag: 'TERBATAS',
      );
    }
    if (z.contains('quar')) {
      return (
        bg: const Color(0xFFFAF5FF),
        border: const Color(0xFFD8B4FE),
        text: const Color(0xFF7E22CE),
        icon: Icons.terrain_rounded,
        tag: 'QUARRY',
      );
    }
    if (z.contains('pit') || z.contains('tambang')) {
      return (
        bg: const Color(0xFFF0F9FF),
        border: const Color(0xFF7DD3FC),
        text: const Color(0xFF0369A1),
        icon: Icons.landscape_rounded,
        tag: null,
      );
    }
    if (z.contains('port') || z.contains('jetty')) {
      return (
        bg: const Color(0xFFF0FDFA),
        border: const Color(0xFF5EEAD4),
        text: const Color(0xFF0F766E),
        icon: Icons.anchor_rounded,
        tag: null,
      );
    }
    if (z.contains('cpp') || z.contains('plant') || z.contains('crush')) {
      return (
        bg: const Color(0xFFEEF2FF),
        border: const Color(0xFFA5B4FC),
        text: const Color(0xFF4338CA),
        icon: Icons.factory_rounded,
        tag: null,
      );
    }
    return (
      bg: const Color(0xFFECFDF5),
      border: const Color(0xFFA7F3D0),
      text: const Color(0xFF047857),
      icon: Icons.verified_user_outlined,
      tag: null,
    );
  }

  Future<void> _sharePermitPdf({
    required String company,
    required String credentialNumber,
    required String name,
    required String nik,
    required String department,
    required String position,
    required String phone,
    required String email,
    required String status,
    required String issuedDate,
    required String validUntil,
    required int daysLeft,
    required bool isExpired,
    required List<String> zones,
    required List<dynamic> units,
  }) async {
    try {
      final doc = pw.Document();
      final now = DateTime.now();
      final checker = PreferenceService.getProfile();
      final checkerName = checker?.namaLengkap ?? 'Petugas Lapangan';
      final checkerNik = checker?.noNik ?? '-';
      final compLabel = company.isEmpty || company == '-' ? 'PT INDEXIM COALINDO' : company;

      pw.MemoryImage? indeximLogo;
      pw.MemoryImage? mbsLogo;
      try {
        indeximLogo = pw.MemoryImage(
          (await rootBundle.load('assets/images/logo_indexim_pdf.png')).buffer.asUint8List(),
        );
      } catch (_) {}
      try {
        mbsLogo = pw.MemoryImage(
          (await rootBundle.load('assets/images/logo_mbs_pdf.png')).buffer.asUint8List(),
        );
      } catch (_) {}

      PdfColor pdfBgFor(String zone) {
        final z = zone.toLowerCase();
        if (z.contains('handak') || z.contains('gudang') || z.contains('explosive') || z.contains('magazin')) {
          return PdfColor.fromHex('#FEE2E2');
        }
        if (z.contains('peledak') || z.contains('blast')) return PdfColor.fromHex('#FEF3C7');
        if (z.contains('quar')) return PdfColor.fromHex('#F3E8FF');
        if (z.contains('pit') || z.contains('tambang')) return PdfColor.fromHex('#E0F2FE');
        if (z.contains('port') || z.contains('jetty')) return PdfColor.fromHex('#CCFBF1');
        if (z.contains('cpp') || z.contains('plant') || z.contains('crush')) return PdfColor.fromHex('#E0E7FF');
        return PdfColor.fromHex('#ECFDF5');
      }

      PdfColor pdfTextFor(String zone) {
        final z = zone.toLowerCase();
        if (z.contains('handak') || z.contains('gudang') || z.contains('explosive') || z.contains('magazin')) {
          return PdfColor.fromHex('#B91C1C');
        }
        if (z.contains('peledak') || z.contains('blast')) return PdfColor.fromHex('#B45309');
        if (z.contains('quar')) return PdfColor.fromHex('#7E22CE');
        if (z.contains('pit') || z.contains('tambang')) return PdfColor.fromHex('#0369A1');
        if (z.contains('port') || z.contains('jetty')) return PdfColor.fromHex('#0F766E');
        if (z.contains('cpp') || z.contains('plant') || z.contains('crush')) return PdfColor.fromHex('#4338CA');
        return PdfColor.fromHex('#047857');
      }

      final rows = <List<String>>[
        ['Perusahaan', compLabel],
        ['Nomor Dokumen', credentialNumber.isEmpty ? '-' : credentialNumber],
        ['Nama Lengkap', name.isEmpty ? '-' : name],
        ['NIK', nik],
        ['Departemen', department.isEmpty ? '-' : department],
        ['Jabatan', position.isEmpty ? '-' : position],
        if (phone.isNotEmpty && phone != '-') ['No. Telepon', phone],
        if (email.isNotEmpty && email != '-') ['Email', email],
        ['Tanggal Terbit', _formatDateOnly(issuedDate)],
        ['Berlaku Hingga', _formatDateOnly(validUntil)],
        ['Status Dokumen', isExpired ? 'TIDAK AKTIF' : 'AKTIF ($daysLeft hari tersisa) - ${status.toUpperCase()}'],
      ];

      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(28),
          build: (ctx) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.all(14),
                decoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('#0F172A'),
                  borderRadius: pw.BorderRadius.circular(10),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Row(
                      children: [
                        if (indeximLogo != null) ...[
                          pw.Image(indeximLogo, height: 28),
                          pw.SizedBox(width: 10),
                        ],
                        pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text(
                              'HASIL VERIFIKASI MINE PERMIT / SIMPER',
                              style: pw.TextStyle(
                                color: PdfColors.white,
                                fontSize: 13,
                                fontWeight: pw.FontWeight.bold,
                              ),
                            ),
                            pw.SizedBox(height: 2),
                            pw.Text(
                              'Indexsafe Evolution • PT Indexim Coalindo',
                              style: pw.TextStyle(color: PdfColor.fromHex('#94A3B8'), fontSize: 9),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (mbsLogo != null) pw.Image(mbsLogo, height: 26),
                  ],
                ),
              ),
              pw.SizedBox(height: 12),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: pw.BoxDecoration(
                  color: isExpired ? PdfColor.fromHex('#FEE2E2') : PdfColor.fromHex('#ECFDF5'),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Text(
                  isExpired ? 'STATUS: TIDAK AKTIF / KEDALUWARSA' : 'STATUS: TERVERIFIKASI AKTIF',
                  style: pw.TextStyle(
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                    color: isExpired ? PdfColor.fromHex('#B91C1C') : PdfColor.fromHex('#047857'),
                  ),
                ),
              ),
              pw.SizedBox(height: 12),
              pw.Table(
                border: pw.TableBorder.all(color: PdfColor.fromHex('#E2E8F0'), width: 0.7),
                columnWidths: {
                  0: const pw.FlexColumnWidth(2),
                  1: const pw.FlexColumnWidth(3.5),
                },
                children: rows
                    .map(
                      (r) => pw.TableRow(
                        children: [
                          pw.Container(
                            padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                            color: PdfColor.fromHex('#F8FAFC'),
                            child: pw.Text(r[0], style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
                          ),
                          pw.Container(
                            padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                            child: pw.Text(r[1], style: const pw.TextStyle(fontSize: 9.5)),
                          ),
                        ],
                      ),
                    )
                    .toList(),
              ),
              if (zones.isNotEmpty) ...[
                pw.SizedBox(height: 14),
                pw.Text(
                  'Akses Area Operasional (${zones.length} Zona)',
                  style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
                ),
                pw.SizedBox(height: 6),
                pw.Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: zones
                      .map(
                        (z) => pw.Container(
                          padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                          decoration: pw.BoxDecoration(
                            color: pdfBgFor(z),
                            borderRadius: pw.BorderRadius.circular(5),
                            border: pw.Border.all(color: pdfTextFor(z), width: 0.7),
                          ),
                          child: pw.Text(
                            z,
                            style: pw.TextStyle(
                              fontSize: 9.5,
                              fontWeight: pw.FontWeight.bold,
                              color: pdfTextFor(z),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
              if (units.isNotEmpty) ...[
                pw.SizedBox(height: 14),
                pw.Text(
                  'Unit yang Diizinkan (${units.length})',
                  style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
                ),
                pw.SizedBox(height: 6),
                ...units.take(12).map(
                      (u) => pw.Padding(
                        padding: const pw.EdgeInsets.only(bottom: 3),
                        child: pw.Text('• ${u.toString()}', style: const pw.TextStyle(fontSize: 9.5)),
                      ),
                    ),
              ],
              pw.Spacer(),
              pw.Divider(color: PdfColor.fromHex('#CBD5E1')),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'Dicek oleh: $checkerName ($checkerNik)',
                    style: pw.TextStyle(fontSize: 8.5, color: PdfColor.fromHex('#475569')),
                  ),
                  pw.Text(
                    'Waktu Verifikasi: ${DateFormat('dd MMM yyyy HH:mm').format(now)} WITA',
                    style: pw.TextStyle(fontSize: 8.5, color: PdfColor.fromHex('#475569')),
                  ),
                ],
              ),
            ],
          ),
        ),
      );

      final safeNik = nik.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
      final filename = 'Verifikasi_Permit_${safeNik}_${DateFormat('yyyyMMdd_HHmm').format(now)}.pdf';
      await Printing.sharePdf(bytes: await doc.save(), filename: filename);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal membuat PDF: $e')),
      );
    }
  }

  String _resolveGateMediaUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final base = _api.baseUrl.endsWith('/')
        ? _api.baseUrl.substring(0, _api.baseUrl.length - 1)
        : _api.baseUrl;
    return trimmed.startsWith('/') ? '$base$trimmed' : '$base/$trimmed';
  }

  String _formatGateDateTime(dynamic raw) {
    final s = (raw ?? '').toString().trim();
    if (s.isEmpty) return '-';
    final dt = DateTime.tryParse(s);
    if (dt != null) {
      return DateFormat('dd MMM yyyy, HH:mm').format(dt.toLocal());
    }
    return s.replaceFirst('T', ' ').split('.').first;
  }

  Future<List<pw.MemoryImage>> _fetchGatePdfImages(List<String> urls, {int maxCount = 10}) async {
    final result = <pw.MemoryImage>[];
    for (final raw in urls.take(maxCount)) {
      final url = _resolveGateMediaUrl(raw);
      if (url.isEmpty) continue;
      try {
        final resp = await _api.dio.get<List<int>>(
          url,
          options: Options(
            responseType: ResponseType.bytes,
            receiveTimeout: const Duration(seconds: 8),
            sendTimeout: const Duration(seconds: 8),
          ),
        );
        if (resp.data != null && resp.data!.isNotEmpty) {
          result.add(pw.MemoryImage(Uint8List.fromList(resp.data!)));
        }
      } catch (_) {}
    }
    return result;
  }

  Future<void> _shareGateMovementReportPdf(
    List<Map<String, dynamic>> rows, {
    String periodLabel = 'Semua Waktu',
    bool onlyDeviation = false,
  }) async {
    try {
      final doc = pw.Document();
      final now = DateTime.now();
      final checker = PreferenceService.getProfile();
      final checkerName = checker?.namaLengkap ?? 'Petugas Security';
      final checkerNik = checker?.noNik ?? '-';
      final devCount = rows.where((r) => r['is_deviation'] == true).length;
      final inCount = rows
          .where((r) => (r['direction'] ?? 'MASUK').toString().toUpperCase() == 'MASUK')
          .length;
      final outCount = rows
          .where((r) => (r['direction'] ?? '').toString().toUpperCase() == 'KELUAR')
          .length;

      pw.MemoryImage? indeximLogo;
      try {
        indeximLogo = pw.MemoryImage(
          (await rootBundle.load('assets/images/logo_indexim_pdf.png')).buffer.asUint8List(),
        );
      } catch (_) {}

      // Unduh lampiran foto untuk setiap baris yang memiliki dokumentasi (maks 4 foto/baris, maks 24 total)
      final photoAttachments = <Map<String, dynamic>>[];
      int totalFetchedPhotos = 0;
      for (final r in rows) {
        if (totalFetchedPhotos >= 24) break;
        final rawPhotos = (r['photo_urls'] is List)
            ? (r['photo_urls'] as List).map((e) => e.toString()).where((u) => u.trim().isNotEmpty).toList()
            : <String>[];
        if (rawPhotos.isEmpty) continue;
        final remaining = 24 - totalFetchedPhotos;
        final allowCount = remaining < 4 ? remaining : 4;
        final imgs = await _fetchGatePdfImages(rawPhotos, maxCount: allowCount);
        if (imgs.isNotEmpty) {
          totalFetchedPhotos += imgs.length;
          photoAttachments.add({
            'row': r,
            'images': imgs,
          });
        }
      }

      pw.Widget kpiPdfCard(String label, String value, String hexColor, String hexBg) {
        return pw.Expanded(
          child: pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: pw.BoxDecoration(
              color: PdfColor.fromHex(hexBg),
              borderRadius: pw.BorderRadius.circular(6),
              border: pw.Border.all(color: PdfColor.fromHex(hexColor), width: 0.6),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  label,
                  style: pw.TextStyle(fontSize: 7.5, color: PdfColor.fromHex('#475569'), fontWeight: pw.FontWeight.bold),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  value,
                  style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex(hexColor)),
                ),
              ],
            ),
          ),
        );
      }

      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4.landscape,
          margin: const pw.EdgeInsets.fromLTRB(24, 22, 24, 24),
          footer: (ctx) => pw.Container(
            margin: const pw.EdgeInsets.only(top: 8),
            padding: const pw.EdgeInsets.only(top: 6),
            decoration: pw.BoxDecoration(
              border: pw.Border(top: pw.BorderSide(color: PdfColor.fromHex('#E2E8F0'), width: 0.6)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'PT Indexim Coalindo • Indexsafe Evolution Gate Control',
                  style: pw.TextStyle(fontSize: 7.5, color: PdfColor.fromHex('#64748B')),
                ),
                pw.Text(
                  'Halaman ${ctx.pageNumber} dari ${ctx.pagesCount}',
                  style: pw.TextStyle(fontSize: 7.5, color: PdfColor.fromHex('#64748B'), fontWeight: pw.FontWeight.bold),
                ),
              ],
            ),
          ),
          build: (ctx) => [
            // Kop Resmi Perusahaan
            pw.Container(
              padding: const pw.EdgeInsets.all(14),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#0F172A'),
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Row(
                    children: [
                      if (indeximLogo != null) ...[
                        pw.Container(
                          padding: const pw.EdgeInsets.all(4),
                          decoration: pw.BoxDecoration(
                            color: PdfColors.white,
                            borderRadius: pw.BorderRadius.circular(6),
                          ),
                          child: pw.Image(indeximLogo, height: 28),
                        ),
                        pw.SizedBox(width: 12),
                      ],
                      pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            'PT INDEXIM COALINDO — SECURITY & GATE CONTROL',
                            style: pw.TextStyle(color: PdfColor.fromHex('#5EEAD4'), fontSize: 8, fontWeight: pw.FontWeight.bold),
                          ),
                          pw.SizedBox(height: 2),
                          pw.Text(
                            'LAPORAN REKAPITULASI CEK KELUAR MASUK GERBANG',
                            style: pw.TextStyle(color: PdfColors.white, fontSize: 12.5, fontWeight: pw.FontWeight.bold),
                          ),
                          pw.SizedBox(height: 2),
                          pw.Text(
                            'Periode: $periodLabel${onlyDeviation ? " • Filter: Hanya Deviasi Temuan" : ""}  |  Dicetak: $checkerName ($checkerNik) • ${DateFormat('dd MMM yyyy HH:mm').format(now)} WITA',
                            style: pw.TextStyle(color: PdfColor.fromHex('#CBD5E1'), fontSize: 8),
                          ),
                        ],
                      ),
                    ],
                  ),
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: pw.BoxDecoration(
                      color: devCount > 0 ? PdfColor.fromHex('#DC2626') : PdfColor.fromHex('#059669'),
                      borderRadius: pw.BorderRadius.circular(6),
                    ),
                    child: pw.Text(
                      devCount > 0 ? '$devCount DEVIASI TEMUAN' : 'SEMUA NORMAL',
                      style: pw.TextStyle(color: PdfColors.white, fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 10),
            // Ringkasan KPI
            pw.Row(
              children: [
                kpiPdfCard('TOTAL PERGERAKAN', '${rows.length}', '#0F172A', '#F8FAFC'),
                pw.SizedBox(width: 8),
                kpiPdfCard('MASUK (IN)', '$inCount', '#0F766E', '#F0FDFA'),
                pw.SizedBox(width: 8),
                kpiPdfCard('KELUAR (OUT)', '$outCount', '#B45309', '#FFFBEB'),
                pw.SizedBox(width: 8),
                kpiPdfCard('DEVIASI / TEMUAN', '$devCount', '#DC2626', '#FEF2F2'),
              ],
            ),
            pw.SizedBox(height: 12),
            // Tabel Data Utama
            pw.Table(
              border: pw.TableBorder.all(color: PdfColor.fromHex('#CBD5E1'), width: 0.5),
              columnWidths: {
                0: const pw.FlexColumnWidth(1.3),
                1: const pw.FlexColumnWidth(0.75),
                2: const pw.FlexColumnWidth(1.9),
                3: const pw.FlexColumnWidth(1.7),
                4: const pw.FlexColumnWidth(2.1),
                5: const pw.FlexColumnWidth(0.7),
                6: const pw.FlexColumnWidth(1.55),
              },
              children: [
                pw.TableRow(
                  decoration: pw.BoxDecoration(color: PdfColor.fromHex('#1E293B')),
                  children: ['Waktu', 'Arah', 'Karyawan', 'Pos / Gate & GPS', 'Unit & Keperluan', 'Foto', 'Status / Deviasi']
                      .map((h) => pw.Padding(
                            padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                            child: pw.Text(h, style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
                          ))
                      .toList(),
                ),
                ...rows.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final r = entry.value;
                  final hasDev = r['is_deviation'] == true;
                  final rowBg = hasDev
                      ? PdfColor.fromHex('#FEE2E2')
                      : (idx.isOdd ? PdfColor.fromHex('#F8FAFC') : PdfColors.white);
                  final txtColor = hasDev ? PdfColor.fromHex('#991B1B') : PdfColor.fromHex('#0F172A');
                  final lat = r['latitude'];
                  final lng = r['longitude'];
                  final gps = (lat != null && lng != null)
                      ? '\nGPS: ${double.tryParse('$lat')?.toStringAsFixed(5) ?? lat}, ${double.tryParse('$lng')?.toStringAsFixed(5) ?? lng}'
                      : '';
                  final devNote = (r['deviation_notes'] ?? '').toString().trim();
                  final statusText = hasDev ? (devNote.isEmpty ? 'DEVIASI TEMUAN' : 'DEVIASI: $devNote') : 'NORMAL';
                  final photoCount = (r['photo_urls'] is List) ? (r['photo_urls'] as List).length : 0;
                  return pw.TableRow(
                    decoration: pw.BoxDecoration(color: rowBg),
                    children: [
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(5),
                        child: pw.Text(
                          _formatGateDateTime(r['created_at']),
                          style: pw.TextStyle(fontSize: 7.5, color: txtColor),
                        ),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(5),
                        child: pw.Text(
                          (r['direction'] ?? 'MASUK').toString(),
                          style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: txtColor),
                        ),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(5),
                        child: pw.Text(
                          '${r['nama'] ?? '-'}\nNIK: ${r['nik'] ?? '-'}',
                          style: pw.TextStyle(fontSize: 7.5, color: txtColor),
                        ),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(5),
                        child: pw.Text(
                          '${r['lokasi_pos'] ?? '-'}$gps',
                          style: pw.TextStyle(fontSize: 7.5, color: txtColor),
                        ),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(5),
                        child: pw.Text(
                          'Unit: ${(r['nomor_unit'] ?? '').toString().isEmpty ? '-' : r['nomor_unit']} (${r['jumlah_penumpang'] ?? 0} org)\n${r['keperluan'] ?? '-'}',
                          style: pw.TextStyle(fontSize: 7.5, color: txtColor),
                        ),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(5),
                        child: pw.Text(
                          photoCount > 0 ? '$photoCount Foto' : '-',
                          style: pw.TextStyle(
                            fontSize: 7.5,
                            fontWeight: photoCount > 0 ? pw.FontWeight.bold : pw.FontWeight.normal,
                            color: photoCount > 0 ? PdfColor.fromHex('#0284C7') : PdfColor.fromHex('#64748B'),
                          ),
                        ),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(5),
                        child: pw.Text(
                          statusText,
                          style: pw.TextStyle(
                            fontSize: 7.5,
                            fontWeight: hasDev ? pw.FontWeight.bold : pw.FontWeight.normal,
                            color: hasDev ? PdfColor.fromHex('#B91C1C') : PdfColor.fromHex('#047857'),
                          ),
                        ),
                      ),
                    ],
                  );
                }),
              ],
            ),
            if (photoAttachments.isNotEmpty) ...[
              pw.SizedBox(height: 16),
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('#F1F5F9'),
                  borderRadius: pw.BorderRadius.circular(6),
                  border: pw.Border.all(color: PdfColor.fromHex('#CBD5E1'), width: 0.6),
                ),
                child: pw.Text(
                  'LAMPIRAN FOTO DOKUMENTASI SECURITY ($totalFetchedPhotos Foto)',
                  style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#0F172A')),
                ),
              ),
              pw.SizedBox(height: 10),
              ...photoAttachments.map((att) {
                final r = att['row'] as Map<String, dynamic>;
                final imgs = att['images'] as List<pw.MemoryImage>;
                final hasDev = r['is_deviation'] == true;
                return pw.Container(
                  margin: const pw.EdgeInsets.only(bottom: 10),
                  padding: const pw.EdgeInsets.all(10),
                  decoration: pw.BoxDecoration(
                    borderRadius: pw.BorderRadius.circular(6),
                    border: pw.Border.all(
                      color: hasDev ? PdfColor.fromHex('#EF4444') : PdfColor.fromHex('#CBD5E1'),
                      width: 0.7,
                    ),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        '${_formatGateDateTime(r['created_at'])}  •  ${r['nama'] ?? '-'} (${r['nik'] ?? '-'})  •  Pos: ${r['lokasi_pos'] ?? '-'}  •  ${r['direction'] ?? 'MASUK'}${hasDev ? ' [DEVIASI]' : ''}',
                        style: pw.TextStyle(
                          fontSize: 8.5,
                          fontWeight: pw.FontWeight.bold,
                          color: hasDev ? PdfColor.fromHex('#B91C1C') : PdfColor.fromHex('#0F172A'),
                        ),
                      ),
                      pw.SizedBox(height: 6),
                      pw.Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: imgs
                            .map(
                              (img) => pw.Container(
                                width: 175,
                                height: 118,
                                decoration: pw.BoxDecoration(
                                  border: pw.Border.all(color: PdfColor.fromHex('#CBD5E1'), width: 0.6),
                                  borderRadius: pw.BorderRadius.circular(5),
                                ),
                                child: pw.ClipRRect(
                                  horizontalRadius: 5,
                                  verticalRadius: 5,
                                  child: pw.Image(img, fit: pw.BoxFit.cover),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ],
        ),
      );

      final filename = 'Laporan_Keluar_Masuk_${DateFormat('yyyyMMdd_HHmm').format(now)}.pdf';
      await Printing.sharePdf(bytes: await doc.save(), filename: filename);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal membuat laporan PDF: $e')),
      );
    }
  }

  Future<void> _shareSingleGateMovementPdf(Map<String, dynamic> item) async {
    try {
      final doc = pw.Document();
      final now = DateTime.now();
      final checker = PreferenceService.getProfile();
      final checkerName = checker?.namaLengkap ?? 'Petugas Security';
      final checkerNik = checker?.noNik ?? '-';
      final hasDev = item['is_deviation'] == true;
      final dir = (item['direction'] ?? 'MASUK').toString().toUpperCase();
      final devNote = (item['deviation_notes'] ?? '').toString().trim();
      final lat = item['latitude'];
      final lng = item['longitude'];
      final gpsText = (lat != null && lng != null)
          ? '${double.tryParse('$lat')?.toStringAsFixed(6) ?? lat}, ${double.tryParse('$lng')?.toStringAsFixed(6) ?? lng}'
          : '-';
      final photoUrls = (item['photo_urls'] is List)
          ? (item['photo_urls'] as List).map((e) => e.toString()).where((u) => u.trim().isNotEmpty).toList()
          : <String>[];

      pw.MemoryImage? indeximLogo;
      try {
        indeximLogo = pw.MemoryImage(
          (await rootBundle.load('assets/images/logo_indexim_pdf.png')).buffer.asUint8List(),
        );
      } catch (_) {}

      final loadedImages = await _fetchGatePdfImages(photoUrls, maxCount: 10);

      pw.Widget infoRow(String label, String value) {
        return pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 3.5),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.SizedBox(
                width: 145,
                child: pw.Text(
                  label,
                  style: pw.TextStyle(fontSize: 9, color: PdfColor.fromHex('#64748B')),
                ),
              ),
              pw.Expanded(
                child: pw.Text(
                  value.isEmpty ? '-' : value,
                  style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#0F172A')),
                ),
              ),
            ],
          ),
        );
      }

      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(26, 24, 26, 26),
          footer: (ctx) => pw.Container(
            margin: const pw.EdgeInsets.only(top: 10),
            padding: const pw.EdgeInsets.only(top: 6),
            decoration: pw.BoxDecoration(
              border: pw.Border(top: pw.BorderSide(color: PdfColor.fromHex('#E2E8F0'), width: 0.6)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Dicetak oleh: $checkerName ($checkerNik) • ${DateFormat('dd MMM yyyy HH:mm').format(now)} WITA',
                  style: pw.TextStyle(fontSize: 7.5, color: PdfColor.fromHex('#64748B')),
                ),
                pw.Text(
                  'Halaman ${ctx.pageNumber} dari ${ctx.pagesCount}',
                  style: pw.TextStyle(fontSize: 7.5, color: PdfColor.fromHex('#64748B'), fontWeight: pw.FontWeight.bold),
                ),
              ],
            ),
          ),
          build: (ctx) => [
            // Kop Resmi
            pw.Container(
              padding: const pw.EdgeInsets.all(14),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#0F172A'),
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Row(
                    children: [
                      if (indeximLogo != null) ...[
                        pw.Container(
                          padding: const pw.EdgeInsets.all(4),
                          decoration: pw.BoxDecoration(
                            color: PdfColors.white,
                            borderRadius: pw.BorderRadius.circular(6),
                          ),
                          child: pw.Image(indeximLogo, height: 28),
                        ),
                        pw.SizedBox(width: 11),
                      ],
                      pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            'PT INDEXIM COALINDO — SECURITY & GATE CONTROL',
                            style: pw.TextStyle(color: PdfColor.fromHex('#5EEAD4'), fontSize: 7.5, fontWeight: pw.FontWeight.bold),
                          ),
                          pw.SizedBox(height: 2),
                          pw.Text(
                            'LAPORAN DETAIL CEK KELUAR MASUK GERBANG',
                            style: pw.TextStyle(color: PdfColors.white, fontSize: 11.5, fontWeight: pw.FontWeight.bold),
                          ),
                          pw.SizedBox(height: 2),
                          pw.Text(
                            'Waktu Scan: ${_formatGateDateTime(item['created_at'])} WITA',
                            style: pw.TextStyle(color: PdfColor.fromHex('#CBD5E1'), fontSize: 8.5),
                          ),
                        ],
                      ),
                    ],
                  ),
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: pw.BoxDecoration(
                      color: hasDev ? PdfColor.fromHex('#DC2626') : PdfColor.fromHex('#059669'),
                      borderRadius: pw.BorderRadius.circular(6),
                    ),
                    child: pw.Text(
                      hasDev ? 'DEVIASI TEMUAN' : 'NORMAL ($dir)',
                      style: pw.TextStyle(color: PdfColors.white, fontSize: 9, fontWeight: pw.FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 14),
            if (hasDev)
              pw.Container(
                width: double.infinity,
                margin: const pw.EdgeInsets.only(bottom: 12),
                padding: const pw.EdgeInsets.all(11),
                decoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('#FEE2E2'),
                  borderRadius: pw.BorderRadius.circular(8),
                  border: pw.Border.all(color: PdfColor.fromHex('#DC2626'), width: 0.9),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'CATATAN DEVIASI / TEMUAN PEMERIKSAAN',
                      style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#991B1B')),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      devNote.isEmpty ? 'Terdapat temuan deviasi saat pemeriksaan di pos gerbang.' : devNote,
                      style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#7F1D1D')),
                    ),
                  ],
                ),
              ),
            pw.Container(
              padding: const pw.EdgeInsets.all(13),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#F8FAFC'),
                border: pw.Border.all(color: PdfColor.fromHex('#CBD5E1'), width: 0.7),
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('INFORMASI KARYAWAN & MINE PERMIT', style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#0F766E'))),
                  pw.Divider(color: PdfColor.fromHex('#CBD5E1')),
                  infoRow('Nama Karyawan', '${item['nama'] ?? '-'}'),
                  infoRow('NIK', '${item['nik'] ?? '-'}'),
                  infoRow('Nomor Mine Permit', '${item['nomor_permit'] ?? '-'}'),
                  infoRow('Perusahaan', '${item['perusahaan'] ?? '-'}'),
                  infoRow('Departemen', '${item['departemen'] ?? '-'}'),
                ],
              ),
            ),
            pw.SizedBox(height: 10),
            pw.Container(
              padding: const pw.EdgeInsets.all(13),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#F8FAFC'),
                border: pw.Border.all(color: PdfColor.fromHex('#CBD5E1'), width: 0.7),
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('DETAIL PERGERAKAN, KENDARAAN & LOKASI', style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#0F766E'))),
                  pw.Divider(color: PdfColor.fromHex('#CBD5E1')),
                  infoRow('Arah Pergerakan', dir == 'KELUAR' ? 'KELUAR (OUT)' : 'MASUK (IN)'),
                  infoRow('Pos / Lokasi Gate', '${item['lokasi_pos'] ?? '-'}'),
                  infoRow('Nomor Unit', (item['nomor_unit'] ?? '').toString().isEmpty ? '-' : '${item['nomor_unit']}'),
                  infoRow('Jumlah Penumpang', '${item['jumlah_penumpang'] ?? 0} Orang'),
                  infoRow('Keperluan', '${item['keperluan'] ?? '-'}'),
                  infoRow('Koordinat GPS', gpsText),
                  if ((item['detil_lokasi'] ?? '').toString().trim().isNotEmpty)
                    infoRow('Detail Lokasi', '${item['detil_lokasi']}'),
                  infoRow('Petugas Security', '${item['created_by_name'] ?? '-'} (${item['created_by_nik'] ?? '-'})'),
                ],
              ),
            ),
            if (loadedImages.isNotEmpty) ...[
              pw.SizedBox(height: 14),
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('#F1F5F9'),
                  borderRadius: pw.BorderRadius.circular(6),
                  border: pw.Border.all(color: PdfColor.fromHex('#CBD5E1'), width: 0.6),
                ),
                child: pw.Text(
                  'LAMPIRAN FOTO DOKUMENTASI SECURITY (${loadedImages.length} Foto)',
                  style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#0F172A')),
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Wrap(
                spacing: 10,
                runSpacing: 10,
                children: loadedImages.asMap().entries.map((e) {
                  return pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Container(
                        width: 262,
                        height: 175,
                        decoration: pw.BoxDecoration(
                          border: pw.Border.all(color: PdfColor.fromHex('#CBD5E1'), width: 0.7),
                          borderRadius: pw.BorderRadius.circular(6),
                        ),
                        child: pw.ClipRRect(
                          horizontalRadius: 6,
                          verticalRadius: 6,
                          child: pw.Image(e.value, fit: pw.BoxFit.cover),
                        ),
                      ),
                      pw.SizedBox(height: 3),
                      pw.Text(
                        'Dokumentasi #${e.key + 1}',
                        style: pw.TextStyle(fontSize: 7.5, color: PdfColor.fromHex('#64748B')),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      );

      final nikClean = (item['nik'] ?? 'unit').toString().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
      final filename = 'Detail_Keluar_Masuk_${nikClean}_${DateFormat('yyyyMMdd_HHmm').format(now)}.pdf';
      await Printing.sharePdf(bytes: await doc.save(), filename: filename);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal membuat detail PDF: $e')),
      );
    }
  }

  void _showMovementDetailSheet(Map<String, dynamic> item) {
    final hasDev = item['is_deviation'] == true;
    final dir = (item['direction'] ?? 'MASUK').toString().toUpperCase();
    final photos = (item['photo_urls'] is List)
        ? (item['photo_urls'] as List).map((e) => _resolveGateMediaUrl(e.toString())).where((u) => u.isNotEmpty).toList()
        : <String>[];
    final lat = item['latitude'];
    final lng = item['longitude'];
    final gpsText = (lat != null && lng != null)
        ? '${double.tryParse('$lat')?.toStringAsFixed(6) ?? lat}, ${double.tryParse('$lng')?.toStringAsFixed(6) ?? lng}'
        : 'Tidak tersedia';
    bool isSharingPdf = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dCtx, setDetailState) {
            Widget detailTile(IconData icon, String label, String value, {Color? valueColor}) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 17, color: const Color(0xFF64748B)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            label,
                            style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w500),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            value.trim().isEmpty ? '-' : value,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: valueColor ?? const Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }

            return Container(
              height: MediaQuery.of(dCtx).size.height * 0.88,
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 16, 14, 14),
                    decoration: const BoxDecoration(
                      border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: hasDev ? const Color(0xFFFEE2E2) : const Color(0xFFECFDF5),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            hasDev ? Icons.warning_amber_rounded : Icons.verified_user_rounded,
                            color: hasDev ? const Color(0xFFDC2626) : const Color(0xFF059669),
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Detail Riwayat Gerbang',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                              ),
                              Text(
                                _formatGateDateTime(item['created_at']),
                                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B), fontWeight: FontWeight.w500),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Bagikan PDF',
                          onPressed: isSharingPdf
                              ? null
                              : () async {
                                  setDetailState(() => isSharingPdf = true);
                                  await _shareSingleGateMovementPdf(item);
                                  if (dCtx.mounted) {
                                    setDetailState(() => isSharingPdf = false);
                                  }
                                },
                          icon: isSharingPdf
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF0F172A)),
                                )
                              : const Icon(Icons.share_outlined, size: 20, color: Color(0xFF0F172A)),
                          style: IconButton.styleFrom(
                            backgroundColor: const Color(0xFFF1F5F9),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          onPressed: () => Navigator.pop(dCtx),
                          icon: const Icon(Icons.close_rounded, color: Color(0xFF475569)),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: dir == 'KELUAR' ? const Color(0xFFFEF3C7) : const Color(0xFFCCFBF1),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      dir == 'KELUAR' ? Icons.logout_rounded : Icons.login_rounded,
                                      size: 14,
                                      color: dir == 'KELUAR' ? const Color(0xFFB45309) : const Color(0xFF0F766E),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      dir == 'KELUAR' ? 'KELUAR (OUT)' : 'MASUK (IN)',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: dir == 'KELUAR' ? const Color(0xFFB45309) : const Color(0xFF0F766E),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: hasDev ? const Color(0xFFDC2626) : const Color(0xFF059669),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  hasDev ? 'DEVIASI TEMUAN' : 'NORMAL',
                                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Colors.white),
                                ),
                              ),
                            ],
                          ),
                          if (hasDev) ...[
                            const SizedBox(height: 14),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF2F2),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: const Color(0xFFFCA5A5)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Row(
                                    children: [
                                      Icon(Icons.report_problem_rounded, size: 16, color: Color(0xFFDC2626)),
                                      SizedBox(width: 6),
                                      Text(
                                        'Catatan Deviasi / Temuan',
                                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF991B1B)),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    (item['deviation_notes'] ?? '').toString().trim().isEmpty
                                        ? 'Terdapat temuan deviasi saat pemeriksaan di gerbang.'
                                        : (item['deviation_notes'] ?? '').toString(),
                                    style: const TextStyle(fontSize: 12.5, color: Color(0xFF7F1D1D), fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0xFFE2E8F0)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'INFORMASI KARYAWAN & PERMIT',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF0F766E), letterSpacing: 0.5),
                                ),
                                const Divider(height: 16),
                                detailTile(Icons.person_outline_rounded, 'Nama Karyawan', '${item['nama'] ?? '-'}'),
                                detailTile(Icons.badge_outlined, 'NIK', '${item['nik'] ?? '-'}'),
                                detailTile(Icons.credit_card_rounded, 'Nomor Mine Permit', '${item['nomor_permit'] ?? '-'}'),
                                detailTile(Icons.business_rounded, 'Perusahaan', '${item['perusahaan'] ?? '-'}'),
                                detailTile(Icons.apartment_rounded, 'Departemen', '${item['departemen'] ?? '-'}'),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0xFFE2E8F0)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'KENDARAAN, POS & LOKASI',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF0F766E), letterSpacing: 0.5),
                                ),
                                const Divider(height: 16),
                                detailTile(Icons.directions_car_outlined, 'Nomor Unit', (item['nomor_unit'] ?? '').toString().isEmpty ? '-' : '${item['nomor_unit']}'),
                                detailTile(Icons.groups_outlined, 'Jumlah Penumpang', '${item['jumlah_penumpang'] ?? 0} Orang'),
                                detailTile(Icons.shield_outlined, 'Pos / Gate', '${item['lokasi_pos'] ?? '-'}'),
                                detailTile(Icons.assignment_outlined, 'Keperluan', '${item['keperluan'] ?? '-'}'),
                                detailTile(Icons.gps_fixed_rounded, 'Koordinat GPS', gpsText),
                                if ((item['detil_lokasi'] ?? '').toString().trim().isNotEmpty)
                                  detailTile(Icons.location_on_outlined, 'Detail Lokasi', '${item['detil_lokasi']}'),
                                detailTile(Icons.security_rounded, 'Petugas Pencatat', '${item['created_by_name'] ?? '-'} (${item['created_by_nik'] ?? '-'})'),
                              ],
                            ),
                          ),
                          if (photos.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            Text(
                              'Foto Dokumentasi Security (${photos.length})',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              height: 110,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: photos.length,
                                separatorBuilder: (_, __) => const SizedBox(width: 10),
                                itemBuilder: (_, pIdx) {
                                  final url = photos[pIdx];
                                  return GestureDetector(
                                    onTap: () {
                                      showDialog<void>(
                                        context: dCtx,
                                        builder: (pCtx) => Dialog(
                                          backgroundColor: Colors.black,
                                          insetPadding: const EdgeInsets.all(12),
                                          child: Stack(
                                            children: [
                                              InteractiveViewer(
                                                child: Center(
                                                  child: Image.network(url, fit: BoxFit.contain),
                                                ),
                                              ),
                                              Positioned(
                                                top: 8,
                                                right: 8,
                                                child: IconButton(
                                                  onPressed: () => Navigator.pop(pCtx),
                                                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                                                  style: IconButton.styleFrom(backgroundColor: Colors.black54),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
                                      child: Container(
                                        width: 110,
                                        height: 110,
                                        color: const Color(0xFFE2E8F0),
                                        child: Image.network(
                                          url,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) => const Center(
                                            child: Icon(Icons.broken_image_outlined, color: Color(0xFF94A3B8)),
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                          const SizedBox(height: 20),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }



  Widget _cleanContact(IconData icon, String text) =>

      Row(mainAxisSize: MainAxisSize.min, children: [

        Icon(icon, size: 14, color: const Color(0xFF64748B)),

        const SizedBox(width: 5),

        ConstrainedBox(

            constraints: const BoxConstraints(maxWidth: 190),

            child: Text(text,

                overflow: TextOverflow.ellipsis,

                style: const TextStyle(

                    fontSize: 11,

                    color: Color(0xFF475569),

                    fontWeight: FontWeight.w600)))

      ]);



  Widget _cleanSection(

          {required String label,

          required IconData icon,

          required Color color}) =>

      Container(

          width: double.infinity,

          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),

          decoration: BoxDecoration(

              color: const Color(0xFFF8FAFC),

              borderRadius: BorderRadius.circular(10),

              border: Border.all(color: const Color(0xFFE2E8F0))),

          child: Row(children: [

            Icon(icon, size: 16, color: color),

            const SizedBox(width: 7),

            Expanded(

                child: Text(label,

                    overflow: TextOverflow.ellipsis,

                    style: const TextStyle(

                        fontSize: 11.5,

                        color: Color(0xFF334155),

                        fontWeight: FontWeight.w800)))

          ]));



  Widget _cleanUnitTile(Map<String, dynamic> unit) {

    final unitName = (unit['kendaraan']?.toString() ??

            unit['unit']?.toString() ??

            'Unit operasional')

        .trim();

    final classification = (unit['equipment_classification']?.toString() ??

            unit['equipment_type']?.toString() ??

            '')

        .trim();

    final authority = (unit['kewenangan']?.toString() ?? 'Diizinkan').trim();

    return Container(

        margin: const EdgeInsets.only(bottom: 8),

        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),

        decoration: BoxDecoration(

            color: const Color(0xFFF8FAFC),

            borderRadius: BorderRadius.circular(11),

            border: Border.all(color: const Color(0xFFE2E8F0))),

        child: Row(children: [

          Container(

              width: 34,

              height: 34,

              decoration: BoxDecoration(

                  color: const Color(0xFFEFF6FF),

                  borderRadius: BorderRadius.circular(9)),

              child: const Icon(Icons.construction_outlined,

                  size: 18, color: Color(0xFF2563EB))),

          const SizedBox(width: 10),

          Expanded(

              child: Column(

                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [

                Text(unitName,

                    maxLines: 1,

                    overflow: TextOverflow.ellipsis,

                    style: const TextStyle(

                        fontSize: 12,

                        color: Color(0xFF0F172A),

                        fontWeight: FontWeight.w800)),

                if (classification.isNotEmpty)

                  Text(classification,

                      maxLines: 1,

                      overflow: TextOverflow.ellipsis,

                      style: const TextStyle(

                          fontSize: 10.5, color: Color(0xFF64748B)))

              ])),

          const SizedBox(width: 8),

          Text(authority,

              style: const TextStyle(

                  fontSize: 9.5,

                  color: Color(0xFF059669),

                  fontWeight: FontWeight.w900))

        ]));

  }



  Widget _buildPermitDateItem({

    required String label,

    required String value,

    required IconData icon,

    required Color iconColor,

    bool isHighlight = false,

    Color? highlightColor,

  }) {

    return Padding(

      padding: const EdgeInsets.symmetric(horizontal: 6),

      child: Column(

        crossAxisAlignment: CrossAxisAlignment.start,

        children: [

          Row(

            children: [

              Icon(icon, size: 13, color: iconColor),

              const SizedBox(width: 5),

              Text(label,

                  style: const TextStyle(

                      fontSize: 10.5,

                      color: Color(0xFFCBD5E1),

                      fontWeight: FontWeight.w700)),

            ],

          ),

          const SizedBox(height: 4),

          Text(

            value,

            style: TextStyle(

              fontSize: 13,

              fontWeight: FontWeight.w900,

              color:

                  isHighlight ? (highlightColor ?? Colors.white) : Colors.white,

            ),

          ),

        ],

      ),

    );

  }



  Widget _buildZonasiAksesSection(List<String> zones) {

    return Container(

      width: double.infinity,

      padding: const EdgeInsets.all(14),

      decoration: BoxDecoration(

        color: const Color(0xFF1E293B),

        borderRadius: BorderRadius.circular(16),

        border: Border.all(

          color: const Color(0xFF38BDF8).withValues(alpha: .35),

          width: 1.4,

        ),

        boxShadow: [

          BoxShadow(

            color: Colors.black.withValues(alpha: .3),

            blurRadius: 12,

            offset: const Offset(0, 4),

          ),

        ],

      ),

      child: Column(

        crossAxisAlignment: CrossAxisAlignment.start,

        children: [

          // Header Bar

          Row(

            mainAxisAlignment: MainAxisAlignment.spaceBetween,

            children: [

              Row(

                children: [

                  Container(

                    padding: const EdgeInsets.all(6),

                    decoration: BoxDecoration(

                      color: const Color(0xFF0284C7).withValues(alpha: .25),

                      shape: BoxShape.circle,

                      border:

                          Border.all(color: const Color(0xFF38BDF8), width: 1),

                    ),

                    child: const Icon(Icons.shield_rounded,

                        size: 16, color: Color(0xFF38BDF8)),

                  ),

                  const SizedBox(width: 8),

                  const Column(

                    crossAxisAlignment: CrossAxisAlignment.start,

                    children: [

                      Text(

                        'ZONASI AKSES TAMBANG',

                        style: TextStyle(

                          fontSize: 12,

                          fontWeight: FontWeight.w900,

                          letterSpacing: 0.8,

                          color: Color(0xFF38BDF8),

                        ),

                      ),

                      Text(

                        'Izin Resmi Masuk Area Operasional',

                        style: TextStyle(

                          fontSize: 10,

                          fontWeight: FontWeight.w600,

                          color: Color(0xFF94A3B8),

                        ),

                      ),

                    ],

                  ),

                ],

              ),

              Container(

                padding:

                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),

                decoration: BoxDecoration(

                  color: (zones.isNotEmpty

                          ? const Color(0xFF10B981)

                          : const Color(0xFFEF4444))

                      .withValues(alpha: .18),

                  borderRadius: BorderRadius.circular(8),

                  border: Border.all(

                    color: zones.isNotEmpty

                        ? const Color(0xFF34D399)

                        : const Color(0xFFF87171),

                    width: 1,

                  ),

                ),

                child: Row(

                  mainAxisSize: MainAxisSize.min,

                  children: [

                    Icon(

                      zones.isNotEmpty

                          ? Icons.verified_rounded

                          : Icons.cancel_outlined,

                      size: 12,

                      color: zones.isNotEmpty

                          ? const Color(0xFF34D399)

                          : const Color(0xFFF87171),

                    ),

                    const SizedBox(width: 4),

                    Text(

                      zones.isNotEmpty

                          ? '${zones.length} AREA AKTIF'

                          : 'TANPA AKSES',

                      style: TextStyle(

                        fontSize: 10,

                        fontWeight: FontWeight.w900,

                        letterSpacing: 0.4,

                        color: zones.isNotEmpty

                            ? const Color(0xFF34D399)

                            : const Color(0xFFF87171),

                      ),

                    ),

                  ],

                ),

              ),

            ],

          ),

          const SizedBox(height: 12),



          if (zones.isEmpty)

            Container(

              width: double.infinity,

              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),

              decoration: BoxDecoration(

                color: const Color(0xFF0F172A),

                borderRadius: BorderRadius.circular(10),

                border: Border.all(color: const Color(0xFF334155)),

              ),

              child: const Row(

                children: [

                  Icon(Icons.info_outline_rounded,

                      size: 16, color: Color(0xFFF87171)),

                  SizedBox(width: 8),

                  Expanded(

                    child: Text(

                      'Tidak ada izin akses area tambang yang tercatat pada permit ini.',

                      style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),

                    ),

                  ),

                ],

              ),

            )

          else ...[

            // Distinct list of clear cards

            Column(

              children:

                  zones.map((zone) => _buildDetailedZoneTile(zone)).toList(),

            ),

            const SizedBox(height: 8),

            // Security verification note

            Container(

              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),

              decoration: BoxDecoration(

                color: const Color(0xFF0F172A),

                borderRadius: BorderRadius.circular(8),

              ),

              child: const Row(

                children: [

                  Icon(Icons.check_circle_outline_rounded,

                      size: 13, color: Color(0xFF34D399)),

                  SizedBox(width: 6),

                  Expanded(

                    child: Text(

                      'Pemegang permit terverifikasi sah memasuki zona di atas.',

                      style: TextStyle(

                        fontSize: 10,

                        fontWeight: FontWeight.w600,

                        color: Color(0xFFCBD5E1),

                      ),

                    ),

                  ),

                ],

              ),

            ),

          ],

        ],

      ),

    );

  }



  Widget _buildDetailedZoneTile(String zone) {

    final info = _getZoneInfo(zone);



    return Container(

      margin: const EdgeInsets.only(bottom: 7),

      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),

      decoration: BoxDecoration(

        color: const Color(0xFF0F172A),

        borderRadius: BorderRadius.circular(12),

        border: Border.all(

            color: info.borderColor.withValues(alpha: .6), width: 1.2),

      ),

      child: Row(

        children: [

          // Left Badge with Code & Icon

          Container(

            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),

            decoration: BoxDecoration(

              color: info.bgColor,

              borderRadius: BorderRadius.circular(8),

              border: Border.all(color: info.borderColor, width: 1.2),

            ),

            child: Row(

              mainAxisSize: MainAxisSize.min,

              children: [

                Icon(info.icon, size: 15, color: info.color),

                const SizedBox(width: 6),

                Text(

                  info.code,

                  style: TextStyle(

                    fontSize: 12,

                    fontWeight: FontWeight.w900,

                    letterSpacing: 0.6,

                    color: info.color,

                  ),

                ),

              ],

            ),

          ),

          const SizedBox(width: 10),

          // Middle Details: Full Title & Description

          Expanded(

            child: Column(

              crossAxisAlignment: CrossAxisAlignment.start,

              children: [

                Text(

                  info.title,

                  style: const TextStyle(

                    fontSize: 12,

                    fontWeight: FontWeight.w900,

                    color: Colors.white,

                  ),

                ),

                const SizedBox(height: 1),

                Text(

                  info.description,

                  style: const TextStyle(

                    fontSize: 10,

                    fontWeight: FontWeight.w500,

                    color: Color(0xFF94A3B8),

                  ),

                ),

              ],

            ),

          ),

          // Right Status Pill: AKSES ✓

          Container(

            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),

            decoration: BoxDecoration(

              color: const Color(0xFF10B981).withValues(alpha: .15),

              borderRadius: BorderRadius.circular(6),

              border: Border.all(color: const Color(0xFF34D399), width: 0.8),

            ),

            child: const Row(

              mainAxisSize: MainAxisSize.min,

              children: [

                Icon(Icons.check_rounded, size: 11, color: Color(0xFF34D399)),

                SizedBox(width: 2),

                Text(

                  'AKSES',

                  style: TextStyle(

                    fontSize: 9.5,

                    fontWeight: FontWeight.w900,

                    letterSpacing: 0.4,

                    color: Color(0xFF34D399),

                  ),

                ),

              ],

            ),

          ),

        ],

      ),

    );

  }



  _ZoneInfo _getZoneInfo(String zone) {

    final upper = zone.trim().toUpperCase();

    if (upper == 'PIT') {

      return const _ZoneInfo(

        code: 'PIT',

        title: 'Pit Tambang Aktif',

        description: 'Area Front Penambangan & Loading',

        icon: Icons.terrain_rounded,

        color: Color(0xFFFB923C),

        borderColor: Color(0xFFF97316),

        bgColor: Color(0xFF431407),

      );

    } else if (upper == 'PORT') {

      return const _ZoneInfo(

        code: 'PORT',

        title: 'Pelabuhan & Jetty',

        description: 'Terminal Khusus Muat Tongkang',

        icon: Icons.directions_boat_rounded,

        color: Color(0xFF38BDF8),

        borderColor: Color(0xFF0284C7),

        bgColor: Color(0xFF082F49),

      );

    } else if (upper.contains('CPP')) {

      return const _ZoneInfo(

        code: 'CPP 33',

        title: 'CPP KM 33 (Pabrik)',

        description: 'Pabrik Crushing & Processing Batubara',

        icon: Icons.factory_rounded,

        color: Color(0xFFC084FC),

        borderColor: Color(0xFF9333EA),

        bgColor: Color(0xFF3B0764),

      );

    } else if (upper == 'GNR' || upper == 'OFFICE') {

      return const _ZoneInfo(

        code: 'GNR',

        title: 'General & Office',

        description: 'Perkantoran, Mess & Fasilitas Umum',

        icon: Icons.apartment_rounded,

        color: Color(0xFF34D399),

        borderColor: Color(0xFF059669),

        bgColor: Color(0xFF022C22),

      );

    } else if (upper == 'GHND' || upper.contains('HAUL')) {

      return const _ZoneInfo(

        code: 'GHND',

        title: 'Jalur Hauling',

        description: 'Jalur Angkutan Khusus Batubara',

        icon: Icons.alt_route_rounded,

        color: Color(0xFFFDE047),

        borderColor: Color(0xFFEAB308),

        bgColor: Color(0xFF422006),

      );

    } else if (upper == 'BLAST' || upper.contains('PELEDAKAN')) {

      return const _ZoneInfo(

        code: 'BLAST',

        title: 'Area Peledakan',

        description: 'Zona Bahaya Peledakan (Blasting)',

        icon: Icons.warning_amber_rounded,

        color: Color(0xFFF87171),

        borderColor: Color(0xFFDC2626),

        bgColor: Color(0xFF450A0A),

      );

    } else if (upper == 'QRY' || upper.contains('QUARRY')) {

      return const _ZoneInfo(

        code: 'QRY',

        title: 'Quarry Batuan',

        description: 'Area Tambang Batu & Agregat',

        icon: Icons.landscape_rounded,

        color: Color(0xFFCBD5E1),

        borderColor: Color(0xFF94A3B8),

        bgColor: Color(0xFF1E293B),

      );

    } else if (upper == 'WKP' || upper == 'WS' || upper.contains('WORK')) {

      return const _ZoneInfo(

        code: 'WKP',

        title: 'Workshop Tambang',

        description: 'Bengkel Perawatan Alat Berat',

        icon: Icons.build_circle_outlined,

        color: Color(0xFF67E8F9),

        borderColor: Color(0xFF06B6D4),

        bgColor: Color(0xFF164E63),

      );

    } else {

      return _ZoneInfo(

        code: upper,

        title: 'Area $upper',

        description: 'Area Operasional Resmi Tambang',

        icon: Icons.place_rounded,

        color: const Color(0xFF94A3B8),

        borderColor: const Color(0xFF64748B),

        bgColor: const Color(0xFF1E293B),

      );

    }

  }



  void _showPhotoPreviewDialog({

    required BuildContext context,

    required String photoUrl,

    required String name,

    required String nik,

    required String company,

    required String job,

  }) {

    showDialog<void>(

      context: context,

      barrierColor: Colors.black.withValues(alpha: .85),

      builder: (ctx) => Dialog(

        backgroundColor: Colors.transparent,

        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),

        child: Container(

          width: double.infinity,

          constraints: const BoxConstraints(maxWidth: 380),

          decoration: BoxDecoration(

            color: const Color(0xFF0F172A),

            borderRadius: BorderRadius.circular(24),

            border: Border.all(

                color: const Color(0xFF38BDF8).withValues(alpha: .4),

                width: 1.5),

            boxShadow: [

              BoxShadow(

                color: const Color(0xFF0284C7).withValues(alpha: .3),

                blurRadius: 28,

                offset: const Offset(0, 8),

              ),

            ],

          ),

          child: Column(

            mainAxisSize: MainAxisSize.min,

            children: [

              // Modal Header

              Padding(

                padding: const EdgeInsets.fromLTRB(18, 14, 10, 10),

                child: Row(

                  mainAxisAlignment: MainAxisAlignment.spaceBetween,

                  children: [

                    Expanded(

                      child: Column(

                        crossAxisAlignment: CrossAxisAlignment.start,

                        children: [

                          Text(

                            name,

                            style: const TextStyle(

                              color: Colors.white,

                              fontSize: 16,

                              fontWeight: FontWeight.w900,

                              letterSpacing: 0.2,

                            ),

                          ),

                          const SizedBox(height: 2),

                          Text(

                            'NIK: $nik • $company',

                            style: const TextStyle(

                              color: Color(0xFF38BDF8),

                              fontSize: 12,

                              fontWeight: FontWeight.w700,

                            ),

                          ),

                        ],

                      ),

                    ),

                    IconButton(

                      icon: const Icon(Icons.close_rounded,

                          color: Colors.white70, size: 22),

                      onPressed: () => Navigator.pop(ctx),

                      style: IconButton.styleFrom(

                        backgroundColor: Colors.white.withValues(alpha: .1),

                      ),

                    ),

                  ],

                ),

              ),

              const Divider(height: 1, color: Color(0xFF334155)),



              // HD Photo Canvas

              Container(

                width: double.infinity,

                height: 320,

                color: const Color(0xFF020617),

                child: photoUrl.isNotEmpty

                    ? Image.network(

                        photoUrl,

                        fit: BoxFit.contain,

                        loadingBuilder: (ctx, child, progress) {

                          if (progress == null) return child;

                          return const Center(

                            child: CircularProgressIndicator(

                              color: Color(0xFF38BDF8),

                              strokeWidth: 2.5,

                            ),

                          );

                        },

                        errorBuilder: (ctx, err, stack) => Center(

                          child: Column(

                            mainAxisAlignment: MainAxisAlignment.center,

                            children: [

                              Container(

                                width: 80,

                                height: 80,

                                decoration: BoxDecoration(

                                  color: const Color(0xFF1E293B),

                                  borderRadius: BorderRadius.circular(20),

                                  border: Border.all(

                                      color: const Color(0xFF334155)),

                                ),

                                child: Center(

                                  child: Text(

                                    name.isNotEmpty

                                        ? name[0].toUpperCase()

                                        : '?',

                                    style: const TextStyle(

                                        fontSize: 36,

                                        fontWeight: FontWeight.w900,

                                        color: Colors.white),

                                  ),

                                ),

                              ),

                              const SizedBox(height: 12),

                              const Text(

                                'Foto profil fisik belum diunggah',

                                style: TextStyle(

                                    color: Color(0xFF94A3B8), fontSize: 12),

                              ),

                            ],

                          ),

                        ),

                      )

                    : Center(

                        child: Column(

                          mainAxisAlignment: MainAxisAlignment.center,

                          children: [

                            Container(

                              width: 80,

                              height: 80,

                              decoration: BoxDecoration(

                                color: const Color(0xFF1E293B),

                                borderRadius: BorderRadius.circular(20),

                                border:

                                    Border.all(color: const Color(0xFF334155)),

                              ),

                              child: Center(

                                child: Text(

                                  name.isNotEmpty ? name[0].toUpperCase() : '?',

                                  style: const TextStyle(

                                      fontSize: 36,

                                      fontWeight: FontWeight.w900,

                                      color: Colors.white),

                                ),

                              ),

                            ),

                            const SizedBox(height: 12),

                            const Text(

                              'Foto profil fisik belum diunggah',

                              style: TextStyle(

                                  color: Color(0xFF94A3B8), fontSize: 12),

                            ),

                          ],

                        ),

                      ),

              ),



              const Divider(height: 1, color: Color(0xFF334155)),



              // Modal Footer

              Padding(

                padding:

                    const EdgeInsets.symmetric(horizontal: 18, vertical: 12),

                child: Row(

                  mainAxisAlignment: MainAxisAlignment.spaceBetween,

                  children: [

                    Row(

                      children: [

                        const Icon(Icons.badge_rounded,

                            size: 14, color: Color(0xFF38BDF8)),

                        const SizedBox(width: 6),

                        Text(

                          job,

                          style: const TextStyle(

                            color: Color(0xFFCBD5E1),

                            fontSize: 12,

                            fontWeight: FontWeight.w700,

                          ),

                        ),

                      ],

                    ),

                    TextButton(

                      onPressed: () => Navigator.pop(ctx),

                      style: TextButton.styleFrom(

                        foregroundColor: const Color(0xFF38BDF8),

                        padding: const EdgeInsets.symmetric(

                            horizontal: 12, vertical: 6),

                      ),

                      child: const Text('Tutup',

                          style: TextStyle(fontWeight: FontWeight.w800)),

                    ),

                  ],

                ),

              ),

            ],

          ),

        ),

      ),

    );

  }



  String _formatDateOnly(String? raw) {

    if (raw == null || raw.isEmpty || raw == '-') return '-';

    try {

      final dt = DateTime.parse(raw);

      return DateFormat('dd MMM yyyy').format(dt);

    } catch (_) {

      return raw;

    }

  }



  void _showInputViolationSheet(Map<String, dynamic> permitData) {

    final formKey = GlobalKey<FormState>();

    final violatorNik = permitData['nik']?.toString() ?? '-';

    final violatorName = permitData['nama']?.toString() ?? '-';

    final violatorCompany = permitData['perusahaan']?.toString() ?? '-';

    final violatorDept = permitData['departemen']?.toString() ?? '-';

    final permitNumber = permitData['nomor']?.toString() ?? '-';



    final defaultKriteria = [

      {'id': 1, 'nama': 'Fatik (kelelahan kerja)'},

      {'id': 2, 'nama': 'Tidak pakai APD'},

      {'id': 3, 'nama': 'Tidak pakai seatbelt'},

      {'id': 4, 'nama': 'Bypass safety device'},

      {'id': 5, 'nama': 'Tidak ikut SOP kerja'},

      {'id': 6, 'nama': 'Tidak LOTO saat maintenance'},

      {'id': 7, 'nama': 'Kerja tanpa permit (PTW)'},

      {'id': 8, 'nama': 'Speeding alat berat'},

      {'id': 9, 'nama': 'Masuk area berbahaya tanpa izin'},

      {'id': 10, 'nama': 'Tidak isi checklist unit'},

      {'id': 11, 'nama': 'Other'},

    ];



    final defaultSanksi = [

      {

        'id': 9,

        'kode': 'TVC',

        'nama': 'Teguran Verbal / Coaching',

        'durasi': null,

        'jenis_durasi': ''

      },

      {

        'id': 6,

        'kode': 'L1',

        'nama': 'Lubang 1 / SP-1',

        'durasi': 6,

        'jenis_durasi': 'month'

      },

      {

        'id': 7,

        'kode': 'L2',

        'nama': 'Lubang 2 / SP-2',

        'durasi': 6,

        'jenis_durasi': 'month'

      },

      {

        'id': 8,

        'kode': 'L3',

        'nama': 'Lubang 3 / SP-3',

        'durasi': 6,

        'jenis_durasi': 'month'

      },

      {

        'id': 10,

        'kode': 'TERM',

        'nama': 'Terminated',

        'durasi': null,

        'jenis_durasi': ''

      },

    ];



    List<Map<String, dynamic>> kriteriaList =

        List<Map<String, dynamic>>.from(defaultKriteria);

    List<Map<String, dynamic>> sanksiList =

        List<Map<String, dynamic>>.from(defaultSanksi);

    int? selectedKriteriaId = 1;

    int? selectedSanksiId = 9;

    final selectedPjaList = <Map<String, dynamic>>[];



    final locationController = TextEditingController();

    final descController = TextEditingController();

    final actionController = TextEditingController();

    File? violationPhotoFile;

    final picker = ImagePicker();

    bool isSubmitting = false;

    bool hasLoadedMaster = false;
    Position? currentGps;
    bool isLoadingGps = true;
    bool hasFetchedGps = false;



    showModalBottomSheet<void>(

      context: context,

      isScrollControlled: true,

      backgroundColor: Colors.transparent,

      builder: (bCtx) {

        return StatefulBuilder(

          builder: (modalCtx, setModalState) {

            if (!hasFetchedGps) {
              hasFetchedGps = true;
              _getCurrentLocation().then((pos) {
                if (modalCtx.mounted) {
                  setModalState(() {
                    currentGps = pos;
                    isLoadingGps = false;
                  });
                }
              });
            }

            if (!hasLoadedMaster) {

              hasLoadedMaster = true;

              _api.getPermitViolationMaster().then((res) {

                res.fold((_) {}, (data) {

                  if (modalCtx.mounted) {

                    setModalState(() {

                      if (data['kriteria'] is List &&

                          (data['kriteria'] as List).isNotEmpty) {

                        kriteriaList = (data['kriteria'] as List)

                            .map((e) => Map<String, dynamic>.from(e as Map))

                            .toList();

                      }

                      if (data['jenis_sanksi'] is List &&

                          (data['jenis_sanksi'] as List).isNotEmpty) {

                        sanksiList = (data['jenis_sanksi'] as List)

                            .map((e) => Map<String, dynamic>.from(e as Map))

                            .toList();

                      }

                    });

                  }

                });

              });

            }



            return Container(

              constraints: BoxConstraints(

                maxHeight: MediaQuery.of(modalCtx).size.height * 0.9,

              ),

              decoration: const BoxDecoration(

                color: Colors.white,

                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),

              ),

              child: Column(

                mainAxisSize: MainAxisSize.min,

                children: [

                  // Handle bar

                  Padding(

                    padding: const EdgeInsets.only(top: 14, bottom: 8),

                    child: Center(

                      child: Container(

                        width: 44,

                        height: 5,

                        decoration: BoxDecoration(

                          color: Colors.grey.shade300,

                          borderRadius: BorderRadius.circular(10),

                        ),

                      ),

                    ),

                  ),



                  // Header Bar

                  Padding(

                    padding:

                        const EdgeInsets.symmetric(horizontal: 24, vertical: 8),

                    child: Row(

                      mainAxisAlignment: MainAxisAlignment.spaceBetween,

                      children: [

                        Row(

                          children: [

                            Container(

                              padding: const EdgeInsets.all(8),

                              decoration: BoxDecoration(

                                color: const Color(0xFFEF4444)

                                    .withValues(alpha: .12),

                                borderRadius: BorderRadius.circular(12),

                              ),

                              child: const Icon(Icons.report_problem_rounded,

                                  color: Color(0xFFDC2626), size: 22),

                            ),

                            const SizedBox(width: 12),

                            const Column(

                              crossAxisAlignment: CrossAxisAlignment.start,

                              children: [

                                Text(

                                  'Catat Pelanggaran K3',

                                  style: TextStyle(

                                      fontSize: 17,

                                      fontWeight: FontWeight.w900,

                                      color: Color(0xFF0F172A)),

                                ),

                                Text(

                                  'Pencatatan & tindak lanjut pelanggaran',

                                  style: TextStyle(

                                      fontSize: 11,

                                      color: Color(0xFF64748B),

                                      fontWeight: FontWeight.w600),

                                ),

                              ],

                            ),

                          ],

                        ),

                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Riwayat Pelanggaran',
                              onPressed: () {
                                Navigator.pop(modalCtx);
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const ViolationQueuePage(initialIndex: 0),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.history_rounded,
                                  color: Color(0xFF0F172A)),
                              style: IconButton.styleFrom(
                                backgroundColor: const Color(0xFFF1F5F9),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              onPressed: () => Navigator.pop(modalCtx),
                              icon: const Icon(Icons.close_rounded,
                                  color: Color(0xFF64748B)),
                            ),
                          ],
                        ),

                      ],

                    ),

                  ),

                  const Divider(height: 1, color: Color(0xFFE2E8F0)),

                  // Scrollable Form

                  Expanded(

                    child: SingleChildScrollView(

                      padding: EdgeInsets.only(

                        left: 24,

                        right: 24,

                        top: 16,

                        bottom: MediaQuery.of(modalCtx).viewInsets.bottom + 24,

                      ),

                      child: Form(

                        key: formKey,

                        child: Column(

                          crossAxisAlignment: CrossAxisAlignment.start,

                          children: [

                            // Violator Card

                            Container(

                              padding: const EdgeInsets.all(14),

                              decoration: BoxDecoration(

                                color: const Color(0xFFF8FAFC),

                                borderRadius: BorderRadius.circular(14),

                                border:

                                    Border.all(color: const Color(0xFFE2E8F0)),

                              ),

                              child: Row(

                                children: [

                                  CircleAvatar(

                                    radius: 20,

                                    backgroundColor: const Color(0xFFEF4444)

                                        .withValues(alpha: .15),

                                    child: const Icon(

                                        Icons.person_outline_rounded,

                                        color: Color(0xFFDC2626)),

                                  ),

                                  const SizedBox(width: 12),

                                  Expanded(

                                    child: Column(

                                      crossAxisAlignment:

                                          CrossAxisAlignment.start,

                                      children: [

                                        Text(

                                          violatorName,

                                          style: const TextStyle(

                                              fontWeight: FontWeight.w800,

                                              fontSize: 14,

                                              color: Color(0xFF0F172A)),

                                        ),

                                        Text(

                                          'NIK: $violatorNik • $violatorCompany',

                                          style: const TextStyle(

                                              fontSize: 11,

                                              color: Color(0xFF64748B),

                                              fontWeight: FontWeight.w500),

                                        ),

                                        if (permitNumber.isNotEmpty &&

                                            permitNumber != '-')

                                          Text(

                                            'Permit: $permitNumber',

                                            style: const TextStyle(

                                                fontSize: 11,

                                                color: Color(0xFF0284C7),

                                                fontWeight: FontWeight.w600),

                                          ),

                                      ],

                                    ),

                                  ),

                                ],

                              ),

                            ),

                            const SizedBox(height: 18),



                            // 1. Kriteria Pelanggaran Selector (Searchable Sheet)
                            const Text('Kriteria Pelanggaran (Safety / HSE) *',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                    color: Color(0xFF1E293B))),
                            const SizedBox(height: 8),
                            Builder(
                              builder: (_) {
                                final activeK = kriteriaList.firstWhere(
                                  (k) => k['id'] == selectedKriteriaId,
                                  orElse: () => kriteriaList.first,
                                );
                                final kName = activeK['nama']?.toString() ?? '-';
                                return Material(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(14),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () {
                                      final kSearchCtrl = TextEditingController();
                                      showModalBottomSheet<void>(
                                        context: modalCtx,
                                        isScrollControlled: true,
                                        backgroundColor: Colors.transparent,
                                        builder: (kCtx) => StatefulBuilder(
                                          builder: (kCtx, setKSheetState) {
                                            final q = kSearchCtrl.text.trim().toLowerCase();
                                            final filteredK = q.isEmpty
                                                ? kriteriaList
                                                : kriteriaList
                                                    .where((k) => (k['nama'] ?? '')
                                                        .toString()
                                                        .toLowerCase()
                                                        .contains(q))
                                                    .toList();
                                            return Container(
                                              height: MediaQuery.of(kCtx).size.height * 0.68,
                                              decoration: const BoxDecoration(
                                                color: Colors.white,
                                                borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
                                              ),
                                              child: Column(
                                                children: [
                                                  Container(
                                                    padding: const EdgeInsets.fromLTRB(20, 14, 14, 12),
                                                    decoration: const BoxDecoration(
                                                      border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
                                                    ),
                                                    child: Row(
                                                      children: [
                                                        Container(
                                                          padding: const EdgeInsets.all(8),
                                                          decoration: BoxDecoration(
                                                            color: const Color(0xFFFEF2F2),
                                                            borderRadius: BorderRadius.circular(10),
                                                          ),
                                                          child: const Icon(Icons.health_and_safety_outlined, size: 19, color: Color(0xFFDC2626)),
                                                        ),
                                                        const SizedBox(width: 10),
                                                        const Expanded(
                                                          child: Text(
                                                            'Pilih Kriteria Pelanggaran',
                                                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                                                          ),
                                                        ),
                                                        IconButton(
                                                          onPressed: () => Navigator.pop(kCtx),
                                                          icon: const Icon(Icons.close_rounded, color: Color(0xFF475569)),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  Padding(
                                                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                                                    child: TextField(
                                                      controller: kSearchCtrl,
                                                      onChanged: (_) => setKSheetState(() {}),
                                                      decoration: InputDecoration(
                                                        prefixIcon: const Icon(Icons.search_rounded, size: 20, color: Color(0xFF64748B)),
                                                        hintText: 'Cari kriteria pelanggaran...',
                                                        hintStyle: const TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8)),
                                                        filled: true,
                                                        fillColor: const Color(0xFFF8FAFC),
                                                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                                        border: OutlineInputBorder(
                                                          borderRadius: BorderRadius.circular(12),
                                                          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                                                        ),
                                                        enabledBorder: OutlineInputBorder(
                                                          borderRadius: BorderRadius.circular(12),
                                                          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                                                        ),
                                                        focusedBorder: OutlineInputBorder(
                                                          borderRadius: BorderRadius.circular(12),
                                                          borderSide: const BorderSide(color: Color(0xFFDC2626), width: 1.4),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                  Expanded(
                                                    child: ListView.separated(
                                                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                                                      itemCount: filteredK.length,
                                                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                                                      itemBuilder: (_, idx) {
                                                        final kItem = filteredK[idx];
                                                        final isSel = kItem['id'] == selectedKriteriaId;
                                                        return Material(
                                                          color: isSel ? const Color(0xFFFEF2F2) : const Color(0xFFF8FAFC),
                                                          borderRadius: BorderRadius.circular(12),
                                                          child: InkWell(
                                                            borderRadius: BorderRadius.circular(12),
                                                            onTap: () {
                                                              setModalState(() => selectedKriteriaId = kItem['id'] as int);
                                                              Navigator.pop(kCtx);
                                                            },
                                                            child: Container(
                                                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                                              decoration: BoxDecoration(
                                                                borderRadius: BorderRadius.circular(12),
                                                                border: Border.all(
                                                                  color: isSel ? const Color(0xFFDC2626) : const Color(0xFFE2E8F0),
                                                                  width: isSel ? 1.3 : 1.0,
                                                                ),
                                                              ),
                                                              child: Row(
                                                                children: [
                                                                  Expanded(
                                                                    child: Text(
                                                                      kItem['nama']?.toString() ?? '-',
                                                                      style: TextStyle(
                                                                        fontSize: 13,
                                                                        fontWeight: isSel ? FontWeight.w800 : FontWeight.w600,
                                                                        color: isSel ? const Color(0xFF991B1B) : const Color(0xFF0F172A),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                  if (isSel)
                                                                    const Icon(Icons.check_circle_rounded, size: 19, color: Color(0xFFDC2626)),
                                                                ],
                                                              ),
                                                            ),
                                                          ),
                                                        );
                                                      },
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            );
                                          },
                                        ),
                                      );
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(color: const Color(0xFFCBD5E1)),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.all(7),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFFEF2F2),
                                              borderRadius: BorderRadius.circular(9),
                                            ),
                                            child: const Icon(Icons.health_and_safety_outlined, size: 17, color: Color(0xFFDC2626)),
                                          ),
                                          const SizedBox(width: 11),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                const Text(
                                                  'KRITERIA PELANGGARAN',
                                                  style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFF64748B), letterSpacing: 0.4),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  kName,
                                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ],
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFF1F5F9),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: const Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text('Pilih', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF334155))),
                                                SizedBox(width: 2),
                                                Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: Color(0xFF334155)),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),

                            const SizedBox(height: 18),



                            // 2. Jenis Sanksi Pelanggaran Dropdown (Safety Only)

                            const Text('Jenis Sanksi Pelanggaran (Safety) *',

                                style: TextStyle(

                                    fontWeight: FontWeight.w800,

                                    fontSize: 13,

                                    color: Color(0xFF1E293B))),

                            const SizedBox(height: 6),

                            DropdownButtonFormField<int>(

                              initialValue: selectedSanksiId,

                              isExpanded: true,

                              decoration: InputDecoration(

                                contentPadding: const EdgeInsets.symmetric(

                                    horizontal: 14, vertical: 12),

                                border: OutlineInputBorder(

                                    borderRadius: BorderRadius.circular(12),

                                    borderSide: const BorderSide(

                                        color: Color(0xFFCBD5E1))),

                                enabledBorder: OutlineInputBorder(

                                    borderRadius: BorderRadius.circular(12),

                                    borderSide: const BorderSide(

                                        color: Color(0xFFCBD5E1))),

                                focusedBorder: OutlineInputBorder(

                                    borderRadius: BorderRadius.circular(12),

                                    borderSide: const BorderSide(

                                        color: Color(0xFFDC2626), width: 1.5)),

                                filled: true,

                                fillColor: Colors.white,

                              ),

                              items: sanksiList.map((s) {

                                final kode = s['kode']?.toString() ?? '';

                                final nama = s['nama']?.toString() ?? '';

                                final durasi = s['durasi'];

                                final durasiStr = durasi != null && durasi > 0

                                    ? ' ($durasi Bulan)'

                                    : '';

                                return DropdownMenuItem<int>(

                                  value: s['id'] as int,

                                  child: Row(

                                    children: [

                                      Container(

                                        padding: const EdgeInsets.symmetric(

                                            horizontal: 6, vertical: 2),

                                        decoration: BoxDecoration(

                                          color: const Color(0xFFDC2626)

                                              .withValues(alpha: .12),

                                          borderRadius:

                                              BorderRadius.circular(6),

                                        ),

                                        child: Text(

                                          kode,

                                          style: const TextStyle(

                                              fontSize: 11,

                                              fontWeight: FontWeight.w800,

                                              color: Color(0xFFDC2626)),

                                        ),

                                      ),

                                      const SizedBox(width: 8),

                                      Expanded(

                                        child: Text(

                                          '$nama$durasiStr',

                                          style: const TextStyle(

                                              fontSize: 13,

                                              fontWeight: FontWeight.w600),

                                          overflow: TextOverflow.ellipsis,

                                        ),

                                      ),

                                    ],

                                  ),

                                );

                              }).toList(),

                              onChanged: (val) {

                                if (val != null)

                                  setModalState(() => selectedSanksiId = val);

                              },

                            ),

                            const SizedBox(height: 18),



                            // PJA / Pengawas Lapangan Selector

                            Row(

                              mainAxisAlignment: MainAxisAlignment.spaceBetween,

                              children: [

                                const Text(

                                  'PJA / Pengawas Lapangan *',

                                  style: TextStyle(

                                    fontWeight: FontWeight.w800,

                                    fontSize: 13,

                                    color: Color(0xFF1E293B),

                                  ),

                                ),

                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: selectedPjaList.isNotEmpty
                                        ? const Color(0xFF0F766E).withValues(alpha: 0.1)
                                        : const Color(0xFFFEF3C7),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    selectedPjaList.isNotEmpty
                                        ? '${selectedPjaList.length} Dipilih'
                                        : 'Wajib min. 1',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: selectedPjaList.isNotEmpty
                                          ? const Color(0xFF0F766E)
                                          : const Color(0xFFB45309),
                                    ),
                                  ),
                                ),

                              ],

                            ),

                            const SizedBox(height: 4),

                            const Text(

                              'Pilih minimal 1 orang PJA/Pengawas yang wajib menyetujui pelanggaran ini.',

                              style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),

                            ),

                            const SizedBox(height: 8),



                            // List of selected PJAs

                            if (selectedPjaList.isNotEmpty) ...[

                              ...selectedPjaList.map((pja) => Container(

                                    margin: const EdgeInsets.only(bottom: 8),

                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),

                                    decoration: BoxDecoration(

                                      color: const Color(0xFFF1F5F9),

                                      borderRadius: BorderRadius.circular(12),

                                      border: Border.all(color: const Color(0xFFCBD5E1)),

                                    ),

                                    child: Row(

                                      children: [

                                        CircleAvatar(

                                          radius: 16,

                                          backgroundColor: const Color(0xFF0F766E).withValues(alpha: 0.15),

                                          child: const Icon(Icons.person_rounded, size: 18, color: Color(0xFF0F766E)),

                                        ),

                                        const SizedBox(width: 10),

                                        Expanded(

                                          child: Column(

                                            crossAxisAlignment: CrossAxisAlignment.start,

                                            children: [

                                              Text(

                                                pja['nama']?.toString() ?? '',

                                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: Color(0xFF0F172A)),

                                              ),

                                              Text(

                                                '${pja['nik']} • ${pja['jabatan'] ?? pja['departemen'] ?? '-'}',

                                                style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),

                                                maxLines: 1,

                                                overflow: TextOverflow.ellipsis,

                                              ),

                                            ],

                                          ),

                                        ),

                                        IconButton(

                                          icon: const Icon(Icons.close_rounded, size: 18, color: Color(0xFFEF4444)),

                                          padding: EdgeInsets.zero,

                                          constraints: const BoxConstraints(),

                                          onPressed: () {

                                            setModalState(() {

                                              selectedPjaList.removeWhere((x) => x['nik'] == pja['nik']);

                                            });

                                          },

                                        ),

                                      ],

                                    ),

                                  )),

                              const SizedBox(height: 4),

                            ],



                            // Add PJA Button
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: () async {
                                  final picked = await SapEmployeePickerModal.show(
                                    context,
                                    title: 'Cari & Tambah PJA / Pengawas',
                                  );
                                  if (picked != null) {
                                    if (!selectedPjaList.any((p) => p['nik'] == picked.nik)) {
                                      setModalState(() {
                                        selectedPjaList.add({
                                          'nik': picked.nik,
                                          'nama': picked.nama,
                                          'jabatan': picked.jabatan,
                                          'departemen': picked.departemen,
                                          'perusahaan': picked.perusahaan,
                                        });
                                      });
                                    } else {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(content: Text('PJA ini sudah ditambahkan sebelumnya.')),
                                      );
                                    }
                                  }
                                },
                                icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
                                label: Text(
                                  selectedPjaList.isEmpty
                                      ? 'Pilih PJA / Pengawas Lapangan'
                                      : 'Tambah PJA / Pengawas Lainnya',
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFF0FDFA),
                                  foregroundColor: const Color(0xFF0F766E),
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    side: const BorderSide(color: Color(0xFF99F6E4)),
                                  ),
                                ),
                              ),
                            ),

                            const SizedBox(height: 16),



                            // Lokasi GPS Kejadian
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              margin: const EdgeInsets.only(bottom: 14),
                              decoration: BoxDecoration(
                                color: currentGps != null
                                    ? const Color(0xFFF0FDF4)
                                    : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: currentGps != null
                                      ? const Color(0xFFBBF7D0)
                                      : const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    currentGps != null
                                        ? Icons.gps_fixed_rounded
                                        : Icons.gps_not_fixed_rounded,
                                    size: 18,
                                    color: currentGps != null
                                        ? const Color(0xFF16A34A)
                                        : const Color(0xFF64748B),
                                  ),
                                  const SizedBox(width: 9),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'Koordinat GPS Kejadian',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF0F172A),
                                          ),
                                        ),
                                        const SizedBox(height: 1),
                                        Text(
                                          isLoadingGps
                                              ? 'Mendeteksi lokasi GPS...'
                                              : (currentGps != null
                                                  ? '${currentGps!.latitude.toStringAsFixed(6)}, ${currentGps!.longitude.toStringAsFixed(6)} (±${currentGps!.accuracy.toStringAsFixed(0)}m)'
                                                  : 'GPS belum terdeteksi (ketuk refresh)'),
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w600,
                                            color: currentGps != null
                                                ? const Color(0xFF166534)
                                                : const Color(0xFF64748B),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Refresh GPS',
                                    constraints: const BoxConstraints(),
                                    padding: const EdgeInsets.all(6),
                                    onPressed: isLoadingGps
                                        ? null
                                        : () {
                                            setModalState(() => isLoadingGps = true);
                                            _getCurrentLocation().then((pos) {
                                              if (modalCtx.mounted) {
                                                setModalState(() {
                                                  currentGps = pos;
                                                  isLoadingGps = false;
                                                });
                                              }
                                            });
                                          },
                                    icon: Icon(
                                      Icons.refresh_rounded,
                                      size: 17,
                                      color: currentGps != null
                                          ? const Color(0xFF16A34A)
                                          : const Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            // Lokasi Kejadian

                            const Text('Lokasi Kejadian *',

                                style: TextStyle(

                                    fontWeight: FontWeight.w800,

                                    fontSize: 13,

                                    color: Color(0xFF1E293B))),

                            const SizedBox(height: 6),

                            TextFormField(

                              controller: locationController,

                              style: const TextStyle(fontSize: 13),

                              decoration: InputDecoration(

                                hintText:

                                    'Contoh: Pit West KM 14 / Workshop Central',

                                hintStyle: const TextStyle(

                                    fontSize: 12, color: Color(0xFF94A3B8)),

                                prefixIcon: const Icon(Icons.place_outlined,

                                    size: 20, color: Color(0xFF64748B)),

                                contentPadding: const EdgeInsets.symmetric(

                                    horizontal: 14, vertical: 12),

                                border: OutlineInputBorder(

                                    borderRadius: BorderRadius.circular(12),

                                    borderSide: const BorderSide(

                                        color: Color(0xFFCBD5E1))),

                                enabledBorder: OutlineInputBorder(

                                    borderRadius: BorderRadius.circular(12),

                                    borderSide: const BorderSide(

                                        color: Color(0xFFCBD5E1))),

                                focusedBorder: OutlineInputBorder(

                                    borderRadius: BorderRadius.circular(12),

                                    borderSide: const BorderSide(

                                        color: Color(0xFFDC2626), width: 1.5)),

                                filled: true,

                                fillColor: Colors.white,

                              ),

                              validator: (val) {

                                if (val == null || val.trim().isEmpty)

                                  return 'Lokasi kejadian wajib diisi.';

                                return null;

                              },

                            ),

                            const SizedBox(height: 18),



                            // Deskripsi / Kronologi

                            const Text('Kronologi / Uraian Pelanggaran *',

                                style: TextStyle(

                                    fontWeight: FontWeight.w800,

                                    fontSize: 13,

                                    color: Color(0xFF1E293B))),

                            const SizedBox(height: 6),

                            TextFormField(

                              controller: descController,

                              maxLines: 3,

                              style: const TextStyle(fontSize: 13),

                              decoration: InputDecoration(

                                hintText:

                                    'Jelaskan tindakan tidak aman, kondisi, atau pelanggaran yang ditemukan...',

                                hintStyle: const TextStyle(

                                    fontSize: 12, color: Color(0xFF94A3B8)),

                                contentPadding: const EdgeInsets.all(12),

                                border: OutlineInputBorder(

                                    borderRadius: BorderRadius.circular(12),

                                    borderSide: const BorderSide(

                                        color: Color(0xFFCBD5E1))),

                                enabledBorder: OutlineInputBorder(

                                    borderRadius: BorderRadius.circular(12),

                                    borderSide: const BorderSide(

                                        color: Color(0xFFCBD5E1))),

                                focusedBorder: OutlineInputBorder(

                                    borderRadius: BorderRadius.circular(12),

                                    borderSide: const BorderSide(

                                        color: Color(0xFFDC2626), width: 1.5)),

                                filled: true,

                                fillColor: Colors.white,

                              ),

                              validator: (val) {

                                if (val == null || val.trim().length < 5)

                                  return 'Uraikan pelanggaran minimal 5 karakter.';

                                return null;

                              },

                            ),

                            const SizedBox(height: 18),



                            // Tindakan Langsung / Action Taken

                            const Text('Tindakan Langsung Diambil (Opsional)',

                                style: TextStyle(

                                    fontWeight: FontWeight.w800,

                                    fontSize: 13,

                                    color: Color(0xFF1E293B))),

                            const SizedBox(height: 6),

                            TextFormField(

                              controller: actionController,

                              maxLines: 2,

                              style: const TextStyle(fontSize: 13),

                              decoration: InputDecoration(

                                hintText:

                                    'Contoh: Pekerjaan dihentikan, diberikan briefing K3 langsung...',

                                hintStyle: const TextStyle(

                                    fontSize: 12, color: Color(0xFF94A3B8)),

                                contentPadding: const EdgeInsets.all(12),

                                border: OutlineInputBorder(

                                    borderRadius: BorderRadius.circular(12),

                                    borderSide: const BorderSide(

                                        color: Color(0xFFCBD5E1))),

                                enabledBorder: OutlineInputBorder(

                                    borderRadius: BorderRadius.circular(12),

                                    borderSide: const BorderSide(

                                        color: Color(0xFFCBD5E1))),

                                focusedBorder: OutlineInputBorder(

                                    borderRadius: BorderRadius.circular(12),

                                    borderSide: const BorderSide(

                                        color: Color(0xFFDC2626), width: 1.5)),

                                filled: true,

                                fillColor: Colors.white,

                              ),

                            ),

                            const SizedBox(height: 18),

                            // Foto Bukti Penindakan Pelanggaran
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Row(
                                  children: [
                                    Icon(Icons.camera_alt_outlined,
                                        size: 16, color: Color(0xFF1E293B)),
                                    SizedBox(width: 6),
                                    Text(
                                      'Foto Bukti Penindakan Pelanggaran',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13,
                                        color: Color(0xFF1E293B),
                                      ),
                                    ),
                                  ],
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'Opsional / Disarankan',
                                    style: TextStyle(
                                        fontSize: 10,
                                        color: Color(0xFF64748B),
                                        fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),

                            if (violationPhotoFile != null) ...[
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                      color: const Color(0xFFE2E8F0)),
                                  boxShadow: [
                                    BoxShadow(
                                      color:
                                          Colors.black.withValues(alpha: 0.04),
                                      blurRadius: 6,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: Image.file(
                                        violationPhotoFile!,
                                        width: 72,
                                        height: 72,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            'Foto Bukti Terlampir',
                                            style: TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 13,
                                                color: Color(0xFF0F172A)),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            violationPhotoFile!.path
                                                .split(Platform.pathSeparator)
                                                .last,
                                            style: const TextStyle(
                                                fontSize: 11,
                                                color: Color(0xFF64748B)),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          const SizedBox(height: 6),
                                          Row(
                                            children: [
                                              InkWell(
                                                onTap: () async {
                                                  final picked =
                                                      await picker.pickImage(
                                                    source: ImageSource.camera,
                                                    imageQuality: 82,
                                                    maxWidth: 1600,
                                                    maxHeight: 1600,
                                                  );
                                                  if (picked != null) {
                                                    setModalState(() {
                                                      violationPhotoFile =
                                                          File(picked.path);
                                                    });
                                                  }
                                                },
                                                child: const Padding(
                                                  padding: EdgeInsets.symmetric(
                                                      horizontal: 4,
                                                      vertical: 2),
                                                  child: Row(
                                                    children: [
                                                      Icon(Icons.refresh_rounded,
                                                          size: 14,
                                                          color: Color(
                                                              0xFF2563EB)),
                                                      SizedBox(width: 4),
                                                      Text('Ulangi',
                                                          style: TextStyle(
                                                              fontSize: 11,
                                                              color: Color(
                                                                  0xFF2563EB),
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700)),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 14),
                                              InkWell(
                                                onTap: () {
                                                  setModalState(() {
                                                    violationPhotoFile = null;
                                                  });
                                                },
                                                child: const Padding(
                                                  padding: EdgeInsets.symmetric(
                                                      horizontal: 4,
                                                      vertical: 2),
                                                  child: Row(
                                                    children: [
                                                      Icon(
                                                          Icons
                                                              .delete_outline_rounded,
                                                          size: 14,
                                                          color: Color(
                                                              0xFFDC2626)),
                                                      SizedBox(width: 4),
                                                      Text('Hapus',
                                                          style: TextStyle(
                                                              fontSize: 11,
                                                              color: Color(
                                                                  0xFFDC2626),
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700)),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ] else ...[
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: () async {
                                        final picked = await picker.pickImage(
                                          source: ImageSource.camera,
                                          imageQuality: 82,
                                          maxWidth: 1600,
                                          maxHeight: 1600,
                                        );
                                        if (picked != null) {
                                          setModalState(() {
                                            violationPhotoFile =
                                                File(picked.path);
                                          });
                                        }
                                      },
                                      icon: const Icon(Icons.camera_alt_rounded,
                                          size: 18),
                                      label: const Text('Ambil Foto',
                                          style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700)),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor:
                                            const Color(0xFF0F766E),
                                        side: const BorderSide(
                                            color: Color(0xFF0F766E),
                                            width: 1.2),
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 12),
                                        shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12)),
                                        backgroundColor:
                                            const Color(0xFFF0FDFA),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: () async {
                                        final picked = await picker.pickImage(
                                          source: ImageSource.gallery,
                                          imageQuality: 82,
                                          maxWidth: 1600,
                                          maxHeight: 1600,
                                        );
                                        if (picked != null) {
                                          setModalState(() {
                                            violationPhotoFile =
                                                File(picked.path);
                                          });
                                        }
                                      },
                                      icon: const Icon(
                                          Icons.photo_library_outlined,
                                          size: 18),
                                      label: const Text('Dari Galeri',
                                          style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700)),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor:
                                            const Color(0xFF475569),
                                        side: const BorderSide(
                                            color: Color(0xFFCBD5E1),
                                            width: 1.2),
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 12),
                                        shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12)),
                                        backgroundColor:
                                            const Color(0xFFF8FAFC),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],

                            const SizedBox(height: 24),



                            // Submit Button

                            SizedBox(

                              width: double.infinity,

                              child: ElevatedButton.icon(

                                onPressed: isSubmitting

                                    ? null

                                    : () async {

                                        if (!(formKey.currentState

                                                ?.validate() ??

                                            false)) return;

                                        if (selectedPjaList.isEmpty) {

                                          ScaffoldMessenger.of(context).showSnackBar(

                                            const SnackBar(

                                              content: Text('PJA / Pengawas Lapangan wajib dipilih minimal 1 orang.'),

                                              backgroundColor: Color(0xFFDC2626),

                                            ),

                                          );

                                          return;

                                        }

                                        setModalState(

                                            () => isSubmitting = true);

                                        HapticFeedback.mediumImpact();



                                        final selK = kriteriaList.firstWhere(

                                          (k) => k['id'] == selectedKriteriaId,

                                          orElse: () => kriteriaList.first,

                                        );

                                        final selS = sanksiList.firstWhere(

                                          (s) => s['id'] == selectedSanksiId,

                                          orElse: () => sanksiList.first,

                                        );

                                        final activeProfile =

                                            PreferenceService.getProfile();



                                        final payload = {

                                          'enforcerName':

                                              activeProfile?.namaLengkap ??

                                                  'Petugas K3',

                                          'enforcerNik':

                                              activeProfile?.noNik ?? '-',

                                          'enforcerPosition':

                                              activeProfile?.jabatan ??

                                                  activeProfile?.posisi ??

                                                  '-',

                                          'violatorNik': violatorNik,

                                          'violatorName': violatorName,

                                          'violatorCompany': violatorCompany,

                                          'violatorDepartment': violatorDept,

                                          'permitNumber': permitNumber,

                                          'idKriteria': selK['id'],

                                          'kriteriaNama': selK['nama'],

                                          'idPelanggaranJenis': selS['id'],

                                          'jenisPelanggaranNama': selS['nama'],

                                          'violationType': selK['nama'],

                                          'severity':

                                              selS['kode']?.toString() ??

                                                  'SAFETY',

                                          'violationLocation':

                                              locationController.text.trim(),

                                          if (currentGps != null) ...{
                                            'latitude': currentGps!.latitude,
                                            'longitude': currentGps!.longitude,
                                          },

                                          'violationDescription':

                                              descController.text.trim(),

                                          'actionTaken':

                                              actionController.text.trim(),

                                          'approvers': selectedPjaList,

                                          'approverNiks': selectedPjaList.map((p) => p['nik']).toList(),

                                          if (violationPhotoFile != null)

                                            'photoPath': violationPhotoFile!.path,

                                        };



                                        final res = await _api.recordPermitViolation(

                                          payload,

                                          photoFile: violationPhotoFile,

                                        );

                                        if (!mounted) return;

                                        setModalState(

                                            () => isSubmitting = false);



                                        res.fold(

                                          (err) {

                                            ScaffoldMessenger.of(context)

                                                .showSnackBar(

                                              SnackBar(

                                                content: Text(err['message']

                                                        ?.toString() ??

                                                    'Gagal mencatat pelanggaran.'),

                                                backgroundColor:

                                                    const Color(0xFFDC2626),

                                              ),

                                            );

                                          },

                                          (success) {

                                            final Map<String, dynamic> pdfData = {
                                              ...payload,
                                              if (success['data'] is Map)
                                                ...Map<String, dynamic>.from(
                                                    success['data'] as Map),
                                            };

                                            Navigator.pop(modalCtx);

                                            HapticFeedback.heavyImpact();

                                            _showViolationRecordedDialog(

                                              isQueuedOffline:

                                                  success['queuedOffline'] ==

                                                      true,

                                              violatorName: violatorName,

                                              violatorNik: violatorNik,

                                              company: violatorCompany,

                                              type: selK['nama']?.toString() ??

                                                  '-',

                                              description: descController.text.trim(),

                                              severity:

                                                  '${selS['nama']} (${selS['kode']})',

                                              location: locationController.text

                                                  .trim(),

                                              actionTaken:

                                                  actionController.text.trim(),

                                              totalApprovers: selectedPjaList.length,

                                              latitude: currentGps?.latitude,

                                              longitude: currentGps?.longitude,

                                              pdfData: pdfData,

                                            );

                                          },

                                        );

                                      },

                                style: ElevatedButton.styleFrom(

                                  backgroundColor: const Color(0xFFDC2626),

                                  foregroundColor: Colors.white,

                                  padding:

                                      const EdgeInsets.symmetric(vertical: 14),

                                  shape: RoundedRectangleBorder(

                                      borderRadius: BorderRadius.circular(14)),

                                  elevation: 2,

                                ),

                                icon: isSubmitting

                                    ? const SizedBox(

                                        width: 18,

                                        height: 18,

                                        child: CircularProgressIndicator(

                                            strokeWidth: 2,

                                            color: Colors.white),

                                      )

                                    : const Icon(Icons.send_rounded, size: 18),

                                label: Text(

                                  isSubmitting

                                      ? 'Menyimpan ke Sistem...'

                                      : 'Kirim & Catat Pelanggaran',

                                  style: const TextStyle(

                                      fontWeight: FontWeight.w800,

                                      fontSize: 14),

                                ),

                              ),

                            ),

                          ],

                        ),

                      ),

                    ),

                  ),

                ],

              ),

            );

          },

        );

      },

    );

  }



  void _showViolationRecordedDialog({

    bool isQueuedOffline = false,

    required String violatorName,

    required String violatorNik,

    required String company,

    required String type,

    String description = '',

    required String severity,

    required String location,

    required String actionTaken,

    int totalApprovers = 0,

    double? latitude,

    double? longitude,

    Map<String, dynamic>? pdfData,

  }) {

    showProfessionalSuccessSheet(

      context: context,

      title: isQueuedOffline

          ? 'Laporan Tersimpan di Perangkat'

          : 'Laporan Menunggu Persetujuan PJA',

      subtitle: isQueuedOffline

          ? 'Laporan akan dikirim otomatis saat jaringan tersedia.'

          : 'Laporan diteruskan ke $totalApprovers PJA/Pengawas Lapangan untuk verifikasi dan persetujuan sebelum resmi masuk sistem.',

      referenceNumber: (pdfData != null && pdfData['id'] != null)
          ? 'PLG-${pdfData['id'].toString().padLeft(5, '0')}'
          : 'PLG-${DateTime.now().millisecondsSinceEpoch.toString().substring(5)}',

      accentColor: const Color(0xFFDC2626),

      icon: Icons.gavel_rounded,

      statusBadgeText:

          isQueuedOffline ? 'MENUNGGU DIKIRIM' : 'PROGRES PERSETUJUAN ($totalApprovers PJA)',

      receiptItems: [

        SuccessReceiptItem(

            label: 'Karyawan Pelanggar',

            value: '$violatorName ($violatorNik)',

            isHighlight: true),

        SuccessReceiptItem(label: 'Perusahaan', value: company),

        SuccessReceiptItem(

            label: 'Kriteria Pelanggaran',

            value: (type.trim().toLowerCase() == 'other' &&
                    description.trim().isNotEmpty)
                ? '$type (${description.trim()})'
                : type,

            highlightColor: const Color(0xFFDC2626)),

        if (description.trim().isNotEmpty)
          SuccessReceiptItem(
              label: 'Uraian Pelanggaran', value: description.trim()),

        SuccessReceiptItem(

            label: 'Sanksi Disanksikan', value: severity, isHighlight: true),

        SuccessReceiptItem(

            label: 'Lokasi Kejadian',

            value: location.isEmpty ? 'Area Tambang' : location),

        if (latitude != null && longitude != null)
          SuccessReceiptItem(
              label: 'Koordinat GPS',
              value:
                  '${latitude.toStringAsFixed(6)}, ${longitude.toStringAsFixed(6)}'),

        SuccessReceiptItem(

            label: 'Tindakan Diambil',

            value: actionTaken.isEmpty

                ? 'Teguran & Pembinaan Langsung'

                : actionTaken),

      ],

      primaryButtonText: 'Selesai & Tutup',

      onSharePdf: pdfData == null
          ? null
          : () => ViolationReceiptPdfService.createAndShare(
                pdfData,
                isOfflineQueue: isQueuedOffline,
              ),

    );

  }



  void _showInputGateLogSheet(Map<String, dynamic> permitData) {

    final formKey = GlobalKey<FormState>();

    final nik = permitData['nik']?.toString() ?? '-';

    final nama = permitData['nama']?.toString() ?? '-';

    final perusahaan = permitData['perusahaan']?.toString() ?? '-';

    final departemen = permitData['departemen']?.toString() ?? '-';

    final nomorPermit = permitData['nomor']?.toString() ?? '-';



    final prefs = PreferenceService.prefs;
    final favDirKey = 'gate_fav_direction_$nik';
    final favGateKey = 'gate_fav_gate_$nik';
    final favKepKey = 'gate_fav_keperluan_$nik';
    final freqKepKey = 'gate_freq_keperluan_$nik';
    final freqGateKey = 'gate_freq_gate_$nik';

    String? favDirection = prefs?.getString(favDirKey);
    String? favGate = prefs?.getString(favGateKey);
    String? favKeperluan = prefs?.getString(favKepKey);

    Map<String, int> readFreqMap(String key) {
      final raw = prefs?.getString(key);
      if (raw == null || raw.isEmpty) return {};
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        return decoded.map((k, v) => MapEntry(k, (v as num?)?.toInt() ?? 0));
      } catch (_) {
        return {};
      }
    }

    final freqKeperluanMap = readFreqMap(freqKepKey);
    final freqGateMap = readFreqMap(freqGateKey);

    List<String> topFrequent(Map<String, int> map, {int limit = 5}) {
      final entries = map.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      return entries.take(limit).map((e) => e.key).toList();
    }

    Future<void> recordGateSmartCache(String dir, String gate, String kep) async {
      if (prefs == null) return;
      if (kep.isNotEmpty) {
        freqKeperluanMap[kep] = (freqKeperluanMap[kep] ?? 0) + 1;
        await prefs.setString(freqKepKey, jsonEncode(freqKeperluanMap));
      }
      if (gate.isNotEmpty) {
        freqGateMap[gate] = (freqGateMap[gate] ?? 0) + 1;
        await prefs.setString(freqGateKey, jsonEncode(freqGateMap));
      }
      await prefs.setString('gate_last_direction_$nik', dir);
    }

    const List<String> defaultSmartKeperluan = [
      'Cuti',
      'Belanja',
      'Bekerja',
      'Mobilisasi dan Demobilisasi',
    ];

        String selectedDirection = (favDirection == 'MASUK' || favDirection == 'KELUAR')
            ? favDirection!
            : (prefs?.getString('gate_last_direction_$nik') ?? 'MASUK'); // 'MASUK' or 'KELUAR'
    final unitController = TextEditingController();
    List<Map<String, dynamic>> availableVehicles = [];
    bool hasLoadedVehicles = false;
    bool isCheckingP2h = false;
    bool? p2hDoneToday; // null: belum dicek, true: sudah p2h hari ini, false: belum p2h hari ini
    String? p2hLastDate;
    String? p2hLastTime;
    String? p2hLastDriver;
    double? p2hLastKm;
    Timer? p2hDebounceTimer;
    String? commissioningExpired;
    String? commissioningNo;
    int? commissioningRemainingDays;

    int? getRemainingDays(String? raw) {
      if (raw == null || raw.trim().isEmpty || raw.trim() == '-' || raw.trim().toLowerCase() == 'null') return null;
      final str = raw.trim();
      DateTime? dt;
      try {
        dt = DateTime.parse(str);
      } catch (_) {
        final parts = str.split(RegExp(r'[-/]'));
        if (parts.length == 3) {
          if (parts[0].length == 4) {
            dt = DateTime(int.tryParse(parts[0]) ?? 2026, int.tryParse(parts[1]) ?? 1, int.tryParse(parts[2]) ?? 1);
          } else if (parts[2].length == 4) {
            dt = DateTime(int.tryParse(parts[2]) ?? 2026, int.tryParse(parts[1]) ?? 1, int.tryParse(parts[0]) ?? 1);
          }
        }
      }
      if (dt == null) return null;
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final target = DateTime(dt.year, dt.month, dt.day);
      return target.difference(today).inDays;
    }

    String formatCommDate(String? raw) {
      if (raw == null || raw.trim().isEmpty) return '-';
      final str = raw.trim();
      DateTime? dt;
      try {
        dt = DateTime.parse(str);
      } catch (_) {
        final parts = str.split(RegExp(r'[-/]'));
        if (parts.length == 3) {
          if (parts[0].length == 4) {
            dt = DateTime(int.tryParse(parts[0]) ?? 2026, int.tryParse(parts[1]) ?? 1, int.tryParse(parts[2]) ?? 1);
          } else if (parts[2].length == 4) {
            dt = DateTime(int.tryParse(parts[2]) ?? 2026, int.tryParse(parts[1]) ?? 1, int.tryParse(parts[0]) ?? 1);
          }
        }
      }
      if (dt == null) return raw;
      return DateFormat('dd/MM/yyyy').format(dt);
    }

    Future<void> loadVehicles(void Function(void Function()) setModalState) async {
      if (hasLoadedVehicles) return;
      hasLoadedVehicles = true;
      try {
        final cached = await _db.rawQuery('''
          SELECT code, name, type, tanggal_komisioning, commissioning_expired, commissioning_no FROM vehicle_masters 
          WHERE deleted_at IS NULL 
          ORDER BY code ASC
        ''');
        final list = <Map<String, dynamic>>[];
        for (var row in cached) {
          final code = row['code']?.toString() ?? '';
          if (code.isNotEmpty) {
            list.add({
              'noLambung': code,
              'merek': row['name']?.toString() ?? '',
              'jenisKendaraan': row['type']?.toString() ?? 'LIGHT VEHICLE',
              'commissioningExpired': (row['tanggal_komisioning'] ?? row['commissioning_expired'])?.toString() ?? '-',
              'commissioningNo': row['commissioning_no']?.toString() ?? '',
            });
          }
        }
        try {
          final p2hVehs = await _db.rawQuery('SELECT no_lambung, merek, jenis_kendaraan, tanggal_komisioning, commissioning_expired, commissioning_no FROM p2h_vehicles');
          for (var r in p2hVehs) {
            final nl = r['no_lambung']?.toString() ?? '';
            final nlKey = nl.toUpperCase().replaceAll(RegExp(r'[\s\-_]+'), '').trim();
            if (nlKey.isNotEmpty &&
                !list.any((x) =>
                    x['noLambung'].toString().toUpperCase().replaceAll(RegExp(r'[\s\-_]+'), '').trim() ==
                    nlKey)) {
              list.add({
                'noLambung': nl,
                'merek': r['merek']?.toString() ?? '',
                'jenisKendaraan': r['jenis_kendaraan']?.toString() ?? 'LIGHT VEHICLE',
                'commissioningExpired': (r['tanggal_komisioning'] ?? r['commissioning_expired'])?.toString() ?? '-',
                'commissioningNo': r['commissioning_no']?.toString() ?? '',
              });
            }
          }
        } catch (_) {}
        if (list.isNotEmpty) {
          setModalState(() {
            availableVehicles = list;
          });
        }
      } catch (e) {
        debugPrint('[GateLog] Error loading vehicles: $e');
      }
    }

    String normalizeUnitKey(String raw) =>
        raw.toUpperCase().replaceAll(RegExp(r'[\s\-_]+'), '').trim();

    String resolveCanonicalUnit(String raw) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return '';
      final targetKey = normalizeUnitKey(trimmed);
      for (final v in availableVehicles) {
        final nl = (v['noLambung'] ?? '').toString().trim();
        if (nl.isNotEmpty && normalizeUnitKey(nl) == targetKey) {
          return nl;
        }
      }
      return trimmed.toUpperCase();
    }

    Future<void> checkP2hStatus(String rawUnit, void Function(void Function()) setModalState) async {
      final cleanUnit = rawUnit.trim();
      if (cleanUnit.isEmpty) {
        setModalState(() {
          isCheckingP2h = false;
          p2hDoneToday = null;
          p2hLastDate = null;
          p2hLastTime = null;
          p2hLastDriver = null;
          p2hLastKm = null;
          commissioningExpired = null;
          commissioningNo = null;
          commissioningRemainingDays = null;
        });
        return;
      }

      final canonicalUnit = resolveCanonicalUnit(cleanUnit);
      final normKey = normalizeUnitKey(canonicalUnit);

      setModalState(() {
        isCheckingP2h = true;
      });

      final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
      bool verifiedToday = false;
      String? foundDate;
      String? foundTime;
      String? foundDriver;
      double? foundKm;

      // 1. Check local SQLite p2h_trans (normalized so IC 100007 == IC100007)
      try {
        final localRows = await _db.rawQuery('''
          SELECT date, time, nama, km FROM p2h_trans 
          WHERE REPLACE(REPLACE(REPLACE(UPPER(no_lambung), ' ', ''), '-', ''), '_', '') = ? 
          ORDER BY date DESC, time DESC, id DESC LIMIT 1
        ''', [normKey]);
        if (localRows.isNotEmpty) {
          final d = localRows.first['date']?.toString() ?? '';
          foundDate = d;
          foundTime = localRows.first['time']?.toString();
          foundDriver = localRows.first['nama']?.toString();
          foundKm = double.tryParse(localRows.first['km']?.toString() ?? '0');
          if (d.startsWith(todayStr)) {
            verifiedToday = true;
          }
        }
      } catch (_) {}

      // 2. If not verified in SQLite, check online API /p2h/last-km
      if (!verifiedToday) {
        try {
          final res = await _api.dio.get(
            '/p2h/last-km',
            queryParameters: {'noLambung': cleanUnit},
            options: Options(receiveTimeout: const Duration(seconds: 4)),
          );
          if (res.data != null && res.data is Map) {
            final lastDateApi = res.data['lastDate']?.toString();
            final lastTimeApi = res.data['lastTime']?.toString();
            final lastDriverApi = res.data['lastDriver']?.toString();
            final lastKmApi = double.tryParse(res.data['lastKm']?.toString() ?? '0');
            if (lastDateApi != null && lastDateApi.isNotEmpty) {
              foundDate = lastDateApi;
              foundTime = lastTimeApi;
              if (lastDriverApi != null && lastDriverApi.isNotEmpty) {
                foundDriver = lastDriverApi;
              }
              foundKm = lastKmApi;
              if (lastDateApi.startsWith(todayStr)) {
                verifiedToday = true;
              }
            }
          }
        } catch (_) {}
      }

      // 3. Fallback online query /p2h?noLambung=...&limit=1
      if (!verifiedToday) {
        try {
          final res = await _api.dio.get(
            '/p2h',
            queryParameters: {'noLambung': canonicalUnit, 'limit': 1},
            options: Options(receiveTimeout: const Duration(seconds: 4)),
          );
          if (res.data != null && res.data['data'] is List && (res.data['data'] as List).isNotEmpty) {
            final first = (res.data['data'] as List).first as Map;
            final nl = (first['noLambung'] ?? first['no_lambung'] ?? '').toString();
            final d = first['tanggal']?.toString() ?? '';
            if (normalizeUnitKey(nl) == normKey && d.isNotEmpty) {
              foundDate = d;
              foundTime = first['waktu']?.toString();
              foundDriver = first['nama']?.toString();
              foundKm = double.tryParse(first['kilometer']?.toString() ?? '0');
              if (d.startsWith(todayStr)) {
                verifiedToday = true;
              }
            }
          }
        } catch (_) {}
      }

      // Check commissioning info from availableVehicles or SQLite (normalized)
      String? foundExp;
      String? foundCommNo;
      final vMatch = availableVehicles.firstWhere(
        (v) => normalizeUnitKey((v['noLambung'] ?? '').toString()) == normKey,
        orElse: () => {},
      );
      if (vMatch.isNotEmpty) {
        foundExp = vMatch['commissioningExpired']?.toString();
        foundCommNo = vMatch['commissioningNo']?.toString();
      }

      if (foundExp == null || foundExp.isEmpty) {
        try {
          final vRows = await _db.rawQuery('''
            SELECT tanggal_komisioning, commissioning_expired, commissioning_no FROM vehicle_masters 
            WHERE REPLACE(REPLACE(REPLACE(UPPER(code), ' ', ''), '-', ''), '_', '') = ? LIMIT 1
          ''', [normKey]);
          if (vRows.isNotEmpty) {
            foundExp = (vRows.first['tanggal_komisioning'] ?? vRows.first['commissioning_expired'])?.toString();
            foundCommNo = vRows.first['commissioning_no']?.toString();
          }
        } catch (_) {}
      }

      final remDays = getRemainingDays(foundExp);

      setModalState(() {
        isCheckingP2h = false;
        p2hDoneToday = verifiedToday;
        p2hLastDate = foundDate;
        p2hLastTime = foundTime;
        p2hLastDriver = foundDriver;
        p2hLastKm = foundKm;
        commissioningExpired = foundExp;
        commissioningNo = foundCommNo;
        commissioningRemainingDays = remDays;
      });
    }

    void showVehiclePickerModal(
      BuildContext parentCtx,
      void Function(void Function()) parentSetState,
    ) {
      showModalBottomSheet(
        context: parentCtx,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (pickerCtx) {
          String filterCategory = 'ALL';
          String searchQuery = '';
          final searchCtrl = TextEditingController();

          return StatefulBuilder(
            builder: (ctx, setPickerState) {
              final normSearch = normalizeUnitKey(searchQuery);
              final filtered = availableVehicles.where((v) {
                final nlRaw = (v['noLambung'] ?? '').toString();
                final nl = nlRaw.toLowerCase();
                final mrk = (v['merek'] ?? '').toString().toLowerCase();
                final jns = (v['jenisKendaraan'] ?? '').toString().toUpperCase();
                final matchesSearch = nl.contains(searchQuery.toLowerCase()) ||
                    mrk.contains(searchQuery.toLowerCase()) ||
                    (normSearch.isNotEmpty && normalizeUnitKey(nlRaw).contains(normSearch));
                if (!matchesSearch) return false;
                if (filterCategory == 'ALL') return true;
                if (filterCategory == 'LV') return jns.contains('LIGHT') || nl.startsWith('lv');
                if (filterCategory == 'DT') return jns.contains('DUMP') || nl.startsWith('dt');
                if (filterCategory == 'BUS') return jns.contains('BUS') || jns.contains('MANTRIP') || nl.contains('bus');
                if (filterCategory == 'HEAVY') return jns.contains('HEAVY') || nl.startsWith('ex') || nl.startsWith('dz');
                return true;
              }).toList();

              final isCustomQuery = searchQuery.trim().isNotEmpty &&
                  !availableVehicles.any((x) => normalizeUnitKey((x['noLambung'] ?? '').toString()) == normSearch);

              return Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.85,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: Column(
                  children: [
                    Center(
                      child: Container(
                        margin: const EdgeInsets.only(top: 12, bottom: 8),
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0D9488).withValues(alpha: .12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.directions_car_rounded,
                                color: Color(0xFF0D9488), size: 20),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Pilih / Cari Unit Kendaraan',
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0F172A)),
                                ),
                                Text(
                                  'Terhubung dengan Database Master Unit P2H',
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF64748B),
                                      fontWeight: FontWeight.w500),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, color: Color(0xFF64748B)),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: TextField(
                        controller: searchCtrl,
                        autofocus: true,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search_rounded, size: 20, color: Color(0xFF0D9488)),
                          suffixIcon: searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear_rounded, size: 18),
                                  onPressed: () {
                                    searchCtrl.clear();
                                    setPickerState(() => searchQuery = '');
                                  },
                                )
                              : null,
                          hintText: 'Cari nomor lambung, tipe, atau merk...',
                          hintStyle: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: Color(0xFF0D9488), width: 1.5),
                          ),
                          filled: true,
                          fillColor: const Color(0xFFF8FAFC),
                        ),
                        onChanged: (val) => setPickerState(() => searchQuery = val),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          {'key': 'ALL', 'label': 'Semua (${availableVehicles.length})'},
                          {'key': 'LV', 'label': 'Light Vehicle (LV)'},
                          {'key': 'DT', 'label': 'Dump Truck (DT)'},
                          {'key': 'BUS', 'label': 'Bus & Mantrip'},
                          {'key': 'HEAVY', 'label': 'Alat Berat'},
                        ].map((cat) {
                          final isSel = filterCategory == cat['key'];
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(
                                cat['label']!,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: isSel ? FontWeight.w800 : FontWeight.w600,
                                  color: isSel ? Colors.white : const Color(0xFF475569),
                                ),
                              ),
                              selected: isSel,
                              selectedColor: const Color(0xFF0D9488),
                              backgroundColor: const Color(0xFFF1F5F9),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                                side: BorderSide(
                                  color: isSel ? const Color(0xFF0D9488) : const Color(0xFFE2E8F0),
                                ),
                              ),
                              onSelected: (_) => setPickerState(() => filterCategory = cat['key']!),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const Divider(height: 20, color: Color(0xFFE2E8F0)),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        children: [
                          if (isCustomQuery)
                            ListTile(
                              tileColor: const Color(0xFFF0FDFA),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: const BorderSide(color: Color(0xFF99F6E4)),
                              ),
                              leading: const CircleAvatar(
                                backgroundColor: Color(0xFF0D9488),
                                child: Icon(Icons.add_rounded, color: Colors.white, size: 20),
                              ),
                              title: Text(
                                'Gunakan Unit Manual: "${searchQuery.trim().toUpperCase()}"',
                                style: const TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0D9488)),
                              ),
                              subtitle: const Text(
                                'Klik untuk menggunakan nomor unit kustom ini',
                                style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                              ),
                              onTap: () {
                                final selected = searchQuery.trim().toUpperCase();
                                Navigator.pop(ctx);
                                unitController.text = selected;
                                checkP2hStatus(selected, parentSetState);
                              },
                            ),
                          if (filtered.isEmpty && !isCustomQuery)
                            Padding(
                              padding: const EdgeInsets.all(32),
                              child: Column(
                                children: [
                                  Icon(Icons.directions_car_outlined, size: 48, color: Colors.grey.shade400),
                                  const SizedBox(height: 12),
                                  const Text('Unit kendaraan tidak ditemukan',
                                      style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF475569))),
                                  const SizedBox(height: 4),
                                  const Text('Ketik nomor unit di atas untuk menambahkan secara bebas',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8))),
                                ],
                              ),
                            )
                          else
                            ...filtered.map((veh) {
                              final noLambung = veh['noLambung']?.toString() ?? '';
                              final merek = veh['merek']?.toString() ?? '';
                              final jenis = veh['jenisKendaraan']?.toString() ?? '';
                              return ListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                leading: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Icon(Icons.directions_car_rounded,
                                      size: 18, color: Color(0xFF334155)),
                                ),
                                title: Text(
                                  noLambung,
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                                ),
                                subtitle: Text(
                                  merek.isNotEmpty ? '$merek • $jenis' : jenis,
                                  style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Builder(
                                      builder: (_) {
                                        final expStr = veh['commissioningExpired']?.toString();
                                        final days = getRemainingDays(expStr);
                                        if (days == null) return const SizedBox.shrink();
                                        final isExp = days < 0;
                                        final isCrit = days >= 0 && days <= 14;
                                        return Container(
                                          margin: const EdgeInsets.only(right: 6),
                                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                                          decoration: BoxDecoration(
                                            color: isExp
                                                ? const Color(0xFFFEE2E2)
                                                : isCrit
                                                    ? const Color(0xFFFFEDD5)
                                                    : const Color(0xFFDCFCE7),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            isExp ? 'Exp -${days.abs()}h' : '$days h',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              color: isExp
                                                  ? const Color(0xFFDC2626)
                                                  : isCrit
                                                      ? const Color(0xFFC2410C)
                                                      : const Color(0xFF15803D),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                    const Icon(Icons.arrow_forward_ios_rounded, size: 13, color: Color(0xFFCBD5E1)),
                                  ],
                                ),
                                onTap: () {
                                  Navigator.pop(ctx);
                                  unitController.text = noLambung;
                                  checkP2hStatus(noLambung, parentSetState);
                                },
                              );
                            }),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      );
    }

    int jumlahPenumpang = 0;

    final penumpangController = TextEditingController(text: '0');

    final keperluanController = TextEditingController(text: favKeperluan ?? '');

    final posController = TextEditingController(text: (favGate != null && favGate.isNotEmpty) ? favGate : 'POS 1');

    final deviationNotesController = TextEditingController();

    bool isSubmitting = false;
    int sheetTabIdx = 0; // 0: Input, 1: Riwayat & Laporan
    bool isDeviation = false;
    final List<File> selectedPhotos = [];
    final List<String> gateOptions = <String>[
      'JETTY KM 0',
      'TERMINAL KHUSUS ISPS CODE',
      'GATE PORT FACILITY KM 0',
      'PABRIKASI CCCEI',
      'OFFICE CSK, JPC, HAP',
      'MAIN TANK KM 0',
      'POS 1',
      'POS 2',
      'POS 3',
      'GATE S.PERMAI',
      'RECEPTIONIST S.PERMAI',
      'MESS VIP S.PERMAI',
      'CAMP 13 UDU',
      'EKS KANTIN LAMA',
      'SECURITY CONTROL ROOM',
      'POS AKSES KM 13 (EXIT BUS KPP)',
      'WORKSHOP, WAREHOUSE',
      'POS KM 13,5 A',
      'POS KM 13,5 B',
      'POS KM 23',
      'MESS 45 SANGATTA',
      'DANRU (MAKO MESS 31)',
      'DRIVER PATROL',
      'POS MAWAR 5,5',
      'GATE MSF KM 31',
      'POS PANTAU SAYAP KANAN',
      'POS PANTAU SAYAP KIRI',
      'FEMALE MESS UDU KM 31',
      'GUDANG HANDAK',
      'CPP CRUSHER',
      'CPP FACILITY',
      'POS PERBATASAN GAM KM 42',
      'POS ANGGREK 2',
      'MAIN OFFICE UDU',
      'WORKSHOP UDU',
      'FUEL STORAGE UDU',
      'POS PANTAU BLOK CENTRAL',
      'MESS EKSPLORASI NEW APL',
      'POS C SBA BLOK 7',
    ];
    bool hasLoadedGates = false;
    bool hasLoadedHistory = false;
    bool isLoadingHistory = false;
    bool onlyDeviationFilter = false;
    String periodPreset = 'all'; // 'all', 'today', '7d', '30d', 'custom'
    DateTime? filterStartDate;
    DateTime? filterEndDate;
    List<Map<String, dynamic>> movementHistory = [];

    Position? currentGps;

    bool isLoadingGps = true;

    bool hasFetchedGps = false;



    showModalBottomSheet<void>(

      context: context,

      isScrollControlled: true,

      backgroundColor: Colors.transparent,

      builder: (bCtx) {

        return StatefulBuilder(

          builder: (modalCtx, setModalState) {
            loadVehicles(setModalState);

            if (!hasLoadedGates) {
              hasLoadedGates = true;
              _api.getLokasiGates().then((serverGates) {
                if (serverGates.isNotEmpty && modalCtx.mounted) {
                  setModalState(() {
                    for (final g in serverGates) {
                      if (!gateOptions.any((e) => e.toUpperCase() == g.toUpperCase())) {
                        gateOptions.add(g);
                      }
                    }
                  });
                }
              });
            }

            String activePeriodLabel() {
              switch (periodPreset) {
                case 'today':
                  return 'Hari Ini (${DateFormat('dd MMM yyyy').format(DateTime.now())})';
                case '7d':
                  return '7 Hari Terakhir';
                case '30d':
                  return '30 Hari Terakhir';
                case 'custom':
                  if (filterStartDate != null && filterEndDate != null) {
                    return '${DateFormat('dd MMM yyyy').format(filterStartDate!)} - ${DateFormat('dd MMM yyyy').format(filterEndDate!)}';
                  }
                  return 'Rentang Tanggal';
                default:
                  return 'Semua Waktu';
              }
            }

            Future<void> fetchHistory() async {
              if (!modalCtx.mounted) return;
              setModalState(() => isLoadingHistory = true);
              final rows = await _api.getPermitMovements(
                onlyDeviation: onlyDeviationFilter,
                startDate: filterStartDate,
                endDate: filterEndDate,
                limit: 300,
              );
              if (modalCtx.mounted) {
                setModalState(() {
                  movementHistory = rows;
                  isLoadingHistory = false;
                });
              }
            }

            void applyPeriodPreset(String preset) {
              final now = DateTime.now();
              final today = DateTime(now.year, now.month, now.day);
              periodPreset = preset;
              if (preset == 'today') {
                filterStartDate = today;
                filterEndDate = today;
              } else if (preset == '7d') {
                filterStartDate = today.subtract(const Duration(days: 6));
                filterEndDate = today;
              } else if (preset == '30d') {
                filterStartDate = today.subtract(const Duration(days: 29));
                filterEndDate = today;
              } else {
                filterStartDate = null;
                filterEndDate = null;
              }
              fetchHistory();
            }

            Future<void> pickCustomDateRange() async {
              final now = DateTime.now();
              final picked = await showDateRangePicker(
                context: modalCtx,
                firstDate: DateTime(2024, 1, 1),
                lastDate: now.add(const Duration(days: 1)),
                initialDateRange: (filterStartDate != null && filterEndDate != null)
                    ? DateTimeRange(start: filterStartDate!, end: filterEndDate!)
                    : DateTimeRange(
                        start: DateTime(now.year, now.month, now.day).subtract(const Duration(days: 6)),
                        end: DateTime(now.year, now.month, now.day),
                      ),
                helpText: 'Pilih Periode Tanggal Laporan',
                saveText: 'Terapkan',
                cancelText: 'Batal',
              );
              if (picked != null && modalCtx.mounted) {
                periodPreset = 'custom';
                filterStartDate = picked.start;
                filterEndDate = picked.end;
                fetchHistory();
              }
            }

            if (!hasLoadedHistory) {
              hasLoadedHistory = true;
              fetchHistory();
            }

            if (!hasFetchedGps) {

              hasFetchedGps = true;

              _getCurrentLocation().then((pos) {

                if (modalCtx.mounted) {

                  setModalState(() {

                    currentGps = pos;

                    isLoadingGps = false;

                  });

                }

              });

            }

            return Container(

              constraints: BoxConstraints(

                maxHeight: MediaQuery.of(modalCtx).size.height * 0.9,

              ),

              decoration: const BoxDecoration(

                color: Colors.white,

                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),

              ),

              child: Column(

                mainAxisSize: MainAxisSize.min,

                children: [

                  // Handle bar

                  Padding(

                    padding: const EdgeInsets.only(top: 14, bottom: 8),

                    child: Center(

                      child: Container(

                        width: 44,

                        height: 5,

                        decoration: BoxDecoration(

                          color: Colors.grey.shade300,

                          borderRadius: BorderRadius.circular(10),

                        ),

                      ),

                    ),

                  ),



                  // Header Bar

                  Padding(

                    padding:

                        const EdgeInsets.symmetric(horizontal: 24, vertical: 8),

                    child: Row(

                      mainAxisAlignment: MainAxisAlignment.spaceBetween,

                      children: [

                        Row(

                          children: [

                            Container(

                              padding: const EdgeInsets.all(8),

                              decoration: BoxDecoration(

                                color: const Color(0xFF0D9488)

                                    .withValues(alpha: .12),

                                borderRadius: BorderRadius.circular(12),

                              ),

                              child: const Icon(Icons.door_sliding_outlined,

                                  color: Color(0xFF0D9488), size: 22),

                            ),

                            const SizedBox(width: 12),

                            const Column(

                              crossAxisAlignment: CrossAxisAlignment.start,

                              children: [

                                Text(

                                  'Cek Keluar Masuk',

                                  style: TextStyle(

                                      fontSize: 17,

                                      fontWeight: FontWeight.w900,

                                      color: Color(0xFF0F172A)),

                                ),

                                Text(

                                  'Pencatatan Gerbang & Movement',

                                  style: TextStyle(

                                      fontSize: 11,

                                      color: Color(0xFF64748B),

                                      fontWeight: FontWeight.w600),

                                ),

                              ],

                            ),

                          ],

                        ),

                        IconButton(
                          onPressed: () => Navigator.pop(modalCtx),
                          icon: const Icon(Icons.close_rounded,
                              color: Color(0xFF64748B)),
                        ),

                      ],

                    ),

                  ),

                  const Divider(height: 1, color: Color(0xFFE2E8F0)),

                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setModalState(() => sheetTabIdx = 0),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              decoration: BoxDecoration(
                                color: sheetTabIdx == 0 ? const Color(0xFF0F766E) : const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Center(
                                child: Text(
                                  'Input Gerbang',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: sheetTabIdx == 0 ? Colors.white : const Color(0xFF475569),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: GestureDetector(
                            onTap: () {
                              setModalState(() => sheetTabIdx = 1);
                              fetchHistory();
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              decoration: BoxDecoration(
                                color: sheetTabIdx == 1 ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Center(
                                child: Text(
                                  'Riwayat & Laporan (${movementHistory.length})',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: sheetTabIdx == 1 ? Colors.white : const Color(0xFF475569),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  if (sheetTabIdx == 1)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Toolbar Filter Terpadu & Icon Share
                            Row(
                              children: [
                                // Segmented Status Toggle: Semua | Deviasi
                                Container(
                                  padding: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      GestureDetector(
                                        onTap: () {
                                          if (onlyDeviationFilter) {
                                            onlyDeviationFilter = false;
                                            fetchHistory();
                                          }
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                                          decoration: BoxDecoration(
                                            color: !onlyDeviationFilter ? Colors.white : Colors.transparent,
                                            borderRadius: BorderRadius.circular(8),
                                            boxShadow: !onlyDeviationFilter
                                                ? [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 3, offset: const Offset(0, 1))]
                                                : null,
                                          ),
                                          child: Text(
                                            'Semua',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                              color: !onlyDeviationFilter ? const Color(0xFF0F172A) : const Color(0xFF64748B),
                                            ),
                                          ),
                                        ),
                                      ),
                                      GestureDetector(
                                        onTap: () {
                                          if (!onlyDeviationFilter) {
                                            onlyDeviationFilter = true;
                                            fetchHistory();
                                          }
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                                          decoration: BoxDecoration(
                                            color: onlyDeviationFilter ? const Color(0xFFDC2626) : Colors.transparent,
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            'Deviasi',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                              color: onlyDeviationFilter ? Colors.white : const Color(0xFF64748B),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                // Dropdown Periode & Tanggal
                                Expanded(
                                  child: PopupMenuButton<String>(
                                    onSelected: (val) {
                                      if (val == 'custom') {
                                        pickCustomDateRange();
                                      } else {
                                        applyPeriodPreset(val);
                                      }
                                    },
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    itemBuilder: (_) => [
                                      const PopupMenuItem(value: 'all', child: Text('Semua Waktu', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
                                      const PopupMenuItem(value: 'today', child: Text('Hari Ini', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
                                      const PopupMenuItem(value: '7d', child: Text('7 Hari Terakhir', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
                                      const PopupMenuItem(value: '30d', child: Text('30 Hari Terakhir', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
                                      const PopupMenuDivider(),
                                      const PopupMenuItem(
                                        value: 'custom',
                                        child: Row(
                                          children: [
                                            Icon(Icons.date_range_rounded, size: 16, color: Color(0xFF0F766E)),
                                            SizedBox(width: 8),
                                            Text('Pilih Tanggal...', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F766E))),
                                          ],
                                        ),
                                      ),
                                    ],
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                      decoration: BoxDecoration(
                                        color: periodPreset == 'all' ? const Color(0xFFF8FAFC) : const Color(0xFFF0FDFA),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: periodPreset == 'all' ? const Color(0xFFE2E8F0) : const Color(0xFF99F6E4),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.calendar_today_rounded,
                                            size: 13,
                                            color: periodPreset == 'all' ? const Color(0xFF64748B) : const Color(0xFF0F766E),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              periodPreset == 'today'
                                                  ? 'Hari Ini'
                                                  : activePeriodLabel(),
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: periodPreset == 'all' ? const Color(0xFF334155) : const Color(0xFF0F766E),
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          const Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: Color(0xFF64748B)),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                // Icon-only Share PDF Button
                                Material(
                                  color: movementHistory.isEmpty ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A),
                                  borderRadius: BorderRadius.circular(10),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: movementHistory.isEmpty
                                        ? null
                                        : () => _shareGateMovementReportPdf(
                                              movementHistory,
                                              periodLabel: activePeriodLabel(),
                                              onlyDeviation: onlyDeviationFilter,
                                            ),
                                    child: SizedBox(
                                      width: 36,
                                      height: 36,
                                      child: Icon(
                                        Icons.share_outlined,
                                        size: 17,
                                        color: movementHistory.isEmpty ? const Color(0xFF94A3B8) : Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (!isLoadingHistory && movementHistory.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              // Ringkasan KPI Terpadu
                              Builder(
                                builder: (_) {
                                  final inCnt = movementHistory.where((r) => (r['direction'] ?? 'MASUK').toString().toUpperCase() == 'MASUK').length;
                                  final outCnt = movementHistory.where((r) => (r['direction'] ?? '').toString().toUpperCase() == 'KELUAR').length;
                                  final devCnt = movementHistory.where((r) => r['is_deviation'] == true).length;
                                  Widget kpiItem(String title, int val, Color color) {
                                    return Expanded(
                                      child: Column(
                                        children: [
                                          Text(
                                            '$val',
                                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: color),
                                          ),
                                          const SizedBox(height: 1),
                                          Text(
                                            title,
                                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
                                          ),
                                        ],
                                      ),
                                    );
                                  }

                                  return Container(
                                    padding: const EdgeInsets.symmetric(vertical: 9),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF8FAFC),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: const Color(0xFFE2E8F0)),
                                    ),
                                    child: Row(
                                      children: [
                                        kpiItem('Total', movementHistory.length, const Color(0xFF0F172A)),
                                        Container(width: 1, height: 24, color: const Color(0xFFE2E8F0)),
                                        kpiItem('Masuk', inCnt, const Color(0xFF0F766E)),
                                        Container(width: 1, height: 24, color: const Color(0xFFE2E8F0)),
                                        kpiItem('Keluar', outCnt, const Color(0xFFB45309)),
                                        Container(width: 1, height: 24, color: const Color(0xFFE2E8F0)),
                                        kpiItem('Deviasi', devCnt, const Color(0xFFDC2626)),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ],
                            const SizedBox(height: 10),
                            Expanded(
                              child: isLoadingHistory
                                  ? const Center(child: CircularProgressIndicator())
                                  : movementHistory.isEmpty
                                      ? Center(
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.all(14),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFF1F5F9),
                                                  shape: BoxShape.circle,
                                                ),
                                                child: const Icon(Icons.fact_check_outlined, size: 30, color: Color(0xFF64748B)),
                                              ),
                                              const SizedBox(height: 10),
                                              const Text(
                                                'Belum ada riwayat scan keluar/masuk.',
                                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF334155)),
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                'Periode: ${activePeriodLabel()}',
                                                style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                                              ),
                                              if (onlyDeviationFilter || periodPreset != 'all') ...[
                                                const SizedBox(height: 10),
                                                OutlinedButton.icon(
                                                  onPressed: () {
                                                    onlyDeviationFilter = false;
                                                    applyPeriodPreset('all');
                                                  },
                                                  icon: const Icon(Icons.refresh_rounded, size: 15),
                                                  label: const Text('Reset Filter', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                                                ),
                                              ],
                                            ],
                                          ),
                                        )
                                      : ListView.separated(
                                          itemCount: movementHistory.length,
                                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                                          itemBuilder: (_, idx) {
                                            final item = movementHistory[idx];
                                            final hasDev = item['is_deviation'] == true;
                                            final dir = (item['direction'] ?? 'MASUK').toString().toUpperCase();
                                            final photos = (item['photo_urls'] is List)
                                                ? (item['photo_urls'] as List).map((e) => e.toString()).toList()
                                                : <String>[];
                                            final lat = item['latitude'];
                                            final lng = item['longitude'];
                                            final unitStr = (item['nomor_unit'] ?? '').toString().trim();
                                            return Material(
                                              color: hasDev ? const Color(0xFFFEF2F2) : Colors.white,
                                              borderRadius: BorderRadius.circular(14),
                                              child: InkWell(
                                                borderRadius: BorderRadius.circular(14),
                                                onTap: () => _showMovementDetailSheet(item),
                                                child: Container(
                                                  padding: const EdgeInsets.all(13),
                                                  decoration: BoxDecoration(
                                                    borderRadius: BorderRadius.circular(14),
                                                    border: Border.all(
                                                      color: hasDev ? const Color(0xFFEF4444) : const Color(0xFFE2E8F0),
                                                      width: hasDev ? 1.3 : 1.0,
                                                    ),
                                                    boxShadow: [
                                                      BoxShadow(
                                                        color: const Color(0xFF0F172A).withValues(alpha: 0.03),
                                                        blurRadius: 8,
                                                        offset: const Offset(0, 2),
                                                      ),
                                                    ],
                                                  ),
                                                  child: Column(
                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                    children: [
                                                      Row(
                                                        children: [
                                                          Container(
                                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                            decoration: BoxDecoration(
                                                              color: dir == 'KELUAR' ? const Color(0xFFFEF3C7) : const Color(0xFFCCFBF1),
                                                              borderRadius: BorderRadius.circular(6),
                                                            ),
                                                            child: Text(
                                                              dir,
                                                              style: TextStyle(
                                                                fontSize: 9.5,
                                                                fontWeight: FontWeight.w900,
                                                                color: dir == 'KELUAR' ? const Color(0xFFB45309) : const Color(0xFF0F766E),
                                                              ),
                                                            ),
                                                          ),
                                                          if (hasDev) ...[
                                                            const SizedBox(width: 6),
                                                            Container(
                                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                              decoration: BoxDecoration(
                                                                color: const Color(0xFFDC2626),
                                                                borderRadius: BorderRadius.circular(6),
                                                              ),
                                                              child: const Text(
                                                                'DEVIASI TEMUAN',
                                                                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: Colors.white),
                                                              ),
                                                            ),
                                                          ],
                                                          const Spacer(),
                                                          Text(
                                                            _formatGateDateTime(item['created_at']),
                                                            style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                                                          ),
                                                        ],
                                                      ),
                                                      const SizedBox(height: 8),
                                                      Text(
                                                        '${item['nama'] ?? '-'} (${item['nik'] ?? '-'})',
                                                        style: TextStyle(
                                                          fontSize: 13.5,
                                                          fontWeight: FontWeight.w800,
                                                          color: hasDev ? const Color(0xFF991B1B) : const Color(0xFF0F172A),
                                                        ),
                                                      ),
                                                      const SizedBox(height: 4),
                                                      Row(
                                                        children: [
                                                          const Icon(Icons.shield_outlined, size: 13, color: Color(0xFF64748B)),
                                                          const SizedBox(width: 4),
                                                          Expanded(
                                                            child: Text(
                                                              '${item['lokasi_pos'] ?? '-'} • Unit: ${unitStr.isEmpty ? '-' : unitStr} • ${item['jumlah_penumpang'] ?? 0} org',
                                                              style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569), fontWeight: FontWeight.w500),
                                                              maxLines: 1,
                                                              overflow: TextOverflow.ellipsis,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                      if ((item['keperluan'] ?? '').toString().trim().isNotEmpty) ...[
                                                        const SizedBox(height: 2),
                                                        Text(
                                                          'Keperluan: ${item['keperluan']}',
                                                          style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569)),
                                                          maxLines: 1,
                                                          overflow: TextOverflow.ellipsis,
                                                        ),
                                                      ],
                                                      if (hasDev && (item['deviation_notes'] ?? '').toString().trim().isNotEmpty)
                                                        Container(
                                                          width: double.infinity,
                                                          margin: const EdgeInsets.only(top: 6),
                                                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                                                          decoration: BoxDecoration(
                                                            color: const Color(0xFFFEE2E2),
                                                            borderRadius: BorderRadius.circular(8),
                                                          ),
                                                          child: Text(
                                                            'Temuan: ${item['deviation_notes']}',
                                                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFDC2626)),
                                                          ),
                                                        ),
                                                      const SizedBox(height: 8),
                                                      Row(
                                                        children: [
                                                          if (lat != null && lng != null) ...[
                                                            const Icon(Icons.gps_fixed_rounded, size: 12, color: Color(0xFF64748B)),
                                                            const SizedBox(width: 3),
                                                            Text(
                                                              '${double.tryParse('$lat')?.toStringAsFixed(4) ?? lat}, ${double.tryParse('$lng')?.toStringAsFixed(4) ?? lng}',
                                                              style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                                                            ),
                                                            const SizedBox(width: 10),
                                                          ],
                                                          if (photos.isNotEmpty)
                                                            Container(
                                                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                                              decoration: BoxDecoration(
                                                                color: const Color(0xFFE0F2FE),
                                                                borderRadius: BorderRadius.circular(6),
                                                              ),
                                                              child: Row(
                                                                mainAxisSize: MainAxisSize.min,
                                                                children: [
                                                                  const Icon(Icons.photo_library_outlined, size: 11, color: Color(0xFF0284C7)),
                                                                  const SizedBox(width: 4),
                                                                  Text(
                                                                    '${photos.length} Foto',
                                                                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF0284C7)),
                                                                  ),
                                                                ],
                                                              ),
                                                            ),
                                                          const Spacer(),
                                                          const Icon(Icons.chevron_right_rounded, size: 17, color: Color(0xFF94A3B8)),
                                                        ],
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                  // Scrollable Form

                  Expanded(

                    child: SingleChildScrollView(

                      padding: EdgeInsets.only(

                        left: 24,

                        right: 24,

                        top: 16,

                        bottom: MediaQuery.of(modalCtx).viewInsets.bottom + 24,

                      ),

                      child: Form(

                        key: formKey,

                        child: Column(

                          crossAxisAlignment: CrossAxisAlignment.start,

                          children: [

                            // Worker Identity Card

                            Container(

                              padding: const EdgeInsets.all(14),

                              decoration: BoxDecoration(

                                color: const Color(0xFFF8FAFC),

                                borderRadius: BorderRadius.circular(14),

                                border:

                                    Border.all(color: const Color(0xFFE2E8F0)),

                              ),

                              child: Row(

                                children: [

                                  CircleAvatar(

                                    radius: 20,

                                    backgroundColor: const Color(0xFF0D9488)

                                        .withValues(alpha: .15),

                                    child: const Icon(

                                        Icons.person_outline_rounded,

                                        color: Color(0xFF0D9488)),

                                  ),

                                  const SizedBox(width: 12),

                                  Expanded(

                                    child: Column(

                                      crossAxisAlignment:

                                          CrossAxisAlignment.start,

                                      children: [

                                        Text(

                                          nama,

                                          style: const TextStyle(

                                              fontWeight: FontWeight.w800,

                                              fontSize: 14,

                                              color: Color(0xFF0F172A)),

                                        ),

                                        Text(

                                          'NIK: $nik • $perusahaan',

                                          style: const TextStyle(

                                              fontSize: 11,

                                              color: Color(0xFF64748B),

                                              fontWeight: FontWeight.w500),

                                        ),

                                        if (nomorPermit.isNotEmpty &&

                                            nomorPermit != '-')

                                          Text(

                                            'Permit: $nomorPermit',

                                            style: const TextStyle(

                                                fontSize: 11,

                                                color: Color(0xFF0D9488),

                                                fontWeight: FontWeight.w700),

                                          ),

                                      ],

                                    ),

                                  ),

                                  IconButton(
                                    tooltip: 'Perbarui GPS',
                                    onPressed: isLoadingGps
                                        ? null
                                        : () {
                                            setModalState(() => isLoadingGps = true);
                                            _getCurrentLocation().then((pos) {
                                              if (modalCtx.mounted) {
                                                setModalState(() {
                                                  currentGps = pos;
                                                  isLoadingGps = false;
                                                });
                                              }
                                            });
                                          },
                                    icon: const Icon(Icons.refresh_rounded, size: 18, color: Color(0xFF15803D)),
                                  ),

                                ],

                              ),

                            ),

                            const SizedBox(height: 12),



                            // Real-time GPS Location Box

                            Container(

                              padding: const EdgeInsets.symmetric(

                                  horizontal: 14, vertical: 11),

                              decoration: BoxDecoration(

                                color: const Color(0xFFF0FDF4),

                                borderRadius: BorderRadius.circular(14),

                                border:

                                    Border.all(color: const Color(0xFFBBF7D0)),

                              ),

                              child: Row(

                                children: [

                                  Container(

                                    padding: const EdgeInsets.all(6),

                                    decoration: const BoxDecoration(

                                      color: Color(0xFFDCFCE7),

                                      shape: BoxShape.circle,

                                    ),

                                    child: const Icon(Icons.my_location_rounded,

                                        size: 16, color: Color(0xFF16A34A)),

                                  ),

                                  const SizedBox(width: 10),

                                  Expanded(

                                    child: Column(

                                      crossAxisAlignment:

                                          CrossAxisAlignment.start,

                                      children: [

                                        const Text(

                                          'Lokasi GPS Titik Gerbang *',

                                          style: TextStyle(

                                              fontSize: 10.5,

                                              fontWeight: FontWeight.bold,

                                              color: Color(0xFF15803D)),

                                        ),

                                        const SizedBox(height: 2),

                                        Text(

                                          isLoadingGps

                                              ? 'Mendeteksi koordinat GPS satelit...'

                                              : currentGps != null

                                                  ? '${currentGps!.latitude.toStringAsFixed(6)}, ${currentGps!.longitude.toStringAsFixed(6)} (±${currentGps!.accuracy.toStringAsFixed(1)}m)'

                                                  : 'GPS belum terdeteksi (Gunakan lokasi Pos)',

                                          style: TextStyle(

                                            fontSize: 11.5,

                                            fontWeight: FontWeight.w700,

                                            color: currentGps != null

                                                ? const Color(0xFF166534)

                                                : const Color(0xFF94A3B8),

                                            fontFamily: currentGps != null

                                                ? 'monospace'

                                                : null,

                                          ),

                                        ),

                                      ],

                                    ),

                                  ),

                                  if (isLoadingGps)

                                    const SizedBox(

                                      width: 14,

                                      height: 14,

                                      child: CircularProgressIndicator(

                                          strokeWidth: 2,

                                          color: Color(0xFF16A34A)),

                                    )

                                  else if (currentGps != null)

                                    const Icon(Icons.check_circle_rounded,

                                        size: 16, color: Color(0xFF16A34A)),

                                ],

                              ),

                            ),

                            const SizedBox(height: 18),



                            // Arah Pergerakan (Direction Selector + Favorite Pin)
                            Row(
                              children: [
                                const Expanded(
                                  child: Text('Arah Pergerakan *',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13,
                                          color: Color(0xFF1E293B))),
                                ),
                                InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () async {
                                    final nextFav = (favDirection == selectedDirection) ? null : selectedDirection;
                                    if (nextFav == null) {
                                      await prefs?.remove(favDirKey);
                                    } else {
                                      await prefs?.setString(favDirKey, nextFav);
                                    }
                                    if (modalCtx.mounted) {
                                      setModalState(() => favDirection = nextFav);
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: favDirection == selectedDirection
                                          ? const Color(0xFFFEF3C7)
                                          : const Color(0xFFF8FAFC),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: favDirection == selectedDirection
                                            ? const Color(0xFFF59E0B)
                                            : const Color(0xFFE2E8F0),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          favDirection == selectedDirection
                                              ? Icons.star_rounded
                                              : Icons.star_outline_rounded,
                                          size: 14,
                                          color: favDirection == selectedDirection
                                              ? const Color(0xFFD97706)
                                              : const Color(0xFF64748B),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          favDirection == selectedDirection
                                              ? 'Favorit (${selectedDirection == 'MASUK' ? 'IN' : 'OUT'})'
                                              : 'Jadikan Favorit',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: favDirection == selectedDirection
                                                ? const Color(0xFFB45309)
                                                : const Color(0xFF64748B),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 8),

                            Row(

                              children: [

                                Expanded(

                                  child: InkWell(

                                    onTap: () => setModalState(

                                        () => selectedDirection = 'MASUK'),

                                    borderRadius: BorderRadius.circular(14),

                                    child: Container(

                                      padding: const EdgeInsets.symmetric(

                                          vertical: 12),

                                      decoration: BoxDecoration(

                                        color: selectedDirection == 'MASUK'

                                            ? const Color(0xFF10B981)

                                                .withValues(alpha: .12)

                                            : const Color(0xFFF8FAFC),

                                        borderRadius: BorderRadius.circular(14),

                                        border: Border.all(

                                          color: selectedDirection == 'MASUK'

                                              ? const Color(0xFF10B981)

                                              : const Color(0xFFE2E8F0),

                                          width: selectedDirection == 'MASUK'

                                              ? 2

                                              : 1,

                                        ),

                                      ),

                                      child: Row(

                                        mainAxisAlignment:

                                            MainAxisAlignment.center,

                                        children: [

                                          Icon(

                                            Icons.login_rounded,

                                            size: 18,

                                            color: selectedDirection == 'MASUK'

                                                ? const Color(0xFF059669)

                                                : const Color(0xFF64748B),

                                          ),

                                          const SizedBox(width: 8),

                                          Text(

                                            'MASUK (IN)',

                                            style: TextStyle(

                                              fontWeight: FontWeight.w900,

                                              fontSize: 13,

                                              color:

                                                  selectedDirection == 'MASUK'

                                                      ? const Color(0xFF059669)

                                                      : const Color(0xFF64748B),

                                            ),

                                          ),

                                        ],

                                      ),

                                    ),

                                  ),

                                ),

                                const SizedBox(width: 12),

                                Expanded(

                                  child: InkWell(

                                    onTap: () => setModalState(

                                        () => selectedDirection = 'KELUAR'),

                                    borderRadius: BorderRadius.circular(14),

                                    child: Container(

                                      padding: const EdgeInsets.symmetric(

                                          vertical: 12),

                                      decoration: BoxDecoration(

                                        color: selectedDirection == 'KELUAR'

                                            ? const Color(0xFFEF4444)

                                                .withValues(alpha: .14)

                                            : const Color(0xFFF8FAFC),

                                        borderRadius: BorderRadius.circular(14),

                                        border: Border.all(

                                          color: selectedDirection == 'KELUAR'

                                              ? const Color(0xFFDC2626)

                                              : const Color(0xFFE2E8F0),

                                          width: selectedDirection == 'KELUAR'

                                              ? 2

                                              : 1,

                                        ),

                                      ),

                                      child: Row(

                                        mainAxisAlignment:

                                            MainAxisAlignment.center,

                                        children: [

                                          Icon(

                                            Icons.logout_rounded,

                                            size: 18,

                                            color: selectedDirection == 'KELUAR'

                                                ? const Color(0xFFDC2626)

                                                : const Color(0xFF64748B),

                                          ),

                                          const SizedBox(width: 8),

                                          Text(

                                            'KELUAR (OUT)',

                                            style: TextStyle(

                                              fontWeight: FontWeight.w900,

                                              fontSize: 13,

                                              color:

                                                  selectedDirection == 'KELUAR'

                                                      ? const Color(0xFFDC2626)

                                                      : const Color(0xFF64748B),

                                            ),

                                          ),

                                        ],

                                      ),

                                    ),

                                  ),

                                ),

                              ],

                            ),

                            const SizedBox(height: 18),



                                                        // Input Nomor Unit & P2H Linkage
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Nomor Unit Kendaraan *',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                    color: Color(0xFF1E293B),
                                  ),
                                ),
                                InkWell(
                                  onTap: () => showVehiclePickerModal(modalCtx, setModalState),
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF0FDFA),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: const Color(0xFF99F6E4)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.list_alt_rounded, size: 14, color: Color(0xFF0D9488)),
                                        const SizedBox(width: 4),
                                        Text(
                                          availableVehicles.isNotEmpty
                                              ? 'Pilih Unit (${availableVehicles.length})'
                                              : 'Pilih Unit P2H',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF0D9488),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            TextFormField(
                              controller: unitController,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.2,
                              ),
                              decoration: InputDecoration(
                                prefixIcon: const Icon(
                                  Icons.directions_car_filled_rounded,
                                  size: 20,
                                  color: Color(0xFF0D9488),
                                ),
                                suffixIcon: unitController.text.isNotEmpty
                                    ? IconButton(
                                        icon: const Icon(Icons.clear_rounded, size: 18, color: Color(0xFF94A3B8)),
                                        onPressed: () {
                                          unitController.clear();
                                          setModalState(() {
                                            p2hDoneToday = null;
                                            p2hLastDate = null;
                                            p2hLastTime = null;
                                            p2hLastDriver = null;
                                          });
                                        },
                                      )
                                    : null,
                                hintText: 'Ketik nomor unit: DT-104, LV SMP 001, Bus...',
                                hintStyle: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: Color(0xFF0D9488), width: 1.5),
                                ),
                                filled: true,
                                fillColor: Colors.white,
                              ),
                              onChanged: (val) {
                                setModalState(() {});
                                p2hDebounceTimer?.cancel();
                                p2hDebounceTimer = Timer(const Duration(milliseconds: 500), () {
                                  if (val.trim().isNotEmpty) {
                                    checkP2hStatus(val.trim(), setModalState);
                                  } else {
                                    setModalState(() => p2hDoneToday = null);
                                  }
                                });
                              },
                              validator: (val) {
                                if (val == null || val.trim().isEmpty) return 'Nomor unit wajib diisi.';
                                return null;
                              },
                            ),

                            // Smart Auto-Correct ke Master Unit (mis. IC100007 -> IC 100007)
                            Builder(
                              builder: (_) {
                                final rawInput = unitController.text.trim();
                                if (rawInput.isEmpty) return const SizedBox.shrink();
                                final normQuery = normalizeUnitKey(rawInput);
                                final canonical = resolveCanonicalUnit(rawInput);
                                final hasCanonicalMatch = availableVehicles.any((v) =>
                                        normalizeUnitKey((v['noLambung'] ?? '').toString()) == normQuery) &&
                                    canonical.toUpperCase() != rawInput.toUpperCase();
                                if (!hasCanonicalMatch) return const SizedBox.shrink();
                                return Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: InkWell(
                                    onTap: () {
                                      unitController.text = canonical;
                                      unitController.selection = TextSelection.fromPosition(
                                        TextPosition(offset: canonical.length),
                                      );
                                      setModalState(() {});
                                      checkP2hStatus(canonical, setModalState);
                                    },
                                    borderRadius: BorderRadius.circular(10),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF0FDFA),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: const Color(0xFF99F6E4)),
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(Icons.auto_fix_high_rounded, size: 15, color: Color(0xFF0D9488)),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              'Disamakan dengan master unit: $canonical',
                                              style: const TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF0F766E),
                                              ),
                                            ),
                                          ),
                                          const Text(
                                            'Terapkan',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF0D9488),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),

                            // Rekomendasi Unit Cepat (Quick Recommendation Chips)
                            Builder(
                              builder: (_) {
                                final rawInput = unitController.text.trim();
                                final query = rawInput.toLowerCase();
                                final normQuery = normalizeUnitKey(rawInput);
                                final List<Map<String, dynamic>> suggestions;
                                if (query.isEmpty) {
                                  // Rekomendasi unit terpopuler / default
                                  suggestions = availableVehicles.take(4).toList();
                                } else {
                                  final seenKeys = <String>{};
                                  suggestions = availableVehicles.where((v) {
                                    final nlRaw = (v['noLambung'] ?? '').toString();
                                    final nlKey = normalizeUnitKey(nlRaw);
                                    final matches = nlRaw.toLowerCase().contains(query) ||
                                        (normQuery.isNotEmpty && nlKey.contains(normQuery));
                                    if (!matches || seenKeys.contains(nlKey)) return false;
                                    seenKeys.add(nlKey);
                                    return true;
                                  }).take(4).toList();
                                }
                                if (suggestions.isEmpty && query.isEmpty) return const SizedBox.shrink();

                                return Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      ...suggestions.map((v) {
                                        final nl = v['noLambung']?.toString() ?? '';
                                        final isSelected = normQuery.isNotEmpty && normQuery == normalizeUnitKey(nl);
                                        return InkWell(
                                          onTap: () {
                                            unitController.text = nl;
                                            checkP2hStatus(nl, setModalState);
                                          },
                                          borderRadius: BorderRadius.circular(8),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: isSelected ? const Color(0xFF0D9488) : const Color(0xFFF1F5F9),
                                              borderRadius: BorderRadius.circular(8),
                                              border: Border.all(
                                                color: isSelected ? const Color(0xFF0D9488) : const Color(0xFFE2E8F0),
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.directions_car_rounded,
                                                  size: 13,
                                                  color: isSelected ? Colors.white : const Color(0xFF0D9488),
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  nl,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                                    color: isSelected ? Colors.white : const Color(0xFF1E293B),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      }),
                                      InkWell(
                                        onTap: () => showVehiclePickerModal(modalCtx, setModalState),
                                        borderRadius: BorderRadius.circular(8),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF8FAFC),
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(color: const Color(0xFFCBD5E1), style: BorderStyle.solid),
                                          ),
                                          child: const Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(Icons.add_rounded, size: 13, color: Color(0xFF64748B)),
                                              SizedBox(width: 3),
                                              Text(
                                                'Cari Unit Lain',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: Color(0xFF64748B),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),

                            // NOTIFIKASI INDIKATOR STATUS P2H HARI INI
                            if (isCheckingP2h)
                              Container(
                                margin: const EdgeInsets.only(top: 10),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: const Color(0xFFE2E8F0)),
                                ),
                                child: const Row(
                                  children: [
                                    SizedBox(
                                      width: 13,
                                      height: 13,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Color(0xFF0D9488),
                                      ),
                                    ),
                                    SizedBox(width: 8),
                                    Text(
                                      'Memeriksa status P2H hari ini...',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            else if (p2hDoneToday == false)
                              Container(
                                margin: const EdgeInsets.only(top: 10),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFFBEB), // Soft Amber
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFFFCD34D)),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFFF59E0B).withValues(alpha: .10),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(5),
                                          decoration: const BoxDecoration(
                                            color: Color(0xFFFEF3C7),
                                            shape: BoxShape.circle,
                                          ),
                                          child: const Icon(
                                            Icons.warning_amber_rounded,
                                            size: 17,
                                            color: Color(0xFFD97706),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              const Text(
                                                'Unit Belum Melakukan P2H Hari Ini!',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w800,
                                                  color: Color(0xFF92400E),
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                p2hLastDate != null && p2hLastDate!.isNotEmpty
                                                    ? 'P2H Terakhir: $p2hLastDate ${p2hLastTime != null ? "($p2hLastTime)" : ""}'
                                                    : 'Belum ada data riwayat P2H untuk unit ini.',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  color: Color(0xFFB45309),
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              )
                            else if (p2hDoneToday == true)
                              Container(
                                margin: const EdgeInsets.only(top: 10),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF0FDF4),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFFBBF7D0)),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.check_circle_rounded, size: 18, color: Color(0xFF16A34A)),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            'P2H Hari Ini Terverifikasi ✓',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF166534),
                                            ),
                                          ),
                                          Text(
                                            'Status laik operasi ${p2hLastTime != null ? "pukul $p2hLastTime" : "hari ini"} ${p2hLastDriver != null ? "• Driver: $p2hLastDriver" : ""} ${p2hLastKm != null && p2hLastKm! > 0 ? "• KM ${p2hLastKm!.toStringAsFixed(0)}" : ""}',
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w500,
                                              color: Color(0xFF15803D),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                            // MASA AKTIF KOMISIONING UNIT WIDGET
                            if (unitController.text.trim().isNotEmpty && !isCheckingP2h)
                              Builder(
                                builder: (_) {
                                  final days = commissioningRemainingDays;
                                  final expDateFormatted = formatCommDate(commissioningExpired);

                                  if (days == null || commissioningExpired == null || commissioningExpired == '-' || commissioningExpired == 'null') {
                                    return const SizedBox.shrink();
                                  }

                                  final isExpired = days < 0;
                                  final isCritical = days >= 0 && days <= 14;
                                  final isWarning = days > 14 && days <= 30;

                                  final Color bgColor = isExpired
                                      ? const Color(0xFFFEF2F2)
                                      : isCritical
                                          ? const Color(0xFFFFF7ED)
                                          : isWarning
                                              ? const Color(0xFFFFFBEB)
                                              : const Color(0xFFF0FDF4);

                                  final Color borderColor = isExpired
                                      ? const Color(0xFFFCA5A5)
                                      : isCritical
                                          ? const Color(0xFFFDBA74)
                                          : isWarning
                                              ? const Color(0xFFFCD34D)
                                              : const Color(0xFFBBF7D0);

                                  final Color iconColor = isExpired
                                      ? const Color(0xFFDC2626)
                                      : isCritical
                                          ? const Color(0xFFEA580C)
                                          : isWarning
                                              ? const Color(0xFFD97706)
                                              : const Color(0xFF16A34A);

                                  final Color textColor = isExpired
                                      ? const Color(0xFF991B1B)
                                      : isCritical
                                          ? const Color(0xFF9A3412)
                                          : isWarning
                                              ? const Color(0xFF92400E)
                                              : const Color(0xFF166534);

                                  final String statusTitle = isExpired
                                      ? 'Masa Komisioning Telah HABIS!'
                                      : isCritical
                                          ? 'Masa Komisioning Kritis: Kurang $days Hari Lagi!'
                                          : isWarning
                                              ? 'Masa Komisioning: Kurang $days Hari Lagi'
                                              : 'Komisioning Aktif: Kurang $days Hari';

                                  final String subtitle = isExpired
                                      ? 'Expired sejak $expDateFormatted (${days.abs()} hari lalu). Unit tidak boleh beroperasi!'
                                      : 'Masa berlaku stiker s/d $expDateFormatted ${commissioningNo != null && commissioningNo!.isNotEmpty ? "• No: $commissioningNo" : ""}';

                                  return Container(
                                    margin: const EdgeInsets.only(top: 8),
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                    decoration: BoxDecoration(
                                      color: bgColor,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: borderColor),
                                      boxShadow: [
                                        if (isExpired || isCritical)
                                          BoxShadow(
                                            color: iconColor.withValues(alpha: .12),
                                            blurRadius: 6,
                                            offset: const Offset(0, 2),
                                          ),
                                      ],
                                    ),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(4),
                                          decoration: BoxDecoration(
                                            color: iconColor.withValues(alpha: .15),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            isExpired
                                                ? Icons.block_rounded
                                                : isCritical
                                                    ? Icons.timer_outlined
                                                    : isWarning
                                                        ? Icons.info_outline_rounded
                                                        : Icons.verified_rounded,
                                            size: 16,
                                            color: iconColor,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                children: [
                                                  Text(
                                                    statusTitle,
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight: FontWeight.w800,
                                                      color: textColor,
                                                    ),
                                                  ),
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                                    decoration: BoxDecoration(
                                                      color: iconColor,
                                                      borderRadius: BorderRadius.circular(6),
                                                    ),
                                                    child: Text(
                                                      isExpired ? 'HABIS' : 'KURANG $days HARI',
                                                      style: const TextStyle(
                                                        fontSize: 9.5,
                                                        fontWeight: FontWeight.w900,
                                                        color: Colors.white,
                                                        letterSpacing: 0.5,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                subtitle,
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w500,
                                                  color: textColor.withValues(alpha: .85),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),

                            const SizedBox(height: 18),



                            // Input Jumlah Penumpang

                            Row(

                              mainAxisAlignment: MainAxisAlignment.spaceBetween,

                              children: [

                                Row(

                                  children: [

                                    Icon(

                                      Icons.group_outlined,

                                      size: 17,

                                      color: selectedDirection == 'KELUAR'

                                          ? const Color(0xFFDC2626)

                                          : const Color(0xFF0D9488),

                                    ),

                                    const SizedBox(width: 6),

                                    Text(

                                      'Jumlah Penumpang',

                                      style: TextStyle(

                                        fontWeight: FontWeight.w800,

                                        fontSize: 13,

                                        color: selectedDirection == 'KELUAR'

                                            ? const Color(0xFFDC2626)

                                            : const Color(0xFF1E293B),

                                      ),

                                    ),

                                  ],

                                ),

                                Container(

                                  padding: const EdgeInsets.symmetric(

                                      horizontal: 8, vertical: 2.5),

                                  decoration: BoxDecoration(

                                    color: selectedDirection == 'KELUAR'

                                        ? const Color(0xFFFEF2F2)

                                        : const Color(0xFFF1F5F9),

                                    borderRadius: BorderRadius.circular(6),

                                    border: Border.all(

                                      color: selectedDirection == 'KELUAR'

                                          ? const Color(0xFFFCA5A5)

                                          : const Color(0xFFCBD5E1),

                                      width: 0.8,

                                    ),

                                  ),

                                  child: Text(

                                    selectedDirection == 'KELUAR'

                                        ? 'Keluar (OUT) Merah'

                                        : 'Di luar pengemudi',

                                    style: TextStyle(

                                      fontSize: 10,

                                      fontWeight: FontWeight.w700,

                                      color: selectedDirection == 'KELUAR'

                                          ? const Color(0xFFDC2626)

                                          : const Color(0xFF64748B),

                                    ),

                                  ),

                                ),

                              ],

                            ),

                            const SizedBox(height: 6),

                            Container(

                              padding: const EdgeInsets.symmetric(

                                  horizontal: 14, vertical: 10),

                              decoration: BoxDecoration(

                                color: selectedDirection == 'KELUAR'

                                    ? const Color(0xFFFEF2F2)

                                        .withValues(alpha: .5)

                                    : Colors.white,

                                borderRadius: BorderRadius.circular(14),

                                border: Border.all(

                                  color: selectedDirection == 'KELUAR'

                                      ? const Color(0xFFFCA5A5)

                                      : const Color(0xFFCBD5E1),

                                  width:

                                      selectedDirection == 'KELUAR' ? 1.5 : 1,

                                ),

                              ),

                              child: Column(

                                children: [

                                  Row(

                                    children: [

                                      // Decrement Button

                                      Material(

                                        color: selectedDirection == 'KELUAR'

                                            ? const Color(0xFFFEE2E2)

                                            : const Color(0xFFF1F5F9),

                                        borderRadius: BorderRadius.circular(10),

                                        child: InkWell(

                                          borderRadius:

                                              BorderRadius.circular(10),

                                          onTap: () {

                                            if (jumlahPenumpang > 0) {

                                              setModalState(() {

                                                jumlahPenumpang--;

                                                penumpangController.text =

                                                    jumlahPenumpang.toString();

                                              });

                                            }

                                          },

                                          child: Padding(

                                            padding: const EdgeInsets.all(10),

                                            child: Icon(

                                              Icons.remove_rounded,

                                              size: 20,

                                              color:

                                                  selectedDirection == 'KELUAR'

                                                      ? const Color(0xFFDC2626)

                                                      : const Color(0xFF334155),

                                            ),

                                          ),

                                        ),

                                      ),

                                      const SizedBox(width: 14),

                                      // Number Display / Input

                                      Expanded(

                                        child: Column(

                                          children: [

                                            TextFormField(

                                              controller: penumpangController,

                                              keyboardType:

                                                  TextInputType.number,

                                              textAlign: TextAlign.center,

                                              style: TextStyle(

                                                fontSize: 22,

                                                fontWeight: FontWeight.w900,

                                                color: selectedDirection ==

                                                        'KELUAR'

                                                    ? const Color(0xFFDC2626)

                                                    : const Color(0xFF0F172A),

                                              ),

                                              decoration: InputDecoration(

                                                border: InputBorder.none,

                                                isDense: true,

                                                contentPadding: EdgeInsets.zero,

                                                hintText: '0',

                                                hintStyle: TextStyle(

                                                  color: selectedDirection ==

                                                          'KELUAR'

                                                      ? const Color(0xFFF87171)

                                                      : const Color(0xFF94A3B8),

                                                ),

                                              ),

                                              onChanged: (val) {

                                                final p =

                                                    int.tryParse(val) ?? 0;

                                                setModalState(() {

                                                  jumlahPenumpang =

                                                      p < 0 ? 0 : p;

                                                });

                                              },

                                            ),

                                            Text(

                                              jumlahPenumpang == 0

                                                  ? 'Hanya Sopir/Driver (0 Penumpang)'

                                                  : '$jumlahPenumpang Orang Penumpang',

                                              style: TextStyle(

                                                fontSize: 11,

                                                fontWeight: FontWeight.w700,

                                                color: selectedDirection ==

                                                        'KELUAR'

                                                    ? const Color(0xFFDC2626)

                                                    : const Color(0xFF64748B),

                                              ),

                                            ),

                                          ],

                                        ),

                                      ),

                                      const SizedBox(width: 14),

                                      // Increment Button

                                      Material(

                                        color: selectedDirection == 'KELUAR'

                                            ? const Color(0xFFDC2626)

                                            : const Color(0xFF0D9488),

                                        borderRadius: BorderRadius.circular(10),

                                        child: InkWell(

                                          borderRadius:

                                              BorderRadius.circular(10),

                                          onTap: () {

                                            setModalState(() {

                                              jumlahPenumpang++;

                                              penumpangController.text =

                                                  jumlahPenumpang.toString();

                                            });

                                          },

                                          child: const Padding(

                                            padding: EdgeInsets.all(10),

                                            child: Icon(

                                              Icons.add_rounded,

                                              size: 20,

                                              color: Colors.white,

                                            ),

                                          ),

                                        ),

                                      ),

                                    ],

                                  ),

                                  const SizedBox(height: 10),

                                  // Quick Chips

                                  Wrap(

                                    spacing: 6,

                                    runSpacing: 6,

                                    children: [0, 1, 2, 3, 4, 5].map((count) {

                                      final isSelected =

                                          jumlahPenumpang == count;

                                      final isOut =

                                          selectedDirection == 'KELUAR';

                                      return InkWell(

                                        borderRadius: BorderRadius.circular(8),

                                        onTap: () {

                                          setModalState(() {

                                            jumlahPenumpang = count;

                                            penumpangController.text =

                                                count.toString();

                                          });

                                        },

                                        child: AnimatedContainer(

                                          duration:

                                              const Duration(milliseconds: 150),

                                          padding: const EdgeInsets.symmetric(

                                              horizontal: 10, vertical: 5),

                                          decoration: BoxDecoration(

                                            color: isSelected

                                                ? (isOut

                                                    ? const Color(0xFFDC2626)

                                                    : const Color(0xFF0D9488))

                                                : (isOut

                                                    ? const Color(0xFFFFF1F2)

                                                    : const Color(0xFFF1F5F9)),

                                            borderRadius:

                                                BorderRadius.circular(8),

                                            border: Border.all(

                                              color: isSelected

                                                  ? (isOut

                                                      ? const Color(0xFFDC2626)

                                                      : const Color(0xFF0D9488))

                                                  : (isOut

                                                      ? const Color(0xFFFECDD3)

                                                      : const Color(

                                                          0xFFE2E8F0)),

                                              width: 1,

                                            ),

                                          ),

                                          child: Text(

                                            count == 0

                                                ? 'Driver Saja (0)'

                                                : '$count Org',

                                            style: TextStyle(

                                              fontSize: 11,

                                              fontWeight: isSelected

                                                  ? FontWeight.w800

                                                  : FontWeight.w600,

                                              color: isSelected

                                                  ? Colors.white

                                                  : (isOut

                                                      ? const Color(0xFFDC2626)

                                                      : const Color(

                                                          0xFF475569)),

                                            ),

                                          ),

                                        ),

                                      );

                                    }).toList(),

                                  ),

                                ],

                              ),

                            ),

                            const SizedBox(height: 18),



                            // Input Keperluan Keluar/Masuk + Smart Chips & Favorit
                            Row(
                              children: [
                                const Expanded(
                                  child: Text('Keperluan Keluar / Masuk *',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13,
                                          color: Color(0xFF1E293B))),
                                ),
                                InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () async {
                                    final cur = keperluanController.text.trim();
                                    if (cur.isEmpty) return;
                                    final nextFav = (favKeperluan == cur) ? null : cur;
                                    if (nextFav == null) {
                                      await prefs?.remove(favKepKey);
                                    } else {
                                      await prefs?.setString(favKepKey, nextFav);
                                    }
                                    if (modalCtx.mounted) {
                                      setModalState(() => favKeperluan = nextFav);
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: (favKeperluan != null && favKeperluan == keperluanController.text.trim())
                                          ? const Color(0xFFFEF3C7)
                                          : const Color(0xFFF8FAFC),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: (favKeperluan != null && favKeperluan == keperluanController.text.trim())
                                            ? const Color(0xFFF59E0B)
                                            : const Color(0xFFE2E8F0),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          (favKeperluan != null && favKeperluan == keperluanController.text.trim())
                                              ? Icons.star_rounded
                                              : Icons.star_outline_rounded,
                                          size: 14,
                                          color: (favKeperluan != null && favKeperluan == keperluanController.text.trim())
                                              ? const Color(0xFFD97706)
                                              : const Color(0xFF64748B),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          (favKeperluan != null && favKeperluan == keperluanController.text.trim())
                                              ? 'Favorit'
                                              : 'Pin Favorit',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: (favKeperluan != null && favKeperluan == keperluanController.text.trim())
                                                ? const Color(0xFFB45309)
                                                : const Color(0xFF64748B),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 6),

                            TextFormField(

                              controller: keperluanController,

                              maxLines: 2,

                              style: const TextStyle(fontSize: 13),

                              decoration: InputDecoration(

                                prefixIcon: const Padding(

                                  padding: EdgeInsets.only(bottom: 24),

                                  child: Icon(Icons.assignment_outlined,

                                      size: 20, color: Color(0xFF0D9488)),

                                ),

                                hintText:

                                    'Contoh: Operasional Pit, Ganti Shift, Antar Logistik, Izin Pribadi...',

                                hintStyle: const TextStyle(

                                    fontSize: 12, color: Color(0xFF94A3B8)),

                                contentPadding: const EdgeInsets.symmetric(

                                    horizontal: 14, vertical: 12),

                                border: OutlineInputBorder(

                                    borderRadius: BorderRadius.circular(12),

                                    borderSide: const BorderSide(

                                        color: Color(0xFFCBD5E1))),

                                enabledBorder: OutlineInputBorder(

                                    borderRadius: BorderRadius.circular(12),

                                    borderSide: const BorderSide(

                                        color: Color(0xFFCBD5E1))),

                                focusedBorder: OutlineInputBorder(

                                    borderRadius: BorderRadius.circular(12),

                                    borderSide: const BorderSide(

                                        color: Color(0xFF0D9488), width: 1.5)),

                                filled: true,

                                fillColor: Colors.white,

                              ),

                              validator: (val) {

                                if (val == null || val.trim().isEmpty)

                                  return 'Keperluan keluar masuk wajib diisi.';

                                return null;

                              },

                            ),
                            const SizedBox(height: 8),
                            Builder(builder: (_) {
                              final smartItems = <String>[];
                              if (favKeperluan != null && favKeperluan!.trim().isNotEmpty) {
                                smartItems.add(favKeperluan!.trim());
                              }
                              for (final d in defaultSmartKeperluan) {
                                if (!smartItems.any((e) => e.toLowerCase() == d.toLowerCase())) {
                                  smartItems.add(d);
                                }
                              }
                              for (final f in topFrequent(freqKeperluanMap, limit: 4)) {
                                if (!smartItems.any((e) => e.toLowerCase() == f.toLowerCase())) {
                                  smartItems.add(f);
                                }
                              }
                              return Wrap(
                                spacing: 7,
                                runSpacing: 7,
                                children: smartItems.map((label) {
                                  final isSelected = keperluanController.text.trim().toLowerCase() == label.toLowerCase();
                                  final isFav = favKeperluan != null && favKeperluan!.trim().toLowerCase() == label.toLowerCase();
                                  final isFreq = (freqKeperluanMap[label] ?? 0) > 0 &&
                                      !defaultSmartKeperluan.any((d) => d.toLowerCase() == label.toLowerCase());
                                  return InkWell(
                                    borderRadius: BorderRadius.circular(20),
                                    onTap: () {
                                      setModalState(() => keperluanController.text = label);
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: isSelected
                                            ? const Color(0xFF0D9488)
                                            : (isFav ? const Color(0xFFFEF3C7) : const Color(0xFFF1F5F9)),
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(
                                          color: isSelected
                                              ? const Color(0xFF0F766E)
                                              : (isFav ? const Color(0xFFF59E0B) : const Color(0xFFE2E8F0)),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (isFav) ...[
                                            Icon(Icons.star_rounded, size: 13, color: isSelected ? Colors.white : const Color(0xFFD97706)),
                                            const SizedBox(width: 4),
                                          ] else if (isFreq) ...[
                                            Icon(Icons.bolt_rounded, size: 13, color: isSelected ? Colors.white : const Color(0xFF0D9488)),
                                            const SizedBox(width: 3),
                                          ],
                                          Text(
                                            label,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: isSelected
                                                  ? Colors.white
                                                  : (isFav ? const Color(0xFFB45309) : const Color(0xFF334155)),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                }).toList(),
                              );
                            }),

                            const SizedBox(height: 18),



                            // Input Lokasi Pos / Gate (Searchable Enterprise Selector + Master tbl_m_lokasi_gate)
                            Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    'Lokasi Pos / Gate *',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                      color: Color(0xFF1E293B),
                                    ),
                                  ),
                                ),
                                InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () async {
                                    final curGate = posController.text.trim();
                                    if (curGate.isEmpty) return;
                                    final nextFav = (favGate == curGate) ? null : curGate;
                                    if (nextFav == null) {
                                      await prefs?.remove(favGateKey);
                                    } else {
                                      await prefs?.setString(favGateKey, nextFav);
                                    }
                                    if (modalCtx.mounted) {
                                      setModalState(() => favGate = nextFav);
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                    margin: const EdgeInsets.only(right: 6),
                                    decoration: BoxDecoration(
                                      color: (favGate != null && favGate == posController.text.trim())
                                          ? const Color(0xFFFEF3C7)
                                          : const Color(0xFFF8FAFC),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: (favGate != null && favGate == posController.text.trim())
                                            ? const Color(0xFFF59E0B)
                                            : const Color(0xFFE2E8F0),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          (favGate != null && favGate == posController.text.trim())
                                              ? Icons.star_rounded
                                              : Icons.star_outline_rounded,
                                          size: 13.5,
                                          color: (favGate != null && favGate == posController.text.trim())
                                              ? const Color(0xFFD97706)
                                              : const Color(0xFF64748B),
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          (favGate != null && favGate == posController.text.trim())
                                              ? 'Favorit'
                                              : 'Pin Gate',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            color: (favGate != null && favGate == posController.text.trim())
                                                ? const Color(0xFFB45309)
                                                : const Color(0xFF64748B),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () async {
                                    final newGateCtrl = TextEditingController();
                                    final added = await showDialog<String>(
                                      context: modalCtx,
                                      builder: (dCtx) => AlertDialog(
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                        title: const Text('Tambah Lokasi Gate', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                                        content: TextField(
                                          controller: newGateCtrl,
                                          textCapitalization: TextCapitalization.characters,
                                          decoration: InputDecoration(
                                            hintText: 'Contoh: POS KM 50',
                                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                          ),
                                        ),
                                        actions: [
                                          TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Batal')),
                                          ElevatedButton(
                                            onPressed: () async {
                                              final val = newGateCtrl.text.trim().toUpperCase();
                                              if (val.isEmpty) return;
                                              final r = await _api.addLokasiGate(val);
                                              if (!dCtx.mounted) return;
                                              r.fold((_) => Navigator.pop(dCtx, val), (saved) => Navigator.pop(dCtx, saved));
                                            },
                                            child: const Text('Simpan'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (added != null && added.isNotEmpty && modalCtx.mounted) {
                                      setModalState(() {
                                        if (!gateOptions.any((e) => e.toUpperCase() == added.toUpperCase())) {
                                          gateOptions.add(added);
                                        }
                                        posController.text = added;
                                      });
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF0FDFA),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: const Color(0xFF99F6E4)),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.add_location_alt_outlined, size: 13.5, color: Color(0xFF0F766E)),
                                        SizedBox(width: 4),
                                        Text('Tambah Gate', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF0F766E))),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Material(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () {
                                  final gateSearchCtrl = TextEditingController();
                                  showModalBottomSheet<void>(
                                    context: modalCtx,
                                    isScrollControlled: true,
                                    backgroundColor: Colors.transparent,
                                    builder: (gCtx) => StatefulBuilder(
                                      builder: (gCtx, setGateSheetState) {
                                        final q = gateSearchCtrl.text.trim().toLowerCase();
                                        final filteredGates = q.isEmpty
                                            ? gateOptions
                                            : gateOptions.where((g) => g.toLowerCase().contains(q)).toList();
                                        final exactMatch = gateOptions.any((g) => g.toLowerCase() == q);
                                        return Container(
                                          height: MediaQuery.of(gCtx).size.height * 0.72,
                                          decoration: const BoxDecoration(
                                            color: Colors.white,
                                            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
                                          ),
                                          child: Column(
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.fromLTRB(20, 14, 14, 12),
                                                decoration: const BoxDecoration(
                                                  border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
                                                ),
                                                child: Row(
                                                  children: [
                                                    Container(
                                                      padding: const EdgeInsets.all(8),
                                                      decoration: BoxDecoration(
                                                        color: const Color(0xFFF0FDFA),
                                                        borderRadius: BorderRadius.circular(10),
                                                      ),
                                                      child: const Icon(Icons.security_rounded, size: 19, color: Color(0xFF0F766E)),
                                                    ),
                                                    const SizedBox(width: 10),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment: CrossAxisAlignment.start,
                                                        children: [
                                                          const Text(
                                                            'Pilih Lokasi Pos / Gate',
                                                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                                                          ),
                                                          Text(
                                                            '${gateOptions.length} lokasi pos terdaftar',
                                                            style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    IconButton(
                                                      onPressed: () => Navigator.pop(gCtx),
                                                      icon: const Icon(Icons.close_rounded, color: Color(0xFF475569)),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              Padding(
                                                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                                                child: TextField(
                                                  controller: gateSearchCtrl,
                                                  autofocus: true,
                                                  onChanged: (_) => setGateSheetState(() {}),
                                                  decoration: InputDecoration(
                                                    prefixIcon: const Icon(Icons.search_rounded, size: 20, color: Color(0xFF64748B)),
                                                    suffixIcon: gateSearchCtrl.text.isNotEmpty
                                                        ? IconButton(
                                                            icon: const Icon(Icons.clear_rounded, size: 18),
                                                            onPressed: () {
                                                              gateSearchCtrl.clear();
                                                              setGateSheetState(() {});
                                                            },
                                                          )
                                                        : null,
                                                    hintText: 'Cari nama pos / gate (misal: POS 1, JETTY, CPP)...',
                                                    hintStyle: const TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8)),
                                                    filled: true,
                                                    fillColor: const Color(0xFFF8FAFC),
                                                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                                    border: OutlineInputBorder(
                                                      borderRadius: BorderRadius.circular(12),
                                                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                                                    ),
                                                    enabledBorder: OutlineInputBorder(
                                                      borderRadius: BorderRadius.circular(12),
                                                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                                                    ),
                                                    focusedBorder: OutlineInputBorder(
                                                      borderRadius: BorderRadius.circular(12),
                                                      borderSide: const BorderSide(color: Color(0xFF0D9488), width: 1.4),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              if (q.isNotEmpty && !exactMatch)
                                                Padding(
                                                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                                                  child: InkWell(
                                                    borderRadius: BorderRadius.circular(10),
                                                    onTap: () async {
                                                      final newName = gateSearchCtrl.text.trim().toUpperCase();
                                                      final r = await _api.addLokasiGate(newName);
                                                      final savedName = r.fold((_) => newName, (s) => s);
                                                      if (modalCtx.mounted) {
                                                        setModalState(() {
                                                          if (!gateOptions.any((e) => e.toUpperCase() == savedName.toUpperCase())) {
                                                            gateOptions.add(savedName);
                                                          }
                                                          posController.text = savedName;
                                                        });
                                                      }
                                                      if (gCtx.mounted) Navigator.pop(gCtx);
                                                    },
                                                    child: Container(
                                                      width: double.infinity,
                                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                                      decoration: BoxDecoration(
                                                        color: const Color(0xFFF0FDFA),
                                                        borderRadius: BorderRadius.circular(10),
                                                        border: Border.all(color: const Color(0xFF99F6E4)),
                                                      ),
                                                      child: Row(
                                                        children: [
                                                          const Icon(Icons.add_circle_outline_rounded, size: 17, color: Color(0xFF0F766E)),
                                                          const SizedBox(width: 8),
                                                          Expanded(
                                                            child: Text(
                                                              'Tambahkan "${gateSearchCtrl.text.trim().toUpperCase()}" sebagai gate baru',
                                                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0F766E)),
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              Expanded(
                                                child: filteredGates.isEmpty
                                                    ? const Center(
                                                        child: Text(
                                                          'Lokasi pos/gate tidak ditemukan.',
                                                          style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                                                        ),
                                                      )
                                                    : ListView.separated(
                                                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                                                        itemCount: filteredGates.length,
                                                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                                                        itemBuilder: (_, idx) {
                                                          final gate = filteredGates[idx];
                                                          final isSelected = posController.text.trim().toUpperCase() == gate.toUpperCase();
                                                          return Material(
                                                            color: isSelected ? const Color(0xFFF0FDFA) : const Color(0xFFF8FAFC),
                                                            borderRadius: BorderRadius.circular(12),
                                                            child: InkWell(
                                                              borderRadius: BorderRadius.circular(12),
                                                              onTap: () {
                                                                setModalState(() => posController.text = gate);
                                                                Navigator.pop(gCtx);
                                                              },
                                                              child: Container(
                                                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                                                decoration: BoxDecoration(
                                                                  borderRadius: BorderRadius.circular(12),
                                                                  border: Border.all(
                                                                    color: isSelected ? const Color(0xFF0D9488) : const Color(0xFFE2E8F0),
                                                                    width: isSelected ? 1.4 : 1.0,
                                                                  ),
                                                                ),
                                                                child: Row(
                                                                  children: [
                                                                    Icon(
                                                                      Icons.location_on_outlined,
                                                                      size: 18,
                                                                      color: isSelected ? const Color(0xFF0F766E) : const Color(0xFF64748B),
                                                                    ),
                                                                    const SizedBox(width: 10),
                                                                    Expanded(
                                                                      child: Text(
                                                                        gate,
                                                                        style: TextStyle(
                                                                          fontSize: 13,
                                                                          fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                                                          color: isSelected ? const Color(0xFF0F766E) : const Color(0xFF0F172A),
                                                                        ),
                                                                      ),
                                                                    ),
                                                                    if (isSelected)
                                                                      const Icon(Icons.check_circle_rounded, size: 19, color: Color(0xFF0D9488)),
                                                                  ],
                                                                ),
                                                              ),
                                                            ),
                                                          );
                                                        },
                                                      ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                  );
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: posController.text.trim().isNotEmpty ? const Color(0xFF0D9488) : const Color(0xFFCBD5E1),
                                      width: posController.text.trim().isNotEmpty ? 1.2 : 1.0,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: const Color(0xFF0F172A).withValues(alpha: 0.03),
                                        blurRadius: 6,
                                        offset: const Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF0FDFA),
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: const Icon(Icons.security_rounded, size: 18, color: Color(0xFF0F766E)),
                                      ),
                                      const SizedBox(width: 11),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            const Text(
                                              'POS / GATE PEMERIKSAAN',
                                              style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFF64748B), letterSpacing: 0.4),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              posController.text.trim().isEmpty
                                                  ? 'Pilih lokasi pos atau gerbang...'
                                                  : posController.text.trim(),
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w800,
                                                color: posController.text.trim().isEmpty ? const Color(0xFF94A3B8) : const Color(0xFF0F172A),
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ],
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF1F5F9),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text('Pilih', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF334155))),
                                            SizedBox(width: 2),
                                            Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: Color(0xFF334155)),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Builder(builder: (_) {
                              final smartGates = <String>[];
                              if (favGate != null && favGate!.trim().isNotEmpty) {
                                smartGates.add(favGate!.trim());
                              }
                              for (final g in topFrequent(freqGateMap, limit: 4)) {
                                if (!smartGates.any((e) => e.toUpperCase() == g.toUpperCase())) {
                                  smartGates.add(g);
                                }
                              }
                              if (smartGates.isEmpty) return const SizedBox.shrink();
                              return Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Wrap(
                                  spacing: 7,
                                  runSpacing: 7,
                                  children: smartGates.map((g) {
                                    final isSelected = posController.text.trim().toUpperCase() == g.toUpperCase();
                                    final isFav = favGate != null && favGate!.trim().toUpperCase() == g.toUpperCase();
                                    return InkWell(
                                      borderRadius: BorderRadius.circular(20),
                                      onTap: () => setModalState(() => posController.text = g),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
                                        decoration: BoxDecoration(
                                          color: isSelected
                                              ? const Color(0xFF0D9488)
                                              : (isFav ? const Color(0xFFFEF3C7) : const Color(0xFFF1F5F9)),
                                          borderRadius: BorderRadius.circular(20),
                                          border: Border.all(
                                            color: isSelected
                                                ? const Color(0xFF0F766E)
                                                : (isFav ? const Color(0xFFF59E0B) : const Color(0xFFE2E8F0)),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              isFav ? Icons.star_rounded : Icons.location_on_outlined,
                                              size: 13,
                                              color: isSelected
                                                  ? Colors.white
                                                  : (isFav ? const Color(0xFFD97706) : const Color(0xFF0F766E)),
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              g,
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: isSelected
                                                    ? Colors.white
                                                    : (isFav ? const Color(0xFFB45309) : const Color(0xFF334155)),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              );
                            }),
                            const SizedBox(height: 16),

                            // Status Pemeriksaan & Temuan Deviasi (Segmented Card Profesional)
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: isDeviation ? const Color(0xFFFEF2F2) : Colors.white,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: isDeviation ? const Color(0xFFEF4444) : const Color(0xFFE2E8F0),
                                  width: isDeviation ? 1.3 : 1.0,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF0F172A).withValues(alpha: 0.03),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(7),
                                        decoration: BoxDecoration(
                                          color: isDeviation ? const Color(0xFFFEE2E2) : const Color(0xFFECFDF5),
                                          borderRadius: BorderRadius.circular(9),
                                        ),
                                        child: Icon(
                                          isDeviation ? Icons.report_problem_rounded : Icons.verified_user_rounded,
                                          size: 17,
                                          color: isDeviation ? const Color(0xFFDC2626) : const Color(0xFF059669),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      const Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Hasil Pemeriksaan Gerbang',
                                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                                            ),
                                            Text(
                                              'Tentukan apakah kendaraan & dokumen sesuai standar',
                                              style: TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                                        decoration: BoxDecoration(
                                          color: isDeviation ? const Color(0xFFDC2626) : const Color(0xFF059669),
                                          borderRadius: BorderRadius.circular(20),
                                        ),
                                        child: Text(
                                          isDeviation ? 'DEVIASI' : 'SESUAI',
                                          style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 0.4),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: isDeviation ? const Color(0xFFFEE2E2).withValues(alpha: 0.6) : const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: GestureDetector(
                                            onTap: () => setModalState(() => isDeviation = false),
                                            child: AnimatedContainer(
                                              duration: const Duration(milliseconds: 180),
                                              padding: const EdgeInsets.symmetric(vertical: 9),
                                              decoration: BoxDecoration(
                                                color: !isDeviation ? Colors.white : Colors.transparent,
                                                borderRadius: BorderRadius.circular(9),
                                                boxShadow: !isDeviation
                                                    ? [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 4, offset: const Offset(0, 1))]
                                                    : null,
                                              ),
                                              child: Row(
                                                mainAxisAlignment: MainAxisAlignment.center,
                                                children: [
                                                  Icon(
                                                    Icons.check_circle_rounded,
                                                    size: 16,
                                                    color: !isDeviation ? const Color(0xFF059669) : const Color(0xFF64748B),
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Text(
                                                    'Sesuai / Aman',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight: FontWeight.w800,
                                                      color: !isDeviation ? const Color(0xFF065F46) : const Color(0xFF64748B),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Expanded(
                                          child: GestureDetector(
                                            onTap: () => setModalState(() => isDeviation = true),
                                            child: AnimatedContainer(
                                              duration: const Duration(milliseconds: 180),
                                              padding: const EdgeInsets.symmetric(vertical: 9),
                                              decoration: BoxDecoration(
                                                color: isDeviation ? const Color(0xFFDC2626) : Colors.transparent,
                                                borderRadius: BorderRadius.circular(9),
                                                boxShadow: isDeviation
                                                    ? [BoxShadow(color: const Color(0xFFDC2626).withValues(alpha: 0.25), blurRadius: 6, offset: const Offset(0, 2))]
                                                    : null,
                                              ),
                                              child: Row(
                                                mainAxisAlignment: MainAxisAlignment.center,
                                                children: [
                                                  Icon(
                                                    Icons.warning_amber_rounded,
                                                    size: 16,
                                                    color: isDeviation ? Colors.white : const Color(0xFF64748B),
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Text(
                                                    'Ada Temuan',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight: FontWeight.w800,
                                                      color: isDeviation ? Colors.white : const Color(0xFF64748B),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (isDeviation) ...[
                                    const SizedBox(height: 12),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        for (final tag in const [
                                          'Belum P2H',
                                          'Dokumen / Permit',
                                          'Muatan Tidak Sesuai',
                                          'APD Tidak Lengkap',
                                          'Lampu / Unit Rusak',
                                        ])
                                          InkWell(
                                            borderRadius: BorderRadius.circular(20),
                                            onTap: () {
                                              final curr = deviationNotesController.text.trim();
                                              if (curr.isEmpty) {
                                                deviationNotesController.text = tag;
                                              } else if (!curr.toLowerCase().contains(tag.toLowerCase())) {
                                                deviationNotesController.text = '$curr, $tag';
                                              }
                                              setModalState(() {});
                                            },
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                borderRadius: BorderRadius.circular(20),
                                                border: Border.all(color: const Color(0xFFFCA5A5)),
                                              ),
                                              child: Text(
                                                '+ $tag',
                                                style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFFB91C1C)),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    TextFormField(
                                      controller: deviationNotesController,
                                      maxLines: 2,
                                      style: const TextStyle(fontSize: 12.5, color: Color(0xFF0F172A), fontWeight: FontWeight.w500),
                                      decoration: InputDecoration(
                                        hintText: 'Jelaskan detail temuan / deviasi (otomatis ditandai merah pada laporan & PDF)...',
                                        hintStyle: const TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
                                        filled: true,
                                        fillColor: Colors.white,
                                        contentPadding: const EdgeInsets.all(11),
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFFCA5A5))),
                                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFFCA5A5))),
                                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFDC2626), width: 1.4)),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),

                            // Lampiran Evidence (Opsional, maks 10 foto terkompresi)
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: const Color(0xFFE2E8F0)),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF0F172A).withValues(alpha: 0.03),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(7),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF0FDFA),
                                          borderRadius: BorderRadius.circular(9),
                                        ),
                                        child: const Icon(Icons.photo_camera_back_outlined, size: 17, color: Color(0xFF0F766E)),
                                      ),
                                      const SizedBox(width: 10),
                                      const Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Lampiran Evidence',
                                              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: Color(0xFF0F172A)),
                                            ),
                                            Text(
                                              'Opsional • Dokumentasi kendaraan, muatan, atau temuan',
                                              style: TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                                        decoration: BoxDecoration(
                                          color: selectedPhotos.isNotEmpty ? const Color(0xFFCCFBF1) : const Color(0xFFF1F5F9),
                                          borderRadius: BorderRadius.circular(20),
                                        ),
                                        child: Text(
                                          '${selectedPhotos.length}/10 Foto',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: selectedPhotos.isNotEmpty ? const Color(0xFF0F766E) : const Color(0xFF475569),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  SizedBox(
                                    width: double.infinity,
                                    child: ElevatedButton.icon(
                                      onPressed: selectedPhotos.length >= 10
                                          ? null
                                          : () {
                                              showModalBottomSheet<void>(
                                                context: modalCtx,
                                                shape: const RoundedRectangleBorder(
                                                  borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
                                                ),
                                                builder: (pickCtx) => SafeArea(
                                                  child: Padding(
                                                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                                                    child: Column(
                                                      mainAxisSize: MainAxisSize.min,
                                                      children: [
                                                        const Text(
                                                          'Tambah Evidence Foto',
                                                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                                                        ),
                                                        const SizedBox(height: 10),
                                                        ListTile(
                                                          leading: const CircleAvatar(
                                                            backgroundColor: Color(0xFFF0FDFA),
                                                            child: Icon(Icons.camera_alt_rounded, color: Color(0xFF0F766E)),
                                                          ),
                                                          title: const Text('Ambil Foto dari Kamera', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                                                          onTap: () async {
                                                            Navigator.pop(pickCtx);
                                                            final picked = await ImagePicker().pickImage(
                                                              source: ImageSource.camera,
                                                              imageQuality: 70,
                                                              maxWidth: 1280,
                                                              maxHeight: 1280,
                                                            );
                                                            if (picked != null && modalCtx.mounted) {
                                                              setModalState(() => selectedPhotos.add(File(picked.path)));
                                                            }
                                                          },
                                                        ),
                                                        ListTile(
                                                          leading: const CircleAvatar(
                                                            backgroundColor: Color(0xFFEFF6FF),
                                                            child: Icon(Icons.photo_library_rounded, color: Color(0xFF2563EB)),
                                                          ),
                                                          title: const Text('Pilih dari Galeri (Multi-Foto)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                                                          onTap: () async {
                                                            Navigator.pop(pickCtx);
                                                            final picks = await ImagePicker().pickMultiImage(
                                                              imageQuality: 70,
                                                              maxWidth: 1280,
                                                              maxHeight: 1280,
                                                            );
                                                            if (picks.isNotEmpty && modalCtx.mounted) {
                                                              setModalState(() {
                                                                for (final p in picks) {
                                                                  if (selectedPhotos.length < 10) selectedPhotos.add(File(p.path));
                                                                }
                                                              });
                                                            }
                                                          },
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              );
                                            },
                                      icon: const Icon(Icons.add_a_photo_outlined, size: 17),
                                      label: const Text(
                                        'Tambah Evidence',
                                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                                      ),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(0xFFF0FDFA),
                                        foregroundColor: const Color(0xFF0F766E),
                                        elevation: 0,
                                        padding: const EdgeInsets.symmetric(vertical: 11),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(12),
                                          side: const BorderSide(color: Color(0xFF99F6E4)),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (selectedPhotos.isNotEmpty) ...[
                                    const SizedBox(height: 10),
                                    SizedBox(
                                      height: 76,
                                      child: ListView.separated(
                                        scrollDirection: Axis.horizontal,
                                        itemCount: selectedPhotos.length,
                                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                                        itemBuilder: (_, idx) => Stack(
                                          children: [
                                            ClipRRect(
                                              borderRadius: BorderRadius.circular(10),
                                              child: Image.file(selectedPhotos[idx], width: 76, height: 76, fit: BoxFit.cover),
                                            ),
                                            Positioned(
                                              top: 2,
                                              right: 2,
                                              child: GestureDetector(
                                                onTap: () => setModalState(() => selectedPhotos.removeAt(idx)),
                                                child: Container(
                                                  padding: const EdgeInsets.all(2),
                                                  decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                                                  child: const Icon(Icons.close, size: 14, color: Colors.white),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),

                            const SizedBox(height: 20),



                            // Submit Button

                            SizedBox(

                              width: double.infinity,

                              child: ElevatedButton.icon(

                                onPressed: isSubmitting

                                    ? null

                                    : () async {

                                        if (!(formKey.currentState

                                                ?.validate() ??

                                            false)) return;

                                        setModalState(

                                            () => isSubmitting = true);

                                        HapticFeedback.mediumImpact();



                                        final uploadedUrls = <String>[];
                                        for (final f in selectedPhotos.take(10)) {
                                          final u = await _api.uploadGateMovementPhoto(f);
                                          if (u != null && u.isNotEmpty) uploadedUrls.add(u);
                                        }

                                        final gpsStr = currentGps != null

                                            ? '${currentGps!.latitude.toStringAsFixed(6)}, ${currentGps!.longitude.toStringAsFixed(6)}'

                                            : null;



                                        final payload = {

                                          'nik': nik,

                                          'nama': nama,

                                          'perusahaan': perusahaan,

                                          'departemen': departemen,

                                          'nomorPermit': nomorPermit,

                                          'direction': selectedDirection,

                                          'nomorUnit':

                                              resolveCanonicalUnit(unitController.text),

                                          'jumlahPenumpang': jumlahPenumpang,

                                          'jumlah_penumpang': jumlahPenumpang,

                                          'keperluan':

                                              keperluanController.text.trim(),

                                          'lokasiPos':

                                              posController.text.trim(),

                                          'latitude': currentGps?.latitude,

                                          'longitude': currentGps?.longitude,

                                          'detilLokasi': gpsStr != null

                                              ? 'Pos: ${posController.text.trim()} [GPS: $gpsStr]'

                                              : posController.text.trim(),

                                          'photoUrls': uploadedUrls,

                                          'isDeviation': isDeviation,

                                          'deviationNotes': deviationNotesController.text.trim(),

                                        };



                                        final res = await _api

                                            .recordPermitMovement(payload);

                                        if (!mounted) return;

                                        setModalState(

                                            () => isSubmitting = false);



                                        res.fold(

                                          (err) {

                                            ScaffoldMessenger.of(context)

                                                .showSnackBar(

                                              SnackBar(

                                                content: Text(err['message']

                                                        ?.toString() ??

                                                    'Gagal mencatat log keluar masuk.'),

                                                backgroundColor:

                                                    const Color(0xFFDC2626),

                                              ),

                                            );

                                          },

                                          (success) {
                                            recordGateSmartCache(
                                              selectedDirection,
                                              posController.text.trim(),
                                              keperluanController.text.trim(),
                                            );
                                            Navigator.pop(modalCtx);

                                            HapticFeedback.heavyImpact();

                                            _showMovementRecordedDialog(

                                              nama: nama,

                                              nik: nik,

                                              perusahaan: perusahaan,

                                              departemen: departemen,

                                              direction: selectedDirection,

                                              unit: unitController.text.trim(),

                                              keperluan: keperluanController

                                                  .text

                                                  .trim(),

                                              jumlahPenumpang: jumlahPenumpang,

                                              lokasiDetail: gpsStr != null

                                                  ? '$gpsStr (${posController.text.trim()})'

                                                  : posController.text.trim(),
                                                isP2hDone: p2hDoneToday,
                                                commissioningText: commissioningRemainingDays != null
                                                    ? (commissioningRemainingDays! < 0
                                                        ? 'EXPIRED (${commissioningRemainingDays!.abs()} hari lalu)'
                                                        : 'Aktif (Sisa $commissioningRemainingDays hari)')
                                                    : null,

                                            );

                                          },

                                        );

                                      },

                                style: ElevatedButton.styleFrom(

                                  backgroundColor: selectedDirection == 'KELUAR'

                                      ? const Color(0xFFDC2626)

                                      : const Color(0xFF0D9488),

                                  foregroundColor: Colors.white,

                                  padding:

                                      const EdgeInsets.symmetric(vertical: 14),

                                  shape: RoundedRectangleBorder(

                                      borderRadius: BorderRadius.circular(14)),

                                  elevation: 2,

                                ),

                                icon: isSubmitting

                                    ? const SizedBox(

                                        width: 18,

                                        height: 18,

                                        child: CircularProgressIndicator(

                                            strokeWidth: 2,

                                            color: Colors.white),

                                      )

                                    : Icon(

                                        selectedDirection == 'KELUAR'

                                            ? Icons.logout_rounded

                                            : Icons.login_rounded,

                                        size: 20),

                                label: Text(

                                  isSubmitting

                                      ? (selectedDirection == 'KELUAR'

                                          ? 'Menyimpan Log Keluar...'

                                          : 'Menyimpan Log Masuk...')

                                      : (selectedDirection == 'KELUAR'

                                          ? 'Simpan Data Keluar (OUT)'

                                          : 'Simpan Data Masuk (IN)'),

                                  style: const TextStyle(

                                      fontWeight: FontWeight.w800,

                                      fontSize: 14),

                                ),

                              ),

                            ),

                          ],

                        ),

                      ),

                    ),

                  ),

                ],

              ),

            );

          },

        );

      },

    );

  }



  void _showMovementRecordedDialog({

    required String nama,

    required String nik,

    required String perusahaan,

    required String departemen,

    required String direction,

    required String unit,

    required String keperluan,

    required int jumlahPenumpang,

    String? lokasiDetail,

    bool? isP2hDone,
    String? commissioningText,
  }) {

    final isMasuk = direction == 'MASUK';

    showProfessionalSuccessSheet(

      context: context,

      title: isMasuk

          ? 'Check-In Masuk Tambang Berhasil!'

          : 'Check-Out Keluar Tambang Berhasil!',

      subtitle:

          'Pergerakan keluar/masuk gerbang telah resmi tercatat di sistem Security Gate Management.',

      referenceNumber:

          '${isMasuk ? "GATE-IN" : "GATE-OUT"}-${DateTime.now().millisecondsSinceEpoch.toString().substring(6)}',

      accentColor: isMasuk ? const Color(0xFF0D9488) : const Color(0xFFDC2626),

      icon: isMasuk ? Icons.door_sliding_outlined : Icons.logout_rounded,

      statusBadgeText: isMasuk ? 'LOG MASUK TERSIMPAN' : 'LOG KELUAR TERSIMPAN',

      receiptItems: [

        SuccessReceiptItem(

            label: 'Nama Karyawan', value: '$nama ($nik)', isHighlight: true),

        SuccessReceiptItem(

            label: 'Perusahaan / Dept', value: '$perusahaan ($departemen)'),

        SuccessReceiptItem(

          label: 'Arah Gerbang',

          value: isMasuk ? 'MASUK TAMBANG (IN)' : 'KELUAR TAMBANG (OUT)',

          isHighlight: true,

          highlightColor:

              isMasuk ? const Color(0xFF0D9488) : const Color(0xFFDC2626),

        ),

        SuccessReceiptItem(

            label: 'Unit Kendaraan', value: unit, isHighlight: true),
        if (isP2hDone != null)
          SuccessReceiptItem(
            label: 'Status P2H Unit',
            value: isP2hDone
                ? 'Terverifikasi (Laik Operasi)'
                : 'Belum P2H Hari Ini (Perlu Inspeksi)',
            isHighlight: true,
            highlightColor: isP2hDone ? const Color(0xFF16A34A) : const Color(0xFFD97706),
          ),
        if (commissioningText != null)
          SuccessReceiptItem(
            label: 'Masa Komisioning',
            value: commissioningText,
            isHighlight: commissioningText.contains('EXPIRED'),
            highlightColor: commissioningText.contains('EXPIRED')
                ? const Color(0xFFDC2626)
                : const Color(0xFF16A34A),
          ),

        SuccessReceiptItem(

            label: 'Penumpang',

            value: jumlahPenumpang == 0

                ? '0 (Hanya Sopir)'

                : '$jumlahPenumpang Orang Penumpang'),

        SuccessReceiptItem(

            label: 'Keperluan',

            value: keperluan.isEmpty ? 'Tugas Operasional' : keperluan),

        if (lokasiDetail != null && lokasiDetail.isNotEmpty)

          SuccessReceiptItem(label: 'Pos / Lokasi GPS', value: lokasiDetail),

      ],

      primaryButtonText: 'Selesai & Tutup',

    );

  }



  void _showEventQrModal(Map<String, dynamic> event) {

    final token = event['qr_token']?.toString() ?? '';

    final name = event['event_name']?.toString() ?? 'Acara K3';

    final location = event['event_location']?.toString() ?? '-';

    final startAt = event['start_at']?.toString() ?? '';

    final endAt = event['end_at']?.toString() ?? '';



    showModalBottomSheet<void>(

      context: context,

      isScrollControlled: true,

      backgroundColor: Colors.transparent,

      builder: (ctx) => Container(

        decoration: const BoxDecoration(

          color: Colors.white,

          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),

        ),

        padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),

        child: Column(

          mainAxisSize: MainAxisSize.min,

          children: [

            Container(

              width: 44,

              height: 5,

              decoration: BoxDecoration(

                color: Colors.grey.shade300,

                borderRadius: BorderRadius.circular(10),

              ),

            ),

            const SizedBox(height: 18),

            Row(

              children: [

                Container(

                  padding: const EdgeInsets.all(8),

                  decoration: BoxDecoration(

                    color: const Color(0xFF0284C7).withValues(alpha: .12),

                    borderRadius: BorderRadius.circular(10),

                  ),

                  child: const Icon(Icons.qr_code_2_rounded,

                      color: Color(0xFF0284C7), size: 22),

                ),

                const SizedBox(width: 12),

                Expanded(

                  child: Column(

                    crossAxisAlignment: CrossAxisAlignment.start,

                    children: [

                      Text(

                        name,

                        style: const TextStyle(

                          fontSize: 15,

                          fontWeight: FontWeight.w800,

                          color: Color(0xFF0F172A),

                        ),

                      ),

                      const SizedBox(height: 2),

                      Text(

                        location,

                        style: const TextStyle(

                            fontSize: 12, color: Color(0xFF64748B)),

                      ),

                    ],

                  ),

                ),

              ],

            ),

            const SizedBox(height: 20),



            // QR Image Frame

            Container(

              padding: const EdgeInsets.all(20),

              decoration: BoxDecoration(

                color: const Color(0xFFF8FAFC),

                borderRadius: BorderRadius.circular(24),

                border: Border.all(color: const Color(0xFFE2E8F0)),

                boxShadow: [

                  BoxShadow(

                    color: Colors.black.withValues(alpha: .04),

                    blurRadius: 16,

                    offset: const Offset(0, 8),

                  ),

                ],

              ),

              child: Column(

                children: [

                  Container(

                    decoration: BoxDecoration(

                      color: Colors.white,

                      borderRadius: BorderRadius.circular(16),

                      boxShadow: [

                        BoxShadow(

                          color: Colors.black.withValues(alpha: .05),

                          blurRadius: 10,

                          offset: const Offset(0, 4),

                        ),

                      ],

                    ),

                    padding: const EdgeInsets.all(12),

                    child: QrImageView(

                      data: token,

                      version: QrVersions.auto,

                      size: 220,

                      gapless: false,

                      backgroundColor: Colors.white,

                    ),

                  ),

                  const SizedBox(height: 14),

                  Row(

                    mainAxisAlignment: MainAxisAlignment.center,

                    children: [

                      const Icon(Icons.access_time_rounded,

                          size: 14, color: Color(0xFF64748B)),

                      const SizedBox(width: 6),

                      Text(

                        '${_formatTime(startAt)} - ${_formatTime(endAt)} WITA',

                        style: const TextStyle(

                          fontSize: 12,

                          fontWeight: FontWeight.w700,

                          color: Color(0xFF334155),

                        ),

                      ),

                    ],

                  ),

                ],

              ),

            ),

            const SizedBox(height: 22),



            Row(

              children: [

                Expanded(

                  child: OutlinedButton.icon(

                    style: OutlinedButton.styleFrom(

                      padding: const EdgeInsets.symmetric(vertical: 14),

                      shape: RoundedRectangleBorder(

                          borderRadius: BorderRadius.circular(14)),

                      side: const BorderSide(color: Color(0xFFCBD5E1)),

                    ),

                    onPressed: () async {

                      await Clipboard.setData(ClipboardData(text: token));

                      if (!ctx.mounted) return;

                      ScaffoldMessenger.of(ctx).showSnackBar(

                        const SnackBar(

                            content: Text('Token QR Acara disalin.')),

                      );

                    },

                    icon: const Icon(Icons.copy_rounded, size: 18),

                    label: const Text('Salin Token',

                        style: TextStyle(fontWeight: FontWeight.w700)),

                  ),

                ),

                const SizedBox(width: 12),

                Expanded(

                  child: ElevatedButton(

                    style: ElevatedButton.styleFrom(

                      backgroundColor: const Color(0xFF0284C7),

                      foregroundColor: Colors.white,

                      padding: const EdgeInsets.symmetric(vertical: 14),

                      elevation: 0,

                      shape: RoundedRectangleBorder(

                          borderRadius: BorderRadius.circular(14)),

                    ),

                    onPressed: () => Navigator.pop(ctx),

                    child: const Text('Tutup',

                        style: TextStyle(fontWeight: FontWeight.w800)),

                  ),

                ),

              ],

            ),

          ],

        ),

      ),

    );

  }



  String _formatDateTime(String? raw) {

    if (raw == null || raw.isEmpty) return '-';

    try {

      final dt = DateTime.parse(raw);

      return DateFormat('dd MMM yyyy, HH:mm').format(dt);

    } catch (_) {

      return raw;

    }

  }



  String _formatTime(String? raw) {

    if (raw == null || raw.isEmpty) return '-';

    try {

      final dt = DateTime.parse(raw);

      return DateFormat('HH:mm').format(dt);

    } catch (_) {

      return raw;

    }

  }



  String _formatAttendedDate(String? raw) {

    if (raw == null || raw.isEmpty) return 'Tercatat';

    try {

      final dt = DateTime.parse(raw);

      final now = DateTime.now();

      if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {

        return '${DateFormat('HH:mm').format(dt)} WITA';

      }

      return DateFormat('dd MMM, HH:mm').format(dt);

    } catch (_) {

      return raw;

    }

  }



  void _showAttendanceProofModal(Map<String, dynamic> item) {

    final name = item['event_name']?.toString() ?? 'Acara K3';

    final location = item['event_location']?.toString() ?? '-';

    final attendedAt = item['attended_at']?.toString() ?? '-';

    final totalAttendees = item['total_attendees'] ?? 0;



    showModalBottomSheet(

      context: context,

      isScrollControlled: true,

      backgroundColor: Colors.transparent,

      builder: (ctx) => Container(

        decoration: const BoxDecoration(

          color: Colors.white,

          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),

        ),

        padding: const EdgeInsets.fromLTRB(24, 20, 24, 30),

        child: Column(

          mainAxisSize: MainAxisSize.min,

          children: [

            Container(

              width: 44,

              height: 4,

              decoration: BoxDecoration(

                color: const Color(0xFFCBD5E1),

                borderRadius: BorderRadius.circular(2),

              ),

            ),

            const SizedBox(height: 18),

            Container(

              width: 60,

              height: 60,

              decoration: BoxDecoration(

                color: const Color(0xFF10B981).withValues(alpha: .12),

                shape: BoxShape.circle,

              ),

              child: const Icon(Icons.verified_rounded,

                  size: 36, color: Color(0xFF10B981)),

            ),

            const SizedBox(height: 12),

            const Text(

              'Bukti Kehadiran K3',

              style: TextStyle(

                fontSize: 18,

                fontWeight: FontWeight.w800,

                color: Color(0xFF0F172A),

              ),

            ),

            const SizedBox(height: 4),

            const Text(

              'Kehadiran Anda telah terekam resmi di sistem SAP.',

              style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),

              textAlign: TextAlign.center,

            ),

            const SizedBox(height: 20),

            Container(

              padding: const EdgeInsets.all(16),

              decoration: BoxDecoration(

                color: const Color(0xFFF8FAFC),

                borderRadius: BorderRadius.circular(16),

                border: Border.all(color: const Color(0xFFE2E8F0)),

              ),

              child: Column(

                children: [

                  _buildProofRow('Kegiatan', name, isBold: true),

                  const Divider(height: 20, color: Color(0xFFE2E8F0)),

                  _buildProofRow('Waktu Hadir', _formatDateTime(attendedAt),

                      color: const Color(0xFF059669)),

                  const Divider(height: 20, color: Color(0xFFE2E8F0)),

                  _buildProofRow('Lokasi', location),

                  const Divider(height: 20, color: Color(0xFFE2E8F0)),

                  _buildProofRow('Total Hadir', '$totalAttendees Peserta'),

                ],

              ),

            ),

            const SizedBox(height: 20),

            SizedBox(

              width: double.infinity,

              child: FilledButton(

                style: FilledButton.styleFrom(

                  backgroundColor: const Color(0xFF0F172A),

                  padding: const EdgeInsets.symmetric(vertical: 14),

                  shape: RoundedRectangleBorder(

                      borderRadius: BorderRadius.circular(14)),

                ),

                onPressed: () => Navigator.pop(ctx),

                child: const Text('Tutup',

                    style: TextStyle(fontWeight: FontWeight.w800)),

              ),

            ),

          ],

        ),

      ),

    );

  }



  Widget _buildProofRow(String label, String value,

      {bool isBold = false, Color? color}) {

    return Row(

      crossAxisAlignment: CrossAxisAlignment.start,

      children: [

        SizedBox(

          width: 90,

          child: Text(

            label,

            style: const TextStyle(

                fontSize: 12,

                color: Color(0xFF64748B),

                fontWeight: FontWeight.w600),

          ),

        ),

        Expanded(

          child: Text(

            value,

            textAlign: TextAlign.right,

            style: TextStyle(

              fontSize: 12,

              fontWeight: isBold ? FontWeight.w800 : FontWeight.w700,

              color: color ?? const Color(0xFF0F172A),

            ),

          ),

        ),

      ],

    );

  }



  List<Map<String, dynamic>> get _filteredEvents {

    final now = DateTime.now();

    final q = _eventSearchQuery.trim().toLowerCase();



    return _events.where((e) {

      if (q.isNotEmpty) {

        final name = (e['event_name'] ?? '').toString().toLowerCase();

        final loc = (e['event_location'] ?? '').toString().toLowerCase();

        final desc = (e['event_description'] ?? '').toString().toLowerCase();

        if (!name.contains(q) && !loc.contains(q) && !desc.contains(q)) {

          return false;

        }

      }



      if (_eventFilter == 'all') return true;



      final start = DateTime.tryParse(e['start_at']?.toString() ?? '');

      final end = DateTime.tryParse(e['end_at']?.toString() ?? '');

      final isAttended = e['is_attended'] == true;

      final isToday = e['is_today'] == true ||

          (start != null &&

              start.year == now.year &&

              start.month == now.month &&

              start.day == now.day) ||

          (end != null &&

              end.year == now.year &&

              end.month == now.month &&

              end.day == now.day);

      final isOngoing = e['is_ongoing'] == true ||

          e['status_state'] == 'ongoing' ||

          e['status_state'] == 'late_allowed' ||

          (start != null &&

              end != null &&

              now.isAfter(start) &&

              now.isBefore(end.add(const Duration(hours: 12))));



      if (_eventFilter == 'today') return isToday;

      if (_eventFilter == 'ongoing') return isOngoing;

      if (_eventFilter == 'attended') return isAttended;

      return true;

    }).toList();

  }



  @override

  Widget build(BuildContext context) {

    final isDark = _selectedTab == 0;

    return Scaffold(

      backgroundColor:

          isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),

      body: SafeArea(

        bottom: false,

        child: Column(

          children: [

            _buildTopAppBar(isDark),

            Expanded(

              child: _selectedTab == 0
                  ? _buildScannerView()
                  : (_selectedTab == 1
                      ? _buildEventsView()
                      : ((_canScanPermitPelanggaran || _hasViolationHistory)
                          ? ViolationQueuePage(
                              embedded: true,
                              initialIndex: _pendingPjaCount > 0 ? 1 : 0,
                            )
                          : _buildEventsView())),

            ),

          ],

        ),

      ),

    );

  }



  Widget _buildTopAppBar(bool isDark) {

    return Container(

      padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),

      decoration: BoxDecoration(

        color: isDark ? const Color(0xFF0F172A) : Colors.white,

        border: Border(

          bottom: BorderSide(

            color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),

            width: 1,

          ),

        ),

        boxShadow: isDark

            ? null

            : [

                BoxShadow(

                  color: Colors.black.withValues(alpha: .02),

                  blurRadius: 8,

                  offset: const Offset(0, 2),

                ),

              ],

      ),

      child: Column(

        crossAxisAlignment: CrossAxisAlignment.start,

        children: [

          Row(

            children: [

              Container(

                width: 40,

                height: 40,

                decoration: BoxDecoration(

                  gradient: const LinearGradient(

                    colors: [Color(0xFF0284C7), Color(0xFF0EA5E9)],

                    begin: Alignment.topLeft,

                    end: Alignment.bottomRight,

                  ),

                  borderRadius: BorderRadius.circular(12),

                  boxShadow: [

                    BoxShadow(

                      color: const Color(0xFF0284C7).withValues(alpha: .35),

                      blurRadius: 10,

                      offset: const Offset(0, 3),

                    ),

                  ],

                ),

                child: const Icon(Icons.qr_code_scanner_rounded,

                    color: Colors.white, size: 22),

              ),

              const SizedBox(width: 12),

              Expanded(

                child: Column(

                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [

                    Text(

                      'Presensi & Scan K3',

                      style: TextStyle(

                        color: isDark ? Colors.white : const Color(0xFF0F172A),

                        fontSize: 18,

                        fontWeight: FontWeight.w900,

                        letterSpacing: 0.2,

                      ),

                    ),

                    const SizedBox(height: 3),

                    Text(

                      'Pemindaian operasional & presensi',

                      maxLines: 1,

                      overflow: TextOverflow.ellipsis,

                      style: TextStyle(

                        color: isDark

                            ? const Color(0xFF94A3B8)

                            : const Color(0xFF64748B),

                        fontSize: 10.5,

                        fontWeight: FontWeight.w600,

                      ),

                    ),

                  ],

                ),

              ),

              const SizedBox(width: 10),

              // Refresh button

              IconButton(

                onPressed: () async {

                  HapticFeedback.lightImpact();

                  _loadMyPermissions();

                  _loadEvents();

                  _checkViolationAccessOrHistory();

                  await _refreshOfflineScanDataset();

                  if (_hasCameraPermission && _scannerController != null) {

                    _startScannerSafely();

                  }

                },

                tooltip: 'Perbarui data scan offline',

                style: IconButton.styleFrom(

                  backgroundColor: isDark

                      ? const Color(0xFF1E293B)

                      : const Color(0xFFF1F5F9),

                  foregroundColor: isDark

                      ? const Color(0xFFE2E8F0)

                      : const Color(0xFF475569),

                  shape: RoundedRectangleBorder(

                      borderRadius: BorderRadius.circular(12)),

                ),

                icon: const Icon(Icons.refresh_rounded, size: 20),

              ),

            ],

          ),

          const SizedBox(height: 11),

          SingleChildScrollView(

            scrollDirection: Axis.horizontal,

            physics: const BouncingScrollPhysics(),

            child: Row(

              children: [

                if (_canScanMinePermit)

                  _buildRolePill('Mine Permit', const Color(0xFF10B981)),

                if (_canScanPermitPelanggaran) ...[

                  if (_canScanMinePermit) const SizedBox(width: 6),

                  _buildRolePill('Pelanggaran', const Color(0xFFEF4444)),

                ],

                if (_canScanPermitKeluarMasuk) ...[

                  if (_canScanMinePermit || _canScanPermitPelanggaran)

                    const SizedBox(width: 6),

                  _buildRolePill('Keluar Masuk', const Color(0xFF0D9488)),

                ],

                if (_canScanSimper) ...[

                  const SizedBox(width: 6),

                  _buildRolePill('SIMPER', const Color(0xFF0EA5E9)),

                ],

                if (_canScanCommissioning) ...[

                  const SizedBox(width: 6),

                  _buildRolePill('Commissioning', const Color(0xFFF59E0B)),

                ],

                if (_canScanSpecialPermit) ...[

                  const SizedBox(width: 6),

                  _buildRolePill('Special Permit', const Color(0xFFA855F7)),

                ],

                if (_canScanOther) ...[

                  const SizedBox(width: 6),

                  _buildRolePill('Custom Scan', const Color(0xFF0D9488)),

                ],

                if (!_canScanMinePermit &&

                    !_canScanPermitPelanggaran &&

                    !_canScanPermitKeluarMasuk &&

                    !_canScanSimper &&

                    !_canScanCommissioning &&

                    !_canScanSpecialPermit &&

                    !_canScanOther)

                  _buildRolePill(

                    _canScanAcara ? 'Presensi Acara' : 'Akses Terbatas',

                    isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),

                  ),

              ],

            ),

          ),

          const SizedBox(height: 12),



          // Modern Segmented Tab Selector

          Container(

            padding: const EdgeInsets.all(4),

            decoration: BoxDecoration(

              color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),

              borderRadius: BorderRadius.circular(14),

              border: Border.all(

                color: isDark

                    ? const Color(0xFF334155).withValues(alpha: .5)

                    : const Color(0xFFE2E8F0),

              ),

            ),

            child: Row(

              children: [

                Expanded(

                  child: _buildTabButton(

                    index: 0,

                    icon: Icons.qr_code_scanner_rounded,

                    label: 'Pindai QR',

                    isDark: isDark,

                  ),

                ),

                Expanded(

                  child: _buildTabButton(

                    index: 1,

                    icon: Icons.event_available_rounded,

                    label: 'Acara',

                    badgeCount: _events.length,

                    isDark: isDark,

                  ),

                ),

                if (_canScanPermitPelanggaran || _hasViolationHistory)
                  Expanded(
                    child: _buildTabButton(
                      index: 2,
                      icon: Icons.gavel_rounded,
                      label: 'Pelanggaran',
                      badgeCount: _violationBadgeCount,
                      isDark: isDark,
                    ),
                  ),

              ],

            ),

          ),

        ],

      ),

    );

  }



  Widget _buildRolePill(String roleName, Color color) {

    return Container(

      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),

      decoration: BoxDecoration(

        color: color.withValues(alpha: .15),

        borderRadius: BorderRadius.circular(8),

        border: Border.all(color: color.withValues(alpha: .3)),

      ),

      child: Row(

        mainAxisSize: MainAxisSize.min,

        children: [

          Container(

            width: 5,

            height: 5,

            decoration: BoxDecoration(color: color, shape: BoxShape.circle),

          ),

          const SizedBox(width: 5),

          Text(

            'Petugas $roleName',

            style: TextStyle(

              color: color,

              fontSize: 10,

              fontWeight: FontWeight.w800,

            ),

          ),

        ],

      ),

    );

  }



  Widget _buildTabButton({

    required int index,

    required IconData icon,

    required String label,

    required bool isDark,

    int? badgeCount,

  }) {

    final isSelected = _selectedTab == index;

    return InkWell(

      onTap: () {

        HapticFeedback.selectionClick();

        setState(() => _selectedTab = index);

      },

      borderRadius: BorderRadius.circular(11),

      child: AnimatedContainer(

        duration: const Duration(milliseconds: 200),

        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),

        decoration: BoxDecoration(

          color: isSelected ? const Color(0xFF0284C7) : Colors.transparent,

          borderRadius: BorderRadius.circular(11),

          boxShadow: isSelected

              ? [

                  BoxShadow(

                    color: const Color(0xFF0284C7).withValues(alpha: .35),

                    blurRadius: 8,

                    offset: const Offset(0, 2),

                  ),

                ]

              : null,

        ),

        child: Row(

          mainAxisAlignment: MainAxisAlignment.center,

          children: [

            Icon(

              icon,

              size: 16,

              color: isSelected

                  ? Colors.white

                  : (isDark

                      ? const Color(0xFF94A3B8)

                      : const Color(0xFF64748B)),

            ),

            const SizedBox(width: 5),

            Flexible(

              child: Text(

                label,

                overflow: TextOverflow.ellipsis,

                style: TextStyle(

                  color: isSelected

                      ? Colors.white

                      : (isDark

                          ? const Color(0xFFCBD5E1)

                          : const Color(0xFF334155)),

                  fontSize: 11.5,

                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,

                ),

              ),

            ),

            if (badgeCount != null && badgeCount > 0) ...[

              const SizedBox(width: 6),

              Container(

                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),

                decoration: BoxDecoration(

                  color: isSelected

                      ? Colors.white.withValues(alpha: .25)

                      : (isDark

                          ? const Color(0xFF334155)

                          : const Color(0xFFE2E8F0)),

                  borderRadius: BorderRadius.circular(10),

                ),

                child: Text(

                  '$badgeCount',

                  style: TextStyle(

                    color: isSelected

                        ? Colors.white

                        : (isDark ? Colors.white : const Color(0xFF475569)),

                    fontSize: 10,

                    fontWeight: FontWeight.w800,

                  ),

                ),

              ),

            ],

          ],

        ),

      ),

    );

  }



  // ==========================================

  // TAB 1: SCANNER VIEW (/QrCode/Index)

  // ==========================================

  Widget _buildScannerView() {

    if (_isPermissionChecking) {

      return const Center(

        child: CircularProgressIndicator(color: Color(0xFF0284C7)),

      );

    }



    if (!_hasCameraPermission) {

      return Center(

        child: Padding(

          padding: const EdgeInsets.symmetric(horizontal: 32),

          child: Column(

            mainAxisAlignment: MainAxisAlignment.center,

            children: [

              Container(

                width: 76,

                height: 76,

                decoration: BoxDecoration(

                  color: const Color(0xFFEF4444).withValues(alpha: .15),

                  shape: BoxShape.circle,

                ),

                child: const Icon(Icons.camera_alt_outlined,

                    size: 38, color: Color(0xFFEF4444)),

              ),

              const SizedBox(height: 18),

              const Text(

                'Izin Kamera Diperlukan',

                style: TextStyle(

                    color: Colors.white,

                    fontSize: 18,

                    fontWeight: FontWeight.w800),

              ),

              const SizedBox(height: 8),

              const Text(

                'Aplikasi membutuhkan izin akses kamera untuk memindai QR Code kegiatan & verifikasi presensi K3.',

                textAlign: TextAlign.center,

                style: TextStyle(

                    color: Color(0xFF94A3B8), fontSize: 13, height: 1.4),

              ),

              const SizedBox(height: 24),

              ElevatedButton.icon(

                style: ElevatedButton.styleFrom(

                  backgroundColor: const Color(0xFF0284C7),

                  foregroundColor: Colors.white,

                  padding:

                      const EdgeInsets.symmetric(horizontal: 24, vertical: 13),

                  shape: RoundedRectangleBorder(

                      borderRadius: BorderRadius.circular(14)),

                ),

                onPressed: _checkPermissionAndInit,

                icon: const Icon(Icons.lock_open_rounded, size: 18),

                label: const Text('Beri Izin Kamera',

                    style: TextStyle(fontWeight: FontWeight.w800)),

              ),

            ],

          ),

        ),

      );

    }



    return LayoutBuilder(

      builder: (context, constraints) {

        final boxSize = (constraints.maxWidth * 0.74).clamp(240.0, 320.0);

        // Keep the QR target clear of the dedicated controls dock below it.

        // On compact phones this prevents controls from covering the scan area.

        const scanTargetAlignment = Alignment(0, -0.28);



        return Stack(

          alignment: Alignment.center,

          children: [

            // Camera Stream

            if (_scannerController != null)

              MobileScanner(

                controller: _scannerController!,

                onDetect: _onDetectQr,

                errorBuilder: (_, __) => const ColoredBox(

                  color: Colors.black,

                  child: Center(

                    child: Icon(

                      Icons.camera_alt_outlined,

                      color: Color(0xFF38BDF8),

                      size: 28,

                    ),

                  ),

                ),

              ),



            // Target Reticle & Laser

            Align(

              alignment: scanTargetAlignment,

              child: SizedBox(

                width: boxSize,

                height: boxSize,

                child: Stack(

                  children: [

                    // Reticle Border Corners

                    _buildReticleCorners(),



                    // Center subtle watermarked QR target

                    Center(

                      child: Icon(

                        Icons.qr_code_2_rounded,

                        size: 48,

                        color: const Color(0xFF38BDF8).withValues(alpha: .15),

                      ),

                    ),



                    // Animated Laser Scanning Line

                    AnimatedBuilder(

                      animation: _laserAnimation,

                      builder: (context, child) {

                        return Positioned(

                          top: boxSize * _laserAnimation.value,

                          left: 14,

                          right: 14,

                          child: Container(

                            height: 3,

                            decoration: BoxDecoration(

                              gradient: const LinearGradient(

                                colors: [

                                  Colors.transparent,

                                  Color(0xFF38BDF8),

                                  Color(0xFF0284C7),

                                  Color(0xFF38BDF8),

                                  Colors.transparent,

                                ],

                              ),

                              boxShadow: [

                                BoxShadow(

                                  color: const Color(0xFF38BDF8)

                                      .withValues(alpha: .75),

                                  blurRadius: 14,

                                  spreadRadius: 2,

                                ),

                              ],

                            ),

                          ),

                        );

                      },

                    ),

                  ],

                ),

              ),

            ),



            // This transparent layer sits above the visual mask, so the

            // scanner preview cannot swallow two-finger pinch gestures.

            Positioned.fill(

              child: GestureDetector(

                behavior: HitTestBehavior.translucent,

                onScaleStart: (_) => _zoomScaleAtGestureStart = _zoomScale,

                onScaleUpdate: (details) {

                  final zoom =

                      (_zoomScaleAtGestureStart + (details.scale - 1) * 1.8)

                          .clamp(0.0, 1.0)

                          .toDouble();

                  if ((zoom - _zoomScale).abs() < 0.01) return;

                  setState(() => _zoomScale = zoom);

                  _scannerController?.setZoomScale(zoom);

                },

                child: const SizedBox.expand(),

              ),

            ),



            // Small actions at the top center. Zoom is handled directly on

            // the camera preview with a two-finger pinch.

            Positioned(

              top: 16,

              left: 0,

              right: 0,

              child: Center(

                child: ClipRRect(

                  borderRadius: BorderRadius.circular(18),

                  child: BackdropFilter(

                    filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),

                    child: Container(

                      padding: const EdgeInsets.symmetric(

                          horizontal: 8, vertical: 7),

                      decoration: BoxDecoration(

                        color: const Color(0xFF0F172A).withValues(alpha: .85),

                        borderRadius: BorderRadius.circular(18),

                        border: Border.all(

                            color: Colors.white.withValues(alpha: .15)),

                      ),

                      child: Row(

                        mainAxisSize: MainAxisSize.min,

                        children: [

                          IconButton(

                            tooltip: 'Senter',

                            onPressed: () async {

                              HapticFeedback.lightImpact();

                              await _scannerController?.toggleTorch();

                              setState(() => _isTorchOn = !_isTorchOn);

                            },

                            style: IconButton.styleFrom(

                              backgroundColor: _isTorchOn

                                  ? const Color(0xFFF59E0B)

                                  : Colors.white.withValues(alpha: .10),

                              foregroundColor: Colors.white,

                            ),

                            icon: Icon(_isTorchOn

                                ? Icons.flash_on_rounded

                                : Icons.flash_off_rounded),

                          ),

                          const SizedBox(width: 8),

                          IconButton(

                            tooltip: 'Ganti Kamera',

                            onPressed: () async {

                              HapticFeedback.lightImpact();

                              await _scannerController?.switchCamera();

                            },

                            style: IconButton.styleFrom(

                              backgroundColor:

                                  Colors.white.withValues(alpha: .10),

                              foregroundColor: Colors.white,

                            ),

                            icon: const Icon(Icons.cameraswitch_rounded),

                          ),

                        ],

                      ),

                    ),

                  ),

                ),

              ),

            ),



            // High-Tech Professional Processing Overlay with Loading Bar

            if (_isProcessingScan)

              Positioned.fill(

                child: _buildProfessionalProcessingOverlay(boxSize),

              ),

          ],

        );

      },

    );

  }



  Widget _buildProfessionalProcessingOverlay(double boxSize) {

    return Container(

      color: Colors.black.withValues(alpha: .6),

      child: BackdropFilter(

        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),

        child: Center(

          child: Container(

            width: (boxSize + 40).clamp(280.0, 340.0),

            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),

            decoration: BoxDecoration(

              gradient: const LinearGradient(

                colors: [Color(0xFF0F172A), Color(0xFF1E293B)],

                begin: Alignment.topLeft,

                end: Alignment.bottomRight,

              ),

              borderRadius: BorderRadius.circular(24),

              border: Border.all(

                color: const Color(0xFF38BDF8).withValues(alpha: .45),

                width: 1.5,

              ),

              boxShadow: [

                BoxShadow(

                  color: const Color(0xFF0284C7).withValues(alpha: .35),

                  blurRadius: 30,

                  spreadRadius: 2,

                  offset: const Offset(0, 8),

                ),

              ],

            ),

            child: Column(

              mainAxisSize: MainAxisSize.min,

              children: [

                // Top Glowing Shield Scanner Icon

                Container(

                  width: 58,

                  height: 58,

                  decoration: BoxDecoration(

                    shape: BoxShape.circle,

                    gradient: const LinearGradient(

                      colors: [Color(0xFF0284C7), Color(0xFF0369A1)],

                      begin: Alignment.topLeft,

                      end: Alignment.bottomRight,

                    ),

                    boxShadow: [

                      BoxShadow(

                        color: const Color(0xFF38BDF8).withValues(alpha: .5),

                        blurRadius: 18,

                        spreadRadius: 1,

                      ),

                    ],

                  ),

                  child: const Center(

                    child: Icon(

                      Icons.qr_code_scanner_rounded,

                      size: 30,

                      color: Colors.white,

                    ),

                  ),

                ),

                const SizedBox(height: 16),



                // System Badge

                Container(

                  padding:

                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),

                  decoration: BoxDecoration(

                    color: const Color(0xFF0284C7).withValues(alpha: .18),

                    borderRadius: BorderRadius.circular(8),

                    border: Border.all(

                      color: const Color(0xFF38BDF8).withValues(alpha: .4),

                      width: 1,

                    ),

                  ),

                  child: const Text(

                    'VERIFIKASI SISTEM K3',

                    style: TextStyle(

                      fontSize: 10,

                      fontWeight: FontWeight.w900,

                      letterSpacing: 1.2,

                      color: Color(0xFF38BDF8),

                    ),

                  ),

                ),

                const SizedBox(height: 10),



                // Headline

                const Text(

                  'Memproses & Memvalidasi QR...',

                  textAlign: TextAlign.center,

                  style: TextStyle(

                    fontSize: 15,

                    fontWeight: FontWeight.w800,

                    color: Colors.white,

                    letterSpacing: -0.2,

                  ),

                ),

                const SizedBox(height: 4),



                // Subtitle

                const Text(

                  'Mengecek identitas, masa berlaku permit, dan otorisasi kerja ke server MBS SAP...',

                  textAlign: TextAlign.center,

                  style: TextStyle(

                    fontSize: 11.5,

                    color: Color(0xFF94A3B8),

                    height: 1.35,

                  ),

                ),

                const SizedBox(height: 18),



                // Professional Sleek Progress Bar with Rounded Ends

                ClipRRect(

                  borderRadius: BorderRadius.circular(8),

                  child: Container(

                    height: 6,

                    decoration: BoxDecoration(

                      color: const Color(0xFF334155),

                      borderRadius: BorderRadius.circular(8),

                    ),

                    child: const LinearProgressIndicator(

                      minHeight: 6,

                      backgroundColor: Color(0xFF334155),

                      valueColor:

                          AlwaysStoppedAnimation<Color>(Color(0xFF38BDF8)),

                    ),

                  ),

                ),

                const SizedBox(height: 12),



                // High-Tech Status Micro-row

                Row(

                  mainAxisAlignment: MainAxisAlignment.spaceBetween,

                  children: [

                    const Row(

                      children: [

                        Icon(Icons.wifi_tethering_rounded,

                            size: 12, color: Color(0xFF38BDF8)),

                        SizedBox(width: 4),

                        Text(

                          'TERHUBUNG',

                          style: TextStyle(

                            fontSize: 10,

                            fontWeight: FontWeight.w700,

                            color: Color(0xFF94A3B8),

                          ),

                        ),

                      ],

                    ),

                    Row(

                      children: [

                        Container(

                          width: 6,

                          height: 6,

                          decoration: const BoxDecoration(

                            shape: BoxShape.circle,

                            color: Color(0xFF10B981),

                          ),

                        ),

                        const SizedBox(width: 5),

                        const Text(

                          'Mengambil Data...',

                          style: TextStyle(

                            fontSize: 10,

                            fontWeight: FontWeight.w800,

                            color: Color(0xFF34D399),

                          ),

                        ),

                      ],

                    ),

                  ],

                ),

              ],

            ),

          ),

        ),

      ),

    );

  }



  Widget _buildReticleCorners() {

    const cornerSize = 28.0;

    const cornerThickness = 4.0;

    const color = Color(0xFF38BDF8);



    return Stack(

      children: [

        // Top-Left

        Positioned(

          top: 0,

          left: 0,

          child: Container(

            width: cornerSize,

            height: cornerSize,

            decoration: const BoxDecoration(

              border: Border(

                top: BorderSide(color: color, width: cornerThickness),

                left: BorderSide(color: color, width: cornerThickness),

              ),

              borderRadius: BorderRadius.only(topLeft: Radius.circular(18)),

            ),

          ),

        ),

        // Top-Right

        Positioned(

          top: 0,

          right: 0,

          child: Container(

            width: cornerSize,

            height: cornerSize,

            decoration: const BoxDecoration(

              border: Border(

                top: BorderSide(color: color, width: cornerThickness),

                right: BorderSide(color: color, width: cornerThickness),

              ),

              borderRadius: BorderRadius.only(topRight: Radius.circular(18)),

            ),

          ),

        ),

        // Bottom-Left

        Positioned(

          bottom: 0,

          left: 0,

          child: Container(

            width: cornerSize,

            height: cornerSize,

            decoration: const BoxDecoration(

              border: Border(

                bottom: BorderSide(color: color, width: cornerThickness),

                left: BorderSide(color: color, width: cornerThickness),

              ),

              borderRadius: BorderRadius.only(bottomLeft: Radius.circular(18)),

            ),

          ),

        ),

        // Bottom-Right

        Positioned(

          bottom: 0,

          right: 0,

          child: Container(

            width: cornerSize,

            height: cornerSize,

            decoration: const BoxDecoration(

              border: Border(

                bottom: BorderSide(color: color, width: cornerThickness),

                right: BorderSide(color: color, width: cornerThickness),

              ),

              borderRadius: BorderRadius.only(bottomRight: Radius.circular(18)),

            ),

          ),

        ),

      ],

    );

  }



  // ==========================================

  // TAB 2: EVENTS LIST VIEW (/EventQr/Index)

  // ==========================================

  Widget _buildEventsView() {

    return Container(

      color: const Color(0xFFF8FAFC),

      child: RefreshIndicator(

        onRefresh: _loadEvents,

        color: const Color(0xFF0284C7),

        child: CustomScrollView(

          physics: const AlwaysScrollableScrollPhysics(),

          slivers: [

            SliverToBoxAdapter(

              child: Padding(

                padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),

                child: Column(

                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [

                    // Search Bar

                    Container(

                      decoration: BoxDecoration(

                        color: Colors.white,

                        borderRadius: BorderRadius.circular(16),

                        border: Border.all(color: const Color(0xFFE2E8F0)),

                        boxShadow: [

                          BoxShadow(

                            color: Colors.black.withValues(alpha: .02),

                            blurRadius: 8,

                            offset: const Offset(0, 2),

                          ),

                        ],

                      ),

                      child: TextField(

                        controller: _eventSearchCtrl,

                        onChanged: (val) =>

                            setState(() => _eventSearchQuery = val),

                        style: const TextStyle(

                            fontSize: 13.5,

                            color: Color(0xFF0F172A),

                            fontWeight: FontWeight.w600),

                        decoration: InputDecoration(

                          hintText: 'Cari nama acara, topik, atau lokasi...',

                          hintStyle: const TextStyle(

                              fontSize: 13, color: Color(0xFF94A3B8)),

                          prefixIcon: const Icon(Icons.search_rounded,

                              color: Color(0xFF0284C7), size: 20),

                          suffixIcon: _eventSearchQuery.isNotEmpty

                              ? IconButton(

                                  icon: const Icon(Icons.close_rounded,

                                      size: 18, color: Color(0xFF94A3B8)),

                                  onPressed: () {

                                    _eventSearchCtrl.clear();

                                    setState(() => _eventSearchQuery = '');

                                  },

                                )

                              : null,

                          border: InputBorder.none,

                          contentPadding: const EdgeInsets.symmetric(

                              horizontal: 14, vertical: 12),

                        ),

                      ),

                    ),

                    const SizedBox(height: 12),



                    // Filter Chips

                    Builder(

                      builder: (context) {

                        final totalAll = _events.length;

                        final totalOngoing = _events.where((e) {

                          final now = DateTime.now();

                          final start = DateTime.tryParse(

                              e['start_at']?.toString() ?? '');

                          final end =

                              DateTime.tryParse(e['end_at']?.toString() ?? '');

                          return e['is_ongoing'] == true ||

                              e['status_state'] == 'ongoing' ||

                              e['status_state'] == 'late_allowed' ||

                              (start != null &&

                                  end != null &&

                                  now.isAfter(start) &&

                                  now.isBefore(

                                      end.add(const Duration(hours: 12))));

                        }).length;

                        final totalToday = _events.where((e) {

                          final now = DateTime.now();

                          final start = DateTime.tryParse(

                              e['start_at']?.toString() ?? '');

                          final end =

                              DateTime.tryParse(e['end_at']?.toString() ?? '');

                          return e['is_today'] == true ||

                              (start != null &&

                                  start.year == now.year &&

                                  start.month == now.month &&

                                  start.day == now.day) ||

                              (end != null &&

                                  end.year == now.year &&

                                  end.month == now.month &&

                                  end.day == now.day);

                        }).length;

                        final totalAttended = _events

                            .where((e) => e['is_attended'] == true)

                            .length;



                        return SingleChildScrollView(

                          scrollDirection: Axis.horizontal,

                          physics: const BouncingScrollPhysics(),

                          child: Row(

                            children: [

                              _buildFilterChip('all', 'Semua Acara',

                                  Icons.all_inclusive_rounded,

                                  count: totalAll),

                              const SizedBox(width: 8),

                              _buildFilterChip('ongoing', 'Sedang Berlangsung',

                                  Icons.play_circle_filled_rounded,

                                  count: totalOngoing),

                              const SizedBox(width: 8),

                              _buildFilterChip(

                                  'today', 'Hari Ini', Icons.today_rounded,

                                  count: totalToday),

                              const SizedBox(width: 8),

                              _buildFilterChip('attended', 'Sudah Hadir',

                                  Icons.check_circle_rounded,

                                  count: totalAttended),

                            ],

                          ),

                        );

                      },

                    ),

                    const SizedBox(height: 14),



                    // Quick Summary Header

                    Row(

                      mainAxisAlignment: MainAxisAlignment.spaceBetween,

                      children: [

                        Text(

                          _eventFilter == 'attended'

                              ? 'Riwayat Acara Dihadiri (${_filteredEvents.length})'

                              : _eventFilter == 'ongoing'

                                  ? 'Acara Sedang Berlangsung (${_filteredEvents.length})'

                                  : _eventFilter == 'today'

                                      ? 'Acara Jadwal Hari Ini (${_filteredEvents.length})'

                                      : 'Kegiatan K3 Terjadwal (${_filteredEvents.length})',

                          style: const TextStyle(

                            fontSize: 14,

                            fontWeight: FontWeight.w800,

                            color: Color(0xFF0F172A),

                          ),

                        ),

                        InkWell(

                          onTap: () {

                            HapticFeedback.lightImpact();

                            setState(() => _selectedTab = 0);

                          },

                          child: const Row(

                            children: [

                              Icon(Icons.qr_code_scanner_rounded,

                                  size: 14, color: Color(0xFF0284C7)),

                              SizedBox(width: 4),

                              Text(

                                'Scan Sekarang',

                                style: TextStyle(

                                  fontSize: 12,

                                  fontWeight: FontWeight.w700,

                                  color: Color(0xFF0284C7),

                                ),

                              ),

                            ],

                          ),

                        ),

                      ],

                    ),

                  ],

                ),

              ),

            ),

            if (_isLoadingEvents)

              const SliverFillRemaining(

                child: Center(

                  child: CircularProgressIndicator(color: Color(0xFF0284C7)),

                ),

              )

            else if (_eventsErrorMessage != null)

              SliverFillRemaining(

                child: Center(

                  child: Padding(

                    padding: const EdgeInsets.all(24),

                    child: Column(

                      mainAxisAlignment: MainAxisAlignment.center,

                      children: [

                        const Icon(Icons.wifi_off_rounded,

                            size: 48, color: Color(0xFF94A3B8)),

                        const SizedBox(height: 12),

                        Text(

                          _eventsErrorMessage!,

                          textAlign: TextAlign.center,

                          style: const TextStyle(

                              color: Color(0xFF475569), fontSize: 13),

                        ),

                        const SizedBox(height: 16),

                        FilledButton.tonal(

                          onPressed: _loadEvents,

                          child: const Text('Coba Lagi'),

                        ),

                      ],

                    ),

                  ),

                ),

              )

            else if (_filteredEvents.isEmpty)

              SliverFillRemaining(

                child: Center(

                  child: Padding(

                    padding: const EdgeInsets.all(24),

                    child: Column(

                      mainAxisAlignment: MainAxisAlignment.center,

                      children: [

                        Container(

                          width: 64,

                          height: 64,

                          decoration: const BoxDecoration(

                            color: Color(0xFFE2E8F0),

                            shape: BoxShape.circle,

                          ),

                          child: Icon(

                            _eventFilter == 'attended'

                                ? Icons.event_available_rounded

                                : Icons.event_busy_rounded,

                            size: 32,

                            color: const Color(0xFF64748B),

                          ),

                        ),

                        const SizedBox(height: 14),

                        Text(

                          _eventFilter == 'attended'

                              ? 'Belum Ada Acara Dihadiri'

                              : 'Tidak Ada Acara',

                          style: const TextStyle(

                            fontSize: 16,

                            fontWeight: FontWeight.w800,

                            color: Color(0xFF1E293B),

                          ),

                        ),

                        const SizedBox(height: 6),

                        Text(

                          _eventFilter == 'attended'

                              ? 'Anda belum memiliki riwayat presensi acara K3 yang terekam.'

                              : (_eventSearchQuery.isNotEmpty

                                  ? 'Tidak ditemukan kegiatan dengan kata kunci "$_eventSearchQuery".'

                                  : 'Belum ada kegiatan yang sesuai filter saat ini.'),

                          textAlign: TextAlign.center,

                          style: const TextStyle(

                              color: Color(0xFF64748B), fontSize: 12),

                        ),

                      ],

                    ),

                  ),

                ),

              )

            else

              SliverPadding(

                padding: const EdgeInsets.fromLTRB(20, 4, 20, 140),

                sliver: SliverList(

                  delegate: SliverChildBuilderDelegate(

                    (context, index) {

                      final item = _filteredEvents[index];

                      return _buildEventCard(item);

                    },

                    childCount: _filteredEvents.length,

                  ),

                ),

              ),

          ],

        ),

      ),

    );

  }



  Widget _buildFilterChip(String key, String title, IconData icon,

      {int? count}) {

    final isSelected = _eventFilter == key;

    return InkWell(

      onTap: () {

        HapticFeedback.selectionClick();

        setState(() => _eventFilter = key);

      },

      borderRadius: BorderRadius.circular(20),

      child: AnimatedContainer(

        duration: const Duration(milliseconds: 200),

        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),

        decoration: BoxDecoration(

          color: isSelected ? const Color(0xFF0284C7) : Colors.white,

          borderRadius: BorderRadius.circular(20),

          border: Border.all(

            color:

                isSelected ? const Color(0xFF0284C7) : const Color(0xFFE2E8F0),

          ),

          boxShadow: [

            BoxShadow(

              color: Colors.black.withValues(alpha: isSelected ? .1 : .02),

              blurRadius: 6,

              offset: const Offset(0, 2),

            ),

          ],

        ),

        child: Row(

          mainAxisSize: MainAxisSize.min,

          children: [

            Icon(

              icon,

              size: 14,

              color: isSelected ? Colors.white : const Color(0xFF64748B),

            ),

            const SizedBox(width: 6),

            Text(

              title,

              style: TextStyle(

                fontSize: 12,

                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,

                color: isSelected ? Colors.white : const Color(0xFF334155),

              ),

            ),

            if (count != null) ...[

              const SizedBox(width: 6),

              Container(

                padding:

                    const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),

                decoration: BoxDecoration(

                  color: isSelected

                      ? Colors.white.withValues(alpha: .22)

                      : (key == 'attended' && count > 0

                          ? const Color(0xFF10B981).withValues(alpha: .15)

                          : const Color(0xFFF1F5F9)),

                  borderRadius: BorderRadius.circular(10),

                ),

                child: Text(

                  '$count',

                  style: TextStyle(

                    fontSize: 10,

                    fontWeight: FontWeight.w800,

                    color: isSelected

                        ? Colors.white

                        : (key == 'attended' && count > 0

                            ? const Color(0xFF059669)

                            : const Color(0xFF64748B)),

                  ),

                ),

              ),

            ],

          ],

        ),

      ),

    );

  }



  Widget _buildEventCard(Map<String, dynamic> item) {

    final name = item['event_name']?.toString() ?? 'Acara K3';

    final location =

        item['event_location']?.toString() ?? 'Lokasi belum ditentukan';

    final desc = item['event_description']?.toString() ?? '';

    final startAt = item['start_at']?.toString() ?? '';

    final endAt = item['end_at']?.toString() ?? '';

    final isAttended = item['is_attended'] == true;

    final attendedAt = item['attended_at']?.toString();

    final totalAttendees = item['total_attendees'] ?? 0;

    final statusState = item['status_state']?.toString() ?? 'upcoming';



    Color stateColor;

    String stateLabel;

    if (statusState == 'ongoing') {

      stateColor = const Color(0xFF10B981);

      stateLabel = 'BERLANGSUNG';

    } else if (statusState == 'upcoming') {

      stateColor = const Color(0xFF0284C7);

      stateLabel = 'AKAN DATANG';

    } else if (statusState == 'late_allowed') {

      stateColor = const Color(0xFFF59E0B);

      stateLabel = 'TOLERANSI SELESAI';

    } else {

      stateColor = const Color(0xFF64748B);

      stateLabel = 'SELESAI';

    }



    return Container(

      margin: const EdgeInsets.only(bottom: 14),

      decoration: BoxDecoration(

        color: Colors.white,

        borderRadius: BorderRadius.circular(20),

        border: Border.all(

          color: isAttended

              ? const Color(0xFF10B981).withValues(alpha: .4)

              : const Color(0xFFE2E8F0),

          width: isAttended ? 1.5 : 1,

        ),

        boxShadow: [

          BoxShadow(

            color: Colors.black.withValues(alpha: .03),

            blurRadius: 10,

            offset: const Offset(0, 4),

          ),

        ],

      ),

      child: Padding(

        padding: const EdgeInsets.all(16),

        child: Column(

          crossAxisAlignment: CrossAxisAlignment.start,

          children: [

            // Status Header

            Row(

              mainAxisAlignment: MainAxisAlignment.spaceBetween,

              children: [

                // Event State Badge

                Container(

                  padding:

                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),

                  decoration: BoxDecoration(

                    color: stateColor.withValues(alpha: .12),

                    borderRadius: BorderRadius.circular(12),

                    border:

                        Border.all(color: stateColor.withValues(alpha: .25)),

                  ),

                  child: Row(

                    mainAxisSize: MainAxisSize.min,

                    children: [

                      Container(

                        width: 6,

                        height: 6,

                        decoration: BoxDecoration(

                          color: stateColor,

                          shape: BoxShape.circle,

                        ),

                      ),

                      const SizedBox(width: 6),

                      Text(

                        stateLabel,

                        style: TextStyle(

                          fontSize: 10,

                          fontWeight: FontWeight.w800,

                          color: stateColor,

                          letterSpacing: 0.3,

                        ),

                      ),

                    ],

                  ),

                ),



                // Attendance Status Badge

                if (isAttended)

                  Container(

                    padding:

                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),

                    decoration: BoxDecoration(

                      color: const Color(0xFF10B981).withValues(alpha: .12),

                      borderRadius: BorderRadius.circular(12),

                      border: Border.all(

                          color: const Color(0xFF10B981).withValues(alpha: .3)),

                    ),

                    child: Row(

                      mainAxisSize: MainAxisSize.min,

                      children: [

                        const Icon(Icons.check_circle_rounded,

                            size: 12, color: Color(0xFF10B981)),

                        const SizedBox(width: 4),

                        Text(

                          attendedAt != null

                              ? 'Hadir ${_formatAttendedDate(attendedAt)}'

                              : 'Sudah Hadir',

                          style: const TextStyle(

                            fontSize: 10,

                            fontWeight: FontWeight.w800,

                            color: Color(0xFF10B981),

                          ),

                        ),

                      ],

                    ),

                  )

                else

                  Container(

                    padding:

                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),

                    decoration: BoxDecoration(

                      color: const Color(0xFFF1F5F9),

                      borderRadius: BorderRadius.circular(12),

                    ),

                    child: const Text(

                      'Belum Absen',

                      style: TextStyle(

                        fontSize: 10,

                        fontWeight: FontWeight.w700,

                        color: Color(0xFF64748B),

                      ),

                    ),

                  ),

              ],

            ),

            const SizedBox(height: 12),



            // Event Title

            Text(

              name,

              style: const TextStyle(

                fontSize: 16,

                fontWeight: FontWeight.w800,

                color: Color(0xFF0F172A),

                height: 1.3,

              ),

            ),

            if (desc.isNotEmpty) ...[

              const SizedBox(height: 4),

              Text(

                desc,

                maxLines: 2,

                overflow: TextOverflow.ellipsis,

                style: const TextStyle(

                    fontSize: 12, color: Color(0xFF64748B), height: 1.3),

              ),

            ],

            const SizedBox(height: 12),



            // Meta Details

            Row(

              children: [

                const Icon(Icons.calendar_today_rounded,

                    size: 14, color: Color(0xFF0284C7)),

                const SizedBox(width: 6),

                Text(

                  _formatDateTime(startAt),

                  style: const TextStyle(

                      fontSize: 12,

                      fontWeight: FontWeight.w600,

                      color: Color(0xFF334155)),

                ),

                const SizedBox(width: 14),

                const Icon(Icons.schedule_rounded,

                    size: 14, color: Color(0xFF0284C7)),

                const SizedBox(width: 6),

                Text(

                  '${_formatTime(startAt)} - ${_formatTime(endAt)}',

                  style: const TextStyle(

                      fontSize: 12,

                      fontWeight: FontWeight.w600,

                      color: Color(0xFF334155)),

                ),

              ],

            ),

            const SizedBox(height: 6),

            Row(

              children: [

                const Icon(Icons.place_rounded,

                    size: 14, color: Color(0xFF64748B)),

                const SizedBox(width: 6),

                Expanded(

                  child: Text(

                    location,

                    overflow: TextOverflow.ellipsis,

                    style:

                        const TextStyle(fontSize: 12, color: Color(0xFF475569)),

                  ),

                ),

                const SizedBox(width: 8),

                Container(

                  padding:

                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),

                  decoration: BoxDecoration(

                    color: const Color(0xFFF1F5F9),

                    borderRadius: BorderRadius.circular(8),

                  ),

                  child: Text(

                    '👥 $totalAttendees Hadir',

                    style: const TextStyle(

                        fontSize: 11,

                        fontWeight: FontWeight.w700,

                        color: Color(0xFF475569)),

                  ),

                ),

              ],

            ),

            const SizedBox(height: 16),



            // Bottom Action Buttons

            Row(

              children: [

                if (isAttended) ...[

                  // Button Lihat Bukti Hadir

                  Expanded(

                    child: OutlinedButton.icon(

                      style: OutlinedButton.styleFrom(

                        padding: const EdgeInsets.symmetric(vertical: 10),

                        shape: RoundedRectangleBorder(

                            borderRadius: BorderRadius.circular(12)),

                        side: const BorderSide(color: Color(0xFF10B981)),

                        foregroundColor: const Color(0xFF059669),

                      ),

                      onPressed: () => _showAttendanceProofModal(item),

                      icon: const Icon(Icons.verified_rounded,

                          size: 16, color: Color(0xFF10B981)),

                      label: const Text(

                        'Bukti Hadir',

                        style: TextStyle(

                            fontSize: 12, fontWeight: FontWeight.w800),

                      ),

                    ),

                  ),

                  const SizedBox(width: 10),

                  // Button Lihat QR Acara

                  Expanded(

                    child: ElevatedButton.icon(

                      style: ElevatedButton.styleFrom(

                        backgroundColor: const Color(0xFF0F172A),

                        foregroundColor: Colors.white,

                        padding: const EdgeInsets.symmetric(vertical: 10),

                        elevation: 0,

                        shape: RoundedRectangleBorder(

                            borderRadius: BorderRadius.circular(12)),

                      ),

                      onPressed: () => _showEventQrModal(item),

                      icon: const Icon(Icons.qr_code_rounded, size: 16),

                      label: const Text(

                        'QR Acara',

                        style: TextStyle(

                            fontSize: 12, fontWeight: FontWeight.w700),

                      ),

                    ),

                  ),

                ] else ...[

                  // Belum Hadir: Button Tampilkan QR Acara

                  Expanded(

                    child: OutlinedButton.icon(

                      style: OutlinedButton.styleFrom(

                        padding: const EdgeInsets.symmetric(vertical: 10),

                        shape: RoundedRectangleBorder(

                            borderRadius: BorderRadius.circular(12)),

                        side: const BorderSide(color: Color(0xFFCBD5E1)),

                      ),

                      onPressed: () => _showEventQrModal(item),

                      icon: const Icon(Icons.qr_code_rounded,

                          size: 16, color: Color(0xFF0284C7)),

                      label: const Text(

                        'Lihat QR Acara',

                        style: TextStyle(

                            fontSize: 12,

                            fontWeight: FontWeight.w700,

                            color: Color(0xFF1E293B)),

                      ),

                    ),

                  ),

                  const SizedBox(width: 10),

                  // Button Absen Sekarang

                  Expanded(

                    child: ElevatedButton.icon(

                      style: ElevatedButton.styleFrom(

                        backgroundColor: const Color(0xFF0284C7),

                        foregroundColor: Colors.white,

                        padding: const EdgeInsets.symmetric(vertical: 10),

                        elevation: 0,

                        shape: RoundedRectangleBorder(

                            borderRadius: BorderRadius.circular(12)),

                      ),

                      onPressed: () {

                        HapticFeedback.lightImpact();

                        setState(() => _selectedTab = 0);

                      },

                      icon: const Icon(Icons.camera_alt_rounded, size: 16),

                      label: const Text(

                        'Absen Sekarang',

                        style: TextStyle(

                            fontSize: 12, fontWeight: FontWeight.w800),

                      ),

                    ),

                  ),

                ],

              ],

            ),

          ],

        ),

      ),

    );

  }

}



class _ZoneInfo {

  final String code;

  final String title;

  final String description;

  final IconData icon;

  final Color color;

  final Color borderColor;

  final Color bgColor;



  const _ZoneInfo({

    required this.code,

    required this.title,

    required this.description,

    required this.icon,

    required this.color,

    required this.borderColor,

    required this.bgColor,

  });

}

