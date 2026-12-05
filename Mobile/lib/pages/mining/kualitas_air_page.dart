import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../services/preference.dart';
import '../../services/sparing_service.dart';

class KualitasAirPage extends StatefulWidget {
  const KualitasAirPage({super.key});

  @override
  State<KualitasAirPage> createState() => _KualitasAirPageState();
}

class _KualitasAirPageState extends State<KualitasAirPage> with SingleTickerProviderStateMixin {
  static const Color _accent = Color(0xFF059669);
  static const Color _accentDark = Color(0xFF065F46);

  final SparingService _service = SparingService();
  late TabController _tabController;
  Timer? _autoRefreshTimer;

  bool _isLoading = true;
  String? _errorMsg;
  SparingDashboardData? _data;
  String _selectedLocation = 'Semua';
  int _chartModeIdx = 0; // 0: Multi-Sensor Overlay, 1: Antar SPARING
  bool _showPhSeries = true;
  bool _showTssSeries = true;
  bool _showFlowSeries = true;
  bool _showMudSeries = false;
  bool _showAllStandby = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadData();
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) _loadData(silent: true);
    });
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadData({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _errorMsg = null;
      });
    }
    try {
      final res = await _service.getDashboard(location: _selectedLocation, limit: 30);
      if (!mounted) return;
      setState(() {
        _data = res;
        _isLoading = false;
        _errorMsg = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        if (!silent || _data == null) {
          _errorMsg = e.toString().replaceFirst('Exception: ', '');
        }
      });
    }
  }

  String _formatDateTime(String? iso) {
    if (iso == null || iso.isEmpty) return '-';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return iso;
    return DateFormat('dd MMM yyyy HH:mm').format(dt.toLocal());
  }

  String _formatNum(double? val, {int decimals = 2, String fallback = '-'}) {
    if (val == null) return fallback;
    return val.toStringAsFixed(decimals);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: Color(0xFF0F172A)),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Kualitas Air (SPARING)',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
            ),
            Text(
              'Sensor Real-time & Verifikasi Manual',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: _accent,
              ),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: _openManualInputSheet,
            icon: const Icon(Icons.add_circle_outline_rounded, size: 17, color: _accent),
            label: const Text(
              'Input Manual',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _accent),
            ),
          ),
          IconButton(
            tooltip: 'Muat Ulang',
            icon: const Icon(Icons.refresh_rounded, color: Color(0xFF334155)),
            onPressed: () => _loadData(),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: _accentDark,
          unselectedLabelColor: const Color(0xFF64748B),
          indicatorColor: _accent,
          indicatorWeight: 2.5,
          labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          tabs: const [
            Tab(text: 'Monitoring Sensor'),
            Tab(text: 'Perbandingan & Deviasi'),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openManualInputSheet,
        backgroundColor: _accent,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.edit_note_rounded),
        label: const Text('Input Manual', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading && _data == null) {
      return const Center(child: CircularProgressIndicator(color: _accent));
    }
    if (_errorMsg != null && _data == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded, size: 48, color: Color(0xFF94A3B8)),
              const SizedBox(height: 12),
              Text(
                _errorMsg!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF475569), fontSize: 13),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => _loadData(),
                style: ElevatedButton.styleFrom(backgroundColor: _accent, foregroundColor: Colors.white),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Coba Lagi'),
              ),
            ],
          ),
        ),
      );
    }

    final data = _data!;
    return TabBarView(
      controller: _tabController,
      children: [
        _buildMonitoringTab(data),
        _buildComparisonTab(data),
      ],
    );
  }

  Widget _buildMonitoringTab(SparingDashboardData data) {
    final ph = data.phValue;
    final phOk = ph != null && ph >= 6.0 && ph <= 9.0;
    final tss = data.tssValue;
    final tssOk = tss != null && tss <= 300.0;

    return RefreshIndicator(
      color: _accent,
      onRefresh: () => _loadData(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 90),
        children: [
          // Executive SPARING Telemetry Illustration Card
          _buildSparingIllustrationCard(data),
          const SizedBox(height: 14),

          // 2x2 Live Sensor Grid
          Row(
            children: [
              Expanded(
                child: _buildSensorKpiCard(
                  title: 'pH Air',
                  value: _formatNum(ph),
                  unit: 'pH',
                  sub: 'Baku Mutu: 6.0 – 9.0\nSuhu: ${_formatNum(data.phTemp, decimals: 1)}°C',
                  icon: Icons.science_outlined,
                  color: phOk ? _accent : const Color(0xFFDC2626),
                  statusLabel: ph == null ? '-' : (phOk ? 'AMAN' : 'ALERT'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildSensorKpiCard(
                  title: 'TSS Sensor',
                  value: _formatNum(tss, decimals: 1),
                  unit: 'mg/L',
                  sub: 'Baku Mutu: < 300 mg/L\nSuhu: ${_formatNum(data.tssTemp, decimals: 1)}°C',
                  icon: Icons.blur_on_rounded,
                  color: tssOk ? const Color(0xFF0284C7) : const Color(0xFFDC2626),
                  statusLabel: tss == null ? '-' : (tssOk ? 'AMAN' : 'TINGGI'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildSensorKpiCard(
                  title: 'Debit / Flow Rate',
                  value: _formatNum(data.flowRate, decimals: 2),
                  unit: 'm³/h',
                  sub: 'Water Level: ${_formatNum(data.waterLevel, decimals: 1)}\nTotal: ${data.cumulativeFlow != null ? NumberFormat('#,##0').format(data.cumulativeFlow) : '-'}',
                  icon: Icons.water_rounded,
                  color: const Color(0xFF0D9488),
                  statusLabel: 'ONLINE',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildSensorKpiCard(
                  title: 'Mud / Lumpur',
                  value: _formatNum(data.mudValue, decimals: 2),
                  unit: 'cm',
                  sub: 'Update:\n${_formatDateTime(data.mudTime)}',
                  icon: Icons.layers_rounded,
                  color: const Color(0xFFD97706),
                  statusLabel: 'AKTIF',
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Multi-Sensor & Station Comparison Chart
          _buildMultiSensorComparisonCard(data),
          const SizedBox(height: 14),

          // Individual Sensor Trend Charts
          _buildTrendSection('Tren pH Air (Real-time)', data.phTrend, const Color(0xFF059669), 'pH', thresholdMin: 6.0, thresholdMax: 9.0),
          const SizedBox(height: 12),
          _buildTrendSection('Tren TSS (mg/L)', data.tssTrend, const Color(0xFF0284C7), 'mg/L', thresholdMax: 300),
          const SizedBox(height: 12),
          _buildTrendSection('Tren Debit / Flow Rate', data.flowTrend, const Color(0xFF0D9488), 'm³/h'),
          const SizedBox(height: 12),
          _buildTrendSection('Tren Mud Sensor', data.mudTrend, const Color(0xFFD97706), 'cm'),
          const SizedBox(height: 18),

          // SPARING Devices
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Logger SPARING Aktif',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${data.sparingDevices.where((d) => d.ph != null || d.tss != null).length} ONLINE',
                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: _accentDark),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Terakhir update: ${_formatDateTime(data.sparingDevices.where((d) => d.receivedAt != null).map((d) => d.receivedAt).firstOrNull)}',
            style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 10),
          ...data.sparingDevices.where((d) => d.ph != null || d.tss != null).map(_buildSucofindoDeviceCard),
          if (data.sparingDevices.any((d) => d.ph == null && d.tss == null)) ...[
            const SizedBox(height: 8),
            _buildStandbyLoggersCard(
              data.sparingDevices.where((d) => d.ph == null && d.tss == null).toList(),
              data.sparingDevices.where((d) => d.ph != null || d.tss != null).length,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSparingIllustrationCard(SparingDashboardData data) {
    final ph = data.phValue;
    final tss = data.tssValue;
    final flow = data.flowRate;
    final isCompliant = (ph == null || (ph >= 6.0 && ph <= 9.0)) && (tss == null || tss <= 300.0);
    final activeCount = data.sparingDevices.where((d) => d.ph != null || d.tss != null).length;

    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F172A), Color(0xFF064E3B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(color: const Color(0xFF0F172A).withValues(alpha: 0.22), blurRadius: 18, offset: const Offset(0, 6)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(color: Color(0xFF10B981), shape: BoxShape.circle),
                ),
                const SizedBox(width: 7),
                const Expanded(
                  child: Text(
                    'TELEMETRI SPARING • OUTFLOW SETTLING POND',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFF6EE7B7), letterSpacing: 0.4),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: (isCompliant ? const Color(0xFF10B981) : const Color(0xFFEF4444)).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: (isCompliant ? const Color(0xFF34D399) : const Color(0xFFFCA5A5)).withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    isCompliant ? 'BAKU MUTU AMAN' : 'PERLU TINDAKAN',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w900,
                      color: isCompliant ? const Color(0xFF6EE7B7) : const Color(0xFFFECACA),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 112,
            width: double.infinity,
            child: CustomPaint(
              painter: _SparingStationPainter(
                ph: ph,
                tss: tss,
                waterLevel: data.waterLevel,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.24),
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
            ),
            child: Row(
              children: [
                _illusMetric('pH Probe', _formatNum(ph), '', const Color(0xFF34D399)),
                _illusDivider(),
                _illusMetric('TSS Optical', _formatNum(tss, decimals: 1), 'mg/L', const Color(0xFF38BDF8)),
                _illusDivider(),
                _illusMetric('Debit Outflow', _formatNum(flow, decimals: 1), 'm³/h', const Color(0xFF2DD4BF)),
                _illusDivider(),
                _illusMetric('Station', '${activeCount + 1}', 'Aktif', const Color(0xFFFBBF24)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _illusMetric(String label, String val, String unit, Color color) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(label, style: const TextStyle(fontSize: 9.5, color: Color(0xFF94A3B8), fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          RichText(
            text: TextSpan(
              text: val,
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: color),
              children: [
                if (unit.isNotEmpty)
                  TextSpan(
                    text: ' $unit',
                    style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: Color(0xFFCBD5E1)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _illusDivider() => Container(width: 1, height: 24, color: Colors.white.withValues(alpha: 0.12));

  Widget _buildMultiSensorComparisonCard(SparingDashboardData data) {
    final activeDevices = data.sparingDevices.where((d) => d.ph != null || d.tss != null).toList();
    final stations = <({String label, double? ph, double? tss, double? debit, Color color})>[
      (label: 'Enviro Central', ph: data.phValue, tss: data.tssValue, debit: data.flowRate, color: const Color(0xFF059669)),
      for (int i = 0; i < activeDevices.length; i++)
        (
          label: activeDevices[i].location.isNotEmpty && activeDevices[i].location != '-'
              ? activeDevices[i].location
              : activeDevices[i].name,
          ph: activeDevices[i].ph,
          tss: activeDevices[i].tss,
          debit: activeDevices[i].debit,
          color: i == 0 ? const Color(0xFF0284C7) : const Color(0xFF7C3AED),
        ),
      if (data.manualEntries.isNotEmpty)
        (
          label: 'Manual (${data.manualEntries.first.location})',
          ph: data.manualEntries.first.ph,
          tss: data.manualEntries.first.tss,
          debit: data.manualEntries.first.debitOutlet,
          color: const Color(0xFFD97706),
        ),
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(color: const Color(0xFF0F172A).withValues(alpha: 0.04), blurRadius: 12, offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.multiline_chart_rounded, size: 18, color: _accent),
              const SizedBox(width: 7),
              const Expanded(
                child: Text(
                  'Komparasi Multi-Sensor & SPARING',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                ),
              ),
              _modeChip('Multi-Sensor', _chartModeIdx == 0, () => setState(() => _chartModeIdx = 0)),
              const SizedBox(width: 5),
              _modeChip('Antar SPARING', _chartModeIdx == 1, () => setState(() => _chartModeIdx = 1)),
            ],
          ),
          const SizedBox(height: 10),
          if (_chartModeIdx == 0) ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _seriesToggleChip('pH', const Color(0xFF059669), _showPhSeries, () => setState(() => _showPhSeries = !_showPhSeries)),
                _seriesToggleChip('TSS', const Color(0xFF0284C7), _showTssSeries, () => setState(() => _showTssSeries = !_showTssSeries)),
                _seriesToggleChip('Debit', const Color(0xFF0D9488), _showFlowSeries, () => setState(() => _showFlowSeries = !_showFlowSeries)),
                _seriesToggleChip('Mud', const Color(0xFFD97706), _showMudSeries, () => setState(() => _showMudSeries = !_showMudSeries)),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 118,
              width: double.infinity,
              child: CustomPaint(
                painter: _MultiSensorOverlayPainter(
                  phPoints: _showPhSeries ? data.phTrend : const [],
                  tssPoints: _showTssSeries ? data.tssTrend : const [],
                  flowPoints: _showFlowSeries ? data.flowTrend : const [],
                  mudPoints: _showMudSeries ? data.mudTrend : const [],
                ),
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Grafik overlay ternormalisasi (0–100% rentang) untuk membandingkan pola antar 4 sensor secara bersamaan.',
              style: TextStyle(fontSize: 10, color: Color(0xFF64748B)),
            ),
          ] else ...[
            ...stations.map((s) {
              final phVal = s.ph;
              final tssVal = s.tss;
              final phRatio = phVal != null ? (phVal / 14.0).clamp(0.05, 1.0) : 0.0;
              final tssRatio = tssVal != null ? (tssVal / 300.0).clamp(0.03, 1.0) : 0.0;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(width: 8, height: 8, decoration: BoxDecoration(color: s.color, shape: BoxShape.circle)),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(s.label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                        ),
                        Text(
                          'Debit: ${_formatNum(s.debit, decimals: 1)} m³/h',
                          style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        SizedBox(
                          width: 72,
                          child: Text('pH ${_formatNum(phVal)}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                        ),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: phRatio,
                              minHeight: 6,
                              backgroundColor: const Color(0xFFE2E8F0),
                              valueColor: AlwaysStoppedAnimation<Color>(s.color),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 86,
                          child: Text('TSS ${_formatNum(tssVal, decimals: 1)}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                        ),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: tssRatio,
                              minHeight: 6,
                              backgroundColor: const Color(0xFFE2E8F0),
                              valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF0284C7)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _modeChip(String label, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: active ? _accent : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: active ? Colors.white : const Color(0xFF475569)),
        ),
      ),
    );
  }

  Widget _seriesToggleChip(String label, Color color, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: active ? color.withValues(alpha: 0.14) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: active ? color : const Color(0xFFE2E8F0)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 7, height: 7, decoration: BoxDecoration(color: active ? color : const Color(0xFF94A3B8), shape: BoxShape.circle)),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: active ? color : const Color(0xFF94A3B8)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStandbyLoggersCard(List<SparingDeviceReading> standby, int onlineCount) {
    final visible = _showAllStandby ? standby : standby.take(4).toList();
    return Container(
      padding: const EdgeInsets.all(14),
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
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(9)),
                child: const Icon(Icons.pause_circle_outline_rounded, size: 17, color: Color(0xFFD97706)),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Armada Logger SPARING (Standby)',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                    ),
                    Text(
                      '$onlineCount Online • ${standby.length} Unit Siaga / Menunggu Telemetri',
                      style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: 2.35,
            ),
            itemCount: visible.length,
            itemBuilder: (ctx, i) {
              final d = visible[i];
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        Container(width: 7, height: 7, decoration: const BoxDecoration(color: Color(0xFFF59E0B), shape: BoxShape.circle)),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            d.name.isNotEmpty ? d.name : d.uid,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${d.location} • STANDBY',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              );
            },
          ),
          if (standby.length > 4) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => setState(() => _showAllStandby = !_showAllStandby),
                style: TextButton.styleFrom(
                  backgroundColor: const Color(0xFFF1F5F9),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: Text(
                  _showAllStandby ? 'Tampilkan Lebih Sedikit' : 'Lihat Semua ${standby.length} Unit Standby',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF334155)),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSensorKpiCard({
    required String title,
    required String value,
    required String unit,
    required String sub,
    required IconData icon,
    required Color color,
    required String statusLabel,
  }) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(color: color.withValues(alpha: 0.06), blurRadius: 10, offset: const Offset(0, 3)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 16, color: color),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: color),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(title, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF64748B))),
          const SizedBox(height: 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: color),
                ),
              ),
              const SizedBox(width: 4),
              Text(unit, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF64748B))),
            ],
          ),
          const SizedBox(height: 6),
          Text(sub, style: const TextStyle(fontSize: 10, height: 1.35, color: Color(0xFF64748B))),
        ],
      ),
    );
  }

  Widget _buildTrendSection(
    String title,
    List<SparingTrendPoint> points,
    Color color,
    String unit, {
    double? thresholdMin,
    double? thresholdMax,
  }) {
    double? minVal;
    double? maxVal;
    if (points.isNotEmpty) {
      minVal = points.map((e) => e.value).reduce((a, b) => a < b ? a : b);
      maxVal = points.map((e) => e.value).reduce((a, b) => a > b ? a : b);
    }

    return Container(
      padding: const EdgeInsets.all(14),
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
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                ),
              ),
              if (points.isNotEmpty)
                Text(
                  'Min ${minVal!.toStringAsFixed(1)} • Max ${maxVal!.toStringAsFixed(1)} $unit',
                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 92,
            width: double.infinity,
            child: points.length < 2
                ? const Center(child: Text('Data tren belum mencukupi', style: TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8))))
                : CustomPaint(
                    painter: _TrendLinePainter(
                      points: points,
                      color: color,
                      thresholdMin: thresholdMin,
                      thresholdMax: thresholdMax,
                    ),
                  ),
          ),
          if (points.length >= 2) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(points.first.time, style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8))),
                Text(points[points.length ~/ 2].time, style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8))),
                Text(points.last.time, style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8))),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSucofindoDeviceCard(SparingDeviceReading d) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFBBF7D0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(color: _accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.router_rounded, size: 18, color: _accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${d.name} (${d.location})', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                    Text('${d.uid} • ${_formatDateTime(d.receivedAt)}', style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B))),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: _accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
                child: const Text('ONLINE', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: _accent)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _miniChip('pH', _formatNum(d.ph)),
              _miniChip('TSS', '${_formatNum(d.tss, decimals: 1)} mg/L'),
              _miniChip('COD', _formatNum(d.cod, decimals: 1)),
              _miniChip('NH3N', _formatNum(d.nh3n, decimals: 2)),
              _miniChip('Debit', _formatNum(d.debit, decimals: 2)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniChip(String label, String val) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: RichText(
        text: TextSpan(
          children: [
            TextSpan(text: '$label: ', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
            TextSpan(text: val, style: const TextStyle(fontSize: 11.5, color: Color(0xFF0F172A), fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    );
  }

  Widget _buildComparisonTab(SparingDashboardData data) {
    final locationOptions = ['Semua', ...data.locations];

    return RefreshIndicator(
      color: _accent,
      onRefresh: () => _loadData(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 90),
        children: [
          // Location filter chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: locationOptions.map((loc) {
                final selected = _selectedLocation == loc;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(loc),
                    selected: selected,
                    selectedColor: _accent,
                    backgroundColor: Colors.white,
                    labelStyle: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : const Color(0xFF334155),
                    ),
                    onSelected: (_) {
                      setState(() => _selectedLocation = loc);
                      _loadData();
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 12),

          // Latest Comparison Highlight Card
          if (data.comparisonPh != null || data.comparisonTss != null || data.comparisonDebit != null)
            _buildLatestComparisonCard(data),
          const SizedBox(height: 16),

          Row(
            children: [
              const Expanded(
                child: Text(
                  'Riwayat Pengecekan Manual & Deviasi',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                ),
              ),
              Text(
                '${data.manualEntries.length} data',
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (data.manualEntries.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Center(
                child: Text('Belum ada data pengecekan manual untuk lokasi ini.', style: TextStyle(color: Color(0xFF64748B))),
              ),
            )
          else
            ...data.manualEntries.map((entry) => _buildManualEntryCard(entry, data)),
        ],
      ),
    );
  }

  Widget _buildLatestComparisonCard(SparingDashboardData data) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFD1FAE5)),
        boxShadow: [
          BoxShadow(color: _accent.withValues(alpha: 0.10), blurRadius: 18, offset: const Offset(0, 6)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Gradient Header
          Container(
            padding: const EdgeInsets.all(15),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF064E3B), Color(0xFF059669)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.vertical(top: Radius.circular(19)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.compare_arrows_rounded, color: Colors.white, size: 18),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Perbandingan Aktual vs Sensor',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white),
                          ),
                          Text(
                            'Analisis deviasi pengecekan manual terhadap sensor',
                            style: TextStyle(fontSize: 11, color: Color(0xFFD1FAE5)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.place_rounded, size: 13, color: Color(0xFFA7F3D0)),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          '${data.comparisonLocation ?? '-'} (${data.comparisonDate ?? '-'})',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
                        ),
                      ),
                      Text(
                        'Update: ${_formatDateTime(data.phTime)}',
                        style: const TextStyle(fontSize: 10, color: Color(0xFFD1FAE5)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                _buildComparisonMetricCard(
                  label: 'pH Air',
                  comp: data.comparisonPh,
                  unit: '',
                  warnThreshold: 0.5,
                  icon: Icons.science_outlined,
                ),
                const SizedBox(height: 10),
                _buildComparisonMetricCard(
                  label: 'TSS (Total Suspended Solid)',
                  comp: data.comparisonTss,
                  unit: 'mg/L',
                  warnThreshold: 50.0,
                  icon: Icons.blur_on_rounded,
                ),
                const SizedBox(height: 10),
                _buildComparisonMetricCard(
                  label: 'Debit Outlet',
                  comp: data.comparisonDebit,
                  unit: 'm³/h',
                  warnThreshold: 25.0,
                  icon: Icons.water_rounded,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildComparisonMetricCard({
    required String label,
    required SparingMetricComparison? comp,
    required String unit,
    required double warnThreshold,
    required IconData icon,
  }) {
    final manual = comp?.manual;
    final sensor = comp?.sensor;
    final dev = comp?.deviation;
    final devPct = comp?.deviationPct;
    final absDev = dev?.abs();
    final bool isOk = absDev != null && absDev <= warnThreshold;
    final Color devColor = absDev == null
        ? const Color(0xFF64748B)
        : (isOk ? const Color(0xFF059669) : const Color(0xFFD97706));

    final sign = (dev != null && dev > 0) ? '+' : '';
    final devText = dev == null ? '-' : '$sign${dev.toStringAsFixed(2)} $unit'.trim();
    final pctText = devPct == null ? '' : '${devPct > 0 ? '+' : ''}${devPct.toStringAsFixed(1)}%';

    double manualRatio = 0.5;
    double sensorRatio = 0.5;
    if (manual != null && sensor != null) {
      final maxVal = (manual.abs() > sensor.abs() ? manual.abs() : sensor.abs());
      if (maxVal > 0.0001) {
        manualRatio = (manual.abs() / maxVal).clamp(0.08, 1.0);
        sensorRatio = (sensor.abs() / maxVal).clamp(0.08, 1.0);
      }
    }

    return Container(
      padding: const EdgeInsets.all(12),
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
              Icon(icon, size: 16, color: _accentDark),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: devColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  absDev == null ? 'NO DATA' : (isOk ? 'SESUAI' : 'DEVIASI'),
                  style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: devColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Aktual Manual', style: TextStyle(fontSize: 10, color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(
                        manual != null ? '${manual.toStringAsFixed(2)} $unit'.trim() : '-',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: manual != null ? manualRatio : 0,
                          minHeight: 4,
                          backgroundColor: const Color(0xFFE2E8F0),
                          valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF0F172A)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFBAE6FD)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Sensor Live', style: TextStyle(fontSize: 10, color: Color(0xFF0284C7), fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(
                        sensor != null ? '${sensor.toStringAsFixed(2)} $unit'.trim() : '-',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF0284C7)),
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: sensor != null ? sensorRatio : 0,
                          minHeight: 4,
                          backgroundColor: const Color(0xFFE0F2FE),
                          valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF0284C7)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: devColor.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Selisih / Deviasi (Δ)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF334155))),
                Text(
                  pctText.isNotEmpty ? '$devText  ($pctText)' : devText,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: devColor),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildManualEntryCard(SparingManualEntry e, SparingDashboardData data) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(e.location, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: _accent)),
              ),
              const SizedBox(width: 8),
              Text(e.date, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF334155))),
              const Spacer(),
              Text(e.createdBy, style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B))),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _entryMetricBox('pH', e.ph, data.phValue, e.deviationPh, ''),
              const SizedBox(width: 8),
              _entryMetricBox('TSS', e.tss, data.tssValue, e.deviationTss, 'mg/L'),
              const SizedBox(width: 8),
              _entryMetricBox('Debit', e.debitOutlet, data.flowRate, e.deviationDebit, 'm³/h'),
            ],
          ),
          if (e.rainfall != null || e.pemakaianCao != null || (e.remarks != null && e.remarks!.isNotEmpty)) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (e.rainfall != null) _miniChip('Rainfall', '${e.rainfall} mm'),
                if (e.pemakaianCao != null) _miniChip('CaO', '${e.pemakaianCao} kg'),
                if (e.stockCao != null) _miniChip('Stok CaO', '${e.stockCao}'),
              ],
            ),
            if (e.remarks != null && e.remarks!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('Catatan: ${e.remarks}', style: const TextStyle(fontSize: 11, color: Color(0xFF475569))),
            ],
          ],
        ],
      ),
    );
  }

  Widget _entryMetricBox(String label, double? manual, double? sensor, double? dev, String unit) {
    final sign = (dev != null && dev > 0) ? '+' : '';
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF64748B))),
            const SizedBox(height: 2),
            Text(
              manual != null ? '${manual.toStringAsFixed(2)} $unit'.trim() : '-',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
            ),
            Text(
              'Sensor: ${sensor != null ? sensor.toStringAsFixed(2) : '-'}',
              style: const TextStyle(fontSize: 9.5, color: Color(0xFF0284C7)),
            ),
            Text(
              'Δ: ${dev != null ? '$sign${dev.toStringAsFixed(2)}' : '-'}',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: dev == null ? const Color(0xFF64748B) : const Color(0xFFD97706),
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _modernInputDeco({
    required String label,
    String? hint,
    String? suffixText,
    IconData? prefixIcon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      suffixText: suffixText,
      prefixIcon: prefixIcon != null ? Icon(prefixIcon, size: 18, color: const Color(0xFF64748B)) : null,
      labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF475569)),
      hintStyle: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
      suffixStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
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
        borderSide: const BorderSide(color: _accent, width: 1.6),
      ),
    );
  }

  Widget _buildSheetSectionTitle(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 15, color: _accent),
          const SizedBox(width: 6),
          Text(
            title,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Color(0xFF334155),
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDevPreviewBadge(String label, double manual, double sensor, String unit) {
    final diff = manual - sensor;
    final sign = diff >= 0 ? '+' : '';
    final pct = sensor.abs() > 0.0001 ? (diff / sensor) * 100.0 : null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFBBF7D0)),
      ),
      child: Row(
        children: [
          Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Manual ${manual.toStringAsFixed(2)} vs Sensor ${sensor.toStringAsFixed(2)} $unit'.trim(),
              style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: _accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              'Δ $sign${diff.toStringAsFixed(2)}${pct != null ? ' (${pct >= 0 ? '+' : ''}${pct.toStringAsFixed(1)}%)' : ''}',
              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: _accentDark),
            ),
          ),
        ],
      ),
    );
  }

  void _openManualInputSheet() {
    final locations = _data?.locations.isNotEmpty == true
        ? _data!.locations
        : ['SP. GARUDA 03', 'SP. GARUDA 04', 'SP. KASTURI 05', 'SP. ULIN 02'];

    String selectedLoc = (_selectedLocation != 'Semua' && locations.contains(_selectedLocation))
        ? _selectedLocation
        : locations.first;
    DateTime selectedDate = DateTime.now();

    final phCtrl = TextEditingController();
    final tssCtrl = TextEditingController();
    final debitCtrl = TextEditingController();
    final rainfallCtrl = TextEditingController();
    final caoUsageCtrl = TextEditingController();
    final stockCaoCtrl = TextEditingController();
    final stockNaohCtrl = TextEditingController();
    final stockAlumCtrl = TextEditingController();
    final remarksCtrl = TextEditingController();

    bool isSubmitting = false;
    bool showChemSection = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final parsedPh = double.tryParse(phCtrl.text.replaceAll(',', '.'));
            final parsedTss = double.tryParse(tssCtrl.text.replaceAll(',', '.'));
            final parsedDebit = double.tryParse(debitCtrl.text.replaceAll(',', '.'));

            final livePh = _data?.phValue;
            final liveTss = _data?.tssValue;
            final liveFlow = _data?.flowRate;

            return Padding(
              padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.of(ctx).viewInsets.bottom + 20),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 4.5,
                        decoration: BoxDecoration(color: const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(4)),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Header with icon & close button
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(colors: [_accentDark, _accent]),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.fact_check_rounded, color: Colors.white, size: 22),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Input Pengecekan Manual',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                              ),
                              Text(
                                'Bandingkan hasil lapangan vs sensor SPARING',
                                style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: const Icon(Icons.close_rounded, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),

                    // Live Sensor Reference Strip
                    if (livePh != null || liveTss != null || liveFlow != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0F9FF),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFBAE6FD)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.sensors_rounded, size: 16, color: Color(0xFF0284C7)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Sensor Saat Ini: pH ${_formatNum(livePh)}  •  TSS ${_formatNum(liveTss, decimals: 1)} mg/L  •  Debit ${_formatNum(liveFlow)} m³/h',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF0369A1)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),

                    // Section 1: Waktu & Titik Pantau
                    _buildSheetSectionTitle('Waktu & Titik Pantau', Icons.location_on_outlined),
                    Row(
                      children: [
                        Expanded(
                          flex: 4,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: selectedDate,
                                firstDate: DateTime(2025),
                                lastDate: DateTime(2030),
                              );
                              if (picked != null) {
                                setModalState(() => selectedDate = picked);
                              }
                            },
                            child: InputDecorator(
                              decoration: _modernInputDeco(
                                label: 'Tanggal',
                                prefixIcon: Icons.calendar_today_rounded,
                              ),
                              child: Text(
                                DateFormat('dd MMM yyyy').format(selectedDate),
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 5,
                          child: DropdownButtonFormField<String>(
                            initialValue: selectedLoc,
                            isExpanded: true,
                            decoration: _modernInputDeco(
                              label: 'Lokasi Settling Pond',
                              prefixIcon: Icons.place_outlined,
                            ),
                            items: locations
                                .map(
                                  (l) => DropdownMenuItem(
                                    value: l,
                                    child: Text(l, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setModalState(() => selectedLoc = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Section 2: Parameter Kualitas Air (2x2 spacious grid)
                    _buildSheetSectionTitle('Parameter Kualitas Air', Icons.water_drop_outlined),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: phCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: _modernInputDeco(label: 'pH Aktual', hint: '6.0 - 9.0', suffixText: 'pH'),
                            onChanged: (_) => setModalState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: tssCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: _modernInputDeco(label: 'TSS Aktual', hint: '< 300', suffixText: 'mg/L'),
                            onChanged: (_) => setModalState(() {}),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: debitCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: _modernInputDeco(label: 'Debit Outlet', hint: '0.0', suffixText: 'm³/h'),
                            onChanged: (_) => setModalState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: rainfallCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: _modernInputDeco(label: 'Curah Hujan', hint: '0.0', suffixText: 'mm'),
                          ),
                        ),
                      ],
                    ),

                    // Live deviation preview
                    if (parsedPh != null || parsedTss != null || parsedDebit != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0FDF4),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFBBF7D0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Preview Deviasi vs Sensor Saat Ini',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _accentDark),
                            ),
                            const SizedBox(height: 6),
                            if (parsedPh != null && livePh != null) ...[
                              _buildDevPreviewBadge('pH', parsedPh, livePh, ''),
                              const SizedBox(height: 6),
                            ],
                            if (parsedTss != null && liveTss != null) ...[
                              _buildDevPreviewBadge('TSS', parsedTss, liveTss, 'mg/L'),
                              const SizedBox(height: 6),
                            ],
                            if (parsedDebit != null && liveFlow != null)
                              _buildDevPreviewBadge('Debit', parsedDebit, liveFlow, 'm³/h'),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),

                    // Section 3: Collapsible Bahan Kimia
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setModalState(() => showChemSection = !showChemSection),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.science_outlined, size: 17, color: _accentDark),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Pemakaian & Stok Kimia (Opsional)',
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                              ),
                            ),
                            Text(
                              showChemSection ? 'Tutup' : 'Isi Stok',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _accent),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              showChemSection ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                              size: 18,
                              color: _accent,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (showChemSection) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: caoUsageCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: _modernInputDeco(label: 'Pemakaian CaO', hint: '0', suffixText: 'kg'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: stockCaoCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: _modernInputDeco(label: 'Stok CaO', hint: '0', suffixText: 'kg'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: stockNaohCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: _modernInputDeco(label: 'Stok NaOH', hint: '0', suffixText: 'L'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: stockAlumCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: _modernInputDeco(label: 'Stok Alum', hint: '0', suffixText: 'kg'),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),

                    // Section 4: Catatan
                    TextField(
                      controller: remarksCtrl,
                      maxLines: 2,
                      decoration: _modernInputDeco(
                        label: 'Catatan Lapangan / Remarks (Opsional)',
                        hint: 'Kondisi air, cuaca, atau tindak lanjut...',
                      ),
                    ),
                    const SizedBox(height: 18),

                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        onPressed: isSubmitting
                            ? null
                            : () async {
                                if (parsedPh == null && parsedTss == null && parsedDebit == null) {
                                  ScaffoldMessenger.of(this.context).showSnackBar(
                                    const SnackBar(content: Text('Isi minimal satu nilai (pH, TSS, atau Debit Outlet).')),
                                  );
                                  return;
                                }
                                setModalState(() => isSubmitting = true);
                                try {
                                  final profile = PreferenceService.getProfile();
                                  final createdBy = (profile?.noNik?.isNotEmpty == true)
                                      ? '${profile!.namaLengkap ?? ''} (${profile.noNik})'.trim()
                                      : (profile?.namaLengkap ?? PreferenceService.getUser() ?? 'mobile-user');

                                  await _service.submitManualEntry(
                                    date: DateFormat('yyyy-MM-dd').format(selectedDate),
                                    location: selectedLoc,
                                    ph: parsedPh,
                                    tss: parsedTss,
                                    debitOutlet: parsedDebit,
                                    rainfall: double.tryParse(rainfallCtrl.text.replaceAll(',', '.')),
                                    pemakaianCao: double.tryParse(caoUsageCtrl.text.replaceAll(',', '.')),
                                    stockCao: double.tryParse(stockCaoCtrl.text.replaceAll(',', '.')),
                                    stockNaoh: double.tryParse(stockNaohCtrl.text.replaceAll(',', '.')),
                                    stockAl2so43: double.tryParse(stockAlumCtrl.text.replaceAll(',', '.')),
                                    remarks: remarksCtrl.text.trim(),
                                    createdBy: createdBy,
                                  );

                                  if (!mounted || !ctx.mounted) return;
                                  Navigator.of(ctx).pop();
                                  ScaffoldMessenger.of(this.context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Data pengecekan manual berhasil disimpan!'),
                                      backgroundColor: _accent,
                                    ),
                                  );
                                  _tabController.animateTo(1);
                                  _loadData();
                                } catch (e) {
                                  setModalState(() => isSubmitting = false);
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(this.context).showSnackBar(
                                    SnackBar(
                                      content: Text(e.toString().replaceFirst('Exception: ', '')),
                                      backgroundColor: Colors.red.shade700,
                                    ),
                                  );
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _accent,
                          foregroundColor: Colors.white,
                          elevation: 2,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: isSubmitting
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                            : const Icon(Icons.save_rounded, size: 19),
                        label: Text(
                          isSubmitting ? 'Menyimpan...' : 'Simpan & Bandingkan dengan Sensor',
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _TrendLinePainter extends CustomPainter {
  final List<SparingTrendPoint> points;
  final Color color;
  final double? thresholdMin;
  final double? thresholdMax;

  _TrendLinePainter({
    required this.points,
    required this.color,
    this.thresholdMin,
    this.thresholdMax,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;

    double minY = points.map((e) => e.value).reduce((a, b) => a < b ? a : b);
    double maxY = points.map((e) => e.value).reduce((a, b) => a > b ? a : b);
    if ((maxY - minY).abs() < 0.001) {
      minY -= 1;
      maxY += 1;
    } else {
      final pad = (maxY - minY) * 0.15;
      minY -= pad;
      maxY += pad;
    }

    // Grid lines
    final gridPaint = Paint()
      ..color = const Color(0xFFE2E8F0)
      ..strokeWidth = 1;
    for (int i = 0; i <= 2; i++) {
      final y = size.height * (i / 2);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final path = Path();
    final fillPath = Path();

    for (int i = 0; i < points.length; i++) {
      final x = (i / (points.length - 1)) * size.width;
      final norm = (points[i].value - minY) / (maxY - minY);
      final y = size.height - (norm.clamp(0.0, 1.0) * size.height);
      if (i == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, size.height);
        fillPath.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
      if (i == points.length - 1) {
        fillPath.lineTo(x, size.height);
        fillPath.close();
      }
    }

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0.01)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fillPath, fillPaint);

    final linePaint = Paint()
      ..color = color
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, linePaint);

    // Draw latest dot
    final lastNorm = (points.last.value - minY) / (maxY - minY);
    final lastY = size.height - (lastNorm.clamp(0.0, 1.0) * size.height);
    canvas.drawCircle(Offset(size.width, lastY), 4, Paint()..color = color);
    canvas.drawCircle(Offset(size.width, lastY), 2, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _TrendLinePainter oldDelegate) {
    return oldDelegate.points != points || oldDelegate.color != color;
  }
}

class _SparingStationPainter extends CustomPainter {
  final double? ph;
  final double? tss;
  final double? waterLevel;

  _SparingStationPainter({this.ph, this.tss, this.waterLevel});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // 1. Settling Pond basin & water
    final waterTop = h * 0.44;
    final pondRight = w * 0.52;
    final waterPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFF0D9488).withValues(alpha: 0.72),
          const Color(0xFF064E3B).withValues(alpha: 0.92),
        ],
      ).createShader(Rect.fromLTWH(10, waterTop, pondRight - 10, h - waterTop - 10));

    final pondPath = Path()
      ..moveTo(10, waterTop + 4)
      ..quadraticBezierTo(w * 0.14, waterTop - 3, w * 0.28, waterTop + 3)
      ..quadraticBezierTo(w * 0.41, waterTop + 8, pondRight, waterTop + 2)
      ..lineTo(pondRight, h - 10)
      ..lineTo(10, h - 10)
      ..close();
    canvas.drawPath(pondPath, waterPaint);

    // Pond embankment outline
    final bankPaint = Paint()
      ..color = const Color(0xFF334155)
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(10, waterTop - 8), Offset(10, h - 10), bankPaint);
    canvas.drawLine(Offset(10, h - 10), Offset(w - 10, h - 10), bankPaint);

    // 2. Outflow channel pipe
    final pipeY = h * 0.62;
    final pipePaint = Paint()
      ..color = const Color(0xFF0284C7).withValues(alpha: 0.75)
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(pondRight - 2, pipeY), Offset(w * 0.86, pipeY), pipePaint);

    // Flow arrows inside pipe
    final arrowPaint = Paint()
      ..color = const Color(0xFF7DD3FC)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    for (final frac in [0.58, 0.70, 0.80]) {
      final ax = w * frac;
      canvas.drawLine(Offset(ax - 5, pipeY - 3), Offset(ax, pipeY), arrowPaint);
      canvas.drawLine(Offset(ax - 5, pipeY + 3), Offset(ax, pipeY), arrowPaint);
    }

    // 3. Sensor Probes (pH, TSS, Flowmeter, Mud)
    void drawProbe(double x, double topY, double tipY, Color c) {
      canvas.drawLine(Offset(x, topY), Offset(x, tipY), Paint()..color = const Color(0xFF94A3B8)..strokeWidth = 2);
      canvas.drawCircle(Offset(x, tipY), 4.5, Paint()..color = c);
      canvas.drawCircle(Offset(x, tipY), 2, Paint()..color = Colors.white);
    }

    drawProbe(w * 0.18, h * 0.28, waterTop + 20, const Color(0xFF10B981)); // pH
    drawProbe(w * 0.34, h * 0.28, waterTop + 26, const Color(0xFF38BDF8)); // TSS
    drawProbe(w * 0.46, h * 0.32, h - 16, const Color(0xFFF59E0B)); // Mud
    drawProbe(w * 0.68, h * 0.34, pipeY, const Color(0xFF2DD4BF)); // Flowmeter

    // 4. KLHK Telemetry Gateway Tower (right)
    final tx = w * 0.90;
    final towerPaint = Paint()
      ..color = const Color(0xFFCBD5E1)
      ..strokeWidth = 2.2;
    canvas.drawLine(Offset(tx - 6, h - 10), Offset(tx, h * 0.24), towerPaint);
    canvas.drawLine(Offset(tx + 6, h - 10), Offset(tx, h * 0.24), towerPaint);
    canvas.drawCircle(Offset(tx, h * 0.22), 4, Paint()..color = const Color(0xFF10B981));

    // Signal arcs
    final arcPaint = Paint()
      ..color = const Color(0xFF34D399).withValues(alpha: 0.7)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    for (final r in [9.0, 15.0]) {
      canvas.drawArc(
        Rect.fromCircle(center: Offset(tx, h * 0.22), radius: r),
        -2.5,
        1.9,
        false,
        arcPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SparingStationPainter oldDelegate) =>
      oldDelegate.ph != ph || oldDelegate.tss != tss || oldDelegate.waterLevel != waterLevel;
}

