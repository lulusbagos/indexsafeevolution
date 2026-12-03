import 'package:flutter/material.dart';
import '../../services/slope_stability_service.dart';

class SlopeStabilityPage extends StatefulWidget {
  const SlopeStabilityPage({super.key});

  @override
  State<SlopeStabilityPage> createState() => _SlopeStabilityPageState();
}

class _SlopeStabilityPageState extends State<SlopeStabilityPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  SlopeDisplay5Data? _data;
  bool _loading = true;
  bool _refreshing = false;
  String? _error;
  String _statusFilter = 'ALL'; // ALL, CRITICAL, WARNING, NORMAL
  String _coordQuery = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadData();
  }

  @override
  void dispose() {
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
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Slope Stability Radar',
              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
            ),
            Text(
              'Extensometer Lereng • WEB MBS Display 5',
              style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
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
                  strokeWidth: 2,
                  color: Color(0xFF38BDF8),
                ),
              ),
            )
          else
            IconButton(
              tooltip: 'Scan & Refresh Data',
              icon: const Icon(Icons.radar_rounded, color: Color(0xFF38BDF8)),
              onPressed: () => _loadData(forceRefresh: true),
            ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: const Color(0xFFF97316),
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: const Color(0xFF94A3B8),
          labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          tabs: const [
            Tab(text: 'Unit & Sensor'),
            Tab(text: 'AI Prediksi'),
            Tab(text: 'Alert & Koordinat'),
          ],
        ),
      ),
      body: _loading
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: Color(0xFFEA580C)),
                  SizedBox(height: 12),
                  Text(
                    'Memuat telemetri Extensometer Display 5...',
                    style: TextStyle(color: Color(0xFF475569), fontSize: 13),
                  ),
                ],
              ),
            )
          : _error != null && _data == null
              ? _buildErrorState()
              : Column(
                  children: [
                    _buildTopBanner(),
                    Expanded(
                      child: TabBarView(
                        controller: _tabController,
                        children: [
                          _buildDevicesTab(),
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
      color: const Color(0xFF0F172A),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: alarmActive
                  ? const Color(0xFFDC2626).withValues(alpha: 0.18)
                  : const Color(0xFF059669).withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: alarmActive
                    ? const Color(0xFFEF4444).withValues(alpha: 0.6)
                    : const Color(0xFF10B981).withValues(alpha: 0.5),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  alarmActive ? Icons.warning_amber_rounded : Icons.verified_user_rounded,
                  color: alarmActive ? const Color(0xFFFCA5A5) : const Color(0xFF6EE7B7),
                  size: 22,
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
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Sync: ${sum.latestSync} (${sum.minutesSinceSync} mnt lalu) • Threshold: ${data.displacementThresholdMm.toStringAsFixed(0)} mm',
                        style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 10.5),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: statusColor,
                    borderRadius: BorderRadius.circular(6),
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
              _kpiBox('Unit', '${sum.totalDevices}', '${sum.totalSensors} Sensor', const Color(0xFF38BDF8)),
              const SizedBox(width: 8),
              _kpiBox('Normal', '${sum.normalCount}', 'Aman', const Color(0xFF34D399)),
              const SizedBox(width: 8),
              _kpiBox('Warning', '${sum.warningCount}', 'Waspada', const Color(0xFFFBBF24)),
              const SizedBox(width: 8),
              _kpiBox('Critical', '${sum.criticalCount}', '> ${data.displacementThresholdMm.toInt()}mm', const Color(0xFFF87171)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _kpiBox(String label, String value, String sub, Color accent) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: accent.withValues(alpha: 0.3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: TextStyle(color: accent, fontSize: 17, fontWeight: FontWeight.w900),
            ),
            Text(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 9.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDevicesTab() {
    final data = _data!;
    final comp = data.comparison;
    final devices = data.devices.where((d) {
      if (_statusFilter == 'ALL') return true;
      return d.status.toUpperCase() == _statusFilter;
    }).toList();

    return RefreshIndicator(
      onRefresh: () => _loadData(forceRefresh: true),
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // Scan comparison card
          Container(
            padding: const EdgeInsets.all(12),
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
                    const Icon(Icons.compare_arrows_rounded, size: 18, color: Color(0xFF0284C7)),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        'Perbandingan Scan Terakhir',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                      ),
                    ),
                    Text(
                      'Scan: ${comp.lastScanTime}',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  comp.summaryText,
                  style: const TextStyle(fontSize: 12, color: Color(0xFF334155)),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _miniTag('Naik: ${comp.sensorsMovingUp}', const Color(0xFFEA580C)),
                    const SizedBox(width: 6),
                    _miniTag('Turun: ${comp.sensorsMovingDown}', const Color(0xFF0284C7)),
                    const SizedBox(width: 6),
                    _miniTag('Stabil: ${comp.sensorsStable}', const Color(0xFF059669)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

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
                    selectedColor: const Color(0xFF0F172A),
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
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 5,
                backgroundColor: const Color(0xFFE2E8F0),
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
                Text(
                  '${sensor.movementTrend} (Δ ${sensor.deltaPreviousScan.toStringAsFixed(1)})',
                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Color(0xFF475569)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showSensorDetail(SlopeDevice device, SlopeSensor s) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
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
                        s.sensorName,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        '${device.deviceName} • ${s.extensoId}',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _statusBg(s.alertStatus),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    s.alertStatus,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: _statusColor(s.alertStatus),
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 22),
            _detailRow('Nilai Terakhir', '${s.latestValue} ${s.unitSuffix}'),
            _detailRow('Baseline', '${s.baselineValue} ${s.unitSuffix}'),
            _detailRow('Akumulatif Displacement', '${s.accumulativeDisplacement} mm'),
            _detailRow('Kecepatan (Velocity)', '${s.velocityPerHour} mm/jam  |  ${s.velocityPerDay} mm/hari'),
            _detailRow('Threshold Batas', '${s.thresholdAccumulative} mm'),
            _detailRow('Area / Lokasi', '${s.area} / ${s.locationCoord}'),
            if (s.coordinateN != null && s.coordinateE != null)
              _detailRow('Koordinat (N / E)', '${s.coordinateN!.toStringAsFixed(0)} / ${s.coordinateE!.toStringAsFixed(0)}'),
            _detailRow('Update Terakhir', '${s.latestTs} (${s.minutesSinceLastReading} mnt lalu)'),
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
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: riskColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Center(
                      child: Text(
                        ai.riskScore.toStringAsFixed(0),
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: riskColor),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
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
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Rekomendasi Geoteknik AI',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      ai.aiRecommendation,
                      style: const TextStyle(fontSize: 12, color: Color(0xFF334155), height: 1.4),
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
          const Text('Tidak ada alert terbaru.', style: TextStyle(color: Color(0xFF64748B)))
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
                    backgroundColor: const Color(0xFF0F172A),
                    child: Text(
                      '${c.no}',
                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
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
}
