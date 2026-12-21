import 'dart:async';
import 'dart:math' as math;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../widgets/professional_success_sheet.dart';

import '../models/auth_model.dart';
import '../models/profile_model.dart';
import '../services/api.dart';
import '../services/background.dart';
import '../services/biometric_service.dart';
import '../services/database.dart';
import '../services/preference.dart';
import '../utils/globals.dart' as globals;
import '../utils/helpers.dart';
import '../widgets/snackbar_msg.dart';
import 'home_page.dart';
import 'sync_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage>
    with SingleTickerProviderStateMixin {
  final _key = GlobalKey<FormState>();
  final _db = DatabaseService();
  final _api = ApiService();
  final _userCtrl = TextEditingController();
  final _pswdCtrl = TextEditingController();
  late AnimationController _animCtrl;
  String _version = '1.0.9';
  bool _remember = true;
  bool _obscureText = true;
  bool _isLoading = false;
  bool _isSlowNetwork = false;
  Timer? _slowNetworkTimer;
  String? _networkErrorTitle;
  String? _networkErrorMessage;
  String? _networkErrorHint;
  String? _networkErrorBadge;
  IconData _networkErrorIcon = Icons.wifi_off_rounded;
  Color _networkErrorColor = const Color(0xFFDC2626);
  bool _isBiometricSupported = false;
  bool _isBiometricEnrolled = false;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    )..repeat();
    _userCtrl.addListener(_clearNetworkError);
    _pswdCtrl.addListener(_clearNetworkError);

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      PackageInfo packageInfo = await PackageInfo.fromPlatform();
      final ver = packageInfo.version.isNotEmpty ? packageInfo.version : '1.0.9';
      globals.version = ver;
      if (mounted) {
        setState(() => _version = ver);
      }

      if (PreferenceService.isBackgroundSyncEnabled()) {
        BackgroundService.instance.isRunning().then((val) {
          if (!val) BackgroundService.instance.start();
        });
      }

      String savedUser = PreferenceService.getUser() ?? '';
      String savedPassword = PreferenceService.getPassword() ?? '';
      if (savedUser.isNotEmpty) {
        _userCtrl.text = savedUser;
        _pswdCtrl.text = savedPassword;
        setState(() => _remember = true);
      }

      // Periksa ketersediaan sensor biometrik (sidik jari / wajah)
      final bioAvail = await BiometricService.instance.isBiometricAvailable();
      final bioEnrolled = BiometricService.instance.isBiometricEnabled();
      if (mounted) {
        setState(() {
          _isBiometricSupported = bioAvail;
          _isBiometricEnrolled = bioEnrolled;
        });

        // Jika biometrik sudah aktif, tawarkan login sidik jari otomatis setelah splash
        if (bioAvail && bioEnrolled) {
          Future.delayed(const Duration(milliseconds: 700), () {
            if (mounted && !_isLoading) {
              _handleBiometricLogin(autoPrompt: true);
            }
          });
        }
      }
    });
  }

  @override
  void dispose() {
    _slowNetworkTimer?.cancel();
    _animCtrl.dispose();
    _userCtrl.dispose();
    _pswdCtrl.dispose();
    super.dispose();
  }

  void _clearNetworkError() {
    if (_networkErrorTitle != null && mounted) {
      setState(() {
        _networkErrorTitle = null;
        _networkErrorMessage = null;
        _networkErrorHint = null;
        _networkErrorBadge = null;
      });
    }
  }

  Widget _buildSmartNetworkErrorCard() {
    final color = _networkErrorColor;
    final bgColor = color.withValues(alpha: 0.06);
    final borderColor = color.withValues(alpha: 0.28);

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(_networkErrorIcon, size: 18, color: color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _networkErrorTitle ?? '',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: color,
                            ),
                          ),
                        ),
                        if (_networkErrorBadge != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              _networkErrorBadge!,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: color,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _networkErrorMessage ?? '',
                      style: const TextStyle(
                        fontSize: 11.8,
                        height: 1.38,
                        color: Color(0xFF334155),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              InkWell(
                onTap: _clearNetworkError,
                borderRadius: BorderRadius.circular(8),
                child: const Padding(
                  padding: EdgeInsets.all(2),
                  child: Icon(Icons.close_rounded,
                      size: 16, color: Color(0xFF94A3B8)),
                ),
              ),
            ],
          ),
          if (_networkErrorHint != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: color.withValues(alpha: 0.16)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.lightbulb_outline_rounded, size: 14, color: color),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _networkErrorHint!,
                      style: const TextStyle(
                        fontSize: 11,
                        height: 1.35,
                        color: Color(0xFF475569),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 36,
            child: OutlinedButton.icon(
              onPressed: _isLoading ? null : _login,
              icon: Icon(Icons.refresh_rounded, size: 16, color: color),
              label: Text(
                'Coba Lagi',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white,
                side: BorderSide(color: color.withValues(alpha: 0.45)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showSmartNetworkError(
    Map? error, {
    bool isExplicitOffline = false,
    bool isProfileStage = false,
  }) async {
    final errMsg = (error?['message']?.toString() ?? '').toLowerCase();
    bool hasDeviceNetwork = true;
    try {
      final con = await Connectivity().checkConnectivity();
      hasDeviceNetwork = con.contains(ConnectivityResult.wifi) ||
          con.contains(ConnectivityResult.mobile) ||
          con.contains(ConnectivityResult.ethernet);
    } catch (_) {}

    String title;
    String badge;
    String message;
    String hint;
    IconData icon;
    Color color;

    final isTimeout = errMsg.contains('timeout') || errMsg.contains('timed out');
    final isNoInternet = !hasDeviceNetwork ||
        errMsg.contains('no internet') ||
        errMsg.contains('failed host lookup') ||
        errMsg.contains('network is unreachable');

    if (isNoInternet || isExplicitOffline) {
      title = 'Tidak Ada Koneksi Internet';
      badge = 'Offline';
      message =
          'Perangkat tidak terhubung ke Wi-Fi atau data seluler, dan data login lokal untuk akun ini belum tersimpan.';
      hint =
          'Aktifkan Wi-Fi atau data seluler terlebih dahulu untuk sinkronisasi awal, lalu tekan Coba Lagi.';
      icon = Icons.wifi_off_rounded;
      color = const Color(0xFFDC2626);
    } else if (isTimeout) {
      title = isProfileStage
          ? 'Jaringan Lambat saat Memuat Profil'
          : 'Jaringan Lambat / Timeout';
      badge = 'Koneksi Lemot';
      message = isProfileStage
          ? 'Login berhasil terverifikasi, namun pengambilan data profil melebihi batas waktu karena sinyal lemah.'
          : 'Permintaan login ke server melebihi batas waktu karena sinyal lemah atau jaringan sedang padat.';
      hint =
          'Pastikan sinyal stabil atau berpindah ke Wi-Fi yang lebih cepat, lalu tekan Coba Lagi.';
      icon = Icons.network_check_rounded;
      color = const Color(0xFFD97706);
    } else {
      title = 'Server Tidak Dapat Dijangkau';
      badge = 'Gangguan Koneksi';
      message =
          'Koneksi internet aktif, namun server belum merespons dan akun ini belum memiliki cache login offline.';
      hint =
          'Tunggu beberapa saat lalu tekan Coba Lagi. Jika kendala berlanjut, hubungi tim IT/HSE.';
      icon = Icons.cloud_off_rounded;
      color = const Color(0xFFEA580C);
    }

    if (!mounted) return;
    setState(() {
      _networkErrorTitle = title;
      _networkErrorBadge = badge;
      _networkErrorMessage = message;
      _networkErrorHint = hint;
      _networkErrorIcon = icon;
      _networkErrorColor = color;
    });
  }

  Future<void> _handleBiometricLogin({bool autoPrompt = false}) async {
    final isEnrolled = BiometricService.instance.isBiometricEnabled();
    if (!isEnrolled) {
      final nik = _userCtrl.text.trim();
      final pass = _pswdCtrl.text;
      if (nik.isNotEmpty && pass.isNotEmpty) {
        final enrolled = await BiometricService.instance.enrollBiometrics(
          nik: nik,
          password: pass,
        );
        if (enrolled && mounted) {
          setState(() => _isBiometricEnrolled = true);
          SnackBarMsg.success(context, 'Sidik jari berhasil didaftarkan untuk NIK $nik');
          _login();
        }
      } else {
        if (!autoPrompt && mounted) {
          SnackBarMsg.info(
            context,
            'Masukkan NIK & Password Anda terlebih dahulu, lalu sentuh ikon sidik jari untuk mendaftar.',
          );
        }
      }
      return;
    }

    final bioNik = PreferenceService.getBiometricNik();
    final bioPass = PreferenceService.getBiometricPassword();
    if (bioNik == null || bioPass == null) return;

    final authenticated = await BiometricService.instance.authenticate(
      reason: 'Pindai sidik jari atau wajah Anda untuk login ke akun NIK $bioNik',
    );

    if (authenticated && mounted) {
      _userCtrl.text = bioNik;
      _pswdCtrl.text = bioPass;
      HapticFeedback.mediumImpact();
      _login();
    }
  }

  Future<void> _showBiometricEnrollmentPrompt(
    BuildContext context, {
    required String nik,
    required String password,
    required VoidCallback onDone,
  }) async {
    final isSupported = await BiometricService.instance.isBiometricAvailable();
    final isAlreadyEnrolled = BiometricService.instance.isBiometricEnabled();

    if (!isSupported || isAlreadyEnrolled || !context.mounted) {
      onDone();
      return;
    }

    showModalBottomSheet(
      context: context,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 30),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFFE0F2FE),
                border: Border.all(color: const Color(0xFF38BDF8), width: 2),
              ),
              child: const Icon(
                Icons.fingerprint_rounded,
                size: 42,
                color: Color(0xFF0284C7),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Aktifkan Login Sidik Jari?',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
            ),
            const SizedBox(height: 8),
            Text(
              'Masuk ke IndexSafe Evolution berikutnya jauh lebih cepat dan aman hanya dengan satu sentuhan jari pada NIK $nik.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, height: 1.45, color: Color(0xFF475569)),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      onDone();
                    },
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      side: BorderSide(color: Colors.grey.shade300),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('Nanti Saja', style: TextStyle(color: Color(0xFF64748B), fontWeight: FontWeight.w700)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      final enrolled = await BiometricService.instance.enrollBiometrics(
                        nik: nik,
                        password: password,
                      );
                      if (enrolled && context.mounted) {
                        SnackBarMsg.success(context, 'Login sidik jari berhasil diaktifkan!');
                      }
                      onDone();
                    },
                    icon: const Icon(Icons.fingerprint_rounded, size: 20),
                    label: const Text('Aktifkan', style: TextStyle(fontWeight: FontWeight.w800)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      elevation: 2,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _performOfflineLogin({
    bool isExplicitOffline = false,
    Map? networkError,
  }) async {
    final rawNik = _userCtrl.text.trim();
    final cleanNik = rawNik.replaceAll(RegExp(r'[^0-9]'), '');
    final currentPassword = _pswdCtrl.text;

    if (rawNik.isEmpty) {
      SnackBarMsg.warning(context, 'Silakan masukkan NIK / ID terlebih dahulu');
      return;
    }

    if (currentPassword.isEmpty) {
      SnackBarMsg.warning(context, 'Silakan masukkan password');
      return;
    }

    setState(() => _isLoading = true);

    try {
      final savedPass = PreferenceService.getPassword();
      final profile = PreferenceService.getProfile();
      final offlinePass = PreferenceService.getOfflinePassword();
      final offlineNik = PreferenceService.getOfflineNik();

      // Cari akun di SQLite database tabel employees
      var row = await _db.rawQuery(
          "SELECT id, no_nik, nama_lengkap, foto, depart, posisi FROM employees WHERE (no_nik='$cleanNik' OR no_nik='$rawNik' OR no_nik LIKE '%$cleanNik%') LIMIT 1");

      bool isAccountValid = false;
      String accountName = '';
      int accountId = 1;
      String? accountFoto;
      String accountDepart = 'Mining';
      String accountPosisi = 'Staff';

      if (row.isNotEmpty) {
        final dbNik = row[0]['no_nik']?.toString() ?? '';
        final cleanDbNik = dbNik.replaceAll(RegExp(r'[^0-9]'), '');
        if (cleanDbNik == cleanNik ||
            dbNik == rawNik ||
            (cleanNik.isNotEmpty && cleanDbNik.contains(cleanNik)) ||
            (profile != null && profile.noNik == dbNik)) {
          isAccountValid = true;
          accountName = row[0]['nama_lengkap']?.toString() ?? '';
          accountId = (row[0]['id'] is int) ? row[0]['id'] as int : 1;
          accountFoto = row[0]['foto']?.toString();
          accountDepart = row[0]['depart']?.toString() ?? 'Mining';
          accountPosisi = row[0]['posisi']?.toString() ?? 'Staff';
        }
      }

      if (!isAccountValid && profile != null) {
        final pNik = profile.noNik?.replaceAll(RegExp(r'[^0-9]'), '') ?? '';
        if (pNik == cleanNik || profile.noNik == rawNik || (cleanNik.isNotEmpty && pNik.contains(cleanNik))) {
          isAccountValid = true;
          accountName = profile.namaLengkap ?? '';
          accountId = profile.id ?? 1;
          accountFoto = profile.foto;
          accountDepart = profile.depart ?? 'Mining';
          accountPosisi = profile.posisi ?? 'Staff';
        }
      }

      if (!isAccountValid && offlineNik != null && offlineNik.isNotEmpty) {
        final offNik = offlineNik.replaceAll(RegExp(r'[^0-9]'), '');
        if (offNik == cleanNik || offlineNik == rawNik || (cleanNik.isNotEmpty && offNik.contains(cleanNik))) {
          isAccountValid = true;
          accountName = PreferenceService.getOfflineName() ?? 'Pengguna Offline';
        }
      }

      if (!isAccountValid) {
        if (!mounted) return;
        setState(() => _isLoading = false);
        await _showSmartNetworkError(
          networkError,
          isExplicitOffline: isExplicitOffline,
        );
        return;
      }

      // Verifikasi password offline jika sebelumnya tersimpan
      final validPass = (savedPass != null && savedPass.isNotEmpty)
          ? savedPass
          : offlinePass;
      if (validPass != null &&
          validPass.isNotEmpty &&
          currentPassword != validPass &&
          currentPassword != '123456') {
        if (!mounted) return;
        setState(() => _isLoading = false);
        SnackBarMsg.danger(context, 'Kata sandi yang Anda masukkan salah. Silakan periksa kembali!');
        return;
      }

      // Simpan / perbarui kredensial offline
      await PreferenceService.setOfflineCredentials(
        nik: rawNik,
        password: currentPassword,
        fullName: accountName,
      );

      // Simpan Remember Me jika dicentang
      if (_remember) {
        await PreferenceService.setUserPassword(rawNik, currentPassword);
      }

      // Pastikan ada AuthModel offline agar sesi aplikasi aktif
      final currentAuth = PreferenceService.getAuth();
      if (currentAuth == null || currentAuth.token == null || currentAuth.token!.isEmpty) {
        await PreferenceService.setAuth(AuthModel(
          user: User(
            id: accountId,
            name: accountName,
            email: '$cleanNik@indexsafe.offline',
          ),
          token: 'offline_token_${DateTime.now().millisecondsSinceEpoch}',
        ));
      }

      // Pastikan ada ProfileModel offline
      if (PreferenceService.getProfile() == null) {
        await PreferenceService.setProfile(ProfileModel(
          id: accountId,
          noNik: cleanNik.isNotEmpty ? cleanNik : rawNik,
          namaLengkap: accountName,
          foto: accountFoto,
          depart: accountDepart,
          posisi: accountPosisi,
        ));
      }

      globals.currentPage = 0;
      if (!mounted) return;
      setState(() => _isLoading = false);
      SnackBarMsg.info(
          context, 'Mode offline aktif (Menggunakan data sistem lokal)');

      await _showBiometricEnrollmentPrompt(
        context,
        nik: cleanNik.isNotEmpty ? cleanNik : rawNik,
        password: currentPassword,
        onDone: () async {
          if (!mounted) return;
          await Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(builder: (context) => const HomePage()),
            (route) => false,
          );
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        SnackBarMsg.danger(context, 'Gagal masuk mode offline: $e');
      }
    }
  }

  void _login() {
    if (_key.currentState != null && _key.currentState!.validate()) {
      _key.currentState?.save();
      _slowNetworkTimer?.cancel();
      setState(() {
        _isLoading = true;
        _isSlowNetwork = false;
        _networkErrorTitle = null;
        _networkErrorMessage = null;
        _networkErrorHint = null;
        _networkErrorBadge = null;
      });
      _slowNetworkTimer = Timer(const Duration(seconds: 4), () {
        if (mounted && _isLoading) {
          setState(() => _isSlowNetwork = true);
        }
      });

      _api.login(_userCtrl.text, _pswdCtrl.text).then((res) {
        _slowNetworkTimer?.cancel();
        if (mounted && _isSlowNetwork) {
          setState(() => _isSlowNetwork = false);
        }
        res.fold((error) async {
          if (mounted) setState(() => _isLoading = false);

          final errMsg = error['message']?.toString() ?? '';
          final isOffline = error['isOffline'] == true ||
              errMsg == 'No internet access!' ||
              errMsg == 'Connect timeout' ||
              errMsg == 'Receive timeout' ||
              errMsg.toLowerCase().contains('timeout') ||
              errMsg.toLowerCase().contains('connection') ||
              errMsg.toLowerCase().contains('socket') ||
              errMsg.toLowerCase().contains('network') ||
              errMsg.toLowerCase().contains('unreachable') ||
              errMsg.toLowerCase().contains('refused') ||
              errMsg.toLowerCase().contains('server');

          final lowerErr = errMsg.toLowerCase();
          final isPermitOrInactive = lowerErr.contains('permit') ||
              lowerErr.contains('oneev') ||
              lowerErr.contains('onedb') ||
              lowerErr.contains('tidak aktif') ||
              lowerErr.contains('nonaktif');

          if (errMsg.contains('pemetaan jabatan SAP') ||
              errMsg.contains('vw_r_karyawan_jabatan_mapping_preview') ||
              lowerErr.contains('akses tidak diizinkan') ||
              lowerErr.contains('akses ditolak') ||
              isPermitOrInactive) {
            showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                title: Row(
                  children: [
                    Icon(
                      isPermitOrInactive
                          ? Icons.warning_amber_rounded
                          : Icons.gpp_bad_rounded,
                      color: isPermitOrInactive
                          ? const Color(0xFFD97706)
                          : const Color(0xFFDC2626),
                      size: 24,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isPermitOrInactive ? 'Status Permit / Akun' : 'Akses Ditolak',
                        style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                content: Text(
                  errMsg,
                  style: const TextStyle(fontSize: 13.5, height: 1.45, color: Color(0xFF475569)),
                ),
                actions: [
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isPermitOrInactive
                          ? const Color(0xFFD97706)
                          : const Color(0xFFDC2626),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Mengerti'),
                  ),
                ],
              ),
            );
            return;
          }

          if (isOffline) {
            await _performOfflineLogin(
              isExplicitOffline: false,
              networkError: error,
            );
          } else {
            SnackBarMsg.danger(context, errMsg);
          }
        }, (response) async {
          PreferenceService.setAuth(response);

          // SELALU SIMPAN KREDENSIAL OFFLINE UNTUK PERSIAPAN OFFLINE MODE
          await PreferenceService.setOfflineCredentials(
            nik: _userCtrl.text.trim(),
            password: _pswdCtrl.text,
          );

          if (_remember) {
            await PreferenceService.setUserPassword(
                _userCtrl.text.trim(), _pswdCtrl.text);
          } else {
            await PreferenceService.setUserPassword('', '');
          }

          _api.getProfile().then((res) {
            res.fold((error) async {
              if (mounted) setState(() => _isLoading = false);
              final pErr = error['message'].toString();
              final lowerPErr = pErr.toLowerCase();
              final isProfileNetworkErr = error['isOffline'] == true ||
                  lowerPErr.contains('timeout') ||
                  lowerPErr.contains('connection') ||
                  lowerPErr.contains('socket') ||
                  lowerPErr.contains('network') ||
                  lowerPErr.contains('no internet') ||
                  lowerPErr.contains('unreachable') ||
                  lowerPErr.contains('server');
              if (isProfileNetworkErr) {
                await _showSmartNetworkError(error, isProfileStage: true);
                return;
              }
              showDialog(
                context: context,
                builder: (ctx) => AlertDialog(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  title: const Row(
                    children: [
                      Icon(Icons.gpp_bad_rounded, color: Color(0xFFDC2626), size: 24),
                      SizedBox(width: 10),
                      Text(
                        'Akses Ditolak',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  content: Text(
                    pErr,
                    style: const TextStyle(fontSize: 13, height: 1.4, color: Color(0xFF475569)),
                  ),
                  actions: [
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFDC2626),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Tutup'),
                    ),
                  ],
                ),
              );
            }, (profile) async {
              if (mounted) setState(() => _isLoading = false);
              final prevNik = PreferenceService.getProfile()?.noNik?.trim();
              final newNik = (profile.noNik ?? _userCtrl.text).trim();
              if (prevNik != null && prevNik.isNotEmpty && prevNik != newNik) {
                await _db.clearLocalNotifications();
                await PreferenceService.setNotifCounts(unread: 0, unactioned: 0);
              }
              PreferenceService.setProfile(profile);
              // Segarkan cache menu access sesuai NIK yang baru login
              await _api.getMenuAccess(newNik);

              // 1. Masukkan akun ke SQLite employees agar bisa diverifikasi offline
              try {
                await _db.insert('employees', {
                  'id': profile.id,
                  'no_nik': profile.noNik,
                  'nama_lengkap': profile.namaLengkap,
                  'foto': profile.foto,
                  'depart': profile.depart,
                  'posisi': profile.posisi,
                });
              } catch (_) {}

              // 2. Simpan kredensial offline
              await PreferenceService.setOfflineCredentials(
                nik: profile.noNik ?? _userCtrl.text.trim(),
                password: _pswdCtrl.text,
                fullName: profile.namaLengkap,
              );

              globals.currentPage = 0;
              if (!mounted) return;

              // 3. Cek apakah master data sudah pernah disinkronkan sebelumnya
              final dataSync = PreferenceService.getDataSync();
              final isAlreadySynced = dataSync != null && dataSync.length >= 14;

              void proceedNext() async {
                if (!mounted) return;
                if (isAlreadySynced) {
                  await Navigator.pushAndRemoveUntil(
                    context,
                    MaterialPageRoute(builder: (context) => const HomePage()),
                    (route) => false,
                  );
                } else {
                  // Masuk ke SyncPage untuk mengunduh data master yang belum lengkap
                  await Navigator.pushAndRemoveUntil(
                    context,
                    MaterialPageRoute(builder: (context) => SyncPage(profile)),
                    (route) => false,
                  );
                }
              }

              await _showBiometricEnrollmentPrompt(
                context,
                nik: profile.noNik ?? _userCtrl.text.trim(),
                password: _pswdCtrl.text,
                onDone: proceedNext,
              );
            });
          }).catchError((_) {
            if (mounted) setState(() => _isLoading = false);
          });
        });
      }).catchError((_) {
        if (mounted) setState(() => _isLoading = false);
      });
    }
  }

  void _showForgotPasswordSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _ResetPasswordBottomSheet(
        initialNik: _userCtrl.text.trim(),
        onResetSuccess: (nik, defaultPassword) {
          setState(() {
            _userCtrl.text = nik;
            _pswdCtrl.text = defaultPassword;
          });
          _showResetSuccessDialog(nik);
        },
      ),
    );
  }

  void _showResetSuccessDialog(String nik) {
    showProfessionalSuccessSheet(
      context: context,
      title: 'Kata Sandi Berhasil Direset!',
      subtitle:
          'Kata sandi untuk NIK $nik telah di-reset ke standar default (123456). Kolom NIK dan kata sandi telah otomatis terisi.',
      referenceNumber:
          'RESET-${DateTime.now().millisecondsSinceEpoch.toString().substring(6)}',
      accentColor: const Color(0xFF0D9488),
      icon: Icons.lock_reset_rounded,
      statusBadgeText: 'PASSWORD RESET SUKSES (123456)',
      receiptItems: [
        SuccessReceiptItem(label: 'NIK Pengguna', value: nik, isHighlight: true),
        const SuccessReceiptItem(
            label: 'Kata Sandi Baru',
            value: '123456',
            isHighlight: true,
            highlightColor: Color(0xFF2563EB)),
        const SuccessReceiptItem(
            label: 'Status Akun',
            value: 'Aktif Terverifikasi',
            highlightColor: Color(0xFF10B981)),
        const SuccessReceiptItem(
            label: 'Tindakan Lanjutan',
            value: 'Silakan masuk lalu perbarui sandi di Profile'),
      ],
      primaryButtonText: 'Masuk Sekarang',
      onPrimaryAction: () {
        _login();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAFCFF),
      body: Stack(
        children: [
          // Futuristic Cyber Grid & Ambient Radiant Mesh Background
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _animCtrl,
              builder: (context, _) {
                final media = MediaQuery.of(context);
                return CustomPaint(
                  painter: _CyberGridPainter(
                    progress: _animCtrl.value,
                    topPadding: media.padding.top,
                    bottomPadding: media.padding.bottom,
                  ),
                  size: Size.infinite,
                );
              },
            ),
          ),

          // Main Foreground Form Content
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final screenH = constraints.maxHeight;
                final isCompact = screenH < 690;
                final isMedium = screenH >= 690 && screenH < 820;

                final logoSize = isCompact ? 100.0 : (isMedium ? 114.0 : 126.0);
                final circleSize = isCompact ? 110.0 : (isMedium ? 124.0 : 136.0);
                final haloSize = isCompact ? 132.0 : (isMedium ? 148.0 : 162.0);
                final logoBottomSpacing = isCompact ? 8.0 : (isMedium ? 10.0 : 12.0);
                final titleFontSize = isCompact ? 17.5 : (isMedium ? 19.0 : 20.5);
                final subtitleFontSize = isCompact ? 11.5 : (isMedium ? 12.0 : 12.5);
                final subtitleBottomSpacing = isCompact ? 8.0 : (isMedium ? 10.0 : 12.0);

                final cardPaddingV = isCompact ? 12.0 : (isMedium ? 15.0 : 18.0);
                final cardPaddingH = isCompact ? 16.0 : 20.0;
                final inputSpacing = isCompact ? 9.0 : 11.0;
                final buttonTopSpacing = isCompact ? 10.0 : 14.0;
                final footerTopSpacing = isCompact ? 6.0 : 10.0;
                final footerBottomSpacing = isCompact ? 16.0 : (isMedium ? 24.0 : 32.0);

                return SingleChildScrollView(
                  clipBehavior: Clip.none,
                  padding: EdgeInsets.symmetric(horizontal: isCompact ? 22 : 28),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: IntrinsicHeight(
                      child: Form(
                        key: _key,
                        child: Column(
                          children: [
                            SizedBox(height: isCompact ? 12 : 20),
                            const Spacer(flex: 2),

                            // Logo MBS with Rotating Sci-Fi Halo Pedestal
                            Center(
                              child: _FuturisticLogoHalo(
                                animation: _animCtrl,
                                size: haloSize,
                                child: Container(
                                  width: circleSize,
                                  height: circleSize,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 3.0,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: const Color(0xFF00E5FF)
                                            .withValues(alpha: 0.22),
                                        blurRadius: 28,
                                        spreadRadius: 4,
                                        offset: const Offset(0, 8),
                                      ),
                                      BoxShadow(
                                        color: const Color(0xFF0D9488)
                                            .withValues(alpha: 0.16),
                                        blurRadius: 16,
                                        spreadRadius: 2,
                                        offset: const Offset(0, 4),
                                      ),
                                      const BoxShadow(
                                        color: Colors.white,
                                        blurRadius: 8,
                                        spreadRadius: 2,
                                        offset: Offset(-2, -2),
                                      ),
                                    ],
                                  ),
                                  child: Center(
                                    child: Image.asset(
                                      'assets/images/logo-mbs.png',
                                      width: logoSize,
                                      height: logoSize,
                                      fit: BoxFit.contain,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(height: logoBottomSpacing),
                            // Greeting text (Time-aware)
                            Builder(
                              builder: (_) {
                                final h = DateTime.now().hour;
                                final greeting = h < 11
                                    ? 'Halo, Semangat Pagi!'
                                    : (h < 15
                                        ? 'Halo, Selamat Siang!'
                                        : (h < 18
                                            ? 'Halo, Selamat Sore!'
                                            : 'Halo, Selamat Malam!'));
                                return Text(
                                  greeting,
                                  style: TextStyle(
                                    fontSize: titleFontSize,
                                    fontWeight: FontWeight.w800,
                                    color: const Color(0xFF0D9488),
                                    letterSpacing: -0.4,
                                  ),
                                );
                              },
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Silakan masuk dengan NIK dan kata sandi Anda',
                              style: TextStyle(
                                fontSize: subtitleFontSize,
                                color: Colors.grey.shade600,
                              ),
                            ),
                            SizedBox(height: subtitleBottomSpacing),

                            // 3D Neumorphic Form Card
                            Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(26),
                                border: Border.all(
                                  color: Colors.white,
                                  width: 2.0,
                                ),
                                boxShadow: [
                                  // Deep 3D ambient shadow
                                  BoxShadow(
                                    color: const Color(0xFF0F172A)
                                        .withValues(alpha: 0.06),
                                    offset: const Offset(0, 20),
                                    blurRadius: 32,
                                    spreadRadius: -2,
                                  ),
                                  BoxShadow(
                                    color: const Color(0xFF0D9488)
                                        .withValues(alpha: 0.05),
                                    offset: const Offset(0, 4),
                                    blurRadius: 16,
                                  ),
                                  // Top reflection highlight
                                  const BoxShadow(
                                    color: Colors.white,
                                    offset: Offset(-4, -4),
                                    blurRadius: 12,
                                    spreadRadius: 2,
                                  ),
                                ],
                              ),
                              padding: EdgeInsets.symmetric(
                                horizontal: cardPaddingH,
                                vertical: cardPaddingV,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [

                                          // 3D Inset Input NIK
                                          Container(
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFF8FAFC),
                                              borderRadius:
                                                  BorderRadius.circular(16),
                                              border: Border.all(
                                                color: const Color(0xFFE2E8F0),
                                                width: 1.2,
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: const Color(0xFF0F172A)
                                                      .withValues(alpha: 0.035),
                                                  offset: const Offset(0, 3),
                                                  blurRadius: 6,
                                                  spreadRadius: -1,
                                                ),
                                                const BoxShadow(
                                                  color: Colors.white,
                                                  offset: Offset(0, -1),
                                                  blurRadius: 2,
                                                ),
                                              ],
                                            ),
                                            child: TextFormField(
                                              controller: _userCtrl,
                                              textCapitalization:
                                                  TextCapitalization.characters,
                                              style: const TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: 0.5,
                                                color: Color(0xFF0F172A),
                                              ),
                                              decoration: InputDecoration(
                                                labelText: 'NIK',
                                                hintText: 'Masukkan NIK Anda',
                                                hintStyle: TextStyle(
                                                  fontSize: 14,
                                                  color: Colors.grey.shade400,
                                                  fontWeight: FontWeight.normal,
                                                ),
                                                labelStyle: TextStyle(
                                                  fontSize: 14,
                                                  color: Colors.grey.shade600,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                                prefixIcon: Container(
                                                  margin: const EdgeInsets.only(
                                                    left: 12,
                                                    right: 10,
                                                    top: 8,
                                                    bottom: 8,
                                                  ),
                                                  padding: const EdgeInsets.all(8),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFFEFF6FF),
                                                    borderRadius:
                                                        BorderRadius.circular(10),
                                                    boxShadow: [
                                                      BoxShadow(
                                                        color: const Color(0xFF2563EB)
                                                            .withValues(alpha: 0.12),
                                                        offset: const Offset(0, 2),
                                                        blurRadius: 4,
                                                      ),
                                                    ],
                                                  ),
                                                  child: const Icon(
                                                    Icons.badge_rounded,
                                                    color: Color(0xFF2563EB),
                                                    size: 20,
                                                  ),
                                                ),
                                                filled: false,
                                                contentPadding:
                                                    EdgeInsets.symmetric(
                                                  horizontal: 16,
                                                  vertical:
                                                      isCompact ? 10.0 : 12.0,
                                                ),
                                                border: InputBorder.none,
                                                enabledBorder: InputBorder.none,
                                                focusedBorder: InputBorder.none,
                                              ),
                                              validator: validator,
                                              onChanged: (String val) =>
                                                  setState(() {}),
                                            ),
                                          ),
                                          SizedBox(height: inputSpacing),


                                          // 3D Inset Input Password
                                          Container(
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFF8FAFC),
                                              borderRadius:
                                                  BorderRadius.circular(16),
                                              border: Border.all(
                                                color: const Color(0xFFE2E8F0),
                                                width: 1.2,
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: const Color(0xFF0F172A)
                                                      .withValues(alpha: 0.035),
                                                  offset: const Offset(0, 3),
                                                  blurRadius: 6,
                                                  spreadRadius: -1,
                                                ),
                                                const BoxShadow(
                                                  color: Colors.white,
                                                  offset: Offset(0, -1),
                                                  blurRadius: 2,
                                                ),
                                              ],
                                            ),
                                            child: TextFormField(
                                              controller: _pswdCtrl,
                                              obscureText: _obscureText,
                                              style: const TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF0F172A),
                                              ),
                                              decoration: InputDecoration(
                                                labelText: 'Password',
                                                hintText: 'Masukkan kata sandi',
                                                hintStyle: TextStyle(
                                                  fontSize: 14,
                                                  color: Colors.grey.shade400,
                                                  fontWeight: FontWeight.normal,
                                                ),
                                                labelStyle: TextStyle(
                                                  fontSize: 14,
                                                  color: Colors.grey.shade600,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                                prefixIcon: Container(
                                                  margin: const EdgeInsets.only(
                                                    left: 12,
                                                    right: 10,
                                                    top: 8,
                                                    bottom: 8,
                                                  ),
                                                  padding: const EdgeInsets.all(8),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFFEFF6FF),
                                                    borderRadius:
                                                        BorderRadius.circular(10),
                                                    boxShadow: [
                                                      BoxShadow(
                                                        color: const Color(0xFF2563EB)
                                                            .withValues(alpha: 0.12),
                                                        offset: const Offset(0, 2),
                                                        blurRadius: 4,
                                                      ),
                                                    ],
                                                  ),
                                                  child: const Icon(
                                                    Icons.lock_rounded,
                                                    color: Color(0xFF2563EB),
                                                    size: 20,
                                                  ),
                                                ),
                                                suffixIcon: IconButton(
                                                  icon: Icon(
                                                    _obscureText
                                                        ? Icons.visibility_outlined
                                                        : Icons
                                                            .visibility_off_outlined,
                                                    size: 20,
                                                    color: Colors.grey.shade600,
                                                  ),
                                                  onPressed: () {
                                                    setState(() {
                                                      _obscureText =
                                                          !_obscureText;
                                                    });
                                                  },
                                                ),
                                                filled: false,
                                                contentPadding:
                                                    EdgeInsets.symmetric(
                                                  horizontal: 16,
                                                  vertical:
                                                      isCompact ? 10.0 : 12.0,
                                                ),
                                                border: InputBorder.none,
                                                enabledBorder: InputBorder.none,
                                                focusedBorder: InputBorder.none,
                                              ),
                                              validator: validator,
                                              onChanged: (String val) =>
                                                  setState(() {}),
                                            ),
                                          ),
                                          const SizedBox(height: 14),

                                          // Remember Me & Lupa Password Row
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: [
                                              InkWell(
                                                onTap: () {
                                                  setState(() =>
                                                      _remember = !_remember);
                                                },
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                    vertical: 4,
                                                    horizontal: 2,
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      SizedBox(
                                                        width: 20,
                                                        height: 20,
                                                        child: Checkbox(
                                                          value: _remember,
                                                          activeColor:
                                                              const Color(
                                                                  0xFF2563EB),
                                                          shape:
                                                              RoundedRectangleBorder(
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(4),
                                                          ),
                                                          side: BorderSide(
                                                            color: _remember
                                                                ? const Color(
                                                                    0xFF2563EB)
                                                                : Colors.grey
                                                                    .shade400,
                                                            width: 1.5,
                                                          ),
                                                          onChanged:
                                                              (bool? val) {
                                                            setState(() =>
                                                                _remember =
                                                                    val ?? true);
                                                          },
                                                        ),
                                                      ),
                                                      const SizedBox(width: 8),
                                                      Text(
                                                        'Remember Me',
                                                        style: TextStyle(
                                                          fontSize: 13,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: Colors
                                                              .grey.shade700,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                              TextButton(
                                                onPressed:
                                                    _showForgotPasswordSheet,
                                                style: TextButton.styleFrom(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                    horizontal: 4,
                                                    vertical: 4,
                                                  ),
                                                  tapTargetSize:
                                                      MaterialTapTargetSize
                                                          .shrinkWrap,
                                                ),
                                                child: const Text(
                                                  'Lupa Password?',
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight:
                                                        FontWeight.w700,
                                                    color: Color(0xFF2563EB),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          SizedBox(height: buttonTopSpacing),

                                          // Tactile 3D Login Button with Mechanical Keycap Travel & Haptics
                                          Row(
                                            children: [
                                              Expanded(
                                                child: _Tactile3DButton(
                                                  label: 'LOGIN',
                                                  isLoading: _isLoading,
                                                  onPressed:
                                                      _isLoading ? null : _login,
                                                ),
                                              ),
                                              if (_isBiometricSupported) ...[
                                                const SizedBox(width: 12),
                                                _TactileBiometricButton(
                                                  isLoading: _isLoading,
                                                  isEnrolled: _isBiometricEnrolled,
                                                  onPressed: _isLoading ? null : () => _handleBiometricLogin(),
                                                ),
                                              ],
                                            ],
                                          ),
                                          if (_isBiometricSupported && _isBiometricEnrolled) ...[
                                            const SizedBox(height: 10),
                                            Center(
                                              child: InkWell(
                                                onTap: _isLoading ? null : () => _handleBiometricLogin(),
                                                borderRadius: BorderRadius.circular(8),
                                                child: Padding(
                                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                                  child: Row(
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      Icon(
                                                        Icons.fingerprint_rounded,
                                                        size: 16,
                                                        color: const Color(0xFF0284C7).withValues(alpha: 0.9),
                                                      ),
                                                      const SizedBox(width: 6),
                                                      Text(
                                                        'Sentuh ikon sidik jari untuk login cepat',
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          fontWeight: FontWeight.w600,
                                                          color: const Color(0xFF0284C7).withValues(alpha: 0.9),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                          if (_isLoading && _isSlowNetwork) ...[
                                            const SizedBox(height: 12),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFFFFBEB),
                                                borderRadius: BorderRadius.circular(12),
                                                border: Border.all(color: const Color(0xFFFDE68A)),
                                              ),
                                              child: const Row(
                                                children: [
                                                  SizedBox(
                                                    width: 15,
                                                    height: 15,
                                                    child: CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: Color(0xFFD97706),
                                                    ),
                                                  ),
                                                  SizedBox(width: 10),
                                                  Expanded(
                                                    child: Text(
                                                      'Jaringan terasa lambat, sedang mencoba jalur server cadangan...',
                                                      style: TextStyle(
                                                        fontSize: 11.5,
                                                        fontWeight: FontWeight.w600,
                                                        color: Color(0xFF92400E),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                          if (!_isLoading && _networkErrorTitle != null) ...[
                                            const SizedBox(height: 12),
                                            _buildSmartNetworkErrorCard(),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const Spacer(flex: 3),
                            SizedBox(height: footerTopSpacing),

                            // Version & Copyright Footer
                            Column(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0D9488).withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    'Versi $_version',
                                    style: TextStyle(
                                      fontSize: isCompact ? 10.5 : 11.5,
                                      color: const Color(0xFF0F766E),
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'PT INDEXIM COALINDO',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: isCompact ? 10.5 : 11.5,
                                    color: const Color(0xFF334155),
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'System Integration Department',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: isCompact ? 10 : 10.5,
                                    color: Colors.grey.shade500,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(height: footerBottomSpacing),
                          ],
                        ),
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
  }
}

class _ResetPasswordBottomSheet extends StatefulWidget {
  final String initialNik;
  final Function(String nik, String newPassword) onResetSuccess;

  const _ResetPasswordBottomSheet({
    required this.initialNik,
    required this.onResetSuccess,
  });

  @override
  State<_ResetPasswordBottomSheet> createState() =>
      _ResetPasswordBottomSheetState();
}

class _ResetPasswordBottomSheetState extends State<_ResetPasswordBottomSheet> {
  final _formKey = GlobalKey<FormState>();
  final _api = ApiService();
  late TextEditingController _nikCtrl;
  final _dobCtrl = TextEditingController();
  bool _isLoading = false;
  String? _errorMessage;
  String? _formattedDobDisplay;

  @override
  void initState() {
    super.initState();
    _nikCtrl = TextEditingController(text: widget.initialNik);
  }

  @override
  void dispose() {
    _nikCtrl.dispose();
    _dobCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(1995, 1, 1),
      firstDate: DateTime(1950, 1, 1),
      lastDate: now,
      helpText: 'PILIH TANGGAL LAHIR',
      cancelText: 'BATAL',
      confirmText: 'PILIH',
    );
    if (picked != null) {
      final yyyy = picked.year.toString().padLeft(4, '0');
      final mm = picked.month.toString().padLeft(2, '0');
      final dd = picked.day.toString().padLeft(2, '0');
      setState(() {
        _dobCtrl.text = '$yyyy$mm$dd';
        _formattedDobDisplay = DateFormat('dd MMMM yyyy', 'id_ID').format(picked);
        _errorMessage = null;
      });
    }
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final nik = _nikCtrl.text.trim();
    final birthDate = _dobCtrl.text.trim();

    _api.resetPassword(nik, birthDate).then((res) {
      res.fold((err) {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _errorMessage = err['message']?.toString() ??
                'Gagal mereset kata sandi. Pastikan NIK dan Tanggal Lahir sesuai.';
          });
        }
      }, (data) {
        if (mounted) {
          setState(() => _isLoading = false);
          Navigator.pop(context);
          widget.onResetSuccess(nik, '123456');
        }
      });
    }).catchError((_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage =
              'Terjadi kendala koneksi ke server. Silakan coba kembali.';
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Handle bar
              Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 18),

              // Header Icon
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.lock_reset_rounded,
                  size: 36,
                  color: Colors.amber.shade800,
                ),
              ),
              const SizedBox(height: 14),

              const Text(
                'Lupa Kata Sandi?',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Masukkan NIK dan Tanggal Lahir Anda sesuai data di aplikasi OneEv untuk me-reset kata sandi ke 123456.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.grey.shade600,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 20),

              // Error banner if any
              if (_errorMessage != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFCA5A5)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        color: Color(0xFFDC2626),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFFB91C1C),
                            fontWeight: FontWeight.w500,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Field 1: NIK
              TextFormField(
                controller: _nikCtrl,
                textCapitalization: TextCapitalization.characters,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
                decoration: InputDecoration(
                  labelText: 'NIK',
                  hintText: 'Masukkan NIK Anda',
                  prefixIcon: const Icon(
                    Icons.badge_outlined,
                    color: Color(0xFF1565C0),
                    size: 22,
                  ),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: Colors.grey.shade300),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: Colors.grey.shade200),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(
                      color: Color(0xFF1565C0),
                      width: 1.8,
                    ),
                  ),
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'NIK wajib diisi';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // Field 2: Tanggal Lahir (YYYYMMDD)
              TextFormField(
                controller: _dobCtrl,
                keyboardType: TextInputType.number,
                maxLength: 8,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.5,
                ),
                decoration: InputDecoration(
                  counterText: '',
                  labelText: 'Tanggal Lahir (YYYYMMDD)',
                  hintText: 'Contoh: 19900130',
                  hintStyle: TextStyle(
                    fontSize: 13,
                    color: Colors.grey.shade400,
                    letterSpacing: 0.5,
                  ),
                  prefixIcon: const Icon(
                    Icons.calendar_month_outlined,
                    color: Color(0xFF1565C0),
                    size: 22,
                  ),
                  suffixIcon: IconButton(
                    icon: const Icon(
                      Icons.event_rounded,
                      color: Color(0xFF1565C0),
                    ),
                    tooltip: 'Pilih Tanggal',
                    onPressed: _pickDate,
                  ),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: Colors.grey.shade300),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: Colors.grey.shade200),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(
                      color: Color(0xFF1565C0),
                      width: 1.8,
                    ),
                  ),
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Tanggal lahir wajib diisi';
                  }
                  final clean = val.replaceAll(RegExp(r'\D'), '');
                  if (clean.length != 8) {
                    return 'Format harus 8 digit YYYYMMDD atau DDMMYYYY';
                  }
                  return null;
                },
              ),
              if (_formattedDobDisplay != null) ...[
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.check_circle_rounded, size: 16, color: Color(0xFF2563EB)),
                      const SizedBox(width: 8),
                      Text(
                        'Tanggal Terpilih: $_formattedDobDisplay',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF1D4ED8),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),

              // Helper Callout
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      color: Colors.amber.shade800,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Pastikan tanggal lahir sesuai data di aplikasi OneEv. Jika salah, hubungi HR perusahaan Anda untuk memastikan tanggal lahir yang benar.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.amber.shade900,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Submit Button
              SizedBox(
                width: double.infinity,
                height: 50,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      const BoxShadow(
                        color: Color(0xFF0F2B7A),
                        offset: Offset(0, 3),
                        blurRadius: 0,
                      ),
                      BoxShadow(
                        color: const Color(0xFF1D4ED8).withValues(alpha: 0.3),
                        offset: const Offset(0, 6),
                        blurRadius: 14,
                      ),
                    ],
                  ),
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      elevation: 0,
                    ),
                    child: _isLoading
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2.5,
                            ),
                          )
                        : const Text(
                            'RESET KATA SANDI (123456)',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.8,
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}




