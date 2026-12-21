import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';

import 'api.dart';
import 'database.dart';
import 'preference.dart';

Future<bool> _hasVerifiedInternet() async {
  try {
    final activeBase = ApiService.activeBaseUrl;
    final targetUrls = [
      if (activeBase.isNotEmpty) activeBase,
      'https://apimbs.indexim.id',
      'https://clients3.google.com/generate_204',
    ];
    for (final url in targetUrls) {
      try {
        final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
        final request = await client.headUrl(Uri.parse(url));
        final response = await request.close().timeout(const Duration(seconds: 3));
        await response.drain();
        client.close(force: true);
        if (response.statusCode >= 200 && response.statusCode < 500) {
          return true;
        }
      } catch (_) {}
    }
    return true; // Don't block active transports if probes fail
  } catch (_) {
    return true;
  }
}

Future<Response?> _postWithFallback({
  required ApiService api,
  required String path,
  required Map<String, dynamic> fields,
  Map<String, String> files = const {},
  String method = 'POST',
}) async {
  if (api.getToken.isEmpty || api.getToken.startsWith('offline_token_')) {
    final auth = PreferenceService.getAuth();
    if (auth != null &&
        auth.token != null &&
        auth.token!.isNotEmpty &&
        !auth.token!.startsWith('offline_token_')) {
      api.setToken = auth.token!;
    } else {
      final bg = PreferenceService.getBgToken();
      if (bg != null && bg.isNotEmpty) {
        api.setToken = bg;
      }
    }
  }

  final candidateUrls = ApiService.buildCandidateUrls(path);
  if (!candidateUrls.contains(path)) {
    candidateUrls.add(path);
  }

  Response? lastResponse;
  dynamic lastError;

  for (final targetUrl in candidateUrls) {
    try {
      final map = <String, dynamic>{};
      for (final kv in fields.entries) {
        if (kv.value is! MultipartFile) {
          map[kv.key] = kv.value;
        }
      }
      for (final entry in files.entries) {
        if (entry.value.isNotEmpty) {
          final f = File(entry.value);
          if (await f.exists()) {
            map[entry.key] = await MultipartFile.fromFile(f.path);
          }
        }
      }

      final reqOptions = Options(
        method: method,
        headers: {
          if (api.getToken.isNotEmpty && !api.getToken.startsWith('offline_token_'))
            'Authorization': 'Bearer ${api.getToken}',
          if ((PreferenceService.getProfile()?.noNik ?? PreferenceService.getOfflineNik())?.trim().isNotEmpty ?? false)
            'X-User-Nik': (PreferenceService.getProfile()?.noNik ?? PreferenceService.getOfflineNik())!.trim(),
        },
        sendTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 30),
      );
      final response = method == 'PUT'
          ? await api.dio.put(targetUrl, data: FormData.fromMap(map), options: reqOptions)
          : await api.dio.post(targetUrl, data: FormData.fromMap(map), options: reqOptions);

      if (response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300) {
        return response;
      }
      lastResponse = response;
    } on DioException catch (e) {
      lastError = e;
      debugPrint('[syncTran] POST $targetUrl failed (${e.response?.statusCode}): ${e.message}');
      if (e.response?.statusCode == 404 ||
          (e.response?.statusCode != null && e.response!.statusCode! >= 500) ||
          e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout) {
        continue;
      }
      break;
    } catch (e) {
      lastError = e;
      debugPrint('[syncTran] POST $targetUrl error: $e');
    }
  }

  if (lastResponse != null) return lastResponse;
  if (lastError != null) throw lastError;
  return null;
}

