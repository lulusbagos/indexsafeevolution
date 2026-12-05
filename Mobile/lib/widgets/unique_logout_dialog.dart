import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Menampilkan dialog konfirmasi keluar / akhiri sesi dengan gaya slider modern.
Future<T?> showUniqueExitSessionDialog<T>({
  required BuildContext context,
  required String userName,
  required String userNik,
  required String userCompany,
  required VoidCallback onConfirmed,
  required VoidCallback onCancelled,
  String title = 'Akhiri Sesi Kerja?',
  String subtitle = 'Sesi aktif pada perangkat ini akan ditutup',
  String sliderText = 'Geser untuk Keluar',
  String completedText = 'Mengakhiri sesi...',
  String cancelText = 'Tetap Masuk',
}) {
  HapticFeedback.lightImpact();
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Tutup',
    barrierColor: const Color(0xFF020617).withValues(alpha: .58),
    transitionDuration: const Duration(milliseconds: 280),
    pageBuilder: (ctx, anim1, anim2) => UniqueExitSessionDialog(
      userName: userName,
      userNik: userNik,
      userCompany: userCompany,
      title: title,
      subtitle: subtitle,
      sliderText: sliderText,
      completedText: completedText,
      cancelText: cancelText,
      onConfirmed: onConfirmed,
      onCancelled: onCancelled,
    ),
    transitionBuilder: (ctx, anim, secAnim, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutBack);
      return FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.88, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class UniqueExitSessionDialog extends StatefulWidget {
  final String userName;
  final String userNik;
  final String userCompany;
  final String title;
  final String subtitle;
  final String sliderText;
  final String completedText;
  final String cancelText;
  final VoidCallback onConfirmed;
  final VoidCallback onCancelled;

  const UniqueExitSessionDialog({
    super.key,
    required this.userName,
    required this.userNik,
    required this.userCompany,
    required this.onConfirmed,
    required this.onCancelled,
    this.title = 'Akhiri Sesi Kerja?',
    this.subtitle = 'Sesi aktif pada perangkat ini akan ditutup',
    this.sliderText = 'Geser untuk Keluar',
    this.completedText = 'Mengakhiri sesi...',
    this.cancelText = 'Tetap Masuk',
  });

  @override
  State<UniqueExitSessionDialog> createState() => _UniqueExitSessionDialogState();
}

class _UniqueExitSessionDialogState extends State<UniqueExitSessionDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  double _dragProgress = 0.0;
  bool _isCompleted = false;
  bool _crossedHalf = false;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  void _handleDragUpdate(DragUpdateDetails details, double maxTravel) {
    if (_isCompleted || maxTravel <= 0) return;
    setState(() {
      _dragProgress =
          (_dragProgress + details.delta.dx / maxTravel).clamp(0.0, 1.0);
    });
    if (!_crossedHalf && _dragProgress >= 0.5) {
      _crossedHalf = true;
      HapticFeedback.selectionClick();
    } else if (_dragProgress < 0.45) {
      _crossedHalf = false;
    }
  }

  void _handleDragEnd(DragEndDetails details) {
    if (_isCompleted) return;
    if (_dragProgress >= 0.82) {
      setState(() {
        _dragProgress = 1.0;
        _isCompleted = true;
      });
      HapticFeedback.heavyImpact();
      Future.delayed(const Duration(milliseconds: 220), () {
        if (mounted) widget.onConfirmed();
      });
    } else {
      HapticFeedback.lightImpact();
      setState(() {
        _dragProgress = 0.0;
        _crossedHalf = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFFFFFFFF).withValues(alpha: .94),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: Colors.white.withValues(alpha: .9),
                width: 1.4,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: .28),
                  blurRadius: 36,
                  offset: const Offset(0, 18),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFF0F172A),
                        Color(0xFF1E293B),
                        Color(0xFF3B0A1E),
                      ],
                    ),
                  ),
                  child: Column(
                    children: [
                      AnimatedBuilder(
                        animation: _pulseCtrl,
                        builder: (context, child) {
                          final pulse = _pulseCtrl.value;
                          return Stack(
                            alignment: Alignment.center,
                            children: [
                              Container(
                                width: 76 + (pulse * 12),
                                height: 76 + (pulse * 12),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xFFF43F5E)
                                      .withValues(alpha: .12 * (1 - pulse * 0.4)),
                                ),
                              ),
                              Container(
                                width: 60,
                                height: 60,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: const LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      Color(0xFFF43F5E),
                                      Color(0xFFBE123C),
                                    ],
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFFF43F5E)
                                          .withValues(alpha: .45),
                                      blurRadius: 16,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.power_settings_new_rounded,
                                  color: Colors.white,
                                  size: 28,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 14),
                      Text(
                        widget.title,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.subtitle,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: .72),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                  child: Column(
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: const Color(0xFF0F172A),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: const Icon(
                                Icons.badge_outlined,
                                color: Color(0xFF38BDF8),
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.userName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'NIK ${widget.userNik} • ${widget.userCompany}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          const trackHeight = 56.0;
                          const knobSize = 46.0;
                          const padding = 5.0;
                          final maxTravel =
                              constraints.maxWidth - knobSize - (padding * 2);
                          final knobLeft = padding + (_dragProgress * maxTravel);

                          return Container(
                            height: trackHeight,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF1F2),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: const Color(0xFFFECDD3),
                                width: 1.2,
                              ),
                            ),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: AnimatedContainer(
                                    duration: _isCompleted
                                        ? const Duration(milliseconds: 180)
                                        : Duration.zero,
                                    width: knobLeft + knobSize + padding,
                                    height: trackHeight,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(999),
                                      gradient: LinearGradient(
                                        colors: [
                                          const Color(0xFFF43F5E)
                                              .withValues(alpha: .16 + _dragProgress * .65),
                                          const Color(0xFFE11D48)
                                              .withValues(alpha: .28 + _dragProgress * .72),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                Opacity(
                                  opacity: (1 - (_dragProgress * 1.4))
                                      .clamp(0.0, 1.0),
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 34),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          _isCompleted
                                              ? widget.completedText
                                              : widget.sliderText,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFFBE123C),
                                            letterSpacing: 0.2,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        const Icon(
                                          Icons.double_arrow_rounded,
                                          size: 16,
                                          color: Color(0xFFE11D48),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Positioned(
                                  left: knobLeft,
                                  child: GestureDetector(
                                    onHorizontalDragUpdate: (d) =>
                                        _handleDragUpdate(d, maxTravel),
                                    onHorizontalDragEnd: _handleDragEnd,
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 140),
                                      width: knobSize,
                                      height: knobSize,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: const LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: [
                                            Color(0xFFF43F5E),
                                            Color(0xFFBE123C),
                                          ],
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: const Color(0xFFE11D48)
                                                .withValues(alpha: .42),
                                            blurRadius: 12,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                      child: Icon(
                                        _isCompleted
                                            ? Icons.check_rounded
                                            : Icons.logout_rounded,
                                        color: Colors.white,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: TextButton(
                          onPressed:
                              _isCompleted ? null : widget.onCancelled,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Text(
                            widget.cancelText,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