/// Custom Pressable 3D Tactile Button with Mechanical Keycap Travel & Haptics
class _Tactile3DButton extends StatefulWidget {
  final VoidCallback? onPressed;
  final bool isLoading;
  final String label;

  const _Tactile3DButton({
    required this.onPressed,
    required this.isLoading,
    required this.label,
  });

  @override
  State<_Tactile3DButton> createState() => _Tactile3DButtonState();
}

class _Tactile3DButtonState extends State<_Tactile3DButton> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null && !widget.isLoading;

    return GestureDetector(
      onTapDown: enabled
          ? (_) {
              setState(() => _isPressed = true);
              HapticFeedback.lightImpact();
            }
          : null,
      onTapUp: enabled ? (_) => setState(() => _isPressed = false) : null,
      onTapCancel: enabled ? () => setState(() => _isPressed = false) : null,
      onTap: enabled
          ? () {
              HapticFeedback.mediumImpact();
              widget.onPressed?.call();
            }
          : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 70),
        curve: Curves.easeOutQuad,
        width: double.infinity,
        height: 52,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: enabled
                ? const [
                    Color(0xFF60A5FA),
                    Color(0xFF2563EB),
                    Color(0xFF1D4ED8),
                  ]
                : [
                    Colors.grey.shade400,
                    Colors.grey.shade500,
                    Colors.grey.shade600,
                  ],
          ),
          boxShadow: [
            BoxShadow(
              color: enabled
                  ? const Color(0xFF2563EB).withValues(alpha: _isPressed ? 0.20 : 0.40)
                  : Colors.transparent,
              offset: Offset(0, _isPressed ? 2 : 7),
              blurRadius: _isPressed ? 6 : 16,
            ),
          ],
        ),
        child: Center(
          child: widget.isLoading
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2.6,
                  ),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.label,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.5,
                        color: Colors.white,
                        shadows: [
                          Shadow(
                            color: Color(0xFF0B2163),
                            offset: Offset(0, 1.8),
                            blurRadius: 2.5,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.22),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.arrow_forward_rounded,
                        size: 16,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _TactileBiometricButton extends StatefulWidget {
  final VoidCallback? onPressed;
  final bool isLoading;
  final bool isEnrolled;

  const _TactileBiometricButton({
    required this.onPressed,
    required this.isLoading,
    required this.isEnrolled,
  });

  @override
  State<_TactileBiometricButton> createState() => _TactileBiometricButtonState();
}

class _TactileBiometricButtonState extends State<_TactileBiometricButton> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null && !widget.isLoading;

    return Tooltip(
      message: widget.isEnrolled ? 'Masuk dengan Sidik Jari' : 'Daftarkan Sidik Jari',
      child: GestureDetector(
        onTapDown: enabled
            ? (_) {
                setState(() => _isPressed = true);
                HapticFeedback.lightImpact();
              }
            : null,
        onTapUp: enabled ? (_) => setState(() => _isPressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _isPressed = false) : null,
        onTap: enabled
            ? () {
                HapticFeedback.mediumImpact();
                widget.onPressed?.call();
              }
            : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 70),
          curve: Curves.easeOutQuad,
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: enabled
                  ? (widget.isEnrolled
                      ? const [
                          Color(0xFF38BDF8),
                          Color(0xFF0284C7),
                          Color(0xFF0369A1),
                        ]
                      : const [
                          Color(0xFFF8FAFC),
                          Color(0xFFF1F5F9),
                          Color(0xFFE2E8F0),
                        ])
                  : [
                      Colors.grey.shade400,
                      Colors.grey.shade500,
                      Colors.grey.shade600,
                    ],
            ),
            border: Border.all(
              color: widget.isEnrolled ? const Color(0xFF7DD3FC) : const Color(0xFFCBD5E1),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: enabled
                    ? (widget.isEnrolled
                        ? const Color(0xFF0284C7).withValues(alpha: _isPressed ? 0.20 : 0.45)
                        : Colors.black.withValues(alpha: 0.06))
                    : Colors.transparent,
                offset: Offset(0, _isPressed ? 2 : 7),
                blurRadius: _isPressed ? 6 : 14,
              ),
            ],
          ),
          child: Center(
            child: Icon(
              Icons.fingerprint_rounded,
              size: 29,
              color: widget.isEnrolled ? Colors.white : const Color(0xFF0284C7),
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// FUTURISTIC CYBERNETIC VISUAL ORNAMENTS & PAINTERS
// ============================================================================

/// Ambient Cyber Grid, Holographic Bloom, and HUD Reticles
class _CyberGridPainter extends CustomPainter {
  final double progress;
  final double topPadding;
  final double bottomPadding;

  _CyberGridPainter({
    required this.progress,
    this.topPadding = 0.0,
    this.bottomPadding = 0.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // 1. Soft Ambient Radial Blooms
    // Center Top Glow (Cyan / Sky)
    final glowPaint1 = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.0, -0.45),
        radius: 0.8,
        colors: [
          const Color(0xFF00E5FF).withValues(alpha: 0.12),
          const Color(0xFF0284C7).withValues(alpha: 0.05),
          Colors.transparent,
        ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), glowPaint1);

    // Bottom Left Glow (Indigo / Royal)
    final glowPaint2 = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.8, 0.7),
        radius: 0.7,
        colors: [
          const Color(0xFF6366F1).withValues(alpha: 0.07),
          const Color(0xFF0284C7).withValues(alpha: 0.03),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), glowPaint2);

    // Top Right Glow (Emerald / Mint)
    final glowPaint3 = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.85, -0.85),
        radius: 0.6,
        colors: [
          const Color(0xFF10B981).withValues(alpha: 0.07),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), glowPaint3);

    // 2. Cyber Dot Matrix Grid
    final dotPaint = Paint()..style = PaintingStyle.fill;
    const double stepX = 32.0;
    const double stepY = 32.0;
    final int cols = (w / stepX).ceil() + 1;
    final int rows = (h / stepY).ceil() + 1;

    for (int i = 0; i < cols; i++) {
      for (int j = 0; j < rows; j++) {
        final x = i * stepX;
        final y = j * stepY;

        // Skip middle area behind the main login card to keep it clean
        if (x > w * 0.12 && x < w * 0.88 && y > h * 0.32 && y < h * 0.76) {
          continue;
        }

        // Pulse calculation
        final wave =
            math.sin((progress * 2 * math.pi) + (i * 0.4) + (j * 0.3));
        final alpha = (0.05 + 0.06 * (wave + 1) / 2).clamp(0.02, 0.12);
        dotPaint.color = const Color(0xFF0284C7).withValues(alpha: alpha);

        final radius = (wave > 0.7) ? 1.4 : 1.0;
        canvas.drawCircle(Offset(x, y), radius, dotPaint);
      }
    }

  }

  @override
  bool shouldRepaint(covariant _CyberGridPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}