Future<bool> syncTran(
    DatabaseService db, ApiService api, String name, int id) async {
  debugPrint('--- sync tran: $name id: $id ---');
  final tableName = (name == 'simama') ? 'inspection_trans' : '${name}_trans';
  var row = await db.get(tableName, id);
  if (row == null) return false;

  var req = Map.of(row as Map<String, dynamic>);
  if ((row['image'] ?? '') != '') {
    final file = File(row['image']);
    if (await file.exists()) {
      req['image'] = await MultipartFile.fromFile(row['image']);
    } else {
      req.remove('image');
    }
  }
  if ((row['repair_image'] ?? '') != '') {
    final file = File(row['repair_image']);
    if (await file.exists()) {
      req['repair_image'] = await MultipartFile.fromFile(row['repair_image']);
    } else {
      req.remove('repair_image');
    }
  }
  if ((row['action_image'] ?? '') != '') {
    final file = File(row['action_image']);
    if (await file.exists()) {
      req['action_image'] = await MultipartFile.fromFile(row['action_image']);
    } else {
      req.remove('action_image');
    }
  }
  try {
    var con = await Connectivity().checkConnectivity();
    final hasNet = con.contains(ConnectivityResult.wifi) ||
        con.contains(ConnectivityResult.mobile) ||
        con.contains(ConnectivityResult.ethernet) ||
        con.contains(ConnectivityResult.vpn);
    // Never send an offline draft merely because a USB/localhost backend is
    // reachable. The user must have an actual network transport first.
    if (!hasNet) {
      debugPrint('[syncTran] Offline: no network transport.');
      return false;
    }
    await _hasVerifiedInternet();

    if (api.getToken.isEmpty || api.getToken.startsWith('offline_token_')) {
      final auth = PreferenceService.getAuth();
      if (auth != null &&
          auth.token != null &&
          auth.token!.isNotEmpty &&
          !auth.token!.startsWith('offline_token_')) {
        api.setToken = auth.token!;
      } else {
        final bg = PreferenceService.getBgToken();
        if (bg != null && bg.isNotEmpty) {
          api.setToken = bg;
        }
      }
    }

    Response? res;
    final observationDetailServerIds = <int, int>{};
    if (name == 'hazard') {
      final cleanMap = <String, dynamic>{};
      if (row['payload_json'] != null &&
          row['payload_json'].toString().isNotEmpty) {
        try {
          final payload = jsonDecode(row['payload_json'].toString()) as Map;
          for (var kv in payload.entries) {
            if (kv.value != null) {
              cleanMap[kv.key.toString()] = kv.value.toString();
            }
          }
        } catch (_) {}
      }

      cleanMap['tanggal'] ??=
          (row['date'] ?? DateTime.now().toString().substring(0, 10))
              .toString();
      cleanMap['waktu'] ??= (row['time'] ?? '12:00').toString();
      cleanMap['area'] ??= (row['area'] ?? 'AREA OPERASIONAL').toString();
      cleanMap['lokasi'] ??=
          (row['lokasi'] ?? row['location_detail'] ?? 'LOKASI KERJA')
              .toString();
      cleanMap['detil_lokasi'] ??= (row['location_detail'] ?? '').toString();
      cleanMap['temuan'] ??= (row['remark'] ?? row['title'] ?? '').toString();
      cleanMap['kategori_bahaya'] ??=
          (row['kategori_bahaya'] ?? 'Kondisi Tidak Aman').toString();
      cleanMap['jenis_bahaya'] ??=
          (row['jenis_bahaya'] ?? 'Dan lain-lain').toString();
      if (row['jenis_ketidaksesuaian'] != null) {
        cleanMap['jenis_ketidaksesuaian'] =
            row['jenis_ketidaksesuaian'].toString();
      }
      cleanMap['tingkat_resiko'] ??=
          (row['tingkat_resiko'] ?? 'Sedang').toString();
      if (row['tindakan_perbaikan'] != null) {
        cleanMap['tindakan_perbaikan'] = row['tindakan_perbaikan'].toString();
      }
      if (row['perbaikan'] != null) {
        cleanMap['perbaikan'] = row['perbaikan'].toString();
      }
      if (row['pja'] != null) {
        cleanMap['pja'] = row['pja'].toString();
      }
      if (row['nik_pja'] != null) {
        cleanMap['nik_pja'] = row['nik_pja'].toString();
      }
      if (row['departemen_pja'] != null) {
        cleanMap['departemen_pja'] = row['departemen_pja'].toString();
      }
      final statusVal = row['status'];
      final bool isClosedStatus = statusVal == 2 ||
          statusVal == 1 ||
          statusVal?.toString() == '2' ||
          statusVal?.toString() == '1' ||
          cleanMap['status_temuan']?.toString().toLowerCase() == 'closed' ||
          (row['repair_remark'] != null && row['repair_remark'].toString().trim().isNotEmpty);
      cleanMap['status_temuan'] = isClosedStatus ? 'Closed' : 'Open';
      if (isClosedStatus) {
        cleanMap['perbaikan'] ??= (row['repair_remark'] ?? row['catatan'] ?? 'Telah diperbaiki langsung oleh pelapor.').toString();
        cleanMap['tindakan_perbaikan'] ??= cleanMap['perbaikan'];
      }

      final files = <String, String>{};
      if ((row['image'] ?? '') != '') {
        final file = File(row['image'].toString());
        if (await file.exists()) {
          files['foto_temuan'] = file.path;
          files['image'] = file.path;
        }
      }
      if ((row['repair_image'] ?? '') != '') {
        final file = File(row['repair_image'].toString());
        if (await file.exists()) {
          files['foto_perbaikan'] = file.path;
          files['repair_image'] = file.path;
        }
      }

      res = await _postWithFallback(
        api: api,
        path: '/hazard/create',
        fields: cleanMap,
        files: files,
      );
    } else if (name == 'inspection' || name == 'simama') {
      final cleanMap = <String, dynamic>{};
      if (row['payload_json'] != null &&
          row['payload_json'].toString().isNotEmpty) {
        try {
          final payload = jsonDecode(row['payload_json'].toString()) as Map;
          for (var kv in payload.entries) {
            if (kv.value != null) {
              cleanMap[kv.key.toString()] = kv.value.toString();
            }
          }
        } catch (_) {}
      }

      final defaultJenis = (name == 'simama')
          ? 'Sidak Malam Management (SiMaMa)'
          : 'INSPEKSI K3 LAPANGAN';
      cleanMap['tanggal'] ??=
          (row['date'] ?? DateTime.now().toString().substring(0, 10))
              .toString();
      cleanMap['waktu'] ??=
          (row['time'] ?? ((name == 'simama') ? '21:00' : '12:00')).toString();
      cleanMap['jenis_inspeksi'] ??=
          (row['jenis_inspeksi'] ?? row['title'] ?? defaultJenis).toString();
      cleanMap['area'] ??= (row['area'] ?? 'AREA OPERASIONAL').toString();
      cleanMap['lokasi'] ??=
          (row['lokasi'] ?? row['location_detail'] ?? 'LOKASI KERJA')
              .toString();
      cleanMap['detil_lokasi'] ??= (row['location_detail'] ?? '').toString();
      cleanMap['catatan'] ??= (row['remark'] ?? '').toString();
      if (row['pja'] != null) {
        cleanMap['pja'] = row['pja'].toString();
      }
      if (row['nik_pja'] != null) {
        cleanMap['nik_pja'] = row['nik_pja'].toString();
      }
      if (row['departemen_pja'] != null) {
        cleanMap['departemen_pja'] = row['departemen_pja'].toString();
      }

      for (int m = 1; m <= 6; m++) {
        for (int q = 1; q <= 3; q++) {
          final k = 'q${m}_$q';
          if (!cleanMap.containsKey(k) && row[k] != null) {
            cleanMap[k] = row[k].toString();
          }
        }
      }

      final files = <String, String>{};
      if ((row['image'] ?? '') != '') {
        final file = File(row['image'].toString());
        if (await file.exists()) {
          files['image'] = file.path;
        }
      }

      final baseEndpoint = (name == 'simama') ? '/tran/simama' : '/tran/inspection';
      final existingSyncId = row['sync_id'];
      final isUpdate = existingSyncId != null && int.tryParse(existingSyncId.toString()) != null;
      res = await _postWithFallback(
        api: api,
        path: isUpdate ? '$baseEndpoint/$existingSyncId' : baseEndpoint,
        fields: cleanMap,
        files: files,
        method: isUpdate ? 'PUT' : 'POST',
      );
    } else if (name == 'p2h') {
      final cleanMap = <String, dynamic>{};
      cleanMap['tanggal'] = (row['date'] ?? DateTime.now().toString().substring(0, 10)).toString();
      cleanMap['waktu'] = (row['time'] ?? '12:00').toString();
      cleanMap['no_lambung'] = (row['no_lambung'] ?? 'LV-001').toString();
      cleanMap['jenis_kendaraan'] = (row['jenis_kendaraan'] ?? 'LIGHT VEHICLE').toString();
      cleanMap['merek'] = (row['merek'] ?? 'TOYOTA').toString();
      cleanMap['kilometer'] = (row['km'] ?? 0).toString();
      cleanMap['simper_kimper'] = (row['simper_kimper'] ?? ((row['simper'] == 1) ? 'YA' : 'TIDAK')).toString();
      cleanMap['gol_a_json'] = (row['gol_a_json'] ?? '[]').toString();
      cleanMap['gol_b_json'] = (row['gol_b_json'] ?? '[]').toString();
      cleanMap['gol_c_json'] = (row['gol_c_json'] ?? '[]').toString();
      cleanMap['is_electric'] = (row['is_electric'] == 1 || row['is_electric'] == true || row['is_electric'] == 'true' || row['is_electric'] == '1') ? 'true' : 'false';
      if (row['gol_ev_json'] != null && row['gol_ev_json'].toString().isNotEmpty) {
        cleanMap['gol_ev_json'] = row['gol_ev_json'].toString();
      }
      if (row['catatan'] != null && row['catatan'].toString().trim().isNotEmpty) {
        cleanMap['catatan'] = row['catatan'].toString().trim();
      }

      final files = <String, String>{};
      final speedoPath = row['foto_speedometer'] ?? row['image'];
      if (speedoPath != null && speedoPath.toString().isNotEmpty) {
        final f = File(speedoPath.toString());
        if (await f.exists()) {
          files['foto_speedometer'] = f.path;
        }
      }

      for (var group in ['golA', 'golB', 'golC', 'golEV']) {
        final jsonStr = (group == 'golA'
            ? row['gol_a_json']
            : (group == 'golB'
                ? row['gol_b_json']
                : (group == 'golC' ? row['gol_c_json'] : row['gol_ev_json'])))
            ?.toString();
        if (jsonStr != null && jsonStr.isNotEmpty) {
          try {
            final items = jsonDecode(jsonStr) as List;
            for (int i = 0; i < items.length; i++) {
              final it = items[i];
              if (it is Map && it['photoUrl'] != null) {
                final photoPath = it['photoUrl'].toString();
                final f = File(photoPath);
                if (await f.exists()) {
                  files['${group}_photo_$i'] = f.path;
                }
              }
            }
          } catch (_) {}
        }
      }

      res = await _postWithFallback(
        api: api,
        path: '/p2h',
        fields: cleanMap,
        files: files,
      );
    } else if (name == 'p5m') {
      final cleanMap = <String, dynamic>{};
      cleanMap['tanggal'] = (row['date'] ?? DateTime.now().toString().substring(0, 10)).toString();
      cleanMap['waktu'] = (row['time'] ?? '08:00').toString();
      cleanMap['area'] = (row['area'] ?? row['area_name'] ?? 'AREA OPERASIONAL').toString();
      cleanMap['lokasi'] = (row['lokasi'] ?? row['location_name'] ?? row['location_detail'] ?? 'LOKASI KERJA').toString();
      cleanMap['detil_lokasi'] = (row['location_detail'] ?? '').toString();
      cleanMap['topik'] = (row['topik'] ?? row['topic'] ?? 'K3 Operasional').toString();
      cleanMap['judul'] = (row['title'] ?? row['judul'] ?? 'P5M Awal Shift - Siap Bekerja').toString();
      cleanMap['keterangan'] = (row['remark'] ?? row['keterangan'] ?? '.').toString();
      cleanMap['catatan'] = (row['catatan'] ?? row['remark'] ?? '').toString();

      // Attach questions & answers from p5m_details or row['questions_json']
      final sqldb = await db.database;
      final details = await sqldb.rawQuery('SELECT * FROM p5m_details WHERE tran_id = ? ORDER BY id ASC', [id]);
      if (details.isNotEmpty) {
        final seenQ = <String>{};
        final questions = <String>[];
        final answers = <String>[];
        for (final d in details) {
          final qName = (d['name']?.toString() ?? '').trim();
          if (qName.isEmpty) continue;
          final normQ = qName.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
          if (seenQ.contains(normQ)) continue;
          seenQ.add(normQ);

          questions.add(qName);
          if (d['type'] == 'fatigue' && d['remark'] != null && d['remark'].toString().isNotEmpty) {
            answers.add(d['remark'].toString());
          } else {
            answers.add((d['yesno'] == 1 || d['status'] == 1) ? 'Yes' : 'No');
          }
        }
        cleanMap['questions_json'] = jsonEncode(questions);
        cleanMap['answers_json'] = jsonEncode(answers);
        cleanMap['list_pertanyaan'] = questions.join(';');
        cleanMap['jawaban'] = answers.join(';');
      } else if (row['questions_json'] != null) {
        try {
          final rawQ = jsonDecode(row['questions_json'].toString());
          final rawA = row['answers_json'] != null ? jsonDecode(row['answers_json'].toString()) : [];
          if (rawQ is List) {
            final seenQ = <String>{};
            final questions = <String>[];
            final answers = <String>[];
            for (int i = 0; i < rawQ.length; i++) {
              final q = rawQ[i]?.toString().trim() ?? '';
              if (q.isEmpty) continue;
              final norm = q.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
              if (seenQ.contains(norm)) continue;
              seenQ.add(norm);
              questions.add(q);
              answers.add((rawA is List && i < rawA.length) ? (rawA[i]?.toString() ?? 'Yes') : 'Yes');
            }
            cleanMap['questions_json'] = jsonEncode(questions);
            cleanMap['answers_json'] = jsonEncode(answers);
            cleanMap['list_pertanyaan'] = questions.join(';');
            cleanMap['jawaban'] = answers.join(';');
          } else {
            cleanMap['questions_json'] = row['questions_json'].toString();
            cleanMap['answers_json'] = row['answers_json']?.toString() ?? '[]';
          }
        } catch (_) {
          cleanMap['questions_json'] = row['questions_json'].toString();
          cleanMap['answers_json'] = row['answers_json']?.toString() ?? '[]';
        }
      }

      if (row['is_pekerja_lapangan'] != null) {
        cleanMap['is_pekerja_lapangan'] = row['is_pekerja_lapangan'].toString();
      }
      if (row['fatigue_json'] != null) {
        cleanMap['fatigue_json'] = row['fatigue_json'].toString();
      }
      if (row['pja_nik'] != null) {
        cleanMap['pja_nik'] = row['pja_nik'].toString();
      }
      if (row['pja_nama'] != null) {
        cleanMap['pja_nama'] = row['pja_nama'].toString();
      }
      if (row['pja_id'] != null) {
        cleanMap['pja_id'] = row['pja_id'].toString();
      }
      if (row['pja_departemen'] != null) {
        cleanMap['pja_departemen'] = row['pja_departemen'].toString();
      }
      if (row['atasan_nik'] != null) {
        cleanMap['atasan_nik'] = row['atasan_nik'].toString();
      }
      if (row['atasan_nama'] != null) {
        cleanMap['atasan_nama'] = row['atasan_nama'].toString();
      }

      final files = <String, String>{};
      final photoPath = row['foto_kegiatan'] ?? row['image'];
      if (photoPath != null && photoPath.toString().isNotEmpty) {
        final file = File(photoPath.toString());
        if (await file.exists()) {
          files['foto_kegiatan'] = file.path;
          files['image'] = file.path;
        }
      }

      res = await _postWithFallback(
        api: api,
        path: '/tran/p5m',
        fields: cleanMap,
        files: files,
      );
    } else if (name == 'observation') {
      // MBS stores one result per tbl_t_observation row.  Preserve every
      // mobile result (and its photo) by submitting the shared header once
      // for each detail, just like the web form's result array.
      final cleanMap = <String, dynamic>{
        'tanggal': (row['date'] ?? DateTime.now().toString().substring(0, 10))
            .toString(),
        'waktu': (row['time'] ?? '12:00').toString(),
        'area': (row['area'] ?? '').toString(),
        'lokasi': (row['lokasi'] ?? row['location_detail'] ?? '').toString(),
        'detil_lokasi': (row['location_detail'] ?? '').toString(),
        'kegiatan_yang_diamati':
            (row['subject'] ?? row['title'] ?? '').toString(),
        'perusahaan_id': (row['company_id'] ?? '').toString(),
        'perusahaan_yang_diamati': (row['company_name'] ?? '').toString(),
        'departemen_yang_diamati': (row['dept_name'] ?? '').toString(),
        'dokumen_pendukung':
            (row['doc_name'] ?? row['remark'] ?? '').toString(),
        'resiko_kritis': (row['risk_name'] ?? '').toString(),
        'tingkat_resiko': (row['risk_level'] ?? '').toString(),
      };
      final details = await _observationDetails(db, id);
      if (details.isEmpty) return false;
      for (final detail in details) {
        final detailMap = Map<String, dynamic>.from(cleanMap);
        detailMap['perihal_yang_diamati'] =
            (detail['point'] ?? detail['name'] ?? '').toString();
        detailMap['hasil_observasi'] =
            _observationResult((detail['type'] ?? '').toString());
        detailMap['keterangan'] = (detail['remark'] ?? '').toString();
        final files = <String, String>{};
        final image = detail['image']?.toString();
        if (image != null && image.isNotEmpty && await File(image).exists()) {
          files['image'] = image;
        }
        res = await _postWithFallback(
          api: api,
          path: '/tran/observation',
          fields: detailMap,
          files: files,
        );
        final responseData = (res != null && res.data is Map) ? res.data['data'] : null;
        final serverId = responseData is Map
            ? int.tryParse(responseData['id'].toString())
            : null;
        final localDetailId = detail['id'] is int
            ? detail['id'] as int
            : int.tryParse(detail['id'].toString());
        if (localDetailId != null && serverId != null) {
          observationDetailServerIds[localDetailId] = serverId;
        }
      }
    } else if (name == 'safety') {
      final cleanMap = <String, dynamic>{};
      cleanMap['tanggal'] = (row['date'] ?? DateTime.now().toString().substring(0, 10)).toString();
      cleanMap['waktu'] = (row['time'] ?? '08:00').toString();
      cleanMap['area'] = (row['area'] ?? row['area_name'] ?? 'AREA OPERASIONAL').toString();
      cleanMap['lokasi'] = (row['lokasi'] ?? row['location_name'] ?? row['location_detail'] ?? 'LOKASI KERJA').toString();
      cleanMap['detil_lokasi'] = (row['detil_lokasi'] ?? row['location_detail'] ?? '').toString();
      cleanMap['location_detail'] = (row['detil_lokasi'] ?? row['location_detail'] ?? '').toString();
      cleanMap['judul'] = (row['judul'] ?? row['title'] ?? 'Safety Talk Rutin').toString();
      cleanMap['title'] = cleanMap['judul'];
      cleanMap['keterangan'] = (row['keterangan'] ?? row['remark'] ?? '').toString();
      cleanMap['remark'] = cleanMap['keterangan'];
      if (row['company_id'] != null) cleanMap['company_id'] = row['company_id'].toString();
      if (row['employee_id'] != null) cleanMap['employee_id'] = row['employee_id'].toString();
      if (row['nik'] != null) cleanMap['nik'] = row['nik'].toString();
      if (row['nama'] != null) cleanMap['nama'] = row['nama'].toString();

      final files = <String, String>{};
      final selfImg = row['self_image'] ?? row['foto_diri'] ?? row['image'];
      if (selfImg != null && selfImg.toString().isNotEmpty) {
        files['foto_diri'] = selfImg.toString();
        files['image'] = selfImg.toString();
      }
      final evtImg = row['event_image'] ?? row['foto_kegiatan'] ?? row['repair_image'];
      if (evtImg != null && evtImg.toString().isNotEmpty) {
        files['foto_kegiatan'] = evtImg.toString();
        files['repair_image'] = evtImg.toString();
      }

      final existingSafetySyncId = row['sync_id'];
      final isSafetyUpdate = existingSafetySyncId != null && int.tryParse(existingSafetySyncId.toString()) != null;
      res = await _postWithFallback(
        api: api,
        path: isSafetyUpdate ? '/tran/safety/$existingSafetySyncId' : '/tran/safety',
        fields: cleanMap,
        files: files,
        method: isSafetyUpdate ? 'PUT' : 'POST',
      );
    } else if (name == 'coaching') {
      final cleanMap = <String, dynamic>{};
      cleanMap['tanggal'] = (row['date'] ?? DateTime.now().toString().substring(0, 10)).toString();
      cleanMap['waktu'] = (row['time'] ?? '08:00').toString();
      cleanMap['area'] = (row['area'] ?? row['area_name'] ?? 'AREA OPERASIONAL').toString();
      cleanMap['lokasi'] = (row['lokasi'] ?? row['location_name'] ?? row['location_detail'] ?? 'LOKASI KERJA').toString();
      cleanMap['detil_lokasi'] = (row['location_detail'] ?? row['detil_lokasi'] ?? '').toString();
      cleanMap['tema'] = (row['tema'] ?? row['purpose'] ?? row['title'] ?? 'Safety Coaching').toString();
      cleanMap['komitmen'] = (row['komitmen'] ?? row['title'] ?? '').toString();
      cleanMap['feedback'] = (row['feedback'] ?? row['remark'] ?? '').toString();

      final sqldb = await db.database;
      final details = await sqldb.rawQuery('SELECT * FROM coaching_details WHERE tran_id = ? ORDER BY id ASC', [id]);
      if (details.isNotEmpty) {
        final list = details.map((d) {
          final rawName = d['name']?.toString() ?? '';
          var nik = d['no_nik']?.toString() ?? d['nik']?.toString() ?? '';
          var nama = d['nama_lengkap']?.toString() ?? d['nama']?.toString() ?? '';
          if (nik.isEmpty && rawName.contains('-')) {
            final parts = rawName.split('-');
            nik = parts[0].trim();
            nama = parts.length > 1 ? parts.sublist(1).join('-').trim() : nik;
          } else if (nama.isEmpty) {
            nama = rawName;
          }
          return {
            'no_nik': nik,
            'nik': nik,
            'nama_lengkap': nama,
            'nama': nama,
            'posisi': d['posisi']?.toString() ?? d['remark']?.toString() ?? '',
            'departemen': d['departemen']?.toString() ?? '',
            'perusahaan': d['perusahaan']?.toString() ?? '',
          };
        }).toList();
        cleanMap['participants_json'] = jsonEncode(list);
      } else if (row['participants_json'] != null && row['participants_json'].toString().isNotEmpty) {
        cleanMap['participants_json'] = row['participants_json'].toString();
      }

      final coachImg = row['foto'] ?? row['image'];
      if (coachImg != null && coachImg.toString().isNotEmpty) {
        final f = File(coachImg.toString());
        if (await f.exists()) {
          cleanMap['image'] = await MultipartFile.fromFile(f.path);
        }
      }

      final existingCoachSyncId = row['sync_id'];
      final isCoachUpdate = existingCoachSyncId != null && int.tryParse(existingCoachSyncId.toString()) != null;
      res = await _postWithFallback(
        api: api,
        path: isCoachUpdate ? '/tran/coaching/$existingCoachSyncId' : '/tran/coaching',
        fields: cleanMap,
        method: isCoachUpdate ? 'PUT' : 'POST',
      );
    } else {
      res = await _postWithFallback(
        api: api,
        path: '/tran/$name',
        fields: req,
      );
    }

    if (res == null || (res.statusCode != null && (res.statusCode! < 200 || res.statusCode! >= 300))) {
      debugPrint('[syncTran] Sync $name failed: status ${res?.statusCode}');
      return false;
    }

    int? syncedId;
    if (res.data is Map) {
      final mapData = res.data as Map;
      final dataObj = mapData['data'] ?? mapData;
      if (dataObj is Map) {
        final rawId = dataObj['id'] ?? dataObj['Id'];
        if (rawId != null) {
          syncedId = int.tryParse(rawId.toString());
        }
      }
    }

    final sqldb = await db.database;
    final sync = await sqldb.rawUpdate(
      'UPDATE $tableName SET sync_id = ? WHERE id = ?',
      [syncedId ?? 1, id],
    );
    if (sync > 0) {
      if (name != 'hazard') {
        final detailsTable = (name == 'simama') ? 'inspection_details' : '${name}_details';
        await sqldb.rawUpdate(
          'UPDATE $detailsTable SET ref_id = ? WHERE tran_id = ?',
          [syncedId ?? id, id],
        );
      }
      if (name == 'observation') {
        for (final entry in observationDetailServerIds.entries) {
          await sqldb.update('observation_details',
              {'ref_id': entry.value, 'sync_id': entry.value},
              where: 'id = ?', whereArgs: [entry.key]);
        }
        // Foto tambahan dari UploadFiles disimpan sebagai lampiran per detail.
        // Kirim setelah detail punya ref_id/sync_id server agar setiap foto
        // melekat pada hasil Observasi yang benar.
        final attachments = await sqldb.query('files',
            columns: ['id'],
            where: 'tran_id = ? AND sync_id IS NULL',
            whereArgs: [id]);
        for (final attachment in attachments) {
          final fileId = attachment['id'] as int?;
          if (fileId != null) {
            await syncFiles(db, api, 'observation', fileId);
          }
        }
      }
      if (name == 'coaching') {
        // Peserta Coaching disimpan sebagai detail. Kirim setelah transaksi
        // memperoleh ID server agar setiap peserta melekat ke sesi yang benar.
        final details = await sqldb.query(
          'coaching_details',
          columns: ['id'],
          where: 'tran_id = ? AND sync_id IS NULL',
          whereArgs: [id],
        );
        for (final detail in details) {
          final detailId = detail['id'] as int?;
          if (detailId != null) {
            await syncDetail(db, api, 'coaching', detailId);
          }
        }
      }
      debugPrint('[syncTran] Sync $name success! ID: $syncedId');
      return true;
    }
    return false;
  } catch (err) {
    debugPrint('[syncTran] Error syncing $name:$id -> $err');
    return false;
  }
}

