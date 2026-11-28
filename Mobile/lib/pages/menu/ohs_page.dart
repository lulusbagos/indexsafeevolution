import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/link_model.dart';
import '../../services/api.dart';
import '../../services/database.dart';
import '../../services/preference.dart';
import '../../utils/routers.dart';

const _ohsInk = Color(0xFF0F172A);

class OhsPage extends StatefulWidget {
  const OhsPage({super.key});

  @override
  State<OhsPage> createState() => _OhsPageState();
}

class _OhsPageState extends State<OhsPage> {
  final ApiService _api = ApiService();
  final DatabaseService _db = DatabaseService.instance;

  bool _isApprovalRegistered = false;
  int _pendingApprovalCount = 0;
  int _pendingSpecialPermitCount = 0;

  // Live SQLite Counts
  int _p5mCount = 0;
  int _p2hCount = 0;
  int _simamaCount = 0;
  int _dpaCount = 0;
  bool _isLoadingCounts = true;

  // Search & Filter
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();
  String _selectedCategory = 'SEMUA'; // SEMUA, KESIAPAN, INSPEKSI, IZIN

  @override
  void initState() {
    super.initState();
    _loadSqliteCounts();
    _checkApprovalAccess();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSqliteCounts() async {
    final profile = PreferenceService.getProfile();
    final userNik = profile?.noNik?.trim() ?? '';
    try {
      final counts = await _db.getOhsSummaryCounts(userNik);
      if (mounted) {
        setState(() {
          _p5mCount = counts['p5m'] ?? 0;
          _p2hCount = counts['p2h'] ?? 0;
          _simamaCount = counts['simama'] ?? 0;
          _dpaCount = counts['dpa'] ?? 0;
          _isLoadingCounts = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingCounts = false);
    }
  }

  Future<void> _checkApprovalAccess() async {
    try {
      final res = await _api.checkApprovalCenterStatus();
      res.fold(
        (err) {},
        (data) {
          if (mounted) {
            final d = data['data'] as Map<String, dynamic>?;
            final isReg = d?['isRegistered'] as bool? ?? false;
            final pCount = d?['pendingCount'] as int? ?? 0;
            setState(() {
              _isApprovalRegistered = isReg;
              _pendingApprovalCount = pCount;
            });
          }
        },
      );
    } catch (_) {}

    try {
      final spRes = await _api.getSpecialPermitAlerts();
      spRes.fold(
        (err) {},
        (data) {
          if (mounted) {
            final list = (data['data'] as List<dynamic>?) ?? [];
            setState(() {
              _pendingSpecialPermitCount = list.length;
            });
          }
        },
      );
    } catch (_) {}
  }

  List<LinkMenuModel> _getMenuList() {
    final list = <LinkMenuModel>[
      LinkMenuModel(
        title: 'Fit to Work P5M',
        icon: Icons.health_and_safety_rounded,
        image: 'assets/icons/ohs-03.png',
        route: '/p5m',
        opacity: 1,
      ),
      LinkMenuModel(
        title: 'SiMaMa (Sidak)',
        icon: Icons.nights_stay_rounded,
        image: 'assets/icons/ohs-01.png',
        route: '/simama',
        opacity: 1,
      ),
      LinkMenuModel(
        title: 'Check P2H',
        icon: Icons.directions_car_filled_rounded,
        image: 'assets/icons/extra-03.png',
        route: '/p2h',
        opacity: 1,
      ),
      LinkMenuModel(
        title: 'DPA Driver',
        icon: Icons.badge_rounded,
        image: '',
        route: '/dpa',
        opacity: 1,
      ),
      LinkMenuModel(
        title: 'Special Permit',
        icon: Icons.warning_amber_rounded,
        image: '',
        route: '/special_permit',
        opacity: 1,
      ),
    ];

    if (_isApprovalRegistered) {
      list.add(
        LinkMenuModel(
          title: 'Approval Center',
          icon: Icons.fact_check_rounded,
          image: '',
          route: '/approval_center',
          opacity: 1,
        ),
      );
    }
    return list;
  }

  List<LinkMenuModel> get _filteredMenuList {
    final fullList = _getMenuList();
    return fullList.where((item) {
      // Category filter
      if (_selectedCategory == 'KESIAPAN') {
        if (item.route != '/p5m' && item.route != '/p2h') return false;
      } else if (_selectedCategory == 'INSPEKSI') {
        if (item.route != '/simama' && item.route != '/dpa') return false;
      } else if (_selectedCategory == 'IZIN') {
        if (item.route != '/special_permit' && item.route != '/approval_center') return false;
      }

      // Search filter
      if (_searchQuery.trim().isEmpty) return true;
      final q = _searchQuery.toLowerCase().trim();
      final title = item.title.toLowerCase();
      final desc = _ohsDescription(item.route).toLowerCase();
      return title.contains(q) || desc.contains(q);
    }).toList();
  }

  String _getModuleBadge(String route) {
    switch (route) {
      case '/p5m':
        return '$_p5mCount Data';
      case '/p2h':
        return '$_p2hCount Unit';
      case '/simama':
        return '$_simamaCount Sidak';
      case '/dpa':
        return '$_dpaCount Data';
      case '/special_permit':
        return _pendingSpecialPermitCount > 0 ? '$_pendingSpecialPermitCount Alert' : 'Aktif';
      case '/approval_center':
        return _pendingApprovalCount > 0 ? '$_pendingApprovalCount Pending' : 'Siap';
      default:
        return 'Aktif';
    }
  }

  int _getModuleBadgeCount(String route) {
    if (route == '/approval_center') return _pendingApprovalCount;
    if (route == '/special_permit') return _pendingSpecialPermitCount;
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final menuItems = _filteredMenuList;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: RefreshIndicator(
          color: const Color(0xFF0D9488),
          onRefresh: () async {
            await Future.wait([
              _loadSqliteCounts(),
              _checkApprovalAccess(),
            ]);
          },
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            slivers: [
              // 1. Hero Header
              SliverToBoxAdapter(child: _buildHero(context)),

              // 2. Interactive SQLite Metrics Ribbon
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                  child: _buildMetricsRibbon(),
                ),
              ),

              // 3. Search Bar
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _buildSearchBar(),
                ),
              ),

              // 4. Quick Category Filter Tabs
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: _buildCategoryTabs(),
                ),
              ),

