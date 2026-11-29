import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/birthday_model.dart';
import '../widgets/birthday_celebration_dialog.dart';
import 'api.dart';
import 'database.dart';
import 'preference.dart';

class BirthdayService {
  BirthdayService._();
  static final BirthdayService instance = BirthdayService._();

  static bool isBirthdayDialogOpen = false;

  /// Ambil data ulang tahun hari ini dari API atau fallback ke SQLite lokal
  Future<TodayBirthdayData> getTodayBirthdays({
    bool testPersonal = false,
    bool testColleague = false,
  }) async {
    final profile = PreferenceService.getProfile();
    final userNik = profile?.noNik ?? '24051940986';
    final userCompany = profile?.company ?? 'PT INDEXIM COALINDO';
    final userDept = profile?.depart ?? 'General';
    final userName = profile?.namaLengkap ?? userNik;

    try {
      final api = ApiService();
      final res = await api.dio.get(
        '${api.baseUrl}/auth/birthdays/today',
        queryParameters: {
          'nik': userNik,
          if (testPersonal) 'test_personal': 'true',
          if (testColleague) 'test_colleague': 'true',
        },
      );

      if (res.statusCode == 200 && res.data != null) {
        final data = TodayBirthdayData.fromJson(res.data as Map<String, dynamic>);
        return data;
      }
    } catch (e) {
      debugPrint('BirthdayService API fetch error: $e');
    }

    // Fallback: Analisis dari local profile dan SQLite cache
    final now = DateTime.now();
    bool isMyBirthday = testPersonal;
    String? myBirthDate = profile?.tglLahir;

    if (!isMyBirthday && myBirthDate != null && myBirthDate.isNotEmpty) {
      try {
        final parts = myBirthDate.split('-');
        if (parts.length >= 3) {
          final month = int.tryParse(parts[1]);
          final day = int.tryParse(parts[2].substring(0, 2));
          if (month == now.month && day == now.day) {
            isMyBirthday = true;
          }
        }
      } catch (_) {}
    }

    final colleagues = <BirthdayColleagueItem>[];

    // Fallback query ke SQLite employees
    try {
      final db = DatabaseService();
      final rows = await db.rawQuery(
        '''SELECT no_nik, nama_lengkap, departemen, jabatan, perusahaan, tanggal_lahir 
           FROM employees 
           WHERE no_nik != ? AND LOWER(departemen) = LOWER(?)
           LIMIT 50''',
        [userNik, userDept],
      );

      for (var r in rows) {
        final tgl = r['tanggal_lahir']?.toString();
        if (tgl != null && tgl.isNotEmpty) {
          final parts = tgl.split('-');
          if (parts.length >= 3) {
            final month = int.tryParse(parts[1]);
            final day = int.tryParse(parts[2].substring(0, 2));
            if (month == now.month && day == now.day) {
              colleagues.add(BirthdayColleagueItem(
                noNik: r['no_nik']?.toString() ?? '',
                namaLengkap: r['nama_lengkap']?.toString() ?? '',
                jabatan: r['jabatan']?.toString() ?? 'Staff',
                departemen: r['departemen']?.toString() ?? userDept,
                perusahaan: r['perusahaan']?.toString() ?? userCompany,
                tglLahir: tgl,
              ));
            }
          }
        }
      }
    } catch (_) {}

    if (testColleague && colleagues.isEmpty) {
      colleagues.add(BirthdayColleagueItem(
        noNik: '24051940999',
        namaLengkap: 'ACHMAD FAUZI',
        jabatan: 'Field Safety Supervisor',
        departemen: userDept,
        perusahaan: userCompany,
        hp: '081234567890',
        tglLahir: '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
      ));
    }

    return TodayBirthdayData(
      isMyBirthday: isMyBirthday,
      myNik: userNik,
      myName: userName,
      myCompany: userCompany,
      myDepartment: userDept,
      myBirthDate: myBirthDate,
      hasColleagueBirthday: colleagues.isNotEmpty,
      colleagues: colleagues,
    );
  }

  /// Periksa dan tampilkan dialog ucapan ulang tahun saat login / launch
  static Future<void> checkAndShowBirthdays(
    BuildContext context, {
    bool forceShow = false,
  }) async {
    if (isBirthdayDialogOpen || !context.mounted) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      final todayStr = DateTime.now().toIso8601String().substring(0, 10);
      final sessionKey = 'birthday_shown_session_$todayStr';

      if (!forceShow) {
        // Tampilkan pada setiap login sesi baru per hari
        final alreadyShown = prefs.getBool(sessionKey) ?? false;
        if (alreadyShown) return;
      }

      final data = await instance.getTodayBirthdays();
      if (!context.mounted) return;

      if (data.isMyBirthday) {
        await prefs.setBool(sessionKey, true);
        isBirthdayDialogOpen = true;

        if (context.mounted) {
          await showCompanyBirthdayWishDialog(context, data);
        }

        isBirthdayDialogOpen = false;

        // Setelah menutup ucapan pribadi, jika ada rekan serumpun yang juga ultah, tampilkan ucapan untuk rekan
        if (data.hasColleagueBirthday && context.mounted) {
          isBirthdayDialogOpen = true;
          await showColleaguesBirthdayDialog(context, data);
          isBirthdayDialogOpen = false;
        }
      } else if (data.hasColleagueBirthday) {
        await prefs.setBool(sessionKey, true);
        isBirthdayDialogOpen = true;

        if (context.mounted) {
          await showColleaguesBirthdayDialog(context, data);
        }

        isBirthdayDialogOpen = false;
      }
    } catch (e) {
      debugPrint('Error showing birthday dialog: $e');
      isBirthdayDialogOpen = false;
    }
  }
}