String _observationResult(String value) {
  switch (value.trim().toUpperCase()) {
    case 'P':
      return 'Positive';
    case 'I':
      return 'Improvement';
    case 'V':
      return 'Violation';
    default:
      return value;
  }
}

Future<List<Map<String, Object?>>> _observationDetails(
    DatabaseService db, int tranId) async {
  final database = await db.database;
  return database.query('observation_details',
      where: 'tran_id = ?', whereArgs: [tranId], orderBy: 'id ASC');
}

Future<bool> syncDetail(
    DatabaseService db, ApiService api, String name, int id) async {
  debugPrint('--- sync detail: $name id: $id ---');
  var row = await db.get('${name}_details', id);
  if (row == null) return false;

  var req = Map.of(row as Map<String, dynamic>);
  if ((row['image'] ?? '') != '') {
    req['image'] = await MultipartFile.fromFile(row['image']);
  }
  if ((row['repair_image'] ?? '') != '') {
    req['repair_image'] = await MultipartFile.fromFile(row['repair_image']);
  }
  if ((row['action_image'] ?? '') != '') {
    req['action_image'] = await MultipartFile.fromFile(row['action_image']);
  }
  try {
    var con = await Connectivity().checkConnectivity();
    final hasNet = con.contains(ConnectivityResult.wifi) ||
        con.contains(ConnectivityResult.mobile) ||
        con.contains(ConnectivityResult.ethernet) ||
        con.contains(ConnectivityResult.vpn);
    if (!hasNet) {
      debugPrint('No internet access!');
      return false;
    }

    var res = await _postWithFallback(
      api: api,
      path: '/detail/$name',
      fields: req,
    );
    if (res == null || res.data == null) return false;
    var src = Map<String, dynamic>.from(res.data['data'] as Map);
    var sync =
        await db.update('${name}_details', {...row, 'sync_id': src['id']}, id);
    if (sync > 0) {
      debugPrint('Sync success!');
      return true;
    }
    return false;
  } on DioException catch (err) {
    debugPrint(err.toString());
    return false;
  }
}

