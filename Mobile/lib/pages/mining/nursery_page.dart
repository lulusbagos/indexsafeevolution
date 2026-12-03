import 'package:flutter/material.dart';
import 'enviro_module_widgets.dart';

class NurseryPage extends StatefulWidget {
  const NurseryPage({super.key});

  @override
  State<NurseryPage> createState() => _NurseryPageState();
}

class _NurseryPageState extends State<NurseryPage> {
  static const Color _accent = Color(0xFF059669);
  static const Color _accentSecondary = Color(0xFF34D399);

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
              'Reklamasi & Nursery',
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
            moduleTag: 'ENVIRO • NURSERY & REKLAMASI',
            title: 'Persemaian Bibit & Reklamasi',
            subtitle: 'Stok bibit nursery, jenis tanaman, realisasi tanam & luas reklamasi',
            icon: Icons.eco_rounded,
            accentColor: _accent,
            accentSecondary: _accentSecondary,
            stats: [
              EnviroSummaryStat(label: 'Total Stok Bibit', value: '-'),
              EnviroSummaryStat(label: 'Jenis Tanaman', value: '-'),
              EnviroSummaryStat(label: 'Luas Reklamasi', value: '-'),
            ],
          ),
          SizedBox(height: 14),
          EnviroDataPendingCard(
            title: 'Menu Nursery & Reklamasi Aktif — Menunggu Integrasi Data',
            description:
                'Halaman Reklamasi & Nursery sudah aktif dan siap dihubungkan dengan data stok bibit, distribusi tanam, serta progres revegetasi.',
            accentColor: _accent,
            plannedSections: [
              'Stok Bibit per Jenis Tanaman',
              'Distribusi & Realisasi Tanam',
              'Progres Reklamasi & Topsoil',
              'Tingkat Keberhasilan Tumbuh',
            ],
          ),
        ],
      ),
    );
  }
}
