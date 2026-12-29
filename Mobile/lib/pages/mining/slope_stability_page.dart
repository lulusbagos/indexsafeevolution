import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../services/slope_stability_service.dart';

class SlopeStabilityPage extends StatefulWidget {
  const SlopeStabilityPage({super.key});

  @override
  State<SlopeStabilityPage> createState() => _SlopeStabilityPageState();
}

class _SlopeStabilityPageState extends State<SlopeStabilityPage>
    with TickerProviderStateMixin {
  late TabController _tabController;
  late AnimationController _pulseCtrl;
  SlopeDisplay5Data? _data;
  bool _loading = true;
  bool _refreshing = false;
  String? _error;
  String _statusFilter = 'ALL'; // ALL, CRITICAL, WARNING, NORMAL
  String _deviceQuery = '';
  String _coordQuery = '';
  int _activeTab = 0;

  late final WebViewController _mapCtrl;
  bool _mapReady = false;
  bool _alertShown = false;
  Map<String, dynamic>? _selectedMapPoint;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _tabController.addListener(() {
      if (_activeTab != _tabController.index && mounted) {
        setState(() => _activeTab = _tabController.index);
      }
    });
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
    _mapCtrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFF8FAFC))
      ..addJavaScriptChannel(
        'SlopeBridge',
        onMessageReceived: (msg) {
          try {
            final decoded = jsonDecode(msg.message);
            if (decoded is Map<String, dynamic> && mounted) {
              setState(() => _selectedMapPoint = decoded);
            }
          } catch (_) {}
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            _mapReady = true;
            _pushPointsToMap();
          },
        ),
      )
      ..loadHtmlString(_buildSlopeMapHtml());
    _loadData();
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadData({bool forceRefresh = false}) async {
    if (forceRefresh) {
      setState(() => _refreshing = true);
    } else {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final result = await SlopeStabilityService.fetchDisplay5(refresh: forceRefresh);
      if (!mounted) return;
      setState(() {
        _data = result;
        _loading = false;
        _refreshing = false;
        _error = null;
      });
      _pushPointsToMap();
      _checkAndShowMovementAlert(result, forceShow: forceRefresh);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _refreshing = false;
        if (_data == null) {
          _error = e.toString().replaceFirst('Exception: ', '');
        }
      });
      if (_data != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal refresh: ${e.toString().replaceFirst('Exception: ', '')}'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
      }
    }
  }

  Color _statusColor(String status) {
    switch (status.toUpperCase()) {
      case 'CRITICAL':
      case 'HIGH':
        return const Color(0xFFDC2626);
      case 'WARNING':
      case 'MODERATE':
        return const Color(0xFFD97706);
      default:
        return const Color(0xFF059669);
    }
  }

  Color _statusBg(String status) {
    switch (status.toUpperCase()) {
      case 'CRITICAL':
      case 'HIGH':
        return const Color(0xFFFEE2E2);
      case 'WARNING':
      case 'MODERATE':
        return const Color(0xFFFEF3C7);
      default:
        return const Color(0xFFDCFCE7);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLive = (_data?.dataSource ?? '').toLowerCase().contains('ews');
    final sourceLabel = (_data?.dataSource ?? '').isNotEmpty
        ? (isLive ? 'LIVE • EWS Argatech' : _data!.dataSource)
        : 'Extensometer Lereng • Display 5';

    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FB),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        surfaceTintColor: Colors.white,
        elevation: 0,
        titleSpacing: 4,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Slope Stability Radar',
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.3,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                AnimatedBuilder(
                  animation: _pulseCtrl,
                  builder: (_, __) => Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: (isLive ? const Color(0xFF10B981) : const Color(0xFF0284C7))
                          .withValues(alpha: 0.45 + 0.55 * _pulseCtrl.value),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    sourceLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          if (_refreshing)
            const Padding(
              padding: EdgeInsets.all(14),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: Color(0xFF0D9488),
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: IconButton(
                tooltip: 'Scan & Refresh Data',
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xFFF0FDFA),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                ),
                icon: const Icon(Icons.radar_rounded, color: Color(0xFF0D9488), size: 21),
                onPressed: () => _loadData(forceRefresh: true),
              ),
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(50),
          child: Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
            child: Container(
              height: 38,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(12),
              ),
              child: TabBar(
                controller: _tabController,
                indicator: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(9),
                  boxShadow: const [
                    BoxShadow(color: Color(0x140F172A), blurRadius: 6, offset: Offset(0, 2)),
                  ],
                ),
                indicatorSize: TabBarIndicatorSize.tab,
                dividerColor: Colors.transparent,
                labelColor: const Color(0xFF0F766E),
                unselectedLabelColor: const Color(0xFF64748B),
                labelPadding: EdgeInsets.zero,
                labelStyle: const TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800),
                unselectedLabelStyle: const TextStyle(fontSize: 11.2, fontWeight: FontWeight.w600),
                tabs: const [
                  Tab(text: 'Unit'),
                  Tab(text: 'Peta'),
                  Tab(text: 'AI Prediksi'),
                  Tab(text: 'Alert & UTM'),
                ],
              ),
            ),
          ),
        ),
      ),
      body: _loading
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [BoxShadow(color: Color(0x140F172A), blurRadius: 16, offset: Offset(0, 4))],
                    ),
                    child: const CircularProgressIndicator(color: Color(0xFF0D9488), strokeWidth: 3),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Memuat telemetri Extensometer...',
                    style: TextStyle(color: Color(0xFF334155), fontSize: 13.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Menyinkronkan data LIVE & koordinat geoteknik',
                    style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5),
                  ),
                ],
              ),
            )
          : _error != null && _data == null
              ? _buildErrorState()
              : Column(
                  children: [
                    if (_activeTab != 1) _buildTopBanner(),
                    Expanded(
                      child: TabBarView(
                        controller: _tabController,
                        physics: const NeverScrollableScrollPhysics(),
                        children: [
                          _buildDevicesTab(),
                          _buildMapTab(),
                          _buildAiTab(),
                          _buildAlertsAndCoordsTab(),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded, size: 52, color: Color(0xFF94A3B8)),
            const SizedBox(height: 12),
            Text(
              _error ?? 'Gagal memuat data',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF334155), fontSize: 13.5),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => _loadData(),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEA580C),
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Coba Lagi'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBanner() {
    final data = _data!;
    final sum = data.summary;
    final alarmActive = data.rotaryAlarmActive || sum.criticalCount > 0;
    final statusColor = _statusColor(sum.overallStatus);

    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: alarmActive
                  ? const Color(0xFFFEF2F2)
                  : const Color(0xFFECFDF5),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: alarmActive
                    ? const Color(0xFFFECACA)
                    : const Color(0xFFA7F3D0),
              ),
            ),
            child: Row(
              children: [
                AnimatedBuilder(
                  animation: _pulseCtrl,
                  builder: (_, __) => Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: (alarmActive ? const Color(0xFFEF4444) : const Color(0xFF10B981))
                          .withValues(alpha: alarmActive ? (0.12 + 0.18 * _pulseCtrl.value) : 0.15),
                    ),
                    child: Icon(
                      alarmActive ? Icons.warning_amber_rounded : Icons.verified_user_rounded,
                      color: alarmActive ? const Color(0xFFDC2626) : const Color(0xFF059669),
                      size: 18,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        alarmActive
                            ? 'ROTARY ALARM AKTIF • STATUS ${sum.overallStatus}'
                            : 'KONDISI LERENG ${sum.overallStatus}',
                        style: TextStyle(
                          color: alarmActive ? const Color(0xFF991B1B) : const Color(0xFF065F46),
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Sync: ${sum.latestSync} (${sum.minutesSinceSync} mnt lalu) • Threshold: ${data.displacementThresholdMm.toStringAsFixed(0)} mm',
                        style: TextStyle(
                          color: alarmActive ? const Color(0xFFB91C1C) : const Color(0xFF047857),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusColor,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    sum.overallStatus,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _kpiBox('Unit', '${sum.totalDevices}', '${sum.totalSensors} Sensor', const Color(0xFF0284C7), const Color(0xFFF0F9FF), filterKey: 'ALL'),
              const SizedBox(width: 8),
              _kpiBox('Normal', '${sum.normalCount}', 'Aman', const Color(0xFF059669), const Color(0xFFECFDF5), filterKey: 'NORMAL'),
              const SizedBox(width: 8),
              _kpiBox('Warning', '${sum.warningCount}', 'Waspada', const Color(0xFFD97706), const Color(0xFFFFFBEB), filterKey: 'WARNING'),
              const SizedBox(width: 8),
              _kpiBox('Critical', '${sum.criticalCount}', '> ${data.displacementThresholdMm.toInt()}mm', const Color(0xFFDC2626), const Color(0xFFFEF2F2), filterKey: 'CRITICAL'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _kpiBox(String label, String value, String sub, Color accent, Color bgTint, {required String filterKey}) {
    final isSelected = _activeTab == 0 && _statusFilter == filterKey;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: () {
          setState(() => _statusFilter = filterKey);
          if (_activeTab != 0) _tabController.animateTo(0);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
          decoration: BoxDecoration(
            color: bgTint,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: isSelected ? accent : accent.withValues(alpha: 0.22),
              width: isSelected ? 1.6 : 1,
            ),
            boxShadow: isSelected
                ? [BoxShadow(color: accent.withValues(alpha: 0.14), blurRadius: 8, offset: const Offset(0, 3))]
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(color: Color(0xFF475569), fontSize: 10, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: TextStyle(color: accent, fontSize: 18.5, fontWeight: FontWeight.w900, height: 1.05),
              ),
              const SizedBox(height: 1),
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFF64748B), fontSize: 9.5, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDevicesTab() {
    final data = _data!;
    final comp = data.comparison;
    final devices = data.devices.where((d) {
      final matchesStatus = _statusFilter == 'ALL' || d.status.toUpperCase() == _statusFilter;
      if (!matchesStatus) return false;
      if (_deviceQuery.trim().isEmpty) return true;
      final q = _deviceQuery.trim().toLowerCase();
      return d.deviceName.toLowerCase().contains(q) ||
          d.siteLocation.toLowerCase().contains(q) ||
          d.deviceCode.toLowerCase().contains(q) ||
          d.sensors.any((s) => s.sensorName.toLowerCase().contains(q) || s.sensorCode.toLowerCase().contains(q));
    }).toList();

    return RefreshIndicator(
      color: const Color(0xFF0D9488),
      onRefresh: () => _loadData(forceRefresh: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: [
          // Top Executive Charts Row: Donut Status + Scan Summary
          _buildOverviewChartsRow(data, comp),
          const SizedBox(height: 12),

          // Displacement vs Threshold Horizontal Bar Chart
          _buildDisplacementChartCard(data),
          const SizedBox(height: 12),

          // Search Bar Unit / Sensor
          TextField(
            onChanged: (v) => setState(() => _deviceQuery = v),
            decoration: InputDecoration(
              hintText: 'Cari unit, lokasi, atau nama sensor...',
              hintStyle: const TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8)),
              prefixIcon: const Icon(Icons.search_rounded, size: 20, color: Color(0xFF64748B)),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(vertical: 11, horizontal: 14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(13),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(13),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(13),
                borderSide: const BorderSide(color: Color(0xFF0D9488), width: 1.4),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Filter Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: ['ALL', 'CRITICAL', 'WARNING', 'NORMAL'].map((st) {
                final selected = _statusFilter == st;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(st == 'ALL' ? 'Semua (${data.devices.length})' : st),
                    selected: selected,
                    onSelected: (_) => setState(() => _statusFilter = st),
                    selectedColor: const Color(0xFF0D9488),
                    backgroundColor: Colors.white,
                    side: BorderSide(color: selected ? const Color(0xFF0D9488) : const Color(0xFFE2E8F0)),
                    labelStyle: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : const Color(0xFF334155),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 10),

          if (devices.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(
                child: Text(
                  'Tidak ada unit dengan status ini.',
                  style: TextStyle(color: Color(0xFF64748B)),
                ),
              ),
            )
          else
            ...devices.map(_buildDeviceCard),
        ],
      ),
    );
  }

  Widget _miniTag(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }

  Widget _buildDeviceCard(SlopeDevice device) {
    final stColor = _statusColor(device.status);
    final stBg = _statusBg(device.status);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: device.status.toUpperCase() == 'CRITICAL'
              ? const Color(0xFFFCA5A5)
              : const Color(0xFFE2E8F0),
          width: device.status.toUpperCase() == 'CRITICAL' ? 1.5 : 1,
        ),
        boxShadow: const [
          BoxShadow(color: Color(0x0A000000), blurRadius: 8, offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: stBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.sensors_rounded, color: stColor, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        device.deviceName,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${device.siteLocation} • ${device.deviceCode} • ${device.lastReadingTs}',
                        style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: stBg, borderRadius: BorderRadius.circular(6)),
                  child: Text(
                    device.status,
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: stColor),
                  ),
                ),
              ],
            ),
          ),
          ...device.sensors.map((s) => _buildSensorRow(device, s)),
        ],
      ),
    );
  }

  Widget _buildSensorRow(SlopeDevice device, SlopeSensor sensor) {
    final sColor = _statusColor(sensor.alertStatus);
    final absVal = sensor.latestValue.abs();
    final threshold = sensor.thresholdAccumulative > 0 ? sensor.thresholdAccumulative : 200.0;
    final ratio = (absVal / threshold).clamp(0.0, 1.0);

    return InkWell(
      onTap: () => _showSensorDetail(device, sensor),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    sensor.sensorCode,
                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFF334155)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    sensor.sensorName,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF1E293B)),
                  ),
                ),
                Text(
                  '${sensor.latestValue.toStringAsFixed(1)} ${sensor.unitSuffix}',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: sColor),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right_rounded, size: 16, color: Color(0xFF94A3B8)),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 6,
                backgroundColor: const Color(0xFFF1F5F9),
                valueColor: AlwaysStoppedAnimation<Color>(sColor),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Akum: ${sensor.accumulativeDisplacement.toStringAsFixed(1)} mm • Vel: ${sensor.velocityPerHour.toStringAsFixed(2)} mm/j',
                  style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: sensor.movementTrend == 'UP'
                        ? const Color(0xFFFFF7ED)
                        : (sensor.movementTrend == 'DOWN' ? const Color(0xFFF0F9FF) : const Color(0xFFF8FAFC)),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${sensor.movementTrend == 'UP' ? '↑' : (sensor.movementTrend == 'DOWN' ? '↓' : '•')} Δ ${sensor.deltaPreviousScan.toStringAsFixed(1)}',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: sensor.movementTrend == 'UP'
                          ? const Color(0xFFEA580C)
                          : (sensor.movementTrend == 'DOWN' ? const Color(0xFF0284C7) : const Color(0xFF64748B)),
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

  void _showSensorDetail(SlopeDevice device, SlopeSensor s) {
    final sColor = _statusColor(s.alertStatus);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: _statusBg(s.alertStatus),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.sensors_rounded, color: sColor, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.sensorName,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${device.deviceName} • ${s.extensoId.isNotEmpty ? s.extensoId : s.sensorCode}',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: _statusBg(s.alertStatus),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      s.alertStatus,
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: sColor),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _sensorMetricBox('Nilai Terakhir', '${s.latestValue.toStringAsFixed(1)} ${s.unitSuffix}', sColor),
                  const SizedBox(width: 8),
                  _sensorMetricBox('Akumulatif', '${s.accumulativeDisplacement.toStringAsFixed(1)} mm', const Color(0xFF0F172A)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _sensorMetricBox('Velocity / Jam', '${s.velocityPerHour.toStringAsFixed(2)} mm/j', const Color(0xFF0284C7)),
                  const SizedBox(width: 8),
                  _sensorMetricBox('Batas Threshold', '${s.thresholdAccumulative.toStringAsFixed(0)} mm', const Color(0xFFDC2626)),
                ],
              ),
              const Divider(height: 22),
              _detailRow('Baseline', '${s.baselineValue} ${s.unitSuffix}'),
              _detailRow('Velocity Harian', '${s.velocityPerDay.toStringAsFixed(2)} mm/hari'),
              _detailRow('Area / Lokasi', '${s.area.isNotEmpty ? s.area : '-'} / ${s.locationCoord.isNotEmpty ? s.locationCoord : device.siteLocation}'),
              if (s.coordinateN != null && s.coordinateE != null)
                _detailRow('Koordinat UTM (N / E)', '${s.coordinateN!.toStringAsFixed(0)} / ${s.coordinateE!.toStringAsFixed(0)}'),
              _detailRow('Update Terakhir', '${s.latestTs} (${s.minutesSinceLastReading} mnt lalu)'),
              if (s.coordinateN != null && s.coordinateE != null) ...[
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0D9488),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _tabController.animateTo(1);
                    },
                    icon: const Icon(Icons.map_rounded, size: 18),
                    label: const Text('Buka Titik di Peta Lereng', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _sensorMetricBox(String label, String val, Color valueColor) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Color(0xFF64748B))),
            const SizedBox(height: 3),
            Text(val, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: valueColor)),
          ],
        ),
      ),
    );
  }

  Widget _detailRow(String label, String val) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B))),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              val,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAiTab() {
    final ai = _data!.aiPrediction;
    final riskColor = _statusColor(ai.riskLevel);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 82,
                    height: 62,
                    child: CustomPaint(
                      painter: _RiskGaugePainter(score: ai.riskScore, color: riskColor),
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            ai.riskScore.toStringAsFixed(0),
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: riskColor),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Risk Level: ${ai.riskLevel}',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: riskColor),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Confidence: ${ai.confidenceScore.toStringAsFixed(1)}% • Creep: ${ai.creepRegime}',
                          style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Divider(height: 22),
              _detailRow('Forecast Failure', ai.timeToFailureForecast),
              _detailRow('Sensor Paling Kritis', ai.mostCriticalSensor),
              _detailRow('Acceleration Rate', '${ai.accelerationRate.toStringAsFixed(3)} mm/j²'),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: riskColor.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(12),
                  border: Border(
                    left: BorderSide(color: riskColor, width: 3.5),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.auto_awesome_rounded, size: 15, color: riskColor),
                        const SizedBox(width: 6),
                        const Text(
                          'Rekomendasi Geoteknik AI',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      ai.aiRecommendation,
                      style: const TextStyle(fontSize: 12, color: Color(0xFF334155), height: 1.45),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'Prediksi Sensor Prioritas',
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
        ),
        const SizedBox(height: 8),
        ...ai.topSensorsPrediction.map((p) => Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.sensorName,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Vel: ${p.currentVelocity.toStringAsFixed(2)} mm/j • Prediksi +6j: ${p.predictedDisplacementNext6H.toStringAsFixed(2)} mm • ${p.trendDirection}',
                          style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: p.riskProbability >= 70
                          ? const Color(0xFFFEE2E2)
                          : const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${p.riskProbability.toStringAsFixed(0)}%',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        color: p.riskProbability >= 70
                            ? const Color(0xFFDC2626)
                            : const Color(0xFFD97706),
                      ),
                    ),
                  ),
                ],
              ),
            )),
      ],
    );
  }

  Widget _buildAlertsAndCoordsTab() {
    final data = _data!;
    final filteredCoords = data.extensometerCoordinates.where((c) {
      if (_coordQuery.isEmpty) return true;
      final q = _coordQuery.toLowerCase();
      return c.extensoId.toLowerCase().contains(q) ||
          c.uniqueId.toLowerCase().contains(q) ||
          c.area.toLowerCase().contains(q) ||
          c.location.toLowerCase().contains(q);
    }).toList();

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          'Riwayat Alert Terbaru (${data.recentAlerts.length})',
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
        ),
        const SizedBox(height: 8),
        if (data.recentAlerts.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: const Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: Color(0xFFECFDF5),
                  child: Icon(Icons.verified_user_rounded, color: Color(0xFF059669), size: 20),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Tidak Ada Alert Aktif', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                      SizedBox(height: 2),
                      Text('Seluruh sensor extensometer berada dalam batas aman.', style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
                    ],
                  ),
                ),
              ],
            ),
          )
        else
          ...data.recentAlerts.take(10).map((a) {
            final c = _statusColor(a.alertLevel);
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: _statusBg(a.alertLevel), borderRadius: BorderRadius.circular(5)),
                        child: Text(a.alertLevel, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: c)),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${a.deviceName} • ${a.sensorName}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${a.alertMessage} (${a.measuredValue.toStringAsFixed(0)} / ${a.thresholdValue.toStringAsFixed(0)} mm)',
                    style: const TextStyle(fontSize: 11.5, color: Color(0xFF334155)),
                  ),
                  const SizedBox(height: 2),
                  Text(a.readingTs, style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B))),
                ],
              ),
            );
          }),
        const SizedBox(height: 16),
        Text(
          'Master Koordinat Extensometer (${data.extensometerCoordinates.length} Titik)',
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
        ),
        const SizedBox(height: 8),
        TextField(
          onChanged: (v) => setState(() => _coordQuery = v),
          decoration: InputDecoration(
            hintText: 'Cari ID, area, atau lokasi titik...',
            hintStyle: const TextStyle(fontSize: 12.5),
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            filled: true,
            fillColor: Colors.white,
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
        const SizedBox(height: 8),
        ...filteredCoords.map((c) => Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 13,
                    backgroundColor: const Color(0xFFCCFBF1),
                    child: Text(
                      '${c.no}',
                      style: const TextStyle(color: Color(0xFF0F766E), fontSize: 10, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${c.extensoId} (${c.uniqueId})',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          'Area ${c.area} • ${c.location}',
                          style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('N: ${c.n.toStringAsFixed(0)}', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700)),
                      Text('E: ${c.e.toStringAsFixed(0)}', style: const TextStyle(fontSize: 10.5, color: Color(0xFF475569))),
                    ],
                  ),
                ],
              ),
            )),
      ],
    );
  }

  List<double> _utm50nToLatLon(double easting, double northing) {
    const a = 6378137.0;
    const f = 1 / 298.257223563;
    const k0 = 0.9996;
    const e2 = f * (2 - f);
    const ep2 = e2 / (1 - e2);
    final x = easting - 500000.0;
    final y = northing;
    final m = y / k0;
    final mu = m / (a * (1 - e2 / 4 - 3 * e2 * e2 / 64 - 5 * math.pow(e2, 3) / 256));
    final e1 = (1 - math.sqrt(1 - e2)) / (1 + math.sqrt(1 - e2));
    final phi1 = mu +
        (3 * e1 / 2 - 27 * math.pow(e1, 3) / 32) * math.sin(2 * mu) +
        (21 * e1 * e1 / 16 - 55 * math.pow(e1, 4) / 32) * math.sin(4 * mu) +
        (151 * math.pow(e1, 3) / 96) * math.sin(6 * mu);
    final n1 = a / math.sqrt(1 - e2 * math.pow(math.sin(phi1), 2));
    final t1 = math.pow(math.tan(phi1), 2);
    final c1 = ep2 * math.pow(math.cos(phi1), 2);
    final r1 = a * (1 - e2) / math.pow(1 - e2 * math.pow(math.sin(phi1), 2), 1.5);
    final d = x / (n1 * k0);
    final lat = phi1 -
        (n1 * math.tan(phi1) / r1) *
            (d * d / 2 -
                (5 + 3 * t1 + 10 * c1 - 4 * c1 * c1 - 9 * ep2) * math.pow(d, 4) / 24 +
                (61 + 90 * t1 + 298 * c1 + 45 * t1 * t1 - 252 * ep2 - 3 * c1 * c1) * math.pow(d, 6) / 720);
    const lon0 = 117.0 * math.pi / 180.0;
    final lon = lon0 +
        (d -
                (1 + 2 * t1 + c1) * math.pow(d, 3) / 6 +
                (5 - 2 * c1 + 28 * t1 - 3 * c1 * c1 + 8 * ep2 + 24 * t1 * t1) * math.pow(d, 5) / 120) /
            math.cos(phi1);
    return [lat * 180.0 / math.pi, lon * 180.0 / math.pi];
  }

  List<Map<String, dynamic>> _buildMapPoints() {
    final data = _data;
    if (data == null) return [];
    final pts = <Map<String, dynamic>>[];
    final coveredIds = <String>{};

    for (final dev in data.devices) {
      for (final s in dev.sensors) {
        if (s.coordinateN == null || s.coordinateE == null || s.coordinateN == 0 || s.coordinateE == 0) {
          continue;
        }
        final latlon = _utm50nToLatLon(s.coordinateE!, s.coordinateN!);
        final isMoving = s.deltaPreviousScan.abs() > 0.01 || s.velocityPerHour.abs() > 0.01;
        final status = s.alertStatus.toUpperCase();
        String color = '#10b981'; // NORMAL
        if (status == 'CRITICAL') {
          color = '#ef4444';
        } else if (status == 'WARNING' || isMoving) {
          color = '#f59e0b';
        }
        coveredIds.add(s.extensoId);
        pts.add({
          'id': 'S_${s.sensorId}',
          'title': s.sensorName,
          'device': dev.deviceName,
          'extensoId': s.extensoId.isNotEmpty ? s.extensoId : s.sensorCode,
          'area': s.area,
          'location': s.locationCoord,
          'lat': latlon[0],
          'lon': latlon[1],
          'n': s.coordinateN,
          'e': s.coordinateE,
          'latest': s.latestValue,
          'accum': s.accumulativeDisplacement,
          'delta': s.deltaPreviousScan,
          'vel': s.velocityPerHour,
          'status': status,
          'moving': isMoving,
          'color': color,
          'isLive': true,
        });
      }
    }

    for (final c in data.extensometerCoordinates) {
      if (c.n == 0 || c.e == 0 || coveredIds.contains(c.extensoId)) continue;
      final latlon = _utm50nToLatLon(c.e, c.n);
      pts.add({
        'id': 'M_${c.no}',
        'title': '${c.extensoId} (${c.uniqueId})',
        'device': 'Master Titik #${c.no}',
        'extensoId': c.extensoId,
        'area': c.area,
        'location': c.location,
        'lat': latlon[0],
        'lon': latlon[1],
        'n': c.n,
        'e': c.e,
        'latest': 0.0,
        'accum': 0.0,
        'delta': 0.0,
        'vel': 0.0,
        'status': 'MASTER',
        'moving': false,
        'color': '#38bdf8',
        'isLive': false,
      });
    }
    return pts;
  }

  void _pushPointsToMap() {
    if (!_mapReady || _data == null) return;
    final pts = _buildMapPoints();
    _mapCtrl.runJavaScript('renderSlopePoints(${jsonEncode(pts)});');
  }

  void _checkAndShowMovementAlert(SlopeDisplay5Data data, {bool forceShow = false}) {
    if (_alertShown && !forceShow) return;
    final movingSensors = <String>[];
    for (final d in data.devices) {
      for (final s in d.sensors) {
        final hasMovement = s.deltaPreviousScan.abs() > 0.01 ||
            s.velocityPerHour.abs() > 0.01 ||
            s.alertStatus.toUpperCase() != 'NORMAL';
        if (hasMovement) {
          movingSensors.add(
            '${s.sensorName} (${s.alertStatus}): ${s.latestValue.toStringAsFixed(1)} mm | Δ ${s.deltaPreviousScan.toStringAsFixed(2)} mm | Vel ${s.velocityPerHour.toStringAsFixed(2)} mm/j',
          );
        }
      }
    }
    if (movingSensors.isEmpty && data.comparison.sensorsMovingUp == 0 && data.comparison.sensorsMovingDown == 0) {
      return;
    }
    _alertShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Icon(
                data.summary.criticalCount > 0 ? Icons.warning_amber_rounded : Icons.notifications_active_rounded,
                color: data.summary.criticalCount > 0 ? const Color(0xFFDC2626) : const Color(0xFFD97706),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Alert Pergerakan Lereng',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Terdeteksi ${movingSensors.length} titik sensor dengan status waspada/kritis atau pergerakan aktif:',
                  style: const TextStyle(fontSize: 12.5, color: Color(0xFF334155)),
                ),
                const SizedBox(height: 10),
                ...movingSensors.take(5).map((line) => Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('• ', style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFFDC2626))),
                          Expanded(child: Text(line, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                        ],
                      ),
                    )),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Tutup'),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEA580C),
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.of(ctx).pop();
                _tabController.animateTo(1);
              },
              icon: const Icon(Icons.map_rounded, size: 16),
              label: const Text('Lihat di Peta'),
            ),
          ],
        ),
      );
    });
  }

  Widget _buildMapTab() {
    final sel = _selectedMapPoint;
    return Stack(
      children: [
        WebViewWidget(controller: _mapCtrl),
        // Legend top-left
        Positioned(
          top: 10,
          left: 10,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: const Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                _SlopeLegendDot(color: Color(0xFFEF4444), label: 'Kritis'),
                _SlopeLegendDot(color: Color(0xFFF59E0B), label: 'Bergerak'),
                _SlopeLegendDot(color: Color(0xFF10B981), label: 'Stabil'),
                _SlopeLegendDot(color: Color(0xFF38BDF8), label: 'Titik Master'),
              ],
            ),
          ),
        ),
        // Fit all button top-right
        Positioned(
          top: 10,
          right: 10,
          child: InkWell(
            onTap: () {
              setState(() => _selectedMapPoint = null);
              if (_mapReady) _mapCtrl.runJavaScript('fitAllSlopePoints();');
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.center_focus_strong_rounded, color: Color(0xFF0D9488), size: 15),
                  SizedBox(width: 4),
                  Text('Semua Titik', style: TextStyle(color: Color(0xFF0F172A), fontSize: 10.5, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ),
        ),
        // Selected point card bottom
        if (sel != null)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4))],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              sel['title']?.toString() ?? '-',
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                            ),
                            Text(
                              '${sel['device']} • Area ${sel['area']} (${sel['location']})',
                              style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: _statusBg(sel['status']?.toString() ?? 'NORMAL'),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          sel['status']?.toString() ?? 'NORMAL',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            color: _statusColor(sel['status']?.toString() ?? 'NORMAL'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      InkWell(
                        onTap: () => setState(() => _selectedMapPoint = null),
                        child: const Icon(Icons.close_rounded, size: 18, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                  const Divider(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Nilai: ${(sel['latest'] as num?)?.toStringAsFixed(1) ?? '0'} mm',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        'Δ Scan: ${(sel['delta'] as num?)?.toStringAsFixed(2) ?? '0'} mm',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFFD97706)),
                      ),
                      Text(
                        'Vel: ${(sel['vel'] as num?)?.toStringAsFixed(2) ?? '0'} mm/j',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF0284C7)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'UTM N/E: ${(sel['n'] as num?)?.toStringAsFixed(0) ?? '-'} / ${(sel['e'] as num?)?.toStringAsFixed(0) ?? '-'}  •  GPS: ${(sel['lat'] as num?)?.toStringAsFixed(5)}, ${(sel['lon'] as num?)?.toStringAsFixed(5)}',
                    style: const TextStyle(fontSize: 10.5, color: Color(0xFF475569)),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildOverviewChartsRow(SlopeDisplay5Data data, SlopeComparison comp) {
    final sum = data.summary;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [BoxShadow(color: Color(0x06000000), blurRadius: 10, offset: Offset(0, 3))],
      ),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            height: 78,
            child: CustomPaint(
              painter: _SensorDonutPainter(
                normal: sum.normalCount,
                warning: sum.warningCount,
                critical: sum.criticalCount,
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${sum.totalSensors}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
                    const Text('Sensor', style: TextStyle(fontSize: 9, color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Scan Terakhir', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                    Text(comp.lastScanTime, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF0284C7))),
                  ],
                ),
                const SizedBox(height: 4),
                Text(comp.summaryText, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Color(0xFF475569))),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _miniTag('Naik: ${comp.sensorsMovingUp}', const Color(0xFFEA580C)),
                    _miniTag('Turun: ${comp.sensorsMovingDown}', const Color(0xFF0284C7)),
                    _miniTag('Stabil: ${comp.sensorsStable}', const Color(0xFF059669)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDisplacementChartCard(SlopeDisplay5Data data) {
    final allSensors = data.devices.expand((d) => d.sensors).toList();
    allSensors.sort((a, b) => b.latestValue.abs().compareTo(a.latestValue.abs()));
    final topSensors = allSensors.take(6).toList();
    if (topSensors.isEmpty) return const SizedBox.shrink();

    final threshold = data.displacementThresholdMm > 0 ? data.displacementThresholdMm : 200.0;
    final maxAbs = math.max(
      threshold * 1.15,
      topSensors.map((s) => s.latestValue.abs()).reduce(math.max) * 1.08,
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [BoxShadow(color: Color(0x06000000), blurRadius: 10, offset: Offset(0, 3))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Grafik Pergerakan vs Threshold',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(color: const Color(0xFFFEE2E2), borderRadius: BorderRadius.circular(6)),
                child: Text(
                  'Batas ${threshold.toInt()} mm',
                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFFDC2626)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...topSensors.map((s) {
            final absVal = s.latestValue.abs();
            final ratio = (absVal / maxAbs).clamp(0.03, 1.0);
            final threshRatio = (threshold / maxAbs).clamp(0.0, 1.0);
            final barColor = _statusColor(s.alertStatus);
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          s.sensorName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF334155)),
                        ),
                      ),
                      Text(
                        '${s.latestValue.toStringAsFixed(1)} mm',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: barColor),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  LayoutBuilder(
                    builder: (_, box) => Stack(
                      children: [
                        Container(
                          height: 8,
                          width: box.maxWidth,
                          decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(4)),
                        ),
                        Container(
                          height: 8,
                          width: box.maxWidth * ratio,
                          decoration: BoxDecoration(color: barColor, borderRadius: BorderRadius.circular(4)),
                        ),
                        Positioned(
                          left: (box.maxWidth * threshRatio).clamp(0.0, box.maxWidth - 2),
                          top: 0,
                          bottom: 0,
                          child: Container(width: 2, color: const Color(0xFFDC2626)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  String _buildSlopeMapHtml() {
    return '''
<!DOCTYPE html>
<html>
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
  <link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" />
  <script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
  <style>
    html, body, #map { margin: 0; padding: 0; width: 100%; height: 100%; background: #0f172a; }
    .slope-tip { background: rgba(15,23,42,0.9); color: #fff; border: 1px solid rgba(255,255,255,0.22); font-size: 10px; font-weight: 700; padding: 2px 6px; border-radius: 6px; }
    .pulse-wrap { position: relative; width: 40px; height: 40px; display: flex; align-items: center; justify-content: center; }
    .pulse-ring { position: absolute; width: 38px; height: 38px; border-radius: 50%; animation: radarPulse 1.5s ease-out infinite; }
    .pulse-core { position: relative; width: 16px; height: 16px; border-radius: 50%; border: 2.5px solid #ffffff; box-shadow: 0 0 10px rgba(0,0,0,0.5); }
    @keyframes radarPulse {
      0% { transform: scale(0.45); opacity: 0.95; }
      100% { transform: scale(1.45); opacity: 0; }
    }
  </style>
</head>
<body>
  <div id="map"></div>
  <script>
    var map = L.map('map', { zoomControl: false, attributionControl: false, minZoom: 5, maxZoom: 17 }).setView([1.02, 117.66], 12);
    L.control.zoom({ position: 'bottomright' }).addTo(map);
    L.tileLayer('https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}', {
      maxNativeZoom: 16,
      maxZoom: 17
    }).addTo(map);

    var layer = L.layerGroup().addTo(map);
    var lastBounds = [];

    function renderSlopePoints(pts) {
      layer.clearLayers();
      lastBounds = [];
      pts.forEach(function(p) {
        if (!p.lat || !p.lon) return;
        lastBounds.push([p.lat, p.lon]);
        var isAlert = p.status === 'CRITICAL' || p.status === 'WARNING' || p.moving === true;
        var label = p.isLive ? (p.extensoId + ' (' + Number(p.latest).toFixed(1) + ' mm)') : p.extensoId;
        var marker;
        if (isAlert) {
          var ringBg = p.status === 'CRITICAL' ? 'rgba(239,68,68,0.65)' : 'rgba(245,158,11,0.65)';
          var icon = L.divIcon({
            className: '',
            iconSize: [40, 40],
            iconAnchor: [20, 20],
            html: '<div class="pulse-wrap"><div class="pulse-ring" style="background:' + ringBg + ';"></div><div class="pulse-core" style="background:' + p.color + ';"></div></div>'
          });
          marker = L.marker([p.lat, p.lon], { icon: icon, zIndexOffset: 500 }).addTo(layer);
        } else {
          var radius = p.isLive ? 8 : 5;
          marker = L.circleMarker([p.lat, p.lon], {
            radius: radius,
            color: '#ffffff',
            weight: p.isLive ? 2 : 1.2,
            fillColor: p.color,
            fillOpacity: p.isLive ? 0.95 : 0.7
          }).addTo(layer);
        }
        marker.bindTooltip(label, { direction: 'top', offset: [0, -8], className: 'slope-tip' });
        marker.on('click', function() {
          SlopeBridge.postMessage(JSON.stringify(p));
          map.setView([p.lat, p.lon], Math.max(map.getZoom(), 14));
        });
      });
      fitAllSlopePoints();
    }

    function fitAllSlopePoints() {
      if (lastBounds.length > 0) {
        map.fitBounds(lastBounds, { padding: [36, 36], maxZoom: 14 });
      }
    }
  </script>
</body>
</html>
''';
  }
}

class _SlopeLegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _SlopeLegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(color: Color(0xFF1E293B), fontSize: 10, fontWeight: FontWeight.w700)),
      ],
    );
  }
}

class _SensorDonutPainter extends CustomPainter {
  final int normal;
  final int warning;
  final int critical;

  _SensorDonutPainter({required this.normal, required this.warning, required this.critical});

  @override
  void paint(Canvas canvas, Size size) {
    final total = normal + warning + critical;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 5;
    final rect = Rect.fromCircle(center: center, radius: radius);
    const stroke = 9.0;

    if (total <= 0) {
      canvas.drawArc(
        rect,
        0,
        math.pi * 2,
        false,
        Paint()
          ..color = const Color(0xFFE2E8F0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke,
      );
      return;
    }

    double startAngle = -math.pi / 2;
    void drawSeg(int count, Color color) {
      if (count <= 0) return;
      final sweep = (count / total) * math.pi * 2;
      canvas.drawArc(
        rect,
        startAngle,
        sweep - 0.04,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
      startAngle += sweep;
    }

    drawSeg(normal, const Color(0xFF10B981));
    drawSeg(warning, const Color(0xFFF59E0B));
    drawSeg(critical, const Color(0xFFEF4444));
  }

  @override
  bool shouldRepaint(covariant _SensorDonutPainter old) =>
      old.normal != normal || old.warning != warning || old.critical != critical;
}

class _RiskGaugePainter extends CustomPainter {
  final double score;
  final Color color;

  _RiskGaugePainter({required this.score, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height - 8);
    final radius = math.min(size.width / 2 - 6, size.height - 14);
    final rect = Rect.fromCircle(center: center, radius: radius);
    const stroke = 9.0;

    canvas.drawArc(
      rect,
      math.pi,
      math.pi,
      false,
      Paint()
        ..color = const Color(0xFFE2E8F0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round,
    );

    final sweep = (score.clamp(0, 100) / 100.0) * math.pi;
    if (sweep > 0) {
      canvas.drawArc(
        rect,
        math.pi,
        sweep,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RiskGaugePainter old) => old.score != score || old.color != color;
}