Future<bool> syncAction(
    DatabaseService db, ApiService api, String name, int id) async {
  debugPrint('--- sync action: $name id: $id ---');
  var row = await db.get('action_plans', id);
  if (row == null) return false;

  var req = Map.of(row as Map<String, dynamic>);
  if ((row['repair_image'] ?? '') != '') {
    req['repair_image'] = await MultipartFile.fromFile(row['repair_image']);
  }
  if ((row['action_image'] ?? '') != '') {
    req['action_image'] = await MultipartFile.fromFile(row['action_image']);
  }
  try {
    var con = await Connectivity().checkConnectivity();
    final hasNet = con.contains(ConnectivityResult.wifi) ||
        con.contains(ConnectivityResult.mobile) ||
        con.contains(ConnectivityResult.ethernet) ||
        con.contains(ConnectivityResult.vpn);
    if (!hasNet) {
      debugPrint('No internet access!');
      return false;
    }

    var res = await _postWithFallback(
      api: api,
      path: '/action/$name',
      fields: req,
    );
    if (res == null || res.data == null) return false;
    var src = Map<String, dynamic>.from(res.data['data'] as Map);
    var sync = await db.update(
        'action_plans', {...row, 'updated_at': src['updated_at']}, id);
    if (sync > 0) {
      debugPrint('Sync success!');
      return true;
    }
    return false;
  } on DioException catch (err) {
    debugPrint(err.toString());
    return false;
  }
}

