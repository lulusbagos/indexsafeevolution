import '../../utils/app_date_time_picker.dart';
import 'dart:convert';

import 'dart:io';



import 'package:flutter/material.dart';

import 'package:flutter/services.dart';

import 'package:image_picker/image_picker.dart';

import 'package:intl/intl.dart';

import 'package:path_provider/path_provider.dart';



import '../../services/api.dart';

import '../../services/database.dart';

import '../../services/offline_sync_service.dart';

import '../../services/preference.dart';

import '../../services/sync.dart';

import '../../widgets/button_app.dart';

import '../../widgets/snackbar_msg.dart';

import '../../widgets/top_bar.dart';

import '../../widgets/professional_success_sheet.dart';



class P2HChecklistItem {

  final int id;

  final String name;

  final String group; // 'golA', 'golB', 'golC'

  String status; // 'GOOD' / 'NOT_GOOD'

  String? localPhotoPath;

  String? remotePhotoUrl;



  P2HChecklistItem({

    required this.id,

    required this.name,

    required this.group,

    this.status = 'GOOD',

    this.localPhotoPath,

    this.remotePhotoUrl,

  });



  Map<String, dynamic> toJson() => {

        'id': id,

        'name': name,

        'status': status,

        'photoUrl': remotePhotoUrl ?? localPhotoPath,

      };

}



class P2HFormPage extends StatefulWidget {

  const P2HFormPage({this.initialNoLambung, super.key});

  final String? initialNoLambung;



  @override

  State<P2HFormPage> createState() => _P2HFormPageState();

}



class _P2HFormPageState extends State<P2HFormPage> {

  final _scrollCtrl = ScrollController();

  final _db = DatabaseService();

  final _api = ApiService();

  final _profile = PreferenceService.getProfile();

  final _picker = ImagePicker();



  // Controllers & FocusNodes

  final _noLambungCtrl = TextEditingController();

  final _merekCtrl = TextEditingController();

  final _kmCtrl = TextEditingController();
  final _catatanCtrl = TextEditingController();
  String? _commissioningExpired;
  String? _commissioningNo;
  int? _commissioningRemainingDays;

  final _noLambungFocusNode = FocusNode();

  final _merekFocusNode = FocusNode();



  DateTime _tanggal = DateTime.now();

  TimeOfDay _waktu = TimeOfDay.now();



  String _jenisKendaraan = 'LIGHT VEHICLE';

  String _simperKimper = 'YA';

  File? _fotoSpeedometer;



  bool _isSubmitting = false;

  List<Map<String, dynamic>> _availableVehicles = [];

  bool _showInlineVehicleSuggestions = false;

  double _lastRecordedKm = 0.0;

  String? _lastRecordedKmDate;



  // 37 Web Checklist Questions

  static const List<String> _golAQuestions = [

    'Klakson/Horn',

    'Rem Tangan/Park Brake',

    'Masa Berlaku Stiker Komisioning/Commissioning Sticker Expired Date',

    'APAR',

    'Lampu Mundur Dan Alarm Mundur',

    'Radio Komunikasi',

    'Lampu Rotary',

    'Level Oli Kemudi/Level Oil Steering',

    'Sabuk Pengaman/Safety Belt',

    'Rem Kaki/Foot Brake',

    'Tebal Ban/Tyre Tread',

    'Lampu Depan/Head Light',

    'Baut Roda/Wheel Stud',

    'Lampu Belok Dan Lampu Belakang/Sign And Tail Lights',

    'Lampu Rem/Brake Light',

    'Kemudi/Steering',

  ];



  static const List<String> _golBQuestions = [

    'Kaca Depan/Windscreen',

    'Bendera Dan Bugywhip',

    'Level Oli Mesin/Engine Oil Level',

    'Level Oli Persneling/Clutch Oil Level',

    'Panel Gauge Dan Indikator',

    'Level Air/Water Level',

    'Level Minyak Rem/Brake Fluids Level',

    'Masa Servis/Service Due',

    'Level Air Radiator/Radiator Water Level',

    'Kotak P3K/First Aid Kit',

  ];



  static const List<String> _golCQuestions = [

    'Cairan Wiper/Windscreen Washer',

    'Rangka Pengaman Kabin',

    'Kerusakan Lain',

    'Kebersihan Luar Mobil/Exterior Clean',

    'Pintu-pintu/Doors',

    'Aki/Battery Pack',

    'Ban Serep/Spare Tyre',

    'Kebersihan Dalam Mobil/Interior Clean',

    'Segitiga Pengaman/Triangle Safety Cone',

    'Dongkrak/Jack',

    'Kaca/Mirror',
  ];

  static const List<String> _golEVQuestions = [
    'Air Pendingin Baterai/Battery Coolant Level',
    'Selang-selang Air Pendingin/Cooling Hoses & Pipes',
    'Kebersihan Area Control Module/Inverter',
    'Kabel & Soket Tegangan Tinggi/High Voltage Wiring (Orange Cable)',
    'Status Indikator Baterai & Charging Port',
    'Emergency High Voltage Disconnect Switch',
  ];

  final List<P2HChecklistItem> _golAItems = [];
  final List<P2HChecklistItem> _golBItems = [];
  final List<P2HChecklistItem> _golCItems = [];
  final List<P2HChecklistItem> _golEVItems = [];

  bool _isElectric = false;
  bool _isGolAExpanded = true;
  bool _isGolBExpanded = false;
  bool _isGolCExpanded = false;
  bool _isGolEVExpanded = true;



  final List<String> _vehicleTypes = [

    'LIGHT VEHICLE',

    'DUMP TRUCK',

    'HEAVY EQUIPMENT',

    'BUS / MANTRIP',

    'MOTORCYCLE',

    'OTHER'

  ];



  @override

  void initState() {

    super.initState();

    _initChecklists();

    if (widget.initialNoLambung != null && widget.initialNoLambung!.isNotEmpty) {
      _noLambungCtrl.text = widget.initialNoLambung!;
      _lookupLastRecordedKm(widget.initialNoLambung!);
    }

    _loadVehicles();

  }



  @override

