import 'dart:ui';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../services/api.dart';
import '../services/database.dart';
import '../services/preference.dart';
import '../services/sync.dart';
import '../utils/globals.dart' as globals;
import 'package:url_launcher/url_launcher.dart';
import 'home_page.dart';
import 'login_page.dart';
import 'permission_page.dart';

class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> with TickerProviderStateMixin {
  final _api = ApiService();
  final _db = DatabaseService();
  final _auth = PreferenceService.getAuth();
  String _version = '';
  late AnimationController _animCtrl;
  late Animation<double> _scaleAnim;
  late Animation<double> _fadeAnim;

  double _syncProgress = 0.05;
  String _syncStatus = 'Menghubungkan ke server...';

  @override
  void initState() {
    super.initState();

    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );

    _scaleAnim = Tween<double>(begin: 0.95, end: 1.0).animate(
      CurvedAnimation(
        parent: _animCtrl,
        curve: Curves.easeOutBack,
      ),
    );

    _fadeAnim = const AlwaysStoppedAnimation<double>(1.0);

    _animCtrl.forward();

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _initStartupAndSync();
    });
  }

  Future<void> _initStartupAndSync() async {
    try {
      PackageInfo packageInfo = await PackageInfo.fromPlatform();
      globals.appName = packageInfo.appName;
      globals.packageName = packageInfo.packageName;
      globals.version = packageInfo.version;
      globals.buildNumber = packageInfo.buildNumber;

      if (mounted) {
        setState(() => _version = packageInfo.version);
      }
    } catch (_) {}

    if (_auth != null && _auth!.token != null) {
      _api.setToken = _auth!.token!;
    }

    // Periksa konektivitas jaringan
    bool isOnline = false;
    try {
      final con = await Connectivity().checkConnectivity();
      isOnline = con.contains(ConnectivityResult.wifi) ||
          con.contains(ConnectivityResult.mobile);
    } catch (_) {}

    if (isOnline) {
      if (mounted) {
        setState(() {
          _syncProgress = 0.08;
          _syncStatus = 'Memeriksa versi aplikasi...';
        });
      }

      // 1. Verifikasi Versi Aplikasi: Force update jika versi di HP lebih rendah dari batas minimum server
      try {
        final versionConfig = await _api.checkAppVersion();
        if (versionConfig != null) {
          final bool forceUpdate = versionConfig['force_update'] == true;
          final String minVer =
              versionConfig['min_version']?.toString() ?? '1.0.5';
          final String latestVer =
              versionConfig['latest_version']?.toString() ?? '1.0.5';
          final int minBuild = (versionConfig['min_build'] is int)
              ? versionConfig['min_build'] as int
              : int.tryParse(versionConfig['min_build']?.toString() ?? '0') ??
                  0;
          final int latestBuild = (versionConfig['latest_build'] is int)
              ? versionConfig['latest_build'] as int
              : int.tryParse(versionConfig['latest_build']?.toString() ?? '0') ??
                  0;
          final int currentBuild = int.tryParse(globals.buildNumber) ?? 0;
          final String currentVer =
              (globals.version.isNotEmpty) ? globals.version : '1.0.5';
          final String playStoreUrl = versionConfig['playstore_url']
                  ?.toString() ??
              'https://play.google.com/store/apps/details?id=id.indexim.mbs&hl=id';
          final String dialogTitle = versionConfig['title']?.toString() ??
              'Update Aplikasi Tersedia';
          final String dialogMsg = versionConfig['message']?.toString() ??
              'Versi aplikasi Anda saat ini sudah usang. Harap perbarui ke versi terbaru di Google Play Store untuk dapat melanjutkan penggunaan MBS SAP.';
          final String releaseNotes =
              versionConfig['release_notes']?.toString() ?? '';

          final bool isMandatory = _isVersionLower(currentVer, minVer) ||
              (currentBuild > 0 && minBuild > 0 && currentBuild < minBuild) ||
              (forceUpdate && (_isVersionLower(currentVer, latestVer) || (currentBuild > 0 && latestBuild > 0 && currentBuild < latestBuild)));

          final bool isOptional = !isMandatory && (
              _isVersionLower(currentVer, latestVer) ||
              (currentBuild > 0 && latestBuild > 0 && currentBuild < latestBuild)
          );

          if (isMandatory && mounted) {
            await _showForceUpdateDialog(
              currentVersion: currentVer,
              targetVersion: minVer.isNotEmpty ? minVer : latestVer,
              playStoreUrl: playStoreUrl,
              title: dialogTitle,
              message: dialogMsg,
              releaseNotes: releaseNotes,
              isMandatory: true,
            );
            return; // Hentikan inisialisasi agar user wajib update ke Play Store
          } else if (isOptional && mounted) {
            await _showForceUpdateDialog(
              currentVersion: currentVer,
              targetVersion: latestVer,
              playStoreUrl: playStoreUrl,
              title: 'Pembaruan Tersedia',
              message: 'Versi terbaru Indexsafe Evolution v$latestVer telah tersedia di Play Store. Anda dapat memperbarui sekarang untuk mendapatkan fitur terbaru.',
              releaseNotes: releaseNotes,
              isMandatory: false,
            );
          }
        }
      } catch (err) {
        debugPrint('[SplashPage] Gagal memeriksa versi aplikasi: $err');
      }

      if (mounted) {
        setState(() {
          _syncProgress = 0.12;
          _syncStatus = 'Memeriksa kesiapan data offline tambang...';
        });
      }

      // Dataset kartu berisi data personal karyawan. Sinkronisasi penuh hanya
      // boleh dilakukan setelah sesi akun tervalidasi, bukan dari endpoint
      // anonim sebelum login. Setelah sekali login, cache tetap dipakai penuh
      // ketika perangkat offline.
      final isSynced = PreferenceService.isMasterDataSynced();
      final hasAuthenticatedSession = _auth?.token != null &&
          _auth!.token!.isNotEmpty &&
          !_auth!.token!.startsWith('offline_token_');
      if (!isSynced && hasAuthenticatedSession) {
        if (mounted) {
          setState(() {
            _syncProgress = 0.18;
            _syncStatus =
                'Mengunduh data master keselamatan untuk offline mode...';
          });
        }

        // Unduh seluruh master data ke database lokal SQLite
        await syncAllMasterData(
          db: _db,
          api: _api,
          onProgress: (masterName, percent, statusText) {
            if (mounted) {
              setState(() {
                _syncProgress = 0.18 + (percent / 100.0) * 0.65;
                _syncStatus = statusText;
              });
            }
          },
        );
      } else if (isSynced) {
        if (mounted) {
          setState(() {
            _syncProgress = 0.80;
            _syncStatus = 'Konfigurasi sistem lokal terverifikasi';
          });
        }
        await Future.delayed(const Duration(milliseconds: 350));
      } else if (mounted) {
        setState(() {
          _syncProgress = 0.80;
          _syncStatus = 'Login diperlukan untuk menyiapkan data offline';
        });
      }

      // Validasi akun & profil login untuk persiapan offline
      if (_auth != null && _auth!.token != null) {
        if (mounted) {
          setState(() {
            _syncProgress = 0.90;
            _syncStatus =
                'Sedang melakukan sinkronisasi data awal sebelum aplikasi berjalan...';
          });
        }

        try {
          final pRes = await _api.getProfile();
          await pRes.fold((_) async {}, (profile) async {
            PreferenceService.setProfile(profile);

            // Simpan akun ke SQLite employees agar bisa verifikasi offline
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

            final pwd = PreferenceService.getPassword() ??
                PreferenceService.getOfflinePassword() ??
                '';
            if (pwd.isNotEmpty) {
              await PreferenceService.setOfflineCredentials(
                nik: profile.noNik ?? '',
                password: pwd,
                fullName: profile.namaLengkap,
              );
            }
          });
        } catch (_) {}

        // Unduh riwayat keselamatan awal pengguna agar menu terbuka instan & offline ready
        try {
          await syncUserHistoricalData(
            db: _db,
            api: _api,
            onProgress: (status, percent) {
              if (mounted) {
                setState(() {
                  _syncProgress = 0.90 + (percent / 100.0) * 0.09;
                  _syncStatus = status;
                });
              }
            },
          ).timeout(const Duration(seconds: 8), onTimeout: () => false);
        } catch (_) {}
      }

      if (mounted) {
        setState(() {
          _syncProgress = 1.0;
          _syncStatus = 'Selesai! Sistem siap digunakan';
        });
      }
    } else {
      // PERANGKAT DALAM MODE OFFLINE
      if (mounted) {
        setState(() {
          _syncProgress = 1.0;
          _syncStatus = 'Mode Siaga Offline (Data lokal siap)';
        });
      }
      await Future.delayed(const Duration(milliseconds: 600));
    }

    await Future.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;

    final Widget targetPage = (_auth != null && _auth!.token != null)
        ? const HomePage()
        : const LoginPage();

    if (_auth != null && _auth!.token != null) {
      globals.currentPage = 0;
    }

    // Wajibkan seluruh izin penting K3 terpenuhi saat awal aplikasi dibuka/diinstal
    final hasAllPermissions = await PermissionPage.hasAllRequiredPermissions();
    if (!mounted) return;

    if (!hasAllPermissions) {
      await Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(
          builder: (context) => PermissionPage(nextDestination: targetPage),
        ),
        (route) => false,
      );
    } else {
      await Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (context) => targetPage),
        (route) => false,
      );
    }
  }

  bool _isVersionLower(String current, String target) {
    try {
      final cParts =
          current.split('.').map((e) => int.tryParse(e) ?? 0).toList();
      final tParts =
          target.split('.').map((e) => int.tryParse(e) ?? 0).toList();
      for (int i = 0; i < 3; i++) {
        final c = i < cParts.length ? cParts[i] : 0;
        final t = i < tParts.length ? tParts[i] : 0;
        if (c < t) return true;
        if (c > t) return false;
      }
    } catch (_) {}
    return false;
  }

  Future<void> _openPlayStore(String playStoreUrl) async {
    const fallback =
        'https://play.google.com/store/apps/details?id=id.indexim.mbs&hl=id';
    try {
      final marketUri = Uri.parse('market://details?id=id.indexim.mbs');
      if (await canLaunchUrl(marketUri)) {
        await launchUrl(marketUri, mode: LaunchMode.externalApplication);
        return;
      }
    } catch (_) {}

    try {
      final webUri = Uri.parse(playStoreUrl);
      await launchUrl(webUri, mode: LaunchMode.externalApplication);
    } catch (_) {
      final fallbackUri = Uri.parse(fallback);
      await launchUrl(fallbackUri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _openWebPortal() async {
    const webUrl = 'https://mbssap.indexim.id/';
    try {
      final uri = Uri.parse(webUrl);
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  Future<void> _showForceUpdateDialog({
    required String currentVersion,
    required String targetVersion,
    required String playStoreUrl,
    required String title,
    required String message,
    required String releaseNotes,
    bool isMandatory = true,
  }) async {
    await showGeneralDialog(
      context: context,
      barrierDismissible: !isMandatory,
      barrierLabel: 'Tutup',
      barrierColor: const Color(0xFF020617).withValues(alpha: 0.62),
      transitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (BuildContext ctx, _, __) {
        return PopScope(
          canPop: !isMandatory,
          child: Dialog(
            backgroundColor: Colors.transparent,
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.96),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.92),
                      width: 1.4,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0F172A).withValues(alpha: 0.28),
                        blurRadius: 34,
                        offset: const Offset(0, 18),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Header banner gelap yang bersih & modern
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color(0xFF0F172A),
                              Color(0xFF1E293B),
                              Color(0xFF0F3D3E),
                            ],
                          ),
                        ),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: (isMandatory
                                        ? const Color(0xFFF59E0B)
                                        : const Color(0xFF10B981))
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: (isMandatory
                                          ? const Color(0xFFFBBF24)
                                          : const Color(0xFF34D399))
                                      .withValues(alpha: 0.45),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    isMandatory
                                        ? Icons.priority_high_rounded
                                        : Icons.auto_awesome_rounded,
                                    size: 12,
                                    color: isMandatory
                                        ? const Color(0xFFFBBF24)
                                        : const Color(0xFF34D399),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    isMandatory
                                        ? 'PEMBARUAN WAJIB'
                                        : 'VERSI TERBARU TERSEDIA',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.8,
                                      color: isMandatory
                                          ? const Color(0xFFFDE68A)
                                          : const Color(0xFFA7F3D0),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                            Container(
                              width: 58,
                              height: 58,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: const LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    Color(0xFF14B8A6),
                                    Color(0xFF0284C7),
                                  ],
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF14B8A6)
                                        .withValues(alpha: 0.38),
                                    blurRadius: 16,
                                    offset: const Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.system_update_rounded,
                                color: Colors.white,
                                size: 28,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              title,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 5),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.14),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'v$currentVersion',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF94A3B8),
                                    ),
                                  ),
                                  const Padding(
                                    padding:
                                        EdgeInsets.symmetric(horizontal: 8),
                                    child: Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 13,
                                      color: Color(0xFF38BDF8),
                                    ),
                                  ),
                                  Text(
                                    'v$targetVersion',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF34D399),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Body bersih & fokus
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              message,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 12.5,
                                height: 1.5,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFF475569),
                              ),
                            ),
                            if (releaseNotes.isNotEmpty) ...[
                              const SizedBox(height: 14),
                              Container(
                                width: double.infinity,
                                constraints:
                                    const BoxConstraints(maxHeight: 130),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                      color: const Color(0xFFE2E8F0)),
                                ),
                                child: SingleChildScrollView(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Row(
                                        children: [
                                          Icon(Icons.notes_rounded,
                                              size: 14,
                                              color: Color(0xFF0F766E)),
                                          SizedBox(width: 6),
                                          Text(
                                            'Catatan Pembaruan',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF0F172A),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        releaseNotes,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          height: 1.45,
                                          color: Color(0xFF475569),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 18),

                            // Primary CTA: Update di Google Play
                            SizedBox(
                              width: double.infinity,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  gradient: const LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      Color(0xFF0F766E),
                                      Color(0xFF0D9488),
                                    ],
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFF0F766E)
                                          .withValues(alpha: 0.3),
                                      blurRadius: 12,
                                      offset: const Offset(0, 5),
                                    ),
                                  ],
                                ),
                                child: ElevatedButton.icon(
                                  onPressed: () => _openPlayStore(playStoreUrl),
                                  icon: const Icon(Icons.shop_two_rounded,
                                      size: 18),
                                  label: const Text(
                                    'Perbarui di Google Play',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.transparent,
                                    shadowColor: Colors.transparent,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 14),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            const SizedBox(height: 10),

                            // Secondary Actions
                            if (!isMandatory)
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () => Navigator.of(ctx).pop(),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor:
                                            const Color(0xFF475569),
                                        backgroundColor:
                                            const Color(0xFFF8FAFC),
                                        side: const BorderSide(
                                            color: Color(0xFFCBD5E1)),
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 12),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                      ),
                                      child: const Text(
                                        'Nanti Saja',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: _openWebPortal,
                                      icon: const Icon(Icons.language_rounded,
                                          size: 15),
                                      label: const Text(
                                        'Web Portal',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor:
                                            const Color(0xFF0284C7),
                                        backgroundColor:
                                            const Color(0xFFF0F9FF),
                                        side: const BorderSide(
                                            color: Color(0xFFBAE6FD)),
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 12),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            else
                              SizedBox(
                                width: double.infinity,
                                child: TextButton.icon(
                                  onPressed: _openWebPortal,
                                  icon: const Icon(Icons.language_rounded,
                                      size: 15, color: Color(0xFF0284C7)),
                                  label: const Text(
                                    'Atau buka via Web Portal (mbssap.indexim.id)',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF0284C7),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (ctx, anim, secAnim, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutBack);
        return FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.9, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final percent = (_syncProgress * 100).clamp(0, 100).toInt();

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: Stack(
        children: [
          // Ambient background glow
          Positioned(
            top: -50,
            left: -50,
            child: Container(
              width: 250,
              height: 250,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    const Color(0xFF0D9488).withValues(alpha: 0.12),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -60,
            right: -60,
            child: Container(
              width: 300,
              height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    const Color(0xFF1E40AF).withValues(alpha: 0.10),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          // Main Center Content
          SafeArea(
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Spacer(flex: 2),

                  // Animated MBS Logo
                  ScaleTransition(
                    scale: _scaleAnim,
                    child: FadeTransition(
                      opacity: _fadeAnim,
                      child: Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF0F766E)
                                  .withValues(alpha: 0.14),
                              blurRadius: 36,
                              spreadRadius: 8,
                              offset: const Offset(0, 8),
                            ),
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              blurRadius: 12,
                              spreadRadius: 2,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Image.asset(
                          'assets/images/logo-mbs.png',
                          width: 140,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 28),

                  // App Title
                  FadeTransition(
                    opacity: _fadeAnim,
                    child: Column(
                      children: [
                        const Text(
                          'INDEXSAFE EVOLUTION',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.5,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Mining Safety Operations & Behavior System',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: Colors.grey.shade600,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const Spacer(flex: 2),

                  // Executive Animated Loading System
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Sleek Progress Track
                      Container(
                        width: 220,
                        height: 6,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            curve: Curves.easeOutCubic,
                            width: 220 * _syncProgress.clamp(0.0, 1.0),
                            height: 6,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(3),
                              color: const Color(0xFF2563EB),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF0D9488)
                                      .withValues(alpha: 0.35),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      // Dynamic Status Text
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Text(
                          _syncStatus,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey.shade700,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$percent%',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: Colors.grey.shade400,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ],
                  ),

                  const Spacer(flex: 1),

                  // Footer Info
                  Text(
                    'PT INDEXIM COALINDO',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
                      color: Colors.grey.shade700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Versi $_version',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.grey.shade500,
                    ),
                  ),
                  const SizedBox(height: 18),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
