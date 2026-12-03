import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../services/seaway_service.dart';

class SeaWayPage extends StatefulWidget {
  const SeaWayPage({super.key});

  @override
  State<SeaWayPage> createState() => _SeaWayPageState();
}

class _SeaWayPageState extends State<SeaWayPage> {
  static const Color _navy = Color(0xFF0F172A);
  static const Color _sky = Color(0xFF0284C7);
  static const Color _emerald = Color(0xFF059669);

  final SeaWayService _service = SeaWayService();
  late final WebViewController _mapCtrl;
  bool _mapReady = false;
  Timer? _autoRefreshTimer;

  bool _isLoading = true;
  String? _errorMsg;
  SeaWayVesselsResponse? _vesselsData;

  String _statusFilter = 'Semua'; // Semua | Aktif | Non-Aktif
  SeaWayVessel? _selectedVessel;
  bool _showHistory = true;
  bool _isLoadingTrack = false;
  SeaWayTrackResponse? _trackData;
  List<Map<String, dynamic>>? _allTracksData;

  @override
  void initState() {
    super.initState();
    _mapCtrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0B192C))
      ..addJavaScriptChannel(
        'SeaWayBridge',
        onMessageReceived: (msg) {
          final id = int.tryParse(msg.message);
          if (id != null && _vesselsData != null) {
            final match = _vesselsData!.vessels.where((v) => v.unitId == id);
            if (match.isNotEmpty) {
              _selectVessel(match.first);
            }
          }
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            _mapReady = true;
            _pushVesselsToMap();
          },
        ),
      )
      ..loadHtmlString(_buildLeafletHtml());

    _loadVessels();
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      if (mounted) _loadVessels(silent: true);
    });
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadVessels({bool silent = false, bool forceRefresh = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _errorMsg = null;
      });
    }
    try {
      final res = await _service.getVessels(refresh: forceRefresh);
      if (!mounted) return;
      setState(() {
        _vesselsData = res;
        _isLoading = false;
        _errorMsg = null;
        if (_selectedVessel != null) {
          final updated = res.vessels.where((v) => v.unitId == _selectedVessel!.unitId);
          if (updated.isNotEmpty) _selectedVessel = updated.first;
        }
      });
      _pushVesselsToMap();
      if (_selectedVessel != null && !silent && _showHistory) {
        _loadTrackForVessel(_selectedVessel!.unitId, forceRefresh: forceRefresh);
      } else if (_selectedVessel == null && !silent && _showHistory) {
        _loadAllTracks(forceRefresh: forceRefresh);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        if (!silent || _vesselsData == null) {
          _errorMsg = e.toString().replaceFirst('Exception: ', '');
        }
      });
    }
  }

  Future<void> _selectVessel(SeaWayVessel? vessel) async {
    setState(() {
      _selectedVessel = vessel;
      _trackData = null;
    });
    if (vessel == null) {
      if (_mapReady) {
        _mapCtrl.runJavaScript('clearTrackAndFitAll();');
      }
      if (_showHistory) {
        await _loadAllTracks();
      }
      return;
    }
    if (_showHistory) {
      await _loadTrackForVessel(vessel.unitId);
    } else if (_mapReady) {
      _mapCtrl.runJavaScript('focusVesselOnly(${vessel.unitId});');
    }
  }

  Future<void> _toggleHistory(bool val) async {
    setState(() => _showHistory = val);
    if (!_mapReady) return;
    if (!val) {
      _mapCtrl.runJavaScript('clearTrackOnly();');
      return;
    }
    if (_selectedVessel != null) {
      if (_trackData != null && _trackData!.unitId == _selectedVessel!.unitId) {
        final ptsJson = jsonEncode(
          _trackData!.points
              .map((p) => {
                    'lat': p.latitude,
                    'lon': p.longitude,
                    'spd': p.speedKnots,
                    'time': _formatDateTime(p.recordedAt),
                  })
              .toList(),
        );
        _mapCtrl.runJavaScript('showVesselTrack(${_selectedVessel!.unitId}, $ptsJson);');
      } else {
        await _loadTrackForVessel(_selectedVessel!.unitId);
      }
    } else {
      await _loadAllTracks();
    }
  }

  Future<void> _loadAllTracks({bool forceRefresh = false}) async {
    if (!forceRefresh && _allTracksData != null) {
      if (_mapReady) {
        final allowedIds = _filteredVessels.map((v) => v.unitId).toSet();
        final filtered = _allTracksData!.where((t) => allowedIds.contains(t['unitId'])).toList();
        _mapCtrl.runJavaScript('showAllTracks(${jsonEncode(filtered)});');
      }
      return;
    }
    setState(() => _isLoadingTrack = true);
    try {
      final tracks = await _service.getAllTracks(hours: 24, refresh: forceRefresh);
      if (!mounted) return;
      setState(() {
        _allTracksData = tracks;
        _isLoadingTrack = false;
      });
      if (_mapReady && _selectedVessel == null && _showHistory) {
        final allowedIds = _filteredVessels.map((v) => v.unitId).toSet();
        final filtered = tracks.where((t) => allowedIds.contains(t['unitId'])).toList();
        _mapCtrl.runJavaScript('showAllTracks(${jsonEncode(filtered)});');
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingTrack = false);
    }
  }

  Future<void> _loadTrackForVessel(int unitId, {bool forceRefresh = false}) async {
    setState(() => _isLoadingTrack = true);
    try {
      final tr = await _service.getTrack(unitId, hours: 24, refresh: forceRefresh);
      if (!mounted) return;
      setState(() {
        _trackData = tr;
        _isLoadingTrack = false;
      });
      if (_mapReady) {
        final ptsJson = jsonEncode(
          tr.points
              .map((p) => {
                    'lat': p.latitude,
                    'lon': p.longitude,
                    'spd': p.speedKnots,
                    'time': _formatDateTime(p.recordedAt),
                  })
              .toList(),
        );
        _mapCtrl.runJavaScript('showVesselTrack($unitId, $ptsJson);');
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingTrack = false);
    }
  }

  List<SeaWayVessel> get _filteredVessels {
    final all = _vesselsData?.vessels ?? [];
    if (_statusFilter == 'Aktif') return all.where((v) => v.isActive).toList();
    if (_statusFilter == 'Non-Aktif') return all.where((v) => !v.isActive).toList();
    return all;
  }

  void _pushVesselsToMap() {
    if (!_mapReady || _vesselsData == null) return;
    final list = _filteredVessels
        .where((v) => v.latitude != null && v.longitude != null)
        .map((v) => {
              'id': v.unitId,
              'name': v.unitName,
              'lat': v.latitude,
              'lon': v.longitude,
              'spd': v.speedKnots,
              'hdg': v.headingDeg,
              'active': v.isActive,
              'status': v.navStatus,
              'time': _formatDateTime(v.recordedAt),
            })
        .toList();
    final encoded = jsonEncode(list);
    final selectedId = _selectedVessel?.unitId ?? -1;
    _mapCtrl.runJavaScript('renderVessels($encoded, $selectedId);');
  }

  String _formatDateTime(String? iso) {
    if (iso == null || iso.isEmpty) return '-';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return iso;
    return DateFormat('dd MMM yyyy HH:mm').format(dt.toLocal());
  }

  String _compassDir(int deg) {
    const dirs = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    final idx = (((deg % 360) + 360) % 360 / 45.0).round() % 8;
    return dirs[idx];
  }

  Color _vesselColor(SeaWayVessel v) {
    if (!v.isActive) return const Color(0xFFEF4444);
    if (v.speedKnots >= 0.4) return _emerald;
    return _sky;
  }

  @override
  Widget build(BuildContext context) {
    final vessels = _filteredVessels;
    final sum = _vesselsData;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: _navy),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Row(
          children: [
            Image.asset('assets/images/seaway-logo.png', height: 28, fit: BoxFit.contain),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'SEA WAY',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: _navy),
                  ),
                  Text(
                    sum != null
                        ? '${sum.activeCount} Aktif • ${sum.inactiveCount} Non-Aktif'
                        : 'Live AIS & Navigasi Kapal',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: _sky),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (_selectedVessel != null)
            TextButton(
              onPressed: () => _selectVessel(null),
              child: const Text('Semua Kapal', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _sky)),
            ),
          IconButton(
            tooltip: 'Segarkan',
            icon: const Icon(Icons.refresh_rounded, color: _navy),
            onPressed: () => _loadVessels(forceRefresh: true),
          ),
        ],
      ),
      body: Column(
        children: [
          // Filter & Vessel Selector Bar
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Column(
              children: [
                Row(
                  children: [
                    _statusChip('Semua (${sum?.total ?? 0})', 'Semua', _navy),
                    const SizedBox(width: 6),
                    _statusChip('Aktif (${sum?.activeCount ?? 0})', 'Aktif', _emerald),
                    const SizedBox(width: 6),
                    _statusChip('Non-Aktif (${sum?.inactiveCount ?? 0})', 'Non-Aktif', const Color(0xFFEF4444)),
                  ],
                ),
                if (vessels.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: () => _showVesselPickerSheet(vessels),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _selectedVessel != null
                              ? _vesselColor(_selectedVessel!).withValues(alpha: 0.6)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.directions_boat_filled_rounded,
                            size: 18,
                            color: _selectedVessel != null ? _vesselColor(_selectedVessel!) : _navy,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              _selectedVessel != null
                                  ? _selectedVessel!.unitName
                                  : 'Semua Kapal (${vessels.length})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: _navy,
                              ),
                            ),
                          ),
                          if (_selectedVessel != null)
                            Container(
                              margin: const EdgeInsets.only(right: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: _vesselColor(_selectedVessel!).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '${_selectedVessel!.speedKnots.toStringAsFixed(1)} kn',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: _vesselColor(_selectedVessel!),
                                ),
                              ),
                            ),
                          const Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: Color(0xFF64748B)),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Satellite Leaflet Map
          Expanded(
            flex: _selectedVessel != null ? 5 : 6,
            child: Stack(
              children: [
                WebViewWidget(controller: _mapCtrl),
                if (_isLoading && _vesselsData == null)
                  const Center(child: CircularProgressIndicator(color: _sky)),
                if (_errorMsg != null && _vesselsData == null)
                  Center(
                    child: Container(
                      margin: const EdgeInsets.all(20),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_errorMsg!, textAlign: TextAlign.center),
                          const SizedBox(height: 10),
                          ElevatedButton(onPressed: () => _loadVessels(forceRefresh: true), child: const Text('Coba Lagi')),
                        ],
                      ),
                    ),
                  ),
                // Map Legend Overlay
                Positioned(
                  top: 10,
                  left: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.82),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _LegendDot(color: Color(0xFF10B981), label: 'Berlayar'),
                        SizedBox(width: 8),
                        _LegendDot(color: Color(0xFF38BDF8), label: 'Labuh'),
                        SizedBox(width: 8),
                        _LegendDot(color: Color(0xFFEF4444), label: 'Non-Aktif'),
                      ],
                    ),
                  ),
                ),
                // History Checkbox Toggle Overlay
                Positioned(
                  top: 10,
                  right: 10,
                  child: InkWell(
                    onTap: () => _toggleHistory(!_showHistory),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A).withValues(alpha: 0.84),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _showHistory
                              ? const Color(0xFFFACC15).withValues(alpha: 0.75)
                              : Colors.white.withValues(alpha: 0.16),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _showHistory ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                            size: 16,
                            color: _showHistory ? const Color(0xFFFACC15) : Colors.white70,
                          ),
                          const SizedBox(width: 5),
                          const Text(
                            'Histori 24J',
                            style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_isLoadingTrack)
                  Positioned(
                    bottom: 12,
                    left: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 6)],
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: _sky)),
                          SizedBox(width: 6),
                          Text('Memuat track 24 jam...', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // Bottom Panel: Selected Vessel Navigation Detail OR Fleet List
          Expanded(
            flex: _selectedVessel != null ? 5 : 4,
            child: _selectedVessel != null
                ? _buildSelectedVesselDetail(_selectedVessel!)
                : _buildFleetList(vessels),
          ),
        ],
      ),
    );
  }

  void _showVesselPickerSheet(List<SeaWayVessel> vessels) {
    String query = '';
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final filtered = vessels.where((v) {
            if (query.isEmpty) return true;
            return v.unitName.toLowerCase().contains(query.toLowerCase());
          }).toList();
          return DraggableScrollableSheet(
            initialChildSize: 0.62,
            maxChildSize: 0.88,
            minChildSize: 0.4,
            expand: false,
            builder: (_, ctrl) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(color: const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text('Pilih Kapal / Armada', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: _navy)),
                  const SizedBox(height: 10),
                  TextField(
                    onChanged: (val) => setSheetState(() => query = val),
                    decoration: InputDecoration(
                      hintText: 'Cari nama kapal...',
                      hintStyle: const TextStyle(fontSize: 12.5),
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      filled: true,
                      fillColor: const Color(0xFFF8FAFC),
                      contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: ListView(
                      controller: ctrl,
                      children: [
                        ListTile(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          selected: _selectedVessel == null,
                          selectedTileColor: _navy.withValues(alpha: 0.08),
                          leading: const CircleAvatar(
                            backgroundColor: _navy,
                            radius: 18,
                            child: Icon(Icons.layers_rounded, color: Colors.white, size: 18),
                          ),
                          title: Text('Semua Kapal (${vessels.length})', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                          subtitle: const Text('Tampilkan seluruh armada di peta', style: TextStyle(fontSize: 11)),
                          trailing: _selectedVessel == null ? const Icon(Icons.check_circle_rounded, color: _navy) : null,
                          onTap: () {
                            Navigator.of(ctx).pop();
                            _selectVessel(null);
                          },
                        ),
                        const Divider(height: 12),
                        ...filtered.map((v) {
                          final c = _vesselColor(v);
                          final sel = _selectedVessel?.unitId == v.unitId;
                          return ListTile(
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            selected: sel,
                            selectedTileColor: c.withValues(alpha: 0.08),
                            leading: CircleAvatar(
                              backgroundColor: c.withValues(alpha: 0.14),
                              radius: 18,
                              child: Icon(Icons.directions_boat_filled_rounded, color: c, size: 18),
                            ),
                            title: Text(v.unitName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                            subtitle: Text(
                              '${v.speedKnots.toStringAsFixed(1)} kn • ${v.headingDeg}° ${_compassDir(v.headingDeg)} • ${v.navStatus}',
                              style: const TextStyle(fontSize: 11),
                            ),
                            trailing: sel ? Icon(Icons.check_circle_rounded, color: c) : null,
                            onTap: () {
                              Navigator.of(ctx).pop();
                              _selectVessel(v);
                            },
                          );
                        }),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _statusChip(String label, String key, Color color) {
    final sel = _statusFilter == key;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          setState(() => _statusFilter = key);
          _pushVesselsToMap();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: sel ? color : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: sel ? color : const Color(0xFFE2E8F0)),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: sel ? Colors.white : const Color(0xFF334155)),
          ),
        ),
      ),
    );
  }

  Widget _buildFleetList(List<SeaWayVessel> vessels) {
    if (vessels.isEmpty) {
      return const Center(child: Text('Tidak ada kapal pada filter ini.', style: TextStyle(color: Color(0xFF64748B))));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: vessels.length,
      itemBuilder: (context, idx) {
        final v = vessels[idx];
        final c = _vesselColor(v);
        return InkWell(
          onTap: () => _selectVessel(v),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                  child: Icon(Icons.directions_boat_filled_rounded, color: c, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(v.unitName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _navy)),
                      Text(
                        '${v.speedKnots.toStringAsFixed(1)} kn • ${v.headingDeg}° ${_compassDir(v.headingDeg)} • ${_formatDateTime(v.recordedAt)}',
                        style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
                  child: Text(v.navStatus, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: c)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSelectedVesselDetail(SeaWayVessel v) {
    final c = _vesselColor(v);
    final kmh = v.speedKnots * 1.852;
    return Container(
      color: Colors.white,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                child: Icon(Icons.directions_boat_filled_rounded, color: c, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(v.unitName, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: _navy)),
                    Text('${v.unitType} • ID: ${v.deviceIdno}', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
                child: Text(v.navStatus, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: c)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _navBox('Kecepatan (SOG)', '${v.speedKnots.toStringAsFixed(1)} kn', '${kmh.toStringAsFixed(1)} km/h', _emerald),
              const SizedBox(width: 8),
              _navBox('Heading (COG)', '${v.headingDeg}°', 'Arah ${_compassDir(v.headingDeg)}', _sky),
              const SizedBox(width: 8),
              _navBox('Sinyal Terakhir', v.isActive ? 'AKTIF' : 'OFFLINE', _formatDateTime(v.recordedAt), c),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Posisi: ${v.latitude?.toStringAsFixed(6) ?? '-'}, ${v.longitude?.toStringAsFixed(6) ?? '-'}',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _navy),
                ),
                if (_trackData != null) ...[
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Histori 24 Jam: ${_trackData!.distanceNm.toStringAsFixed(2)} NM', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _sky)),
                      Text('Max ${_trackData!.maxSpeed} kn • Avg ${_trackData!.avgSpeed} kn', style: const TextStyle(fontSize: 10.5, color: Color(0xFF475569))),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _navBox(String title, String main, String sub, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFF64748B))),
            const SizedBox(height: 3),
            Text(main, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: color)),
            const SizedBox(height: 2),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9.5, color: Color(0xFF475569))),
          ],
        ),
      ),
    );
  }

  String _buildLeafletHtml() {
    return '''
<!DOCTYPE html>
<html>
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
  <link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" />
  <script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
  <style>
    html, body, #map { margin: 0; padding: 0; width: 100%; height: 100%; background: #0b192c; }
    .ship-label { background: rgba(15,23,42,0.85); color: #fff; border: 1px solid rgba(255,255,255,0.25); font-size: 10px; font-weight: 700; padding: 2px 6px; border-radius: 6px; }
  </style>
</head>
<body>
  <div id="map"></div>
  <script>
    var map = L.map('map', {
      zoomControl: false,
      attributionControl: false,
      minZoom: 4,
      maxZoom: 15
    }).setView([0.79, 117.89], 10);

    L.control.zoom({ position: 'bottomright' }).addTo(map);

    // Satellite Imagery (Esri World Imagery) with maxNativeZoom 13 so ocean zoom never shows "Map data not yet available"
    L.tileLayer('https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}', {
      maxNativeZoom: 13,
      maxZoom: 15
    }).addTo(map);
    // Optional OpenSeaMap Seamarks overlay
    L.tileLayer('https://tiles.openseamap.org/seamark/{z}/{x}/{y}.png', {
      maxNativeZoom: 15,
      maxZoom: 15
    }).addTo(map);

    var vesselLayer = L.layerGroup().addTo(map);
    var trackLayer = L.layerGroup().addTo(map);
    var lastVessels = [];

    function makeShipIcon(hdg, active, spd, selected) {
      var color = !active ? '#ef4444' : (spd >= 0.4 ? '#10b981' : '#38bdf8');
      var deckColor = !active ? '#991b1b' : (spd >= 0.4 ? '#047857' : '#0369a1');
      var ring = selected ? '<circle cx="18" cy="18" r="16" fill="rgba(250,204,21,0.16)" stroke="#facc15" stroke-width="2.2"/>' : '';
      var svg = '<svg width="36" height="36" viewBox="0 0 36 36" xmlns="http://www.w3.org/2000/svg">' +
        ring +
        '<g transform="rotate(' + hdg + ' 18 18)">' +
        '<path d="M18 4 C22.5 9 23.5 16 23 27 L18 31 L13 27 C12.5 16 13.5 9 18 4 Z" fill="' + color + '" stroke="#ffffff" stroke-width="1.5" stroke-linejoin="round"/>' +
        '<path d="M18 8 L20.5 14 L20.5 24 L15.5 24 L15.5 14 Z" fill="' + deckColor + '" opacity="0.85"/>' +
        '<rect x="15" y="19" width="6" height="4.5" rx="1" fill="#ffffff" opacity="0.92"/>' +
        '</g></svg>';
      return L.divIcon({
        html: svg,
        className: '',
        iconSize: [36, 36],
        iconAnchor: [18, 18]
      });
    }

    function renderVessels(list, selectedId) {
      lastVessels = list;
      vesselLayer.clearLayers();
      var bounds = [];
      list.forEach(function(v) {
        if (v.lat == null || v.lon == null) return;
        bounds.push([v.lat, v.lon]);
        var marker = L.marker([v.lat, v.lon], {
          icon: makeShipIcon(v.hdg || 0, v.active, v.spd || 0, v.id === selectedId)
        }).addTo(vesselLayer);
        marker.bindTooltip(v.name + ' (' + v.spd + ' kn)', { direction: 'top', offset: [0, -12], className: 'ship-label' });
        marker.on('click', function() {
          SeaWayBridge.postMessage(String(v.id));
        });
      });
      if (selectedId === -1 && bounds.length > 0) {
        map.fitBounds(bounds, { padding: [32, 32], maxZoom: 12 });
      }
    }

    function showVesselTrack(unitId, pts) {
      trackLayer.clearLayers();
      var latlngs = pts.map(function(p) { return [p.lat, p.lon]; });
      if (latlngs.length > 1) {
        L.polyline(latlngs, { color: '#facc15', weight: 3.5, opacity: 0.92 }).addTo(trackLayer);
        L.circleMarker(latlngs[0], { radius: 5, color: '#ffffff', fillColor: '#f59e0b', fillOpacity: 1 }).bindTooltip('Awal 24 Jam').addTo(trackLayer);
        map.fitBounds(latlngs, { padding: [36, 36], maxZoom: 12 });
      } else {
        var found = lastVessels.find(function(v) { return v.id === unitId; });
        if (found) map.setView([found.lat, found.lon], 11);
      }
      renderVessels(lastVessels, unitId);
    }

    function focusVesselOnly(unitId) {
      trackLayer.clearLayers();
      var found = lastVessels.find(function(v) { return v.id === unitId; });
      if (found) map.setView([found.lat, found.lon], 11);
      renderVessels(lastVessels, unitId);
    }

    function showAllTracks(tracks) {
      trackLayer.clearLayers();
      var palette = ['#facc15', '#38bdf8', '#34d399', '#fb923c', '#c084fc', '#f472b6', '#2dd4bf', '#a3e635'];
      tracks.forEach(function(t, idx) {
        if (!t.points || t.points.length < 2) return;
        var color = palette[idx % palette.length];
        L.polyline(t.points, { color: color, weight: 2.8, opacity: 0.85 }).addTo(trackLayer);
      });
    }

    function clearTrackOnly() {
      trackLayer.clearLayers();
    }

    function clearTrackAndFitAll() {
      trackLayer.clearLayers();
      renderVessels(lastVessels, -1);
    }
  </script>
</body>
</html>
''';
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
      ],
    );
  }
}
