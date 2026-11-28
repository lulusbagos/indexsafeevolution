import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/one_ev_service.dart';
import '../../services/preference.dart';

class OneClinicHistoryPage extends StatefulWidget {
  final int initialTab; // 0: Semua Kunjungan, 1: Surat Izin, 2: Resep Obat, 3: Rekam Medis (ERM)
  final String? nik;
  final String? nama;

  const OneClinicHistoryPage({
    super.key,
    this.initialTab = 0,
    this.nik,
    this.nama,
  });

  @override
  State<OneClinicHistoryPage> createState() => _OneClinicHistoryPageState();
}

class _OneClinicHistoryPageState extends State<OneClinicHistoryPage> {
  final OneEvService _oneEvService = OneEvService.instance;
  bool _isLoading = true;
  String _errorMessage = '';

  String _namaPasien = '';
  String _nikPasien = '';
  String _perusahaan = '';
  String _departemen = '';
  String _ermNumber = '';
  String _golDarah = '';
  String _alergiObat = '';
  String _riwayatAlergi = '';
  int _totalVisits = 0;

  List<Map<String, dynamic>> _allVisits = [];
  List<Map<String, dynamic>> _filteredVisits = [];
  late int _activeTab; // 0: Semua, 1: Surat Izin, 2: Resep Obat, 3: Fit to Work

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab.clamp(0, 3);
    final prof = PreferenceService.getProfile();
    _namaPasien = widget.nama ?? prof?.namaLengkap ?? 'Karyawan';
    _nikPasien = widget.nik ?? prof?.noNik ?? '24051940986';
    _perusahaan = prof?.company ?? 'PT INDEXIM COALINDO';
    _departemen = prof?.depart ?? 'Mining Operation';
    _loadClinicData();
  }

  Future<void> _loadClinicData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    try {
      final res = await _oneEvService.fetchClinicHistory(nik: _nikPasien);
      if (mounted) {
        if (res['has_history'] == true || (res['visits'] as List?)?.isNotEmpty == true) {
          final listRaw = (res['visits'] as List<dynamic>? ?? []);
          _allVisits = listRaw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
          _totalVisits = res['total_visits'] ?? _allVisits.length;
          _ermNumber = res['no_rekam_medis'] ?? '';
          _golDarah = res['golongan_darah'] ?? '';
          _alergiObat = res['alergi_obat_nama'] ?? '';
          _riwayatAlergi = res['riwayat_alergi'] ?? '';
          _applyTabFilter();
        } else {
          _allVisits = [];
          _filteredVisits = [];
          _errorMessage = res['message'] ?? 'Belum ada riwayat pemeriksaan klinik untuk NIK ini.';
        }
      }
    } catch (e) {
      if (mounted) {
        _errorMessage = 'Gagal memuat rekam medis klinik: $e';
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _applyTabFilter() {
    setState(() {
      if (_activeTab == 0) {
        // Semua Kunjungan
        _filteredVisits = List.from(_allVisits);
      } else if (_activeTab == 1) {
        // Surat Izin Medis (Hanya jika status REST / SKIS / Rujukan Medis)
        _filteredVisits = _allVisits.where((v) {
          final status = (v['status_pasien'] ?? '').toString().toUpperCase();
          final isRest = (status == 'REST' || status == 'ISTIRAHAT' || v['is_surat_istirahat'] == true) && status != 'FIT';
          return isRest || status == 'RUJUK';
        }).toList();
      } else if (_activeTab == 2) {
        // Resep & Farmasi Obat
        _filteredVisits = _allVisits.where((v) {
          final meds = v['prescriptions'] as List?;
          final ringkasan = (v['resep_obat_ringkasan'] ?? '').toString().trim();
          return (meds != null && meds.isNotEmpty) || (ringkasan.isNotEmpty && ringkasan != '-');
        }).toList();
      } else {
        // Fit to Work
        _filteredVisits = _allVisits.where((v) {
          final status = (v['status_pasien'] ?? '').toString().toUpperCase();
          return status == 'FIT';
        }).toList();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    const bgGradient = LinearGradient(
      colors: [Color(0xFF071E3D), Color(0xFF0C3852), Color(0xFF0F766E)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.transparent,
        flexibleSpace: Container(decoration: const BoxDecoration(gradient: bgGradient)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'OneClinic Rekam Medis',
              style: TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w800),
            ),
            Text(
              'Kunjungan Klinik, Resep Obat & Surat Izin Sakit',
              style: TextStyle(color: Color(0xFF99F6E4), fontSize: 11, fontWeight: FontWeight.w500),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            tooltip: 'Segarkan Data',
            onPressed: _loadClinicData,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(color: Color(0xFF0F766E)),
                  SizedBox(height: 14),
                  Text('Menghubungkan ke OneClinic Database...', style: TextStyle(color: Color(0xFF64748B), fontSize: 13)),
                ],
              ),
            )
          : RefreshIndicator(
              onRefresh: _loadClinicData,
              color: const Color(0xFF0F766E),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  // 1. Electronic Medical Record (ERM) Hero Header Card
                  _buildErmHeroCard(),

                  const SizedBox(height: 14),

                  // 2. Alert Alergi Obat (Jika Ada)
                  if (_alergiObat.isNotEmpty || _riwayatAlergi.isNotEmpty)
                    _buildAllergyAlertBanner(),

                  // 3. Tab Filter Interaktif
                  _buildTabBarFilter(),

                  const SizedBox(height: 16),

                  // 4. Daftar Kunjungan / Status Kosong
                  if (_errorMessage.isNotEmpty && _filteredVisits.isEmpty)
                    _buildEmptyState(_errorMessage)
                  else if (_filteredVisits.isEmpty)
                    _buildEmptyState('Tidak ada data kunjungan pada kategori filter ini.')
                  else
                    ..._filteredVisits.map((visit) => _buildVisitCard(visit)),
                ],
              ),
            ),
    );
  }

  // =========================================================================
  // 1. ELECTRONIC MEDICAL RECORD (ERM) HERO CARD
  // =========================================================================
  Widget _buildErmHeroCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF071E3D), Color(0xFF0E4A5E), Color(0xFF0F766E)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF071E3D).withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.15),
                  border: Border.all(color: const Color(0xFF2DD4BF), width: 2),
                ),
                child: const Icon(Icons.health_and_safety_rounded, color: Color(0xFF2DD4BF), size: 30),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            _namaPasien,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.2,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'TERVERIFIKASI',
                            style: TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.w900),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'NIK: $_nikPasien • $_perusahaan',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.8),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'NO. REKAM MEDIS (ERM)',
                      style: TextStyle(
                        color: const Color(0xFF99F6E4).withValues(alpha: 0.9),
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _ermNumber.isNotEmpty ? _ermNumber : 'RM-PENDING',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
                InkWell(
                  onTap: () {
                    if (_ermNumber.isNotEmpty) {
                      Clipboard.setData(ClipboardData(text: _ermNumber));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Nomor Rekam Medis berhasil disalin'),
                          duration: Duration(seconds: 2),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF14B8A6),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.copy_rounded, color: Colors.white, size: 14),
                        SizedBox(width: 4),
                        Text('Salin', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _buildHeroMiniBadge(Icons.event_repeat_rounded, '$_totalVisits Kunjungan Tercatat'),
              const SizedBox(width: 8),
              if (_golDarah.isNotEmpty) ...[
                _buildHeroMiniBadge(Icons.bloodtype_rounded, 'Gol. Darah: $_golDarah'),
                const SizedBox(width: 8),
              ],
              _buildHeroMiniBadge(Icons.security_rounded, 'OneClinic Live'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroMiniBadge(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: const Color(0xFF5EEAD4), size: 12),
          const SizedBox(width: 5),
          Text(
            text,
            style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // 2. ALLERGY ALERT BANNER
  // =========================================================================
  Widget _buildAllergyAlertBanner() {
    final allergy = _alergiObat.isNotEmpty ? _alergiObat : _riwayatAlergi;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFCA5A5)),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626), size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'PERINGATAN ALERGI MEDIS PASIEN',
                  style: TextStyle(color: Color(0xFF991B1B), fontSize: 10.5, fontWeight: FontWeight.w900),
                ),
                Text(
                  allergy,
                  style: const TextStyle(color: Color(0xFF7F1D1D), fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // 3. TAB BAR FILTER
  // =========================================================================
  Widget _buildTabBarFilter() {
    final restCount = _allVisits.where((v) {
      final s = (v['status_pasien'] ?? '').toString().toUpperCase();
      return (s == 'REST' || s == 'ISTIRAHAT' || v['is_surat_istirahat'] == true) && s != 'FIT';
    }).length;

    final medCount = _allVisits.where((v) {
      final m = v['prescriptions'] as List?;
      final r = (v['resep_obat_ringkasan'] ?? '').toString().trim();
      return (m != null && m.isNotEmpty) || (r.isNotEmpty && r != '-');
    }).length;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _buildFilterChip(0, 'Semua Kunjungan (${_allVisits.length})', Icons.calendar_month_rounded),
          const SizedBox(width: 8),
          _buildFilterChip(1, 'Surat Izin / SKIS ($restCount)', Icons.description_rounded),
          const SizedBox(width: 8),
          _buildFilterChip(2, 'Resep Obat ($medCount)', Icons.medication_rounded),
          const SizedBox(width: 8),
          _buildFilterChip(3, 'Fit to Work', Icons.check_circle_rounded),
        ],
      ),
    );
  }

  Widget _buildFilterChip(int index, String label, IconData icon) {
    final active = _activeTab == index;
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        _activeTab = index;
        _applyTabFilter();
      },
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF0F766E) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? const Color(0xFF0F766E) : const Color(0xFFE2E8F0),
            width: 1.5,
          ),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: const Color(0xFF0F766E).withValues(alpha: 0.3),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: active ? Colors.white : const Color(0xFF64748B)),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.white : const Color(0xFF334155),
                fontSize: 12,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // 4. VISIT TIMELINE CARD
  // =========================================================================
  Widget _buildVisitCard(Map<String, dynamic> v) {
    final tglStr = v['tanggal_kunjungan_formatted'] ?? v['tanggal_kunjungan_short'] ?? '-';
    final dokter = v['nama_tenaga_medis'] ?? 'dr. ADANG KURNIA MULYANA';
    final diagnosa = v['diagnosa'] ?? '-';
    final icd = v['kode_icd10'] ?? '';
    final keluhan = v['keluhan_utama'] ?? '-';
    final tindakan = v['tindakan'] ?? '-';
    final tensi = v['tensi_darah'] ?? '-';
    final nadi = v['nadi'] != null ? '${v['nadi']} bpm' : null;
    final suhu = v['suhu'] != null ? '${v['suhu']} °C' : null;
    final spo2 = v['spo2'] != null ? '${v['spo2']} %' : null;

    final status = (v['status_pasien'] ?? 'FIT').toString().toUpperCase();
    final isRest = (status == 'REST' || status == 'ISTIRAHAT' || v['is_surat_istirahat'] == true) && status != 'FIT';
    final durasi = isRest ? ((v['durasi_istirahat_hari'] as num?)?.toInt() ?? 1) : 0;

    final prescriptions = (v['prescriptions'] as List<dynamic>? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final resepRingkas = (v['resep_obat_ringkasan'] ?? '').toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isRest ? const Color(0xFFFECDD3) : const Color(0xFFE2E8F0),
          width: isRest ? 1.5 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.05),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Card: Tanggal, Status Pill & Durasi
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: isRest ? const Color(0xFFFFF1F2) : const Color(0xFFF8FAFC),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(19),
                topRight: Radius.circular(19),
              ),
              border: Border(
                bottom: BorderSide(
                  color: isRest ? const Color(0xFFFFE4E6) : const Color(0xFFEDF2F7),
                ),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(Icons.calendar_today_rounded, size: 14, color: isRest ? const Color(0xFFE11D48) : const Color(0xFF0F766E)),
                    const SizedBox(width: 6),
                    Text(
                      tglStr,
                      style: TextStyle(
                        color: isRest ? const Color(0xFF9F1239) : const Color(0xFF0F172A),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                _buildStatusPill(status, isRest, durasi),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Dokter & Tenaga Medis
                Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F766E).withValues(alpha: 0.1),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.medical_services_rounded, color: Color(0xFF0F766E), size: 18),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            dokter,
                            style: const TextStyle(
                              color: Color(0xFF0F172A),
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Text(
                            'Dokter Pemeriksa • Klinik Pratama PT Indexim Coalindo',
                            style: TextStyle(color: Color(0xFF64748B), fontSize: 10.5),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 14),

                // Diagnosa Utama & ICD-10
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'DIAGNOSA KLINIS',
                            style: TextStyle(
                              color: Color(0xFF475569),
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.5,
                            ),
                          ),
                          if (icd.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0F766E),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'ICD-10: $icd',
                                style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w800),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        diagnosa,
                        style: const TextStyle(
                          color: Color(0xFF0F172A),
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (keluhan.isNotEmpty && keluhan != '-') ...[
                        const SizedBox(height: 6),
                        Text(
                          'Keluhan: $keluhan',
                          style: const TextStyle(color: Color(0xFF475569), fontSize: 12, fontStyle: FontStyle.italic),
                        ),
                      ],
                      if (tindakan.isNotEmpty && tindakan != '-') ...[
                        const SizedBox(height: 4),
                        Text(
                          'Tindakan: $tindakan',
                          style: const TextStyle(color: Color(0xFF0F766E), fontSize: 11.5, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                // Tanda-Tanda Vital Strip
                _buildVitalSignsStrip(tensi, nadi, suhu, spo2),

                // Resep & Aturan Minum Obat
                if (prescriptions.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _buildPrescriptionsSection(prescriptions),
                ] else if (resepRingkas.isNotEmpty && resepRingkas != '-') ...[
                  const SizedBox(height: 14),
                  _buildPrescriptionSummarySection(resepRingkas),
                ],

                const SizedBox(height: 14),

                // Action: Lihat Surat Izin Sakit / Surat Keterangan Medis
                _buildSuratButton(v),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusPill(String status, bool isRest, int durasi) {
    if (isRest) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFE11D48),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFE11D48).withValues(alpha: 0.3),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Text(
          durasi > 0 ? 'ISTIRAHAT $durasi HARI' : 'ISTIRAHAT SAKIT (REST)',
          style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w900),
        ),
      );
    } else if (status == 'RUJUK') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFD97706),
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Text(
          'RUJUKAN RS',
          style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w900),
        ),
      );
    } else {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF059669),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF059669).withValues(alpha: 0.28),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle_rounded, color: Colors.white, size: 12),
            SizedBox(width: 4),
            Text(
              'FIT TO WORK',
              style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w900),
            ),
          ],
        ),
      );
    }
  }

  Widget _buildVitalSignsStrip(String tensi, String? nadi, String? suhu, String? spo2) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildVitalItem(Icons.speed_rounded, 'Tensi', tensi, const Color(0xFFE11D48)),
          if (nadi != null) _buildVitalItem(Icons.favorite_rounded, 'Nadi', nadi, const Color(0xFFF59E0B)),
          if (suhu != null) _buildVitalItem(Icons.thermostat_rounded, 'Suhu', suhu, const Color(0xFF0284C7)),
          if (spo2 != null) _buildVitalItem(Icons.air_rounded, 'SpO2', spo2, const Color(0xFF10B981)),
        ],
      ),
    );
  }

  Widget _buildVitalItem(IconData icon, String label, String value, Color color) {
    return Column(
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
            Text(label, style: const TextStyle(color: Color(0xFF64748B), fontSize: 10, fontWeight: FontWeight.w600)),
          ],
        ),
        const SizedBox(height: 2),
        Text(value, style: const TextStyle(color: Color(0xFF0F172A), fontSize: 11.5, fontWeight: FontWeight.w800)),
      ],
    );
  }

  // =========================================================================
  // SMART PRESCRIPTIONS & INTAKE TIME
  // =========================================================================
  Widget _buildPrescriptionsSection(List<Map<String, dynamic>> meds) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.medication_liquid_rounded, size: 16, color: Color(0xFF0F766E)),
              SizedBox(width: 6),
              Text(
                'RESEP OBAT & ATURAN MINUM',
                style: TextStyle(
                  color: Color(0xFF0F766E),
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...meds.map((m) {
            final nama = m['nama_obat'] ?? '-';
            final jml = m['jumlah'] != null ? '${m['jumlah']} ${m['satuan'] ?? 'Tablet'}' : '';
            final aturan = m['aturan_pakai'] ?? 'Sesuai petunjuk dokter';
            final smartTag = _resolveSmartIntakeTag(aturan);

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFEDF2F7)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F766E).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.medication_rounded, size: 18, color: Color(0xFF0F766E)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                nama,
                                style: const TextStyle(
                                  color: Color(0xFF0F172A),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if (jml.isNotEmpty)
                              Text(
                                jml,
                                style: const TextStyle(
                                  color: Color(0xFF475569),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE0F2FE),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                aturan,
                                style: const TextStyle(
                                  color: Color(0xFF0369A1),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if (smartTag != null) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  smartTag,
                                  style: const TextStyle(
                                    color: Color(0xFFB45309),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ],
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

  Widget _buildPrescriptionSummarySection(String summary) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.medication_rounded, size: 16, color: Color(0xFF0F766E)),
              SizedBox(width: 6),
              Text(
                'RINGKASAN RESEP OBAT',
                style: TextStyle(
                  color: Color(0xFF0F766E),
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            summary,
            style: const TextStyle(color: Color(0xFF334155), fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  String? _resolveSmartIntakeTag(String aturan) {
    final lower = aturan.toLowerCase();
    if (lower.contains('malam')) return '🌙 Malam Hari';
    if (lower.contains('pagi')) return '☀️ Pagi Hari';
    if (lower.contains('siang')) return '🌤️ Siang Hari';
    if (lower.contains('sebelum')) return '⏳ Sebelum Makan';
    if (lower.contains('sesudah')) return '🍽️ Sesudah Makan';
    return null;
  }

  // =========================================================================
  // SURAT ACTION BUTTON & DIGITAL LETTER VIEWER
  // =========================================================================
  Widget _buildSuratButton(Map<String, dynamic> v) {
    final status = (v['status_pasien'] ?? 'FIT').toString().toUpperCase();
    final isRest = (status == 'REST' || status == 'ISTIRAHAT' || v['is_surat_istirahat'] == true) && status != 'FIT';

    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: isRest ? const Color(0xFFE11D48) : const Color(0xFF0F766E),
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        onPressed: () => _showDigitalLetterModal(v),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(isRest ? Icons.medical_services_rounded : Icons.description_rounded, size: 18),
            const SizedBox(width: 8),
            Text(
              isRest ? 'Lihat Surat Keterangan Istirahat Sakit (SKIS)' : 'Lihat Surat Keterangan Kesehatan (SKK)',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    );
  }

  void _showDigitalLetterModal(Map<String, dynamic> v) {
    final status = (v['status_pasien'] ?? 'FIT').toString().toUpperCase();
    final isRest = (status == 'REST' || status == 'ISTIRAHAT' || v['is_surat_istirahat'] == true) && status != 'FIT';
    final isRujuk = status == 'RUJUK';
    final surat = v['surat'] as Map<String, dynamic>? ?? {};
    final docTitle = isRest
        ? (surat['doc_title'] ?? 'Surat Keterangan Istirahat Sakit (SKIS)')
        : isRujuk
            ? (surat['doc_title'] ?? 'Surat Rujukan Medis Eksternal (SRM)')
            : 'Surat Keterangan Kesehatan & Kebugaran Kerja (SKK)';
    final noSuratRaw = (surat['no_surat'] ?? (isRest ? 'SKIS/2026/000' : 'SKK/2026/000')).toString();
    final noSurat = !isRest && noSuratRaw.startsWith('SKIS/')
        ? noSuratRaw.replaceFirst('SKIS/', isRujuk ? 'SRM/' : 'SKK/')
        : noSuratRaw;
    final idSurat = surat['id_surat'] ?? '000000';
    final qrText = surat['qr_text'] ?? noSurat;
    final validationUrl = surat['validation_url'] ?? '';
    final tglTerbit = surat['tgl_terbit'] ?? v['tanggal_kunjungan_formatted'] ?? '';
    final dokter = surat['dokter'] ?? v['nama_tenaga_medis'] ?? 'dr. ADANG KURNIA MULYANA';
    final durasi = isRest ? ((v['durasi_istirahat_hari'] as num?)?.toInt() ?? 1) : 0;
    final diagnosa = v['diagnosa'] ?? '-';
    final tindakan = v['tindakan'] ?? '-';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          height: MediaQuery.of(context).size.height * 0.90,
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(24),
              topRight: Radius.circular(24),
            ),
          ),
          child: Column(
            children: [
              // Sheet Header
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: Color(0xFFEDF2F7))),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F766E).withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.verified_rounded, color: Color(0xFF0F766E), size: 20),
                        ),
                        const SizedBox(width: 10),
                        const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Dokumen Medis Resmi',
                              style: TextStyle(color: Color(0xFF0F172A), fontSize: 14, fontWeight: FontWeight.w800),
                            ),
                            Text(
                              'PT Indexim Coalindo • OneClinic Digital',
                              style: TextStyle(color: Color(0xFF64748B), fontSize: 10.5),
                            ),
                          ],
                        ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: Color(0xFF64748B)),
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
              ),

              // Sheet Content: Official Document Format
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF0F172A).withValues(alpha: 0.06),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // Kop Surat
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Color(0xFF0F766E),
                              ),
                              child: const Icon(Icons.local_hospital_rounded, color: Colors.white, size: 26),
                            ),
                            const SizedBox(width: 12),
                            const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'KLINIK PRATAMA PT INDEXIM COALINDO',
                                  style: TextStyle(
                                    color: Color(0xFF071E3D),
                                    fontSize: 13,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                                Text(
                                  'Jobsite Kaliorang, Kutai Timur, Kalimantan Timur',
                                  style: TextStyle(color: Color(0xFF475569), fontSize: 10),
                                ),
                                Text(
                                  'Sistem Pelayanan Kesehatan Terintegrasi OneClinic',
                                  style: TextStyle(color: Color(0xFF0F766E), fontSize: 9.5, fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                          ],
                        ),

                        const SizedBox(height: 12),
                        const Divider(thickness: 2, color: Color(0xFF071E3D)),
                        const Divider(thickness: 0.8, color: Color(0xFF071E3D), height: 4),
                        const SizedBox(height: 16),

                        // Judul Surat
                        Text(
                          docTitle.toUpperCase(),
                          style: const TextStyle(
                            color: Color(0xFF0F172A),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.2,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Nomor: $noSurat',
                          style: const TextStyle(color: Color(0xFF475569), fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          'ID Surat: $idSurat',
                          style: const TextStyle(color: Color(0xFF64748B), fontSize: 10, fontFamily: 'monospace'),
                        ),

                        const SizedBox(height: 18),
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Menerangkan bahwa karyawan dengan data di bawah ini:',
                            style: TextStyle(color: Color(0xFF334155), fontSize: 12),
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Tabel Pasien
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Column(
                            children: [
                              _buildDocRow('Nama Pasien', _namaPasien),
                              _buildDocRow('NIK Karyawan', _nikPasien),
                              _buildDocRow('No. Rekam Medis', _ermNumber),
                              _buildDocRow('Perusahaan', _perusahaan),
                              _buildDocRow('Departemen', _departemen),
                              _buildDocRow('Diagnosa Klinis', diagnosa),
                              if (tindakan.isNotEmpty && tindakan != '-') _buildDocRow('Tindakan', tindakan),
                            ],
                          ),
                        ),

                        const SizedBox(height: 14),

                        // Keterangan Istirahat / Kebugaran
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isRest ? const Color(0xFFFFF1F2) : const Color(0xFFF0FDF4),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isRest ? const Color(0xFFFECDD3) : const Color(0xFFBBF7D0),
                            ),
                          ),
                          child: Text(
                            isRest
                                ? 'Diberikan ISTIRAHAT SAKIT selama $durasi hari terhitung sejak tanggal kunjungan untuk pemulihan kesehatan secara optimal.'
                                : 'Dinyatakan dalam kondisi FIT TO WORK (SIAP BEKERJA) sesuai standar keselamatan dan kesehatan kerja tambang.',
                            style: TextStyle(
                              color: isRest ? const Color(0xFF9F1239) : const Color(0xFF166534),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              height: 1.4,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),

                        const SizedBox(height: 20),

                        // QR Code & Tanda Tangan
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                QrImageView(
                                  data: qrText,
                                  version: QrVersions.auto,
                                  size: 110,
                                  backgroundColor: Colors.white,
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'Pindai QR untuk validasi resmi',
                                  style: TextStyle(color: Color(0xFF64748B), fontSize: 9),
                                ),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  'Kaliorang, $tglTerbit',
                                  style: const TextStyle(color: Color(0xFF475569), fontSize: 11),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Dokter Pemeriksa,',
                                  style: TextStyle(color: Color(0xFF475569), fontSize: 11, fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 38),
                                Text(
                                  dokter,
                                  style: const TextStyle(
                                    color: Color(0xFF0F172A),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    decoration: TextDecoration.underline,
                                  ),
                                ),
                                const Text(
                                  'SIP Dokter PT Indexim Coalindo',
                                  style: TextStyle(color: Color(0xFF64748B), fontSize: 9.5),
                                ),
                              ],
                            ),
                          ],
                        ),

                        const SizedBox(height: 20),
                        if (validationUrl.isNotEmpty)
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF0F766E),
                                side: const BorderSide(color: Color(0xFF0F766E), width: 1.5),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                padding: const EdgeInsets.symmetric(vertical: 10),
                              ),
                              icon: const Icon(Icons.open_in_browser_rounded, size: 18),
                              label: const Text('Buka Halaman Validasi Web OneClinic', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                              onPressed: () async {
                                final uri = Uri.parse(validationUrl);
                                if (await canLaunchUrl(uri)) {
                                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                                }
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDocRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 115,
            child: Text(
              label,
              style: const TextStyle(color: Color(0xFF64748B), fontSize: 11.5, fontWeight: FontWeight.w600),
            ),
          ),
          const Text(': ', style: TextStyle(color: Color(0xFF64748B), fontSize: 11.5)),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(color: Color(0xFF0F172A), fontSize: 11.5, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // EMPTY STATE
  // =========================================================================
  Widget _buildEmptyState(String msg) {
    return Container(
      padding: const EdgeInsets.all(32),
      alignment: Alignment.center,
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(
              color: Color(0xFFF1F5F9),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.folder_open_rounded, color: Color(0xFF94A3B8), size: 34),
          ),
          const SizedBox(height: 14),
          Text(
            msg,
            style: const TextStyle(color: Color(0xFF64748B), fontSize: 13, fontWeight: FontWeight.w600),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
