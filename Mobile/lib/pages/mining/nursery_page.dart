import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../services/api.dart';
import '../../services/nursery_service.dart';
import '../../services/preference.dart';

const Color _kEmerald = Color(0xFF059669);
const Color _kNavy = Color(0xFF0F172A);
const Color _kSky = Color(0xFF0284C7);
const Color _kAmber = Color(0xFFD97706);

class _ApproverPerson {
  final String nik;
  final String nama;
  final String roleLabel;
  const _ApproverPerson(this.nik, this.nama, this.roleLabel);
}

const _kSpvMain = _ApproverPerson('26112001205', 'Ermie Renita', 'SPV Utama');
const _kSpvBackup = _ApproverPerson('22111940704', 'Moch. Weldy Novian Arif F.', 'Backup SPV');
const _kSuptMain = _ApproverPerson('18101860174', 'Albertus Arief Wibisono', 'Supt Utama');
const _kSuptBackup = _ApproverPerson('23091810864', 'Faisyal Ansyar', 'Backup Supt');
const _kMgrMain = _ApproverPerson('15011810033', 'Aristya Ferdian', 'Manager Utama');
const _kMgrBackup = _ApproverPerson('18101860174', 'Albertus Arief Wibisono', 'Backup Manager');

bool _canApproveStage(NurserySubmissionRecord s, String currentNik) {
  if (s.recordId <= 0 || currentNik.isEmpty) return false;
  if (s.status == 'Pending SPV') {
    return currentNik == _kSpvMain.nik ||
        currentNik == _kSpvBackup.nik ||
        (s.spvNik.isNotEmpty && s.spvNik == currentNik);
  }
  if (s.status == 'Pending Supt') {
    return currentNik == _kSuptMain.nik || currentNik == _kSuptBackup.nik;
  }
  if (s.status == 'Pending Manager') {
    return currentNik == _kMgrMain.nik || currentNik == _kMgrBackup.nik;
  }
  return false;
}

class NurseryPage extends StatefulWidget {
  final String initialFilter;

  const NurseryPage({super.key, this.initialFilter = 'Semua'});

  @override
  State<NurseryPage> createState() => _NurseryPageState();
}

class _NurseryPageState extends State<NurseryPage> {
  NurseryMasterBundle _masters = NurseryMasterBundle.defaultFallback();
  List<NurseryCompanyOption> _companies = [];
  bool _loading = true;
  late String _historyFilter = widget.initialFilter;
  String _datePreset = '30 Hari';
  DateTime _filterStart = DateTime.now().subtract(const Duration(days: 30));
  DateTime _filterEnd = DateTime.now();
  bool _loadingHistory = false;
  final List<NurserySubmissionRecord> _submissions = [];

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  Future<void> _loadInitial() async {
    final results = await Future.wait([
      NurseryService.fetchMasters(),
      NurseryService.fetchCompanies(),
      NurseryService.fetchRecentSubmissions(startDate: _filterStart, endDate: _filterEnd),
    ]);
    if (!mounted) return;
    setState(() {
      _masters = results[0] as NurseryMasterBundle;
      _companies = results[1] as List<NurseryCompanyOption>;
      _submissions
        ..clear()
        ..addAll(results[2] as List<NurserySubmissionRecord>);
      _loading = false;
    });
  }

  Future<void> _reloadHistoryOnly() async {
    setState(() => _loadingHistory = true);
    final list = await NurseryService.fetchRecentSubmissions(startDate: _filterStart, endDate: _filterEnd);
    if (!mounted) return;
    setState(() {
      _submissions
        ..clear()
        ..addAll(list);
      _loadingHistory = false;
    });
  }

  void _applyDatePreset(String preset) {
    final now = DateTime.now();
    DateTime start = now.subtract(const Duration(days: 30));
    if (preset == '7 Hari') {
      start = now.subtract(const Duration(days: 7));
    } else if (preset == 'Bulan Ini') {
      start = DateTime(now.year, now.month, 1);
    }
    setState(() {
      _datePreset = preset;
      _filterStart = start;
      _filterEnd = now;
    });
    _reloadHistoryOnly();
  }

