import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../services/preference.dart';
import '../../services/settling_pond_service.dart';

class SettlingPondPage extends StatefulWidget {
  const SettlingPondPage({super.key});

  @override
  State<SettlingPondPage> createState() => _SettlingPondPageState();
}

class _SettlingPondPageState extends State<SettlingPondPage> with SingleTickerProviderStateMixin {
  static const Color _accent = Color(0xFF0D9488);
  static const Color _accentDark = Color(0xFF115E59);

  final SettlingPondService _service = SettlingPondService();
  late TabController _tabController;

  bool _isLoading = true;
  String? _errorMsg;
  SettlingPondDashboardData? _data;
  String _selectedLocation = 'Semua';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _errorMsg = null;
    });
    try {
      final res = await _service.getDashboard(location: _selectedLocation, limit: 30);
      if (!mounted) return;
      setState(() {
        _data = res;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMsg = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Color _statusColor(String status) {
    switch (status.toUpperCase()) {
      case 'KRITIS':
        return const Color(0xFFDC2626);
      case 'WASPADA':
        return const Color(0xFFD97706);
      default:
        return const Color(0xFF059669);
    }
  }

  String _formatDateTime(String? iso) {
    if (iso == null || iso.isEmpty) return '-';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return iso;
    return DateFormat('dd MMM yyyy HH:mm').format(dt.toLocal());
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
              'Settling Pond',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
            ),
            Text(
              'Monitoring Kolam & Daily Check',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: _accent),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () => _openDailyCheckSheet(),
            icon: const Icon(Icons.fact_check_outlined, size: 17, color: _accent),
            label: const Text(
              'Daily Check',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _accent),
            ),
          ),
          IconButton(
            tooltip: 'Muat Ulang',
            icon: const Icon(Icons.refresh_rounded, color: Color(0xFF334155)),
            onPressed: _loadData,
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
            Tab(text: 'Monitoring Kolam'),
            Tab(text: 'Riwayat Daily Check'),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openDailyCheckSheet(),
        backgroundColor: _accent,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_task_rounded),
        label: const Text('Isi Daily Check', style: TextStyle(fontWeight: FontWeight.w700)),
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
                onPressed: _loadData,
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
        _buildHistoryTab(data),
      ],
    );
  }

  Widget _buildMonitoringTab(SettlingPondDashboardData data) {
    return RefreshIndicator(
      color: _accent,
      onRefresh: _loadData,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 90),
        children: [
          // Header Banner
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [_accentDark, _accent],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.waves_rounded, color: Colors.white, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Status Kolam Pengendap Tambang',
                            style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800),
                          ),
                          Text(
                            'Terakhir update: ${_formatDateTime(data.liveMudTime)}',
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      _summaryStat('Total Kolam', '${data.totalPonds}'),
                      _dividerV(),
                      _summaryStat('Status Aman', '${data.amanCount}'),
                      _dividerV(),
                      _summaryStat('Perlu Perhatian', '${data.attentionCount}'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          ...data.ponds.map(_buildPondCard),
        ],
      ),
    );
  }

  Widget _summaryStat(String label, String val) {
    return Expanded(
      child: Column(
        children: [
          Text(val, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: Colors.white)),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(fontSize: 10, color: Colors.white.withValues(alpha: 0.85), fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _dividerV() => Container(width: 1, height: 24, color: Colors.white.withValues(alpha: 0.2));

  Widget _buildPondCard(SettlingPondItem pond) {
    final sColor = _statusColor(pond.status);
    final check = pond.latestCheck;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 10, offset: const Offset(0, 3)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: _accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.water_damage_outlined, color: _accent, size: 19),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(pond.location, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                    Text(
                      check != null
                          ? 'Daily check: ${check.checkDate} (${check.shift})'
                          : 'Data air terakhir: ${pond.lastManualDate ?? '-'}',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(color: sColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
                child: Text(pond.status, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: sColor)),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Water quality row
          Row(
            children: [
              _metricTile('pH', pond.ph != null ? pond.ph!.toStringAsFixed(2) : '-', const Color(0xFF059669)),
              const SizedBox(width: 8),
              _metricTile('TSS', pond.tss != null ? '${pond.tss!.toStringAsFixed(0)} mg/L' : '-', const Color(0xFF0284C7)),
              const SizedBox(width: 8),
              _metricTile('Debit', pond.debitOutlet != null ? '${pond.debitOutlet!.toStringAsFixed(0)} m³/h' : '-', _accent),
            ],
          ),

          if (check != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _checkChip('Tanggul: ${check.tanggulStatus}', check.tanggulStatus == 'Aman'),
                _checkChip('Spillway: ${check.spillwayStatus}', check.spillwayStatus == 'Normal'),
                _checkChip('Sedimen: ${check.sedimenLevel}', check.sedimenLevel.contains('50%')),
                _checkChip('Pompa: ${check.pompaDosingStatus}', check.pompaDosingStatus == 'Siap / Normal'),
              ],
            ),
          ],

          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (pond.stockCao != null) _chemChip('Stok CaO: ${pond.stockCao}'),
                    if (pond.stockNaoh != null) _chemChip('NaOH: ${pond.stockNaoh}'),
                    if (pond.stockAlum != null) _chemChip('Alum: ${pond.stockAlum}'),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: () => _openDailyCheckSheet(initialLocation: pond.location),
                icon: const Icon(Icons.edit_note_rounded, size: 17, color: _accent),
                label: const Text('Daily Check', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _accent)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metricTile(String label, String val, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0xFF64748B))),
            const SizedBox(height: 2),
            Text(val, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color)),
          ],
        ),
      ),
    );
  }

  Widget _checkChip(String text, bool ok) {
    final color = ok ? const Color(0xFF059669) : const Color(0xFFD97706);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color)),
    );
  }

  Widget _chemChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Color(0xFF475569))),
    );
  }

  Widget _buildHistoryTab(SettlingPondDashboardData data) {
    final locationOptions = ['Semua', ...data.locations];

    return RefreshIndicator(
      color: _accent,
      onRefresh: _loadData,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 90),
        children: [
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
          if (data.dailyChecks.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Column(
                children: [
                  Icon(Icons.fact_check_outlined, size: 40, color: Color(0xFF94A3B8)),
                  SizedBox(height: 8),
                  Text('Belum ada data Daily Check Settling Pond.', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF334155))),
                  SizedBox(height: 4),
                  Text('Tekan tombol "Isi Daily Check" untuk mencatat pengecekan lapangan.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                ],
              ),
            )
          else
            ...data.dailyChecks.map((c) {
              final sColor = _statusColor(c.overallStatus);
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
                          decoration: BoxDecoration(color: _accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                          child: Text(c.location, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: _accent)),
                        ),
                        const SizedBox(width: 8),
                        Text('${c.checkDate} • ${c.shift}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF334155))),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: sColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                          child: Text(c.overallStatus, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: sColor)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _checkChip('Tanggul: ${c.tanggulStatus}', c.tanggulStatus == 'Aman'),
                        _checkChip('Spillway: ${c.spillwayStatus}', c.spillwayStatus == 'Normal'),
                        _checkChip('Sedimen: ${c.sedimenLevel}', c.sedimenLevel.contains('50%')),
                        _checkChip('Pompa: ${c.pompaDosingStatus}', c.pompaDosingStatus == 'Siap / Normal'),
                      ],
                    ),
                    if (c.mudThicknessPct != null || c.waterElevation != null || (c.notes != null && c.notes!.isNotEmpty)) ...[
                      const SizedBox(height: 8),
                      if (c.mudThicknessPct != null || c.waterElevation != null)
                        Text(
                          '${c.mudThicknessPct != null ? 'Lumpur: ${c.mudThicknessPct!.toStringAsFixed(0)}%  ' : ''}${c.waterElevation != null ? 'Elevasi Air: ${c.waterElevation!.toStringAsFixed(2)} m' : ''}',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF334155)),
                        ),
                      if (c.notes != null && c.notes!.isNotEmpty)
                        Text('Catatan: ${c.notes}', style: const TextStyle(fontSize: 11, color: Color(0xFF475569))),
                    ],
                    const SizedBox(height: 6),
                    Text('Petugas: ${c.createdBy}', style: const TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8))),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  InputDecoration _inputDeco(String label, {String? hint, String? suffix, IconData? icon}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      suffixText: suffix,
      prefixIcon: icon != null ? Icon(icon, size: 18, color: const Color(0xFF64748B)) : null,
      labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF475569)),
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _accent, width: 1.5)),
    );
  }

  Widget _chipSelector(String title, List<String> options, String current, ValueChanged<String> onSelected) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF334155))),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: options.map((opt) {
            final selected = current == opt;
            return ChoiceChip(
              label: Text(opt),
              selected: selected,
              selectedColor: _accent,
              backgroundColor: const Color(0xFFF8FAFC),
              labelStyle: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : const Color(0xFF334155),
              ),
              onSelected: (_) => onSelected(opt),
            );
          }).toList(),
        ),
      ],
    );
  }

  void _openDailyCheckSheet({String? initialLocation}) {
    final locations = _data?.locations.isNotEmpty == true
        ? _data!.locations
        : ['SP. GARUDA 03', 'SP. GARUDA 04', 'SP. KASTURI 05', 'SP. ULIN 02'];

    String selectedLoc = (initialLocation != null && locations.contains(initialLocation))
        ? initialLocation
        : ((_selectedLocation != 'Semua' && locations.contains(_selectedLocation)) ? _selectedLocation : locations.first);

    DateTime checkDate = DateTime.now();
    String shift = 'Shift 1';
    String tanggul = 'Aman';
    String spillway = 'Normal';
    String sedimen = '< 50% (Aman)';
    String pompa = 'Siap / Normal';

    final mudPctCtrl = TextEditingController();
    final waterElevCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    bool isSubmitting = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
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
                    const SizedBox(height: 12),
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
                              Text('Daily Check Settling Pond', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                              Text('Inspeksi kondisi fisik kolam, tanggul & sedimen', style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
                            ],
                          ),
                        ),
                        IconButton(onPressed: () => Navigator.of(ctx).pop(), icon: const Icon(Icons.close_rounded, color: Color(0xFF64748B))),
                      ],
                    ),
                    const SizedBox(height: 14),

                    Row(
                      children: [
                        Expanded(
                          flex: 4,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: checkDate,
                                firstDate: DateTime(2025),
                                lastDate: DateTime(2030),
                              );
                              if (picked != null) setModalState(() => checkDate = picked);
                            },
                            child: InputDecorator(
                              decoration: _inputDeco('Tanggal', icon: Icons.calendar_today_rounded),
                              child: Text(DateFormat('dd MMM yyyy').format(checkDate), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 5,
                          child: DropdownButtonFormField<String>(
                            initialValue: selectedLoc,
                            isExpanded: true,
                            decoration: _inputDeco('Lokasi Kolam', icon: Icons.place_outlined),
                            items: locations
                                .map((l) => DropdownMenuItem(value: l, child: Text(l, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700))))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setModalState(() => selectedLoc = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    _chipSelector('Shift Kerja', ['Shift 1', 'Shift 2'], shift, (v) => setModalState(() => shift = v)),
                    const SizedBox(height: 12),
                    _chipSelector('Kondisi Tanggul / Embankment', ['Aman', 'Retak', 'Rembesan'], tanggul, (v) => setModalState(() => tanggul = v)),
                    const SizedBox(height: 12),
                    _chipSelector('Kondisi Spillway & Kompartemen', ['Normal', 'Tersumbat', 'Meluap'], spillway, (v) => setModalState(() => spillway = v)),
                    const SizedBox(height: 12),
                    _chipSelector('Level Sedimen / Lumpur', ['< 50% (Aman)', '50-75% (Desilting)', '> 75% (Kritis)'], sedimen, (v) => setModalState(() => sedimen = v)),
                    const SizedBox(height: 12),
                    _chipSelector('Pompa & Chemical Dosing', ['Siap / Normal', 'Maintenance', 'Gangguan'], pompa, (v) => setModalState(() => pompa = v)),
                    const SizedBox(height: 12),

                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: mudPctCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: _inputDeco('Lumpur (Opsional)', hint: '0 - 100', suffix: '%'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: waterElevCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: _inputDeco('Elevasi Air (Opsional)', hint: '0.0', suffix: 'm'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: notesCtrl,
                      maxLines: 2,
                      decoration: _inputDeco('Catatan Lapangan / Tindak Lanjut', hint: 'Temuan khusus, kebutuhan pengerukan, dll.'),
                    ),
                    const SizedBox(height: 16),

                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        onPressed: isSubmitting
                            ? null
                            : () async {
                                setModalState(() => isSubmitting = true);
                                try {
                                  final profile = PreferenceService.getProfile();
                                  final createdBy = (profile?.noNik?.isNotEmpty == true)
                                      ? '${profile!.namaLengkap ?? ''} (${profile.noNik})'.trim()
                                      : (profile?.namaLengkap ?? PreferenceService.getUser() ?? 'mobile-user');

                                  await _service.submitDailyCheck(
                                    checkDate: DateFormat('yyyy-MM-dd').format(checkDate),
                                    shift: shift,
                                    location: selectedLoc,
                                    tanggulStatus: tanggul,
                                    spillwayStatus: spillway,
                                    sedimenLevel: sedimen,
                                    pompaDosingStatus: pompa,
                                    mudThicknessPct: double.tryParse(mudPctCtrl.text.replaceAll(',', '.')),
                                    waterElevation: double.tryParse(waterElevCtrl.text.replaceAll(',', '.')),
                                    notes: notesCtrl.text.trim(),
                                    createdBy: createdBy,
                                  );

                                  if (!mounted || !ctx.mounted) return;
                                  Navigator.of(ctx).pop();
                                  ScaffoldMessenger.of(this.context).showSnackBar(
                                    const SnackBar(content: Text('Daily check Settling Pond berhasil disimpan!'), backgroundColor: _accent),
                                  );
                                  _loadData();
                                } catch (e) {
                                  setModalState(() => isSubmitting = false);
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(this.context).showSnackBar(
                                    SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red.shade700),
                                  );
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _accent,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: isSubmitting
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                            : const Icon(Icons.save_rounded, size: 19),
                        label: Text(isSubmitting ? 'Menyimpan...' : 'Simpan Daily Check', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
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
