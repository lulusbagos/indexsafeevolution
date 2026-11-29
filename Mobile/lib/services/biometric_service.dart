import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';
import 'preference.dart';

class BiometricService {
  static final BiometricService instance = BiometricService._internal();
  factory BiometricService() => instance;
  BiometricService._internal();

  final LocalAuthentication _auth = LocalAuthentication();

  /// Memeriksa apakah perangkat memiliki sensor biometrik dan mendukung autentikasi
  Future<bool> isBiometricAvailable() async {
    try {
      final bool canAuthenticateWithBiometrics = await _auth.canCheckBiometrics;
      final bool canAuthenticate = canAuthenticateWithBiometrics || await _auth.isDeviceSupported();
      return canAuthenticate;
    } on PlatformException catch (e) {
      debugPrint('[BiometricService] Error checking biometrics: $e');
      return false;
    } catch (e) {
      debugPrint('[BiometricService] Unexpected error: $e');
      return false;
    }
  }

  /// Mendapatkan daftar sensor biometrik yang tersedia (sidik jari, wajah, iris)
  Future<List<BiometricType>> getAvailableBiometrics() async {
    try {
      return await _auth.getAvailableBiometrics();
    } on PlatformException catch (e) {
      debugPrint('[BiometricService] Error getting available biometrics: $e');
      return <BiometricType>[];
    }
  }

  /// Meminta verifikasi biometrik ke sistem Android / iOS
  Future<bool> authenticate({
    String reason = 'Silakan pindai sidik jari atau wajah Anda untuk masuk',
  }) async {
    try {
      final isAvailable = await isBiometricAvailable();
      if (!isAvailable) return false;

      final bool didAuthenticate = await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: true,
        sensitiveTransaction: true,
        persistAcrossBackgrounding: true,
        authMessages: const [
          AndroidAuthMessages(
            signInTitle: 'Verifikasi Sidik Jari - IndexSafe',
            signInHint: 'Sentuh sensor sidik jari untuk login',
            cancelButton: 'Batal',
          ),
        ],
      );

      return didAuthenticate;
    } on PlatformException catch (e) {
      debugPrint('[BiometricService] Authentication PlatformException: ${e.code} - ${e.message}');
      return false;
    } catch (e) {
      debugPrint('[BiometricService] Authentication error: $e');
      return false;
    }
  }

  /// Mengaktifkan biometrik dan menyimpan kredensial user secara aman
  Future<bool> enrollBiometrics({
    required String nik,
    required String password,
  }) async {
    final success = await authenticate(
      reason: 'Konfirmasi sidik jari Anda untuk mengaktifkan login biometrik',
    );
    if (success) {
      await PreferenceService.saveBiometricCredentials(nik, password);
      return true;
    }
    return false;
  }

  /// Memeriksa apakah user sudah mengaktifkan biometrik & kredensial tersimpan
  bool isBiometricEnabled() {
    return PreferenceService.isBiometricLoginEnabled() &&
        PreferenceService.getBiometricNik() != null &&
        PreferenceService.getBiometricPassword() != null;
  }

  /// Menonaktifkan biometrik
  Future<void> disableBiometrics() async {
    await PreferenceService.clearBiometricCredentials();
  }
}