  Future<void> _pickCustomDateRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: DateTime(2030),
      initialDateRange: DateTimeRange(start: _filterStart, end: _filterEnd),
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: const ColorScheme.light(primary: _kEmerald, onPrimary: Colors.white),
        ),
        child: child!,
      ),
    );
    if (picked != null) {
      setState(() {
        _datePreset = 'Custom';
        _filterStart = picked.start;
        _filterEnd = picked.end;
      });
      _reloadHistoryOnly();
    }
  }

  Future<void> _openForm(Widget page) async {
    final res = await Navigator.push<NurserySubmissionRecord>(
      context,
      MaterialPageRoute(builder: (_) => page),
    );
    if (res != null && mounted) {
      setState(() => _submissions.insert(0, res));
    }
  }

  Future<void> _handleEditSubmission(NurserySubmissionRecord item) async {
    final isDraft = item.status == 'Draft';
    final catCtrl = TextEditingController(
      text: item.modul == 'Revegetasi' ? item.aktivitasTambahan : item.catatanApproval,
    );
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          isDraft ? 'Edit / Ajukan Draft' : 'Edit Catatan Pengajuan',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${item.modul} (${item.id})', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _kSky)),
            const SizedBox(height: 10),
            TextField(
              controller: catCtrl,
              maxLines: 3,
              decoration: _sharedInputDeco('Catatan / Keterangan tambahan...'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Batal')),
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop('save'),
            child: const Text('Simpan'),
          ),
          if (isDraft)
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: _kEmerald, foregroundColor: Colors.white),
              onPressed: () => Navigator.of(ctx).pop('submit'),
              child: const Text('Simpan & Ajukan'),
            ),
        ],
      ),
    );
    if (action == null) return;
    final res = await NurseryService.updateSubmission(
      modul: item.modul,
      recordId: item.recordId,
      catatan: catCtrl.text.trim(),
      submitDraft: action == 'submit',
    );
    if (!mounted) return;
    final ok = res['status'] == true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res['message']?.toString() ?? (ok ? 'Berhasil diperbarui.' : 'Gagal memperbarui.')),
        backgroundColor: ok ? _kEmerald : const Color(0xFFDC2626),
      ),
    );
    if (ok) _loadInitial();
  }

  Future<void> _handleDeleteSubmission(NurserySubmissionRecord item) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Hapus Pengajuan?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        content: Text(
          '${item.modul} (${item.id})\n${item.lokasi}\nData yang dihapus tidak dapat dikembalikan.',
          style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    final ok = await NurseryService.deleteSubmission(item.modul, item.recordId);
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pengajuan berhasil dihapus.'), backgroundColor: _kEmerald),
      );
      _loadInitial();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Gagal menghapus pengajuan.'), backgroundColor: Color(0xFFDC2626)),
      );
    }
  }

  Future<void> _handleApproval(NurserySubmissionRecord item, String action) async {
    if (action == 'Approve' && item.modul == 'Permintaan Bibit' && item.status == 'Pending Manager') {
      await _showApproveAndAssignSheet(item);
      return;
    }

    final reasonCtrl = TextEditingController();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(action == 'Approve' ? 'Setujui Pengajuan?' : 'Tolak Pengajuan?',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${item.modul} (${item.id})\n${item.lokasi}\n${item.ringkasan}',
                style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569))),
            const SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                hintText: action == 'Approve' ? 'Catatan persetujuan (opsional)' : 'Alasan penolakan (opsional)',
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: action == 'Approve' ? _kEmerald : const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(action == 'Approve' ? 'Ya, Setujui' : 'Ya, Tolak'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    try {
      final res = await NurseryService.approveSubmission(
        modul: item.modul,
        recordId: item.recordId,
        documentNo: item.id,
        action: action,
        catatan: reasonCtrl.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Berhasil: ${res['newStatus'] ?? action} oleh ${res['approvedBy'] ?? 'Penyetuju'}'),
          backgroundColor: action == 'Approve' ? _kEmerald : const Color(0xFFDC2626),
        ),
      );
      _loadInitial();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), backgroundColor: const Color(0xFFDC2626)),
      );
    }
  }

  Future<void> _showApproveAndAssignSheet(NurserySubmissionRecord item) async {
    NurseryEmployeeOption? selectedPic;
    final catCtrl = TextEditingController();
    bool submitting = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(20, 14, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 14),
              const Text('Setujui & Tugaskan Pelaksana Lapangan',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: _kNavy)),
              const SizedBox(height: 4),
              Text('${item.id} • ${item.lokasi}',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
              const SizedBox(height: 16),
              InkWell(
                onTap: () async {
                  final emp = await _showEmployeeSearchSheet(
                    ctx,
                    title: 'Pilih Pelaksana Lapangan',
                    subtitleFilterInfo: 'Petugas yang menyiapkan & mengambilkan bibit/pupuk',
                    envOnly: false,
                  );
                  if (emp != null) setSheetState(() => selectedPic = emp);
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: selectedPic == null ? const Color(0xFFCBD5E1) : _kEmerald),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.engineering_rounded, color: _kEmerald, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          selectedPic != null
                              ? '${selectedPic!.nama} (${selectedPic!.nik})'
                              : 'Ketuk untuk pilih Pelaksana Lapangan *',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: selectedPic != null ? FontWeight.w700 : FontWeight.w500,
                            color: selectedPic != null ? _kNavy : const Color(0xFF94A3B8),
                          ),
                        ),
                      ),
                      const Icon(Icons.search_rounded, color: Color(0xFF64748B), size: 18),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: catCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'Catatan Penyetuju (Opsional)',
                  hintText: 'Contoh: Siapkan sesuai jadwal pengambilan',
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: submitting
                      ? null
                      : () async {
                          if (selectedPic == null) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                  content: Text('Pilih Pelaksana Lapangan terlebih dahulu'),
                                  backgroundColor: Color(0xFFDC2626)),
                            );
                            return;
                          }
                          setSheetState(() => submitting = true);
                          try {
                            await NurseryService.approveSubmission(
                              modul: item.modul,
                              recordId: item.recordId,
                              documentNo: item.id,
                              action: 'Approve',
                              catatan: catCtrl.text.trim(),
                              picLapanganNik: selectedPic!.nik,
                              picLapanganNama: selectedPic!.nama,
                            );
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            if (!mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Disetujui & ditugaskan ke ${selectedPic!.nama}'),
                                backgroundColor: _kEmerald,
                              ),
                            );
                            _loadInitial();
                          } catch (e) {
                            setSheetState(() => submitting = false);
                            if (!ctx.mounted) return;
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(
                                  content: Text(e.toString().replaceFirst('Exception: ', '')),
                                  backgroundColor: const Color(0xFFDC2626)),
                            );
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _kEmerald,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: submitting
                      ? const SizedBox(
                          width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.check_circle_rounded, size: 18),
                  label: Text(submitting ? 'Memproses...' : 'Setujui & Kirim ke Lapangan',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleDelegate(NurserySubmissionRecord item, String role) async {
    final isField = role == 'FIELD';
    final emp = await _showEmployeeSearchSheet(
      context,
      title: isField ? 'Alihkan Pelaksana Lapangan' : 'Alihkan Atasan / Penyetuju',
      subtitleFilterInfo: 'Pilih pengganti jika petugas sedang roster / berhalangan',
      envOnly: false,
    );
    if (emp == null || !mounted) return;

    final reasonCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(isField ? 'Alihkan ke ${emp.nama}?' : 'Alihkan Approval ke ${emp.nama}?',
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
        content: TextField(
          controller: reasonCtrl,
          maxLines: 2,
          decoration: InputDecoration(
            hintText: 'Alasan pengalihan (mis. sedang roster/cuti)',
            filled: true,
            fillColor: const Color(0xFFF8FAFC),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: _kSky, foregroundColor: Colors.white),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Ya, Alihkan'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      await NurseryService.delegatePermintaan(
        recordId: item.recordId,
        role: role,
        targetNik: emp.nik,
        targetNama: emp.nama,
        reason: reasonCtrl.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Berhasil dialihkan ke ${emp.nama}'), backgroundColor: _kSky),
      );
      _loadInitial();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), backgroundColor: const Color(0xFFDC2626)),
      );
    }
  }

  Future<void> _handleCancel(NurserySubmissionRecord item) async {
    final reasonCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Batalkan Pengajuan?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${item.id} • ${item.lokasi}', style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
            const SizedBox(height: 10),
            TextField(
              controller: reasonCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                hintText: 'Alasan pembatalan (opsional)',
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Tidak')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Ya, Batalkan'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      await NurseryService.cancelPermintaan(recordId: item.recordId, reason: reasonCtrl.text.trim());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pengajuan berhasil dibatalkan.'), backgroundColor: Color(0xFF475569)),
      );
      _loadInitial();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), backgroundColor: const Color(0xFFDC2626)),
      );
    }
  }

  Future<void> _showFieldConfirmSheet(NurserySubmissionRecord item) async {
    final qtyCtrls = <int, TextEditingController>{};
    final revCtrls = <int, TextEditingController>{};
    for (final d in item.details) {
      final val = d.jumlahAktual ?? d.jumlahDiminta;
      qtyCtrls[d.reqDetailId] = TextEditingController(
          text: val == val.roundToDouble() ? val.toInt().toString() : val.toString());
      revCtrls[d.reqDetailId] = TextEditingController(text: d.catatanRevisi);
    }
    final catatanCtrl = TextEditingController();
    File? fotoFile;
    bool submitting = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => DraggableScrollableSheet(
          initialChildSize: 0.84,
          maxChildSize: 0.94,
          minChildSize: 0.5,
          expand: false,
          builder: (_, scrollCtrl) => Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.of(ctx).viewInsets.bottom + 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(color: const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                const SizedBox(height: 14),
                const Text('Konfirmasi Realisasi & Serah Terima',
                    style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900, color: _kNavy)),
                const SizedBox(height: 3),
                Text('${item.id} • ${item.lokasi}',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                const SizedBox(height: 14),
                Expanded(
                  child: ListView(
                    controller: scrollCtrl,
                    children: [
                      const Text('Rincian & Revisi Jumlah Aktual',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _kNavy)),
                      const SizedBox(height: 8),
                      ...item.details.map((d) => Container(
                            margin: const EdgeInsets.only(bottom: 10),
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
                                    Expanded(
                                      child: Text(d.itemName,
                                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _kNavy)),
                                    ),
                                    Text(
                                      'Diajukan: ${d.jumlahDiminta.toStringAsFixed(0)} ${d.satuan}',
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _kSky),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Expanded(
                                      flex: 2,
                                      child: TextField(
                                        controller: qtyCtrls[d.reqDetailId],
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        decoration: InputDecoration(
                                          labelText: 'Jumlah Aktual (${d.satuan})',
                                          isDense: true,
                                          filled: true,
                                          fillColor: Colors.white,
                                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      flex: 3,
                                      child: TextField(
                                        controller: revCtrls[d.reqDetailId],
                                        decoration: InputDecoration(
                                          labelText: 'Catatan Revisi (opsional)',
                                          isDense: true,
                                          filled: true,
                                          fillColor: Colors.white,
                                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          )),
                      const SizedBox(height: 8),
                      const Text('Foto Bukti Serah Terima *',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _kNavy)),
                      const SizedBox(height: 8),
                      if (fotoFile != null)
                        Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Image.file(fotoFile!, height: 180, width: double.infinity, fit: BoxFit.cover),
                            ),
                            Positioned(
                              top: 8,
                              right: 8,
                              child: InkWell(
                                onTap: () => setSheetState(() => fotoFile = null),
                                child: Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                                  child: const Icon(Icons.close_rounded, color: Colors.white, size: 18),
                                ),
                              ),
                            ),
                          ],
                        )
                      else
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () async {
                                  final picked = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 85);
                                  if (picked != null) setSheetState(() => fotoFile = File(picked.path));
                                },
                                icon: const Icon(Icons.camera_alt_rounded, size: 18),
                                label: const Text('Ambil Foto', style: TextStyle(fontWeight: FontWeight.w700)),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: _kEmerald,
                                  side: const BorderSide(color: _kEmerald),
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () async {
                                  final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85);
                                  if (picked != null) setSheetState(() => fotoFile = File(picked.path));
                                },
                                icon: const Icon(Icons.photo_library_rounded, size: 18),
                                label: const Text('Dari Galeri', style: TextStyle(fontWeight: FontWeight.w700)),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: _kSky,
                                  side: const BorderSide(color: _kSky),
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: catatanCtrl,
                        maxLines: 2,
                        decoration: InputDecoration(
                          labelText: 'Catatan Serah Terima Lapangan (Opsional)',
                          filled: true,
                          fillColor: const Color(0xFFF8FAFC),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: submitting
                        ? null
                        : () async {
                            if (fotoFile == null) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                const SnackBar(
                                    content: Text('Foto bukti serah terima wajib diunggah'),
                                    backgroundColor: Color(0xFFDC2626)),
                              );
                              return;
                            }
                            setSheetState(() => submitting = true);
                            try {
                              final itemsPayload = item.details
                                  .map((d) => {
                                        'reqDetailId': d.reqDetailId,
                                        'jumlahAktual': double.tryParse(qtyCtrls[d.reqDetailId]?.text ?? '') ?? d.jumlahDiminta,
                                        'catatanRevisi': revCtrls[d.reqDetailId]?.text.trim() ?? '',
                                      })
                                  .toList();
                              await NurseryService.confirmFieldFulfillment(
                                recordId: item.recordId,
                                fotoPath: fotoFile!.path,
                                items: itemsPayload,
                                catatanLapangan: catatanCtrl.text.trim(),
                              );
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              if (!mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Realisasi lapangan tersimpan! Notifikasi dikirim ke Penyetuju & Pemohon.'),
                                  backgroundColor: _kEmerald,
                                ),
                              );
                              _loadInitial();
                            } catch (e) {
                              setSheetState(() => submitting = false);
                              if (!ctx.mounted) return;
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                SnackBar(
                                    content: Text(e.toString().replaceFirst('Exception: ', '')),
                                    backgroundColor: const Color(0xFFDC2626)),
                              );
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _kEmerald,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: submitting
                        ? const SizedBox(
                            width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.verified_rounded, size: 18),
                    label: Text(submitting ? 'Mengunggah Bukti...' : 'Konfirmasi Serah Terima',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<NurserySubmissionRecord> get _filteredHistory {
    if (_historyFilter == 'Semua') return _submissions;
    if (_historyFilter == 'Menunggu Persetujuan') {
      return _submissions.where((s) => s.status == 'Pending SPV' || s.status.contains('Pending')).toList();
    }
    return _submissions.where((s) => s.status.toLowerCase().contains(_historyFilter.toLowerCase())).toList();
  }

  @override
  Widget build(BuildContext context) {
    final pendingCount = _submissions.where((s) => s.status.contains('Pending')).length;
    final approvedCount = _submissions.where((s) => s.status.contains('Approved')).length;
    final currentNik = PreferenceService.getProfile()?.noNik?.trim() ?? '';

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: _kNavy),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Reklamasi & Nursery',
              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: _kNavy),
            ),
            Text(
              'NURSARI • X-MINE ENVIRO',
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: _kEmerald),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Muat Ulang',
            icon: const Icon(Icons.refresh_rounded, color: _kNavy),
            onPressed: _loadInitial,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _kEmerald))
          : RefreshIndicator(
              onRefresh: _loadInitial,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF064E3B), Color(0xFF059669)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                          color: _kEmerald.withValues(alpha: 0.25),
                          blurRadius: 14,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(Icons.eco_rounded, color: Colors.white, size: 24),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Pelaporan Nursery & Revegetasi',
                                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: Colors.white),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    'Pilih jenis input laporan atau pantau status approval SPV',
                                    style: TextStyle(fontSize: 11, color: Color(0xFFD1FAE5)),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            _heroStat('Total Input', '${_submissions.length}'),
                            const SizedBox(width: 8),
                            _heroStat('Pending SPV', '$pendingCount'),
                            const SizedBox(width: 8),
                            _heroStat('Approved', '$approvedCount'),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 18),
                  const Text(
                    'Pilih Jenis Input',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: _kNavy),
                  ),
                  const SizedBox(height: 10),

                  _actionCard(
                    icon: Icons.forest_rounded,
                    color: _kEmerald,
                    title: 'Input Revegetasi (P0 / P1 / P2)',
                    subtitle: 'Penanaman Pionir, Primer, Covercrop & Pemeliharaan Blok STL',
                    badge: 'LAPANGAN',
                    onTap: () => _openForm(_RevegetasiFormPage(masters: _masters, companies: _companies)),
                  ),
                  const SizedBox(height: 10),
                  _actionCard(
                    icon: Icons.spa_rounded,
                    color: _kSky,
                    title: 'Input Nursery Harian',
                    subtitle: 'Produksi / Penyapihan, Bibit Keluar, Bibit Mati & Sensus',
                    badge: 'NURSERY',
                    onTap: () => _openForm(_NurseryTxFormPage(masters: _masters, companies: _companies)),
                  ),
                  const SizedBox(height: 10),
                  _actionCard(
                    icon: Icons.assignment_turned_in_rounded,
                    color: _kAmber,
                    title: 'Permintaan Bibit & Material',
                    subtitle: 'Pengajuan Non-Reklamasi, CSR, Penghijauan Camp & Kantor',
                    badge: 'REQUEST',
                    onTap: () => _openForm(_PermintaanBibitFormPage(masters: _masters, companies: _companies)),
                  ),
                  const SizedBox(height: 10),
                  _actionCard(
                    icon: Icons.map_rounded,
                    color: const Color(0xFF7C3AED),
                    title: 'Input STL',
                    subtitle: 'Luas Rencana & Aktual, Bulan BA, Foto Form & Shapefile Final',
                    badge: 'REKLAMASI',
                    onTap: () => _openForm(_StlFormPage(masters: _masters)),
                  ),

                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Riwayat & Status Approval',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: _kNavy),
                      ),
                      Text(
                        '${_filteredHistory.length} data',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // Date Range Filter Bar (ringan saat load data)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.date_range_rounded, size: 16, color: _kEmerald),
                        const SizedBox(width: 6),
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: ['7 Hari', '30 Hari', 'Bulan Ini'].map((p) {
                                final active = _datePreset == p;
                                return Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: InkWell(
                                    onTap: () => _applyDatePreset(p),
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: active ? _kEmerald : const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        p,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          color: active ? Colors.white : const Color(0xFF475569),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                        InkWell(
                          onTap: _pickCustomDateRange,
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: _datePreset == 'Custom' ? _kSky : const Color(0xFFF0F9FF),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFFBAE6FD)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.calendar_today_rounded,
                                    size: 11, color: _datePreset == 'Custom' ? Colors.white : _kSky),
                                const SizedBox(width: 4),
                                Text(
                                  _datePreset == 'Custom'
                                      ? '${DateFormat('dd/MM').format(_filterStart)}-${DateFormat('dd/MM').format(_filterEnd)}'
                                      : 'Pilih Tgl',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: _datePreset == 'Custom' ? Colors.white : _kSky,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_loadingHistory)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: LinearProgressIndicator(minHeight: 2, color: _kEmerald),
                    ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: ['Semua', 'Draft', 'Menunggu Persetujuan', 'Menunggu Penyiapan', 'Selesai', 'Rejected', 'Cancelled'].map((f) {
                        final sel = _historyFilter == f;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(f),
                            selected: sel,
                            selectedColor: _kNavy,
                            backgroundColor: Colors.white,
                            labelStyle: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: sel ? Colors.white : const Color(0xFF475569),
                            ),
                            onSelected: (_) => setState(() => _historyFilter = f),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 10),

                  if (_filteredHistory.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: const Column(
                        children: [
                          Icon(Icons.inbox_rounded, size: 38, color: Color(0xFF94A3B8)),
                          SizedBox(height: 8),
                          Text(
                            'Belum ada riwayat input pada filter ini.\nPilih salah satu menu input di atas untuk memulai.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    )
                  else
                    ..._filteredHistory.map((s) => _buildHistoryCard(s, currentNik)),
                ],
              ),
            ),
    );
  }

  Widget _heroStat(String label, String val) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFFD1FAE5), fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(val, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Colors.white)),
          ],
        ),
      ),
    );
  }

  Widget _actionCard({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required String badge,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: const [BoxShadow(color: Color(0x06000000), blurRadius: 8, offset: Offset(0, 2))],
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(badge, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: color)),
                  ),
                  const SizedBox(height: 4),
                  Text(title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _kNavy)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Color(0xFF94A3B8)),
          ],
        ),
      ),
    );
  }

  String _formatFriendlyStatus(String raw) {
    switch (raw) {
      case 'Pending SPV':
        return 'Menunggu Verifikasi SPV';
      case 'Pending Supt':
        return 'Menunggu Approval Supt';
      case 'Pending Manager':
        return 'Menunggu Approval Manager';
      case 'Menunggu Penyiapan':
        return 'Menunggu Penyiapan';
      case 'Approved':
        return 'Disetujui (Final)';
      case 'Rejected':
        return 'Ditolak';
      case 'Cancelled':
        return 'Dibatalkan';
      default:
        return raw;
    }
  }

  Widget _buildHistoryCard(NurserySubmissionRecord s, String currentNik) {
    Color badgeColor = _kAmber;
    if (s.status == 'Menunggu Penyiapan') badgeColor = _kSky;
    if (s.status.startsWith('Selesai') || s.status.contains('Approved')) badgeColor = _kEmerald;
    if (s.status.contains('Rejected')) badgeColor = const Color(0xFFDC2626);
    if (s.status == 'Cancelled' || s.status.contains('Draft')) badgeColor = const Color(0xFF64748B);

    final isPermintaan = s.modul == 'Permintaan Bibit';
    final isRevegetasi = s.modul == 'Revegetasi';
    final isStl = s.modul == 'STL';
    final Color moduleColor = isPermintaan
        ? _kAmber
        : (isRevegetasi ? _kEmerald : (isStl ? const Color(0xFF7C3AED) : _kSky));
    final IconData moduleIcon = isPermintaan
        ? Icons.inventory_2_rounded
        : (isRevegetasi ? Icons.forest_rounded : (isStl ? Icons.map_rounded : Icons.spa_rounded));
    final String moduleLabel = isPermintaan
        ? 'Permintaan Material'
        : (isRevegetasi ? 'Revegetasi (P0/P1/P2)' : (isStl ? 'Input STL (Reklamasi)' : 'Nursery Harian'));
    final isPendingSpv = s.status == 'Pending SPV' || s.status == 'Pending Supt' || s.status == 'Pending Manager';
    final isWaitingField = s.status == 'Menunggu Penyiapan';
    final isFinished = s.status.startsWith('Selesai');
    final isClosed = isFinished || s.status == 'Rejected' || s.status == 'Cancelled';

    final canApprove = _canApproveStage(s, currentNik);
    final canDelegateSpv = isPermintaan && s.recordId > 0 && isPendingSpv && (s.spvNik == currentNik || s.createdByNik == currentNik);
    final canConfirmField = isPermintaan && s.recordId > 0 && isWaitingField && (s.picLapanganNik.isEmpty || s.picLapanganNik == currentNik);
    final canDelegateField = isPermintaan && s.recordId > 0 && isWaitingField && (s.picLapanganNik == currentNik || s.spvNik == currentNik);
    final canCancel = isPermintaan && s.recordId > 0 && !isClosed && (s.createdByNik == currentNik || s.spvNik == currentNik);
    final canDelete = s.recordId > 0 && !isFinished && s.status != 'Approved' && (s.createdByNik == currentNik || s.createdByNik.isEmpty);

    return InkWell(
      onTap: () => _showTimelineDetailSheet(s, currentNik),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: const [BoxShadow(color: Color(0x06000000), blurRadius: 8, offset: Offset(0, 2))],
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Strip warna pembeda jenis input (Revegetasi = Hijau, Nursery = Biru, Permintaan = Oranye)
              Container(
                width: 5,
                decoration: BoxDecoration(
                  color: moduleColor,
                  borderRadius: const BorderRadius.horizontal(left: Radius.circular(16)),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: moduleColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(moduleIcon, size: 11, color: moduleColor),
                                const SizedBox(width: 4),
                                Text(
                                  moduleLabel,
                                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: moduleColor),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(s.tanggal, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: badgeColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              _formatFriendlyStatus(s.status),
                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: badgeColor),
                            ),
                          ),
                        ],
                      ),
            const SizedBox(height: 8),
            Text(s.lokasi, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _kNavy)),
            const SizedBox(height: 2),
            Text(s.ringkasan, style: const TextStyle(fontSize: 11.5, color: Color(0xFF334155))),
            const SizedBox(height: 4),
            Text('${s.pelaksana} • ${s.id}', style: const TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8))),

            const SizedBox(height: 10),
            // Mini Multi-Stage Timeline Stepper Bar (untuk semua modul)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: isStl
                  ? Row(
                      children: [
                        _miniStep(1, 'Supt', s.status == 'Pending Manager' || s.status == 'Approved', s.status == 'Pending Supt', s.status == 'Rejected' && s.approvedSuptBy.isEmpty),
                        _miniConnector(s.status == 'Pending Manager' || s.status == 'Approved'),
                        _miniStep(2, 'Manager', s.status == 'Approved', s.status == 'Pending Manager', s.status == 'Rejected' && s.approvedSuptBy.isNotEmpty),
                        _miniConnector(s.status == 'Approved'),
                        _miniStep(3, 'Selesai', s.status == 'Approved', false, false),
                      ],
                    )
                  : Row(
                      children: [
                        _miniStep(1, 'SPV', s.status != 'Pending SPV' && s.status != 'Draft' && !(s.status == 'Rejected' && s.approvedBy.isEmpty), s.status == 'Pending SPV', s.status == 'Rejected' && s.approvedBy.isEmpty),
                        _miniConnector(s.status == 'Pending Supt' || s.status == 'Pending Manager' || isWaitingField || isFinished || s.status == 'Approved'),
                        _miniStep(2, 'Supt', s.status == 'Pending Manager' || isWaitingField || isFinished || s.status == 'Approved', s.status == 'Pending Supt', s.status == 'Rejected' && s.approvedBy.isNotEmpty && s.approvedSuptBy.isEmpty),
                        _miniConnector(s.status == 'Pending Manager' || isWaitingField || isFinished || s.status == 'Approved'),
                        _miniStep(3, 'Manager', isWaitingField || isFinished || s.status == 'Approved', s.status == 'Pending Manager', s.status == 'Rejected' && s.approvedSuptBy.isNotEmpty),
                        _miniConnector(isWaitingField || isFinished || s.status == 'Approved'),
                        _miniStep(4, isPermintaan ? 'Nursery' : 'Selesai', isFinished || s.status == 'Approved', isWaitingField, false),
                      ],
                    ),
            ),
            const SizedBox(height: 6),
            if (isPermintaan) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      s.status == 'Pending SPV'
                          ? 'Menunggu Verifikasi SPV'
                          : s.status == 'Pending Supt'
                              ? 'Menunggu Approval Supt'
                              : s.status == 'Pending Manager'
                                  ? 'Menunggu Approval Manager'
                                  : isWaitingField
                                      ? 'Pelaksana: ${s.picLapanganNama.isNotEmpty ? s.picLapanganNama : '-'}'
                                      : isFinished
                                          ? 'Dikonfirmasi: ${s.confirmedByNama.isNotEmpty ? s.confirmedByNama : s.picLapanganNama}'
                                          : s.status == 'Cancelled'
                                              ? 'Dibatalkan oleh: ${s.cancelledByNama}'
                                              : 'Penyetuju: ${s.approvedBy}',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: badgeColor),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Text('Lihat Detail & Timeline', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: _kSky)),
                  const Icon(Icons.chevron_right_rounded, size: 15, color: _kSky),
                ],
              ),
            ] else ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      s.status == 'Pending SPV'
                          ? 'Menunggu Verifikasi SPV'
                          : s.status == 'Pending Supt'
                              ? 'Menunggu Approval Supt'
                              : s.status == 'Pending Manager'
                                  ? 'Menunggu Approval Manager'
                                  : s.status == 'Rejected'
                                      ? 'Ditolak${s.catatanApproval.isNotEmpty ? ': ${s.catatanApproval}' : ''}'
                                      : (s.approvedMgrBy.isNotEmpty || s.approvedBy.isNotEmpty || s.spvNama.isNotEmpty)
                                          ? 'Disetujui oleh: ${s.approvedMgrBy.isNotEmpty ? s.approvedMgrBy : (s.approvedBy.isNotEmpty ? s.approvedBy : s.spvNama)}'
                                          : 'Ketuk untuk lihat detail & timeline',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: isPendingSpv
                            ? badgeColor
                            : (s.status == 'Rejected' ? const Color(0xFFDC2626) : _kEmerald),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Text('Lihat Detail', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: _kSky)),
                  const Icon(Icons.chevron_right_rounded, size: 15, color: _kSky),
                ],
              ),
            ],

            if (canApprove || canConfirmField || canDelegateSpv || canDelegateField || canCancel || canDelete) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.end,
                children: [
                  if (canDelete) ...[
                    OutlinedButton.icon(
                      onPressed: () => _handleEditSubmission(s),
                      icon: const Icon(Icons.edit_outlined, size: 14),
                      label: Text(s.status == 'Draft' ? 'Edit / Ajukan' : 'Edit', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _kSky,
                        side: const BorderSide(color: Color(0xFFBAE6FD)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _handleDeleteSubmission(s),
                      icon: const Icon(Icons.delete_outline_rounded, size: 14),
                      label: const Text('Hapus', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFDC2626),
                        side: const BorderSide(color: Color(0xFFFECACA)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ],
                  if (canCancel)
                    OutlinedButton(
                      onPressed: () => _handleCancel(s),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF64748B),
                        side: const BorderSide(color: Color(0xFFCBD5E1)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('Batalkan', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                    ),
                  if (canDelegateSpv)
                    OutlinedButton.icon(
                      onPressed: () => _handleDelegate(s, 'SPV'),
                      icon: const Icon(Icons.swap_horiz_rounded, size: 14),
                      label: const Text('Alihkan SPV', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _kSky,
                        side: const BorderSide(color: Color(0xFFBAE6FD)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  if (canDelegateField)
                    OutlinedButton.icon(
                      onPressed: () => _handleDelegate(s, 'FIELD'),
                      icon: const Icon(Icons.swap_horiz_rounded, size: 14),
                      label: const Text('Alihkan Pelaksana', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _kSky,
                        side: const BorderSide(color: Color(0xFFBAE6FD)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  if (canApprove) ...[
                    OutlinedButton(
                      onPressed: () => _handleApproval(s, 'Reject'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFDC2626),
                        side: const BorderSide(color: Color(0xFFFCA5A5)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('Tolak', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                    ),
                    ElevatedButton.icon(
                      onPressed: () => _handleApproval(s, 'Approve'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _kEmerald,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.check_rounded, size: 14),
                      label: Text(
                          isPermintaan && s.status == 'Pending Manager'
                              ? 'Setujui & Pilih PIC'
                              : (s.status == 'Pending SPV' ? 'Verifikasi' : 'Approve'),
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                    ),
                  ],
                  if (canConfirmField)
                    ElevatedButton.icon(
                      onPressed: () => _showFieldConfirmSheet(s),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _kSky,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.camera_alt_rounded, size: 14),
                      label: const Text('Konfirmasi & Foto', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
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
      ),
    );
  }

  Widget _miniStep(int num, String label, bool done, bool active, bool error) {
    final color = error
        ? const Color(0xFFDC2626)
        : done
            ? _kEmerald
            : active
                ? _kAmber
                : const Color(0xFFCBD5E1);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: Center(
            child: done
                ? const Icon(Icons.check_rounded, size: 11, color: Colors.white)
                : Text('$num', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white)),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: (done || active) ? FontWeight.w800 : FontWeight.w600,
            color: (done || active) ? _kNavy : const Color(0xFF94A3B8),
          ),
        ),
      ],
    );
  }

  Widget _miniConnector(bool active) => Expanded(
        child: Container(
          height: 2,
          margin: const EdgeInsets.symmetric(horizontal: 6),
          color: active ? _kEmerald : const Color(0xFFE2E8F0),
        ),
      );

  Future<void> _showTimelineDetailSheet(NurserySubmissionRecord s, String currentNik) async {
    final isPermintaan = s.modul == 'Permintaan Bibit';
    final isRevegetasi = s.modul == 'Revegetasi';
    final isStl = s.modul == 'STL';
    final isPendingSpv = s.status == 'Pending SPV';
    final isPendingSupt = s.status == 'Pending Supt';
    final isPendingMgr = s.status == 'Pending Manager';
    final isWaitingField = s.status == 'Menunggu Penyiapan';
    final isFinished = s.status.startsWith('Selesai') || s.status == 'Approved';
    final isRejected = s.status == 'Rejected';
    final isCancelled = s.status == 'Cancelled';

    final canApprove = _canApproveStage(s, currentNik);
    final canConfirmField = isPermintaan && s.recordId > 0 && isWaitingField && (s.picLapanganNik.isEmpty || s.picLapanganNik == currentNik);
    final canDelete = s.recordId > 0 && !s.status.startsWith('Selesai') && s.status != 'Approved' && (s.createdByNik == currentNik || s.createdByNik.isEmpty);

    String resolveUrl(String raw) {
      if (raw.isEmpty) return '';
      if (raw.startsWith('http')) return raw;
      return '${ApiService.activeBaseUrl}${raw.startsWith('/') ? '' : '/'}$raw';
    }

    final fotoUrl = resolveUrl(s.fotoSerahTerima);

    List<Map<String, dynamic>> aktivitasList = [];
    if (s.aktivitasJson.trim().startsWith('[')) {
      try {
        final decoded = jsonDecode(s.aktivitasJson);
        if (decoded is List) {
          aktivitasList = decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        }
      } catch (_) {}
    }

    List<String> fotoDokList = [];
    if (s.fotoDokumentasiJson.trim().startsWith('[')) {
      try {
        final decoded = jsonDecode(s.fotoDokumentasiJson);
        if (decoded is List) {
          fotoDokList = decoded.map((e) => resolveUrl(e.toString())).where((e) => e.isNotEmpty).toList();
        }
      } catch (_) {}
    }

    Widget infoRow(String label, String value) {
      if (value.trim().isEmpty || value.trim() == '-') return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 112,
              child: Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF64748B))),
            ),
            const Text(': ', style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
            Expanded(
              child: Text(value, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _kNavy)),
            ),
          ],
        ),
      );
    }

    final spvDone = !isPendingSpv && s.status != 'Draft' && !(isRejected && s.approvedBy.isEmpty);
    final suptDone = isPendingMgr || isWaitingField || isFinished;
    final mgrDone = isWaitingField || isFinished;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.85,
        maxChildSize: 0.95,
        minChildSize: 0.5,
        expand: false,
        builder: (_, ctrl) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${s.modul} • ${s.id}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _kSky)),
                        const SizedBox(height: 2),
                        Text(s.lokasi, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900, color: _kNavy)),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: (isFinished ? _kEmerald : isWaitingField ? _kSky : isRejected ? const Color(0xFFDC2626) : _kAmber)
                          .withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      _formatFriendlyStatus(s.status),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: isFinished ? _kEmerald : isWaitingField ? _kSky : isRejected ? const Color(0xFFDC2626) : _kAmber,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Expanded(
                child: ListView(
                  controller: ctrl,
                  children: [
                    // DETAIL DATA PENGAJUAN (Semua Modul)
                    const Text('DETAIL DATA PENGAJUAN',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF64748B), letterSpacing: 0.6)),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          infoRow('Tanggal', s.tanggal),
                          infoRow('Pelaksana / Mitra', s.pelaksana),
                          if (s.createdByNama.isNotEmpty)
                            infoRow('Diinput Oleh', '${s.createdByNama}${s.createdByNik.isNotEmpty ? ' (${s.createdByNik})' : ''}'),
                          if (isRevegetasi) ...[
                            infoRow('Team', s.team),
                            infoRow('Ringkasan', s.ringkasan),
                            infoRow('Aktivitas Tambahan', s.aktivitasTambahan),
                          ] else if (isStl) ...[
                            infoRow('Ringkasan STL', s.ringkasan),
                          ] else if (!isPermintaan) ...[
                            infoRow('Kategori Transaksi', s.kategoriTx),
                            infoRow('Detail Transaksi', s.detailTx),
                            infoRow('Jenis Tanaman/Material', s.jenisItem),
                            infoRow('Ringkasan', s.ringkasan),
                          ] else ...[
                            infoRow('Keterangan', s.ringkasan),
                          ],
                          if (s.catatanApproval.isNotEmpty) infoRow('Catatan Approval', s.catatanApproval),
                        ],
                      ),
                    ),

                    // Detail Aktivitas Revegetasi (jika ada)
                    if (isRevegetasi && aktivitasList.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text('RINCIAN AKTIVITAS & SPESIES',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF64748B), letterSpacing: 0.6)),
                      const SizedBox(height: 8),
                      ...aktivitasList.asMap().entries.map((entry) {
                        final idx = entry.key + 1;
                        final a = entry.value;
                        final jenis = a['jenisPekerjaan']?.toString() ?? '-';
                        final detail = a['detailAktivitas']?.toString() ?? '-';
                        final jam = '${a['jamMulai'] ?? '-'} - ${a['jamSelesai'] ?? '-'}';
                        final crew = a['jumlahCrew']?.toString() ?? '-';
                        final hasil = a['hasilKerja']?.toString() ?? '-';
                        final luas = a['luasHa']?.toString() ?? '-';
                        final spList = (a['spesies'] is List) ? (a['spesies'] as List) : const [];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('#$idx • $jenis',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _kEmerald)),
                              const SizedBox(height: 2),
                              Text(detail, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _kNavy)),
                              const SizedBox(height: 4),
                              Text('Jam: $jam • Crew: $crew • Hasil: $hasil • Luas: $luas Ha',
                                  style: const TextStyle(fontSize: 11, color: Color(0xFF475569))),
                              if (spList.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                ...spList.whereType<Map>().map((sp) => Text(
                                      '• [${sp['kategori'] ?? '-'}] ${sp['nama'] ?? '-'} : ${sp['jumlah'] ?? 0} ${sp['satuan'] ?? ''}',
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF334155)),
                                    )),
                              ],
                            ],
                          ),
                        );
                      }),
                    ],

                    // Foto Dokumentasi Revegetasi / STL
                    if (fotoDokList.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text('FOTO DOKUMENTASI',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF64748B), letterSpacing: 0.6)),
                      const SizedBox(height: 8),
                      ...fotoDokList.map((url) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.network(
                                url,
                                height: 180,
                                width: double.infinity,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(
                                  height: 70,
                                  alignment: Alignment.center,
                                  color: const Color(0xFFF1F5F9),
                                  child: const Text('Lampiran tersimpan di server',
                                      style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
                                ),
                              ),
                            ),
                          )),
                    ],

                    const SizedBox(height: 16),
                    const Text('TIMELINE VERIFIKASI & APPROVAL',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF64748B), letterSpacing: 0.6)),
                    const SizedBox(height: 12),

                    // Tahap 1: Pengajuan / Pemohon
                    _timelineRow(
                      step: '1',
                      title: isPermintaan ? 'Diajukan oleh Pemohon' : 'Input Pengajuan Data',
                      subtitle: s.createdByNama.isNotEmpty
                          ? '${s.createdByNama}${s.createdByNik.isNotEmpty ? ' (${s.createdByNik})' : ''}'
                          : s.pelaksana,
                      time: s.createdAtStr.isNotEmpty ? s.createdAtStr : s.tanggal,
                      state: _TimelineState.done,
                      showLine: true,
                    ),

                    if (!isStl)
                      _timelineRow(
                        step: '2',
                        title: isRejected && s.approvedBy.isEmpty
                            ? 'Ditolak pada Verifikasi SPV'
                            : isPendingSpv
                                ? 'Menunggu Verifikasi SPV'
                                : 'Diverifikasi SPV',
                        subtitle: isPendingSpv
                            ? 'SPV Revegetasi & Nursery'
                            : '${s.approvedBy.isNotEmpty ? s.approvedBy : 'SPV Revegetasi & Nursery'}${s.catatanApproval.isNotEmpty && isRejected && s.approvedSuptBy.isEmpty ? '\nCatatan: ${s.catatanApproval}' : ''}',
                        time: isPendingSpv ? 'Sedang Menunggu' : (s.approvedAt.isNotEmpty ? s.approvedAt : '-'),
                        state: isRejected && s.approvedBy.isEmpty
                            ? _TimelineState.error
                            : isPendingSpv
                                ? _TimelineState.active
                                : isCancelled && !spvDone
                                    ? _TimelineState.cancelled
                                    : spvDone
                                        ? _TimelineState.done
                                        : _TimelineState.pending,
                        showLine: true,
                      ),

                    _timelineRow(
                      step: isStl ? '2' : '3',
                      title: isRejected && (isStl ? s.approvedSuptBy.isEmpty : (s.approvedBy.isNotEmpty && s.approvedSuptBy.isEmpty))
                          ? 'Ditolak oleh Superintendent'
                          : isPendingSupt
                              ? 'Menunggu Approval Supt'
                              : suptDone
                                  ? 'Disetujui Superintendent'
                                  : 'Approval Superintendent',
                      subtitle: s.approvedSuptBy.isNotEmpty
                          ? s.approvedSuptBy
                          : 'Superintendent Environmental',
                      time: isPendingSupt ? 'Sedang Menunggu' : (suptDone ? 'Selesai' : 'Menunggu Tahap Sebelumnya'),
                      state: isRejected && (isStl ? s.approvedSuptBy.isEmpty : (s.approvedBy.isNotEmpty && s.approvedSuptBy.isEmpty))
                          ? _TimelineState.error
                          : isPendingSupt
                              ? _TimelineState.active
                              : isCancelled && !suptDone
                                  ? _TimelineState.cancelled
                                  : suptDone
                                      ? _TimelineState.done
                                      : _TimelineState.pending,
                      showLine: true,
                    ),

                    _timelineRow(
                      step: isStl ? '3' : '4',
                      title: isRejected && s.approvedSuptBy.isNotEmpty
                          ? 'Ditolak oleh Manager'
                          : isPendingMgr
                              ? 'Menunggu Approval Manager'
                              : mgrDone
                                  ? 'Disetujui Manager (Sign-off)'
                                  : 'Approval Manager',
                      subtitle: s.approvedMgrBy.isNotEmpty
                          ? s.approvedMgrBy
                          : 'Manager Environmental',
                      time: isPendingMgr ? 'Sedang Menunggu' : (mgrDone ? (s.approvedAt.isNotEmpty ? s.approvedAt : 'Selesai') : 'Menunggu Tahap Sebelumnya'),
                      state: isRejected && s.approvedSuptBy.isNotEmpty
                          ? _TimelineState.error
                          : isPendingMgr
                              ? _TimelineState.active
                              : isCancelled && !mgrDone
                                  ? _TimelineState.cancelled
                                  : mgrDone
                                      ? _TimelineState.done
                                      : _TimelineState.pending,
                      showLine: isPermintaan,
                    ),

                    if (isPermintaan)
                      _timelineRow(
                        step: '5',
                        title: isFinished
                            ? 'Dikonfirmasi Pelaksana Lapangan (${s.status})'
                            : isWaitingField
                                ? 'Sedang Disiapkan Pelaksana Lapangan'
                                : isCancelled
                                    ? 'Dibatalkan'
                                    : 'Penyiapan & Serah Terima Lapangan',
                        subtitle: isCancelled
                            ? 'Oleh ${s.cancelledByNama}${s.catatanCancel.isNotEmpty ? ' • ${s.catatanCancel}' : ''}'
                            : '${s.picLapanganNama.isNotEmpty ? s.picLapanganNama : 'Menunggu approval selesai'}${s.catatanLapangan.isNotEmpty ? '\nCatatan: ${s.catatanLapangan}' : ''}',
                        time: isFinished
                            ? s.confirmedAt
                            : isCancelled
                                ? s.cancelledAt
                                : isWaitingField
                                    ? 'Sedang Berjalan'
                                    : 'Menunggu Approval Manager',
                        state: isFinished
                            ? _TimelineState.done
                            : isWaitingField
                                ? _TimelineState.active
                                : isCancelled
                                    ? _TimelineState.cancelled
                                    : _TimelineState.pending,
                        showLine: false,
                      ),

                    // Riwayat Pengalihan (jika pernah dialihkan karena roster)
                    if (s.delegationLog.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      const Text('RIWAYAT PENGALIHAN (ROSTER)',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF64748B), letterSpacing: 0.6)),
                      const SizedBox(height: 8),
                      ...s.delegationLog.map((d) => Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF0F9FF),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFFBAE6FD)),
                            ),
                            child: Text(
                              '${d.role}: ${d.from} → ${d.to}\nAlasan: ${d.reason} (${d.at})',
                              style: const TextStyle(fontSize: 11.5, color: Color(0xFF0369A1), height: 1.35),
                            ),
                          )),
                    ],

                    // Rincian Item & Perbandingan Revisi
                    if (s.details.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      const Text('RINCIAN BIBIT & MATERIAL',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF64748B), letterSpacing: 0.6)),
                      const SizedBox(height: 8),
                      ...s.details.map((d) {
                        final hasRev = d.jumlahAktual != null && (d.jumlahAktual! - d.jumlahDiminta).abs() > 0.001;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: hasRev ? const Color(0xFFFDE68A) : const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(d.itemName,
                                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _kNavy)),
                                    Text(d.jenisAset, style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B))),
                                    if (d.catatanRevisi.isNotEmpty)
                                      Text('Catatan revisi: ${d.catatanRevisi}',
                                          style: const TextStyle(fontSize: 10.5, color: _kAmber, fontWeight: FontWeight.w600)),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    'Diminta: ${d.jumlahDiminta.toStringAsFixed(0)} ${d.satuan}',
                                    style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                  ),
                                  if (d.jumlahAktual != null)
                                    Text(
                                      'Realisasi: ${d.jumlahAktual!.toStringAsFixed(0)} ${d.satuan}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: hasRev ? _kAmber : _kEmerald,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        );
                      }),
                    ],

                    // Foto Bukti Serah Terima
                    if (fotoUrl.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      const Text('FOTO BUKTI SERAH TERIMA',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF64748B), letterSpacing: 0.6)),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.network(
                          fotoUrl,
                          height: 200,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            height: 90,
                            alignment: Alignment.center,
                            color: const Color(0xFFF1F5F9),
                            child: const Text('Foto tersimpan di server', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (canApprove || canConfirmField || canDelete) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (canDelete) ...[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            _handleEditSubmission(s);
                          },
                          icon: const Icon(Icons.edit_outlined, size: 16),
                          label: Text(s.status == 'Draft' ? 'Ajukan' : 'Edit', style: const TextStyle(fontWeight: FontWeight.w700)),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _kSky,
                            side: const BorderSide(color: Color(0xFFBAE6FD)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            _handleDeleteSubmission(s);
                          },
                          icon: const Icon(Icons.delete_outline_rounded, size: 16),
                          label: const Text('Hapus', style: TextStyle(fontWeight: FontWeight.w700)),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFDC2626),
                            side: const BorderSide(color: Color(0xFFFECACA)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                    ],
                    if (canDelete && (canApprove || canConfirmField)) const SizedBox(width: 8),
                    if (canApprove) ...[
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            _handleApproval(s, 'Reject');
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFDC2626),
                            side: const BorderSide(color: Color(0xFFFCA5A5)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          child: const Text('Tolak', style: TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: FilledButton.icon(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            _handleApproval(s, 'Approve');
                          },
                          icon: const Icon(Icons.check_circle_outline_rounded, size: 17),
                          label: Text(
                            isPermintaan && s.status == 'Pending Manager'
                                ? 'Setujui & Pilih PIC'
                                : (isPendingSpv ? 'Verifikasi SPV' : (isPendingSupt ? 'Approve Supt' : 'Approve Manager')),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: _kEmerald,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                    ],
                    if (canConfirmField)
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            _showFieldConfirmSheet(s);
                          },
                          icon: const Icon(Icons.fact_check_rounded, size: 17),
                          label: const Text('Konfirmasi & Foto', style: TextStyle(fontWeight: FontWeight.w800)),
                          style: FilledButton.styleFrom(
                            backgroundColor: _kSky,
                            padding: const EdgeInsets.symmetric(vertical: 12),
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
    );
  }

  Widget _timelineRow({
    required String step,
    required String title,
    required String subtitle,
    required String time,
    required _TimelineState state,
    required bool showLine,
  }) {
    final color = state == _TimelineState.done
        ? _kEmerald
        : state == _TimelineState.active
            ? _kAmber
            : state == _TimelineState.error
                ? const Color(0xFFDC2626)
                : const Color(0xFF94A3B8);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: state == _TimelineState.pending ? const Color(0xFFF1F5F9) : color,
                  shape: BoxShape.circle,
                  border: Border.all(color: color, width: 1.5),
                ),
                child: Center(
                  child: state == _TimelineState.done
                      ? const Icon(Icons.check_rounded, size: 14, color: Colors.white)
                      : state == _TimelineState.error || state == _TimelineState.cancelled
                          ? const Icon(Icons.close_rounded, size: 14, color: Colors.white)
                          : Text(
                              step,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                color: state == _TimelineState.pending ? color : Colors.white,
                              ),
                            ),
                ),
              ),
              if (showLine)
                Expanded(
                  child: Container(
                    width: 2,
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    color: state == _TimelineState.done ? _kEmerald.withValues(alpha: 0.4) : const Color(0xFFE2E8F0),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _kNavy)),
                      ),
                      Text(time, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color)),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(subtitle, style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569), height: 1.35)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// SHARED SEARCHABLE PICKERS (PERUSAHAAN & KARYAWAN / CREW / SPV ENV)