  void dispose() {

    _noLambungCtrl.dispose();

    _merekCtrl.dispose();

    _kmCtrl.dispose();

    _catatanCtrl.dispose();

    _noLambungFocusNode.dispose();

    _merekFocusNode.dispose();

    _scrollCtrl.dispose();

    super.dispose();

  }



  
  int? _calcRemainingDays(String? raw) {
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

  String _formatCommDate(String? raw) {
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

  void _initChecklists() {

    for (int i = 0; i < _golAQuestions.length; i++) {

      _golAItems.add(P2HChecklistItem(

        id: i + 1,

        name: _golAQuestions[i],

        group: 'golA',

      ));

    }

    for (int i = 0; i < _golBQuestions.length; i++) {

      _golBItems.add(P2HChecklistItem(

        id: i + 1,

        name: _golBQuestions[i],

        group: 'golB',

      ));

    }

    for (int i = 0; i < _golCQuestions.length; i++) {
      _golCItems.add(P2HChecklistItem(
        id: i + 1,
        name: _golCQuestions[i],
        group: 'golC',
      ));
    }

    for (int i = 0; i < _golEVQuestions.length; i++) {
      _golEVItems.add(P2HChecklistItem(
        id: i + 1,
        name: _golEVQuestions[i],
        group: 'golEV',
      ));
    }
  }



  Future<void> _loadVehicles() async {

    try {

      // 1. Load from SQLite vehicle_masters

      final cached = await _db.rawQuery('''

        SELECT code, name, type, tanggal_komisioning, commissioning_expired, commissioning_no FROM vehicle_masters 

        WHERE deleted_at IS NULL 

        ORDER BY code ASC

      ''');



      final list = <Map<String, dynamic>>[];

      for (var row in cached) {

        list.add({

          'noLambung': row['code']?.toString() ?? '',

          'merek': row['name']?.toString() ?? '',

          'jenisKendaraan': row['type']?.toString() ?? 'LIGHT VEHICLE',

          'lastKm': 0.0,
          'commissioningExpired': (row['tanggal_komisioning'] ?? row['commissioning_expired'])?.toString() ?? '-',
          'commissioningNo': row['commissioning_no']?.toString() ?? '',

        });

      }



      // 2. Also check if p2h_vehicles table has extra entries & last_km

      try {

        final p2hVehs = await _db.rawQuery(

            'SELECT no_lambung, merek, jenis_kendaraan, last_km, tanggal_komisioning, commissioning_expired, commissioning_no FROM p2h_vehicles');

        for (var row in p2hVehs) {

          final nl = row['no_lambung']?.toString() ?? '';

          final km = double.tryParse(row['last_km']?.toString() ?? '0') ?? 0.0;

          final idx = list.indexWhere((x) =>

              x['noLambung'].toString().toLowerCase() == nl.toLowerCase());

          if (idx >= 0) {

            list[idx]['lastKm'] = km;
            if ((list[idx]['commissioningExpired'] ?? '').toString().isEmpty) {
              list[idx]['commissioningExpired'] = row['commissioning_expired']?.toString() ?? '';
              list[idx]['commissioningNo'] = row['commissioning_no']?.toString() ?? '';
            }

          } else if (nl.isNotEmpty) {

            list.add({

              'noLambung': nl,

              'merek': row['merek']?.toString() ?? '',

              'jenisKendaraan':

                  row['jenis_kendaraan']?.toString() ?? 'LIGHT VEHICLE',

              'lastKm': km,
              'commissioningExpired': (row['tanggal_komisioning'] ?? row['commissioning_expired'])?.toString() ?? '-',
              'commissioningNo': row['commissioning_no']?.toString() ?? '',

            });

          }

        }

      } catch (_) {}



      if (mounted) {

        setState(() {

          _availableVehicles = list;

        });

      }



      // 3. Background fetch online vehicles to update cache

      _fetchOnlineVehicles();

    } catch (e) {

      debugPrint('[P2HForm] Error loading vehicles: $e');

    }

  }



  Future<void> _fetchOnlineVehicles() async {

    try {

      final res = await _api.dio.get('/p2h/vehicles');

      if (res.data != null && res.data['data'] is List) {

        final onlineList = res.data['data'] as List;

        for (var item in onlineList) {

          if (item is Map) {

            final nl =

                item['noLambung']?.toString().replaceAll("'", "''") ?? '';

            final mrk = item['merek']?.toString().replaceAll("'", "''") ?? '';

            final jns =

                item['jenisKendaraan']?.toString().replaceAll("'", "''") ??

                    'LIGHT VEHICLE';

            final km =

                double.tryParse(item['lastKm']?.toString() ?? '0') ?? 0.0;



            if (nl.isNotEmpty) {

              await _db.execute('''

                INSERT OR REPLACE INTO p2h_vehicles (no_lambung, merek, jenis_kendaraan, last_km) 

                VALUES ('$nl', '$mrk', '$jns', $km)

              ''');

            }

          }

        }

        _loadVehicles();

      }

    } catch (_) {}

  }



  Future<void> _lookupLastRecordedKm(String noLambung) async {

    final cleanNl = noLambung.trim().toLowerCase();

    if (cleanNl.isEmpty) {

      setState(() {

        _lastRecordedKm = 0.0;

        _lastRecordedKmDate = null;

      });

      return;

    }



    // 1. Check local SQLite p2h_trans

    double localMaxKm = 0.0;

    String? localDate;

    try {

      final localRows = await _db.rawQuery('''

        SELECT km, date FROM p2h_trans 

        WHERE LOWER(no_lambung) = ? 

        ORDER BY date DESC, time DESC, id DESC 

        LIMIT 1

      ''', [cleanNl]);

      if (localRows.isNotEmpty && localRows.first['km'] != null) {

        localMaxKm = double.tryParse(localRows.first['km'].toString()) ?? 0.0;

        localDate = localRows.first['date']?.toString();

      }

    } catch (_) {}



    // 2. Check cached in _availableVehicles

    double cachedKm = 0.0;

    for (var v in _availableVehicles) {

      if (v['noLambung'].toString().toLowerCase() == cleanNl &&

          v['lastKm'] != null) {

        cachedKm = double.tryParse(v['lastKm'].toString()) ?? 0.0;

        break;

      }

    }



    double bestKm = localMaxKm > cachedKm ? localMaxKm : cachedKm;



    // 3. Online fetch from /p2h/last-km

    try {

      final res = await _api.dio

          .get('/p2h/last-km', queryParameters: {'noLambung': cleanNl});

      if (res.data != null && res.data['lastKm'] != null) {

        final onlineKm = double.tryParse(res.data['lastKm'].toString()) ?? 0.0;

        if (onlineKm > 0) {

          bestKm = onlineKm;

          localDate = res.data['lastDate']?.toString();

        }

      }

    } catch (_) {}



    // Look up commissioning date
    String? foundExp;
    String? foundCommNo;
    for (var v in _availableVehicles) {
      if (v['noLambung'].toString().toLowerCase() == cleanNl) {
        foundExp = v['commissioningExpired']?.toString();
        foundCommNo = v['commissioningNo']?.toString();
        break;
      }
    }
    if (foundExp == null || foundExp.isEmpty || foundExp == '-') {
      try {
        final q = await _db.rawQuery('''
          SELECT tanggal_komisioning, commissioning_expired, commissioning_no 
          FROM vehicle_masters 
          WHERE LOWER(code) = ? 
          LIMIT 1
        ''', [cleanNl]);
        if (q.isNotEmpty) {
          foundExp = (q.first['tanggal_komisioning'] ?? q.first['commissioning_expired'])?.toString();
          foundCommNo = q.first['commissioning_no']?.toString();
        }
      } catch (_) {}
    }
    if (foundExp == null || foundExp.isEmpty || foundExp == '-') {
      try {
        final q = await _db.rawQuery('''
          SELECT tanggal_komisioning, commissioning_expired, commissioning_no 
          FROM p2h_vehicles 
          WHERE LOWER(no_lambung) = ? 
          LIMIT 1
        ''', [cleanNl]);
        if (q.isNotEmpty) {
          foundExp = (q.first['tanggal_komisioning'] ?? q.first['commissioning_expired'])?.toString();
          foundCommNo = q.first['commissioning_no']?.toString();
        }
      } catch (_) {}
    }

    if (mounted) {
      setState(() {
        _lastRecordedKm = bestKm;
        _lastRecordedKmDate = localDate;
        if (foundExp != null && foundExp.trim().isNotEmpty && foundExp.trim() != '-' && foundExp.trim() != 'null') {
          _commissioningExpired = foundExp.trim();
          _commissioningNo = foundCommNo;
          _commissioningRemainingDays = _calcRemainingDays(_commissioningExpired);
        } else {
          _commissioningExpired = '-';
          _commissioningNo = null;
          _commissioningRemainingDays = null;
        }

      });

    }

  }



  void _selectVehicle(Map<String, dynamic> veh) {

    final km = double.tryParse(veh['lastKm']?.toString() ?? '0') ?? 0.0;

    setState(() {

      _noLambungCtrl.text = veh['noLambung']?.toString() ?? '';

      _merekCtrl.text = veh['merek']?.toString() ?? '';



      final jns =

          veh['jenisKendaraan']?.toString().toUpperCase() ?? 'LIGHT VEHICLE';

      if (_vehicleTypes.contains(jns)) {

        _jenisKendaraan = jns;

      } else {

        _jenisKendaraan = 'LIGHT VEHICLE';

      }

      if (km > 0) {

        _lastRecordedKm = km;

      }
      _commissioningExpired = veh['commissioningExpired']?.toString();
      _commissioningNo = veh['commissioningNo']?.toString();
      _commissioningRemainingDays = _calcRemainingDays(_commissioningExpired);

      _showInlineVehicleSuggestions = false;

    });

    _lookupLastRecordedKm(_noLambungCtrl.text);

  }



  void _onSelectNewUnit(String newUnit) {

    setState(() {

      _noLambungCtrl.text = newUnit.toUpperCase();

      _merekCtrl.text = '';

      _jenisKendaraan = 'LIGHT VEHICLE';

      _lastRecordedKm = 0.0;

      _lastRecordedKmDate = null;

      _showInlineVehicleSuggestions = false;

    });

    _merekFocusNode.requestFocus();

  }



  void _openVehiclePickerModal(BuildContext context) {

    final searchCtrl = TextEditingController(text: _noLambungCtrl.text);

    showModalBottomSheet(

      context: context,

      isScrollControlled: true,

      backgroundColor: Colors.transparent,

      builder: (modalCtx) {

        return StatefulBuilder(

          builder: (ctx, setModalState) {

            final query = searchCtrl.text.trim().toLowerCase();

            final filtered = query.isEmpty

                ? _availableVehicles

                : _availableVehicles.where((v) {

                    final nl = v['noLambung']?.toString().toLowerCase() ?? '';

                    final mrk = v['merek']?.toString().toLowerCase() ?? '';

                    return nl.contains(query) || mrk.contains(query);

                  }).toList();



            final isExactMatch = _availableVehicles

                .any((v) => v['noLambung'].toString().toLowerCase() == query);



            return Container(

              height: MediaQuery.of(context).size.height * 0.75,

              padding: EdgeInsets.only(

                bottom: MediaQuery.of(context).viewInsets.bottom,

              ),

              decoration: const BoxDecoration(

                color: Colors.white,

                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),

              ),

              child: Column(

                children: [

                  Container(

                    margin: const EdgeInsets.only(top: 10, bottom: 6),

                    width: 44,

                    height: 4,

                    decoration: BoxDecoration(

                      color: Colors.grey.shade300,

                      borderRadius: BorderRadius.circular(2),

                    ),

                  ),

                  Padding(

                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),

                    child: Row(

                      children: [

                        Container(

                          padding: const EdgeInsets.all(6),

                          decoration: BoxDecoration(

                            color: const Color(0xFFE0F2FE),

                            borderRadius: BorderRadius.circular(8),

                          ),

                          child: const Icon(Icons.directions_car_rounded,

                              color: Color(0xFF0284C7), size: 20),

                        ),

                        const SizedBox(width: 10),

                        const Column(

                          crossAxisAlignment: CrossAxisAlignment.start,

                          children: [

                            Text(

                              'Pilih Kendaraan',

                              style: TextStyle(

                                  fontSize: 16,

                                  fontWeight: FontWeight.bold,

                                  color: Color(0xFF1E293B)),

                            ),

                            Text(

                              'Cari dari master atau tambah unit baru',

                              style: TextStyle(

                                  fontSize: 11, color: Color(0xFF64748B)),

                            ),

                          ],

                        ),

                        const Spacer(),

                        IconButton(

                          icon: const Icon(Icons.close, color: Colors.grey),

                          onPressed: () => Navigator.pop(modalCtx),

                        ),

                      ],

                    ),

                  ),

                  Padding(

                    padding:

                        const EdgeInsets.symmetric(horizontal: 16, vertical: 4),

                    child: TextField(

                      controller: searchCtrl,

                      textCapitalization: TextCapitalization.characters,

                      decoration: InputDecoration(

                        hintText: 'Cari No. Lambung / Merek...',

                        prefixIcon: const Icon(Icons.search,

                            color: Color(0xFF0284C7), size: 20),

                        suffixIcon: searchCtrl.text.isNotEmpty

                            ? IconButton(

                                icon: const Icon(Icons.clear, size: 18),

                                onPressed: () {

                                  setModalState(() {

                                    searchCtrl.clear();

                                  });

                                },

                              )

                            : null,

                        filled: true,

                        fillColor: const Color(0xFFF1F5F9),

                        contentPadding: const EdgeInsets.symmetric(

                            horizontal: 14, vertical: 10),

                        border: OutlineInputBorder(

                          borderRadius: BorderRadius.circular(10),

                          borderSide: BorderSide.none,

                        ),

                      ),

                      onChanged: (val) => setModalState(() {}),

                    ),

                  ),

                  if (searchCtrl.text.trim().isNotEmpty && !isExactMatch)

                    Padding(

                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),

                      child: InkWell(

                        onTap: () {

                          final customVal =

                              searchCtrl.text.trim().toUpperCase();

                          _onSelectNewUnit(customVal);

                          Navigator.pop(modalCtx);

                        },

                        child: Container(

                          padding: const EdgeInsets.symmetric(

                              horizontal: 12, vertical: 10),

                          decoration: BoxDecoration(

                            color: const Color(0xFFFEF3C7),

                            borderRadius: BorderRadius.circular(8),

                            border: Border.all(color: const Color(0xFFF59E0B)),

                          ),

                          child: Row(

                            children: [

                              const Icon(Icons.add_circle,

                                  color: Color(0xFFD97706), size: 18),

                              const SizedBox(width: 8),

                              Expanded(

                                child: Text(

                                  'Tambah "${searchCtrl.text.trim().toUpperCase()}" Sebagai Unit Baru',

                                  style: const TextStyle(

                                    fontWeight: FontWeight.bold,

                                    color: Color(0xFFB45309),

                                    fontSize: 13,

                                  ),

                                ),

                              ),

                            ],

                          ),

                        ),

                      ),

                    ),

                  const Divider(height: 16),

                  Expanded(

                    child: filtered.isEmpty

                        ? Center(

                            child: Column(

                              mainAxisSize: MainAxisSize.min,

                              children: [

                                Icon(Icons.search_off_rounded,

                                    size: 40, color: Colors.grey.shade400),

                                const SizedBox(height: 8),

                                Text(

                                  'Tidak ada kendaraan yang cocok.',

                                  style: TextStyle(

                                      color: Colors.grey.shade600,

                                      fontSize: 13),

                                ),

                              ],

                            ),

                          )

                        : ListView.separated(

                            itemCount: filtered.length,

                            separatorBuilder: (_, __) =>

                                const Divider(height: 1),

                            itemBuilder: (ctx, i) {

                              final v = filtered[i];

                              final km = (v['lastKm'] ?? 0) as num;

                              return ListTile(

                                leading: Container(

                                  padding: const EdgeInsets.all(8),

                                  decoration: BoxDecoration(

                                    color: const Color(0xFFE0F2FE),

                                    borderRadius: BorderRadius.circular(8),

                                  ),

                                  child: const Icon(

                                      Icons.local_shipping_outlined,

                                      color: Color(0xFF0284C7),

                                      size: 20),

                                ),

                                title: Text(

                                  v['noLambung']?.toString() ?? '',

                                  style: const TextStyle(

                                      fontWeight: FontWeight.bold,

                                      fontSize: 13),

                                ),

                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${v['merek']} • ${v['jenisKendaraan']}',
                                      style: TextStyle(
                                          fontSize: 11,
                                          color: Colors.grey.shade600),
                                    ),
                                    if ((v['commissioningExpired'] ?? '').toString().isNotEmpty && v['commissioningExpired'] != '-' && v['commissioningExpired'] != 'null') ...[
                                      const SizedBox(height: 3),
                                      Builder(builder: (_) {
                                        final cDays = _calcRemainingDays(v['commissioningExpired']?.toString());
                                        final isExp = cDays != null && cDays < 0;
                                        final isCrit = cDays != null && cDays >= 0 && cDays <= 14;
                                        final color = isExp ? const Color(0xFFDC2626) : (isCrit ? const Color(0xFFD97706) : const Color(0xFF16A34A));
                                        final bg = isExp ? const Color(0xFFFEE2E2) : (isCrit ? const Color(0xFFFEF3C7) : const Color(0xFFDCFCE7));
                                        final text = isExp
                                            ? 'Komisioning HABIS (${cDays.abs()} hr lalu)'
                                            : (cDays != null ? 'Kurang $cDays hari (${_formatCommDate(v['commissioningExpired']?.toString())})' : 'Exp: ${_formatCommDate(v['commissioningExpired']?.toString())}');
                                        return Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                          decoration: BoxDecoration(
                                            color: bg,
                                            borderRadius: BorderRadius.circular(4),
                                            border: Border.all(color: color.withValues(alpha: 0.3)),
                                          ),
                                          child: Text(
                                            text,
                                            style: TextStyle(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w700,
                                              color: color,
                                            ),
                                          ),
                                        );
                                      }),
                                    ],
                                  ],
                                ),

                                trailing: km > 0

                                    ? Container(

                                        padding: const EdgeInsets.symmetric(

                                            horizontal: 8, vertical: 3),

                                        decoration: BoxDecoration(

                                          color: const Color(0xFFE0F2FE),

                                          borderRadius:

                                              BorderRadius.circular(6),

                                        ),

                                        child: Text(

                                          '${NumberFormat("#,##0", "id_ID").format(km)} KM',

                                          style: const TextStyle(

                                              fontSize: 11,

                                              fontWeight: FontWeight.bold,

                                              color: Color(0xFF0284C7)),

                                        ),

                                      )

                                    : const Icon(Icons.chevron_right,

                                        size: 18, color: Colors.grey),

                                onTap: () {

                                  _selectVehicle(v);

                                  Navigator.pop(modalCtx);

                                },

                              );

                            },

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



  void _autoFillAll(String status) {

    setState(() {

      for (var item in _golAItems) {

        item.status = status;

      }

      for (var item in _golBItems) {

        item.status = status;

      }

      for (var item in _golCItems) {
        item.status = status;
      }
      if (_isElectric) {
        for (var item in _golEVItems) {
          item.status = status;
        }
      }
    });



    final label = status == 'GOOD' ? 'Semua BAIK' : 'Semua RUSAK';

    SnackBarMsg.info(context, 'Checklist diatur ke: $label');

  }



  Future<void> _pickSpeedoImage(ImageSource source) async {

    try {

      final picked = await _picker.pickImage(

        source: source,

        imageQuality: 75,

        maxWidth: 1280,

      );

      if (picked != null && mounted) {

        setState(() {

          _fotoSpeedometer = File(picked.path);

        });

      }

    } catch (e) {

      if (mounted) SnackBarMsg.danger(context, 'Gagal mengambil foto: $e');

    }

  }



  Future<void> _pickDefectImage(

      P2HChecklistItem item, ImageSource source) async {

    try {

      final picked = await _picker.pickImage(

        source: source,

        imageQuality: 75,

        maxWidth: 1280,

      );

      if (picked != null && mounted) {

        setState(() {

          item.localPhotoPath = picked.path;

        });

      }

    } catch (e) {

      if (mounted)

        SnackBarMsg.danger(context, 'Gagal mengambil foto kerusakan: $e');

    }

  }



  Future<void> _submitP2H() async {

    // 0. Back-Date Validation (Strictly No Past Dates)

    final now = DateTime.now();

    final today = DateTime(now.year, now.month, now.day);

    final reportDate = DateTime(_tanggal.year, _tanggal.month, _tanggal.day);

    if (reportDate.isBefore(today)) {

      SnackBarMsg.danger(context,

          'Pengisian P2H tidak boleh back-date (tanggal lampau). Silakan pilih tanggal hari ini.');

      _scrollCtrl.animateTo(0,

          duration: const Duration(milliseconds: 300), curve: Curves.easeOut);

      return;

    }



    // 1. Form Validation

    final noLambung = _noLambungCtrl.text.trim().toUpperCase();

    if (noLambung.isEmpty) {

      SnackBarMsg.danger(context, 'No. Lambung Kendaraan wajib diisi.');

      _scrollCtrl.animateTo(0,

          duration: const Duration(milliseconds: 300), curve: Curves.easeOut);

      return;

    }



    final merek = _merekCtrl.text.trim();

    if (merek.isEmpty) {

      SnackBarMsg.danger(context, 'Merek / Tipe Kendaraan wajib diisi.');

      _scrollCtrl.animateTo(100,

          duration: const Duration(milliseconds: 300), curve: Curves.easeOut);

      return;

    }



    final kmVal = double.tryParse(_kmCtrl.text.replaceAll(',', '.')) ?? 0;

    if (_kmCtrl.text.trim().isEmpty || kmVal <= 0) {

      SnackBarMsg.danger(

          context, 'Odometer / Kilometer harus diisi dengan angka valid.');

      _scrollCtrl.animateTo(180,

          duration: const Duration(milliseconds: 300), curve: Curves.easeOut);

      return;

    }



    // Odometer must be greater than previous recorded KM

    if (_lastRecordedKm > 0 && kmVal <= _lastRecordedKm) {

      SnackBarMsg.danger(

        context,

        'Odometer baru (${NumberFormat("#,##0", "id_ID").format(kmVal)} KM) harus lebih besar dari KM sebelumnya (${NumberFormat("#,##0", "id_ID").format(_lastRecordedKm)} KM). Pastikan angka kilometer tidak salah!',

      );

      _scrollCtrl.animateTo(180,

          duration: const Duration(milliseconds: 300), curve: Curves.easeOut);

      return;

    }



    final speedoExists =

        _fotoSpeedometer != null && await _fotoSpeedometer!.exists();

    if (!mounted) return;

    if (!speedoExists) {

      SnackBarMsg.danger(context, 'Foto Speedometer WAJIB dilampirkan.');

      _scrollCtrl.animateTo(250,

          duration: const Duration(milliseconds: 300), curve: Curves.easeOut);

      return;

    }



    // 2. Validate Defect Photos (Mandatory for any item with status NOT_GOOD)

    final missingPhotoA = _golAItems

        .where((x) =>

            x.status == 'NOT_GOOD' &&

            (x.localPhotoPath == null || x.localPhotoPath!.isEmpty))

        .toList();

    if (missingPhotoA.isNotEmpty) {

      setState(() => _isGolAExpanded = true);

      SnackBarMsg.danger(context,

          'GOLONGAN A: Foto kerusakan wajib untuk "${missingPhotoA.first.name}".');

      return;

    }



    final missingPhotoB = _golBItems

        .where((x) =>

            x.status == 'NOT_GOOD' &&

            (x.localPhotoPath == null || x.localPhotoPath!.isEmpty))

        .toList();

    if (missingPhotoB.isNotEmpty) {

      setState(() => _isGolBExpanded = true);

      SnackBarMsg.danger(context,

          'GOLONGAN B: Foto kerusakan wajib untuk "${missingPhotoB.first.name}".');

      return;

    }



    final missingPhotoC = _golCItems
        .where((x) =>
            x.status == 'NOT_GOOD' &&
            (x.localPhotoPath == null || x.localPhotoPath!.isEmpty))
        .toList();
    if (missingPhotoC.isNotEmpty) {
      setState(() => _isGolCExpanded = true);
      SnackBarMsg.danger(context,
          'GOLONGAN C: Foto kerusakan wajib untuk "${missingPhotoC.first.name}".');
      return;
    }

    if (_isElectric) {
      final missingPhotoEV = _golEVItems
          .where((x) =>
              x.status == 'NOT_GOOD' &&
              (x.localPhotoPath == null || x.localPhotoPath!.isEmpty))
          .toList();
      if (missingPhotoEV.isNotEmpty) {
        setState(() => _isGolEVExpanded = true);
        SnackBarMsg.danger(context,
            'KENDARAAN LISTRIK: Foto kerusakan wajib untuk "${missingPhotoEV.first.name}".');
        return;
      }
    }

    setState(() => _isSubmitting = true);

    try {
      // Copy photos to permanent app directory for offline safety
      final appDir = await getApplicationDocumentsDirectory();
      final p2hDir = Directory('${appDir.path}/p2h_photos');
      if (!await p2hDir.exists()) await p2hDir.create(recursive: true);

      final timestamp = DateTime.now().millisecondsSinceEpoch;

      // Copy speedo photo
      final permanentSpeedoPath = '${p2hDir.path}/speedo_$timestamp.jpg';
      await _fotoSpeedometer!.copy(permanentSpeedoPath);

      // Copy defect photos
      for (var item in [
        ..._golAItems,
        ..._golBItems,
        ..._golCItems,
        if (_isElectric) ..._golEVItems,
      ]) {
        if (item.status == 'NOT_GOOD' && item.localPhotoPath != null) {
          final orig = File(item.localPhotoPath!);
          if (await orig.exists()) {
            final targetPath =
                '${p2hDir.path}/${item.group}_${item.id}_$timestamp.jpg';
            await orig.copy(targetPath);
            item.localPhotoPath = targetPath;
          }
        }
      }

      final dateStr = DateFormat('yyyy-MM-dd').format(_tanggal);
      final timeStr =
          '${_waktu.hour.toString().padLeft(2, '0')}:${_waktu.minute.toString().padLeft(2, '0')}';
      final jsonA = jsonEncode(_golAItems.map((e) => e.toJson()).toList());
      final jsonB = jsonEncode(_golBItems.map((e) => e.toJson()).toList());
      final jsonC = jsonEncode(_golCItems.map((e) => e.toJson()).toList());
      final jsonEV = _isElectric
          ? jsonEncode(_golEVItems.map((e) => e.toJson()).toList())
          : null;

      // 3. Save directly to SQLite (ensures 100% offline persistence)
      final localRow = <String, dynamic>{
        'code': 'P2H-$timestamp',
        'title': 'P2H Unit $noLambung',
        'date': dateStr,
        'time': timeStr,
        'no_lambung': noLambung,
        'merek': merek,
        'jenis_kendaraan': _jenisKendaraan,
        'km': kmVal,
        'simper_kimper': _simperKimper,
        'simper': _simperKimper == 'YA' ? 1 : 0,
        'image': permanentSpeedoPath,
        'foto_speedometer': permanentSpeedoPath,
        'gol_a_json': jsonA,
        'gol_b_json': jsonB,
        'gol_c_json': jsonC,
        'gol_ev_json': jsonEV,
        'is_electric': _isElectric ? 1 : 0,
        'catatan': _catatanCtrl.text.trim(),
        'company_id': _profile?.companyId,
        'employee_id': _profile?.id ?? 0,
        'sync_id': null, // null means pending sync
        'created_at': DateTime.now().toString(),
        'updated_at': DateTime.now().toString(),
      };

      // Migrasi kolom SQLite secara defensif
      try {
        final sqldb = await _db.database;
        for (final col in [
          'jenis_kendaraan',
          'simper_kimper',
          'simper',
          'foto_speedometer',
          'gol_a_json',
          'gol_b_json',
          'gol_c_json',
          'gol_ev_json',
          'is_electric',
          'catatan',
          'nik',
          'nama',
          'no_lambung',

          'merek',

          'km',

          'date',

          'time',

          'tanggal',

          'waktu',

          'code',

          'title',

          'image',

          'employee_id',

          'company_id',

          'status',

        ]) {

          try {

            await sqldb.execute('ALTER TABLE p2h_trans ADD COLUMN `$col` TEXT;');

          } catch (_) {}

        }

      } catch (_) {}



      final tranId = await _db.insert('p2h_trans', localRow);



      // Cache vehicle into SQLite p2h_vehicles with last_km

      try {

        await _db.execute('''

          INSERT INTO p2h_vehicles (no_lambung, merek, jenis_kendaraan, last_km) 

          VALUES ('$noLambung', '$merek', '$_jenisKendaraan', $kmVal)

        ''');

      } catch (_) {}



      // 4. Check Connectivity & Sync

      final isOnline = OfflineSyncService.instance.state.value.isOnline;

      final isUnitSiap = !_golAItems.any((x) => x.status == 'NOT_GOOD');

      if (isOnline) {

        final synced = await syncTran(_db, _api, 'p2h', tranId);

        if (synced && mounted) {

          await showProfessionalSuccessSheet(

            context: context,

            title: 'Laporan P2H Sukses Dikirim!',

            subtitle: 'Pemeriksaan harian sarana unit telah berhasil tercatat.',

            referenceNumber:

                'P2H-${DateTime.now().millisecondsSinceEpoch.toString().substring(5)}',

            accentColor: const Color(0xFF0284C7),

            icon: Icons.car_repair_rounded,

            statusBadgeText: 'BERHASIL TERSIMPAN',

            receiptItems: [

              SuccessReceiptItem(

                  label: 'Nomor Lambung', value: noLambung, isHighlight: true),

              SuccessReceiptItem(label: 'Merek / Tipe', value: merek),

              SuccessReceiptItem(

                  label: 'Odometer (KM)',

                  value: '${NumberFormat("#,##0", "id_ID").format(kmVal)} KM'),

              SuccessReceiptItem(

                  label: 'Kelayakan Unit',

                  value: isUnitSiap

                      ? 'SIAP PAKAI (LAYAK)'

                      : 'STOP OPERASI (RUSAK)',

                  highlightColor: isUnitSiap

                      ? const Color(0xFF10B981)

                      : const Color(0xFFDC2626),

                  isHighlight: true),

            ],

            primaryButtonText: 'Kembali ke Menu P2H',

          );

          if (mounted) Navigator.pop(context, true);

          return;

        }

      }



      // If offline or sync failed, notify offline saved

      await OfflineSyncService.instance.refreshPendingCount();

      if (mounted) {

        await showProfessionalSuccessSheet(

          context: context,

          title: 'P2H Tersimpan di HP (Offline)!',

          subtitle:

              'Laporan pemeriksaan sarana tersimpan aman di HP & otomatis disinkronkan saat terhubung ke server.',

          referenceNumber: 'P2H-OFFLINE-$tranId',

          accentColor: const Color(0xFF0284C7),

          icon: Icons.cloud_done_rounded,

          isOffline: true,

          statusBadgeText: 'TERSIMPAN DI PERANGKAT',

          receiptItems: [

            SuccessReceiptItem(

                label: 'Nomor Lambung', value: noLambung, isHighlight: true),

            SuccessReceiptItem(label: 'Merek / Tipe', value: merek),

            SuccessReceiptItem(

                label: 'Odometer (KM)',

                value: '${NumberFormat("#,##0", "id_ID").format(kmVal)} KM'),

            SuccessReceiptItem(

                label: 'Kelayakan Unit',

                value:

                    isUnitSiap ? 'SIAP PAKAI (LAYAK)' : 'STOP OPERASI (RUSAK)',

                highlightColor: isUnitSiap

                    ? const Color(0xFF10B981)

                    : const Color(0xFFDC2626),

                isHighlight: true),

          ],

          primaryButtonText: 'Kembali ke Menu P2H',

        );

        if (mounted) Navigator.pop(context, true);

      }

    } catch (e) {

      debugPrint('[P2HForm] Submit error: $e');

      if (mounted) {

        SnackBarMsg.danger(

            context, 'Terjadi kesalahan saat menyimpan data: $e');

      }

    } finally {

      if (mounted) setState(() => _isSubmitting = false);

    }

  }



  @override

  Widget build(BuildContext context) {

    final isOnline = OfflineSyncService.instance.state.value.isOnline;

    return Scaffold(

      backgroundColor: const Color(0xFFF8FAFC),

      appBar: const TopBar(title: 'P2H Kendaraan', back: 1),

      body: Stack(

        children: [

          SingleChildScrollView(

            controller: _scrollCtrl,

            padding: const EdgeInsets.only(bottom: 100),

            child: Column(

              crossAxisAlignment: CrossAxisAlignment.stretch,

              children: [

                // Top Header Banner Matching Web

                _buildHeaderBanner(isOnline),



                Padding(

                  padding: const EdgeInsets.symmetric(horizontal: 16),

                  child: Column(

                    crossAxisAlignment: CrossAxisAlignment.stretch,

                    children: [

                      // Section 1: Tanggal & Waktu

                      _buildCard(

                        title: 'WAKTU & PEMERIKSA',

                        icon: Icons.calendar_today_rounded,

                        accentColor: const Color(0xFF0284C7),

                        children: [

                          Row(

                            children: [

                              Expanded(

                                child: _buildDatePicker(context),

                              ),

                              const SizedBox(width: 12),

                              Expanded(

                                child: _buildTimePicker(context),

                              ),

                            ],

                          ),

                          const SizedBox(height: 12),

                          Row(

                            children: [

                              Expanded(

                                child: _buildReadOnlyField(

                                  label: 'NIK Pemeriksa',

                                  value: _profile?.noNik ?? '00000',

                                  icon: Icons.badge_outlined,

                                ),

                              ),

                              const SizedBox(width: 12),

                              Expanded(

                                child: _buildReadOnlyField(

                                  label: 'Nama Pemeriksa',

                                  value: _profile?.namaLengkap ?? 'Pemeriksa',

                                  icon: Icons.person_outline,

                                ),

                              ),

                            ],

                          ),

                        ],

                      ),



                      const SizedBox(height: 16),



                      // Section 2: Informasi Kendaraan

                      _buildCard(

                        title: 'INFORMASI KENDARAAN',

                        icon: Icons.directions_car_rounded,

                        accentColor: const Color(0xFF0284C7),

                        children: [

                          // No Lambung Searchable

                          const Text(

                            'No. Lambung Kendaraan *',

                            style: TextStyle(

                                fontSize: 13,

                                fontWeight: FontWeight.w600,

                                color: Color(0xFF334155)),

                          ),

                          const SizedBox(height: 6),

                          Row(

                            children: [

                              Expanded(

                                child: TextFormField(

                                  controller: _noLambungCtrl,

                                  focusNode: _noLambungFocusNode,

                                  textCapitalization:

                                      TextCapitalization.characters,

                                  decoration: InputDecoration(

                                    hintText:

                                        'Ketik No. Lambung (Misal: 007)...',

                                    prefixIcon: const Icon(Icons.pin_outlined,

                                        color: Color(0xFF0284C7), size: 20),

                                    suffixIcon: _noLambungCtrl.text.isNotEmpty

                                        ? IconButton(

                                            icon: const Icon(Icons.clear,

                                                size: 18),

                                            onPressed: () {

                                              setState(() {

                                                _noLambungCtrl.clear();

                                                _showInlineVehicleSuggestions =

                                                    false;

                                                _lastRecordedKm = 0.0;

                                                _lastRecordedKmDate = null;

                                              });

                                            },

                                          )

                                        : null,

                                    filled: true,

                                    fillColor: Colors.white,

                                    contentPadding: const EdgeInsets.symmetric(

                                        horizontal: 14, vertical: 12),

                                    border: OutlineInputBorder(

                                        borderRadius: BorderRadius.circular(10),

                                        borderSide: BorderSide(

                                            color: Colors.grey.shade300)),

                                    enabledBorder: OutlineInputBorder(

                                        borderRadius: BorderRadius.circular(10),

                                        borderSide: BorderSide(

                                            color: Colors.grey.shade300)),

                                    focusedBorder: OutlineInputBorder(

                                        borderRadius: BorderRadius.circular(10),

                                        borderSide: const BorderSide(

                                            color: Color(0xFF0284C7),

                                            width: 1.5)),

                                  ),

                                  onChanged: (val) {

                                    setState(() {

                                      _showInlineVehicleSuggestions =

                                          val.trim().isNotEmpty;

                                    });

                                    if (val.trim().isNotEmpty) {

                                      _lookupLastRecordedKm(val);

                                    }

                                  },

                                ),

                              ),

                              const SizedBox(width: 8),

                              InkWell(

                                onTap: () => _openVehiclePickerModal(context),

                                borderRadius: BorderRadius.circular(10),

                                child: Container(

                                  padding: const EdgeInsets.symmetric(

                                      horizontal: 14, vertical: 13),

                                  decoration: BoxDecoration(

                                    color: const Color(0xFF0284C7),

                                    borderRadius: BorderRadius.circular(10),

                                    boxShadow: [

                                      BoxShadow(

                                        color: const Color(0xFF0284C7)

                                            .withValues(alpha: 0.25),

                                        blurRadius: 4,

                                        offset: const Offset(0, 2),

                                      ),

                                    ],

                                  ),

                                  child: const Row(

                                    children: [

                                      Icon(Icons.search,

                                          color: Colors.white, size: 18),

                                      SizedBox(width: 4),

                                      Text(

                                        'Pilih',

                                        style: TextStyle(

                                            color: Colors.white,

                                            fontWeight: FontWeight.bold,

                                            fontSize: 13),

                                      ),

                                    ],

                                  ),

                                ),

                              ),

                            ],

                          ),



                          // Smart Inline Suggestions Card (Exact Web Experience)

                          if (_showInlineVehicleSuggestions &&

                              _noLambungCtrl.text.trim().isNotEmpty) ...[

                            Builder(

                              builder: (ctx) {

                                final query =

                                    _noLambungCtrl.text.trim().toLowerCase();

                                final matches = _availableVehicles.where((v) {

                                  final nl = v['noLambung']

                                          ?.toString()

                                          .toLowerCase() ??

                                      '';

                                  final mrk =

                                      v['merek']?.toString().toLowerCase() ??

                                          '';

                                  return nl.contains(query) ||

                                      mrk.contains(query);

                                }).toList();

                                final isExactMatch = _availableVehicles.any(

                                    (v) =>

                                        v['noLambung']

                                            .toString()

                                            .toLowerCase() ==

                                        query);



                                return Container(

                                  margin: const EdgeInsets.only(top: 8),

                                  decoration: BoxDecoration(

                                    color: Colors.white,

                                    borderRadius: BorderRadius.circular(10),

                                    border: Border.all(

                                        color: const Color(0xFF0284C7)

                                            .withValues(alpha: 0.3)),

                                    boxShadow: [

                                      BoxShadow(

                                        color: Colors.black

                                            .withValues(alpha: 0.08),

                                        blurRadius: 8,

                                        offset: const Offset(0, 3),

                                      ),

                                    ],

                                  ),

                                  child: Column(

                                    crossAxisAlignment:

                                        CrossAxisAlignment.stretch,

                                    children: [

                                      // If no exact match, offer to Add as New Unit

                                      if (!isExactMatch)

                                        InkWell(

                                          onTap: () => _onSelectNewUnit(

                                              _noLambungCtrl.text.trim()),

                                          child: Container(

                                            padding: const EdgeInsets.symmetric(

                                                horizontal: 12, vertical: 10),

                                            decoration: const BoxDecoration(

                                              color: Color(0xFFFEF3C7),

                                              borderRadius:

                                                  BorderRadius.vertical(

                                                      top: Radius.circular(9)),

                                            ),

                                            child: Row(

                                              children: [

                                                const Icon(Icons.add_circle,

                                                    color: Color(0xFFD97706),

                                                    size: 18),

                                                const SizedBox(width: 8),

                                                Expanded(

                                                  child: Text(

                                                    'Tambah "${_noLambungCtrl.text.trim().toUpperCase()}" Sebagai Unit Baru',

                                                    style: const TextStyle(

                                                        fontWeight:

                                                            FontWeight.bold,

                                                        color:

                                                            Color(0xFFB45309),

                                                        fontSize: 12.5),

                                                  ),

                                                ),

                                              ],

                                            ),

                                          ),

                                        ),

                                      // Up to 5 matching vehicles

                                      ...matches.take(5).map((v) {

                                        final km = (v['lastKm'] ?? 0) as num;

                                        return InkWell(

                                          onTap: () => _selectVehicle(v),

                                          child: Container(

                                            padding: const EdgeInsets.symmetric(

                                                horizontal: 12, vertical: 9),

                                            decoration: BoxDecoration(

                                              border: Border(

                                                  top: BorderSide(

                                                      color: Colors

                                                          .grey.shade200)),

                                            ),

                                            child: Row(

                                              children: [

                                                const Icon(

                                                    Icons

                                                        .local_shipping_outlined,

                                                    color: Color(0xFF0284C7),

                                                    size: 18),

                                                const SizedBox(width: 8),

                                                Expanded(

                                                  child: Column(

                                                    crossAxisAlignment:

                                                        CrossAxisAlignment

                                                            .start,

                                                    children: [

                                                      Text(

                                                        v['noLambung']

                                                                ?.toString() ??

                                                            '',

                                                        style: const TextStyle(

                                                            fontWeight:

                                                                FontWeight.bold,

                                                            fontSize: 13,

                                                            color: Color(

                                                                0xFF1E293B)),

                                                      ),

                                                      Text(

                                                        '${v['merek']} • ${v['jenisKendaraan']}',

                                                        style: TextStyle(

                                                            fontSize: 11,

                                                            color: Colors

                                                                .grey.shade600),

                                                      ),

                                                    ],

                                                  ),

                                                ),

                                                if (km > 0)

                                                  Container(

                                                    padding: const EdgeInsets

                                                        .symmetric(

                                                        horizontal: 6,

                                                        vertical: 2),

                                                    decoration: BoxDecoration(

                                                      color: const Color(

                                                          0xFFE0F2FE),

                                                      borderRadius:

                                                          BorderRadius.circular(

                                                              4),

                                                    ),

                                                    child: Text(

                                                      '${NumberFormat("#,##0", "id_ID").format(km)} KM',

                                                      style: const TextStyle(

                                                          fontSize: 10,

                                                          fontWeight:

                                                              FontWeight.bold,

                                                          color: Color(

                                                              0xFF0284C7)),

                                                    ),

                                                  ),

                                              ],

                                            ),

                                          ),

                                        );

                                      }),

                                      InkWell(

                                        onTap: () => setState(() =>

                                            _showInlineVehicleSuggestions =

                                                false),

                                        child: Container(

                                          padding: const EdgeInsets.symmetric(

                                              vertical: 6),

                                          alignment: Alignment.center,

                                          decoration: BoxDecoration(

                                            color: Colors.grey.shade100,

                                            borderRadius:

                                                const BorderRadius.vertical(

                                                    bottom: Radius.circular(9)),

                                          ),

                                          child: const Text('Tutup Saran',

                                              style: TextStyle(

                                                  fontSize: 11,

                                                  color: Colors.grey,

                                                  fontWeight: FontWeight.w600)),

                                        ),

                                      ),

                                    ],

                                  ),

                                );

                              },

                            ),

                          ],



                          const SizedBox(height: 12),



                          // Merek & Jenis

                          Row(

                            children: [

                              Expanded(

                                child: Column(

                                  crossAxisAlignment: CrossAxisAlignment.start,

                                  children: [

                                    const Text('Merek / Tipe *',

                                        style: TextStyle(

                                            fontSize: 13,

                                            fontWeight: FontWeight.w600,

                                            color: Color(0xFF334155))),

                                    const SizedBox(height: 6),

                                    TextFormField(

                                      controller: _merekCtrl,

                                      focusNode: _merekFocusNode,

                                      textCapitalization:

                                          TextCapitalization.characters,

                                      decoration: InputDecoration(

                                        hintText: 'Misal: TRITON 2.5L',

                                        prefixIcon: const Icon(

                                            Icons.branding_watermark_outlined,

                                            color: Color(0xFF0284C7),

                                            size: 20),

                                        filled: true,

                                        fillColor: Colors.white,

                                        contentPadding:

                                            const EdgeInsets.symmetric(

                                                horizontal: 14, vertical: 12),

                                        border: OutlineInputBorder(

                                            borderRadius:

                                                BorderRadius.circular(10),

                                            borderSide: BorderSide(

                                                color: Colors.grey.shade300)),

                                        enabledBorder: OutlineInputBorder(

                                            borderRadius:

                                                BorderRadius.circular(10),

                                            borderSide: BorderSide(

                                                color: Colors.grey.shade300)),

                                      ),

                                    ),

                                  ],

                                ),

                              ),

                              const SizedBox(width: 12),

                              Expanded(

                                child: Column(

                                  crossAxisAlignment: CrossAxisAlignment.start,

                                  children: [

                                    const Text('Jenis Kendaraan *',

                                        style: TextStyle(

                                            fontSize: 13,

                                            fontWeight: FontWeight.w600,

                                            color: Color(0xFF334155))),

                                    const SizedBox(height: 6),

                                    DropdownButtonFormField<String>(

                                      initialValue: _jenisKendaraan,

                                      isExpanded: true,

                                      decoration: InputDecoration(

                                        prefixIcon: const Icon(

                                            Icons.category_outlined,

                                            color: Color(0xFF0284C7),

                                            size: 20),

                                        filled: true,

                                        fillColor: Colors.white,

                                        contentPadding:

                                            const EdgeInsets.symmetric(

                                                horizontal: 10, vertical: 12),

                                        border: OutlineInputBorder(

                                            borderRadius:

                                                BorderRadius.circular(10),

                                            borderSide: BorderSide(

                                                color: Colors.grey.shade300)),

                                        enabledBorder: OutlineInputBorder(

                                            borderRadius:

                                                BorderRadius.circular(10),

                                            borderSide: BorderSide(

                                                color: Colors.grey.shade300)),

                                      ),

                                      style: const TextStyle(

                                          fontSize: 12, color: Colors.black87),

                                      items: _vehicleTypes

                                          .map((t) => DropdownMenuItem(

                                              value: t,

                                              child: Text(t,

                                                  style: const TextStyle(

                                                      fontSize: 12,

                                                      overflow: TextOverflow

                                                          .ellipsis))))

                                          .toList(),

                                      onChanged: (val) {

                                        if (val != null)

                                          setState(() => _jenisKendaraan = val);

                                      },

                                    ),

                                  ],

                                ),

                              ),

                            ],

                          ),



                          const SizedBox(height: 12),



                          // Odometer & SIMPER

                          Row(

                            crossAxisAlignment: CrossAxisAlignment.start,

                            children: [

                              Expanded(

                                child: Column(

                                  crossAxisAlignment: CrossAxisAlignment.start,

                                  children: [

                                    const Text('Odometer / KM *',

                                        style: TextStyle(

                                            fontSize: 13,

                                            fontWeight: FontWeight.w600,

                                            color: Color(0xFF334155))),

                                    const SizedBox(height: 6),

                                    TextFormField(

                                      controller: _kmCtrl,

                                      keyboardType:

                                          const TextInputType.numberWithOptions(

                                              decimal: true),

                                      inputFormatters: [

                                        FilteringTextInputFormatter.allow(

                                            RegExp(r'[0-9.,]'))

                                      ],

                                      decoration: InputDecoration(

                                        hintText: _lastRecordedKm > 0

                                            ? '> ${_lastRecordedKm.toStringAsFixed(0)}'

                                            : 'Misal: 45000',

                                        prefixIcon: const Icon(

                                            Icons.speed_rounded,

                                            color: Color(0xFF0284C7),

                                            size: 20),

                                        filled: true,

                                        fillColor: Colors.white,

                                        contentPadding:

                                            const EdgeInsets.symmetric(

                                                horizontal: 14, vertical: 12),

                                        border: OutlineInputBorder(

                                            borderRadius:

                                                BorderRadius.circular(10),

                                            borderSide: BorderSide(

                                                color: Colors.grey.shade300)),

                                        enabledBorder: OutlineInputBorder(

                                            borderRadius:

                                                BorderRadius.circular(10),

                                            borderSide: BorderSide(

                                                color: Colors.grey.shade300)),

                                      ),

                                      onChanged: (val) => setState(() {}),

                                    ),

                                    if (_lastRecordedKm > 0) ...[

                                      const SizedBox(height: 4),

                                      Container(

                                        padding: const EdgeInsets.symmetric(

                                            horizontal: 8, vertical: 4),

                                        decoration: BoxDecoration(

                                          color: const Color(0xFFF0FDF4),

                                          borderRadius:

                                              BorderRadius.circular(6),

                                          border: Border.all(

                                              color: const Color(0xFF86EFAC)),

                                        ),

                                        child: Row(

                                          children: [

                                            const Icon(Icons.history,

                                                color: Color(0xFF16A34A),

                                                size: 13),

                                            const SizedBox(width: 4),

                                            Expanded(

                                              child: Text(

                                                'KM Sebelumnya: ${NumberFormat("#,##0", "id_ID").format(_lastRecordedKm)} KM${_lastRecordedKmDate != null ? ' ($_lastRecordedKmDate)' : ''}',

                                                style: const TextStyle(

                                                    fontSize: 10,

                                                    fontWeight: FontWeight.bold,

                                                    color: Color(0xFF15803D)),

                                              ),

                                            ),

                                          ],

                                        ),

                                      ),

                                    ],

                                    if (_lastRecordedKm > 0 &&

                                        _kmCtrl.text.isNotEmpty &&

                                        (double.tryParse(_kmCtrl.text

                                                    .replaceAll(',', '.')) ??

                                                0) <=

                                            _lastRecordedKm) ...[

                                      const SizedBox(height: 4),

                                      Container(

                                        padding: const EdgeInsets.symmetric(

                                            horizontal: 8, vertical: 4),

                                        decoration: BoxDecoration(

                                          color: const Color(0xFFFEF2F2),

                                          borderRadius:

                                              BorderRadius.circular(6),

                                          border: Border.all(

                                              color: const Color(0xFFFCA5A5)),

                                        ),

                                        child: Row(

                                          children: [

                                            const Icon(Icons.error_outline,

                                                color: Color(0xFFDC2626),

                                                size: 13),

                                            const SizedBox(width: 4),

                                            Expanded(

                                              child: Text(

                                                'Wajib > ${_lastRecordedKm.toStringAsFixed(0)} KM!',

                                                style: const TextStyle(

                                                    fontSize: 10,

                                                    fontWeight: FontWeight.bold,

                                                    color: Color(0xFFB91C1C)),

                                              ),

                                            ),

                                          ],

                                        ),

                                      ),

                                    ],

                                  ],

                                ),

                              ),

                              const SizedBox(width: 12),

                              Expanded(

                                child: Column(

                                  crossAxisAlignment: CrossAxisAlignment.start,

                                  children: [

                                    const Text('SIMPER / KIMPER Aktif? *',

                                        style: TextStyle(

                                            fontSize: 13,

                                            fontWeight: FontWeight.w600,

                                            color: Color(0xFF334155))),

                                    const SizedBox(height: 6),

                                    DropdownButtonFormField<String>(

                                      initialValue: _simperKimper,

                                      isExpanded: true,

                                      decoration: InputDecoration(

                                        prefixIcon: const Icon(

                                            Icons.credit_card_rounded,

                                            color: Color(0xFF0284C7),

                                            size: 20),

                                        filled: true,

                                        fillColor: Colors.white,

                                        contentPadding:

                                            const EdgeInsets.symmetric(

                                                horizontal: 10, vertical: 12),

                                        border: OutlineInputBorder(

                                            borderRadius:

                                                BorderRadius.circular(10),

                                            borderSide: BorderSide(

                                                color: Colors.grey.shade300)),

                                        enabledBorder: OutlineInputBorder(

                                            borderRadius:

                                                BorderRadius.circular(10),

                                            borderSide: BorderSide(

                                                color: Colors.grey.shade300)),

                                      ),

                                      style: const TextStyle(

                                          fontSize: 13, color: Colors.black87),

                                      items: const [

                                        DropdownMenuItem(

                                            value: 'YA',

                                            child: Text('YA',

                                                style: TextStyle(

                                                    fontWeight: FontWeight.bold,

                                                    color: Colors.green))),

                                        DropdownMenuItem(

                                            value: 'TIDAK',

                                            child: Text('TIDAK',

                                                style: TextStyle(

                                                    fontWeight: FontWeight.bold,

                                                    color: Colors.red))),

                                      ],

                                      onChanged: (val) {

                                        if (val != null)

                                          setState(() => _simperKimper = val);

                                      },

                                    ),

                                  ],

                                ),

                              ),

                            ],

                          ),



                          // Commissioning Status Banner
                          if (_noLambungCtrl.text.isNotEmpty && _commissioningRemainingDays != null && _commissioningExpired != null && _commissioningExpired != '-' && _commissioningExpired != 'null') ...[
                            const SizedBox(height: 12),
                            Builder(
                              builder: (context) {
                                final days = _commissioningRemainingDays!;
                                final isExpired = days < 0;
                                final isCritical = days >= 0 && days <= 14;
                                final isWarning = days > 14 && days <= 30;

                                final Color cardBg = isExpired
                                    ? const Color(0xFFFEF2F2)
                                    : (isCritical
                                        ? const Color(0xFFFFF7ED)
                                        : (isWarning ? const Color(0xFFFEFCE8) : const Color(0xFFF0FDF4)));
                                final Color borderColor = isExpired
                                    ? const Color(0xFFFCA5A5)
                                    : (isCritical
                                        ? const Color(0xFFFDBA74)
                                        : (isWarning ? const Color(0xFFFDE047) : const Color(0xFF86EFAC)));
                                final Color textColor = isExpired
                                    ? const Color(0xFF991B1B)
                                    : (isCritical
                                        ? const Color(0xFF9A3412)
                                        : (isWarning ? const Color(0xFF854D0E) : const Color(0xFF166534)));
                                final Color iconColor = isExpired
                                    ? const Color(0xFFDC2626)
                                    : (isCritical
                                        ? const Color(0xFFEA580C)
                                        : (isWarning ? const Color(0xFFCA8A04) : const Color(0xFF16A34A)));

                                final String statusTitle = isExpired
                                    ? 'Masa Komisioning Telah HABIS'
                                    : (isCritical
                                        ? 'Masa Komisioning Kritis: Kurang $days Hari Lagi!'
                                        : (isWarning ? 'Masa Komisioning: Kurang $days Hari Lagi' : 'Komisioning Aktif: Kurang $days Hari'));

                                final String subtitle = isExpired
                                    ? 'Expired sejak ${_formatCommDate(_commissioningExpired)} (${days.abs()} hari lalu)'
                                    : 'Berlaku s/d ${_formatCommDate(_commissioningExpired)}${_commissioningNo != null && _commissioningNo!.isNotEmpty ? ' • No: $_commissioningNo' : ''}';

                                return Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: cardBg,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: borderColor, width: 1.2),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        isExpired
                                            ? Icons.warning_amber_rounded
                                            : (isCritical ? Icons.schedule_rounded : Icons.verified_rounded),
                                        color: iconColor,
                                        size: 24,
                                      ),
                                      const SizedBox(width: 10),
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
                          ],

                          const SizedBox(height: 16),

                          // Switch Kendaraan Listrik (Electric Vehicle / EV)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              color: _isElectric ? const Color(0xFFF0FDF4) : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _isElectric ? const Color(0xFF86EFAC) : const Color(0xFFE2E8F0),
                                width: 1.2,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(7),
                                  decoration: BoxDecoration(
                                    color: _isElectric ? const Color(0xFFDCFCE7) : const Color(0xFFE2E8F0),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.electric_bolt_rounded,
                                    color: _isElectric ? const Color(0xFF16A34A) : const Color(0xFF64748B),
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          const Text(
                                            'Kendaraan Listrik (EV)',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF1E293B),
                                            ),
                                          ),
                                          if (_isElectric) ...[
                                            const SizedBox(width: 6),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFDCFCE7),
                                                borderRadius: BorderRadius.circular(4),
                                                border: Border.all(color: const Color(0xFF86EFAC)),
                                              ),
                                              child: const Text(
                                                'AKTIF',
                                                style: TextStyle(
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFF15803D),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        _isElectric
                                            ? 'Menambahkan 6 item pemeriksaan khusus sistem baterai & high voltage'
                                            : 'Aktifkan jika unit menggunakan tenaga baterai / listrik',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          color: _isElectric ? const Color(0xFF166534) : const Color(0xFF64748B),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Switch(
                                  value: _isElectric,
                                  activeTrackColor: const Color(0xFF86EFAC),
                                  activeThumbColor: const Color(0xFF16A34A),
                                  onChanged: (val) {
                                    setState(() {
                                      _isElectric = val;
                                    });
                                  },
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 16),

                          // Foto Speedometer (Mandatory)
                          _buildSpeedometerUploadCard(),

                        ],

                      ),



                      const SizedBox(height: 20),



                      // Section 3: Checklist Kondisi Unit & Quick Actions

                      _buildChecklistHeader(),



                      const SizedBox(height: 12),



                      // Golongan A Accordion

                      _buildGroupAccordion(

                        title: 'GOLONGAN A (Kritis - 16 Item)',

                        badgeText: 'KRITIS',

                        badgeColor: const Color(0xFFE11D48),

                        bgColor: const Color(0xFFFFF1F2),

                        isExpanded: _isGolAExpanded,

                        onToggle: () =>

                            setState(() => _isGolAExpanded = !_isGolAExpanded),

                        items: _golAItems,

                      ),



                      const SizedBox(height: 12),



                      // Golongan B Accordion

                      _buildGroupAccordion(

                        title: 'GOLONGAN B (Penting - 10 Item)',

                        badgeText: 'PENTING',

                        badgeColor: const Color(0xFFD97706),

                        bgColor: const Color(0xFFFFFBEB),

                        isExpanded: _isGolBExpanded,

                        onToggle: () =>

                            setState(() => _isGolBExpanded = !_isGolBExpanded),

                        items: _golBItems,

                      ),



                      const SizedBox(height: 12),



                      // Golongan C Accordion

                      _buildGroupAccordion(

                        title: 'GOLONGAN C (Umum - 11 Item)',

                        badgeText: 'UMUM',

                        badgeColor: const Color(0xFF0284C7),

                        bgColor: const Color(0xFFF0F9FF),

                        isExpanded: _isGolCExpanded,

                        onToggle: () =>

                            setState(() => _isGolCExpanded = !_isGolCExpanded),

                        items: _golCItems,
                      ),

                      // Golongan EV Accordion (Khusus Kendaraan Listrik)
                      if (_isElectric) ...[
                        const SizedBox(height: 12),
                        _buildGroupAccordion(
                          title: 'KENDARAAN LISTRIK / EV (6 Item)',
                          badgeText: 'EV SPECIAL',
                          badgeColor: const Color(0xFF0D9488),
                          bgColor: const Color(0xFFF0FDFA),
                          isExpanded: _isGolEVExpanded,
                          onToggle: () =>
                              setState(() => _isGolEVExpanded = !_isGolEVExpanded),
                          items: _golEVItems,
                        ),
                      ],

                      const SizedBox(height: 14),
                      _buildCatatanMasukanCard(),

                      const SizedBox(height: 24),

                    ],

                  ),

                ),

              ],

            ),

          ),



          // Bottom Bar Submit Button

          Positioned(

            left: 0,

            right: 0,

            bottom: 0,

            child: Container(

              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),

              decoration: BoxDecoration(

                color: Colors.white,

                boxShadow: [

                  BoxShadow(

                    color: Colors.black.withValues(alpha: 0.08),

                    blurRadius: 10,

                    offset: const Offset(0, -4),

                  ),

                ],

              ),

              child: SafeArea(

                top: false,

                child: buttonApp(

                  label: _isSubmitting

                      ? 'MENYIMPAN LAPORAN...'

                      : 'KIRIM LAPORAN P2H',

                  bgColor: const Color(0xFF0284C7),

                  onPressed: _isSubmitting ? null : _submitP2H,

                ),

              ),

            ),

          ),

        ],

      ),

    );

  }



  // --- Sub-Widgets ---



  Widget _buildHeaderBanner(bool isOnline) {

    return Container(

      margin: const EdgeInsets.only(bottom: 16),

      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),

      decoration: const BoxDecoration(

        gradient: LinearGradient(

          colors: [Color(0xFF0284C7), Color(0xFF38BDF8)],

          begin: Alignment.topLeft,

          end: Alignment.bottomRight,

        ),

        borderRadius: BorderRadius.only(

          bottomLeft: Radius.circular(24),

          bottomRight: Radius.circular(24),

        ),

      ),

      child: Column(

        children: [

          Row(

            mainAxisAlignment: MainAxisAlignment.spaceBetween,

            children: [

              Container(

                padding:

                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),

                decoration: BoxDecoration(

                  color: isOnline

                      ? Colors.white.withValues(alpha: 0.25)

                      : Colors.orange.withValues(alpha: 0.35),

                  borderRadius: BorderRadius.circular(20),

                  border:

                      Border.all(color: Colors.white.withValues(alpha: 0.4)),

                ),

                child: Row(

                  mainAxisSize: MainAxisSize.min,

                  children: [

                    Icon(

                      isOnline

                          ? Icons.cloud_done_rounded

                          : Icons.cloud_off_rounded,

                      size: 14,

                      color: Colors.white,

                    ),

                    const SizedBox(width: 6),

                    Text(

                      isOnline ? 'Online Sync' : 'Mode Offline Siap',

                      style: const TextStyle(

                          color: Colors.white,

                          fontSize: 11,

                          fontWeight: FontWeight.bold),

                    ),

                  ],

                ),

              ),

              const Icon(Icons.verified_user_rounded,

                  color: Colors.white70, size: 20),

            ],

          ),

          const SizedBox(height: 12),

          const Icon(Icons.local_shipping_rounded,

              color: Colors.white, size: 38),

          const SizedBox(height: 6),

          const Text(

            'P2H - PEMERIKSAAN KENDARAAN',

            textAlign: TextAlign.center,

            style: TextStyle(

              fontSize: 16,

              fontWeight: FontWeight.w800,

              color: Colors.white,

              letterSpacing: 0.5,

            ),

          ),

          const SizedBox(height: 4),

          Text(

            'Pemeriksaan kondisi unit dan kelayakan operasional harian sebelum bekerja.',

            textAlign: TextAlign.center,

            style: TextStyle(

              fontSize: 11.5,

              color: Colors.white.withValues(alpha: 0.9),

              fontWeight: FontWeight.w400,

            ),

          ),

        ],

      ),

    );

  }



  Widget _buildCard({

    required String title,

    required IconData icon,

    required Color accentColor,

    required List<Widget> children,

  }) {

    return Container(

      padding: const EdgeInsets.all(16),

      decoration: BoxDecoration(

        color: Colors.white,

        borderRadius: BorderRadius.circular(16),

        border: Border.all(color: Colors.grey.shade200),

        boxShadow: [

          BoxShadow(

            color: Colors.black.withValues(alpha: 0.03),

            blurRadius: 10,

            offset: const Offset(0, 2),

          ),

        ],

      ),

      child: Column(

        crossAxisAlignment: CrossAxisAlignment.stretch,

        children: [

          Row(

            children: [

              Container(

                padding: const EdgeInsets.all(6),

                decoration: BoxDecoration(

                  color: accentColor.withValues(alpha: 0.1),

                  borderRadius: BorderRadius.circular(8),

                ),

                child: Icon(icon, color: accentColor, size: 18),

              ),

              const SizedBox(width: 10),

              Text(

                title,

                style: const TextStyle(

                  fontSize: 13,

                  fontWeight: FontWeight.w700,

                  color: Color(0xFF1E293B),

                  letterSpacing: 0.3,

                ),

              ),

            ],

          ),

          const Divider(height: 20, thickness: 0.8),

          ...children,

        ],

      ),

    );

  }



  Widget _buildReadOnlyField(

      {required String label, required String value, required IconData icon}) {

    return Column(

      crossAxisAlignment: CrossAxisAlignment.start,

      children: [

        Text(label,

            style: const TextStyle(

                fontSize: 12,

                fontWeight: FontWeight.w600,

                color: Color(0xFF64748B))),

        const SizedBox(height: 4),

        Container(

          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),

          decoration: BoxDecoration(

            color: const Color(0xFFF1F5F9),

            borderRadius: BorderRadius.circular(10),

            border: Border.all(color: Colors.grey.shade300),

          ),

          child: Row(

            children: [

              Icon(icon, size: 16, color: Colors.grey.shade600),

              const SizedBox(width: 8),

              Expanded(

                child: Text(

                  value,

                  style: const TextStyle(

                      fontSize: 12,

                      fontWeight: FontWeight.w600,

                      color: Color(0xFF334155)),

                  overflow: TextOverflow.ellipsis,

                ),

              ),

            ],

          ),

        ),

      ],

    );

  }



