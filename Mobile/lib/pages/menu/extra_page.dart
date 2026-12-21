import 'package:flutter/material.dart';

import '../../utils/links.dart';
import '../../utils/routers.dart';

const _hubInk = Color(0xFF0D2F31);

class ExtraPage extends StatelessWidget {
  const ExtraPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFFF5F9F8),
        body: SafeArea(
          child: CustomScrollView(slivers: [
              SliverToBoxAdapter(child: _hubHero(context)),
              const SliverPadding(
                padding: EdgeInsets.fromLTRB(16, 18, 16, 10),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Modul Kinerja & Evaluasi',
                          style: TextStyle(
                              color: _hubInk,
                              fontSize: 18,
                              fontWeight: FontWeight.w900)),
                      SizedBox(height: 4),
                      Text(
                          'Pantau pencapaian, peringkat kinerja, dan laporan analitik terpadu.',
                          style: TextStyle(
                              color: Color(0xFF68757B), fontSize: 12)),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverGrid(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => _HubModuleCard(index: index),
                    childCount: listMenuExtra.length,
                  ),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: .92,
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ]),
        ),
      );
}

Widget _hubHero(BuildContext context) => SizedBox(height: 156, child: Stack(children: [
  Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [const Color(0xFFF8FBFF), const Color(0xFFDDEEFF), const Color(0xFFB9D7FF)])))),
  Positioned(right: 8, top: 8, bottom: 0, child: Icon(Icons.query_stats_rounded, size: 150, color: const Color(0xFF2563EB).withValues(alpha: .14))),
  Positioned(top: 10,left: 11,child: Material(color: Colors.white.withValues(alpha:.75),shape: const CircleBorder(),child: InkWell(customBorder: const CircleBorder(),onTap:()=>Navigator.maybePop(context),child: const SizedBox(width:37,height:37,child:Icon(Icons.chevron_left_rounded,color:_hubInk))))),
  const Positioned(left:18,right:115,bottom:18,child: Column(crossAxisAlignment: CrossAxisAlignment.start,children:[Text('Performance Hub',style:TextStyle(color:_hubInk,fontSize:25,fontWeight:FontWeight.w900)),SizedBox(height:7),Text('Pantau pencapaian, tindak lanjut, dan\ninformasi SAP.',style:TextStyle(color:Color(0xFF64748B),fontSize:11.5,fontWeight:FontWeight.w600))])),
]));

class _HubModuleCard extends StatelessWidget {
  const _HubModuleCard({required this.index});
  final int index;

  @override
  Widget build(BuildContext context) {
    final item = listMenuExtra[index];
    final style = _hubStyles[index % _hubStyles.length];
    final isComingSoon = item.route == '/sap_report';
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(23),
      child: InkWell(
        borderRadius: BorderRadius.circular(23),
        onTap: () => routePage(context, item.route, title: item.title),
        child: Ink(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Colors.white, style.color.withValues(alpha: .07)],
            ),
            border: Border.all(color: style.color.withValues(alpha: .14)),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x140B2B33),
                  blurRadius: 14,
                  offset: Offset(0, 7))
            ],
          ),
          child: Stack(children: [
            Positioned(
                right: -17,
                top: 8,
                child: Icon(style.icon,
                    size: 92, color: style.color.withValues(alpha: .075))),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 43,
                    width: 43,
                    decoration: BoxDecoration(
                        color: style.color,
                        borderRadius: BorderRadius.circular(13),
                        boxShadow: [
                          BoxShadow(
                              color: style.color.withValues(alpha: .28),
                              blurRadius: 10,
                              offset: const Offset(0, 5))
                        ]),
                    child: Icon(style.icon, color: Colors.white, size: 23),
                  ),
                  if (isComingSoon)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: const Text(
                        'COMING SOON',
                        style: TextStyle(
                          color: Color(0xFFB45309),
                          fontSize: 8.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 7),
              Expanded(
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: _hubInk,
                            fontSize: 12,
                            fontWeight: FontWeight.w900)),
                  ),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _HubStyle {
  const _HubStyle(this.color, this.icon);
  final Color color;
  final IconData icon;
}

const _hubStyles = [
  _HubStyle(Color(0xFF16A34A), Icons.bar_chart_rounded),
  _HubStyle(Color(0xFF0284C7), Icons.person_pin_rounded),
  _HubStyle(Color(0xFFF59E0B), Icons.emoji_events_rounded),
  _HubStyle(Color(0xFF6366F1), Icons.groups_rounded),
  _HubStyle(Color(0xFF7C4DE8), Icons.verified_rounded),
  _HubStyle(Color(0xFF2563EB), Icons.calendar_month_rounded),
  _HubStyle(Color(0xFF0D9488), Icons.assignment_turned_in_rounded),
  _HubStyle(Color(0xFFE11D48), Icons.assessment_rounded),
  _HubStyle(Color(0xFFEA580C), Icons.campaign_rounded),
  _HubStyle(Color(0xFF059669), Icons.drive_eta_rounded),
];