// ============================================================================

Future<NurseryCompanyOption?> _showCompanySearchSheet(
  BuildContext context,
  List<NurseryCompanyOption> companies,
) {
  String q = '';
  return showModalBottomSheet<NurseryCompanyOption>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) {
        final filtered = companies.where((c) {
          if (q.isEmpty) return true;
          final ql = q.toLowerCase();
          return c.nama.toLowerCase().contains(ql) || c.kode.toLowerCase().contains(ql);
        }).toList();
        return DraggableScrollableSheet(
          initialChildSize: 0.65,
          maxChildSize: 0.9,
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
                const Text('Pilih Perusahaan Pelaksana', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: _kNavy)),
                const SizedBox(height: 10),
                TextField(
                  autofocus: true,
                  onChanged: (v) => setSheetState(() => q = v),
                  decoration: _sharedInputDeco('Cari nama atau kode perusahaan...').copyWith(
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  ),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: ListView.builder(
                    controller: ctrl,
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final c = filtered[i];
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: _kEmerald.withValues(alpha: 0.12),
                          child: const Icon(Icons.business_rounded, color: _kEmerald, size: 18),
                        ),
                        title: Text(c.nama, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                        subtitle: c.kode.isNotEmpty ? Text('Kode: ${c.kode}', style: const TextStyle(fontSize: 11)) : null,
                        onTap: () => Navigator.of(ctx).pop(c),
                      );
                    },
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

Future<NurseryEmployeeOption?> _showEmployeeSearchSheet(
  BuildContext context, {
  required String title,
  String? subtitleFilterInfo,
  int? companyId,
  String? companyName,
  bool envOnly = false,
}) {
  return showModalBottomSheet<NurseryEmployeeOption>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => _EmployeeSearchSheetContent(
      title: title,
      subtitleFilterInfo: subtitleFilterInfo,
      companyId: companyId,
      companyName: companyName,
      envOnly: envOnly,
    ),
  );
}

