import 'package:flutter/material.dart';
import 'enviro_module_widgets.dart';

class SettlingPondPage extends StatefulWidget {
  const SettlingPondPage({super.key});

  @override
  State<SettlingPondPage> createState() => _SettlingPondPageState();
}

class _SettlingPondPageState extends State<SettlingPondPage> {
  static const Color _accent = Color(0xFF0D9488);
  static const Color _accentSecondary = Color(0xFF14B8A6);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: Color(0xFF0F172A)),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Settling Pond',
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
            ),
            Text(
              'X-MINE • 5. ENVIRO',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: _accent,
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          EnviroModuleBanner(
            moduleTag: 'ENVIRO • SETTLING POND',
            title: 'Monitoring Kolam Pengendap',
            subtitle: 'Kompartemen sedimen, debit outflow & jadwal desilting',
            icon: Icons.waves_rounded,
            accentColor: _accent,
            accentSecondary: _accentSecondary,
            stats: [
              EnviroSummaryStat(label: 'Kolam Aktif', value: '-'),
              EnviroSummaryStat(label: 'Status Aman', value: '-'),
              EnviroSummaryStat(label: 'Perlu Desilting', value: '-'),
            ],
          ),
          SizedBox(height: 14),
          EnviroDataPendingCard(
            title: 'Menu Settling Pond Aktif — Menunggu Integrasi Data',
            description:
                'Halaman Settling Pond sudah aktif dan siap dihubungkan ke sumber data operasional (API / database / file master kolam pengendap).',
            accentColor: _accent,
            plannedSections: [
              'Daftar & Lokasi Settling Pond',
              'Elevasi Air & Kapasitas Sedimen',
              'Inflow / Outflow & Retensi',
              'Jadwal Pengerukan (Desilting)',
            ],
          ),
        ],
      ),
    );
  }
}