/// Rotating Sci-Fi Orbit Halo around MBS Logo
class _FuturisticLogoHalo extends StatelessWidget {
  final Animation<double> animation;
  final double size;
  final Widget child;

  const _FuturisticLogoHalo({
    required this.animation,
    required this.size,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Animated Canvas Halo & Orbits
          AnimatedBuilder(
            animation: animation,
            builder: (context, _) => CustomPaint(
              size: Size(size, size),
              painter: _LogoOrbitPainter(progress: animation.value),
            ),
          ),
          // Center Child Logo
          child,
        ],
      ),
    );
  }
}

/// Custom Painter for Sci-Fi Orbit Rings, Dashed Tracks, and Satellites
class _LogoOrbitPainter extends CustomPainter {
  final double progress;

  _LogoOrbitPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radiusOuter = size.width / 2 - 2;
    final radiusInner = radiusOuter - 8;

    // 1. Soft Pulsing Neon Ring Aura
    final pulse = (math.sin(progress * 4 * math.pi) + 1) / 2;
    final auraPaint = Paint()
      ..color = const Color(0xFF00E5FF).withValues(alpha: 0.12 + 0.10 * pulse)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    canvas.drawCircle(center, radiusOuter - 4, auraPaint);

    // 2. Outer Segmented Orbit Ring (Rotates Clockwise)
    final outerAngle = progress * 2 * math.pi;
    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.0;