class _EmployeeSearchSheetContent extends StatefulWidget {
  final String title;
  final String? subtitleFilterInfo;
  final int? companyId;
  final String? companyName;
  final bool envOnly;

  const _EmployeeSearchSheetContent({
    required this.title,
    this.subtitleFilterInfo,
    this.companyId,
    this.companyName,
    this.envOnly = false,
  });

  @override
  State<_EmployeeSearchSheetContent> createState() => _EmployeeSearchSheetContentState();
}

class _EmployeeSearchSheetContentState extends State<_EmployeeSearchSheetContent> {
  List<NurseryEmployeeOption> _items = [];
  bool _loading = true;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _search('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _search(String q) async {
    setState(() => _loading = true);
    final res = await NurseryService.searchEmployees(
      q,
      companyId: widget.companyId,
      companyName: widget.companyName,
      envOnly: widget.envOnly,
    );
    if (!mounted) return;
    setState(() {
      _items = res;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      maxChildSize: 0.92,
      minChildSize: 0.45,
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
            Text(widget.title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: _kNavy)),
            if (widget.subtitleFilterInfo != null) ...[
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: _kEmerald.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(6)),
                child: Text(
                  widget.subtitleFilterInfo!,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _kEmerald),
                ),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              autofocus: true,
              onChanged: (v) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 300), () => _search(v));
              },
              decoration: _sharedInputDeco('Ketik NIK atau Nama karyawan...').copyWith(
                prefixIcon: const Icon(Icons.person_search_rounded, size: 20),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(color: _kEmerald))
                  : _items.isEmpty
                      ? const Center(
                          child: Text('Karyawan tidak ditemukan pada filter perusahaan ini.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF64748B))),
                        )
                      : ListView.builder(
                          controller: ctrl,
                          itemCount: _items.length,
                          itemBuilder: (_, i) {
                            final e = _items[i];
                            return ListTile(
                              leading: CircleAvatar(
                                backgroundColor: _kSky.withValues(alpha: 0.12),
                                child: const Icon(Icons.person_rounded, color: _kSky, size: 18),
                              ),
                              title: Text(e.nama, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                              subtitle: Text(
                                '${e.nik} • ${e.jabatan}${e.departemen.isNotEmpty ? " • ${e.departemen}" : ""}',
                                style: const TextStyle(fontSize: 11),
                              ),
                              onTap: () => Navigator.of(context).pop(e),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// SHARED TIMELINE APPROVAL CARD (SPV -> SUPT -> MANAGER)
// ============================================================================

Widget _buildThreeTierApprovalCard({
  required bool useBackupSpv,
  required ValueChanged<bool> onToggleBackupSpv,
  bool isStl = false,
  String stepLabel = 'D',
}) {
  Widget timelineNode({
    required String step,
    required String title,
    required String subtitle,
    required String roleInfo,
    required Color color,
    required bool isLast,
    Widget? trailing,
  }) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left Vertical Timeline Rail
          SizedBox(
            width: 28,
            child: Column(
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                    border: Border.all(color: color, width: 1.8),
                  ),
                  child: Center(
                    child: Text(
                      step,
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: color),
                    ),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [color.withValues(alpha: 0.6), const Color(0xFFCBD5E1)],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          // Right Timeline Stage Card
          Expanded(
            child: Container(
              margin: EdgeInsets.only(bottom: isLast ? 0 : 12),
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: color.withValues(alpha: 0.22)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color),
                            ),
                            Text(
                              subtitle,
                              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
                            ),
                          ],
                        ),
                      ),
                      if (trailing != null) trailing,
                    ],
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: color.withValues(alpha: 0.2)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.verified_user_outlined, size: 14, color: color),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            roleInfo,
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _kNavy),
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

  return _premiumFormCard(
    step: stepLabel,
    title: isStl ? 'Alur Verifikasi & Approval STL' : 'Alur Verifikasi & Approval',
    accent: _kAmber,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!isStl)
          timelineNode(
            step: '1',
            title: 'Verifikasi SPV',
            subtitle: 'Pemeriksaan awal pengajuan lapangan',
            roleInfo: 'SPV Revegetasi & Nursery',
            color: _kAmber,
            isLast: false,
            trailing: ChoiceChip(
              label: Text(useBackupSpv ? 'Backup' : 'Utama', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
              selected: useBackupSpv,
              selectedColor: _kAmber.withValues(alpha: 0.2),
              onSelected: onToggleBackupSpv,
              visualDensity: VisualDensity.compact,
            ),
          ),
        timelineNode(
          step: isStl ? '1' : '2',
          title: isStl ? 'Verifikasi Supt. Enviro' : 'Approval Supt',
          subtitle: isStl ? 'Verifikasi Serah Terima Lahan' : 'Persetujuan tahap 1 (Superintendent)',
          roleInfo: 'Superintendent Environmental',
          color: _kSky,
          isLast: false,
        ),
        timelineNode(
          step: isStl ? '2' : '3',
          title: isStl ? 'Approval Manager Enviro' : 'Approval Manager',
          subtitle: 'Persetujuan akhir & sign-off sistem',
          roleInfo: 'Manager Environmental',
          color: _kEmerald,
          isLast: true,
        ),
      ],
    ),
  );
}

// ============================================================================
// FORM 1: INPUT REVEGETASI (P0 / P1 / P2)
// ============================================================================

const Map<String, List<String>> _kRevegetasiJobActivities = {
  'Penanaman Pionir (P0)': [
    'Penaburan dolomit',
    'Pemasangan patok tanam (Ajir)',
    'Pembuatan lubang tanam',
    'Penanaman tanaman pionir',
    'Penanaman covercrop',
  ],
  'Pengkayaan (Primer)': [
    'Pembersihan/penyiangan jalur tanam',
    'Pemasangan patok tanam (Ajir)',
    'Pembuatan lubang tanam',
    'Penanaman tanaman buah',
    'Penanaman tanaman primer sisipan',
  ],
  'Pemeliharaan Tahap I': [
    'Pembersihan/penyiangan jalur tanam',
    'Pendangiran/pembuatan piringan',
    'Pemupukan tanaman',
    'Penanaman covercrop',
    'Penyulaman',
  ],
  'Pemeliharaan Tahap II': [
    'Pembersihan/penyiangan jalur tanam',
    'Pendangiran/pembuatan piringan',
    'Pemupukan tanaman',
    'Penanaman covercrop',
    'Penyulaman',
  ],
  'Pemeliharaan Tahap III': [
    'Pembersihan/penyiangan jalur tanam',
    'Pendangiran/pembuatan piringan',
    'Pemupukan tanaman',
    'Penanaman covercrop',
    'Penyulaman',
  ],
  'Pemeliharaan Tahap IV': [
    'Pembukaan jalur',
    'Pembersihan/penyiangan jalur tanam',
    'Pendangiran/pembuatan piringan',
    'Pemupukan tanaman',
    'Penyulaman',
  ],
  'Pemeliharaan Tahap V': [
    'Pembukaan jalur',
    'Pembersihan/penyiangan jalur tanam',
    'Penyulaman',
  ],
  'Pemeliharaan Tahap VI': [
    'Pembukaan jalur',
    'Pembersihan/penyiangan jalur tanam',
    'Pendangiran/pembuatan piringan',
    'Pemupukan tanaman',
    'Penanaman covercrop',
    'Penyulaman',
  ],
};

