import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Animated emerald Orbit splash screen ("Save • Plan • Grow").
class SplashView extends StatefulWidget {
  const SplashView({super.key});

  @override
  State<SplashView> createState() => _SplashViewState();
}

class _SplashViewState extends State<SplashView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    final animValue = disableAnim ? 1.0 : null;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.15),
              radius: 1.05,
              colors: [
                Color(0xFF0A3A27),
                Color(0xFF041F15),
                Color(0xFF02100B),
              ],
            ),
          ),
          child: SafeArea(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final t = animValue ?? _controller.value;
                final heroCurve = Curves.easeOutBack.transform(
                  (t * 1.4).clamp(0.0, 1.0),
                );
                final floatOffset = math.sin(t * math.pi * 2) * 5.0;

                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Spacer(flex: 2),
                    SizedBox(
                      width: 280,
                      height: 240,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Transform.rotate(
                            angle: -0.32 + (t * 0.25),
                            child: CustomPaint(
                              size: const Size(250, 110),
                              painter: _OrbitGlowPainter(progress: t),
                            ),
                          ),
                          _FloatingBadge(
                            alignment: const Alignment(-0.82, -0.78),
                            icon: Icons.trending_up_rounded,
                            dy: floatOffset,
                          ),
                          _FloatingBadge(
                            alignment: const Alignment(0.84, -0.72),
                            icon: Icons.account_balance_wallet_outlined,
                            dy: -floatOffset,
                          ),
                          _FloatingBadge(
                            alignment: const Alignment(-0.86, 0.56),
                            icon: Icons.track_changes_rounded,
                            dy: -floatOffset * 0.8,
                          ),
                          _FloatingBadge(
                            alignment: const Alignment(0.82, 0.58),
                            icon: Icons.verified_user_outlined,
                            dy: floatOffset * 0.8,
                          ),
                          Transform.scale(
                            scale: 0.72 + (0.28 * heroCurve),
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(30),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF2AF598)
                                        .withValues(alpha: 0.28),
                                    blurRadius: 34,
                                    spreadRadius: 2,
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(30),
                                child: Image.asset(
                                  'assets/icon/orbit_icon.png',
                                  width: 122,
                                  height: 122,
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Opacity(
                      opacity: (t * 1.8).clamp(0.0, 1.0),
                      child: Column(
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Orbit',
                                style: MandliTheme.headingStyle(
                                  fontSize: 42,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Padding(
                                padding: EdgeInsets.only(top: 6),
                                child: Icon(
                                  Icons.auto_awesome,
                                  size: 16,
                                  color: Color(0xFF39F3A3),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Save   •   Plan   •   Grow',
                            style: MandliTheme.bodyStyle(
                              fontSize: 15,
                              color: Colors.white.withValues(alpha: 0.78),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(flex: 2),
                    SizedBox(
                      width: 180,
                      child: Column(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: LinearProgressIndicator(
                              value: t,
                              minHeight: 5,
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.14),
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                Color(0xFF39F3A3),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Loading...',
                            style: MandliTheme.bodyStyle(
                              fontSize: 13,
                              color: Colors.white.withValues(alpha: 0.6),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 44),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _FloatingBadge extends StatelessWidget {
  const _FloatingBadge({
    required this.alignment,
    required this.icon,
    required this.dy,
  });

  final Alignment alignment;
  final IconData icon;
  final double dy;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: Transform.translate(
        offset: Offset(0, dy),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: const Color(0xFF0E3D2A).withValues(alpha: 0.75),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: const Color(0xFF39F3A3).withValues(alpha: 0.35),
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF2AF598).withValues(alpha: 0.16),
                blurRadius: 12,
              ),
            ],
          ),
          child: Icon(
            icon,
            size: 20,
            color: const Color(0xFF6FFFC0),
          ),
        ),
      ),
    );
  }
}

class _OrbitGlowPainter extends CustomPainter {
  const _OrbitGlowPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..shader = const LinearGradient(
        colors: [
          Color(0x1139F3A3),
          Color(0xFF39F3A3),
          Color(0x2239F3A3),
        ],
      ).createShader(rect);

    canvas.drawOval(rect, paint);
  }

  @override
  bool shouldRepaint(covariant _OrbitGlowPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