  Widget _buildDatePicker(BuildContext context) {
    return ModernDateSelectorTile(
      label: 'Tanggal Pemeriksaan P2H',
      badgeText: 'Maks. H-3',
      date: _tanggal,
      accentColor: const Color(0xFF0284C7),
      onTap: () async {
        final picked = await AppDateTimePicker.showDatePickerDialog(
          context: context,
          initialDate: _tanggal,
          restrict3DaysBack: true,
          helpText: 'PILIH TANGGAL PEMERIKSAAN P2H',
        );
        if (picked != null) setState(() => _tanggal = picked);
      },
    );
  }

  Widget _buildTimePicker(BuildContext context) {
    final hh = _waktu.hour.toString().padLeft(2, '0');
    final mm = _waktu.minute.toString().padLeft(2, '0');
    return ModernTimeSelectorTile(
      label: 'Waktu Pemeriksaan',
      timeText: '$hh:$mm',
      zoneSuffix: 'WITA',
      accentColor: const Color(0xFF0284C7),
      onTap: () async {
        final picked = await AppDateTimePicker.showTimePickerDialog(
          context: context,
          initialTime: _waktu,
        );
        if (picked != null) setState(() => _waktu = picked);
      },
    );
  }

  Widget _buildSpeedometerUploadCard() {

    return Column(

      crossAxisAlignment: CrossAxisAlignment.start,

      children: [

        Row(

          mainAxisAlignment: MainAxisAlignment.spaceBetween,

          children: [

            const Text(

              'Foto Speedometer *',

              style: TextStyle(

                  fontSize: 13,

                  fontWeight: FontWeight.w600,

                  color: Color(0xFF334155)),

            ),

            if (_fotoSpeedometer != null)

              GestureDetector(

                onTap: () => setState(() => _fotoSpeedometer = null),

                child: const Text('Hapus',

                    style: TextStyle(

                        color: Colors.red,

                        fontSize: 11,

                        fontWeight: FontWeight.bold)),

              ),

          ],

        ),

        const SizedBox(height: 6),

        if (_fotoSpeedometer == null)

          Container(

            padding: const EdgeInsets.all(16),

            decoration: BoxDecoration(

              color: const Color(0xFFF8FAFC),

              borderRadius: BorderRadius.circular(12),

              border: Border.all(

                  color: const Color(0xFF0284C7).withValues(alpha: 0.4),

                  style: BorderStyle.solid),

            ),

            child: Column(

              children: [

                const Icon(Icons.speed_rounded,

                    color: Color(0xFF0284C7), size: 36),

                const SizedBox(height: 8),

                const Text(

                  'Unggah Foto Speedometer Terbaru',

                  style: TextStyle(

                      fontSize: 12,

                      fontWeight: FontWeight.bold,

                      color: Color(0xFF1E293B)),

                ),

                const SizedBox(height: 4),

                const Text(

                  'Wajib melampirkan foto angka odometer / speedometer yang jelas.',

                  textAlign: TextAlign.center,

                  style: TextStyle(fontSize: 11, color: Colors.grey),

                ),

                const SizedBox(height: 12),

                Row(

                  mainAxisAlignment: MainAxisAlignment.center,

                  children: [

                    ElevatedButton.icon(

                      style: ElevatedButton.styleFrom(

                        backgroundColor: const Color(0xFF0284C7),

                        foregroundColor: Colors.white,

                        padding: const EdgeInsets.symmetric(

                            horizontal: 14, vertical: 8),

                        shape: RoundedRectangleBorder(

                            borderRadius: BorderRadius.circular(8)),

                      ),

                      icon: const Icon(Icons.camera_alt_rounded, size: 16),

                      label:

                          const Text('Kamera', style: TextStyle(fontSize: 12)),

                      onPressed: () => _pickSpeedoImage(ImageSource.camera),

                    ),

                    const SizedBox(width: 10),

                    OutlinedButton.icon(

                      style: OutlinedButton.styleFrom(

                        foregroundColor: const Color(0xFF0284C7),

                        side: const BorderSide(color: Color(0xFF0284C7)),

                        padding: const EdgeInsets.symmetric(

                            horizontal: 14, vertical: 8),

                        shape: RoundedRectangleBorder(

                            borderRadius: BorderRadius.circular(8)),

                      ),

                      icon: const Icon(Icons.photo_library_rounded, size: 16),

                      label:

                          const Text('Galeri', style: TextStyle(fontSize: 12)),

                      onPressed: () => _pickSpeedoImage(ImageSource.gallery),

                    ),

                  ],

                ),

              ],

            ),

          )

        else

          Container(

            padding: const EdgeInsets.all(8),

            decoration: BoxDecoration(

              color: Colors.white,

              borderRadius: BorderRadius.circular(12),

              border: Border.all(color: Colors.green.shade400, width: 1.5),

            ),

            child: Column(

              children: [

                ClipRRect(

                  borderRadius: BorderRadius.circular(8),

                  child: Image.file(

                    _fotoSpeedometer!,

                    height: 140,

                    width: double.infinity,

                    fit: BoxFit.cover,

                  ),

                ),

                const SizedBox(height: 8),

                Row(

                  mainAxisAlignment: MainAxisAlignment.spaceBetween,

                  children: [

                    const Row(

                      children: [

                        Icon(Icons.check_circle_rounded,

                            color: Colors.green, size: 16),

                        SizedBox(width: 6),

                        Text('Foto terpasang',

                            style: TextStyle(

                                fontSize: 11,

                                fontWeight: FontWeight.bold,

                                color: Colors.green)),

                      ],

                    ),

                    TextButton.icon(

                      icon: const Icon(Icons.replay_rounded,

                          size: 14, color: Color(0xFF0284C7)),

                      label: const Text('Ganti',

                          style: TextStyle(

                              fontSize: 11, color: Color(0xFF0284C7))),

                      onPressed: () => _pickSpeedoImage(ImageSource.camera),

                    ),

                  ],

                ),

              ],

            ),

          ),

      ],

    );

  }