class _RevegetasiActivityEntry {
  String jenisPekerjaan;
  String detailAktivitas;
  TimeOfDay startTime;
  TimeOfDay finishTime;
  final TextEditingController crewCtrl;
  final TextEditingController hasilCtrl;
  final TextEditingController luasCtrl;

  _RevegetasiActivityEntry({
    required this.jenisPekerjaan,
    required this.detailAktivitas,
  })  : startTime = const TimeOfDay(hour: 7, minute: 0),
        finishTime = const TimeOfDay(hour: 15, minute: 0),
        crewCtrl = TextEditingController(),
        hasilCtrl = TextEditingController(),
        luasCtrl = TextEditingController();

  double get jamKerja {
    final sMin = startTime.hour * 60 + startTime.minute;
    final fMin = finishTime.hour * 60 + finishTime.minute;
    final diff = fMin >= sMin ? (fMin - sMin) : ((24 * 60 - sMin) + fMin);
    return double.parse((diff / 60.0).toStringAsFixed(2));
  }

  String fmtTime(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  void dispose() {
    crewCtrl.dispose();
    hasilCtrl.dispose();
    luasCtrl.dispose();
  }
}

class _RevegetasiFormPage extends StatefulWidget {
  final NurseryMasterBundle masters;
  final List<NurseryCompanyOption> companies;
  const _RevegetasiFormPage({required this.masters, required this.companies});

  @override
  State<_RevegetasiFormPage> createState() => _RevegetasiFormPageState();
}

class _RevegetasiFormPageState extends State<_RevegetasiFormPage> {
  DateTime _date = DateTime.now();
  NurseryIdName? _pit;
  String? _selectedAreaSubArea;
  NurseryLocationMaster? _loc;
  NurseryCompanyOption? _selectedCompany;
  String _selectedTeam = 'Tim 1';
  final List<NurseryEmployeeOption> _crewMembers = [];
  bool _useBackupSpv = false;
  final _workersCtrl = TextEditingController(text: '0');
  final List<_RevegetasiActivityEntry> _activities = [];
  String _speciesCat = 'Pionir';
  final List<_DynamicAssetRow> _rows = [];
  final _extraActivityCtrl = TextEditingController();
  final List<File> _docPhotos = [];
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _pit = widget.masters.pits.isNotEmpty ? widget.masters.pits.first : null;
    final areas = _areaSubAreaOptions;
    _selectedAreaSubArea = areas.isNotEmpty ? areas.first : null;
    final bloks = _blokOptions;
    _loc = bloks.isNotEmpty ? bloks.first : null;

    final firstJob = _kRevegetasiJobActivities.keys.first;
    _activities.add(_RevegetasiActivityEntry(
      jenisPekerjaan: firstJob,
      detailAktivitas: _kRevegetasiJobActivities[firstJob]!.first,
    ));

    if (widget.masters.species.isNotEmpty) {
      _rows.add(_DynamicAssetRow(isMaterial: false, species: widget.masters.species.first));
    }
  }

  @override
  void dispose() {
    _workersCtrl.dispose();
    _extraActivityCtrl.dispose();
    for (final a in _activities) {
      a.dispose();
    }
    for (final r in _rows) {
      r.qtyCtrl.dispose();
    }
    super.dispose();
  }

  List<NurseryLocationMaster> get _pitLocations {
    if (_pit == null) return widget.masters.locations;
    final list = widget.masters.locations
        .where((l) => l.pitId == _pit!.id || l.kodePit == _pit!.kode)
        .toList();
    return list.isNotEmpty ? list : widget.masters.locations;
  }

  String _areaSubAreaKey(NurseryLocationMaster l) {
    final sub = l.subArea.trim();
    return sub.isNotEmpty ? '${l.area} • $sub' : l.area;
  }

  List<String> get _areaSubAreaOptions {
    final seen = <String>{};
    final out = <String>[];
    for (final l in _pitLocations) {
      final k = _areaSubAreaKey(l);
      if (k.isNotEmpty && seen.add(k)) out.add(k);
    }
    return out;
  }

  List<NurseryLocationMaster> get _blokOptions {
    if (_selectedAreaSubArea == null) return _pitLocations;
    final list = _pitLocations
        .where((l) => _areaSubAreaKey(l) == _selectedAreaSubArea)
        .toList();
    return list.isNotEmpty ? list : _pitLocations;
  }

  int _isoWeek(DateTime d) {
    final firstJan = DateTime(d.year, 1, 1);
    return ((d.difference(firstJan).inDays + firstJan.weekday) / 7).ceil().clamp(1, 53);
  }

