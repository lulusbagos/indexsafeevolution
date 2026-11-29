import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../services/imora_service.dart';

class ImoraEarlyWarningPage extends StatefulWidget {
  const ImoraEarlyWarningPage({super.key});

  @override
  State<ImoraEarlyWarningPage> createState() => _ImoraEarlyWarningPageState();
}

class _ImoraEarlyWarningPageState extends State<ImoraEarlyWarningPage>
    with SingleTickerProviderStateMixin {
  final ImoraService _imoraService = ImoraService();
  late TabController _tabController;

  bool _isLoading = true;
  String? _errorMessage;
  ImoraDashboardData? _data;

  // Search & Filter Stasiun
  String _searchQuery = '';
  String _selectedFilter = 'Semua';
  final TextEditingController _searchCtrl = TextEditingController();

  // Expanded Station Index for detail view
  String? _expandedStationName;

  // WebView Controller for Web Command Center
  WebViewController? _webViewController;
  bool _isWebLoading = true;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (_tabController.index == 1 && _webViewController == null) {
        _initWebView();
      }
      setState(() {});
    });

    _loadData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _initWebView() {
    final ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF050811))
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _isWebLoading = true);
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _isWebLoading = false);
          },
        ),
      )
      ..loadRequest(Uri.parse('https://mbssap.indexim.id/EarlyWarning'));

    _webViewController = ctrl;
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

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
          _errorMessage = e.toString().replaceAll('Exception: ', '');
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
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'IMORA Early Warning',
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w900,
                color: Color(0xFF0F172A),
                letterSpacing: -0.3,
              ),
            ),
            Text(
              'Indexim Mining Online Rainfall & Weather Assessment',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
                color: Color(0xFF64748B),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Color(0xFF0D9488), size: 22),
            tooltip: 'Segarkan Telemetri',
            onPressed: () {
              HapticFeedback.lightImpact();
              _loadData();
              if (_webViewController != null) {
                _webViewController!.reload();
              }
            },
          ),
          const SizedBox(width: 4),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Container(
              height: 40,
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: TabBar(
                controller: _tabController,
                indicator: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x0C000000),
                      blurRadius: 4,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                indicatorSize: TabBarIndicatorSize.tab,
                dividerColor: Colors.transparent,
                labelColor: const Color(0xFF0F172A),
                unselectedLabelColor: const Color(0xFF64748B),
                labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                unselectedLabelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                tabs: const [
                  Tab(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.radar_rounded, size: 15),
                        SizedBox(width: 6),
                        Text('Telemetri Site (19 Stasiun)'),
                      ],
                    ),
                  ),
                  Tab(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.map_rounded, size: 15),
                        SizedBox(width: 6),
                        Text('Command Center Web'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          _buildNativeTelemetryTab(),
          _buildWebCommandCenterTab(),
        ],
      ),
    );
  }

  // ==========================================
  // TAB 1: TELEMETRI NATIVE (FLUTTER HIGH PERFORMANCE)
  // ==========================================
  Widget _buildNativeTelemetryTab() {
    if (_isLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Color(0xFF0D9488)),
            SizedBox(height: 14),
            Text(
              'Menghubungkan ke Stasiun Cuaca IMORA...',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
            ),
          ],
        ),
      );
    }

    if (_errorMessage != null || _data == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: const Icon(Icons.cloud_off_rounded, color: Color(0xFFDC2626), size: 36),
              ),
              const SizedBox(height: 14),
              const Text(
                'Gagal Memuat Data IMORA',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
              ),
              const SizedBox(height: 6),
              Text(
                _errorMessage ?? 'Terjadi kendala saat menghubungi gateway cuaca IMORA.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _loadData,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0D9488),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Coba Lagi', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      );
    }

    final d = _data!;

    // Filter Stations
    final filteredStations = d.stations.where((st) {
      final matchesQuery = _searchQuery.isEmpty ||
          st.point.name.toLowerCase().contains(_searchQuery.toLowerCase());

      if (!matchesQuery) return false;

      if (_selectedFilter == 'Semua') return true;
      if (_selectedFilter == 'Pit') {
        return st.point.name.toUpperCase().contains('PIT') || st.point.name.toUpperCase().contains('PANEL') || st.point.name.startsWith('T');
      }
      if (_selectedFilter == 'Disposal') {
        return st.point.name.toUpperCase().contains('WD') || st.point.name.toUpperCase().contains('DISPOSAL');
      }
      if (_selectedFilter == 'In-Pit Dump') {
        return st.point.name.toUpperCase().contains('IPD');
      }
      if (_selectedFilter == 'Office') {
        return st.point.isOffice;
      }
      return true;
    }).toList();

    return RefreshIndicator(
      color: const Color(0xFF0D9488),
      onRefresh: _loadData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
        children: [
          // 1. HERO EARLY WARNING BANNER
          _buildHeroAlertBanner(d),

          const SizedBox(height: 14),

          // 2. 4 HUD TELEMETRY CARDS
          _buildHudGrid(d),

          const SizedBox(height: 16),

          // 3. HOURLY TIMELINE FORECAST
          _buildHourlyForecastTimeline(d),

          const SizedBox(height: 20),

          // 4. SECTION HEADER & SEARCH FILTER STASIUN
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Stasiun Pantau Lapangan',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF0F172A),
                      letterSpacing: -0.2,
                    ),
                  ),
                  Text(
                    '${filteredStations.length} dari ${d.stations.length} titik aktif (Pit, Disposal, & Office)',
                    style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w500),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.sensors_rounded, size: 12, color: Color(0xFF0D9488)),
                    SizedBox(width: 4),
                    Text(
                      'Live AWS',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF0D9488)),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Search Box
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
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF0F172A), fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                hintText: 'Cari nama stasiun, misal: Pit Central, T2, WD 8, Office...',
                hintStyle: const TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
                prefixIcon: const Icon(Icons.search_rounded, size: 18, color: Color(0xFF64748B)),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 16, color: Color(0xFF64748B)),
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

          // Filter Chips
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

          const SizedBox(height: 14),

          // 5. LIST STASIUN PANTAU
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
      ),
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

  // 1. HERO EARLY WARNING BANNER
  Widget _buildHeroAlertBanner(ImoraDashboardData d) {
    final Color alertColor = d.overallAlertColor;
    final bool isAman = d.overallAlertLevel == 'AMAN';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: alertColor.withValues(alpha: 0.35), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: alertColor.withValues(alpha: 0.08),
            blurRadius: 16,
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
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: alertColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isAman
                      ? Icons.shield_rounded
                      : (d.overallAlertLevel == 'BAHAYA'
                          ? Icons.thunderstorm_rounded
                          : Icons.warning_amber_rounded),
                  color: alertColor,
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
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                          decoration: BoxDecoration(
                            color: alertColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'STATUS: ${d.overallAlertLevel}',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              color: alertColor,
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
                      d.overallAlertTitle,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            d.overallAlertDesc,
            style: const TextStyle(
              fontSize: 12,
              height: 1.4,
              fontWeight: FontWeight.w500,
              color: Color(0xFF475569),
            ),
          ),
          if (d.affectedStationsCount > 0) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: d.affectedStationNames.take(4).map((name) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: Text(
                    name,
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFFDC2626)),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  // 2. HUD GRID
  Widget _buildHudGrid(ImoraDashboardData d) {
    return Row(
      children: [
        Expanded(
          child: _buildHudCard(
            title: 'Hujan Saat Ini',
            value: d.maxRainNow.toStringAsFixed(1),
            unit: 'mm/jam',
            sub: d.maxRainNow > 0 ? d.maxRainNowLocation : 'Nirhujan',
            color: d.maxRainNow > 5.0 ? const Color(0xFFDC2626) : const Color(0xFF0284C7),
            icon: Icons.water_drop_rounded,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _buildHudCard(
            title: 'Peluang Hujan Puncak',
            value: '${d.siteMaxProbToday}',
            unit: '%',
            sub: d.siteMaxProbLocation,
            color: d.siteMaxProbToday >= 80 ? const Color(0xFFEA580C) : const Color(0xFF0D9488),
            icon: Icons.umbrella_rounded,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _buildHudCard(
            title: 'Suhu Rata-rata',
            value: d.avgTemperature.toStringAsFixed(1),
            unit: '°C',
            sub: '19 Titik Tambang',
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
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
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
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          RichText(
            text: TextSpan(
              children: [
                TextSpan(
                  text: value,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: color,
                    letterSpacing: -0.5,
                  ),
                ),
                TextSpan(
                  text: ' $unit',
                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 9.5, color: Color(0xFF94A3B8), fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }

  // 3. HOURLY TIMELINE FORECAST
  Widget _buildHourlyForecastTimeline(ImoraDashboardData d) {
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
          const Row(
            children: [
              Icon(Icons.schedule_rounded, size: 15, color: Color(0xFF0284C7)),
              SizedBox(width: 6),
              Text(
                'Prakiraan Cuaca 24 Jam ke Depan (Puncak Site)',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 100,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: d.hourlyTimeline.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (ctx, i) {
                final h = d.hourlyTimeline[i];
                final String hourStr = h['hourStr'];
                final double rain = h['maxRain'];
                final int prob = h['maxProb'];
                final IconData icon = h['icon'];
                final Color col = h['color'];

                final bool isRainExpected = rain > 0.5 || prob >= 60;

                return Container(
                  width: 72,
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                  decoration: BoxDecoration(
                    color: isRainExpected ? const Color(0xFFEFF6FF) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isRainExpected ? const Color(0xFFBFDBFE) : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        hourStr,
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF475569)),
                      ),
                      const SizedBox(height: 4),
                      Icon(icon, size: 18, color: col),
                      const SizedBox(height: 4),
                      Text(
                        '$prob%',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: prob >= 70 ? const Color(0xFFEA580C) : const Color(0xFF0284C7),
                        ),
                      ),
                      Text(
                        '${rain.toStringAsFixed(1)} mm',
                        style: const TextStyle(fontSize: 9, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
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

  // 4. STATION CARD
  Widget _buildStationCard(ImoraStationForecast st) {
    final bool isExpanded = _expandedStationName == st.point.name;
    final cur = st.current;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isExpanded ? const Color(0xFF0D9488) : const Color(0xFFE2E8F0),
          width: isExpanded ? 1.5 : 1.0,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x06000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() {
            _expandedStationName = isExpanded ? null : st.point.name;
          });
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: cur.weatherColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                      child: Icon(cur.weatherIcon, color: cur.weatherColor, size: 22),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                st.point.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: st.alertColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                st.alertLevel,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: st.alertColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${cur.weatherDesc} • ${cur.temperature.toStringAsFixed(1)}°C • Angin ${cur.windSpeed.toStringAsFixed(0)} km/h',
                          style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${cur.precipitation.toStringAsFixed(1)} mm',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          color: cur.precipitation > 0 ? const Color(0xFF0284C7) : const Color(0xFF475569),
                        ),
                      ),
                      Text(
                        'Prob: ${cur.precipitationProbability}%',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: cur.precipitationProbability >= 60 ? const Color(0xFFEA580C) : const Color(0xFF64748B),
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

              // EXPANDED 24-HOUR BREAKDOWN FOR THIS SPECIFIC POINT
              if (isExpanded) ...[
                const SizedBox(height: 12),
                const Divider(height: 1, color: Color(0xFFE2E8F0)),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Prakiraan Jam ke Depan (${st.point.name}):',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF475569)),
                    ),
                    Text(
                      'Maks: ${st.maxPrecipitationToday.toStringAsFixed(1)} mm | Peluang: ${st.maxProbabilityToday}%',
                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF0D9488)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 78,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    itemCount: st.hourly.take(16).length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (ctx, idx) {
                      final h = st.hourly[idx];
                      return Container(
                        width: 58,
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '${h.time.hour.toString().padLeft(2, '0')}:00',
                              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF475569)),
                            ),
                            Icon(h.weatherIcon, size: 14, color: h.weatherColor),
                            Text(
                              '${h.precipitationProbability}%',
                              style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: Color(0xFF0284C7)),
                            ),
                            Text(
                              '${h.precipitation.toStringAsFixed(1)}m',
                              style: const TextStyle(fontSize: 8.5, color: Color(0xFF64748B)),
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
    );
  }

  // ==========================================
  // TAB 2: COMMAND CENTER WEB VIEW (LEAFLET RADAR)
  // ==========================================
  Widget _buildWebCommandCenterTab() {
    return Stack(
      children: [
        if (_webViewController != null)
          WebViewWidget(controller: _webViewController!)
        else
          const Center(
            child: CircularProgressIndicator(color: Color(0xFF0D9488)),
          ),
        if (_isWebLoading)
          Container(
            color: const Color(0xFF050811),
            child: const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: Color(0xFF00D2FF)),
                  SizedBox(height: 14),
                  Text(
                    'Memuat Display 4 Command Center IMORA...',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF94A3B8)),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  String _formatTime(DateTime dt) {
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }
}