Future<bool> syncFiles(
    DatabaseService db, ApiService api, String name, int id) async {
  debugPrint('--- sync file: $name id: $id ---');
  var row = await db.get('files', id);
  if (row == null) return false;

  var req = Map.of(row as Map<String, dynamic>);
  if ((row['name'] ?? '') != '') {
    req['name'] = await MultipartFile.fromFile(row['name']);
  }

  if (row['detail_id'] != null && row['detail_id'] > 0) {
    var detail = await db.get('${name}_details', row['detail_id']);
    if (detail == null) return false;

    req['tran_id'] = detail['ref_id'];
    req['detail_id'] = detail['sync_id'];
  } else if (row['tran_id'] != null && row['tran_id'] > 0) {
    var tran = await db.get('${name}_trans', row['tran_id']);
    if (tran == null) return false;

    req['tran_id'] = tran['sync_id'];
  }

  if (req['tran_id'] == null && req['detail_id'] == null) {
    return false;
  }

  try {
    var con = await Connectivity().checkConnectivity();
    final hasNet = con.contains(ConnectivityResult.wifi) ||
        con.contains(ConnectivityResult.mobile) ||
        con.contains(ConnectivityResult.ethernet) ||
        con.contains(ConnectivityResult.vpn);
    if (!hasNet) {
      debugPrint('No internet access!');
      return false;
    }

    var res = await _postWithFallback(
      api: api,
      path: '/files',
      fields: req,
    );
    if (res == null || res.data == null) return false;
    var src = Map<String, dynamic>.from(res.data['data'] as Map);
    var sync = await db.update('files', {...row, 'sync_id': src['id']}, id);
    if (sync > 0) {
      debugPrint('Sync success!');
      return true;
    }
    return false;
  } on DioException catch (err) {
    debugPrint(err.toString());
    return false;
  }
}