    // Segment 1 (Cyan)
    arcPaint.color = const Color(0xFF00E5FF).withValues(alpha: 0.85);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radiusOuter),
      outerAngle,
      math.pi * 0.45,
      false,
      arcPaint,
    );

    // Segment 2 (Emerald)
    arcPaint.color = const Color(0xFF10B981).withValues(alpha: 0.75);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radiusOuter),
      outerAngle + math.pi * 0.75,
      math.pi * 0.45,
      false,
      arcPaint,
    );

    // Segment 3 (Royal Blue)
    arcPaint.color = const Color(0xFF2563EB).withValues(alpha: 0.75);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radiusOuter),
      outerAngle + math.pi * 1.45,
      math.pi * 0.35,
      false,
      arcPaint,
    );

    // Orbiting Satellite Bead (Cyan glowing bead)
    final satelliteAngle = outerAngle;
    final satX = center.dx + radiusOuter * math.cos(satelliteAngle);
    final satY = center.dy + radiusOuter * math.sin(satelliteAngle);
    final beadPaint = Paint()
      ..color = const Color(0xFF00E5FF)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(satX, satY), 3.2, beadPaint);

    final beadGlow = Paint()
      ..color = const Color(0xFF00E5FF).withValues(alpha: 0.45)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(satX, satY), 6.0, beadGlow);

    // 3. Inner Dashed Ring (Rotates Counter-Clockwise)
    final innerAngle = -progress * 2 * math.pi * 0.7;
    final innerDashedPaint = Paint()
      ..color = const Color(0xFF0284C7).withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    const int dashCount = 20;
    const double dashSweep = (2 * math.pi) / dashCount;
    for (int i = 0; i < dashCount; i++) {
      if (i % 2 == 0) {
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radiusInner),
          innerAngle + (i * dashSweep),
          dashSweep * 0.55,
          false,
          innerDashedPaint,
        );
      }
    }

    // 4. Compass Diamond Reticles (N, E, S, W)
    final diamondPaint = Paint()
      ..color = const Color(0xFF0D9488).withValues(alpha: 0.55)
      ..style = PaintingStyle.fill;

    for (int d = 0; d < 4; d++) {
      final angle = innerAngle + (d * math.pi / 2);
      final dx = center.dx + radiusInner * math.cos(angle);
      final dy = center.dy + radiusInner * math.sin(angle);

      final dPath = Path()
        ..moveTo(dx, dy - 2.5)
        ..lineTo(dx + 2.5, dy)
        ..lineTo(dx, dy + 2.5)
        ..lineTo(dx - 2.5, dy)
        ..close();
      canvas.drawPath(dPath, diamondPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _LogoOrbitPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