  Future<void> _addCrewMember() async {
    if (_selectedCompany == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih Perusahaan Pelaksana terlebih dahulu'), backgroundColor: _kAmber),
      );
      return;
    }
    final emp = await _showEmployeeSearchSheet(
      context,
      title: 'Pilih Crew / Karyawan',
      subtitleFilterInfo: 'Filter: ${_selectedCompany!.nama}',
      companyId: _selectedCompany!.id,
      companyName: _selectedCompany!.nama,
    );
    if (emp != null) {
      if (_crewMembers.any((c) => c.nik == emp.nik)) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${emp.nama} sudah ditambahkan sebagai Penanggung Jawab.'), backgroundColor: _kAmber),
        );
        return;
      }
      setState(() {
        _crewMembers.add(emp);
        _workersCtrl.text = '${_crewMembers.length}';
      });
    }
  }

  Future<void> _pickDocPhoto(ImageSource src) async {
    final picked = await ImagePicker().pickImage(source: src, imageQuality: 78, maxWidth: 1600);
    if (picked != null && mounted) {
      setState(() => _docPhotos.add(File(picked.path)));
    }
  }

  int _resolveJobTypeId(String jobName) {
    final lower = jobName.toLowerCase();
    for (final j in widget.masters.jobTypes) {
      if (j.nama.toLowerCase().contains(lower) || lower.contains(j.nama.toLowerCase())) {
        return j.id;
      }
    }
    return widget.masters.jobTypes.isNotEmpty ? widget.masters.jobTypes.first.id : 1;
  }

  Future<void> _submit({bool isDraft = false}) async {
    if (_loc == null || _selectedCompany == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih lokasi blok dan perusahaan pelaksana terlebih dahulu'), backgroundColor: Color(0xFFDC2626)),
      );
      return;
    }

    final totalLuas = _activities.fold<double>(
      0,
      (sum, a) => sum + (double.tryParse(a.luasCtrl.text.replaceAll(',', '.')) ?? 0),
    );
    final totalHours = _activities.fold<double>(0, (sum, a) => sum + a.jamKerja);

    final details = _rows
        .where((r) => (double.tryParse(r.qtyCtrl.text) ?? 0) > 0)
        .map((r) => {
              'spesiesId': r.isMaterial ? null : r.species?.spesiesId,
              'materialId': r.isMaterial ? r.material?.materialId : null,
              'kategori': r.isMaterial ? 'Material' : (r.species?.kategori ?? _speciesCat),
              'namaItem': r.isMaterial ? r.material?.namaMaterial : r.species?.namaSpesies,
              'jumlah': double.tryParse(r.qtyCtrl.text) ?? 0,
              'satuan': r.isMaterial ? (r.material?.satuan ?? 'Kg') : (r.species?.satuan ?? 'Batang'),
            })
        .toList();

    if (!isDraft && details.isEmpty && totalLuas <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Isi luas pekerjaan (Ha) atau minimal 1 rincian spesies/material'), backgroundColor: Color(0xFFDC2626)),
      );
      return;
    }

    final spvPerson = _useBackupSpv ? _kSpvBackup : _kSpvMain;
    final totalQty = details.fold<double>(0, (a, b) => a + ((b['jumlah'] as num?)?.toDouble() ?? 0));
    final crewText = _crewMembers.isNotEmpty ? _crewMembers.map((c) => '${c.nama} (${c.nik})').join(', ') : 'Crew Lapangan';
    final crewNiks = _crewMembers.map((c) => c.nik).where((n) => n.isNotEmpty).toList();
    final primaryAct = _activities.first;
    final jobId = _resolveJobTypeId(primaryAct.jenisPekerjaan);
    final jobName = _activities.length > 1
        ? '${primaryAct.jenisPekerjaan} (+${_activities.length - 1} aktivitas)'
        : '${primaryAct.jenisPekerjaan} • ${primaryAct.detailAktivitas}';

    final aktivitasList = _activities
        .map((a) => {
              'jenisPekerjaan': a.jenisPekerjaan,
              'detailAktivitas': a.detailAktivitas,
              'jamStart': a.fmtTime(a.startTime),
              'jamFinish': a.fmtTime(a.finishTime),
              'jamKerja': a.jamKerja,
              'jumlahCrew': int.tryParse(a.crewCtrl.text) ?? 0,
              'hasilKerja': a.hasilCtrl.text.trim(),
              'luasHa': double.tryParse(a.luasCtrl.text.replaceAll(',', '.')) ?? 0,
            })
        .toList();

    setState(() => _submitting = true);

    final uploadedPhotos = <String>[];
    for (final f in _docPhotos) {
      final url = await NurseryService.uploadPhoto(f.path, folder: 'revegetasi');
      if (url != null && url.isNotEmpty) uploadedPhotos.add(url);
    }

    int recId = 0;
    String docId = 'REV-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
    try {
      final res = await NurseryService.submitRevegetasi({
        'tanggal': DateFormat('yyyy-MM-dd').format(_date),
        'weekNo': _isoWeek(_date),
        'lokasiId': _loc!.lokasiId,
        'perusahaan': _selectedCompany!.nama,
        'team': _selectedTeam,
        'crew': crewText,
        'crewNiks': crewNiks,
        'jumlahPekerja': int.tryParse(_workersCtrl.text) ?? 0,
        'jamKerja': totalHours,
        'pekerjaanId': jobId,
        'luasDikerjakanHa': totalLuas,
        'statusApproval': isDraft ? 'Draft' : 'Pending SPV',
        'spvNik': spvPerson.nik,
        'spvNama': spvPerson.nama,
        'aktivitasJson': jsonEncode(aktivitasList),
        'aktivitasTambahan': _extraActivityCtrl.text.trim(),
        'fotoDokumentasiJson': jsonEncode(uploadedPhotos),
        'details': details,
      });
      recId = (res['recordId'] as num?)?.toInt() ?? 0;
      docId = res['id']?.toString() ?? docId;
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), backgroundColor: const Color(0xFFDC2626)),
      );
      return;
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(isDraft ? 'Draft Revegetasi ($docId) berhasil disimpan!' : 'Laporan Revegetasi ($docId) berhasil diajukan ke SPV!'),
        backgroundColor: isDraft ? const Color(0xFF475569) : _kEmerald,
      ),
    );
    Navigator.of(context).pop(
      NurserySubmissionRecord(
        recordId: recId,
        id: docId,
        modul: 'Revegetasi',
        tanggal: DateFormat('dd MMM yyyy').format(_date),
        lokasi: _loc!.displayLabel,
        ringkasan: '$jobName • ${totalLuas.toStringAsFixed(2)} Ha • ${totalQty.toStringAsFixed(0)} item',
        status: isDraft ? 'Draft' : 'Pending SPV',
        pelaksana: _selectedCompany!.nama,
        team: _selectedTeam,
        aktivitasTambahan: _extraActivityCtrl.text.trim(),
        spvNik: spvPerson.nik,
        spvNama: spvPerson.nama,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final areas = _areaSubAreaOptions;
    final bloks = _blokOptions;
    final isMaterialCat = _speciesCat == 'Material';
    final spList = widget.masters.species.where((s) => s.kategori == _speciesCat).toList();
    final matList = widget.masters.materials;

    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: _kNavy,
        title: const Text('Input Revegetasi (P0/P1/P2)', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF064E3B), Color(0xFF059669)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: const [BoxShadow(color: Color(0x18059669), blurRadius: 12, offset: Offset(0, 4))],
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.forest_rounded, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Pelaporan Revegetasi (P0 / P1 / P2)',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: Colors.white),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Minggu ke-${_isoWeek(_date)} (${_date.year}) • ${DateFormat('dd MMM yyyy').format(_date)}',
                        style: const TextStyle(fontSize: 11, color: Color(0xFFD1FAE5), fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // A. WAKTU & LOKASI BLOK STL
          _premiumFormCard(
            step: 'A',
            title: 'Waktu & Lokasi Blok STL',
            accent: _kEmerald,
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(flex: 3, child: _dateSelector('Tanggal', _date, (d) => setState(() => _date = d), context)),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: InputDecorator(
                        decoration: _sharedInputDeco('Week'),
                        child: Text('W${_isoWeek(_date)} • ${_date.year}', style: const TextStyle(fontWeight: FontWeight.w800, color: _kEmerald)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<NurseryIdName>(
                  initialValue: _pit,
                  decoration: _sharedInputDeco('Pit'),
                  items: widget.masters.pits.map((p) => DropdownMenuItem(value: p, child: Text(p.nama))).toList(),
                  onChanged: (v) => setState(() {
                    _pit = v;
                    final nextAreas = _areaSubAreaOptions;
                    _selectedAreaSubArea = nextAreas.isNotEmpty ? nextAreas.first : null;
                    final nextBloks = _blokOptions;
                    _loc = nextBloks.isNotEmpty ? nextBloks.first : null;
                  }),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: areas.contains(_selectedAreaSubArea) ? _selectedAreaSubArea : (areas.isNotEmpty ? areas.first : null),
                  isExpanded: true,
                  decoration: _sharedInputDeco('Area / Sub-Area'),
                  items: areas.map((a) => DropdownMenuItem(value: a, child: Text(a, overflow: TextOverflow.ellipsis))).toList(),
                  onChanged: (v) => setState(() {
                    _selectedAreaSubArea = v;
                    final nextBloks = _blokOptions;
                    _loc = nextBloks.isNotEmpty ? nextBloks.first : null;
                  }),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<NurseryLocationMaster>(
                  initialValue: bloks.contains(_loc) ? _loc : (bloks.isNotEmpty ? bloks.first : null),
                  isExpanded: true,
                  decoration: _sharedInputDeco('Blok'),
                  items: bloks
                      .map((l) => DropdownMenuItem(
                            value: l,
                            child: Text(
                              '${l.blok.isNotEmpty ? l.blok : l.subArea} (${l.luasStlHa.toStringAsFixed(2)} Ha)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ))
                      .toList(),
                  onChanged: (v) => setState(() => _loc = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // B. PERUSAHAAN, TEAM & PENANGGUNG JAWAB LAPANGAN (TANPA JAM KERJA)
          _premiumFormCard(
            step: 'B',
            title: 'Perusahaan, Team & Penanggung Jawab',
            accent: _kSky,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _pickerField(
                  label: 'Perusahaan Pelaksana *',
                  value: _selectedCompany?.nama ?? 'Ketuk untuk pilih perusahaan...',
                  isPlaceholder: _selectedCompany == null,
                  icon: Icons.business_rounded,
                  onTap: () async {
                    final res = await _showCompanySearchSheet(context, widget.companies);
                    if (res != null && res.id != _selectedCompany?.id) {
                      setState(() {
                        _selectedCompany = res;
                        _crewMembers.clear();
                        _workersCtrl.text = '0';
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                const Text('Team Pelaksana *', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF475569))),
                const SizedBox(height: 6),
                Row(
                  children: ['Tim 1', 'Tim 2'].map((t) {
                    final sel = _selectedTeam == t;
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(right: t == 'Tim 1' ? 8 : 0),
                        child: ChoiceChip(
                          label: Center(child: Text(t, style: TextStyle(fontWeight: FontWeight.w800, color: sel ? Colors.white : _kNavy))),
                          selected: sel,
                          selectedColor: _kSky,
                          backgroundColor: const Color(0xFFF8FAFC),
                          onSelected: (_) => setState(() => _selectedTeam = t),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                _pickerField(
                  label: 'Tambah Penanggung Jawab Lapangan (Bisa > 1 Orang)',
                  value: _crewMembers.isEmpty
                      ? 'Ketuk untuk pilih karyawan (NIK / Nama)...'
                      : '${_crewMembers.length} Penanggung Jawab dipilih (+ Tambah lagi)',
                  isPlaceholder: _crewMembers.isEmpty,
                  icon: Icons.group_add_rounded,
                  onTap: _addCrewMember,
                ),
                if (_crewMembers.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _crewMembers
                        .map((c) => InputChip(
                              avatar: CircleAvatar(
                                backgroundColor: _kSky,
                                child: Text(
                                  c.nama.isNotEmpty ? c.nama[0].toUpperCase() : '?',
                                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white),
                                ),
                              ),
                              backgroundColor: const Color(0xFFF0F9FF),
                              side: const BorderSide(color: Color(0xFFBAE6FD)),
                              label: Text('${c.nama} (${c.nik})',
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _kNavy)),
                              deleteIcon: const Icon(Icons.close_rounded, size: 15, color: _kSky),
                              onDeleted: () => setState(() {
                                _crewMembers.remove(c);
                                _workersCtrl.text = '${_crewMembers.length}';
                              }),
                            ))
                        .toList(),
                  ),
                ],
                const SizedBox(height: 10),
                TextFormField(
                  controller: _workersCtrl,
                  keyboardType: TextInputType.number,
                  decoration: _sharedInputDeco('Jumlah Pekerja'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // C. DETAIL PEKERJAAN, AKTIVITAS, SPESIES/MATERIAL, CATATAN & FOTO
          _premiumFormCard(
            step: 'C',
            title: 'Detail Pekerjaan',
            accent: _kEmerald,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ..._activities.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final act = entry.value;
                  final detailOpts = _kRevegetasiJobActivities[act.jenisPekerjaan] ?? const ['Aktivitas Lapangan'];

                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(11),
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
                            Text('Aktivitas #${idx + 1} (${act.jamKerja} jam)',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _kEmerald)),
                            const Spacer(),
                            if (_activities.length > 1)
                              InkWell(
                                onTap: () => setState(() {
                                  act.dispose();
                                  _activities.removeAt(idx);
                                }),
                                child: const Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFEF4444)),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          initialValue: _kRevegetasiJobActivities.containsKey(act.jenisPekerjaan)
                              ? act.jenisPekerjaan
                              : _kRevegetasiJobActivities.keys.first,
                          isExpanded: true,
                          decoration: _sharedInputDeco('Jenis Pekerjaan'),
                          items: _kRevegetasiJobActivities.keys
                              .map((j) => DropdownMenuItem(value: j, child: Text(j, overflow: TextOverflow.ellipsis)))
                              .toList(),
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() {
                              act.jenisPekerjaan = v;
                              final opts = _kRevegetasiJobActivities[v] ?? [];
                              act.detailAktivitas = opts.isNotEmpty ? opts.first : '';
                            });
                          },
                        ),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          initialValue: detailOpts.contains(act.detailAktivitas) ? act.detailAktivitas : detailOpts.first,
                          isExpanded: true,
                          decoration: _sharedInputDeco('Detail Aktivitas'),
                          items: detailOpts
                              .map((d) => DropdownMenuItem(value: d, child: Text(d, overflow: TextOverflow.ellipsis)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => act.detailAktivitas = v);
                          },
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: () async {
                                  final t = await showTimePicker(context: context, initialTime: act.startTime);
                                  if (t != null) setState(() => act.startTime = t);
                                },
                                child: InputDecorator(
                                  decoration: _sharedInputDeco('Jam Start'),
                                  child: Text(act.fmtTime(act.startTime), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: InkWell(
                                onTap: () async {
                                  final t = await showTimePicker(context: context, initialTime: act.finishTime);
                                  if (t != null) setState(() => act.finishTime = t);
                                },
                                child: InputDecorator(
                                  decoration: _sharedInputDeco('Jam Finish'),
                                  child: Text(act.fmtTime(act.finishTime), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextFormField(
                                controller: act.crewCtrl,
                                keyboardType: TextInputType.number,
                                decoration: _sharedInputDeco('Jml Crew'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: act.hasilCtrl,
                                decoration: _sharedInputDeco('Hasil Kerja', hint: 'Contoh: 500 lubang'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextFormField(
                                controller: act.luasCtrl,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: _sharedInputDeco('Luas (Ha)', hint: '0.93'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
                TextButton.icon(
                  onPressed: () {
                    final firstJob = _activities.isNotEmpty
                        ? _activities.first.jenisPekerjaan
                        : _kRevegetasiJobActivities.keys.first;
                    final opts = _kRevegetasiJobActivities[firstJob] ?? ['Aktivitas'];
                    setState(() {
                      _activities.add(_RevegetasiActivityEntry(
                        jenisPekerjaan: firstJob,
                        detailAktivitas: opts.first,
                      ));
                    });
                  },
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 18, color: _kEmerald),
                  label: const Text('Tambahkan Baris Aktivitas', style: TextStyle(color: _kEmerald, fontWeight: FontWeight.w800)),
                ),
                const Divider(height: 18),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: ['Pionir', 'Primer', 'Fruits', 'Material'].map((cat) {
                    final sel = _speciesCat == cat;
                    return ChoiceChip(
                      label: Text(cat),
                      selected: sel,
                      selectedColor: _kEmerald,
                      labelStyle: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: sel ? Colors.white : _kNavy),
                      onSelected: (_) => setState(() {
                        _speciesCat = cat;
                        for (final r in _rows) {
                          if (r.qtyCtrl.text.trim().isNotEmpty) continue;
                          if (cat == 'Material') {
                            r.isMaterial = true;
                            r.material ??= matList.isNotEmpty ? matList.first : null;
                          } else {
                            r.isMaterial = false;
                            final filtered = widget.masters.species.where((s) => s.kategori == cat).toList();
                            if (filtered.isNotEmpty && !filtered.contains(r.species)) {
                              r.species = filtered.first;
                            }
                          }
                        }
                      }),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 8),
                ..._rows.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final row = entry.value;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: row.isMaterial || isMaterialCat
                              ? DropdownButtonFormField<NurseryMaterialMaster>(
                                  initialValue: matList.contains(row.material) ? row.material : (matList.isNotEmpty ? matList.first : null),
                                  isExpanded: true,
                                  decoration: _sharedInputDeco('Material #${idx + 1}'),
                                  items: matList
                                      .map((m) => DropdownMenuItem(value: m, child: Text('${m.namaMaterial} (${m.satuan})', overflow: TextOverflow.ellipsis)))
                                      .toList(),
                                  onChanged: (v) => setState(() {
                                    row.isMaterial = true;
                                    row.material = v;
                                  }),
                                )
                              : DropdownButtonFormField<NurserySpeciesMaster>(
                                  initialValue: spList.contains(row.species) ? row.species : (spList.isNotEmpty ? spList.first : widget.masters.species.first),
                                  isExpanded: true,
                                  decoration: _sharedInputDeco('Spesies #${idx + 1}'),
                                  items: (spList.isNotEmpty ? spList : widget.masters.species)
                                      .map((s) => DropdownMenuItem(value: s, child: Text(s.namaSpesies, overflow: TextOverflow.ellipsis)))
                                      .toList(),
                                  onChanged: (v) => setState(() {
                                    row.isMaterial = false;
                                    row.species = v;
                                  }),
                                ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextFormField(
                            controller: row.qtyCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: _sharedInputDeco(
                              'Jumlah',
                              hint: (row.isMaterial || isMaterialCat) ? (row.material?.satuan ?? 'Kg') : 'Btg',
                            ),
                          ),
                        ),
                        if (_rows.length > 1)
                          IconButton(
                            icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFEF4444), size: 20),
                            onPressed: () => setState(() {
                              row.qtyCtrl.dispose();
                              _rows.removeAt(idx);
                            }),
                          ),
                      ],
                    ),
                  );
                }),
                TextButton.icon(
                  onPressed: () => setState(() {
                    if (isMaterialCat && matList.isNotEmpty) {
                      final r = _DynamicAssetRow(isMaterial: true);
                      r.material = matList.first;
                      _rows.add(r);
                    } else {
                      _rows.add(_DynamicAssetRow(isMaterial: false, species: spList.isNotEmpty ? spList.first : widget.masters.species.first));
                    }
                  }),
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 18, color: _kEmerald),
                  label: Text(
                    isMaterialCat ? 'Tambahkan Baris Material' : 'Tambahkan Baris Spesies',
                    style: const TextStyle(color: _kEmerald, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _extraActivityCtrl,
                  maxLines: 3,
                  decoration: _sharedInputDeco(
                    'Aktivitas Tambahan / Catatan',
                    hint: 'Isi manual aktivitas tambahan di luar list dan kondisi cuaca',
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Foto / Dokumentasi', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _kNavy)),
                const SizedBox(height: 2),
                const Text(
                  'Input foto peta hasil pekerjaan, form laporan aktivitas harian, & form timesheet pekerjaan',
                  style: TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickDocPhoto(ImageSource.camera),
                        icon: const Icon(Icons.camera_alt_outlined, size: 17),
                        label: const Text('Kamera', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickDocPhoto(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_outlined, size: 17),
                        label: const Text('Galeri', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),
                if (_docPhotos.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 82,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _docPhotos.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, i) => Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.file(_docPhotos[i], width: 82, height: 82, fit: BoxFit.cover),
                          ),
                          Positioned(
                            top: 2,
                            right: 2,
                            child: GestureDetector(
                              onTap: () => setState(() => _docPhotos.removeAt(i)),
                              child: const CircleAvatar(
                                radius: 10,
                                backgroundColor: Color(0xFFDC2626),
                                child: Icon(Icons.close, size: 12, color: Colors.white),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // D. ATASAN / PENYETUJU (3 TAHAP)
          _buildThreeTierApprovalCard(
            useBackupSpv: _useBackupSpv,
            onToggleBackupSpv: (v) => setState(() => _useBackupSpv = v),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _submitting ? null : () => _submit(isDraft: true),
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                  child: const Text('Simpan Draft', style: TextStyle(fontWeight: FontWeight.w700, color: _kNavy)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: ElevatedButton.icon(
                  onPressed: _submitting ? null : () => _submit(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _kEmerald,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: _submitting
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.send_rounded, size: 18),
                  label: Text(_submitting ? 'Mengirim...' : 'Ajukan ke SPV', style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}

// ============================================================================
// FORM 2: INPUT NURSERY HARIAN
// ============================================================================

const Map<String, List<String>> _kNurseryTxDetailOptions = {
  'Transaksi Tanaman': [
    '[IN] Penyemaian bibit baru',
    '[IN] Penyapihan bibit baru',
    '[IN] Koleksi bibit hutan/kampung',
    '[IN] Bibit order',
    '[OUT] Bibit keluar - reklamasi tambang',
    '[OUT] Bibit keluar - distribusi non reklamasi',
    '[DEAD] Bibit mati',
    '[OPNAME] Sensus/stok opname bulanan',
  ],
  'Transaksi Material': [
    '[IN] Polybag',
    '[IN] Ajir',
    '[IN] Pupuk',
    '[IN] Benih',
    '[IN] Covercrop',
    '[OUT] Polybag',
    '[OUT] Ajir',
    '[OUT] Pupuk',
    '[OUT] Benih',
    '[OUT] Covercrop',
  ],
};

const List<String> _kNurseryItemCategories = [
  'Bibit Pionir',
  'Bibit Primer',
  'Bibit Fruits',
  'Covercrop',
  'Polybag',
  'Ajir',
  'Pupuk',
  'Benih',
];

class _NurseryTxFormPage extends StatefulWidget {
  final NurseryMasterBundle masters;
  final List<NurseryCompanyOption> companies;
  const _NurseryTxFormPage({required this.masters, required this.companies});

  @override
  State<_NurseryTxFormPage> createState() => _NurseryTxFormPageState();
}

class _NurseryTxFormPageState extends State<_NurseryTxFormPage> {
  DateTime _date = DateTime.now();
  String _txCategory = 'Transaksi Tanaman';
  String _detailTx = '[IN] Penyemaian bibit baru';
  String _itemCategory = 'Bibit Pionir';
  NurseryCompanyOption? _company;
  NurseryEmployeeOption? _pic;
  bool _useBackupSpv = false;
  NurserySpeciesMaster? _species;
  NurseryMaterialMaster? _material;
  NurseryLocationMaster? _destLoc;
  final _qtyCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _syncSelectedAsset();
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  bool get _isSpeciesCategory =>
      _itemCategory == 'Bibit Pionir' ||
      _itemCategory == 'Bibit Primer' ||
      _itemCategory == 'Bibit Fruits' ||
      _itemCategory == 'Covercrop';

  List<NurserySpeciesMaster> get _filteredSpecies {
    final key = _itemCategory.replaceFirst('Bibit ', '').toLowerCase();
    final list = widget.masters.species
        .where((s) => s.kategori.toLowerCase().contains(key) || s.namaSpesies.toLowerCase().contains(key))
        .toList();
    return list.isNotEmpty ? list : widget.masters.species;
  }

  List<NurseryMaterialMaster> get _filteredMaterials {
    final key = _itemCategory.toLowerCase();
    final list = widget.masters.materials
        .where((m) => m.kelas.toLowerCase().contains(key) || m.namaMaterial.toLowerCase().contains(key))
        .toList();
    return list.isNotEmpty ? list : widget.masters.materials;
  }

  void _syncSelectedAsset() {
    if (_isSpeciesCategory) {
      final sp = _filteredSpecies;
      _species = sp.isNotEmpty ? sp.first : null;
      _material = null;
    } else {
      final mat = _filteredMaterials;
      _material = mat.isNotEmpty ? mat.first : null;
      _species = null;
    }
  }

  int _resolveTxTypeId() {
    final isOut = _detailTx.startsWith('[OUT]') || _detailTx.startsWith('[DEAD]');
    final lowerDetail = _detailTx.toLowerCase();
    for (final t in widget.masters.txTypes) {
      if (lowerDetail.contains(t.nama.toLowerCase())) return t.id;
    }
    for (final t in widget.masters.txTypes) {
      if (isOut && t.extra.toUpperCase() == 'OUT') return t.id;
      if (!isOut && t.extra.toUpperCase() == 'IN') return t.id;
    }
    return widget.masters.txTypes.isNotEmpty ? widget.masters.txTypes.first.id : 1;
  }

  String get _currentSatuan =>
      _isSpeciesCategory ? (_species?.satuan ?? 'Batang') : (_material?.satuan ?? 'Kg');

  String get _currentItemName =>
      _isSpeciesCategory ? (_species?.namaSpesies ?? _itemCategory) : (_material?.namaMaterial ?? _itemCategory);

  Future<void> _submit() async {
    final qty = int.tryParse(_qtyCtrl.text) ?? 0;
    if (qty <= 0 || (_species == null && _material == null)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lengkapi Detail Transaksi, Jenis Item, dan Jumlah > 0'), backgroundColor: Color(0xFFDC2626)),
      );
      return;
    }
    final spvPerson = _useBackupSpv ? _kSpvBackup : _kSpvMain;
    setState(() => _submitting = true);
    int recId = 0;
    String docId = 'NRS-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
    try {
      final res = await NurseryService.submitNurseryTx({
        'tanggal': DateFormat('yyyy-MM-dd').format(_date),
        'jenisTxId': _resolveTxTypeId(),
        'kategoriTx': _txCategory,
        'detailTx': _detailTx,
        'jenisItem': _itemCategory,
        'perusahaan': _company?.nama,
        'picNik': _pic?.nik,
        'spesiesId': _species?.spesiesId,
        'materialId': _material?.materialId,
        'jumlah': qty,
        'lokasiId': _destLoc?.lokasiId,
        'keterangan': _noteCtrl.text.trim(),
        'spvNik': spvPerson.nik,
        'spvNama': spvPerson.nama,
      });
      recId = (res['recordId'] as num?)?.toInt() ?? 0;
      docId = res['id']?.toString() ?? docId;
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), backgroundColor: const Color(0xFFDC2626)),
      );
      return;
    }

    if (!mounted) return;
    Navigator.of(context).pop(
      NurserySubmissionRecord(
        recordId: recId,
        id: docId,
        modul: 'Nursery',
        tanggal: DateFormat('dd MMM yyyy').format(_date),
        lokasi: _destLoc?.displayLabel ?? 'Nursery IPM',
        ringkasan: '$_detailTx • $_currentItemName ($qty $_currentSatuan)',
        status: 'Pending SPV',
        pelaksana: _company?.nama ?? 'Nursery IPM',
        kategoriTx: _txCategory,
        detailTx: _detailTx,
        jenisItem: _itemCategory,
        spvNik: spvPerson.nik,
        spvNama: spvPerson.nama,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final detailOpts = _kNurseryTxDetailOptions[_txCategory] ?? const [];
    final spOpts = _filteredSpecies;
    final matOpts = _filteredMaterials;

    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: _kNavy,
        title: const Text('Input Nursery Harian', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _premiumFormCard(
            step: 'A',
            title: 'Data Transaksi Nursery',
            accent: _kSky,
            child: Column(
              children: [
                _dateSelector('Tanggal Transaksi', _date, (d) => setState(() => _date = d), context),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _txCategory,
                  isExpanded: true,
                  decoration: _sharedInputDeco('Jenis Transaksi'),
                  items: _kNurseryTxDetailOptions.keys
                      .map((k) => DropdownMenuItem(value: k, child: Text(k)))
                      .toList(),
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() {
                      _txCategory = v;
                      _detailTx = _kNurseryTxDetailOptions[v]!.first;
                      if (v == 'Transaksi Material' && _isSpeciesCategory) {
                        _itemCategory = 'Polybag';
                      } else if (v == 'Transaksi Tanaman' && !_isSpeciesCategory) {
                        _itemCategory = 'Bibit Pionir';
                      }
                      _syncSelectedAsset();
                    });
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: detailOpts.contains(_detailTx) ? _detailTx : detailOpts.first,
                  isExpanded: true,
                  decoration: _sharedInputDeco('Detail Transaksi'),
                  items: detailOpts
                      .map((d) => DropdownMenuItem(value: d, child: Text(d, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setState(() {
                        _detailTx = v;
                        if (_txCategory == 'Transaksi Material') {
                          for (final cat in ['Polybag', 'Ajir', 'Pupuk', 'Benih', 'Covercrop']) {
                            if (v.toLowerCase().contains(cat.toLowerCase())) {
                              _itemCategory = cat;
                              _syncSelectedAsset();
                              break;
                            }
                          }
                        }
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                _pickerField(
                  label: 'Perusahaan Pelaksana',
                  value: _company?.nama ?? 'Ketuk untuk pilih perusahaan...',
                  isPlaceholder: _company == null,
                  icon: Icons.business_rounded,
                  onTap: () async {
                    final res = await _showCompanySearchSheet(context, widget.companies);
                    if (res != null && res.id != _company?.id) {
                      setState(() {
                        _company = res;
                        _pic = null;
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                _pickerField(
                  label: 'PIC / Crew Pengawas (Perusahaan Terpilih)',
                  value: _pic != null ? '${_pic!.nama} (${_pic!.nik})' : 'Ketuk untuk cari karyawan...',
                  isPlaceholder: _pic == null,
                  icon: Icons.person_search_rounded,
                  onTap: () async {
                    if (_company == null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Pilih Perusahaan Pelaksana terlebih dahulu'), backgroundColor: _kAmber),
                      );
                      return;
                    }
                    final res = await _showEmployeeSearchSheet(
                      context,
                      title: 'Pilih PIC Nursery',
                      subtitleFilterInfo: 'Filter: ${_company!.nama}',
                      companyId: _company!.id,
                      companyName: _company!.nama,
                    );
                    if (res != null) setState(() => _pic = res);
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _itemCategory,
                  isExpanded: true,
                  decoration: _sharedInputDeco('Jenis Tanaman / Material'),
                  items: _kNurseryItemCategories
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() {
                      _itemCategory = v;
                      _syncSelectedAsset();
                    });
                  },
                ),
                const SizedBox(height: 10),
                if (_isSpeciesCategory)
                  DropdownButtonFormField<NurserySpeciesMaster>(
                    initialValue: spOpts.contains(_species) ? _species : (spOpts.isNotEmpty ? spOpts.first : null),
                    isExpanded: true,
                    decoration: _sharedInputDeco('Nama Spesies Bibit'),
                    items: spOpts
                        .map((s) => DropdownMenuItem(value: s, child: Text('${s.namaSpesies} (${s.kategori})', overflow: TextOverflow.ellipsis)))
                        .toList(),
                    onChanged: (v) => setState(() => _species = v),
                  )
                else
                  DropdownButtonFormField<NurseryMaterialMaster>(
                    initialValue: matOpts.contains(_material) ? _material : (matOpts.isNotEmpty ? matOpts.first : null),
                    isExpanded: true,
                    decoration: _sharedInputDeco('Nama Material'),
                    items: matOpts
                        .map((m) => DropdownMenuItem(value: m, child: Text('${m.namaMaterial} (${m.satuan})', overflow: TextOverflow.ellipsis)))
                        .toList(),
                    onChanged: (v) => setState(() => _material = v),
                  ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _qtyCtrl,
                  keyboardType: TextInputType.number,
                  decoration: _sharedInputDeco('Jumlah ($_currentSatuan)', hint: 'Contoh: 250'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<NurseryLocationMaster?>(
                  initialValue: _destLoc,
                  isExpanded: true,
                  decoration: _sharedInputDeco('Lokasi Tujuan (Opsional)'),
                  items: [
                    const DropdownMenuItem<NurseryLocationMaster?>(value: null, child: Text('Nursery IPM (Internal)')),
                    ...widget.masters.locations.map((l) => DropdownMenuItem(value: l, child: Text(l.displayLabel, overflow: TextOverflow.ellipsis))),
                  ],
                  onChanged: (v) => setState(() => _destLoc = v),
                ),
                const SizedBox(height: 10),
                TextFormField(controller: _noteCtrl, maxLines: 2, decoration: _sharedInputDeco('Keterangan / Catatan')),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _buildThreeTierApprovalCard(
            useBackupSpv: _useBackupSpv,
            onToggleBackupSpv: (v) => setState(() => _useBackupSpv = v),
            stepLabel: 'B',
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _submitting ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: _kSky,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: _submitting
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.send_rounded, size: 18),
            label: Text(_submitting ? 'Mengirim...' : 'Ajukan Transaksi ke SPV', style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}

// ============================================================================
// FORM 2B: INPUT STL (REKLAMASI)
// ============================================================================

class _StlFormPage extends StatefulWidget {
  final NurseryMasterBundle masters;
  const _StlFormPage({required this.masters});

  @override
  State<_StlFormPage> createState() => _StlFormPageState();
}

class _StlFormPageState extends State<_StlFormPage> {
  NurseryIdName? _pit;
  String? _selectedArea;
  DateTime _waktu = DateTime.now();
  DateTime _bulanBa = DateTime.now();
  final _rencanaCtrl = TextEditingController();
  final _aktualCtrl = TextEditingController();
  String _mitraKerja = 'KPP';
  final _ketCtrl = TextEditingController();
  File? _fotoStl;
  String? _shapefilePath;
  String? _shapefileName;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _pit = widget.masters.pits.isNotEmpty ? widget.masters.pits.first : null;
    final areas = _areaOptions;
    _selectedArea = areas.isNotEmpty ? areas.first : null;
  }

  @override
  void dispose() {
    _rencanaCtrl.dispose();
    _aktualCtrl.dispose();
    _ketCtrl.dispose();
    super.dispose();
  }

  List<String> get _areaOptions {
    final locs = _pit == null
        ? widget.masters.locations
        : widget.masters.locations.where((l) => l.pitId == _pit!.id || l.kodePit == _pit!.kode).toList();
    final source = locs.isNotEmpty ? locs : widget.masters.locations;
    final seen = <String>{};
    final out = <String>[];
    for (final l in source) {
      if (l.area.isNotEmpty && seen.add(l.area)) out.add(l.area);
    }
    return out;
  }

  Future<void> _pickShapefile() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip', 'shp', 'rar', 'geojson', 'kml'],
    );
    if (res != null && res.files.single.path != null && mounted) {
      setState(() {
        _shapefilePath = res.files.single.path!;
        _shapefileName = res.files.single.name;
      });
    }
  }

  Future<void> _submit() async {
    final rencana = double.tryParse(_rencanaCtrl.text.replaceAll(',', '.')) ?? 0;
    final aktual = double.tryParse(_aktualCtrl.text.replaceAll(',', '.')) ?? 0;
    if ((_selectedArea ?? '').isEmpty || (rencana <= 0 && aktual <= 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih Area dan isi Luas Rencana / Luas Aktual (Ha)'), backgroundColor: Color(0xFFDC2626)),
      );
      return;
    }
    setState(() => _submitting = true);
    String? fotoUrl;
    String? shpUrl;
    if (_fotoStl != null) {
      fotoUrl = await NurseryService.uploadPhoto(_fotoStl!.path, folder: 'stl');
    }
    if (_shapefilePath != null) {
      shpUrl = await NurseryService.uploadFile(_shapefilePath!, folder: 'stl_shapefile');
    }

    int recId = 0;
    String docId = 'STL-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
    final bulanBaStr = DateFormat('MMMM yyyy').format(_bulanBa);
    try {
      final res = await NurseryService.submitStl({
        'pit': _pit?.nama ?? '',
        'area': _selectedArea ?? '',
        'waktu': DateFormat('yyyy-MM-dd HH:mm:ss').format(_waktu),
        'bulanBa': bulanBaStr,
        'luasRencanaHa': rencana,
        'luasAktualHa': aktual,
        'mitraKerja': _mitraKerja,
        'keterangan': _ketCtrl.text.trim(),
        'fotoUrl': fotoUrl,
        'shapefileUrl': shpUrl,
      });
      recId = (res['recordId'] as num?)?.toInt() ?? 0;
      docId = res['id']?.toString() ?? docId;
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), backgroundColor: const Color(0xFFDC2626)),
      );
      return;
    }

    if (!mounted) return;
    Navigator.of(context).pop(
      NurserySubmissionRecord(
        recordId: recId,
        id: docId,
        modul: 'STL',
        tanggal: DateFormat('dd MMM yyyy').format(_waktu),
        lokasi: '${_pit?.nama ?? ''} • ${_selectedArea ?? ''}',
        ringkasan: 'Bulan BA: $bulanBaStr • Rencana ${rencana.toStringAsFixed(2)} Ha / Aktual ${aktual.toStringAsFixed(2)} Ha',
        status: 'Pending Supt',
        pelaksana: _mitraKerja,
        spvNik: _kSuptMain.nik,
        spvNama: _kSuptMain.nama,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final areas = _areaOptions;
    const purple = Color(0xFF7C3AED);

    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: _kNavy,
        title: const Text('Input STL', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _premiumFormCard(
            step: 'A',
            title: 'Data Serah Terima Lahan (STL)',
            accent: purple,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<NurseryIdName>(
                  initialValue: _pit,
                  decoration: _sharedInputDeco('Pit'),
                  items: widget.masters.pits.map((p) => DropdownMenuItem(value: p, child: Text(p.nama))).toList(),
                  onChanged: (v) => setState(() {
                    _pit = v;
                    final next = _areaOptions;
                    _selectedArea = next.isNotEmpty ? next.first : null;
                  }),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: areas.contains(_selectedArea) ? _selectedArea : (areas.isNotEmpty ? areas.first : null),
                  isExpanded: true,
                  decoration: _sharedInputDeco('Area'),
                  items: areas.map((a) => DropdownMenuItem(value: a, child: Text(a, overflow: TextOverflow.ellipsis))).toList(),
                  onChanged: (v) => setState(() => _selectedArea = v),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: _dateSelector('Waktu', _waktu, (d) => setState(() => _waktu = d), context)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InkWell(
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _bulanBa,
                            firstDate: DateTime(2023),
                            lastDate: DateTime(2032),
                          );
                          if (picked != null) setState(() => _bulanBa = picked);
                        },
                        child: InputDecorator(
                          decoration: _sharedInputDeco('Bulan BA'),
                          child: Text(DateFormat('MMM yyyy').format(_bulanBa), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _rencanaCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: _sharedInputDeco('Luas Rencana (Ha)', hint: '0.00'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _aktualCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: _sharedInputDeco('Luas Aktual (Ha)', hint: '0.00'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _mitraKerja,
                  decoration: _sharedInputDeco('Kontraktor Pelaksana (Mitra Kerja)'),
                  items: const [
                    DropdownMenuItem(value: 'KPP', child: Text('KPP')),
                    DropdownMenuItem(value: 'Unggul Dinamika Utama', child: Text('Unggul Dinamika Utama')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _mitraKerja = v);
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(controller: _ketCtrl, maxLines: 2, decoration: _sharedInputDeco('Keterangan / Catatan')),
                const SizedBox(height: 12),
                const Text('Foto / Dokumentasi (Input Form STL)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _kNavy)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 78);
                          if (picked != null && mounted) setState(() => _fotoStl = File(picked.path));
                        },
                        icon: const Icon(Icons.camera_alt_outlined, size: 17),
                        label: const Text('Kamera', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 78);
                          if (picked != null && mounted) setState(() => _fotoStl = File(picked.path));
                        },
                        icon: const Icon(Icons.photo_library_outlined, size: 17),
                        label: const Text('Galeri', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),
                if (_fotoStl != null) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.file(_fotoStl!, height: 110, width: double.infinity, fit: BoxFit.cover),
                  ),
                ],
                const SizedBox(height: 12),
                const Text('Shapefile (Input Shapefile STL Final)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _kNavy)),
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  onPressed: _pickShapefile,
                  icon: const Icon(Icons.upload_file_rounded, size: 18, color: purple),
                  label: Text(
                    _shapefileName ?? 'Pilih File Shapefile (.zip / .shp / .kml)',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _kNavy),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _buildThreeTierApprovalCard(
            useBackupSpv: false,
            onToggleBackupSpv: (_) {},
            isStl: true,
            stepLabel: 'B',
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _submitting ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: purple,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: _submitting
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.send_rounded, size: 18),
            label: Text(_submitting ? 'Mengirim...' : 'Ajukan STL ke Supt', style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}
// ============================================================================

class _PermintaanBibitFormPage extends StatefulWidget {
  final NurseryMasterBundle masters;
  final List<NurseryCompanyOption> companies;
  const _PermintaanBibitFormPage({required this.masters, required this.companies});

  @override
  State<_PermintaanBibitFormPage> createState() => _PermintaanBibitFormPageState();
}

class _PermintaanBibitFormPageState extends State<_PermintaanBibitFormPage> {
  final _nameCtrl = TextEditingController();
  final _companyCtrl = TextEditingController();
  final _jabatanCtrl = TextEditingController();
  final _locCtrl = TextEditingController();
  final _luasCtrl = TextEditingController();
  final _coordCtrl = TextEditingController();
  String _pemohonNik = '';
  NurseryEmployeeOption? _spvEnv;
  String _program = 'Penghijauan Area Kantor / Camp';
  DateTime _pickupDate = DateTime.now().add(const Duration(days: 3));
  final List<_DynamicAssetRow> _rows = [];
  bool _submitting = false;
  List<Map<String, String>> _locationHistory = [];
  static const String _locHistoryKey = 'nursery_planting_location_history_v1';

  @override
  void initState() {
    super.initState();
    final prof = PreferenceService.getProfile();
    if (prof != null) {
      _pemohonNik = prof.noNik ?? '';
      _nameCtrl.text = prof.namaLengkap ?? '';
      _companyCtrl.text = prof.company ?? '';
      _jabatanCtrl.text = prof.jabatan ?? prof.posisi ?? '-';
    }
    if (widget.masters.species.isNotEmpty) {
      _rows.add(_DynamicAssetRow(isMaterial: false, species: widget.masters.species.first));
    }
    _loadLocationHistory();
  }

  Future<void> _loadLocationHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_locHistoryKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          if (!mounted) return;
          setState(() {
            _locationHistory = decoded
                .whereType<Map>()
                .map((e) => {
                      'lokasi': e['lokasi']?.toString() ?? '',
                      'luas': e['luas']?.toString() ?? '',
                      'koordinat': e['koordinat']?.toString() ?? '',
                    })
                .where((e) => (e['lokasi'] ?? '').isNotEmpty)
                .toList();
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _saveLocationToHistory(String lokasi, String luas, String koordinat) async {
    try {
      final cleanLoc = lokasi.trim();
      if (cleanLoc.isEmpty) return;
      final updated = <Map<String, String>>[
        {'lokasi': cleanLoc, 'luas': luas.trim(), 'koordinat': koordinat.trim()},
        ..._locationHistory.where((e) => (e['lokasi'] ?? '').toLowerCase() != cleanLoc.toLowerCase()),
      ].take(20).toList();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_locHistoryKey, jsonEncode(updated));
    } catch (_) {}
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _companyCtrl.dispose();
    _jabatanCtrl.dispose();
    _locCtrl.dispose();
    _luasCtrl.dispose();
    _coordCtrl.dispose();
    for (final r in _rows) {
      r.qtyCtrl.dispose();
    }
    super.dispose();
  }

  Future<void> _fillGps() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
      final pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
      setState(() => _coordCtrl.text = '${pos.latitude.toStringAsFixed(6)}, ${pos.longitude.toStringAsFixed(6)}');
    } catch (_) {}
  }

  Future<void> _submit() async {
    if (_nameCtrl.text.trim().isEmpty || _locCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nama pemohon dan rencana lokasi wajib diisi'), backgroundColor: Color(0xFFDC2626)),
      );
      return;
    }
    if (_spvEnv == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih SPV Environmental (PT Indexim Coalindo) untuk approval'), backgroundColor: Color(0xFFDC2626)),
      );
      return;
    }
    final details = _rows
        .where((r) => (double.tryParse(r.qtyCtrl.text) ?? 0) > 0)
        .map((r) => {
              'jenisAset': r.isMaterial ? 'Pupuk & Kompos' : 'Bibit ${r.species?.kategori ?? "Pionir"}',
              'spesiesId': r.isMaterial ? null : r.species?.spesiesId,
              'materialId': r.isMaterial ? r.material?.materialId : null,
              'jumlahDiminta': double.tryParse(r.qtyCtrl.text) ?? 0,
              'satuan': r.isMaterial ? (r.material?.satuan ?? 'Kg') : (r.species?.satuan ?? 'Batang'),
            })
        .toList();

    if (details.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Isi minimal 1 item permintaan bibit atau material'), backgroundColor: Color(0xFFDC2626)),
      );
      return;
    }

    setState(() => _submitting = true);
    int recId = 0;
    String docId = 'REQ-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
    try {
      final res = await NurseryService.submitPermintaanBibit({
        'namaPemohon': _nameCtrl.text.trim(),
        'pemohonNik': _pemohonNik,
        'perusahaanInstansi': _companyCtrl.text.trim(),
        'kategoriProgram': _program,
        'rencanaLokasi': _locCtrl.text.trim(),
        'estimasiLuasHa': double.tryParse(_luasCtrl.text.replaceAll(',', '.')) ?? 0,
        'titikKoordinat': _coordCtrl.text.trim(),
        'tanggalRencanaAmbil': DateFormat('yyyy-MM-dd').format(_pickupDate),
        'spvNik': _spvEnv!.nik,
        'spvNama': _spvEnv!.nama,
        'details': details,
      });
      await _saveLocationToHistory(_locCtrl.text.trim(), _luasCtrl.text.trim(), _coordCtrl.text.trim());
      recId = (res['recordId'] as num?)?.toInt() ?? 0;
      docId = res['id']?.toString() ?? docId;
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), backgroundColor: const Color(0xFFDC2626)),
      );
      return;
    }

    if (!mounted) return;
    Navigator.of(context).pop(
      NurserySubmissionRecord(
        recordId: recId,
        id: docId,
        modul: 'Permintaan Bibit',
        tanggal: DateFormat('dd MMM yyyy').format(DateTime.now()),
        lokasi: _locCtrl.text.trim(),
        ringkasan: '${_nameCtrl.text.trim()} • ${details.length} item ($_program)',
        status: 'Pending SPV',
        pelaksana: _companyCtrl.text.trim().isNotEmpty ? _companyCtrl.text.trim() : 'Internal',
        spvNik: _spvEnv!.nik,
        spvNama: _spvEnv!.nama,
        createdByNik: _pemohonNik,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: _kNavy,
        title: const Text('Permintaan Bibit & Material', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _premiumFormCard(
            step: 'A',
            title: 'Identitas Pemohon',
            accent: _kAmber,
            child: Container(
              padding: const EdgeInsets.all(14),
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
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: _kNavy,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.person_rounded, color: Colors.white, size: 21),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _nameCtrl.text.isNotEmpty ? _nameCtrl.text : '-',
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _kNavy),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'NIK ${_pemohonNik.isNotEmpty ? _pemohonNik : '-'}',
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: _kEmerald.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.lock_outline_rounded, size: 11, color: _kEmerald),
                            SizedBox(width: 4),
                            Text('Akun Login', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: _kEmerald)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1, color: Color(0xFFE2E8F0)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Perusahaan', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Color(0xFF94A3B8))),
                            const SizedBox(height: 2),
                            Text(
                              _companyCtrl.text.isNotEmpty ? _companyCtrl.text : '-',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _kNavy),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Jabatan', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Color(0xFF94A3B8))),
                            const SizedBox(height: 2),
                            Text(
                              _jabatanCtrl.text.isNotEmpty ? _jabatanCtrl.text : '-',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _kNavy),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _premiumFormCard(
            step: 'B',
            title: 'Lokasi & Program Penanaman',
            accent: _kSky,
            child: Column(
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _program,
                  decoration: _sharedInputDeco('Kategori Program'),
                  items: const ['Penghijauan Area Kantor / Camp', 'CSR / Penghijauan Desa', 'Rehabilitasi Fasilitas Tambang']
                      .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                      .toList(),
                  onChanged: (v) => setState(() => _program = v ?? _program),
                ),
                const SizedBox(height: 10),
                Autocomplete<Map<String, String>>(
                  optionsBuilder: (TextEditingValue textEditingValue) {
                    final q = textEditingValue.text.trim().toLowerCase();
                    if (_locationHistory.isEmpty) return const Iterable<Map<String, String>>.empty();
                    if (q.isEmpty) return _locationHistory;
                    return _locationHistory.where(
                      (item) => (item['lokasi'] ?? '').toLowerCase().contains(q),
                    );
                  },
                  displayStringForOption: (opt) => opt['lokasi'] ?? '',
                  onSelected: (opt) {
                    setState(() {
                      _locCtrl.text = opt['lokasi'] ?? '';
                      if ((opt['luas'] ?? '').isNotEmpty) _luasCtrl.text = opt['luas']!;
                      if ((opt['koordinat'] ?? '').isNotEmpty) _coordCtrl.text = opt['koordinat']!;
                    });
                  },
                  fieldViewBuilder: (context, fieldCtrl, focusNode, onFieldSubmitted) {
                    if (fieldCtrl.text != _locCtrl.text && _locCtrl.text.isNotEmpty && fieldCtrl.text.isEmpty) {
                      fieldCtrl.text = _locCtrl.text;
                    }
                    return TextFormField(
                      controller: fieldCtrl,
                      focusNode: focusNode,
                      onChanged: (v) => _locCtrl.text = v,
                      decoration: _sharedInputDeco('Rencana Lokasi Penanaman *').copyWith(
                        hintText: _locationHistory.isNotEmpty
                            ? 'Ketik atau pilih dari riwayat lokasi...'
                            : 'Contoh: Area Mess GPE / Pit West KM 14',
                        suffixIcon: _locationHistory.isNotEmpty
                            ? const Icon(Icons.history_rounded, color: _kSky, size: 19)
                            : null,
                      ),
                    );
                  },
                  optionsViewBuilder: (context, onSelected, options) {
                    return Align(
                      alignment: Alignment.topLeft,
                      child: Material(
                        elevation: 6,
                        borderRadius: BorderRadius.circular(14),
                        color: Colors.white,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 200, maxWidth: 340),
                          child: ListView.separated(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            shrinkWrap: true,
                            itemCount: options.length,
                            separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFF1F5F9)),
                            itemBuilder: (context, index) {
                              final opt = options.elementAt(index);
                              final sub = [
                                if ((opt['luas'] ?? '').isNotEmpty) '${opt['luas']} Ha',
                                if ((opt['koordinat'] ?? '').isNotEmpty) opt['koordinat']!,
                              ].join(' • ');
                              return ListTile(
                                dense: true,
                                leading: const Icon(Icons.place_rounded, size: 18, color: _kSky),
                                title: Text(opt['lokasi'] ?? '',
                                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _kNavy)),
                                subtitle: sub.isNotEmpty
                                    ? Text(sub, style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)))
                                    : null,
                                onTap: () => onSelected(opt),
                              );
                            },
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _luasCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: _sharedInputDeco('Luas (Ha)'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: TextFormField(
                        controller: _coordCtrl,
                        decoration: _sharedInputDeco('Koordinat').copyWith(
                          suffixIcon: IconButton(
                            icon: const Icon(Icons.my_location_rounded, color: _kEmerald, size: 18),
                            onPressed: _fillGps,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _dateSelector('Tanggal Rencana Pengambilan', _pickupDate, (d) => setState(() => _pickupDate = d), context),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _premiumFormCard(
            step: 'C',
            title: 'Rincian Permintaan Bibit / Material',
            accent: _kEmerald,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ..._rows.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final row = entry.value;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            ChoiceChip(
                              label: const Text('Bibit'),
                              selected: !row.isMaterial,
                              selectedColor: _kEmerald,
                              labelStyle: TextStyle(fontSize: 11, color: !row.isMaterial ? Colors.white : _kNavy),
                              onSelected: (_) => setState(() {
                                row.isMaterial = false;
                                row.species ??= widget.masters.species.first;
                              }),
                            ),
                            const SizedBox(width: 6),
                            ChoiceChip(
                              label: const Text('Pupuk / Material'),
                              selected: row.isMaterial,
                              selectedColor: _kSky,
                              labelStyle: TextStyle(fontSize: 11, color: row.isMaterial ? Colors.white : _kNavy),
                              onSelected: (_) => setState(() {
                                row.isMaterial = true;
                                row.material ??= widget.masters.materials.first;
                              }),
                            ),
                            const Spacer(),
                            if (_rows.length > 1)
                              IconButton(
                                icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFEF4444), size: 20),
                                onPressed: () => setState(() {
                                  row.qtyCtrl.dispose();
                                  _rows.removeAt(idx);
                                }),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: row.isMaterial
                                  ? DropdownButtonFormField<NurseryMaterialMaster>(
                                      initialValue: row.material ?? widget.masters.materials.first,
                                      isExpanded: true,
                                      decoration: _sharedInputDeco('Nama Material'),
                                      items: widget.masters.materials.map((m) => DropdownMenuItem(value: m, child: Text(m.namaMaterial))).toList(),
                                      onChanged: (v) => setState(() => row.material = v),
                                    )
                                  : DropdownButtonFormField<NurserySpeciesMaster>(
                                      initialValue: row.species ?? widget.masters.species.first,
                                      isExpanded: true,
                                      decoration: _sharedInputDeco('Nama Spesies'),
                                      items: widget.masters.species.map((s) => DropdownMenuItem(value: s, child: Text(s.namaSpesies))).toList(),
                                      onChanged: (v) => setState(() => row.species = v),
                                    ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
                              child: TextFormField(
                                controller: row.qtyCtrl,
                                keyboardType: TextInputType.number,
                                decoration: _sharedInputDeco('Jumlah', hint: row.isMaterial ? (row.material?.satuan ?? 'Kg') : 'Btg'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
                TextButton.icon(
                  onPressed: () => setState(() => _rows.add(_DynamicAssetRow(isMaterial: false, species: widget.masters.species.first))),
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 18, color: _kEmerald),
                  label: const Text('Tambah Item Permintaan', style: TextStyle(color: _kEmerald, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _premiumFormCard(
            step: 'D',
            title: 'Atasan / Penyetuju (Approval)',
            accent: _kAmber,
            child: _pickerField(
              label: 'Pilih Atasan / Penyetuju untuk Notifikasi & Approval *',
              value: _spvEnv != null ? '${_spvEnv!.nama} (${_spvEnv!.nik})' : 'Ketuk untuk pilih Atasan / Penyetuju...',
              isPlaceholder: _spvEnv == null,
              icon: Icons.verified_user_rounded,
              onTap: () async {
                final res = await _showEmployeeSearchSheet(
                  context,
                  title: 'Pilih Atasan / Penyetuju',
                  subtitleFilterInfo: 'Atasan / SPV Nursery yang akan menyetujui permintaan',
                  envOnly: false,
                );
                if (res != null) setState(() => _spvEnv = res);
              },
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _submitting ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: _kAmber,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(Icons.send_rounded, size: 18),
            label: const Text('Ajukan Permintaan', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}

// ============================================================================
// UI HELPERS
// ============================================================================

Widget _premiumFormCard({
  required String step,
  required String title,
  required Color accent,
  required Widget child,
}) {
  return Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFE2E8F0)),
      boxShadow: const [BoxShadow(color: Color(0x07000000), blurRadius: 10, offset: Offset(0, 3))],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(step, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: accent)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: _kNavy)),
            ),
          ],
        ),
        const Divider(height: 18),
        child,
      ],
    ),
  );
}

Widget _pickerField({
  required String label,
  required String value,
  required IconData icon,
  required VoidCallback onTap,
  bool isPlaceholder = false,
}) {
  return InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(10),
    child: InputDecorator(
      decoration: _sharedInputDeco(label),
      child: Row(
        children: [
          Icon(icon, size: 18, color: _kEmerald),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isPlaceholder ? FontWeight.w500 : FontWeight.w700,
                color: isPlaceholder ? const Color(0xFF94A3B8) : _kNavy,
              ),
            ),
          ),
          const Icon(Icons.search_rounded, size: 18, color: Color(0xFF64748B)),
        ],
      ),
    ),
  );
}

Widget _dateSelector(String label, DateTime current, ValueChanged<DateTime> onPicked, BuildContext context) {
  return InkWell(
    onTap: () async {
      final res = await showDatePicker(
        context: context,
        initialDate: current,
        firstDate: DateTime(2024),
        lastDate: DateTime(2030),
      );
      if (res != null) onPicked(res);
    },
    borderRadius: BorderRadius.circular(10),
    child: InputDecorator(
      decoration: _sharedInputDeco(label),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(DateFormat('dd MMM yyyy').format(current), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const Icon(Icons.calendar_today_rounded, size: 16, color: _kEmerald),
        ],
      ),
    ),
  );
}

InputDecoration _sharedInputDeco(String label, {String? hint}) {
  return InputDecoration(
    labelText: label,
    hintText: hint,
    labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
    filled: true,
    fillColor: const Color(0xFFF8FAFC),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _kEmerald, width: 1.5)),
  );
}

class _DynamicAssetRow {
  bool isMaterial;
  NurserySpeciesMaster? species;
  NurseryMaterialMaster? material;
  final TextEditingController qtyCtrl = TextEditingController();

  _DynamicAssetRow({required this.isMaterial, this.species});
}

enum _TimelineState { done, active, pending, error, cancelled }