/// Unduh dan simpan seluruh data master ke database SQLite lokal
/// Digunakan pada Splash Screen (loading awal) & Login pertama kali untuk persiapan offline mode
Future<bool> syncAllMasterData({
  required DatabaseService db,
  required ApiService api,
  Function(String masterName, int percent, String statusText)? onProgress,
}) async {
  final masters = [
    'enum',
    'bridges',
    'inspection',
    'hazard',
    'coaching',
    'k3',
    'observation',
    'p2h',
    'p5m',
    'safety',
    'employee',
    // Wajib tersedia bahkan sebelum login agar scanner siap offline sejak
    // pemakaian pertama. Payload tidak membawa foto karyawan.
    'permit',
    'simper',
    'vehicle',
    'areas',
    'benchmarks',
  ];

  final friendlyNames = {
    'enum': 'Master Status & Referensi',
    'bridges': 'Jembatan Referensi',
    'inspection': 'Format Inspeksi Tambang',
    'hazard': 'Kategori Bahaya & Resiko',
    'coaching': 'Modul Edukasi & Coaching',
    'k3': 'Standar Keselamatan K3',
    'observation': 'Pedoman Observasi Lapangan',
    'p2h': 'Pemeriksaan Harian Unit (P2H)',
    'p5m': 'Topik Keselamatan P5M',
    'safety': 'Aturan & Regulasi Safety',
    'employee': 'Otoritas & Pengawas Lapangan',
    'permit': 'Kartu Mine Permit untuk Scan Offline',
    'simper': 'Kartu SIMPER untuk Scan Offline',
    'vehicle': 'Daftar Alat Berat & Kendaraan',
    'areas': 'Area Utama Kerja Tambang',
    'benchmarks': 'Detail Lokasi & Benchmark',
  };

  try {
    var con = await Connectivity().checkConnectivity();
    final hasNet = con.contains(ConnectivityResult.wifi) ||
        con.contains(ConnectivityResult.mobile) ||
        con.contains(ConnectivityResult.ethernet) ||
        con.contains(ConnectivityResult.vpn);
    if (!hasNet) {
      debugPrint(
          '[Sync] Offline: tidak ada koneksi internet untuk download master data.');
      return false;
    }

    final dataSync = PreferenceService.getDataSync() ?? <String, dynamic>{};
    int total = masters.length;
    int completed = 0;

    for (int i = 0; i < masters.length; i++) {
      final name = masters[i];
      final friendly = friendlyNames[name] ?? name;
      final percent = (((i + 1) / total) * 100).toInt();

      onProgress?.call(name, percent, 'Sinkronisasi $friendly...');

      if (name == 'permit') {
        try {
          final res = await api.getPermitOfflineDataset();
          await res.fold(
            (err) async =>
                debugPrint('[Sync] Dataset Mine Permit: ${err['message']}'),
            (items) async {
              await db.saveOfflinePermits(items);
              dataSync[name] = 1;
              await PreferenceService.setDataSync(dataSync);
              completed++;
            },
          );
        } catch (e) {
          debugPrint('[Sync] Error syncing Mine Permit: $e');
        }
        continue;
      }

      if (name == 'simper') {
        try {
          final res = await api.getSimperOfflineDataset();
          await res.fold(
            (err) async =>
                debugPrint('[Sync] Dataset SIMPER: ${err['message']}'),
            (items) async {
              await db.saveOfflineSimpers(items);
              dataSync[name] = 1;
              await PreferenceService.setDataSync(dataSync);
              completed++;
            },
          );
        } catch (e) {
          debugPrint('[Sync] Error syncing SIMPER: $e');
        }
        continue;
      }

      if (name == 'areas' || name == 'benchmarks') {
        try {
          final sqldb = await db.database;
          await sqldb.execute('''
            CREATE TABLE IF NOT EXISTS tbl_m_benchmark (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              perusahaan_id INTEGER,
              area_utama TEXT,
              nama_benchmark TEXT,
              created_by_nik TEXT,
              created_by_name TEXT,
              created_at TEXT
            )
          ''');
          final res = await api.getMaster(name);
          await res.fold(
            (err) async =>
                debugPrint('[Sync] Info master $name: ${err['message']}'),
            (response) async {
              final items = (response['data'] as List?) ?? [];
              final batch = sqldb.batch();
              for (var item in items) {
                if (item is Map<String, dynamic>) {
                  if (name == 'areas') {
                    final areaName = item['name']?.toString().trim() ?? '';
                    final compId = item['company_id'] as int? ?? 1;
                    if (areaName.isNotEmpty &&
                        !areaName.toUpperCase().contains('CAMP EKSPLORASI')) {
                      batch.rawInsert(
                        'INSERT OR IGNORE INTO tbl_m_benchmark (perusahaan_id, area_utama, nama_benchmark, created_at) VALUES (?, ?, ?, ?)',
                        [
                          compId,
                          areaName,
                          '',
                          DateTime.now().toIso8601String()
                        ],
                      );
                    }
                  } else {
                    final benchName = item['name']?.toString().trim() ?? '';
                    final areaName = item['area']?.toString().trim() ?? '';
                    final compId = item['company_id'] as int? ?? 1;
                    if (benchName.isNotEmpty) {
                      batch.rawInsert(
                        'INSERT OR IGNORE INTO tbl_m_benchmark (perusahaan_id, area_utama, nama_benchmark, created_at) VALUES (?, ?, ?, ?)',
                        [
                          compId,
                          areaName,
                          benchName,
                          DateTime.now().toIso8601String()
                        ],
                      );
                    }
                  }
                }
              }
              await batch.commit(noResult: true);
              dataSync[name] = 1;
              await PreferenceService.setDataSync(dataSync);
              completed++;
            },
          );
        } catch (e) {
          debugPrint('[Sync] Error syncing master $name: $e');
        }
        await Future.delayed(const Duration(milliseconds: 100));
        continue;
      }

      var table = '';
      switch (name) {
        case 'employee':
        case 'employees':
          table = 'employees';
          break;
        case 'bridges':
          table = 'enum_bridges';
          break;
        case 'vehicle':
        case 'vehicles':
          table = 'vehicle_masters';
          break;
        default:
          table = '${name}_masters';
          break;
      }

      try {
        final res = await api.getMaster(name);
        await res.fold(
          (err) async {
            debugPrint('[Sync] Info master $name: ${err['message']}');
          },
          (response) async {
            final items = (response['data'] as List?) ?? [];
            final sqldb = await db.database;
            final existingCols = await DatabaseService.instance.getTableColumns(table);
            var batch = sqldb.batch();
            int count = 0;
            for (var item in items) {
              if (item is Map<String, dynamic>) {
                var row = Map<String, dynamic>.from(item);
                row.remove('created_by');
                row.remove('updated_by');
                row.remove('deleted_by');

                if (name == 'employee' || name == 'employees') {
                  final dept =
                      (row['departemen'] ?? row['depart'])?.toString() ??
                          'GENERAL';
                  final jab = (row['jabatan'] ?? row['posisi'])?.toString() ??
                      'Karyawan';
                  final perush =
                      (row['perusahaan'] ?? row['company'])?.toString() ??
                          'PT INDEXIM COALINDO';
                  final nikVal =
                      (row['no_nik'] ?? row['nik'] ?? row['id'])?.toString() ??
                          '';
                  final namaVal =
                      (row['nama_lengkap'] ?? row['nama'])?.toString() ?? '';
                  final compIdVal = row['company_id'] ?? row['companyId'] ?? 1;
                  final fotoVal = (row['foto'] ?? row['path_foto'] ?? row['pathFoto'] ?? row['url_foto'])?.toString() ?? '';

                  row = <String, dynamic>{
                    'no_nik': nikVal,
                    'nik': nikVal,
                    'nama_lengkap': namaVal,
                    'depart': dept,
                    'departemen': dept,
                    'posisi': jab,
                    'jabatan': jab,
                    'perusahaan': perush,
                    'company_id': compIdVal,
                    'foto': fotoVal,
                  };
                  if (item['id'] != null && item['id'] is int) {
                    row['id'] = item['id'];
                  }
                }

                if (name == 'vehicle' || name == 'vehicles') {
                  final exp = (row['tanggal_komisioning'] ??
                               row['commissioning_expired'] ?? 
                               row['commissioningExpired'] ?? 
                               row['commissioning_date'] ?? 
                               row['tgl_komisioning'] ?? 
                               row['expired_komisioning'] ?? 
                               row['exp_komisioning'] ?? 
                               row['masa_berlaku_komisioning'] ??
                               row['tgl_expired_komisioning'])?.toString().trim();
                  final finalExp = (exp != null && exp.isNotEmpty && exp != 'null') ? exp : '-';
                  row['tanggal_komisioning'] = finalExp;
                  row['commissioning_expired'] = finalExp;
                  row['commissioning_date'] = finalExp;

                  final commNo = (row['commissioning_no'] ?? 
                                  row['commissioningNo'] ?? 
                                  row['no_komisioning'] ?? 
                                  row['nomor_komisioning'] ??
                                  row['stiker_komisioning'])?.toString().trim();
                  if (commNo != null && commNo.isNotEmpty && commNo != 'null') {
                    row['commissioning_no'] = commNo;
                  }
                }

                final safeRow = Map<String, dynamic>.from(row);
                if (existingCols.isNotEmpty) {
                  safeRow.removeWhere((k, _) => !existingCols.contains(k.toLowerCase().trim()));
                }

                batch.insert(table, safeRow,
                    conflictAlgorithm: ConflictAlgorithm.replace);
                count++;
                if (count % 400 == 0) {
                  await batch.commit(noResult: true);
                  batch = sqldb.batch();
                }
              }
            }
            if (count % 400 != 0) {
              await batch.commit(noResult: true);
            }
            dataSync[name] = 1;
            await PreferenceService.setDataSync(dataSync);
            completed++;
          },
        );
      } catch (e) {
        debugPrint('[Sync] Error syncing master $name: $e');
      }

      await Future.delayed(const Duration(milliseconds: 100));
    }

    return completed > 0;
  } catch (e) {
    debugPrint('[Sync] Error umum sync master: $e');
    return false;
  }
}