  Widget _buildChecklistHeader() {

    return Row(

      mainAxisAlignment: MainAxisAlignment.spaceBetween,

      children: [

        const Text(

          'CHECKLIST KONDISI UNIT',

          style: TextStyle(

            fontSize: 14,

            fontWeight: FontWeight.w800,

            color: Color(0xFF1E293B),

            letterSpacing: 0.3,

          ),

        ),

        Row(

          children: [

            InkWell(

              onTap: () => _autoFillAll('GOOD'),

              child: Container(

                padding:

                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),

                decoration: BoxDecoration(

                  gradient: const LinearGradient(

                      colors: [Color(0xFF10B981), Color(0xFF059669)]),

                  borderRadius: BorderRadius.circular(16),

                  boxShadow: [

                    BoxShadow(

                        color: const Color(0xFF10B981).withValues(alpha: 0.3),

                        blurRadius: 4,

                        offset: const Offset(0, 2)),

                  ],

                ),

                child: const Row(

                  mainAxisSize: MainAxisSize.min,

                  children: [

                    Icon(Icons.done_all_rounded, color: Colors.white, size: 14),

                    SizedBox(width: 4),

                    Text('Semua BAIK',

                        style: TextStyle(

                            color: Colors.white,

                            fontSize: 11,

                            fontWeight: FontWeight.bold)),

                  ],

                ),

              ),

            ),

            const SizedBox(width: 8),

            InkWell(

              onTap: () => _autoFillAll('NOT_GOOD'),

              child: Container(

                padding:

                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),

                decoration: BoxDecoration(

                  gradient: const LinearGradient(

                      colors: [Color(0xFFF43F5E), Color(0xFFE11D48)]),

                  borderRadius: BorderRadius.circular(16),

                  boxShadow: [

                    BoxShadow(

                        color: const Color(0xFFF43F5E).withValues(alpha: 0.3),

                        blurRadius: 4,

                        offset: const Offset(0, 2)),

                  ],

                ),

                child: const Row(

                  mainAxisSize: MainAxisSize.min,

                  children: [

                    Icon(Icons.close_rounded, color: Colors.white, size: 14),

                    SizedBox(width: 4),

                    Text('Semua RUSAK',

                        style: TextStyle(

                            color: Colors.white,

                            fontSize: 11,

                            fontWeight: FontWeight.bold)),

                  ],

                ),

              ),

            ),

          ],

        ),

      ],

    );

  }



  Widget _buildGroupAccordion({

    required String title,

    required String badgeText,

    required Color badgeColor,

    required Color bgColor,

    required bool isExpanded,

    required VoidCallback onToggle,

    required List<P2HChecklistItem> items,

  }) {

    final badCount = items.where((x) => x.status == 'NOT_GOOD').length;



    return Container(

      decoration: BoxDecoration(

        color: Colors.white,

        borderRadius: BorderRadius.circular(14),

        border: Border.all(

            color: isExpanded

                ? badgeColor.withValues(alpha: 0.5)

                : Colors.grey.shade200),

        boxShadow: [

          BoxShadow(

            color: Colors.black.withValues(alpha: 0.03),

            blurRadius: 6,

            offset: const Offset(0, 2),

          ),

        ],

      ),

      child: Column(

        children: [

          // Header

          InkWell(

            onTap: onToggle,

            borderRadius: BorderRadius.circular(14),

            child: Container(

              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),

              decoration: BoxDecoration(

                color: bgColor,

                borderRadius: isExpanded

                    ? const BorderRadius.only(

                        topLeft: Radius.circular(14),

                        topRight: Radius.circular(14))

                    : BorderRadius.circular(14),

              ),

              child: Row(

                children: [

                  Container(

                    padding:

                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),

                    decoration: BoxDecoration(

                      color: badgeColor,

                      borderRadius: BorderRadius.circular(6),

                    ),

                    child: Text(

                      badgeText,

                      style: const TextStyle(

                          color: Colors.white,

                          fontSize: 10,

                          fontWeight: FontWeight.bold),

                    ),

                  ),

                  const SizedBox(width: 10),

                  Expanded(

                    child: Text(

                      title,

                      style: const TextStyle(

                          fontWeight: FontWeight.bold,

                          fontSize: 13,

                          color: Color(0xFF1E293B)),

                    ),

                  ),

                  if (badCount > 0)

                    Container(

                      margin: const EdgeInsets.only(right: 6),

                      padding: const EdgeInsets.symmetric(

                          horizontal: 6, vertical: 2),

                      decoration: BoxDecoration(

                        color: Colors.red,

                        borderRadius: BorderRadius.circular(10),

                      ),

                      child: Text(

                        '$badCount Rusak',

                        style: const TextStyle(

                            color: Colors.white,

                            fontSize: 10,

                            fontWeight: FontWeight.bold),

                      ),

                    ),

                  Icon(

                    isExpanded

                        ? Icons.expand_less_rounded

                        : Icons.expand_more_rounded,

                    color: Colors.grey.shade700,

                  ),

                ],

              ),

            ),

          ),



          // Items

          if (isExpanded)

            ListView.separated(

              physics: const NeverScrollableScrollPhysics(),

              shrinkWrap: true,

              padding: const EdgeInsets.all(12),

              itemCount: items.length,

              separatorBuilder: (_, __) => const Divider(height: 16),

              itemBuilder: (ctx, i) {

                final item = items[i];

                return _buildChecklistItem(item, i);

              },

            ),

        ],

      ),

    );

  }



  Widget _buildChecklistItem(P2HChecklistItem item, int index) {

    final isGood = item.status == 'GOOD';



    return Column(

      crossAxisAlignment: CrossAxisAlignment.stretch,

      children: [

        Row(

          crossAxisAlignment: CrossAxisAlignment.start,

          children: [

            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${index + 1}. ${item.name}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF1E293B),
                      ),
                    ),
                    if ((item.name.toLowerCase().contains('komisioning') ||
                            item.name.toLowerCase().contains('commissioning')) &&
                        _commissioningRemainingDays != null &&
                        _commissioningExpired != null &&
                        _commissioningExpired != '-' &&
                        _commissioningExpired != 'null') ...[
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: _commissioningRemainingDays! < 0
                              ? const Color(0xFFFEE2E2)
                              : (_commissioningRemainingDays! <= 14
                                  ? const Color(0xFFFEF3C7)
                                  : const Color(0xFFDCFCE7)),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: _commissioningRemainingDays! < 0
                                ? const Color(0xFFEF4444)
                                : (_commissioningRemainingDays! <= 14
                                    ? const Color(0xFFF59E0B)
                                    : const Color(0xFF22C55E)),
                          ),
                        ),
                        child: Text(
                          _commissioningRemainingDays! < 0
                              ? 'Masa Komisioning Telah HABIS (Lewat ${_commissioningRemainingDays!.abs()} hari lalu - s/d ${_formatCommDate(_commissioningExpired)})'
                              : 'Masa Komisioning: Kurang $_commissioningRemainingDays Hari Lagi (s/d ${_formatCommDate(_commissioningExpired)})',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: _commissioningRemainingDays! < 0
                                ? const Color(0xFFB91C1C)
                                : (_commissioningRemainingDays! <= 14
                                    ? const Color(0xFFB45309)
                                    : const Color(0xFF15803D)),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            const SizedBox(width: 8),



            // Toggle BAIK / RUSAK

            Row(

              mainAxisSize: MainAxisSize.min,

              children: [

                InkWell(

                  onTap: () {

                    setState(() {

                      item.status = 'GOOD';

                    });

                  },

                  child: Container(

                    padding:

                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),

                    decoration: BoxDecoration(

                      color: isGood

                          ? const Color(0xFF10B981)

                          : Colors.grey.shade100,

                      borderRadius: const BorderRadius.only(

                        topLeft: Radius.circular(8),

                        bottomLeft: Radius.circular(8),

                      ),

                      border: Border.all(

                        color: isGood

                            ? const Color(0xFF10B981)

                            : Colors.grey.shade300,

                      ),

                    ),

                    child: Text(

                      'BAIK',

                      style: TextStyle(

                        fontSize: 11,

                        fontWeight: FontWeight.bold,

                        color: isGood ? Colors.white : Colors.grey.shade600,

                      ),

                    ),

                  ),

                ),

                InkWell(

                  onTap: () {

                    setState(() {

                      item.status = 'NOT_GOOD';

                    });

                  },

                  child: Container(

                    padding:

                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),

                    decoration: BoxDecoration(

                      color: !isGood

                          ? const Color(0xFFE11D48)

                          : Colors.grey.shade100,

                      borderRadius: const BorderRadius.only(

                        topRight: Radius.circular(8),

                        bottomRight: Radius.circular(8),

                      ),

                      border: Border.all(

                        color: !isGood

                            ? const Color(0xFFE11D48)

                            : Colors.grey.shade300,

                      ),

                    ),

                    child: Text(

                      'RUSAK',

                      style: TextStyle(

                        fontSize: 11,

                        fontWeight: FontWeight.bold,

                        color: !isGood ? Colors.white : Colors.grey.shade600,

                      ),

                    ),

                  ),

                ),

              ],

            ),

          ],

        ),



        // Defect Photo Upload if NOT_GOOD

        if (!isGood) ...[

          const SizedBox(height: 10),

          Container(

            padding: const EdgeInsets.all(10),

            decoration: BoxDecoration(

              color: const Color(0xFFFFF1F2),

              borderRadius: BorderRadius.circular(10),

              border: Border.all(color: const Color(0xFFFDA4AF)),

            ),

            child: Column(

              crossAxisAlignment: CrossAxisAlignment.start,

              children: [

                Row(

                  mainAxisAlignment: MainAxisAlignment.spaceBetween,

                  children: [

                    const Row(

                      children: [

                        Icon(Icons.camera_alt_rounded,

                            color: Color(0xFFE11D48), size: 14),

                        SizedBox(width: 4),

                        Text(

                          'Foto Kerusakan (Wajib)',

                          style: TextStyle(

                              fontSize: 11,

                              fontWeight: FontWeight.bold,

                              color: Color(0xFFE11D48)),

                        ),

                      ],

                    ),

                    if (item.localPhotoPath != null)

                      GestureDetector(

                        onTap: () => setState(() => item.localPhotoPath = null),

                        child: const Text('Hapus',

                            style: TextStyle(

                                color: Colors.red,

                                fontSize: 10,

                                fontWeight: FontWeight.bold)),

                      ),

                  ],

                ),

                const SizedBox(height: 8),

                if (item.localPhotoPath == null)

                  Row(

                    children: [

                      ElevatedButton.icon(

                        style: ElevatedButton.styleFrom(

                          backgroundColor: const Color(0xFFE11D48),

                          foregroundColor: Colors.white,

                          padding: const EdgeInsets.symmetric(

                              horizontal: 10, vertical: 6),

                          shape: RoundedRectangleBorder(

                              borderRadius: BorderRadius.circular(6)),

                        ),

                        icon: const Icon(Icons.camera_alt_rounded, size: 14),

                        label: const Text('Kamera',

                            style: TextStyle(fontSize: 11)),

                        onPressed: () =>

                            _pickDefectImage(item, ImageSource.camera),

                      ),

                      const SizedBox(width: 8),

                      OutlinedButton.icon(

                        style: OutlinedButton.styleFrom(

                          foregroundColor: const Color(0xFFE11D48),

                          side: const BorderSide(color: Color(0xFFE11D48)),

                          padding: const EdgeInsets.symmetric(

                              horizontal: 10, vertical: 6),

                          shape: RoundedRectangleBorder(

                              borderRadius: BorderRadius.circular(6)),

                        ),

                        icon: const Icon(Icons.photo_library_rounded, size: 14),

                        label: const Text('Galeri',

                            style: TextStyle(fontSize: 11)),

                        onPressed: () =>

                            _pickDefectImage(item, ImageSource.gallery),

                      ),

                    ],

                  )

                else

                  Row(

                    children: [

                      ClipRRect(

                        borderRadius: BorderRadius.circular(6),

                        child: Image.file(

                          File(item.localPhotoPath!),

                          height: 60,

                          width: 80,

                          fit: BoxFit.cover,

                        ),

                      ),

                      const SizedBox(width: 10),

                      const Expanded(

                        child: Row(

                          children: [

                            Icon(Icons.check_circle_rounded,

                                color: Colors.green, size: 16),

                            SizedBox(width: 4),

                            Text('Foto terlampir',

                                style: TextStyle(

                                    fontSize: 11,

                                    fontWeight: FontWeight.bold,

                                    color: Colors.green)),

                          ],

                        ),

                      ),

                      TextButton(

                        onPressed: () =>

                            _pickDefectImage(item, ImageSource.camera),

                        child: const Text('Ganti',

                            style: TextStyle(

                                fontSize: 11, color: Color(0xFF0284C7))),

                      ),

                    ],

                  ),

              ],

            ),

          ),

        ],

      ],

    );

  }

  Widget _buildCatatanMasukanCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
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
                  color: const Color(0xFFE0F2FE),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.edit_note_rounded,
                  color: Color(0xFF0284C7),
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Catatan & Masukan',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'OPSIONAL',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF64748B),
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _catatanCtrl,
            maxLines: 3,
            minLines: 2,
            textInputAction: TextInputAction.newline,
            style: const TextStyle(
              fontSize: 13,
              color: Color(0xFF0F172A),
              height: 1.4,
            ),
            decoration: InputDecoration(
              hintText:
                  'Tulis catatan tambahan, kondisi unit, atau masukan perbaikan...',
              hintStyle: const TextStyle(
                fontSize: 12,
                color: Color(0xFF94A3B8),
              ),
              filled: true,
              fillColor: const Color(0xFFF8FAFC),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
                borderSide:
                    const BorderSide(color: Color(0xFF0284C7), width: 1.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

}

