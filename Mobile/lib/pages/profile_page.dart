import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/profile_model.dart';
import '../services/api.dart';
import '../services/background.dart';
import '../services/database.dart';
import '../services/fcm_service.dart';
import '../services/notification.dart';
import '../services/preference.dart';
import '../utils/globals.dart' as globals;
import '../utils/helpers.dart';
import '../widgets/snackbar_msg.dart';
import 'about_page.dart';
import 'change_password_page.dart';
import 'license_agreement_page.dart';
import '../services/biometric_service.dart';
import 'login_page.dart';
import 'privacy_policy_page.dart';
import 'roster_settings_page.dart';
import 'sync_page.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _scrollCtrl = ScrollController();
  final _api = ApiService();
  ProfileModel? _profile = PreferenceService.getProfile();
  ImageProvider? _image;
  bool _isUploading = false;
  bool _isRefreshingProfile = false;
  bool _isBiometricActive = false;

  @override
  void initState() {
    super.initState();

    _isBiometricActive = BiometricService.instance.isBiometricEnabled();

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (globals.version.isEmpty) {
          final pi = await PackageInfo.fromPlatform();
          globals.version = pi.version;
          globals.buildNumber = pi.buildNumber;
        }
      } catch (_) {}
      _loadProfileImage();
      _fetchLatestProfile();
    });
  }

  Future<void> _toggleBiometrics(bool enable) async {
    if (enable) {
      final nik = _profile?.noNik ?? PreferenceService.getUser() ?? '';
      final pswd = PreferenceService.getPassword() ?? '';
      if (nik.isEmpty || pswd.isEmpty) {
        SnackBarMsg.warning(context, 'Kredensial belum tersimpan. Silakan login ulang.');
        return;
      }
      final success = await BiometricService.instance.enrollBiometrics(nik: nik, password: pswd);
      if (success && mounted) {
        setState(() => _isBiometricActive = true);
        SnackBarMsg.success(context, 'Login Sidik Jari berhasil diaktifkan');
      }
    } else {
      await BiometricService.instance.disableBiometrics();
      if (mounted) {
        setState(() => _isBiometricActive = false);
        SnackBarMsg.info(context, 'Login Sidik Jari dinonaktifkan');
      }
    }
  }

  Future<void> _fetchLatestProfile() async {
    if (_isRefreshingProfile) return;
    setState(() => _isRefreshingProfile = true);
    try {
      final res = await _api.getProfile();
      res.fold((error) {
        debugPrint('Error fetching latest profile: ${error['message']}');
      }, (profile) async {
        await PreferenceService.setProfile(profile);
        if (mounted) {
          setState(() {
            _profile = profile;
          });
          _loadProfileImage();
        }
      });

      // Fallback langsung ke /api/permit-simper/{nik} jika permit belum terisi di /profile
      final nik = (_profile?.noNik ?? PreferenceService.getOfflineNik() ?? '').trim();
      if (nik.isNotEmpty && (_profile?.permitNomor?.trim().isEmpty ?? true)) {
        final permitData = await _api.getPermitSimper(nik);
        if (permitData != null && _profile != null) {
          final pNo = permitData['permit_nomor']?.toString().trim();
          if (pNo != null && pNo.isNotEmpty) {
            _profile!.permitNomor = pNo;
            _profile!.hasPermit = permitData['has_permit'] == true || pNo.isNotEmpty;
            _profile!.masaAktifPermit =
                permitData['masa_aktif_permit']?.toString() ??
                permitData['berakhir_kerja']?.toString() ??
                permitData['last_expired']?.toString();
            _profile!.permitStatus = permitData['permit_status']?.toString();
            _profile!.isPermitActive = permitData['is_permit_active'] as bool?;
            if (permitData['simper_nomor'] != null) {
              _profile!.simperNomor = permitData['simper_nomor']?.toString();
              _profile!.hasSimper = permitData['has_simper'] == true;
              _profile!.simperStatus = permitData['simper_status']?.toString();
              _profile!.simperExpiredDate = permitData['simper_expired_date']?.toString();
              _profile!.simperMasaBerlaku = permitData['masa_berlaku']?.toString();
              _profile!.jenisSim = permitData['jenis_sim']?.toString();
              _profile!.nomorSim = permitData['nomor_sim']?.toString();
              _profile!.isSimperActive = permitData['is_simper_active'] as bool?;
            }
            await PreferenceService.setProfile(_profile!);
            if (mounted) setState(() {});
          }
        }
      }
    } catch (e) {
      debugPrint('Exception fetching profile: $e');
    } finally {
      if (mounted) setState(() => _isRefreshingProfile = false);
    }
  }

  Future<void> _loadProfileImage() async {
    try {
      final temp = '${(await getTemporaryDirectory()).path}/';

      if (_profile != null &&
          _profile!.foto != null &&
          _profile!.foto!.isNotEmpty) {
        final localFile = File(_profile!.foto!);
        final tempFile = File(temp + _profile!.foto!);

        if (localFile.existsSync()) {
          setState(() => _image = MemoryImage(localFile.readAsBytesSync()));
        } else if (tempFile.existsSync()) {
          setState(() => _image = MemoryImage(tempFile.readAsBytesSync()));
        } else {
          await _api.dio.download(
            '${_api.baseUrl}/image/${_profile!.foto}',
            temp + _profile!.foto!,
          );
          if (!mounted) return;
          if (tempFile.existsSync()) {
            setState(() => _image = MemoryImage(tempFile.readAsBytesSync()));
          }
        }
      }
    } catch (e) {
      debugPrint('Error loading profile image: $e');
    }
  }

  Future<void> _pickAndUploadPhoto(ImageSource source) async {
    try {
      final file = await pickImage(source: source);
      if (file != null && _profile != null) {
        final cropped = await ImageCropper().cropImage(
          sourcePath: file.path,
          aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
          compressFormat: ImageCompressFormat.jpg,
          compressQuality: 92,
          uiSettings: [
            AndroidUiSettings(
              toolbarTitle: 'Atur Foto Profil',
              toolbarColor: const Color(0xFF0F172A),
              toolbarWidgetColor: Colors.white,
              activeControlsWidgetColor: const Color(0xFF2563EB),
              hideBottomControls: false,
              lockAspectRatio: true,
              cropStyle: CropStyle.circle,
            ),
            IOSUiSettings(title: 'Atur Foto Profil'),
          ],
        );
        if (cropped == null) return;
        final croppedFile = File(cropped.path);
        setState(() {
          _isUploading = true;
          _image = MemoryImage(croppedFile.readAsBytesSync());
        });

        _profile!.foto = croppedFile.path;
        await PreferenceService.setProfile(_profile!);

        final res = await _api.changeProfile(croppedFile);
        if (!mounted) return;
        res.fold((error) {
          SnackBarMsg.danger(context, error['message'].toString());
        }, (response) {
          SnackBarMsg.success(context, 'Foto profil berhasil diperbarui');
        });
      }
    } catch (e) {
      debugPrint('Error uploading photo: $e');
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  void _showPhotoOptions() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 20),
              decoration: BoxDecoration(
                color: const Color(0xFFCBD5E1),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const Text(
              'Ubah Foto Profil',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Pilih sumber foto untuk memperbarui avatar Anda',
              style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () {
                      Navigator.pop(ctx);
                      _pickAndUploadPhoto(ImageSource.camera);
                    },
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF009688).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: const Color(0xFF009688).withValues(alpha: 0.3),
                        ),
                      ),
                      child: const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.camera_alt_rounded,
                              color: Color(0xFF009688), size: 28),
                          SizedBox(height: 8),
                          Text(
                            'Kamera',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF009688),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: InkWell(
                    onTap: () {
                      Navigator.pop(ctx);
                      _pickAndUploadPhoto(ImageSource.gallery);
                    },
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1D4ED8).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: const Color(0xFF1D4ED8).withValues(alpha: 0.3),
                        ),
                      ),
                      child: const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.photo_library_rounded,
                              color: Color(0xFF1D4ED8), size: 28),
                          SizedBox(height: 8),
                          Text(
                            'Galeri',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF1D4ED8),
                            ),
                          ),
                        ],
                      ),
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

  void _confirmSyncMaster() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.sync_rounded, color: Color(0xFF009688)),
            SizedBox(width: 10),
            Text(
              'Sinkronisasi Master',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        content: const Text(
          'Aplikasi akan mengunduh ulang seluruh master data dari server. Proses ini memastikan referensi area, lokasi, dan modul selalu mutakhir.\n\nLanjutkan?',
          style: TextStyle(fontSize: 13, height: 1.4, color: Color(0xFF475569)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child:
                const Text('Batal', style: TextStyle(color: Color(0xFF64748B))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF009688),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () {
              globals.reSync = true;
              PreferenceService.setDataSync(<String, int>{});
              Navigator.pop(ctx);
              Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(builder: (context) => SyncPage(_profile!)),
                (route) => false,
              );
            },
            child: const Text('Sinkronkan Sekarang'),
          ),
        ],
      ),
    );
  }

  void _confirmLogout() {
    HapticFeedback.lightImpact();
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Tutup',
      barrierColor: const Color(0xFF020617).withValues(alpha: .58),
      transitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (ctx, anim1, anim2) => _UniqueLogoutDialog(
        userName: _profile?.namaLengkap ?? 'Pengguna Indexsafe',
        userNik: _profile?.noNik ?? '-',
        userCompany: _profile?.company ?? 'Indexsafe Evolution',
        onConfirmed: () {
          Navigator.pop(ctx);
          _performLogout();
        },
        onCancelled: () => Navigator.pop(ctx),
      ),
      transitionBuilder: (ctx, anim, secAnim, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutBack);
        return FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.88, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  Future<void> _performLogout() async {
    NotificationService.cancelAll();
    await NotificationService.syncLauncherBadge(0);
    final isRunning = await BackgroundService.instance.isRunning();
    if (isRunning) BackgroundService.instance.stop();

    try {
      await _api.logout().timeout(const Duration(seconds: 5));
    } catch (_) {}

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('bgToken');
    await prefs.remove('bgProfile');
    await prefs.remove('cached_hazard_map_json');

    await DatabaseService().clearLocalNotifications();
    await PreferenceService.setNotifCounts(unread: 0, unactioned: 0);
    await PreferenceService.removeAuth();
    await PreferenceService.removeProfile();

    if (!mounted) return;
    await Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (context) => const LoginPage()),
      (route) => false,
    );
  }

  Future<void> _requestNotificationPermission() async {
    final enable = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Aktifkan notifikasi keselamatan?'),
        content: const Text(
          'Notifikasi digunakan untuk penugasan, approval, pembaruan safety, dan status tindak lanjut. Anda dapat mengubahnya kapan saja di Pengaturan Android.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Nanti saja'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Aktifkan'),
          ),
        ],
      ),
    );
    if (enable != true) return;
    final granted = await FCMService.requestPermissionFromUser();
    if (!mounted) return;
    SnackBarMsg.success(
      context,
      granted
          ? 'Notifikasi keselamatan telah diaktifkan'
          : 'Izin notifikasi belum diberikan',
    );
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nama = _profile?.namaLengkap?.trim() ?? 'PENGGUNA INDEXSAFE';
    final posisi = (_profile?.posisi?.trim().isNotEmpty == true)
        ? _profile!.posisi!.trim()
        : 'Staff';
    final jabatan = (_profile?.jabatan?.trim().isNotEmpty == true)
        ? _profile!.jabatan!.trim()
        : ((_profile?.level?.trim().isNotEmpty == true)
            ? _profile!.level!.trim()
            : ((_profile?.grade?.trim().isNotEmpty == true)
                ? _profile!.grade!.trim()
                : posisi));
    final depart = _profile?.depart?.trim() ?? '-';
    final nik = _profile?.noNik?.trim() ?? '-';
    final company = _profile?.company?.trim() ?? 'PT Indexim Coalindo';
    final permitNomor = _profile?.permitNomor?.trim() ?? '';
    final masaAktifPermit = _profile?.masaAktifPermit?.trim() ?? '';

    // Hitung status kedaluwarsa permit (peringatan merah jika <= 3 bulan / 90 hari)
    DateTime? permitExpiryDate;
    if (masaAktifPermit.isNotEmpty) {
      final parsed = DateTime.tryParse(masaAktifPermit);
      if (parsed != null) {
        permitExpiryDate = parsed;
      } else {
        final parts = masaAktifPermit.split(RegExp(r'[-/]'));
        if (parts.length == 3) {
          if (parts[0].length == 4) {
            final y = int.tryParse(parts[0]);
            final m = int.tryParse(parts[1]);
            final d = int.tryParse(parts[2]);
            if (y != null && m != null && d != null)
              permitExpiryDate = DateTime(y, m, d);
          } else if (parts[2].length == 4) {
            final d = int.tryParse(parts[0]);
            final m = int.tryParse(parts[1]);
            final y = int.tryParse(parts[2]);
            if (y != null && m != null && d != null)
              permitExpiryDate = DateTime(y, m, d);
          }
        }
      }
    }

    bool isPermitExpiringSoon = false;
    bool isPermitExpired = false;
    String permitWarningText = '';

    if (permitExpiryDate != null) {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final expiryDay = DateTime(
          permitExpiryDate.year, permitExpiryDate.month, permitExpiryDate.day);
      final diff = expiryDay.difference(today).inDays;

      if (diff < 0) {
        isPermitExpired = true;
        isPermitExpiringSoon = true;
        permitWarningText =
            'Masa berlaku permit telah kedaluwarsa (${diff.abs()} hari lalu). Segera lakukan perpanjangan permit!';
      } else if (diff <= 90) {
        // 3 bulan (~90 hari)
        isPermitExpiringSoon = true;
        final months = (diff / 30).ceil();
        permitWarningText = diff <= 30
            ? 'PERMIT MAU HABIS: Sisa $diff hari lagi! Segera ajukan perpanjangan permit.'
            : 'PERMIT MAU HABIS: Sisa ~$months bulan ($diff hari)! Segera ajukan perpanjangan permit.';
      }
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FA),
      body: RefreshIndicator(
        color: const Color(0xFF009688),
        onRefresh: _fetchLatestProfile,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          controller: _scrollCtrl,
          child: Column(
            children: [
              _buildReferenceProfileHero(
                nama: nama,
                posisi: posisi,
                jabatan: jabatan,
                nik: nik,
                company: company,
                depart: depart,
                permitNomor: permitNomor,
                masaAktifPermit: masaAktifPermit,
                isPermitExpiringSoon: isPermitExpiringSoon,
                isPermitExpired: isPermitExpired,
              ),
              if (false)
                // Legacy hero retained temporarily while the new composition is validated.
                SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: EdgeInsets.zero,
                    child: Container(
                      width: double.infinity,
                      clipBehavior: Clip.antiAlias,
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                      decoration: BoxDecoration(
                        borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(28),
                        ),
                        image: const DecorationImage(
                          image: AssetImage(
                              'assets/images/profile-mine-sunset.png'),
                          fit: BoxFit.cover,
                          alignment: Alignment.center,
                        ),
                        border: Border(
                          bottom: BorderSide(
                            color: Color(0xFFFFEDD5),
                            width: 1,
                          ),
                        ),
                      ),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      Color(0xFF431407).withValues(alpha: .30),
                                      Color(0xFF431407).withValues(alpha: .58),
                                    ],
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: -58,
                            bottom: -48,
                            child: Transform.rotate(
                              angle: -0.42,
                              child: Container(
                                width: 265,
                                height: 98,
                                color: const Color(0xFFC2410C)
                                    .withValues(alpha: .78),
                              ),
                            ),
                          ),
                          Positioned(
                            right: -76,
                            bottom: -44,
                            child: Transform.rotate(
                              angle: 0.42,
                              child: Container(
                                width: 255,
                                height: 90,
                                color: const Color(0xFF431407)
                                    .withValues(alpha: .56),
                              ),
                            ),
                          ),
                          // Unsur Kuning - Pendar Cahaya Hangat di Kanan Atas (Seamless Feathering)
                          Positioned(
                            top: -60,
                            right: -50,
                            child: IgnorePointer(
                              child: Container(
                                width: 220,
                                height: 220,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      const Color(0xFFFDE047)
                                          .withValues(alpha: 0.20),
                                      const Color(0xFFFDE047)
                                          .withValues(alpha: 0.08),
                                      const Color(0xFFFDE047)
                                          .withValues(alpha: 0.02),
                                      Colors.transparent,
                                    ],
                                    stops: const [0.0, 0.35, 0.70, 1.0],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Unsur Biru Muda Sedikit - Pendar Cahaya Lembut di Bagian Atas
                          Positioned(
                            top: -30,
                            left: 45,
                            child: IgnorePointer(
                              child: Container(
                                width: 150,
                                height: 150,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      const Color(0xFF38BDF8)
                                          .withValues(alpha: 0.16),
                                      const Color(0xFF38BDF8)
                                          .withValues(alpha: 0.05),
                                      Colors.transparent,
                                    ],
                                    stops: const [0.0, 0.50, 1.0],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Unsur Hijau Tipis - Pendar Cahaya Halus di Kiri Bawah
                          Positioned(
                            bottom: -45,
                            left: -35,
                            child: IgnorePointer(
                              child: Container(
                                width: 170,
                                height: 170,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      const Color(0xFF34D399)
                                          .withValues(alpha: 0.16),
                                      const Color(0xFF34D399)
                                          .withValues(alpha: 0.04),
                                      Colors.transparent,
                                    ],
                                    stops: const [0.0, 0.50, 1.0],
                                  ),
                                ),
                              ),
                            ),
                          ),

                          Column(
                            children: [
                              // Tag Header Card: Company & Departemen (Frosted Glassmorphism Clean)
                              Row(
                                children: [
                                  // Company Pill
                                  Flexible(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 9, vertical: 4.5),
                                      decoration: BoxDecoration(
                                        color: Colors.white
                                            .withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: Colors.white
                                              .withValues(alpha: 0.28),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.business_rounded,
                                              size: 12,
                                              color: Color(0xFF7DD3FC)),
                                          const SizedBox(width: 5),
                                          Flexible(
                                            child: Text(
                                              company.toUpperCase(),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w800,
                                                color: Colors.white,
                                                letterSpacing: 0.4,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  // Departemen Pill
                                  Flexible(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 4.5),
                                      decoration: BoxDecoration(
                                        color: Colors.white
                                            .withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: Colors.white
                                              .withValues(alpha: 0.28),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.work_outline_rounded,
                                              size: 12,
                                              color: Color(0xFF6EE7B7)),
                                          const SizedBox(width: 4),
                                          Flexible(
                                            child: Text(
                                              depart.toUpperCase(),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w800,
                                                color: Colors.white,
                                                letterSpacing: 0.4,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  // Tombol i (QR Code NIK Modal)
                                  Material(
                                    color: Colors.transparent,
                                    child: InkWell(
                                      onTap: () => _showNikQrModal(
                                        context: context,
                                        nik: nik,
                                        nama: nama,
                                        posisi: posisi,
                                        jabatan: jabatan,
                                        company: company,
                                        depart: depart,
                                        permitNomor: permitNomor,
                                        masaAktif: masaAktifPermit,
                                        isPermitExpiringSoon:
                                            isPermitExpiringSoon,
                                        isPermitExpired: isPermitExpired,
                                        qrCode: _profile?.qrCode,
                                      ),
                                      borderRadius: BorderRadius.circular(20),
                                      child: Container(
                                        padding: const EdgeInsets.all(5),
                                        decoration: BoxDecoration(
                                          color: Colors.white
                                              .withValues(alpha: 0.15),
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: Colors.white
                                                .withValues(alpha: 0.3),
                                            width: 1.2,
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.info_outline_rounded,
                                          size: 15,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),

                              const SizedBox(height: 16),

                              // Profil Horizontal: Foto di Kiri, Detail di Kanan
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  // Avatar di sebelah kiri (radius 34)
                                  GestureDetector(
                                    onTap: _showPhotoOptions,
                                    child: Stack(
                                      alignment: Alignment.bottomRight,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(2.5),
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                                color: Colors.white,
                                                width: 2.2),
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black
                                                    .withValues(alpha: 0.3),
                                                blurRadius: 10,
                                                offset: const Offset(0, 3),
                                              ),
                                            ],
                                          ),
                                          child: CircleAvatar(
                                            radius: 34,
                                            backgroundColor:
                                                const Color(0xFF1E293B),
                                            child: _isUploading
                                                ? const SizedBox(
                                                    width: 22,
                                                    height: 22,
                                                    child:
                                                        CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: Colors.white,
                                                    ),
                                                  )
                                                : _image != null
                                                    ? ClipOval(
                                                        child: Image(
                                                          image: _image!,
                                                          width: 68,
                                                          height: 68,
                                                          fit: BoxFit.cover,
                                                        ),
                                                      )
                                                    : const Icon(
                                                        Icons.person_rounded,
                                                        size: 40,
                                                        color:
                                                            Color(0xFF94A3B8),
                                                      ),
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.all(4.5),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFEA580C),
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                                color: Colors.white,
                                                width: 1.6),
                                          ),
                                          child: const Icon(
                                            Icons.camera_alt_rounded,
                                            size: 11,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),

                                  const SizedBox(width: 12),

                                  // Detail Identitas di Kanan
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          nama.toUpperCase(),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w800,
                                            color: Colors.white,
                                            letterSpacing: 0.3,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          posisi,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFFE2E8F0),
                                            height: 1.2,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            // Level / Jabatan Badge
                                            if (jabatan.isNotEmpty &&
                                                jabatan.trim().toUpperCase() !=
                                                    posisi.trim().toUpperCase())
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 7,
                                                        vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.22),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  border: Border.all(
                                                    color:
                                                        const Color(0xFFFDE047)
                                                            .withValues(
                                                                alpha: 0.35),
                                                    width: 0.8,
                                                  ),
                                                ),
                                                child: Text(
                                                  jabatan.toUpperCase(),
                                                  style: const TextStyle(
                                                    fontSize: 9,
                                                    fontWeight: FontWeight.w800,
                                                    color: Color(0xFFFDE047),
                                                    letterSpacing: 0.4,
                                                  ),
                                                ),
                                              ),
                                            // NIK Chip (Tap untuk QR)
                                            InkWell(
                                              onTap: () => _showNikQrModal(
                                                context: context,
                                                nik: nik,
                                                nama: nama,
                                                posisi: posisi,
                                                jabatan: jabatan,
                                                company: company,
                                                depart: depart,
                                                permitNomor: permitNomor,
                                                masaAktif: masaAktifPermit,
                                                isPermitExpiringSoon:
                                                    isPermitExpiringSoon,
                                                isPermitExpired:
                                                    isPermitExpired,
                                                qrCode: _profile?.qrCode,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF38BDF8)
                                                      .withValues(alpha: 0.16),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  border: Border.all(
                                                    color:
                                                        const Color(0xFF38BDF8)
                                                            .withValues(
                                                                alpha: 0.35),
                                                    width: 0.8,
                                                  ),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    const Icon(
                                                        Icons.badge_outlined,
                                                        size: 11,
                                                        color:
                                                            Color(0xFF38BDF8)),
                                                    const SizedBox(width: 4),
                                                    Text(
                                                      nik,
                                                      style: const TextStyle(
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: Colors.white,
                                                        letterSpacing: 0.3,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 4),
                                                    const Icon(
                                                        Icons.qr_code_rounded,
                                                        size: 11,
                                                        color:
                                                            Color(0xFF38BDF8)),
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

                              const SizedBox(height: 12),

                              // Panel Digital Permit Tambang (Slim Horizontal Bar)
                              InkWell(
                                onTap: () => _showNikQrModal(
                                  context: context,
                                  nik: nik,
                                  nama: nama,
                                  posisi: posisi,
                                  jabatan: jabatan,
                                  company: company,
                                  depart: depart,
                                  permitNomor: permitNomor,
                                  masaAktif: masaAktifPermit,
                                  isPermitExpiringSoon: isPermitExpiringSoon,
                                  isPermitExpired: isPermitExpired,
                                  qrCode: _profile?.qrCode,
                                ),
                                borderRadius: BorderRadius.circular(18),
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 13, vertical: 11),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: isPermitExpiringSoon
                                          ? const Color(0xFFFECACA)
                                          : const Color(0xFFE2E8F0),
                                      width: 1,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(5),
                                        decoration: BoxDecoration(
                                          color: isPermitExpiringSoon
                                              ? const Color(0xFFEF4444)
                                                  .withValues(alpha: 0.25)
                                              : const Color(0xFF34D399)
                                                  .withValues(alpha: 0.2),
                                          borderRadius:
                                              BorderRadius.circular(7),
                                        ),
                                        child: Icon(
                                          isPermitExpiringSoon
                                              ? Icons
                                                  .notification_important_rounded
                                              : Icons.verified_user_rounded,
                                          size: 15,
                                          color: isPermitExpiringSoon
                                              ? const Color(0xFFDC2626)
                                              : const Color(0xFF059669),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              permitNomor.isNotEmpty
                                                  ? permitNomor
                                                  : 'TIDAK ADA PERMIT',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: 0.4,
                                                color: isPermitExpiringSoon
                                                    ? const Color(0xFFB91C1C)
                                                    : const Color(0xFF0F172A),
                                              ),
                                            ),
                                            Text(
                                              masaAktifPermit.isNotEmpty
                                                  ? 'Masa Berlaku : $masaAktifPermit'
                                                  : 'Masa Berlaku : -',
                                              style: TextStyle(
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w600,
                                                color: isPermitExpiringSoon
                                                    ? const Color(0xFFB91C1C)
                                                    : const Color(0xFF64748B),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      // Status Badge (Aktif / Mau Habis / Kedaluwarsa)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 3.5),
                                        decoration: BoxDecoration(
                                          color: isPermitExpired
                                              ? const Color(0xFFEF4444)
                                              : (isPermitExpiringSoon
                                                  ? const Color(0xFFF59E0B)
                                                  : const Color(0xFF059669)),
                                          borderRadius:
                                              BorderRadius.circular(20),
                                        ),
                                        child: Text(
                                          isPermitExpired
                                              ? 'KEDALUWARSA'
                                              : (isPermitExpiringSoon
                                                  ? 'MAU HABIS'
                                                  : (permitNomor.isNotEmpty
                                                      ? 'AKTIF ✓'
                                                      : '-')),
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.3,
                                            color: isPermitExpired
                                                ? Colors.white
                                                : Colors.white,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),

                              // Peringatan Merah jika permit expired / mau habis <= 3 bulan
                              if (isPermitExpiringSoon) ...[
                                const SizedBox(height: 8),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 9, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEF4444)
                                        .withValues(alpha: 0.22),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: const Color(0xFFF87171)
                                          .withValues(alpha: 0.6),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.priority_high_rounded,
                                          color: Color(0xFFFCA5A5), size: 13),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          permitWarningText,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFFFEE2E2),
                                            height: 1.2,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // Main Body Content
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Section Target & Aktual SAP Periode Berjalan (1 s/d Akhir Bulan)
                    _buildSapPerformanceCard(),

                    const SizedBox(height: 22),

                    // Section 1: Akun & Keamanan
                    _buildSectionHeader('Akun & Keamanan'),
                    const SizedBox(height: 8),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                            color: const Color(0xFFF1F5F9), width: 1.2),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.03),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          _buildSettingTile(
                            icon: Icons.lock_outline_rounded,
                            iconColor: const Color(0xFF009688),
                            title: 'Ganti Password',
                            subtitle: 'Perbarui kata sandi login akun Anda',
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const ChangePasswordPage(),
                                ),
                              );
                            },
                          ),
                          _buildDivider(),
                          _buildSettingTile(
                            icon: Icons.fingerprint_rounded,
                            iconColor: const Color(0xFF0284C7),
                            title: 'Login Biometrik / Sidik Jari',
                            subtitle: _isBiometricActive
                                ? 'Aktif (Masuk cepat dengan sensor sidik jari)'
                                : 'Nonaktif (Ketuk untuk mengaktifkan)',
                            trailing: Switch(
                              value: _isBiometricActive,
                              activeColor: const Color(0xFF0284C7),
                              onChanged: (val) => _toggleBiometrics(val),
                            ),
                            onTap: () => _toggleBiometrics(!_isBiometricActive),
                          ),
                          _buildDivider(),
                          _buildSettingTile(
                            icon: Icons.notifications_active_outlined,
                            iconColor: const Color(0xFF7C3AED),
                            title: 'Notifikasi Keselamatan',
                            subtitle:
                                'Aktifkan pemberitahuan penugasan dan safety',
                            onTap: _requestNotificationPermission,
                          ),
                          _buildDivider(),
                          _buildSettingTile(
                            icon: Icons.calendar_month_rounded,
                            iconColor: const Color(0xFF1D4ED8),
                            title: 'Pengaturan Roster Kerja',
                            subtitle: 'Jadwal dinas reguler & penugasan',
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const RosterSettingsPage(),
                                ),
                              );
                            },
                          ),
                          _buildDivider(),
                          _buildSettingTile(
                            icon: Icons.sync_rounded,
                            iconColor: const Color(0xFF0284C7),
                            title: 'Sinkronisasi Master Data',
                            subtitle: 'Muat ulang data referensi & konfigurasi',
                            onTap: _confirmSyncMaster,
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 22),

                    // Section 2: Informasi & Legalitas
                    _buildSectionHeader('Informasi & Legalitas'),
                    const SizedBox(height: 8),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                            color: const Color(0xFFF1F5F9), width: 1.2),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.03),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          _buildSettingTile(
                            icon: Icons.system_update_rounded,
                            iconColor: const Color(0xFF0F766E),
                            title: 'Pembaruan Aplikasi',
                            subtitle:
                                'Versi v${globals.version.isNotEmpty ? globals.version : '1.0.5'} (Build ${globals.buildNumber.isNotEmpty ? globals.buildNumber : '105'}) • Play Store',
                            trailing: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFECFDF5),
                                borderRadius: BorderRadius.circular(8),
                                border:
                                    Border.all(color: const Color(0xFFA7F3D0)),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.check_circle_rounded,
                                      color: Color(0xFF059669), size: 12),
                                  SizedBox(width: 4),
                                  Text(
                                    'v1.0.5',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF059669),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            onTap: _checkAppUpdate,
                          ),
                          _buildDivider(),
                          _buildSettingTile(
                            icon: Icons.info_outline_rounded,
                            iconColor: const Color(0xFF4F46E5),
                            title: 'Tentang Aplikasi',
                            subtitle:
                                'Informasi versi dan pengembang Indexsafe',
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => const AboutPage(),
                                ),
                              );
                            },
                          ),
                          _buildDivider(),
                          _buildSettingTile(
                            icon: Icons.shield_outlined,
                            iconColor: const Color(0xFF059669),
                            title: 'Kebijakan Privasi',
                            subtitle: 'Pedoman privasi dan perlindungan data',
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const PrivacyPolicyPage(),
                                ),
                              );
                            },
                          ),
                          _buildDivider(),
                          _buildSettingTile(
                            icon: Icons.description_outlined,
                            iconColor: const Color(0xFFD97706),
                            title: 'Perjanjian Lisensi',
                            subtitle: 'Syarat & ketentuan penggunaan sistem',
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const LicenseAgreementPage(),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 24),

                    // Section 3: Sesi Keluar
                    InkWell(
                      onTap: _confirmLogout,
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            vertical: 14, horizontal: 16),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                              color: const Color(0xFFFECACA), width: 1),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.logout_rounded,
                                color: Color(0xFFDC2626), size: 19),
                            SizedBox(width: 8),
                            Text(
                              'Keluar dari Akun (Logout)',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFDC2626),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 28),

                    // Footer Version
                    Center(
                      child: Column(
                        children: [
                          Text(
                            'Indexsafe Evolution • Mobile v${globals.version.isNotEmpty ? globals.version : '1.0.5'} (Build ${globals.buildNumber.isNotEmpty ? globals.buildNumber : '105'})',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF94A3B8),
                            ),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'PT Indexim Coalindo HSE Integrated System',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w400,
                              color: Color(0xFFCBD5E1),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 30),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildReferenceProfileHero({
    required String nama,
    required String posisi,
    required String jabatan,
    required String nik,
    required String company,
    required String depart,
    required String permitNomor,
    required String masaAktifPermit,
    required bool isPermitExpiringSoon,
    required bool isPermitExpired,
  }) {
    final statusColor = isPermitExpired
        ? const Color(0xFFDC2626)
        : isPermitExpiringSoon
            ? const Color(0xFFF59E0B)
            : const Color(0xFF059669);
    final statusText = isPermitExpired
        ? 'KEDALUWARSA'
        : isPermitExpiringSoon
            ? 'MAU HABIS'
            : 'AKTIF';

    return SizedBox(
      height: 302,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            height: 244,
            width: double.infinity,
            decoration: BoxDecoration(
              borderRadius:
                  const BorderRadius.vertical(bottom: Radius.circular(24)),
              image: const DecorationImage(
                image: AssetImage('assets/images/profile-mine-sunset.png'),
                fit: BoxFit.cover,
                alignment: Alignment.center,
              ),
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          const Color(0xFF0F172A).withValues(alpha: .30),
                          const Color(0xFF431407).withValues(alpha: .42),
                          const Color(0xFF431407).withValues(alpha: .72),
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: -52,
                  bottom: -45,
                  child: Transform.rotate(
                    angle: -0.42,
                    child: Container(
                      width: 230,
                      height: 88,
                      color: const Color(0xFFC2410C).withValues(alpha: .82),
                    ),
                  ),
                ),
                Positioned(
                  right: -62,
                  bottom: -38,
                  child: Transform.rotate(
                    angle: 0.42,
                    child: Container(
                      width: 240,
                      height: 82,
                      color: const Color(0xFF7C2D12).withValues(alpha: .62),
                    ),
                  ),
                ),
                SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 13, 16, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(company.toUpperCase(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9,
                                      fontWeight: FontWeight.w900)),
                              Text(depart.toUpperCase(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: Color(0xFFFFEDD5),
                                      fontSize: 6.8,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: .35)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 79,
                  left: 24,
                  child: GestureDetector(
                    onTap: _showPhotoOptions,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: const BoxDecoration(
                              shape: BoxShape.circle, color: Colors.white),
                          child: CircleAvatar(
                            radius: 43,
                            backgroundColor: const Color(0xFF334155),
                            backgroundImage: _image,
                            child: _image == null
                                ? const Icon(Icons.person_rounded,
                                    color: Color(0xFFCBD5E1), size: 48)
                                : null,
                          ),
                        ),
                        Positioned(
                          right: -3,
                          bottom: 2,
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFFEA580C),
                                border:
                                    Border.all(color: Colors.white, width: 2)),
                            child: const Icon(Icons.camera_alt_rounded,
                                size: 14, color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 82,
                  left: 130,
                  right: 18,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Selamat datang,',
                          style: TextStyle(
                              color: Color(0xFFFFEDD5),
                              fontSize: 10,
                              fontWeight: FontWeight.w600)),
                      Text(nama,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              height: 1.1,
                              fontWeight: FontWeight.w900)),
                      Text(posisi,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Color(0xFFFFEDD5),
                              fontSize: 9,
                              height: 1.15,
                              fontWeight: FontWeight.w500)),
                      const SizedBox(height: 7),
                      if (jabatan.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                              color: const Color(0xFFB45309)
                                  .withValues(alpha: .82),
                              borderRadius: BorderRadius.circular(10)),
                          child: Text(jabatan.toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Color(0xFFFFEDD5),
                                  fontSize: 8,
                                  fontWeight: FontWeight.w900)),
                        ),
                      const SizedBox(height: 6),
                      InkWell(
                        onTap: () => _showNikQrModal(
                            context: context,
                            nik: nik,
                            nama: nama,
                            posisi: posisi,
                            jabatan: jabatan,
                            company: company,
                            depart: depart,
                            permitNomor: permitNomor,
                            masaAktif: masaAktifPermit,
                            isPermitExpiringSoon: isPermitExpiringSoon,
                            isPermitExpired: isPermitExpired,
                            qrCode: _profile?.qrCode),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: .35),
                              borderRadius: BorderRadius.circular(8)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.badge_outlined,
                                color: Color(0xFFE2E8F0), size: 13),
                            const SizedBox(width: 5),
                            Text(nik,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w700)),
                            const SizedBox(width: 8),
                            const Icon(Icons.qr_code_rounded,
                                color: Color(0xFFE2E8F0), size: 13),
                          ]),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            top: 211,
            left: 16,
            right: 16,
            child: InkWell(
              onTap: () => _showNikQrModal(
                  context: context,
                  nik: nik,
                  nama: nama,
                  posisi: posisi,
                  jabatan: jabatan,
                  company: company,
                  depart: depart,
                  permitNomor: permitNomor,
                  masaAktif: masaAktifPermit,
                  isPermitExpiringSoon: isPermitExpiringSoon,
                  isPermitExpired: isPermitExpired,
                  qrCode: _profile?.qrCode),
              borderRadius: BorderRadius.circular(18),
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black.withValues(alpha: .12),
                          blurRadius: 14,
                          offset: const Offset(0, 5))
                    ]),
                child: Row(children: [
                  Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(12)),
                      child: const Icon(Icons.verified_user_rounded,
                          color: Color(0xFF059669), size: 23)),
                  const SizedBox(width: 11),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(
                            permitNomor.isEmpty
                                ? 'TIDAK ADA PERMIT'
                                : permitNomor,
                            style: const TextStyle(
                                color: Color(0xFF1E293B),
                                fontSize: 14,
                                fontWeight: FontWeight.w900)),
                        const SizedBox(height: 2),
                        Text(
                            masaAktifPermit.isEmpty
                                ? 'Masa Berlaku: -'
                                : 'Masa Berlaku: $masaAktifPermit',
                            style: const TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600)),
                      ])),
                  Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                          color: statusColor,
                          borderRadius: BorderRadius.circular(18)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(statusText,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9,
                                fontWeight: FontWeight.w900)),
                        const SizedBox(width: 4),
                        const Icon(Icons.keyboard_arrow_down_rounded,
                            color: Colors.white, size: 14)
                      ])),
                ]),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: Color(0xFF64748B),
          letterSpacing: 0.3,
        ),
      ),
    );
  }

  void _showNikQrModal({
    required BuildContext context,
    required String nik,
    required String nama,
    required String posisi,
    required String jabatan,
    required String company,
    required String depart,
    required String permitNomor,
    required String masaAktif,
    required bool isPermitExpiringSoon,
    required bool isPermitExpired,
    String? qrCode,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final qrData = (qrCode != null && qrCode.isNotEmpty)
            ? qrCode
            : ((nik.isNotEmpty && nik != '-') ? nik : 'NO_NIK');

        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag Handle
              Container(
                width: 42,
                height: 4.5,
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 16),

              // Modal Top Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFF009688).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.qr_code_2_rounded,
                          color: Color(0xFF009688),
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'KARTU IDENTITAS DIGITAL',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                              letterSpacing: 0.4,
                            ),
                          ),
                          Text(
                            'Verifikasi Data NIK Karyawan',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  InkWell(
                    onTap: () => Navigator.pop(ctx),
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: const BoxDecoration(
                        color: Color(0xFFF1F5F9),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.close_rounded,
                          size: 18, color: Color(0xFF64748B)),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 18),

              // QR Code Showcase Box
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF0F172A), Color(0xFF134E4A)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF009688).withValues(alpha: 0.25),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    // QR Code Frame
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.25),
                            blurRadius: 10,
                          ),
                        ],
                      ),
                      child: QrImageView(
                        data: qrData,
                        version: QrVersions.auto,
                        size: 175.0,
                        padding: const EdgeInsets.all(4),
                        backgroundColor: Colors.white,
                        eyeStyle: const QrEyeStyle(
                          eyeShape: QrEyeShape.square,
                          color: Color(0xFF0F172A),
                        ),
                        dataModuleStyle: const QrDataModuleStyle(
                          dataModuleShape: QrDataModuleShape.square,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Monospace NIK pill with copy button
                    InkWell(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: nik));
                        SnackBarMsg.success(
                            context, 'NIK $nik disalin ke clipboard');
                      },
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 6.5),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.badge_outlined,
                              size: 14,
                              color: Color(0xFF38BDF8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'NIK: $nik',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                fontFamily: 'monospace',
                                color: Colors.white,
                                letterSpacing: 1.2,
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.copy_rounded,
                              size: 13,
                              color: Color(0xFFE2E8F0),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // Profile Credentials Card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  children: [
                    Text(
                      nama.toUpperCase(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      posisi,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0284C7),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '$depart • $company',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF64748B),
                      ),
                    ),
                    if (permitNomor.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isPermitExpiringSoon
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.verified_rounded,
                              size: 13,
                              color: isPermitExpiringSoon
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFF009688),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Permit: $permitNomor (Aktif s/d $masaAktif)',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: isPermitExpiringSoon
                                    ? const Color(0xFFDC2626)
                                    : const Color(0xFF1E293B),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // Helper Footer Text
              const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.shield_outlined,
                      size: 14, color: Color(0xFF009688)),
                  SizedBox(width: 6),
                  Text(
                    'QR Code resmi untuk verifikasi NIK di operasional lapangan',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSettingTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    Widget? trailing,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: iconColor, size: 19),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1E293B),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w400,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[
              trailing,
              const SizedBox(width: 4),
            ],
            const Icon(
              Icons.chevron_right_rounded,
              color: Color(0xFFCBD5E1),
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _checkAppUpdate() async {
    const defaultPlayStoreUrl =
        'https://play.google.com/store/apps/details?id=id.indexim.mbs&hl=id';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Center(
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.1),
                blurRadius: 16,
              ),
            ],
          ),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(
                strokeWidth: 3,
                valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF0F766E)),
              ),
              SizedBox(height: 16),
              Text(
                'Memeriksa versi di Play Store...',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1E293B),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    Map<String, dynamic>? versionConfig;
    try {
      versionConfig = await _api.checkAppVersion();
    } catch (_) {}

    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop(); // dismiss loading

    final String latestVer =
        versionConfig?['latest_version']?.toString() ?? '1.0.5';
    final int latestBuild = (versionConfig?['latest_build'] is int)
        ? versionConfig!['latest_build'] as int
        : int.tryParse(versionConfig?['latest_build']?.toString() ?? '105') ?? 105;
    final String currentVer =
        globals.version.isNotEmpty ? globals.version : '1.0.5';
    final int currentBuild = int.tryParse(globals.buildNumber) ?? 105;
    final String playStoreUrl = versionConfig?['playstore_url']?.toString() ??
        defaultPlayStoreUrl;
    final String releaseNotes = versionConfig?['release_notes']?.toString() ??
        'Versi 1.0.5: Modul Dokumen Management terintegrasi, pembaruan Fit to Work & P5M fatigue checklist, antarmuka responsif profesional, dan perbaikan sinkronisasi data.';

    final bool hasNewer = _isVersionLower(currentVer, latestVer) ||
        (currentBuild < latestBuild);

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: hasNewer
                      ? [const Color(0xFFF59E0B), const Color(0xFFD97706)]
                      : [const Color(0xFF0D9488), const Color(0xFF059669)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: (hasNewer ? const Color(0xFFF59E0B) : const Color(0xFF0D9488))
                        .withValues(alpha: 0.35),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Icon(
                hasNewer
                    ? Icons.system_update_alt_rounded
                    : Icons.verified_rounded,
                color: Colors.white,
                size: 36,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              hasNewer
                  ? 'Pembaruan Aplikasi Tersedia'
                  : 'Aplikasi Menggunakan Versi Terbaru',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: hasNewer ? const Color(0xFFFEF3C7) : const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: hasNewer ? const Color(0xFFFDE68A) : const Color(0xFFA7F3D0),
                ),
              ),
              child: Text(
                hasNewer
                    ? 'Versi Terpasang: v$currentVer  ➔  Terbaru: v$latestVer'
                    : 'Versi v$currentVer (Build $currentBuild) • Google Play Store',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: hasNewer ? const Color(0xFFB45309) : const Color(0xFF047857),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: Colors.blueGrey.shade700,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        hasNewer ? 'Catatan Pembaruan Rilis:' : 'Status Sinkronisasi Sistem:',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.blueGrey.shade800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    hasNewer
                        ? releaseNotes
                        : 'Aplikasi Indexsafe Evolution Anda telah sinkron dengan versi rilis resmi Google Play Store. Semua fitur modul keselamatan, Dokumen Management, dan formulir P5M berjalan optimal.',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      color: Colors.blueGrey.shade600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                onPressed: () async {
                  Navigator.pop(ctx);
                  await _openPlayStore(playStoreUrl);
                },
                icon: const Icon(Icons.shop_2_rounded, color: Colors.white, size: 20),
                label: Text(
                  hasNewer
                      ? 'Perbarui Sekarang di Play Store'
                      : 'Buka Halaman Google Play Store',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: hasNewer ? const Color(0xFFD97706) : const Color(0xFF0F766E),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 2,
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text(
                  'Tutup',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF64748B),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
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

  Widget _buildDivider() {
    return const Divider(
      height: 1,
      thickness: 0.8,
      indent: 56,
      endIndent: 16,
      color: Color(0xFFF1F5F9),
    );
  }

  Widget _buildSapPerformanceCard() {
    final now = DateTime.now();
    final lastDay = DateTime(now.year, now.month + 1, 0).day;
    const months = [
      '',
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Ags',
      'Sep',
      'Okt',
      'Nov',
      'Des'
    ];
    final periodStr = '1 - $lastDay ${months[now.month]} ${now.year}';

    final int targetHazard = _profile?.targetHazardReport ?? 0;
    final int actualHazard = _profile?.myHazards ?? 0;

    final int targetInspeksi = _profile?.targetInspeksi ?? 0;
    final int actualInspeksi = _profile?.myInspections ?? 0;

    final int targetSafetyTalk = _profile?.targetSafetyTalk ?? 0;
    final int actualSafetyTalk = _profile?.mySafetyTalks ?? 0;

    final int targetObservasi = _profile?.targetObservasi ?? 0;
    final int actualObservasi = _profile?.myObservasi ?? 0;

    final int targetCoaching = _profile?.targetCoaching ?? 0;
    final int actualCoaching = _profile?.myCoaching ?? 0;

    final int targetP5m = _profile?.targetP5m ?? 0;
    final int actualP5m = _profile?.myP5ms ?? 0;

    final double compliance = _profile?.complianceRate ?? 0.0;
    // Target SAP murni 5 program wajib (P5M tidak masuk hitungan persentase SAP)
    final int sapPureTarget = targetHazard +
        targetInspeksi +
        targetSafetyTalk +
        targetObservasi +
        targetCoaching;
    final int totalTarget = sapPureTarget > 0
        ? sapPureTarget
        : (((_profile?.totalTarget ?? 0) - targetP5m) > 0
            ? ((_profile?.totalTarget ?? 0) - targetP5m)
            : (_profile?.totalTarget ?? 0));
    final int cappedActual = (actualHazard > targetHazard
            ? targetHazard
            : actualHazard) +
        (actualInspeksi > targetInspeksi ? targetInspeksi : actualInspeksi) +
        (actualSafetyTalk > targetSafetyTalk
            ? targetSafetyTalk
            : actualSafetyTalk) +
        (actualObservasi > targetObservasi
            ? targetObservasi
            : actualObservasi) +
        (actualCoaching > targetCoaching ? targetCoaching : actualCoaching);
    final int totalActual = totalTarget > 0
        ? (compliance >= 100.0 ? totalTarget : (cappedActual > totalTarget ? totalTarget : cappedActual))
        : (actualHazard + actualInspeksi + actualSafetyTalk + actualObservasi + actualCoaching);

    final Color statusColor = compliance >= 100
        ? const Color(0xFF10B981)
        : (compliance >= 75
            ? const Color(0xFF009688)
            : const Color(0xFFF59E0B));

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFF1F5F9), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row: Ringkas & Bersih
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFF009688).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.track_changes_rounded,
                  color: Color(0xFF009688),
                  size: 16,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Target & Capaian SAP',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1E293B),
                      ),
                    ),
                    Text(
                      'Periode $periodStr',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border:
                      Border.all(color: statusColor.withValues(alpha: 0.25)),
                ),
                child: Text(
                  '${compliance.toStringAsFixed(0)}% Tercapai',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Mini Linear Progress
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: totalTarget > 0
                  ? (totalActual / totalTarget).clamp(0.0, 1.0)
                  : 1.0,
              minHeight: 5,
              backgroundColor: const Color(0xFFF1F5F9),
              valueColor: AlwaysStoppedAnimation<Color>(statusColor),
            ),
          ),

          const SizedBox(height: 12),

          // 3 Kolom x 2 Baris yang Ringkas & Efisien
          Row(
            children: [
              Expanded(
                child: _buildCompactMetric(
                  label: 'Hazard',
                  actual: actualHazard,
                  target: targetHazard,
                  color: const Color(0xFFF59E0B),
                  icon: Icons.warning_amber_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildCompactMetric(
                  label: 'Inspeksi',
                  actual: actualInspeksi,
                  target: targetInspeksi,
                  color: const Color(0xFF009688),
                  icon: Icons.checklist_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildCompactMetric(
                  label: 'Safety Talk',
                  actual: actualSafetyTalk,
                  target: targetSafetyTalk,
                  color: const Color(0xFF6366F1),
                  icon: Icons.record_voice_over_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _buildCompactMetric(
                  label: 'Observasi',
                  actual: actualObservasi,
                  target: targetObservasi,
                  color: const Color(0xFF8B5CF6),
                  icon: Icons.remove_red_eye_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildCompactMetric(
                  label: 'Coaching',
                  actual: actualCoaching,
                  target: targetCoaching,
                  color: const Color(0xFF0284C7),
                  icon: Icons.supervisor_account_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildCompactMetric(
                  label: 'P5M',
                  actual: actualP5m,
                  target: targetP5m,
                  color: const Color(0xFF10B981),
                  icon: Icons.groups_rounded,
                ),
              ),
            ],
          ),

          if (_profile?.kategoriPengawas != null &&
              _profile!.kategoriPengawas!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(Icons.shield_outlined,
                      size: 12, color: Color(0xFF94A3B8)),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      'Kategori: ${_profile!.kategoriPengawas}',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF64748B),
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

  Widget _buildCompactMetric({
    required String label,
    required int actual,
    required int target,
    required Color color,
    required IconData icon,
  }) {
    final bool isDone = target == 0 || actual >= target;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color:
              isDone ? color.withValues(alpha: 0.3) : const Color(0xFFF1F5F9),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 12, color: color),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF64748B),
                  ),
                ),
              ),
              if (isDone)
                const Icon(
                  Icons.check_circle_rounded,
                  size: 11,
                  color: Color(0xFF10B981),
                ),
            ],
          ),
          const SizedBox(height: 3),
          RichText(
            text: TextSpan(
              children: [
                TextSpan(
                  text: '$actual',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: isDone
                        ? const Color(0xFF0F766E)
                        : const Color(0xFF1E293B),
                  ),
                ),
                TextSpan(
                  text: '/$target',
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF94A3B8),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _UniqueLogoutDialog extends StatefulWidget {
  final String userName;
  final String userNik;
  final String userCompany;
  final VoidCallback onConfirmed;
  final VoidCallback onCancelled;

  const _UniqueLogoutDialog({
    required this.userName,
    required this.userNik,
    required this.userCompany,
    required this.onConfirmed,
    required this.onCancelled,
  });

  @override
  State<_UniqueLogoutDialog> createState() => _UniqueLogoutDialogState();
}

class _UniqueLogoutDialogState extends State<_UniqueLogoutDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  double _dragProgress = 0.0;
  bool _isCompleted = false;
  bool _crossedHalf = false;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  void _handleDragUpdate(DragUpdateDetails details, double maxTravel) {
    if (_isCompleted || maxTravel <= 0) return;
    setState(() {
      _dragProgress =
          (_dragProgress + details.delta.dx / maxTravel).clamp(0.0, 1.0);
    });
    if (!_crossedHalf && _dragProgress >= 0.5) {
      _crossedHalf = true;
      HapticFeedback.selectionClick();
    } else if (_dragProgress < 0.45) {
      _crossedHalf = false;
    }
  }

  void _handleDragEnd(DragEndDetails details) {
    if (_isCompleted) return;
    if (_dragProgress >= 0.82) {
      setState(() {
        _dragProgress = 1.0;
        _isCompleted = true;
      });
      HapticFeedback.heavyImpact();
      Future.delayed(const Duration(milliseconds: 220), () {
        if (mounted) widget.onConfirmed();
      });
    } else {
      HapticFeedback.lightImpact();
      setState(() {
        _dragProgress = 0.0;
        _crossedHalf = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFFFFFFFF).withValues(alpha: .94),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: Colors.white.withValues(alpha: .9),
                width: 1.4,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: .28),
                  blurRadius: 36,
                  offset: const Offset(0, 18),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Header banner gelap premium dengan animasi beacon
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFF0F172A),
                        Color(0xFF1E293B),
                        Color(0xFF3B0A1E),
                      ],
                    ),
                  ),
                  child: Column(
                    children: [
                      AnimatedBuilder(
                        animation: _pulseCtrl,
                        builder: (context, child) {
                          final pulse = _pulseCtrl.value;
                          return Stack(
                            alignment: Alignment.center,
                            children: [
                              Container(
                                width: 76 + (pulse * 12),
                                height: 76 + (pulse * 12),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xFFF43F5E)
                                      .withValues(alpha: .12 * (1 - pulse * 0.4)),
                                ),
                              ),
                              Container(
                                width: 60,
                                height: 60,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: const LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      Color(0xFFF43F5E),
                                      Color(0xFFBE123C),
                                    ],
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFFF43F5E)
                                          .withValues(alpha: .45),
                                      blurRadius: 16,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.power_settings_new_rounded,
                                  color: Colors.white,
                                  size: 28,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Akhiri Sesi Kerja?',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Sesi aktif pada perangkat ini akan ditutup',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: .72),
                        ),
                      ),
                    ],
                  ),
                ),

                // Body
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                  child: Column(
                    children: [
                      // Kartu identitas sesi pengguna
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: const Color(0xFF0F172A),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: const Icon(
                                Icons.badge_outlined,
                                color: Color(0xFF38BDF8),
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.userName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'NIK ${widget.userNik} • ${widget.userCompany}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),

                      // Track interaktif: Geser untuk Keluar
                      LayoutBuilder(
                        builder: (context, constraints) {
                          const trackHeight = 56.0;
                          const knobSize = 46.0;
                          const padding = 5.0;
                          final maxTravel =
                              constraints.maxWidth - knobSize - (padding * 2);
                          final knobLeft = padding + (_dragProgress * maxTravel);

                          return Container(
                            height: trackHeight,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF1F2),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: const Color(0xFFFECDD3),
                                width: 1.2,
                              ),
                            ),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                // Fill progress gradient
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: AnimatedContainer(
                                    duration: _isCompleted
                                        ? const Duration(milliseconds: 180)
                                        : Duration.zero,
                                    width: knobLeft + knobSize + padding,
                                    height: trackHeight,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(999),
                                      gradient: LinearGradient(
                                        colors: [
                                          const Color(0xFFF43F5E)
                                              .withValues(alpha: .16 + _dragProgress * .65),
                                          const Color(0xFFE11D48)
                                              .withValues(alpha: .28 + _dragProgress * .72),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),

                                // Teks instruksi
                                Opacity(
                                  opacity: (1 - (_dragProgress * 1.4))
                                      .clamp(0.0, 1.0),
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 34),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          _isCompleted
                                              ? 'Mengakhiri sesi...'
                                              : 'Geser untuk Keluar',
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFFBE123C),
                                            letterSpacing: 0.2,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        const Icon(
                                          Icons.double_arrow_rounded,
                                          size: 16,
                                          color: Color(0xFFE11D48),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),

                                // Draggable knob
                                Positioned(
                                  left: knobLeft,
                                  child: GestureDetector(
                                    onHorizontalDragUpdate: (d) =>
                                        _handleDragUpdate(d, maxTravel),
                                    onHorizontalDragEnd: _handleDragEnd,
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 140),
                                      width: knobSize,
                                      height: knobSize,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: const LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: [
                                            Color(0xFFF43F5E),
                                            Color(0xFFBE123C),
                                          ],
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: const Color(0xFFE11D48)
                                                .withValues(alpha: .42),
                                            blurRadius: 12,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                      child: Icon(
                                        _isCompleted
                                            ? Icons.check_rounded
                                            : Icons.logout_rounded,
                                        color: Colors.white,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 12),

                      // Tombol batal
                      SizedBox(
                        width: double.infinity,
                        child: TextButton(
                          onPressed:
                              _isCompleted ? null : widget.onCancelled,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text(
                            'Tetap Masuk',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF64748B),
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
    );
  }
}
