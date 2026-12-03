import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../services/weighbridge_service.dart';

class JembatanTimbangPage extends StatefulWidget {
  const JembatanTimbangPage({super.key});

  @override
  State<JembatanTimbangPage> createState() => _JembatanTimbangPageState();
}

class _JembatanTimbangPageState extends State<JembatanTimbangPage> with SingleTickerProviderStateMixin {
  static const Color _accent = Color(0xFF059669);
  static const Color _accentDark = Color(0xFF064E3B);

  final WeighbridgeService _service = WeighbridgeService();
  late TabController _tabController;
  Timer? _autoRefreshTimer;

  DateTime _selectedDate = DateTime.now();
  bool _isLoading = true;
  String? _errorMsg;
  WeighbridgeDashboardData? _data;

  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadData();
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted) _loadData(silent: true);
    });
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData({bool silent = false, bool forceRefresh = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _errorMsg = null;
      });
    }
    try {
      final dateStr = DateFormat('yyyy-MM-dd').format(_selectedDate);
      final res = await _service.getDashboard(date: dateStr, refresh: forceRefresh);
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

  String _formatTon(double val) {
    return NumberFormat('#,##0.00').format(val);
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
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Jembatan Timbang Port',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
            ),
            Text(
              'Laporan: ${DateFormat('dd MMM yyyy').format(_selectedDate)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: _accent),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Pilih Tanggal',
            icon: const Icon(Icons.calendar_month_rounded, color: _accent),
            onPressed: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _selectedDate,
                firstDate: DateTime(2024),
                lastDate: DateTime.now().add(const Duration(days: 1)),
              );
              if (picked != null) {
                setState(() => _selectedDate = picked);
                _loadData();
              }
            },
          ),
          IconButton(
            tooltip: 'Segarkan',
            icon: const Icon(Icons.refresh_rounded, color: Color(0xFF334155)),
            onPressed: () => _loadData(forceRefresh: true),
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
            Tab(text: 'Ilustrasi & Report'),
            Tab(text: 'Log Transaksi'),
          ],
        ),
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
              Text(_errorMsg!, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF475569), fontSize: 13)),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => _loadData(forceRefresh: true),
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
        _buildReportTab(data),
        _buildTransactionsTab(data),
      ],
    );
  }

  Widget _buildReportTab(WeighbridgeDashboardData data) {
    return RefreshIndicator(
      color: _accent,
      onRefresh: () => _loadData(forceRefresh: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
        children: [
          // 1. Live Weighbridge Illustration Card
          _buildWeighbridgeIllustrationCard(data.latestWeighing),
          const SizedBox(height: 14),

          // 2. KPI 2x2 Summary
          Row(
            children: [
              Expanded(
                child: _kpiCard(
                  'Total Tonase Net',
                  _formatTon(data.totalNetTon),
                  'TON',
                  Icons.scale_rounded,
                  _accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _kpiCard(
                  'Total Ritase',
                  NumberFormat('#,##0').format(data.totalTrips),
                  'TRIPS',
                  Icons.local_shipping_rounded,
                  const Color(0xFF0284C7),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _kpiCard(
                  'Rata-rata / Ritase',
                  _formatTon(data.avgNetPerTrip),
                  'TON/TRIP',
                  Icons.analytics_outlined,
                  const Color(0xFFD97706),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _kpiCard(
                  'Unit Truk Aktif',
                  '${data.activeTrucks}',
                  'UNIT',
                  Icons.fire_truck_outlined,
                  const Color(0xFF7C3AED),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 3. Hourly Production Bar Chart
          _buildHourlyChartCard(data.hourlyTrend),
          const SizedBox(height: 14),

          // 4. Contractor Breakdown
          if (data.byContractor.isNotEmpty) ...[
            _buildGroupCard(
              title: 'Produksi per Kontraktor',
              icon: Icons.business_rounded,
              items: data.byContractor,
              showShare: true,
              barColor: _accent,
            ),
            const SizedBox(height: 14),
          ],

          // 5. Scale & Dumping Breakdown
          if (data.byScale.isNotEmpty) ...[
            _buildGroupCard(
              title: 'Produksi per Timbangan (Scale)',
              icon: Icons.monitor_weight_outlined,
              items: data.byScale,
              showShare: false,
              barColor: const Color(0xFF0284C7),
            ),
            const SizedBox(height: 14),
          ],

          if (data.byDumping.isNotEmpty)
            _buildGroupCard(
              title: 'Distribusi Tujuan Dumping',
              icon: Icons.warehouse_outlined,
              items: data.byDumping,
              showShare: false,
              barColor: const Color(0xFFD97706),
            ),
        ],
      ),
    );
  }

  Widget _buildWeighbridgeIllustrationCard(WeighbridgeTransaction? latest) {
    final netText = latest != null ? _formatTon(latest.netWeight) : '0.00';
    final grossText = latest != null ? _formatTon(latest.grossWeight) : '0.00';
    final tareText = latest != null ? _formatTon(latest.tareWeight) : '0.00';

    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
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
          // Top Live Status & Digital LED Display
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(color: Color(0xFF10B981), shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    'LIVE WEIGHBRIDGE PORT',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFF34D399), letterSpacing: 0.8),
                  ),
                ),
                Text(
                  latest != null ? _formatDateTime(latest.enteredDate) : '-',
                  style: const TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8)),
                ),
              ],
            ),
          ),

          // LED Weight Signboard + Unit Info
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF020617),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.45)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('NET WEIGHT (TERAKHIR)', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFF94A3B8), letterSpacing: 0.5)),
                        const SizedBox(height: 2),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              netText,
                              style: const TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF34D399),
                                fontFamily: 'monospace',
                              ),
                            ),
                            const SizedBox(width: 5),
                            const Text('TON', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF34D399))),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD97706).withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          latest?.vehicleName ?? '-',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Color(0xFFFBBF24)),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${latest?.scaleName ?? 'Scale'} • ${latest?.source ?? '-'} → ${latest?.dumping ?? '-'}',
                        style: const TextStyle(fontSize: 10, color: Color(0xFFCBD5E1)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Custom Vector Illustration: Double-Long Coal Hauler on Weighbridge
          SizedBox(
            height: 122,
            width: double.infinity,
            child: CustomPaint(
              painter: _WeighbridgeIllustrationPainter(),
            ),
          ),

          // Bottom Gross / Tare / Contractor Strip
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.06),
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
            ),
            child: Row(
              children: [
                _ledSubStat('GROSS', '$grossText T'),
                const SizedBox(width: 14),
                _ledSubStat('TARE', '$tareText T'),
                const Spacer(),
                Flexible(
                  child: Text(
                    latest?.accountName ?? '-',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFFE2E8F0)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _ledSubStat(String label, String val) {
    return Row(
      children: [
        Text('$label: ', style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8), fontWeight: FontWeight.w600)),
        Text(val, style: const TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.w800)),
      ],
    );
  }

  Widget _kpiCard(String title, String value, String unit, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(13),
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
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
                child: Icon(icon, size: 16, color: color),
              ),
              const Spacer(),
              Text(unit, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: color)),
            ],
          ),
          const SizedBox(height: 10),
          Text(title, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF64748B))),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: color),
          ),
        ],
      ),
    );
  }

  Widget _buildHourlyChartCard(List<WeighbridgeHourly> hourly) {
    double maxTon = 1;
    if (hourly.isNotEmpty) {
      maxTon = hourly.map((e) => e.netTon).reduce((a, b) => a > b ? a : b);
      if (maxTon <= 0) maxTon = 1;
    }

    return Container(
      padding: const EdgeInsets.all(15),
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
              const Icon(Icons.bar_chart_rounded, size: 18, color: _accent),
              const SizedBox(width: 6),
              const Expanded(
                child: Text('Tonase Timbangan per Jam', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
              ),
              if (hourly.isNotEmpty)
                Text('${hourly.length} jam aktif', style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B))),
            ],
          ),
          const SizedBox(height: 14),
          if (hourly.isEmpty)
            const SizedBox(
              height: 80,
              child: Center(child: Text('Belum ada data timbangan pada tanggal ini.', style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)))),
            )
          else
            SizedBox(
              height: 120,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: hourly.map((h) {
                    final ratio = (h.netTon / maxTon).clamp(0.08, 1.0);
                    return Container(
                      width: 38,
                      margin: const EdgeInsets.only(right: 6),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            h.netTon >= 1000 ? '${(h.netTon / 1000).toStringAsFixed(1)}k' : h.netTon.toStringAsFixed(0),
                            style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: Color(0xFF475569)),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            width: 18,
                            height: 70 * ratio,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [_accentDark, _accent],
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                              ),
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(h.hour.substring(0, 2), style: const TextStyle(fontSize: 9.5, color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildGroupCard({
    required String title,
    required IconData icon,
    required List<WeighbridgeGroupStat> items,
    required bool showShare,
    required Color barColor,
  }) {
    double maxTon = 1;
    if (items.isNotEmpty) {
      maxTon = items.map((e) => e.netTon).reduce((a, b) => a > b ? a : b);
      if (maxTon <= 0) maxTon = 1;
    }

    return Container(
      padding: const EdgeInsets.all(15),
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
              Icon(icon, size: 18, color: barColor),
              const SizedBox(width: 6),
              Text(title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
            ],
          ),
          const SizedBox(height: 12),
          ...items.map((it) {
            final ratio = (it.netTon / maxTon).clamp(0.05, 1.0);
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                      ),
                      Text(
                        '${_formatTon(it.netTon)} T (${it.trips}x)${showShare ? ' • ${it.sharePct.toStringAsFixed(1)}%' : ''}',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: barColor),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 6,
                      backgroundColor: const Color(0xFFF1F5F9),
                      valueColor: AlwaysStoppedAnimation<Color>(barColor),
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

  Widget _buildTransactionsTab(WeighbridgeDashboardData data) {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = q.isEmpty
        ? data.recentTransactions
        : data.recentTransactions.where((t) {
            return t.vehicleName.toLowerCase().contains(q) ||
                t.transactionNumber.toLowerCase().contains(q) ||
                t.accountName.toLowerCase().contains(q) ||
                t.dumping.toLowerCase().contains(q);
          }).toList();

    return RefreshIndicator(
      color: _accent,
      onRefresh: () => _loadData(forceRefresh: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
        children: [
          TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() => _searchQuery = v),
            decoration: InputDecoration(
              hintText: 'Cari unit truk, no. transaksi, atau kontraktor...',
              hintStyle: const TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8)),
              prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFF64748B)),
              filled: true,
              fillColor: Colors.white,
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
            ),
          ),
          const SizedBox(height: 12),
          if (filtered.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('Tidak ada transaksi timbangan yang cocok.', style: TextStyle(color: Color(0xFF64748B)))),
            )
          else
            ...filtered.map((t) {
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(13),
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
                          decoration: BoxDecoration(color: const Color(0xFF0F172A), borderRadius: BorderRadius.circular(6)),
                          child: Text(t.vehicleName, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFFFBBF24))),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(t.transactionNumber, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF334155))),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: _accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                          child: Text('${_formatTon(t.netWeight)} T', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: _accent)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(t.accountName, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF475569))),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text('Gross: ${_formatTon(t.grossWeight)}', style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B))),
                        const SizedBox(width: 10),
                        Text('Tare: ${_formatTon(t.tareWeight)}', style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B))),
                        const Spacer(),
                        Text('${t.source} → ${t.dumping}', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF0284C7))),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text('${t.scaleName} • Op: ${t.operatorWb}', style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8))),
                        const Spacer(),
                        Text(_formatDateTime(t.enteredDate), style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8))),
                      ],
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

