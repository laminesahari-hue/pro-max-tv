import 'dart:async';
import 'package:flutter/material.dart';

class SplashScreen extends StatefulWidget {
  final Widget nextScreen;

  const SplashScreen({super.key, required this.nextScreen});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _opacity;
  late final Animation<double> _scale;
  late final Animation<double> _glowOpacity;
  Timer? _navTimer;

  @override
  void initState() {
    super.initState();

    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );

    _opacity = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.0, 0.55, curve: Curves.easeOut),
    );

    _scale = Tween<double>(begin: 0.85, end: 1.0).animate(
      CurvedAnimation(
        parent: _ctrl,
        curve: const Interval(0.0, 0.85, curve: Curves.easeOutCubic),
      ),
    );

    _glowOpacity = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.35, 1.0, curve: Curves.easeInOut),
    );

    _ctrl.forward();

    _navTimer = Timer(const Duration(milliseconds: 2400), () {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 400),
          pageBuilder: (_, __, ___) => widget.nextScreen,
          transitionsBuilder: (_, anim, __, child) =>
              FadeTransition(opacity: anim, child: child),
        ),
      );
    });
  }

  @override
  void dispose() {
    _navTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) {
            return FadeTransition(
              opacity: _opacity,
              child: ScaleTransition(
                scale: _scale,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        // Halo rouge subtil derrière le logo
                        Opacity(
                          opacity: _glowOpacity.value * 0.45,
                          child: Container(
                            width: 340,
                            height: 60,
                            decoration: BoxDecoration(
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFFE50914).withOpacity(0.6),
                                  blurRadius: 65,
                                  spreadRadius: 10,
                                ),
                              ],
                            ),
                          ),
                        ),
                        // Texte MYTVMAX PRO style Netflix (légèrement arqué)
                        const _NetflixArcLogo(text: 'MYTVMAX PRO'),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _NetflixArcLogo extends StatelessWidget {
  final String text;

  const _NetflixArcLogo({required this.text});

  @override
  Widget build(BuildContext context) {
    final chars = text.split('');
    final mid = (chars.length - 1) / 2.0;

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: List.generate(chars.length, (index) {
        final dist = (index - mid).abs();
        // Légère augmentation de taille sur les bords pour reproduire la courbe cinéma
        final scaleY = 1.0 + (dist * dist) * 0.0055;
        final translateY = -(dist * dist) * 0.14;

        return Transform.translate(
          offset: Offset(0, translateY),
          child: Transform.scale(
            scaleY: scaleY,
            alignment: Alignment.bottomCenter,
            child: Text(
              chars[index],
              style: const TextStyle(
                color: Color(0xFFE50914),
                fontSize: 48,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.5,
                shadows: [
                  Shadow(
                    color: Color(0xAA000000),
                    offset: Offset(0, 6),
                    blurRadius: 14,
                  ),
                  Shadow(
                    color: Color(0x55E50914),
                    offset: Offset(0, 0),
                    blurRadius: 20,
                  ),
                ],
              ),
            ),
          ),
        );
      }),
    );
  }
}