/// Unduh riwayat transaksi keselamatan pengguna di awal aplikasi
/// agar seluruh menu (Fit to Work P5M, P2H, Hazard, Inspeksi, SiMaMa, Observation, Coaching, Safety Talk, Special Permit)
/// langsung terbuka instan (smoot) tanpa blocking spinner dan 100% siap dalam mode offline.
Future<bool> syncUserHistoricalData({
  required DatabaseService db,
  required ApiService api,
  Function(String status, int percent)? onProgress,
}) async {
  try {
    final con = await Connectivity().checkConnectivity();
    final isOnline = con.contains(ConnectivityResult.wifi) ||
        con.contains(ConnectivityResult.mobile) ||
        con.contains(ConnectivityResult.ethernet) ||
        con.contains(ConnectivityResult.vpn);
    if (!isOnline) {
      debugPrint('[syncUserHistoricalData] Perangkat offline, melewati sinkronisasi riwayat awal.');
      return false;
    }

    final profile = PreferenceService.getProfile();
    final myNik = (profile?.noNik ?? PreferenceService.getOfflineNik())?.trim() ?? '';
    final profileId = profile?.id ?? 0;
    if (myNik.isEmpty && profileId == 0) return false;

    final sqldb = await db.database;

    // 1. Hazard Trans
    onProgress?.call('Sinkronisasi Laporan Hazard...', 12);
    try {
      final res = await api.getTran('hazard?nik=$myNik&limit=150');
      await res.fold((_) async {}, (data) async {
        if (data['data'] is List && (data['data'] as List).isNotEmpty) {
          final existingCols = await DatabaseService.instance.getTableColumns('hazard_trans');
          final batch = sqldb.batch();
          for (var raw in (data['data'] as List)) {
            if (raw is! Map) continue;
            final item = Map<String, dynamic>.from(raw);
            final id = item['id'];
            if (id is! int) continue;
            final row = <String, dynamic>{
              'id': id,
              'code': item['code'] ?? 'HZ-$id',
              'title': item['title'] ?? item['remark'] ?? 'Laporan Bahaya',
              'location_detail': item['location_detail'] ?? item['lokasi'] ?? '',
              'date': item['date'] ?? '',
              'time': item['time'] ?? '',
              'remark': item['remark'] ?? '',
              'image': item['image'] ?? item['foto_temuan'],
              'status': item['status'] is int ? item['status'] : 0,
              'repair': item['repair'] is int ? item['repair'] : 0,
              'repair_remark': item['repair_remark'] ?? item['perbaikan'],
              'repair_image': item['repair_image'] ?? item['foto_perbaikan'],
              'pja_id': (item['nik_pja'] == myNik) ? profileId : (item['pja_id'] ?? 0),
              'employee_id': (item['nik'] == myNik) ? profileId : (item['employee_id'] ?? profileId),
              'nik': item['nik'] ?? myNik,
              'nama': item['nama'] ?? profile?.namaLengkap ?? '',
              'nik_pja': item['nik_pja'] ?? '',
              'pja': item['pja'] ?? '',
              'area': item['area'] ?? '',
              'lokasi': item['lokasi'] ?? '',
              'area_name': item['area_name'] ?? item['area'] ?? '-',
              'location_name': item['location_name'] ?? item['lokasi'] ?? '-',
              'kategori_bahaya': item['kategori_bahaya'] ?? '',
              'jenis_bahaya': item['jenis_bahaya'] ?? '',
              'tingkat_resiko': item['tingkat_resiko'] ?? '',
              'sync_id': id,
              'created_at': item['created_at'] ?? DateTime.now().toString(),
            };
            if (existingCols.isNotEmpty) {
              row.removeWhere((k, _) => !existingCols.contains(k.toLowerCase().trim()));
            }
            batch.delete('hazard_trans', where: 'sync_id = ? AND id != ?', whereArgs: [id, id]);
            batch.insert('hazard_trans', row, conflictAlgorithm: ConflictAlgorithm.replace);
          }
          await batch.commit(noResult: true);
        }
      });
    } catch (e) {
      debugPrint('[syncUserHistoricalData] Hazard error: $e');
    }

    // 2. P5M Trans
    onProgress?.call('Sinkronisasi Fit to Work & P5M...', 25);
    try {
      final res = await api.getTran('p5m?nik=$myNik&limit=150');
      await res.fold((_) async {}, (data) async {
        if (data['data'] is List && (data['data'] as List).isNotEmpty) {
          final existingCols = await DatabaseService.instance.getTableColumns('p5m_trans');
          final batch = sqldb.batch();
          for (var raw in (data['data'] as List)) {
            if (raw is! Map) continue;
            final item = Map<String, dynamic>.from(raw);
            final id = item['id'];
            if (id is! int) continue;
            final row = <String, dynamic>{
              'id': id,
              'code': item['code'] ?? 'P5M-$id',
              'sync_id': id,
              'employee_id': profileId,
              'nik': item['nik'] ?? myNik,
              'nama': item['nama'] ?? profile?.namaLengkap ?? '',
              'topik': item['topik'] ?? item['judul'] ?? 'P5M & Fit to Work',
              'judul': item['judul'] ?? item['topik'] ?? 'P5M & Fit to Work',
              'area': item['area'] ?? '',
              'lokasi': item['lokasi'] ?? '',
              'location_detail': item['detil_lokasi'] ?? item['location_detail'] ?? '',
              'date': item['tanggal']?.toString().split('T').first ?? item['date']?.toString().split('T').first ?? '',
              'time': item['waktu'] ?? item['time'] ?? '',
              'created_at': item['created_at'] ?? DateTime.now().toString(),
            };
            if (existingCols.isNotEmpty) {
              row.removeWhere((k, _) => !existingCols.contains(k.toLowerCase().trim()));
            }
            batch.delete('p5m_trans', where: 'sync_id = ? AND id != ?', whereArgs: [id, id]);
            batch.insert('p5m_trans', row, conflictAlgorithm: ConflictAlgorithm.replace);
          }
          await batch.commit(noResult: true);
        }
      });
    } catch (e) {
      debugPrint('[syncUserHistoricalData] P5M error: $e');
    }

    // 3. P2H Trans
    onProgress?.call('Sinkronisasi Pemeriksaan Harian Unit P2H...', 38);
    try {
      final res = await api.getTran('p2h?nik=$myNik&limit=150');
      await res.fold((_) async {}, (data) async {
        if (data['data'] is List && (data['data'] as List).isNotEmpty) {
          final existingCols = await DatabaseService.instance.getTableColumns('p2h_trans');
          final batch = sqldb.batch();
          for (var raw in (data['data'] as List)) {
            if (raw is! Map) continue;
            final item = Map<String, dynamic>.from(raw);
            final id = item['id'];
            if (id is! int) continue;
            final row = <String, dynamic>{
              'id': id,
              'code': item['code'] ?? 'P2H-$id',
              'title': 'P2H Unit ${item['noLambung'] ?? item['no_lambung'] ?? ''}',
              'date': item['tanggal'] ?? item['date'] ?? '',
              'time': item['waktu'] ?? item['time'] ?? '',
              'no_lambung': item['noLambung'] ?? item['no_lambung'] ?? '',
              'jenis_kendaraan': item['jenisKendaraan'] ?? item['jenis_kendaraan'] ?? '',
              'merek': item['merek'] ?? '',
              'km': item['kilometer'] ?? item['km'] ?? 0,
              'simper_kimper': item['simperKimper'] ?? item['simper_kimper'] ?? 'YA',
              'simper': (item['simperKimper'] == 'YA' || item['simper_kimper'] == 'YA') ? 1 : 0,
              'image': item['fotoSpeedometer'] ?? item['image'],
              'foto_speedometer': item['fotoSpeedometer'] ?? item['foto_speedometer'] ?? item['image'],
              'gol_a_json': item['golA'] ?? item['gol_a_json'],
              'gol_b_json': item['golB'] ?? item['gol_b_json'],
              'gol_c_json': item['golC'] ?? item['gol_c_json'],
              'catatan': item['catatan'],
              'sync_id': id,
              'employee_id': profileId,
              'nik': item['nik'] ?? myNik,
              'nama': item['nama'] ?? profile?.namaLengkap ?? '',
              'created_at': item['createdAt'] ?? item['created_at'] ?? DateTime.now().toString(),
            };
            if (existingCols.isNotEmpty) {
              row.removeWhere((k, _) => !existingCols.contains(k.toLowerCase().trim()));
            }
            batch.delete('p2h_trans', where: 'sync_id = ? AND id != ?', whereArgs: [id, id]);
            batch.insert('p2h_trans', row, conflictAlgorithm: ConflictAlgorithm.replace);
          }
          await batch.commit(noResult: true);
        }
      });
    } catch (e) {
      debugPrint('[syncUserHistoricalData] P2H error: $e');
    }

    // 4. Observation Trans
    onProgress?.call('Sinkronisasi Observasi Lapangan...', 50);
    try {
      final res = await api.getTran('observation?nik=$myNik&limit=150').timeout(const Duration(seconds: 6));
      await res.fold((_) async {}, (data) async {
        if (data['data'] is List && (data['data'] as List).isNotEmpty) {
          final existingCols = await DatabaseService.instance.getTableColumns('observation_trans');
          final batch = sqldb.batch();
          for (var raw in (data['data'] as List)) {
            if (raw is! Map) continue;
            final item = Map<String, dynamic>.from(raw);
            final id = item['id'];
            if (id is! int) continue;
            final row = <String, dynamic>{
              'id': id,
              'code': 'OBS-$id',
              'title': item['kegiatanYangDiamati'] ?? item['title'] ?? item['activity'] ?? 'Observasi Lapangan',
              'date': item['date']?.toString().split('T').first ?? item['tanggal']?.toString().split('T').first ?? '',
              'time': item['time'] ?? item['waktu'] ?? '',
              'area': item['area'] ?? '',
              'lokasi': item['lokasi'] ?? '',
              'location_detail': item['detilLokasi'] ?? item['location_detail'] ?? item['detil_lokasi'] ?? '',
              'area_name': item['area'] ?? '-',
              'location_name': item['lokasi'] ?? '-',
              'employee_id': profileId,
              'nik': item['nik'] ?? myNik,
              'nama': item['nama'] ?? profile?.namaLengkap ?? '',
              'sync_id': id,
              'created_at': item['createdAt'] ?? item['created_at'] ?? DateTime.now().toString(),
            };
            if (existingCols.isNotEmpty) {
              row.removeWhere((k, _) => !existingCols.contains(k.toLowerCase().trim()));
            }
            batch.delete('observation_trans', where: 'sync_id = ? AND id != ?', whereArgs: [id, id]);
            batch.insert('observation_trans', row, conflictAlgorithm: ConflictAlgorithm.replace);
          }
          await batch.commit(noResult: true);
        }
      });
    } catch (e) {
      debugPrint('[syncUserHistoricalData] Observation error: $e');
    }

    // 5. Inspection Trans
    onProgress?.call('Sinkronisasi Riwayat Inspeksi Tambang...', 62);
    try {
      final res = await api.getTran('inspection?nik=$myNik&limit=150').timeout(const Duration(seconds: 6));
      await res.fold((_) async {}, (data) async {
        if (data['data'] is List && (data['data'] as List).isNotEmpty) {
          final existingCols = await DatabaseService.instance.getTableColumns('inspection_trans');
          final batch = sqldb.batch();
          for (var raw in (data['data'] as List)) {
            if (raw is! Map) continue;
            final map = Map<String, dynamic>.from(raw);
            final sId = map['id'];
            if (sId is! int) continue;
            final itemNik = (map['nik'] ?? '').toString().trim();
            final itemPjaNik = (map['nik_pja'] ?? '').toString().trim();
            final row = <String, dynamic>{
              'id': sId,
              'sync_id': sId,
              'code': 'INSP-$sId',
              'category': 'inspection',
              'title': map['jenisInspeksi'] ?? map['jenis_inspeksi'] ?? map['catatan'] ?? map['remark'] ?? 'Inspeksi K3',
              'date': map['tanggal']?.toString().split('T').first ?? map['date']?.toString().split('T').first ?? '',
              'time': map['waktu']?.toString() ?? map['time']?.toString() ?? '',
              'nama': map['nama'] ?? profile?.namaLengkap ?? '',
              'nik': itemNik.isNotEmpty ? itemNik : myNik,
              'area': map['area'] ?? '',
              'lokasi': map['lokasi'] ?? '',
              'location_detail': map['detilLokasi'] ?? map['detil_lokasi'] ?? map['location_detail'] ?? '',
              'jenis_inspeksi': map['jenisInspeksi'] ?? map['jenis_inspeksi'] ?? 'Rutin',
              'pja': map['pja'] ?? '',
              'nik_pja': itemPjaNik,
              'employee_id': (itemNik == myNik) ? profileId : 0,
              'pja_id': (itemPjaNik == myNik) ? profileId : 0,
              'catatan': map['catatan'] ?? map['remark'] ?? '',
              'image': (map['image'] ?? map['lampiran_json'] ?? map['lampiranJson'])?.toString(),
            };
            if (existingCols.isNotEmpty) {
              row.removeWhere((k, _) => !existingCols.contains(k.toLowerCase().trim()));
            }
            batch.delete('inspection_trans', where: 'sync_id = ? AND id != ?', whereArgs: [sId, sId]);
            batch.insert('inspection_trans', row, conflictAlgorithm: ConflictAlgorithm.replace);
          }
          await batch.commit(noResult: true);
        }
      });
    } catch (e) {
      debugPrint('[syncUserHistoricalData] Inspection error: $e');
    }

    // 6. Coaching & Safety Talk Trans
    onProgress?.call('Sinkronisasi Coaching & Safety Talk...', 75);
    try {
      final res = await api.getTran('coaching?nik=$myNik&limit=100');
      await res.fold((_) async {}, (data) async {
        if (data['data'] is List && (data['data'] as List).isNotEmpty) {
          final existingCols = await DatabaseService.instance.getTableColumns('coaching_trans');
          final batch = sqldb.batch();
          for (var raw in (data['data'] as List)) {
            if (raw is! Map) continue;
            final map = Map<String, dynamic>.from(raw);
            final sId = map['id'];
            if (sId is! int) continue;
            final row = <String, dynamic>{
              'id': sId,
              'sync_id': sId,
              'code': map['code'] ?? 'COACH-$sId',
              'tema': map['tema'] ?? map['title'] ?? 'Safety Coaching',
              'title': map['tema'] ?? map['title'] ?? 'Safety Coaching',
              'area': map['area'] ?? map['area_name'] ?? '',
              'lokasi': map['lokasi'] ?? map['location_name'] ?? '',
              'location_detail': map['detil_lokasi'] ?? map['location_detail'] ?? '',
              'date': map['date'] ?? map['tanggal'] ?? '',
              'time': map['time'] ?? map['waktu'] ?? '',
              'nik': map['nik'] ?? myNik,
              'nama': map['nama'] ?? profile?.namaLengkap ?? '',
              'employee_id': profileId,
            };
            if (existingCols.isNotEmpty) {
              row.removeWhere((k, _) => !existingCols.contains(k.toLowerCase().trim()));
            }
            batch.delete('coaching_trans', where: 'sync_id = ? AND id != ?', whereArgs: [sId, sId]);
            batch.insert('coaching_trans', row, conflictAlgorithm: ConflictAlgorithm.replace);
          }
          await batch.commit(noResult: true);
        }
      });
    } catch (_) {}

    try {
      final res = await api.getTran('safety?nik=$myNik&limit=100');
      await res.fold((_) async {}, (data) async {
        if (data['data'] is List && (data['data'] as List).isNotEmpty) {
          final existingCols = await DatabaseService.instance.getTableColumns('safety_trans');
          final batch = sqldb.batch();
          for (var raw in (data['data'] as List)) {
            if (raw is! Map) continue;
            final map = Map<String, dynamic>.from(raw);
            final sId = map['id'];
            if (sId is! int) continue;
            final row = <String, dynamic>{
              'id': sId,
              'sync_id': sId,
              'code': map['code'] ?? 'ST-$sId',
              'judul': map['judul'] ?? map['title'] ?? 'Safety Talk',
              'title': map['judul'] ?? map['title'] ?? 'Safety Talk',
              'area': map['area'] ?? map['lokasi'] ?? '',
              'lokasi': map['lokasi'] ?? map['area'] ?? '',
              'detil_lokasi': map['detilLokasi'] ?? map['detil_lokasi'] ?? '',
              'tanggal': map['tanggal']?.toString().split('T').first ?? map['date']?.toString().split('T').first ?? '',
              'date': map['tanggal']?.toString().split('T').first ?? map['date']?.toString().split('T').first ?? '',
              'waktu': map['waktu']?.toString() ?? map['time']?.toString() ?? '',
              'time': map['waktu']?.toString() ?? map['time']?.toString() ?? '',
              'nama': map['nama'] ?? profile?.namaLengkap ?? '',
              'nik': map['nik'] ?? myNik,
              'status': 1,
              'employee_id': profileId,
              'created_at': map['createdAt'] ?? map['created_at'] ?? DateTime.now().toString(),
            };
            if (existingCols.isNotEmpty) {
              row.removeWhere((k, _) => !existingCols.contains(k.toLowerCase().trim()));
            }
            batch.delete('safety_trans', where: 'sync_id = ? AND id != ?', whereArgs: [sId, sId]);
            batch.insert('safety_trans', row, conflictAlgorithm: ConflictAlgorithm.replace);
          }
          await batch.commit(noResult: true);
        }
      });
    } catch (_) {}

    // 7. Special Permit & Approval Center Pre-cache
    onProgress?.call('Sinkronisasi Status Persetujuan & Izin Kerja...', 90);
    try {
      final spRes = await api.getSpecialPermits();
      spRes.fold((_) {}, (data) {
        try {
          final list = (data['data'] as List<dynamic>?) ?? [];
          PreferenceService.prefs?.setString('cached_special_permits', jsonEncode(list));
        } catch (_) {}
      });
    } catch (_) {}

    try {
      await Future.wait([
        api.checkApprovalCenterStatus(),
        api.getPendingApprovals(),
        api.getMySubmissions(),
        api.getHazardHub().then((res) {
          res.fold((_) {}, (data) {
            if (data['summary'] is Map) {
              PreferenceService.prefs?.setString('cached_hazard_summary', jsonEncode(data['summary']));
            }
          });
        }),
      ]);
    } catch (_) {}

    onProgress?.call('Data siap!', 100);
    return true;
  } catch (e) {
    debugPrint('[syncUserHistoricalData] General error: $e');
    return false;
  }
}