class _MultiSensorOverlayPainter extends CustomPainter {
  final List<SparingTrendPoint> phPoints;
  final List<SparingTrendPoint> tssPoints;
  final List<SparingTrendPoint> flowPoints;
  final List<SparingTrendPoint> mudPoints;

  _MultiSensorOverlayPainter({
    required this.phPoints,
    required this.tssPoints,
    required this.flowPoints,
    required this.mudPoints,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = const Color(0xFFE2E8F0)
      ..strokeWidth = 1;
    for (int i = 0; i <= 3; i++) {
      final y = size.height * (i / 3);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    void drawNormalizedSeries(List<SparingTrendPoint> pts, Color color) {
      if (pts.length < 2) return;
      double minV = pts.map((e) => e.value).reduce((a, b) => a < b ? a : b);
      double maxV = pts.map((e) => e.value).reduce((a, b) => a > b ? a : b);
      if ((maxV - minV).abs() < 0.001) {
        minV -= 1;
        maxV += 1;
      }
      final path = Path();
      for (int i = 0; i < pts.length; i++) {
        final x = (i / (pts.length - 1)) * size.width;
        final norm = ((pts[i].value - minV) / (maxV - minV)).clamp(0.0, 1.0);
        final y = size.height - (norm * (size.height - 12)) - 6;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = 2.2
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      final lastNorm = ((pts.last.value - minV) / (maxV - minV)).clamp(0.0, 1.0);
      final lastY = size.height - (lastNorm * (size.height - 12)) - 6;
      canvas.drawCircle(Offset(size.width, lastY), 3.5, Paint()..color = color);
    }

    drawNormalizedSeries(phPoints, const Color(0xFF059669));
    drawNormalizedSeries(tssPoints, const Color(0xFF0284C7));
    drawNormalizedSeries(flowPoints, const Color(0xFF0D9488));
    drawNormalizedSeries(mudPoints, const Color(0xFFD97706));
  }

  @override
  bool shouldRepaint(covariant _MultiSensorOverlayPainter oldDelegate) => true;
}