              // 5. Section Header
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Pilihan Aktivitas OHS',
                        style: TextStyle(
                          color: _ohsInk,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.2,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE2E8F0),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${menuItems.length} Modul',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF475569),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: 12)),

              // 6. 3D Module Grid
              if (menuItems.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                    child: Center(
                      child: Column(
                        children: [
                          Icon(Icons.search_off_rounded, size: 54, color: Colors.grey.shade400),
                          const SizedBox(height: 10),
                          Text(
                            'Tidak ada modul yang cocok dengan "$_searchQuery"',
                            style: TextStyle(color: Colors.grey.shade600, fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverGrid(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final item = menuItems[index];
                        final badgeCount = _getModuleBadgeCount(item.route);
                        final badgeLabel = _getModuleBadge(item.route);

                        return _OhsModuleCard(
                          item: item,
                          badgeCount: badgeCount,
                          badgeLabel: badgeLabel,
                        );
                      },
                      childCount: menuItems.length,
                    ),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                      childAspectRatio: 0.96,
                    ),
                  ),
                ),

              const SliverToBoxAdapter(child: SizedBox(height: 36)),
            ],
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // HERO BANNER
  // =========================================================================
  Widget _buildHero(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF0F172A), Color(0xFF064E3B), Color(0xFF047857)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          // Background decorative overlay
          Positioned(
            right: -20,
            bottom: -20,
            child: Opacity(
              opacity: 0.12,
              child: Image.asset(
                'assets/images/sap-activity-hero.png',
                width: 220,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const Icon(Icons.security, size: 160, color: Colors.white),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Navigation Bar
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _buildRoundButton(
                      icon: Icons.arrow_back_rounded,
                      onTap: () => Navigator.maybePop(context),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: Color(0xFF10B981),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            'SQLite isafe18.db Offline',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _buildRoundButton(
                      icon: Icons.refresh_rounded,
                      onTap: () {
                        HapticFeedback.lightImpact();
                        _loadSqliteCounts();
                        _checkApprovalAccess();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Menyinkronkan data statistik SQLite OHS...'),
                            duration: Duration(seconds: 1),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      },
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                // Badge Tag
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFF34D399).withValues(alpha: 0.3)),
                  ),
                  child: const Text(
                    'OPERATIONAL HEALTH & SAFETY',
                    style: TextStyle(
                      color: Color(0xFF6EE7B7),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),

                const SizedBox(height: 8),

                // Title
                const Text(
                  'OHS Program',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.5,
                  ),
                ),

                const SizedBox(height: 5),

                // Subtitle
                Text(
                  'Kesiapan kerja, inspeksi terpadu & kepatuhan keselamatan tambang PT Indexim Coalindo.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.82),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoundButton({required IconData icon, required VoidCallback onTap}) {
    return Material(
      color: Colors.white.withValues(alpha: 0.15),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 38,
          height: 38,
          child: Icon(icon, color: Colors.white, size: 20),
        ),
      ),
    );
  }

  // =========================================================================
  // METRICS RIBBON (INTERACTIVE SQLITE COUNTERS)
  // =========================================================================
  Widget _buildMetricsRibbon() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildMetricItem(
              title: 'P5M Fit',
              count: '$_p5mCount',
              color: const Color(0xFF059669),
              icon: Icons.health_and_safety_rounded,
              onTap: () => routePage(context, '/p5m'),
            ),
          ),
          Container(width: 1, height: 38, color: const Color(0xFFE2E8F0)),
          Expanded(
            child: _buildMetricItem(
              title: 'P2H Unit',
              count: '$_p2hCount',
              color: const Color(0xFF0284C7),
              icon: Icons.directions_car_filled_rounded,
              onTap: () => routePage(context, '/p2h'),
            ),
          ),
          Container(width: 1, height: 38, color: const Color(0xFFE2E8F0)),
          Expanded(
            child: _buildMetricItem(
              title: 'SiMaMa',
              count: '$_simamaCount',
              color: const Color(0xFF7C3AED),
              icon: Icons.nights_stay_rounded,
              onTap: () => routePage(context, '/simama'),
            ),
          ),
          Container(width: 1, height: 38, color: const Color(0xFFE2E8F0)),
          Expanded(
            child: _buildMetricItem(
              title: 'DPA Driver',
              count: '$_dpaCount',
              color: const Color(0xFFD97706),
              icon: Icons.badge_rounded,
              onTap: () => routePage(context, '/dpa'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricItem({
    required String title,
    required String count,
    required Color color,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 4),
                Text(
                  count,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: color,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: Color(0xFF64748B),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // SEARCH BAR
  // =========================================================================
  Widget _buildSearchBar() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: TextField(
        controller: _searchCtrl,
        onChanged: (val) => setState(() => _searchQuery = val),
        style: const TextStyle(fontSize: 13, color: Color(0xFF0F172A), fontWeight: FontWeight.w600),
        decoration: InputDecoration(
          hintText: 'Cari modul OHS, izin, driver, inspeksi...',
          hintStyle: TextStyle(fontSize: 12.5, color: Colors.grey.shade400, fontWeight: FontWeight.w500),
          prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFF0D9488), size: 20),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear_rounded, size: 18, color: Colors.grey),
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() => _searchQuery = '');
                  },
                )
              : null,
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
        ),
      ),
    );
  }

  // =========================================================================
  // CATEGORY TABS
  // =========================================================================
  Widget _buildCategoryTabs() {
    final categories = [
      {'key': 'SEMUA', 'label': 'Semua Modul'},
      {'key': 'KESIAPAN', 'label': 'Kesiapan Kerja'},
      {'key': 'INSPEKSI', 'label': 'Inspeksi & Sidak'},
      {'key': 'IZIN', 'label': 'Izin & Approval'},
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: categories.map((cat) {
          final isSelected = _selectedCategory == cat['key'];
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () {
                HapticFeedback.lightImpact();
                setState(() => _selectedCategory = cat['key']!);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: isSelected ? const Color(0xFF0F172A) : Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isSelected ? const Color(0xFF0F172A) : const Color(0xFFE2E8F0),
                  ),
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                            color: const Color(0xFF0F172A).withValues(alpha: 0.2),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : [],
                ),
                child: Text(
                  cat['label']!,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                    color: isSelected ? Colors.white : const Color(0xFF64748B),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

// =========================================================================
// 3D ENHANCED MODULE CARD
// =========================================================================
class _OhsModuleCard extends StatelessWidget {
  const _OhsModuleCard({
    required this.item,
    required this.badgeLabel,
    this.badgeCount = 0,
  });

  final LinkMenuModel item;
  final String badgeLabel;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final style = _getOhsStyle(item.route);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: style.color.withValues(alpha: 0.16), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: style.color.withValues(alpha: 0.08),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () {
            HapticFeedback.lightImpact();
            routePage(context, item.route, title: item.title);
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Row: Icon + Badge Chip
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 3D Icon Container
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            style.color,
                            style.color.withValues(alpha: 0.82),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(
                            color: style.color.withValues(alpha: 0.35),
                            blurRadius: 8,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Icon(style.icon, color: Colors.white, size: 24),
                    ),

                    // Status / Count Badge
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: badgeCount > 0
                            ? const Color(0xFFEF4444)
                            : style.color.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        badgeLabel,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: badgeCount > 0 ? Colors.white : style.color,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ],
                ),

                const Spacer(),

                // Title
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _ohsInk,
                    fontSize: 14,
                    height: 1.15,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.2,
                  ),
                ),

                const SizedBox(height: 4),

                // Description
                Text(
                  _ohsDescription(item.route),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 10,
                    height: 1.25,
                    fontWeight: FontWeight.w500,
                  ),
                ),

                const SizedBox(height: 10),

                // Action Pill
                Row(
                  children: [
                    Text(
                      'Buka Modul',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: style.color,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 13,
                      color: style.color,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OhsStyle {
  const _OhsStyle(this.color, this.icon);
  final Color color;
  final IconData icon;
}

_OhsStyle _getOhsStyle(String route) {
  switch (route) {
    case '/p5m':
      return const _OhsStyle(Color(0xFF059669), Icons.health_and_safety_rounded);
    case '/simama':
      return const _OhsStyle(Color(0xFF7C3AED), Icons.nights_stay_rounded);
    case '/p2h':
      return const _OhsStyle(Color(0xFF0284C7), Icons.directions_car_filled_rounded);
    case '/dpa':
      return const _OhsStyle(Color(0xFFD97706), Icons.badge_rounded);
    case '/special_permit':
      return const _OhsStyle(Color(0xFFDC2626), Icons.warning_amber_rounded);
    case '/approval_center':
      return const _OhsStyle(Color(0xFF0D9488), Icons.fact_check_rounded);
    case '/inspection':
      return const _OhsStyle(Color(0xFF2563EB), Icons.manage_search_rounded);
    case '/daily_inspection':
      return const _OhsStyle(Color(0xFF0D9488), Icons.fact_check_rounded);
    default:
      return const _OhsStyle(Color(0xFF0D9488), Icons.work_outline_rounded);
  }
}

String _ohsDescription(String route) {
  switch (route) {
    case '/p5m':
      return 'Kesiapan fisik, cek fatigue & deklarasi fit to work.';
    case '/simama':
      return 'Sidak malam pengawasan kepatuhan K3 operasional.';
    case '/p2h':
      return 'Pemeriksaan harian kelayakan sarana & kendaraan.';
    case '/dpa':
      return 'Evaluasi performa berkendara aman (Driver Assessment).';
    case '/special_permit':
      return 'Izin kerja khusus risiko tinggi (ketinggian, panas, dll).';
    case '/approval_center':
      return 'Verifikasi & persetujuan berjenjang dokumen K3.';
    default:
      return 'Pemeriksaan keselamatan area kerja tambang.';
  }
}
