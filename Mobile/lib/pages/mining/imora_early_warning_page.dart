import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/imora_service.dart';

class ImoraEarlyWarningPage extends StatefulWidget {
  const ImoraEarlyWarningPage({super.key});

  @override
  State<ImoraEarlyWarningPage> createState() => _ImoraEarlyWarningPageState();
}

class _ImoraEarlyWarningPageState extends State<ImoraEarlyWarningPage> {
  final ImoraService _imoraService = ImoraService();

  bool _isLoading = true;
  String? _errorMessage;
  ImoraDashboardData? _data;
  Timer? _autoRefreshTimer;

  // Search & Filter Stasiun
  String _searchQuery = '';
  String _selectedFilter = 'Semua';
  final TextEditingController _searchCtrl = TextEditingController();

  // Expanded Station for detail breakdown
  String? _expandedStationName;

  @override
  void initState() {
    super.initState();
    _loadData();
    // Auto-refresh telemetri secara berkala setiap 3 menit (real-time background sync)
    _autoRefreshTimer = Timer.periodic(const Duration(minutes: 3), (_) {
      if (mounted) _loadData(silent: true);
    });
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final res = await _imoraService.getDashboardData();
      if (mounted) {
        setState(() {
          _data = res;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          if (!silent || _data == null) {
            _errorMessage = e.toString().replaceAll('Exception: ', '');
          }
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Color(0xFF0F172A), size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A),
                borderRadius: BorderRadius.circular(8),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF0284C7).withValues(alpha: 0.25),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(4),
              child: Image.asset(
                'assets/images/imora-logo.png',
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.cloud_queue_rounded,
                  color: Color(0xFF38BDF8),
                  size: 20,
                ),
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'IMORA Early Warning',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF0F172A),
                      letterSpacing: -0.3,
                    ),
                  ),
                  Text(
                    'Indexim Mining Online Rainfall Assessment',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsets.symmetric(vertical: 14),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFDCFCE7),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFF86EFAC)),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.circle, color: Color(0xFF16A34A), size: 6),
                SizedBox(width: 4),
                Text(
                  'LIVE WITA',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF15803D),
                    letterSpacing: 0.4,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Color(0xFF0D9488), size: 22),
            tooltip: 'Segarkan Telemetri',
            onPressed: () {
              HapticFeedback.lightImpact();
              _loadData();
            },
          ),
          const SizedBox(width: 4),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: Color(0xFFF1F5F9)),
        ),
      ),
      body: _isLoading
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(
                    color: Color(0xFF0284C7),
                    strokeWidth: 3,
                  ),
                  SizedBox(height: 16),
                  Text(
                    'Memuat telemetri cuaca 19 stasiun...',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
                  ),
                ],
              ),
            )
          : _errorMessage != null
              ? _buildErrorView()
              : _buildContentView(_data!),
    );
  }

  Widget _buildErrorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                color: Color(0xFFFEE2E2),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.cloud_off_rounded, color: Color(0xFFDC2626), size: 40),
            ),
            const SizedBox(height: 16),
            const Text(
              'Gagal Memuat Data IMORA',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
            ),
            const SizedBox(height: 6),
            Text(
              _errorMessage ?? 'Terjadi kendala saat menyambungkan ke server telemetri cuaca.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 18),
            ElevatedButton.icon(
              onPressed: _loadData,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Coba Lagi', style: TextStyle(fontWeight: FontWeight.w700)),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0D9488),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContentView(ImoraDashboardData d) {
    return RefreshIndicator(
      onRefresh: _loadData,
      color: const Color(0xFF0284C7),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
        children: [
          // 1. SMART RAIN WARNING & EARLY WARNING BANNER
          _buildSmartRainWarningBanner(d),
          const SizedBox(height: 12),

          // 2. HUD 3-METRIC STATS
          _buildHudGrid(d),
          const SizedBox(height: 14),

          // 3. 24-HOUR HOURLY RAIN & WEATHER TIMELINE
          _build24HourTimeline(d),
          const SizedBox(height: 18),

          // 4. 19 STASIUN PANTAU LAPANGAN
          _buildStationSection(d),
        ],
      ),
    );
  }

  // ==========================================
  // 1. SMART RAIN WARNING & EARLY WARNING BANNER
  // Memberi informasi akurat ketika ada kemungkinan hujan
  // ==========================================
  Widget _buildSmartRainWarningBanner(ImoraDashboardData d) {
    final bool isRainingNow = d.maxRainNow > 0;
    final bool hasRainForecast = d.siteMaxProbToday >= 40 || isRainingNow;

    // Cari jam berapa kemungkinan hujan berikutnya
    String nextRainTimeText = '';
    double nextRainAmount = 0.0;
    int nextRainProb = 0;

    for (final hour in d.hourlyTimeline) {
      final double precip = ((hour['precipitation'] ?? hour['maxRain']) as num?)?.toDouble() ?? 0.0;
      final int prob = ((hour['precipitation_probability'] ?? hour['maxProb']) as num?)?.toInt() ?? 0;
      if (precip > 0.1 || prob >= 45) {
        final DateTime dt = hour['time'] is DateTime
            ? hour['time'] as DateTime
            : DateTime.tryParse(hour['time']?.toString() ?? '') ?? DateTime.now();
        nextRainTimeText = '${dt.hour.toString().padLeft(2, '0')}:00 WITA';
        nextRainAmount = precip;
        nextRainProb = prob;
        break;
      }
    }

    if (isRainingNow) {
      // Kondisi Hujan Sedang Terjadi
      return Container(
        decoration: BoxDecoration(
          color: const Color(0xFFFEF2F2),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFFECACA), width: 1.5),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0C000000),
              blurRadius: 10,
              offset: Offset(0, 3),
            ),
          ],
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF87171).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.thunderstorm_rounded, color: Color(0xFFDC2626), size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDC2626),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'PERINGATAN HUJAN AKTIF',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            'Update: ${_formatTime(d.lastUpdated)} WITA',
                            style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8), fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Curah Hujan ${d.maxRainNow.toStringAsFixed(1)} mm/jam di ${d.maxRainNowLocation}',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF991B1B),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Text(
              'Perhatian Pengawas & Operator: Hujan sedang berlangsung di beberapa titik tambang. Waspadai jalan hauling licin, periksa kapasitas pompa dewatering, dan batasi manuver di turunan pit jika visibilitas berkurang.',
              style: TextStyle(fontSize: 11.5, color: Color(0xFF7F1D1D), height: 1.4),
            ),
          ],
        ),
      );
    } else if (hasRainForecast) {
      // Kondisi Ada Potensi Hujan Dalam Beberapa Jam Ke Depan
      return Container(
        decoration: BoxDecoration(
          color: const Color(0xFFFFFBEB),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFFDE68A), width: 1.5),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0A000000),
              blurRadius: 10,
              offset: Offset(0, 3),
            ),
          ],
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFBBF24).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.umbrella_rounded, color: Color(0xFFD97706), size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFD97706),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'POTENSI HUJAN HARI INI',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            'Update: ${_formatTime(d.lastUpdated)} WITA',
                            style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8), fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Peluang ${d.siteMaxProbToday}% di ${d.siteMaxProbLocation}',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF92400E),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              nextRainTimeText.isNotEmpty
                  ? 'Prakiraan: Terindikasi kemungkinan hujan mulai sekitar $nextRainTimeText ($nextRainProb%, estimasi ~$nextRainAmount mm). Persiapkan kesiapsiagaan pompa air dan pantau kondisi lereng tambang.'
                  : 'Prakiraan: Terindikasi potensi hujan lokal di area tambang (${d.siteMaxProbLocation}) dengan probabilitas puncak ${d.siteMaxProbToday}%. Operasional saat ini masih kondusif.',
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF78350F), height: 1.4),
            ),
          ],
        ),
      );
    } else {
      // Kondisi Kering & Aman
      return Container(
        decoration: BoxDecoration(
          color: const Color(0xFFF0FDF4),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFBBF7D0), width: 1.2),
          boxShadow: const [
            BoxShadow(
              color: Color(0x06000000),
              blurRadius: 10,
              offset: Offset(0, 3),
            ),
          ],
        ),
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF4ADE80).withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.wb_sunny_rounded, color: Color(0xFF16A34A), size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF16A34A),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          'KONDISI SITE AMAN & NIRHUJAN',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'Update: ${_formatTime(d.lastUpdated)} WITA',
                        style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8), fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Seluruh 19 stasiun pantau dalam parameter normal. Jalur hauling kering dan operasional penambangan berjalan optimal.',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF166534), height: 1.4),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
  }

  // ==========================================
  // 2. HUD GRID METRICS
  // ==========================================
  Widget _buildHudGrid(ImoraDashboardData d) {
    return Row(
      children: [
        Expanded(
          child: _buildHudCard(
            title: 'Hujan Sekarang',
            value: d.maxRainNow.toStringAsFixed(1),
            unit: 'mm/jam',
            sub: d.maxRainNow > 0 ? d.maxRainNowLocation : 'Nirhujan',
            color: d.maxRainNow > 5.0 ? const Color(0xFFDC2626) : const Color(0xFF0284C7),
            icon: Icons.water_drop_rounded,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildHudCard(
            title: 'Peluang Puncak',
            value: '${d.siteMaxProbToday}',
            unit: '%',
            sub: d.siteMaxProbLocation,
            color: d.siteMaxProbToday >= 60 ? const Color(0xFFEA580C) : const Color(0xFF0D9488),
            icon: Icons.umbrella_rounded,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildHudCard(
            title: 'Suhu Rata-rata',
            value: d.avgTemperature.toStringAsFixed(1),
            unit: '°C',
            sub: '19 Titik Site',
            color: const Color(0xFFD97706),
            icon: Icons.thermostat_rounded,
          ),
        ),
      ],
    );
  }

  Widget _buildHudCard({
    required String title,
    required String value,
    required String unit,
    required String sub,
    required Color color,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x06000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 16),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: color,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(width: 2),
              Text(
                unit,
                style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFF94A3B8)),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w500, color: Color(0xFF64748B)),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 3. 24-HOUR HOURLY RAIN & WEATHER TIMELINE
  // ==========================================
  Widget _build24HourTimeline(ImoraDashboardData d) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x05000000),
            blurRadius: 10,
            offset: Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(Icons.schedule_rounded, size: 18, color: Color(0xFF0284C7)),
                  SizedBox(width: 6),
                  Text(
                    'Prakiraan Cuaca 24 Jam Puncak Site',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'WITA (UTC+8)',
                  style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 98,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: d.hourlyTimeline.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (ctx, idx) {
                final item = d.hourlyTimeline[idx];
                final DateTime time = item['time'] is DateTime
                    ? item['time'] as DateTime
                    : DateTime.tryParse(item['time']?.toString() ?? '') ?? DateTime.now();
                final double rain = ((item['precipitation'] ?? item['maxRain']) as num?)?.toDouble() ?? 0.0;
                final int prob = ((item['precipitation_probability'] ?? item['maxProb']) as num?)?.toInt() ?? 0;
                final int code = ((item['weather_code']) as num?)?.toInt() ?? 0;
                final bool isRainAlert = rain >= 0.5 || prob >= 50;

                return Container(
                  width: 68,
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                  decoration: BoxDecoration(
                    color: isRainAlert ? const Color(0xFFF0F9FF) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isRainAlert ? const Color(0xFF38BDF8) : const Color(0xFFE2E8F0),
                      width: isRainAlert ? 1.5 : 1,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${time.hour.toString().padLeft(2, '0')}:00',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: isRainAlert ? const Color(0xFF0369A1) : const Color(0xFF475569),
                        ),
                      ),
                      _buildCleanWeatherIcon(code, rain: rain),
                      Text(
                        '$prob%',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: prob >= 50 ? const Color(0xFFEA580C) : const Color(0xFF0284C7),
                        ),
                      ),
                      Text(
                        '${rain.toStringAsFixed(1)} mm',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                          color: rain > 0 ? const Color(0xFF0284C7) : const Color(0xFF94A3B8),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // Weather Icon Helper with Clean Minimal Design
  Widget _buildCleanWeatherIcon(int weatherCode, {double rain = 0.0, double size = 22}) {
    if (weatherCode >= 95) {
      // Thunderstorm
      return Icon(Icons.thunderstorm_rounded, color: const Color(0xFF7C3AED), size: size);
    } else if (weatherCode >= 80 || rain >= 2.0) {
      // Heavy Shower
      return Icon(Icons.shower_rounded, color: const Color(0xFF0284C7), size: size);
    } else if (weatherCode >= 51 || rain > 0.0) {
      // Light / Moderate Rain
      return Icon(Icons.water_drop_rounded, color: const Color(0xFF38BDF8), size: size);
    } else if (weatherCode == 3) {
      // Overcast
      return Icon(Icons.cloud_rounded, color: const Color(0xFF64748B), size: size);
    } else if (weatherCode == 1 || weatherCode == 2) {
      // Partly Cloudy
      return Icon(Icons.cloud_queue_rounded, color: const Color(0xFF0284C7), size: size);
    } else {
      // Clear Sky
      return Icon(Icons.wb_sunny_rounded, color: const Color(0xFFF59E0B), size: size);
    }
  }

  // ==========================================
  // 4. 19 STASIUN PANTAU LAPANGAN
  // ==========================================
  Widget _buildStationSection(ImoraDashboardData d) {
    final filteredStations = d.stations.where((st) {
      // Filter kategori chip
      if (_selectedFilter != 'Semua') {
        final area = st.point.areaType.toLowerCase();
        final filter = _selectedFilter.toLowerCase();
        if (!area.contains(filter)) return false;
      }

      // Filter search bar
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final name = st.point.name.toLowerCase();
        final desc = st.point.description.toLowerCase();
        final area = st.point.areaType.toLowerCase();
        return name.contains(q) || desc.contains(q) || area.contains(q);
      }
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Row(
              children: [
                Icon(Icons.radar_rounded, size: 18, color: Color(0xFF0D9488)),
                SizedBox(width: 6),
                Text(
                  'Stasiun Pantau Lapangan',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Text(
                '${filteredStations.length} dari ${d.stations.length} Titik',
                style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFF475569)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Search Bar
        Container(
          height: 42,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (val) => setState(() => _searchQuery = val.trim()),
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF0F172A)),
            decoration: InputDecoration(
              hintText: 'Cari nama stasiun, misal: Pit Central, T2, WD 8...',
              hintStyle: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
              prefixIcon: const Icon(Icons.search_rounded, size: 18, color: Color(0xFF94A3B8)),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, size: 16, color: Color(0xFF94A3B8)),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _searchQuery = '');
                      },
                    )
                  : null,
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Filter Chips (Semua, Pit, Disposal, In-Pit Dump, Office)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            children: [
              _buildFilterChip('Semua'),
              const SizedBox(width: 6),
              _buildFilterChip('Pit'),
              const SizedBox(width: 6),
              _buildFilterChip('Disposal'),
              const SizedBox(width: 6),
              _buildFilterChip('In-Pit Dump'),
              const SizedBox(width: 6),
              _buildFilterChip('Office'),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Stations List
        if (filteredStations.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: const Center(
              child: Text(
                'Tidak ada stasiun pantau yang cocok dengan pencarian.',
                style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
            ),
          )
        else
          ...filteredStations.map((st) => _buildStationCard(st)),
      ],
    );
  }

  Widget _buildFilterChip(String label) {
    final bool isSelected = _selectedFilter == label;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _selectedFilter = label);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF0F172A) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? const Color(0xFF0F172A) : const Color(0xFFE2E8F0),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
            color: isSelected ? Colors.white : const Color(0xFF475569),
          ),
        ),
      ),
    );
  }

  Widget _buildStationCard(ImoraStationForecast st) {
    final cur = st.current;
    final bool isExpanded = _expandedStationName == st.point.name;
    final bool isRaining = cur.precipitation > 0;
    final bool isHighProb = cur.precipitationProbability >= 50;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isRaining
              ? const Color(0xFFFCA5A5)
              : isExpanded
                  ? const Color(0xFF0D9488)
                  : const Color(0xFFE2E8F0),
          width: isExpanded || isRaining ? 1.5 : 1,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x04000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() {
              if (_expandedStationName == st.point.name) {
                _expandedStationName = null;
              } else {
                _expandedStationName = st.point.name;
              }
            });
          },
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    // Weather icon box
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: isRaining
                            ? const Color(0xFFFEF2F2)
                            : const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isRaining
                              ? const Color(0xFFFECACA)
                              : const Color(0xFFDCFCE7),
                        ),
                      ),
                      child: Center(
                        child: _buildCleanWeatherIcon(cur.weatherCode, rain: cur.precipitation, size: 22),
                      ),
                    ),
                    const SizedBox(width: 10),

                    // Station details
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                st.point.name,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                decoration: BoxDecoration(
                                  color: isRaining
                                      ? const Color(0xFFFEE2E2)
                                      : const Color(0xFFF0FDF4),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  isRaining ? 'WASPADAI HUJAN' : 'NORMAL',
                                  style: TextStyle(
                                    fontSize: 8,
                                    fontWeight: FontWeight.w900,
                                    color: isRaining
                                        ? const Color(0xFFDC2626)
                                        : const Color(0xFF16A34A),
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${cur.weatherDescription} • ${cur.temperature.toStringAsFixed(1)}°C • Angin ${cur.windSpeed.round()} km/h',
                            style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    ),

                    // Metrics
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${cur.precipitation.toStringAsFixed(1)} mm',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                            color: isRaining ? const Color(0xFFDC2626) : const Color(0xFF0284C7),
                          ),
                        ),
                        Text(
                          'Prob: ${cur.precipitationProbability}%',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: isHighProb ? const Color(0xFFEA580C) : const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      isExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                      color: const Color(0xFF94A3B8),
                      size: 18,
                    ),
                  ],
                ),

                // Expanded 16-Hour Breakdown
                if (isExpanded) ...[
                  const SizedBox(height: 10),
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Prakiraan Jam ke Depan (${st.point.name}):',
                        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF475569)),
                      ),
                      Text(
                        'Maks: ${st.maxPrecipitationToday.toStringAsFixed(1)} mm | Peluang: ${st.maxProbabilityToday}%',
                        style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFF0D9488)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 74,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      itemCount: st.hourly.take(16).length,
                      separatorBuilder: (_, __) => const SizedBox(width: 6),
                      itemBuilder: (ctx, idx) {
                        final h = st.hourly[idx];
                        final bool hasHourRain = h.precipitation > 0 || h.precipitationProbability >= 45;

                        return Container(
                          width: 56,
                          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                          decoration: BoxDecoration(
                            color: hasHourRain ? const Color(0xFFF0F9FF) : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: hasHourRain ? const Color(0xFF38BDF8) : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                '${h.time.hour.toString().padLeft(2, '0')}:00',
                                style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFF475569)),
                              ),
                              const SizedBox(height: 2),
                              _buildCleanWeatherIcon(h.weatherCode, rain: h.precipitation, size: 16),
                              const SizedBox(height: 2),
                              Text(
                                '${h.precipitationProbability}%',
                                style: TextStyle(
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w800,
                                  color: h.precipitationProbability >= 50
                                      ? const Color(0xFFEA580C)
                                      : const Color(0xFF0284C7),
                                ),
                              ),
                              Text(
                                '${h.precipitation.toStringAsFixed(1)}m',
                                style: const TextStyle(fontSize: 8, color: Color(0xFF64748B)),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _formatTime(DateTime dt) {
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }
}
