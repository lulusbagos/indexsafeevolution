import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../services/api.dart';
import '../services/database.dart';
import '../services/offline_sync_service.dart';
import '../services/preference.dart';
import '../services/violation_receipt_pdf_service.dart';

class ViolationQueuePage extends StatefulWidget {
  final int initialIndex;
  final bool embedded;
  const ViolationQueuePage({
    super.key,
    this.initialIndex = 0,
    this.embedded = false,
  });

  @override
  State<ViolationQueuePage> createState() => _ViolationQueuePageState();
}

class _ViolationQueuePageState extends State<ViolationQueuePage>
    with SingleTickerProviderStateMixin {
  final _db = DatabaseService();
  final _api = ApiService();

  late TabController _tabController;

  // Tab 0: Laporan Saya
  bool _loadingMyViolations = true;
  bool _syncingOffline = false;
  List<Map<String, dynamic>> _offlineItems = [];
  List<Map<String, dynamic>> _myOnlineViolations = [];
  String _statusFilter = 'ALL'; // 'ALL', 'PENDING', 'APPROVED', 'REJECTED'
  String _periodPreset = 'all'; // 'all', 'today', '7d', '30d', 'custom'
  DateTime? _filterStart;
  DateTime? _filterEnd;

  // Tab 1: Persetujuan PJA
  bool _loadingApprovals = true;
  List<Map<String, dynamic>> _pendingApprovals = [];
  List<Map<String, dynamic>> _approvalHistory = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialIndex.clamp(0, 1),
    );
    _loadAll();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    await Future.wait([
      _loadMyViolations(),
      _loadPendingApprovals(),
    ]);
  }

  Future<void> _loadMyViolations() async {
    setState(() => _loadingMyViolations = true);
    final offline = await _db.getOfflineViolationHistory();

    final res = await _api.getMyPermitViolations(limit: 50);
    List<Map<String, dynamic>> online = [];
    res.fold((_) {}, (data) {
      online = data;
    });

    if (mounted) {
      setState(() {
        _offlineItems = offline;
        _myOnlineViolations = online;
        _loadingMyViolations = false;
      });
    }
  }

  Future<void> _loadPendingApprovals() async {
    setState(() => _loadingApprovals = true);
    final results = await Future.wait([
      _api.getPendingPermitViolationApprovals(limit: 50),
      _api.getPermitViolationApprovalHistory(limit: 50),
    ]);
    List<Map<String, dynamic>> pending = [];
    List<Map<String, dynamic>> history = [];
    results[0].fold((_) {}, (data) {
      pending = data;
    });
    results[1].fold((_) {}, (data) {
      history = data;
    });

    if (mounted) {
      setState(() {
        _pendingApprovals = pending;
        _approvalHistory = history;
        _loadingApprovals = false;
      });
    }
  }

  Future<void> _syncOfflineQueue() async {
    setState(() => _syncingOffline = true);
    await OfflineSyncService.instance.syncPermitViolationQueue();
    await _loadMyViolations();
    if (mounted) setState(() => _syncingOffline = false);
  }

  Map<String, dynamic> _payload(Map<String, dynamic> row) {
    try {
      final data = jsonDecode(row['payload']?.toString() ?? '{}');
      return data is Map ? Map<String, dynamic>.from(data) : {};
    } catch (_) {
      return {};
    }
  }

  @override
  Widget build(BuildContext context) {
    final pendingOfflineCount =
        _offlineItems.where((e) => e['is_synced'] != 1).length;
    final approvalCount = _pendingApprovals.length;

    final tabBar = Container(
      color: Colors.white,
      child: TabBar(
        controller: _tabController,
        indicatorColor: const Color(0xFF0F766E),
        indicatorWeight: 3,
        labelColor: const Color(0xFF0F766E),
        unselectedLabelColor: const Color(0xFF64748B),
        labelStyle:
            const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
        tabs: [
          Tab(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('Laporan Saya'),
                if (pendingOfflineCount > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEA580C),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$pendingOfflineCount',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Tab(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('Persetujuan PJA'),
                if (approvalCount > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDC2626),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$approvalCount',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );

    final bodyContent = TabBarView(
      controller: _tabController,
      children: [
        _buildMyViolationsTab(pendingOfflineCount),
        _buildPendingApprovalsTab(),
      ],
    );

    if (widget.embedded) {
      return Container(
        color: const Color(0xFFF8FAFC),
        child: Column(
          children: [
            tabBar,
            const Divider(height: 1, color: Color(0xFFE2E8F0)),
            Expanded(child: bodyContent),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text(
          'Pelanggaran & Persetujuan PJA',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0.5,
        actions: [
          IconButton(
            tooltip: 'Segarkan Data',
            onPressed: _loadAll,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: tabBar,
        ),
      ),
      body: bodyContent,
    );
  }

  String _formatViolationDate(dynamic raw) {
    final s = (raw ?? '').toString().trim();
    if (s.isEmpty) return '-';
    final dt = DateTime.tryParse(s.replaceFirst(' ', 'T'));
    if (dt != null) {
      return DateFormat('dd MMM yyyy, HH:mm').format(dt.toLocal());
    }
    return s;
  }

  String _activePeriodLabel() {
    switch (_periodPreset) {
      case 'today':
        return 'Hari Ini';
      case '7d':
        return '7 Hari';
      case '30d':
        return '30 Hari';
      case 'custom':
        if (_filterStart != null && _filterEnd != null) {
          return '${DateFormat('dd MMM').format(_filterStart!)} - ${DateFormat('dd MMM').format(_filterEnd!)}';
        }
        return 'Pilih Tanggal';
      default:
        return 'Semua Waktu';
    }
  }

  void _applyPeriodPreset(String preset) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    setState(() {
      _periodPreset = preset;
      if (preset == 'today') {
        _filterStart = today;
        _filterEnd = today;
      } else if (preset == '7d') {
        _filterStart = today.subtract(const Duration(days: 6));
        _filterEnd = today;
      } else if (preset == '30d') {
        _filterStart = today.subtract(const Duration(days: 29));
        _filterEnd = today;
      } else {
        _filterStart = null;
        _filterEnd = null;
      }
    });
  }

  Future<void> _pickCustomDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024, 1, 1),
      lastDate: now.add(const Duration(days: 1)),
      initialDateRange: (_filterStart != null && _filterEnd != null)
          ? DateTimeRange(start: _filterStart!, end: _filterEnd!)
          : DateTimeRange(
              start: DateTime(now.year, now.month, now.day)
                  .subtract(const Duration(days: 6)),
              end: DateTime(now.year, now.month, now.day),
            ),
      helpText: 'Pilih Periode Laporan Pelanggaran',
      saveText: 'Terapkan',
      cancelText: 'Batal',
    );
    if (picked != null && mounted) {
      setState(() {
        _periodPreset = 'custom';
        _filterStart = picked.start;
        _filterEnd = picked.end;
      });
    }
  }

  List<Map<String, dynamic>> _filteredOnlineViolations() {
    return _myOnlineViolations.where((v) {
      final status = v['status']?.toString().toUpperCase() ?? 'PENDING';
      if (_statusFilter != 'ALL' && status != _statusFilter) {
        return false;
      }
      if (_filterStart != null || _filterEnd != null) {
        final rawDate = (v['created_at'] ?? '').toString().trim();
        final dt = DateTime.tryParse(rawDate.replaceFirst(' ', 'T'));
        if (dt != null) {
          final d = DateTime(dt.year, dt.month, dt.day);
          if (_filterStart != null && d.isBefore(_filterStart!)) return false;
          if (_filterEnd != null && d.isAfter(_filterEnd!)) return false;
        }
      }
      return true;
    }).toList();
  }

  // ==========================================
  // TAB 1: LAPORAN SAYA (OFFLINE + ONLINE TRACKING)
  // ==========================================
  Widget _buildMyViolationsTab(int pendingOfflineCount) {
    if (_loadingMyViolations) {
      return const Center(child: CircularProgressIndicator());
    }

    final filteredList = _filteredOnlineViolations();
    final totalCnt = _myOnlineViolations.length;
    final pendingCnt = _myOnlineViolations
        .where((v) =>
            (v['status'] ?? 'PENDING').toString().toUpperCase() == 'PENDING')
        .length;
    final approvedCnt = _myOnlineViolations
        .where((v) =>
            (v['status'] ?? '').toString().toUpperCase() == 'APPROVED')
        .length;
    final rejectedCnt = _myOnlineViolations
        .where((v) =>
            (v['status'] ?? '').toString().toUpperCase() == 'REJECTED')
        .length;

    Widget kpiItem(String label, int val, Color color) {
      return Expanded(
        child: Column(
          children: [
            Text(
              '$val',
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w900, color: color),
            ),
            const SizedBox(height: 1),
            Text(
              label,
              style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF64748B)),
            ),
          ],
        ),
      );
    }

    final visibleOfflineItems = _myOnlineViolations.isNotEmpty
        ? _offlineItems.where((row) => row['is_synced'] != 1).toList()
        : _offlineItems;

    return RefreshIndicator(
      onRefresh: _loadMyViolations,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          // Banner Status Antrean Offline
          if (pendingOfflineCount > 0)
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF7ED),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFFED7AA)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.cloud_upload_outlined,
                          color: Color(0xFFEA580C), size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '$pendingOfflineCount laporan offline tersimpan di HP',
                          style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                              fontSize: 12.5),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 38,
                    child: ElevatedButton.icon(
                      onPressed: _syncingOffline ? null : _syncOfflineQueue,
                      icon: _syncingOffline
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.sync_rounded, size: 17),
                      label: Text(_syncingOffline
                          ? 'Mengirim laporan...'
                          : 'Kirim Antrean Sekarang'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFEA580C),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Ringkasan KPI Terpadu
          if (_myOnlineViolations.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  kpiItem('Total', totalCnt, const Color(0xFF0F172A)),
                  Container(
                      width: 1, height: 24, color: const Color(0xFFE2E8F0)),
                  kpiItem('Menunggu', pendingCnt, const Color(0xFFD97706)),
                  Container(
                      width: 1, height: 24, color: const Color(0xFFE2E8F0)),
                  kpiItem('Disetujui', approvedCnt, const Color(0xFF059669)),
                  Container(
                      width: 1, height: 24, color: const Color(0xFFE2E8F0)),
                  kpiItem('Ditolak', rejectedCnt, const Color(0xFFDC2626)),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Toolbar Filter Status + Periode
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2E8F0).withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final f in const [
                          ('ALL', 'Semua'),
                          ('PENDING', 'Menunggu'),
                          ('APPROVED', 'Disetujui'),
                          ('REJECTED', 'Ditolak'),
                        ])
                          GestureDetector(
                            onTap: () => setState(() => _statusFilter = f.$1),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: _statusFilter == f.$1
                                    ? Colors.white
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                                boxShadow: _statusFilter == f.$1
                                    ? [
                                        BoxShadow(
                                            color: Colors.black
                                                .withValues(alpha: 0.05),
                                            blurRadius: 3,
                                            offset: const Offset(0, 1))
                                      ]
                                    : null,
                              ),
                              child: Text(
                                f.$2,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: _statusFilter == f.$1
                                      ? const Color(0xFF0F172A)
                                      : const Color(0xFF64748B),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              PopupMenuButton<String>(
                onSelected: (val) {
                  if (val == 'custom') {
                    _pickCustomDateRange();
                  } else {
                    _applyPeriodPreset(val);
                  }
                },
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                      value: 'all',
                      child: Text('Semua Waktu',
                          style: TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w600))),
                  PopupMenuItem(
                      value: 'today',
                      child: Text('Hari Ini',
                          style: TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w600))),
                  PopupMenuItem(
                      value: '7d',
                      child: Text('7 Hari Terakhir',
                          style: TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w600))),
                  PopupMenuItem(
                      value: '30d',
                      child: Text('30 Hari Terakhir',
                          style: TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w600))),
                  PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'custom',
                    child: Row(
                      children: [
                        Icon(Icons.date_range_rounded,
                            size: 16, color: Color(0xFF0F766E)),
                        SizedBox(width: 8),
                        Text('Pilih Tanggal...',
                            style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0F766E))),
                      ],
                    ),
                  ),
                ],
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: _periodPreset == 'all'
                        ? Colors.white
                        : const Color(0xFFF0FDFA),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _periodPreset == 'all'
                          ? const Color(0xFFE2E8F0)
                          : const Color(0xFF99F6E4),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.calendar_today_rounded,
                        size: 12.5,
                        color: _periodPreset == 'all'
                            ? const Color(0xFF64748B)
                            : const Color(0xFF0F766E),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _activePeriodLabel(),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: _periodPreset == 'all'
                              ? const Color(0xFF334155)
                              : const Color(0xFF0F766E),
                        ),
                      ),
                      const Icon(Icons.keyboard_arrow_down_rounded,
                          size: 15, color: Color(0xFF64748B)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (filteredList.isEmpty && _offlineItems.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 64),
              child: Center(
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: const BoxDecoration(
                        color: Color(0xFFF1F5F9),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.assignment_outlined,
                          size: 32, color: Color(0xFF64748B)),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _myOnlineViolations.isEmpty
                          ? 'Belum ada laporan pelanggaran yang diajukan.'
                          : 'Tidak ada laporan sesuai filter aktif.',
                      style: const TextStyle(
                          color: Color(0xFF475569),
                          fontWeight: FontWeight.w700,
                          fontSize: 13),
                    ),
                    if (_statusFilter != 'ALL' || _periodPreset != 'all') ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () {
                          setState(() {
                            _statusFilter = 'ALL';
                            _applyPeriodPreset('all');
                          });
                        },
                        icon: const Icon(Icons.refresh_rounded, size: 15),
                        label: const Text('Reset Filter',
                            style: TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ],
                ),
              ),
            ),

          // Render Online Reports
          ...filteredList.map((v) => _buildOnlineViolationCard(v)),

          // Render Offline Queue Reports (hanya tampilkan yang belum tersinkron jika daftar online sudah terisi)
          if (visibleOfflineItems.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              _myOnlineViolations.isNotEmpty
                  ? 'Antrean Menunggu Sinkronisasi'
                  : 'Arsip Laporan di Perangkat Ini',
              style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                  color: Color(0xFF475569)),
            ),
            const SizedBox(height: 10),
            ...visibleOfflineItems.map((row) => _buildOfflineCard(row)),
          ],
        ],
      ),
    );
  }

  Widget _buildOnlineViolationCard(Map<String, dynamic> v) {
    final status = v['status']?.toString().toUpperCase() ?? 'PENDING';
    final violatorName = v['violator_name']?.toString() ?? 'Karyawan';
    final violatorNik = v['violator_nik']?.toString() ?? '-';
    final violationType = v['violation_type']?.toString() ?? 'Pelanggaran K3';
    final desc = (v['violation_description'] ?? '').toString().trim();
    final location = (v['violation_location'] ?? '').toString().trim();
    final company = v['violator_company']?.toString() ?? '-';
    final formattedDate = _formatViolationDate(v['created_at']);
    final totalApp = v['total_approvers'] ?? 0;
    final approvedCount = v['approved_count'] ?? 0;
    final approvers = (v['approvers'] as List?) ?? [];
    final photoUrl = (v['photo_url'] ?? '').toString().trim();
    final hasGps = v['latitude'] != null && v['longitude'] != null;

    final displayTitle =
        (violationType.trim().toLowerCase() == 'other' && desc.isNotEmpty)
            ? 'Other — $desc'
            : violationType;

    Color badgeColor;
    Color badgeTextColor;
    String badgeText;
    IconData badgeIcon;

    if (status == 'APPROVED') {
      badgeColor = const Color(0xFFECFDF5);
      badgeTextColor = const Color(0xFF047857);
      badgeText = 'DISETUJUI';
      badgeIcon = Icons.verified_rounded;
    } else if (status == 'REJECTED') {
      badgeColor = const Color(0xFFFEF2F2);
      badgeTextColor = const Color(0xFFDC2626);
      badgeText = 'DITOLAK';
      badgeIcon = Icons.cancel_rounded;
    } else {
      badgeColor = const Color(0xFFFFFBEB);
      badgeTextColor = const Color(0xFFB45309);
      badgeText = 'MENUNGGU PJA ($approvedCount/$totalApp)';
      badgeIcon = Icons.hourglass_top_rounded;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _showViolationDetailSheet(v),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Bar: Status Pill + Date + Share Icon
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: badgeColor,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(badgeIcon, size: 12, color: badgeTextColor),
                          const SizedBox(width: 4),
                          Text(
                            badgeText,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: badgeTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Text(
                      formattedDate,
                      style: const TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => ViolationReceiptPdfService.createAndShare(v),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.share_outlined,
                            size: 15, color: Color(0xFF0F172A)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Karyawan Pelanggar
                Text(
                  violatorName,
                  style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14.5,
                      color: Color(0xFF0F172A)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  'NIK: $violatorNik • $company',
                  style:
                      const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 10),

                // Kotak Ringkasan Pelanggaran
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayTitle,
                        style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                            color: Color(0xFF0F172A)),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (violationType.trim().toLowerCase() != 'other' &&
                          desc.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          desc,
                          style: const TextStyle(
                              fontSize: 11.5, color: Color(0xFF475569)),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (location.isNotEmpty)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.place_outlined,
                                    size: 12.5, color: Color(0xFF64748B)),
                                const SizedBox(width: 3),
                                Text(
                                  location,
                                  style: const TextStyle(
                                      fontSize: 10.5,
                                      color: Color(0xFF475569),
                                      fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          if (hasGps)
                            const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.gps_fixed_rounded,
                                    size: 12, color: Color(0xFF16A34A)),
                                SizedBox(width: 3),
                                Text(
                                  'GPS',
                                  style: TextStyle(
                                      fontSize: 10.5,
                                      color: Color(0xFF16A34A),
                                      fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                          if (photoUrl.isNotEmpty)
                            const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.photo_camera_outlined,
                                    size: 12, color: Color(0xFF0284C7)),
                                SizedBox(width: 3),
                                Text(
                                  'Foto Bukti',
                                  style: TextStyle(
                                      fontSize: 10.5,
                                      color: Color(0xFF0284C7),
                                      fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ],
                  ),
                ),

                if (approvers.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: approvers.map((app) {
                            final appStatus =
                                app['status']?.toString().toUpperCase() ??
                                    'PENDING';
                            final appName =
                                app['approver_name']?.toString() ?? 'PJA';
                            final stColor = appStatus == 'APPROVED'
                                ? const Color(0xFF059669)
                                : (appStatus == 'REJECTED'
                                    ? const Color(0xFFDC2626)
                                    : const Color(0xFFD97706));
                            final stIcon = appStatus == 'APPROVED'
                                ? Icons.check_circle_rounded
                                : (appStatus == 'REJECTED'
                                    ? Icons.cancel_rounded
                                    : Icons.schedule_rounded);
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: stColor.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(stIcon, size: 11, color: stColor),
                                  const SizedBox(width: 4),
                                  Text(
                                    appName,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: stColor,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded,
                          size: 18, color: Color(0xFF94A3B8)),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOfflineCard(Map<String, dynamic> row) {
    final data = _payload(row);
    final synced = row['is_synced'] == 1;
    final name = data['violatorName']?.toString() ?? 'Karyawan';
    final nik = data['violatorNik']?.toString() ?? '-';
    final company = data['violatorCompany']?.toString() ?? '';
    final type = data['kriteriaNama']?.toString() ?? 'Pelanggaran K3';
    final desc = (data['uraian'] ?? data['violationDescription'] ?? '').toString().trim();
    final location = (data['lokasi'] ?? data['violationLocation'] ?? '').toString().trim();
    final formattedDate = _formatViolationDate(row['created_at']);
    final photoPath = data['photoPath']?.toString() ?? '';
    final hasPhoto = photoPath.isNotEmpty && File(photoPath).existsSync();
    final displayTitle =
        (type.trim().toLowerCase() == 'other' && desc.isNotEmpty)
            ? 'Other — $desc'
            : type;

    final badgeColor =
        synced ? const Color(0xFFECFDF5) : const Color(0xFFFFF7ED);
    final badgeTextColor =
        synced ? const Color(0xFF047857) : const Color(0xFFC2410C);
    final badgeIcon =
        synced ? Icons.check_circle_rounded : Icons.schedule_send_rounded;
    final badgeText = synced ? 'TERSINKRON' : 'ANTREAN LOKAL';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Bar: Status Pill + Date + Share Icon (seragam dengan card online)
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeColor,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(badgeIcon, size: 12, color: badgeTextColor),
                    const SizedBox(width: 4),
                    Text(
                      badgeText,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: badgeTextColor,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Text(
                formattedDate,
                style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600),
              ),
              const SizedBox(width: 8),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () async {
                  final latestPdf = await ViolationReceiptPdfService.create(
                    data,
                    isOfflineQueue: true,
                  );
                  await ViolationReceiptPdfService.share(latestPdf);
                },
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.share_outlined,
                      size: 15, color: Color(0xFF0F172A)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Karyawan Pelanggar
          Text(
            name,
            style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 14.5,
                color: Color(0xFF0F172A)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            company.isNotEmpty ? 'NIK: $nik • $company' : 'NIK: $nik',
            style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 10),

          // Kotak Ringkasan Pelanggaran
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayTitle,
                  style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                      color: Color(0xFF0F172A)),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (type.trim().toLowerCase() != 'other' &&
                    desc.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    desc,
                    style: const TextStyle(
                        fontSize: 11.5, color: Color(0xFF475569)),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                if (location.isNotEmpty || hasPhoto) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (location.isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.location_on_outlined,
                                size: 13, color: Color(0xFF64748B)),
                            const SizedBox(width: 3),
                            Text(
                              location,
                              style: const TextStyle(
                                  fontSize: 11, color: Color(0xFF64748B)),
                            ),
                          ],
                        ),
                      if (hasPhoto)
                        const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.photo_camera_outlined,
                                size: 12, color: Color(0xFF0284C7)),
                            SizedBox(width: 3),
                            Text(
                              'Foto Bukti',
                              style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0284C7)),
                            ),
                          ],
                        ),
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

  // ==========================================
  // TAB 2: PERSETUJUAN PJA (APPROVAL INBOX)
  // ==========================================
  Widget _buildPendingApprovalsTab() {
    if (_loadingApprovals) {
      return const Center(child: CircularProgressIndicator());
    }

    return RefreshIndicator(
      onRefresh: _loadPendingApprovals,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF0FDFA),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFCCFBF1)),
            ),
            child: Row(
              children: [
                const Icon(Icons.verified_user_rounded,
                    color: Color(0xFF0F766E), size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _pendingApprovals.isEmpty
                        ? 'Tidak ada permohonan persetujuan pelanggaran saat ini.'
                        : '${_pendingApprovals.length} laporan pelanggaran membutuhkan persetujuan Anda sebagai PJA.',
                    style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        color: Color(0xFF0F766E)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          if (_pendingApprovals.isEmpty && _approvalHistory.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 80),
              child: Center(
                child: Column(
                  children: [
                    Icon(Icons.check_circle_outline_rounded,
                        size: 60, color: Colors.teal.shade200),
                    const SizedBox(height: 12),
                    const Text(
                      'Semua Laporan Telah Diproses',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A)),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Anda tidak memiliki antrean persetujuan pelanggaran yang tertunda.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),

          ..._pendingApprovals.map((item) => _buildApprovalCard(item)),

          if (_approvalHistory.isNotEmpty) ...[
            SizedBox(height: _pendingApprovals.isNotEmpty ? 16 : 2),
            Row(
              children: [
                const Icon(Icons.history_rounded,
                    size: 16, color: Color(0xFF475569)),
                const SizedBox(width: 6),
                const Text(
                  'Riwayat Persetujuan PJA',
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: Color(0xFF334155)),
                ),
                const Spacer(),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${_approvalHistory.length} Diproses',
                    style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF475569)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ..._approvalHistory.map((item) => _buildApprovalHistoryCard(item)),
          ],
        ],
      ),
    );
  }

  Widget _buildApprovalHistoryCard(Map<String, dynamic> item) {
    final approverStatus =
        (item['approver_status'] ?? item['status'] ?? 'APPROVED')
            .toString()
            .toUpperCase();
    final overallStatus =
        (item['status'] ?? approverStatus).toString().toUpperCase();
    final isApproved = approverStatus == 'APPROVED';
    final violatorName = item['violator_name']?.toString() ?? 'Karyawan';
    final violatorNik = item['violator_nik']?.toString() ?? '-';
    final company = item['violator_company']?.toString() ?? '-';
    final violationType =
        item['violation_type']?.toString() ?? 'Pelanggaran K3';
    final desc = (item['violation_description'] ?? '').toString().trim();
    final location = (item['violation_location'] ?? '').toString().trim();
    final approverNotes = (item['approver_notes'] ?? '').toString().trim();
    final actionDate =
        _formatViolationDate(item['action_at'] ?? item['created_at']);

    final displayTitle =
        (violationType.trim().toLowerCase() == 'other' && desc.isNotEmpty)
            ? 'Other — $desc'
            : violationType;

    final badgeColor =
        isApproved ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2);
    final badgeTextColor =
        isApproved ? const Color(0xFF047857) : const Color(0xFFDC2626);
    final badgeIcon =
        isApproved ? Icons.verified_rounded : Icons.cancel_rounded;
    final badgeText = isApproved ? 'ANDA SETUJUI' : 'ANDA TOLAK';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _showViolationDetailSheet(item),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: badgeColor,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(badgeIcon, size: 12, color: badgeTextColor),
                          const SizedBox(width: 4),
                          Text(
                            badgeText,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: badgeTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Text(
                      actionDate,
                      style: const TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => ViolationReceiptPdfService.createAndShare(item),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.share_outlined,
                            size: 15, color: Color(0xFF0F172A)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  violatorName,
                  style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14.5,
                      color: Color(0xFF0F172A)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  'NIK: $violatorNik • $company',
                  style:
                      const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayTitle,
                        style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                            color: Color(0xFF0F172A)),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (violationType.trim().toLowerCase() != 'other' &&
                          desc.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          desc,
                          style: const TextStyle(
                              fontSize: 11.5, color: Color(0xFF475569)),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      if (location.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Icon(Icons.location_on_outlined,
                                size: 13, color: Color(0xFF64748B)),
                            const SizedBox(width: 3),
                            Expanded(
                              child: Text(
                                location,
                                style: const TextStyle(
                                    fontSize: 11, color: Color(0xFF64748B)),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (approverNotes.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Catatan Anda: $approverNotes',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: isApproved
                                  ? const Color(0xFF047857)
                                  : const Color(0xFFB91C1C)),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text(
                      'Status Akhir: ${overallStatus == 'APPROVED' ? 'Disetujui (Masuk Sistem)' : overallStatus == 'REJECTED' ? 'Ditolak' : 'Menunggu PJA Lain'}',
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF64748B)),
                    ),
                    const Spacer(),
                    const Icon(Icons.chevron_right_rounded,
                        size: 18, color: Color(0xFF94A3B8)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildApprovalCard(Map<String, dynamic> item) {
    final violationId =
        int.tryParse('${item['violation_id'] ?? item['id'] ?? 0}') ?? 0;
    final violatorName = item['violator_name']?.toString() ?? 'Karyawan';
    final violatorNik = item['violator_nik']?.toString() ?? '-';
    final company = item['violator_company']?.toString() ?? '-';
    final department = item['violator_department']?.toString() ?? '-';
    final permitNumber = item['permit_number']?.toString() ?? '-';
    final violationType =
        item['violation_type']?.toString() ?? 'Pelanggaran K3';
    final desc = item['violation_description']?.toString() ?? '-';
    final location = item['violation_location']?.toString() ?? 'Area Tambang';
    final actionTaken = item['action_taken']?.toString() ?? '-';
    final reportedByName = item['reported_by_name']?.toString() ?? 'Pengawas';
    final createdAt = item['created_at']?.toString() ?? '-';
    final totalApp = item['total_approvers'] ?? 1;
    final approvedCount = item['approved_count'] ?? 0;
    final photoUrl = item['photo_url']?.toString() ?? '';

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFCBD5E1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Bar Pelanggaran
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              color: Color(0xFFFEF2F2),
              borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
            ),
            child: Row(
              children: [
                const Icon(Icons.warning_amber_rounded,
                    color: Color(0xFFDC2626), size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    violationType,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: Color(0xFFDC2626)),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: Text(
                    'PJA: $approvedCount/$totalApp',
                    style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFDC2626)),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => ViolationReceiptPdfService.createAndShare({
                    ...item,
                    'status': 'PENDING',
                  }),
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFFECACA)),
                    ),
                    child: const Icon(Icons.share_outlined,
                        size: 15, color: Color(0xFFDC2626)),
                  ),
                ),
              ],
            ),
          ),

          // Body
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Violator Info
                Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: const Color(0xFFEF4444).withValues(alpha: 0.12),
                      child: const Icon(Icons.person_rounded,
                          color: Color(0xFFDC2626)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            violatorName,
                            style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                                color: Color(0xFF0F172A)),
                          ),
                          Text(
                            'NIK: $violatorNik • $company',
                            style: const TextStyle(
                                fontSize: 11, color: Color(0xFF64748B)),
                          ),
                          if (department.isNotEmpty && department != '-')
                            Text('Dept: $department',
                                style: const TextStyle(
                                    fontSize: 11, color: Color(0xFF64748B))),
                          if (permitNumber.isNotEmpty && permitNumber != '-')
                            Text('No Permit: $permitNumber',
                                style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF0284C7),
                                    fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ],
                ),
                const Divider(height: 20, color: Color(0xFFF1F5F9)),

                _detailRow('Lokasi Kejadian', location),
                if (item['latitude'] != null && item['longitude'] != null) ...[
                  const SizedBox(height: 6),
                  _detailRow('Koordinat GPS',
                      '${double.tryParse('${item['latitude']}')?.toStringAsFixed(6) ?? item['latitude']}, ${double.tryParse('${item['longitude']}')?.toStringAsFixed(6) ?? item['longitude']}'),
                ],
                const SizedBox(height: 6),
                _detailRow('Uraian Kejadian', desc),
                const SizedBox(height: 6),
                _detailRow('Tindakan Awal', actionTaken),
                const SizedBox(height: 6),
                _detailRow('Dilaporkan Oleh', '$reportedByName ($createdAt)'),

                if (photoUrl.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _buildPhotoThumbnail(photoUrl),
                ],

                const SizedBox(height: 16),

                // Action Buttons
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _confirmAction(
                          violationId: violationId,
                          action: 'REJECT',
                          violatorName: violatorName,
                        ),
                        icon: const Icon(Icons.close_rounded, size: 16),
                        label: const Text('Tolak'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFDC2626),
                          side: const BorderSide(color: Color(0xFFDC2626)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton.icon(
                        onPressed: () => _confirmAction(
                          violationId: violationId,
                          action: 'APPROVE',
                          violatorName: violatorName,
                        ),
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: const Text('Setujui Pelanggaran'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF059669),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                          elevation: 1,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Color(0xFF64748B))),
        const SizedBox(height: 1),
        Text(value,
            style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: Color(0xFF1E293B))),
      ],
    );
  }

  // ==========================================
  // CONFIRM ACTION (APPROVE / REJECT)
  // ==========================================
  void _confirmAction({
    required int violationId,
    required String action,
    required String violatorName,
  }) {
    final bool isReject = action == 'REJECT';
    final notesCtrl = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Icon(
              isReject
                  ? Icons.cancel_outlined
                  : Icons.check_circle_outline_rounded,
              color: isReject ? const Color(0xFFDC2626) : const Color(0xFF059669),
            ),
            const SizedBox(width: 8),
            Text(
              isReject ? 'Tolak Pelanggaran' : 'Setujui Pelanggaran',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isReject
                  ? 'Apakah Anda yakin ingin menolak laporan pelanggaran atas nama $violatorName?'
                  : 'Dengan menyetujui laporan ini, jika seluruh PJA yang ditunjuk telah menyetujui, catatan pelanggaran akan resmi masuk ke database sistem.',
              style: const TextStyle(fontSize: 13, color: Color(0xFF334155)),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: notesCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                hintText: isReject
                    ? 'Wajib berikan alasan penolakan...'
                    : 'Catatan PJA (opsional)...',
                hintStyle: const TextStyle(fontSize: 12),
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                contentPadding: const EdgeInsets.all(12),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (isReject && notesCtrl.text.trim().isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Alasan penolakan wajib diisi.'),
                    backgroundColor: Color(0xFFDC2626),
                  ),
                );
                return;
              }

              Navigator.pop(dialogCtx);
              HapticFeedback.mediumImpact();

              final res = await _api.actionPermitViolationApproval(
                violationId,
                action,
                notes: notesCtrl.text.trim(),
              );

              res.fold(
                (err) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(err['message']?.toString() ??
                          'Gagal memproses persetujuan.'),
                      backgroundColor: const Color(0xFFDC2626),
                    ),
                  );
                },
                (success) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(success['message']?.toString() ??
                          'Persetujuan berhasil disimpan.'),
                      backgroundColor: isReject
                          ? const Color(0xFFDC2626)
                          : const Color(0xFF059669),
                    ),
                  );
                  _loadAll();
                },
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: isReject
                  ? const Color(0xFFDC2626)
                  : const Color(0xFF059669),
              foregroundColor: Colors.white,
            ),
            child: Text(isReject ? 'Ya, Tolak' : 'Ya, Setujui'),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // DETAIL BOTTOM SHEET
  // ==========================================
  void _showViolationDetailSheet(Map<String, dynamic> v) {
    final violatorName = v['violator_name']?.toString() ?? 'Karyawan';
    final violatorNik = v['violator_nik']?.toString() ?? '-';
    final company = v['violator_company']?.toString() ?? '-';
    final dept = v['violator_department']?.toString() ?? '-';
    final permit = v['permit_number']?.toString() ?? '-';
    final type = v['violation_type']?.toString() ?? 'Pelanggaran K3';
    final desc = v['violation_description']?.toString() ?? '-';
    final location = v['violation_location']?.toString() ?? 'Area Tambang';
    final action = v['action_taken']?.toString() ?? '-';
    final status = v['status']?.toString().toUpperCase() ?? 'PENDING';
    final approvers = (v['approvers'] as List?) ?? [];
    final rejectionReason = v['rejection_reason']?.toString();
    final photoUrl = v['photo_url']?.toString() ?? '';
    final violationId = int.tryParse('${v['id'] ?? v['violation_id'] ?? 0}') ?? 0;
    final currentUserNik = (PreferenceService.getProfile()?.noNik ??
            PreferenceService.getOfflineNik() ??
            '')
        .trim();
    final canCurrentUserApprove = status == 'PENDING' &&
        violationId > 0 &&
        currentUserNik.isNotEmpty &&
        approvers.any((app) =>
            (app['approver_nik']?.toString().trim() ?? '') == currentUserNik &&
            (app['status']?.toString().toUpperCase() ?? 'PENDING') == 'PENDING');

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.85,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle bar
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 8),
              child: Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Text(
                        'Detail Status Pelanggaran',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            color: Color(0xFF0F172A)),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: status == 'APPROVED'
                              ? const Color(0xFFDCFCE7)
                              : (status == 'REJECTED'
                                  ? const Color(0xFFFEE2E2)
                                  : const Color(0xFFFEF3C7)),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          status == 'APPROVED'
                              ? 'Disetujui'
                              : (status == 'REJECTED'
                                  ? 'Ditolak'
                                  : 'Menunggu PJA'),
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: status == 'APPROVED'
                                ? const Color(0xFF047857)
                                : (status == 'REJECTED'
                                    ? const Color(0xFFDC2626)
                                    : const Color(0xFFB45309)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Bagikan PDF',
                        onPressed: () => ViolationReceiptPdfService.createAndShare(v),
                        icon: const Icon(Icons.share_outlined,
                            size: 19, color: Color(0xFF0F172A)),
                        style: IconButton.styleFrom(
                          backgroundColor: const Color(0xFFF1F5F9),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                  _detailRow('Karyawan Pelanggar', '$violatorName ($violatorNik)'),
                  const SizedBox(height: 10),
                  _detailRow('Perusahaan & Departemen', '$company • $dept'),
                  const SizedBox(height: 10),
                  if (permit.isNotEmpty && permit != '-') ...[
                    _detailRow('Nomor Mine Permit', permit),
                    const SizedBox(height: 10),
                  ],
                  _detailRow('Kriteria Pelanggaran', type),
                  const SizedBox(height: 10),
                  _detailRow('Lokasi Kejadian', location),
                  if (v['latitude'] != null && v['longitude'] != null) ...[
                    const SizedBox(height: 10),
                    _detailRow('Koordinat GPS',
                        '${double.tryParse('${v['latitude']}')?.toStringAsFixed(6) ?? v['latitude']}, ${double.tryParse('${v['longitude']}')?.toStringAsFixed(6) ?? v['longitude']}'),
                  ],
                  const SizedBox(height: 10),
                  _detailRow('Kronologi / Uraian', desc),
                  const SizedBox(height: 10),
                  _detailRow('Tindakan Diambil', action),
                  if (photoUrl.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _buildPhotoThumbnail(photoUrl),
                  ],
                  const SizedBox(height: 14),

                  if (rejectionReason != null && rejectionReason.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFFECACA)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.error_outline_rounded,
                                  color: Color(0xFFDC2626), size: 16),
                              SizedBox(width: 6),
                              Text('Alasan Penolakan:',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFFDC2626),
                                      fontSize: 12)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(rejectionReason,
                              style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // PJA Status List
                  const Text(
                    'Status Persetujuan PJA Lapangan:',
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: Color(0xFF0F172A)),
                  ),
                  const SizedBox(height: 8),

                  ...approvers.map((app) {
                    final appStatus =
                        app['status']?.toString().toUpperCase() ?? 'PENDING';
                    final appName = app['approver_name']?.toString() ?? 'PJA';
                    final appNik = app['approver_nik']?.toString() ?? '-';
                    final appPos = app['approver_position']?.toString() ??
                        app['approver_department']?.toString() ??
                        'Pengawas';
                    final notes = app['notes']?.toString();
                    final actionAt = app['action_at']?.toString();

                    Color stColor = appStatus == 'APPROVED'
                        ? const Color(0xFF059669)
                        : (appStatus == 'REJECTED'
                            ? const Color(0xFFDC2626)
                            : const Color(0xFFD97706));
                    String stLabel = appStatus == 'APPROVED'
                        ? 'Disetujui'
                        : (appStatus == 'REJECTED'
                            ? 'Ditolak'
                            : 'Menunggu Persetujuan');

                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 16,
                            backgroundColor: stColor.withValues(alpha: 0.15),
                            child: Icon(
                              appStatus == 'APPROVED'
                                  ? Icons.check_circle_rounded
                                  : (appStatus == 'REJECTED'
                                      ? Icons.cancel_rounded
                                      : Icons.schedule_rounded),
                              size: 18,
                              color: stColor,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(appName,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13)),
                                Text('NIK: $appNik • $appPos',
                                    style: const TextStyle(
                                        fontSize: 11, color: Color(0xFF64748B))),
                                if (notes != null && notes.isNotEmpty)
                                  Text('Catatan: "$notes"',
                                      style: const TextStyle(
                                          fontSize: 11,
                                          fontStyle: FontStyle.italic)),
                                if (actionAt != null && actionAt.isNotEmpty)
                                  Text('Diproses $actionAt',
                                      style: const TextStyle(
                                          fontSize: 10,
                                          color: Color(0xFF94A3B8))),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: stColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              stLabel,
                              style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: stColor),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                  if (canCurrentUserApprove) ...[
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _confirmAction(
                                violationId: violationId,
                                action: 'REJECT',
                                violatorName: violatorName,
                              );
                            },
                            icon: const Icon(Icons.close_rounded, size: 16),
                            label: const Text('Tolak'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFDC2626),
                              side: const BorderSide(color: Color(0xFFDC2626)),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _confirmAction(
                                violationId: violationId,
                                action: 'APPROVE',
                                violatorName: violatorName,
                              );
                            },
                            icon: const Icon(Icons.check_rounded, size: 18),
                            label: const Text('Setujui Pelanggaran'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF059669),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10)),
                              elevation: 1,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPhotoThumbnail(String photoUrl) {
    if (photoUrl.isEmpty) return const SizedBox.shrink();
    final fullUrl = _api.resolveImageUrl(photoUrl);

    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.photo_camera_rounded,
                  size: 13, color: Color(0xFF64748B)),
              SizedBox(width: 4),
              Text(
                'Bukti Foto Pelanggaran:',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF64748B),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          GestureDetector(
            onTap: () => _showFullImageDialog(fullUrl),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                alignment: Alignment.bottomRight,
                children: [
                  Image.network(
                    fullUrl,
                    width: double.infinity,
                    height: 150,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) => Container(
                      width: double.infinity,
                      height: 80,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFCBD5E1)),
                      ),
                      child: const Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.broken_image_rounded,
                                size: 18, color: Color(0xFF94A3B8)),
                            SizedBox(width: 6),
                            Text(
                              'Foto tidak dapat dimuat',
                              style: TextStyle(
                                  fontSize: 11, color: Color(0xFF94A3B8)),
                            ),
                          ],
                        ),
                      ),
                    ),
                    loadingBuilder: (context, child, progress) {
                      if (progress == null) return child;
                      return Container(
                        width: double.infinity,
                        height: 150,
                        color: const Color(0xFFF1F5F9),
                        child: const Center(
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      );
                    },
                  ),
                  Container(
                    margin: const EdgeInsets.all(8),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.zoom_in_rounded,
                            size: 14, color: Colors.white),
                        SizedBox(width: 4),
                        Text(
                          'Lihat Foto',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showFullImageDialog(String fullUrl) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: InteractiveViewer(
                panEnabled: true,
                minScale: 0.5,
                maxScale: 4.0,
                child: Image.network(
                  fullUrl,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stackTrace) => Container(
                    padding: const EdgeInsets.all(24),
                    color: Colors.white,
                    child: const Text('Gagal memuat gambar ukuran penuh.'),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: CircleAvatar(
                backgroundColor: Colors.black.withValues(alpha: 0.6),
                child: IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