/// Custom vector illustration of a Double-Long Coal Hauling Truck on a Weighbridge Platform
class _WeighbridgeIllustrationPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // 1. Ground & Concrete Weighbridge Base
    final deckY = h * 0.78;
    final groundPaint = Paint()..color = const Color(0xFF334155);
    canvas.drawRect(Rect.fromLTWH(0, deckY + 8, w, h - deckY - 8), groundPaint);

    // Weighbridge Platform Deck (center)
    final deckLeft = w * 0.08;
    final deckRight = w * 0.92;
    final deckPaint = Paint()..color = const Color(0xFF475569);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTRB(deckLeft, deckY, deckRight, deckY + 9), const Radius.circular(3)),
      deckPaint,
    );

    // Load-cell sensor lights under deck
    final sensorPaint = Paint()..color = const Color(0xFF10B981);
    for (final frac in [0.16, 0.38, 0.62, 0.84]) {
      canvas.drawCircle(Offset(w * frac, deckY + 11), 3.2, sensorPaint);
    }

    // 2. Coal Mounds in Trailer 1 & Trailer 2
    final coalPaint = Paint()..color = const Color(0xFF0F172A);
    final t1Left = w * 0.14;
    final t1Right = w * 0.42;
    final t2Left = w * 0.44;
    final t2Right = w * 0.70;
    final bodyTop = deckY - 36;
    final bodyBottom = deckY - 12;

    final coal1 = Path()
      ..moveTo(t1Left + 4, bodyTop)
      ..quadraticBezierTo((t1Left + t1Right) / 2, bodyTop - 16, t1Right - 4, bodyTop)
      ..close();
    canvas.drawPath(coal1, coalPaint);

    final coal2 = Path()
      ..moveTo(t2Left + 4, bodyTop)
      ..quadraticBezierTo((t2Left + t2Right) / 2, bodyTop - 16, t2Right - 4, bodyTop)
      ..close();
    canvas.drawPath(coal2, coalPaint);

    // 3. Trailers (Double Long)
    final trailerPaint = Paint()..color = const Color(0xFFF59E0B);
    final trailerStripe = Paint()..color = const Color(0xFFD97706);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTRB(t1Left, bodyTop, t1Right, bodyBottom), const Radius.circular(4)),
      trailerPaint,
    );
    canvas.drawRect(Rect.fromLTRB(t1Left, bodyBottom - 5, t1Right, bodyBottom), trailerStripe);

    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTRB(t2Left, bodyTop, t2Right, bodyBottom), const Radius.circular(4)),
      trailerPaint,
    );
    canvas.drawRect(Rect.fromLTRB(t2Left, bodyBottom - 5, t2Right, bodyBottom), trailerStripe);

    // Hitch bar between trailers & tractor
    final chassisPaint = Paint()
      ..color = const Color(0xFF94A3B8)
      ..strokeWidth = 3;
    canvas.drawLine(Offset(t1Right, bodyBottom - 3), Offset(t2Left, bodyBottom - 3), chassisPaint);
    canvas.drawLine(Offset(t2Right, bodyBottom - 3), Offset(w * 0.73, bodyBottom - 3), chassisPaint);

    // 4. Tractor Head (Cab)
    final cabLeft = w * 0.72;
    final cabRight = w * 0.87;
    final cabPath = Path()
      ..moveTo(cabLeft, bodyBottom)
      ..lineTo(cabLeft, bodyTop - 4)
      ..lineTo(cabLeft + (cabRight - cabLeft) * 0.62, bodyTop - 4)
      ..lineTo(cabRight - 4, bodyTop + 10)
      ..lineTo(cabRight, bodyTop + 12)
      ..lineTo(cabRight, bodyBottom)
      ..close();
    canvas.drawPath(cabPath, Paint()..color = const Color(0xFFE2E8F0));

    // Cab Windshield
    final glassPath = Path()
      ..moveTo(cabLeft + (cabRight - cabLeft) * 0.45, bodyTop)
      ..lineTo(cabLeft + (cabRight - cabLeft) * 0.60, bodyTop)
      ..lineTo(cabRight - 7, bodyTop + 10)
      ..lineTo(cabLeft + (cabRight - cabLeft) * 0.45, bodyTop + 10)
      ..close();
    canvas.drawPath(glassPath, Paint()..color = const Color(0xFF38BDF8));

    // Headlight glow
    canvas.drawCircle(Offset(cabRight - 1, bodyBottom - 6), 3, Paint()..color = const Color(0xFFFDE047));

    // 5. Wheels
    final tirePaint = Paint()..color = const Color(0xFF020617);
    final rimPaint = Paint()..color = const Color(0xFFCBD5E1);
    for (final wx in [0.18, 0.24, 0.37, 0.48, 0.54, 0.66, 0.75, 0.83]) {
      final cx = w * wx;
      final cy = deckY - 6;
      canvas.drawCircle(Offset(cx, cy), 6.5, tirePaint);
      canvas.drawCircle(Offset(cx, cy), 2.8, rimPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
