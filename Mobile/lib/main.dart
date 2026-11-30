import 'utils/app_date_time_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'pages/splash_page.dart';
import 'services/background.dart';
import 'services/fcm_service.dart';
import 'services/notification.dart';
import 'services/offline_sync_service.dart';
import 'services/preference.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Optimasi alokasi RAM untuk perangkat entry-level (misal RAM 2GB):
  // Batasi cache decoding bitmap di RAM agar tidak memicu memory thrashing & GC pause
  PaintingBinding.instance.imageCache.maximumSize = 100;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 40 * 1024 * 1024; // 40 MB

  // 1. Inisialisasi PreferenceService (wajib sinkron untuk auth/profil lokal, super cepat ~5ms)
  await PreferenceService.init();

  // 2. LANGSUNG render SplashPage secara instan (Zero Blank Screen!)
  runApp(const MyApp());

  // 3. Inisialisasi service berat (Firebase, Notification, Background Sync, Offline Sync)
  // secara asinkron di background tanpa menghambat frame pertama Splash Screen!
  _initHeavyServicesAsync();
}

void _initHeavyServicesAsync() {
  Future.microtask(() async {
    try {
      await Future.wait([
        NotificationService.init().catchError((e) => debugPrint('[Init] NotificationService error: $e')),
        FCMService.init().catchError((e) => debugPrint('[Init] FCMService error: $e')),
        BackgroundService.instance.init().catchError((e) => debugPrint('[Init] BackgroundService error: $e')),
        OfflineSyncService.instance.init().catchError((e) => debugPrint('[Init] OfflineSyncService error: $e')),
      ]);
      debugPrint('[Init] All background services initialized smoothly.');
    } catch (e) {
      debugPrint('[Init] Error in _initHeavyServicesAsync: $e');
    }
  });
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        FocusScope.of(context).requestFocus(FocusNode());
      },
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        navigatorKey: rootNavigatorKey,
        title: 'IndexSafe Evolution',
        builder: (context, child) {
          final mediaQuery = MediaQuery.of(context);
          return MediaQuery(
            data: mediaQuery.copyWith(
              textScaler: mediaQuery.textScaler.clamp(
                minScaleFactor: 0.85,
                maxScaleFactor: 1.15,
              ),
            ),
            child: child!,
          );
        },
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
          useMaterial3: true,
          pageTransitionsTheme: const PageTransitionsTheme(
            builders: {
              TargetPlatform.android: CupertinoPageTransitionsBuilder(),
              TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
            },
          ),
          scaffoldBackgroundColor: Colors.white,
          appBarTheme: const AppBarTheme(backgroundColor: Colors.white),
          datePickerTheme: AppDateTimePicker.datePickerThemeData,
          timePickerTheme: AppDateTimePicker.timePickerThemeData,
          dialogTheme: DialogThemeData(
            backgroundColor: const Color(0xFFFDFEFF).withValues(alpha: .96),
            surfaceTintColor: Colors.transparent,
            elevation: 18,
            shadowColor: const Color(0x330F172A),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            titleTextStyle: const TextStyle(
                color: Color(0xFF0F172A),
                fontSize: 19,
                fontWeight: FontWeight.w800),
            contentTextStyle: const TextStyle(
                color: Color(0xFF64748B), fontSize: 13, height: 1.45),
            actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          ),
          filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF2563EB),
            foregroundColor: Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          )),
          inputDecorationTheme: InputDecorationTheme(
            // constraints: const BoxConstraints(maxHeight: 40),
            floatingLabelBehavior: FloatingLabelBehavior.always,
            fillColor: Colors.white,
            filled: true,
            isDense: true,
            enabledBorder: OutlineInputBorder(
              borderSide: BorderSide(
                color: Colors.grey.shade300,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            focusedBorder: OutlineInputBorder(
              borderSide: const BorderSide(
                color: Colors.blue,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            errorBorder: OutlineInputBorder(
              borderSide: const BorderSide(
                color: Colors.red,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderSide: const BorderSide(
                color: Colors.red,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
        home: const SplashPage(),
      ),
    );
  }
}
