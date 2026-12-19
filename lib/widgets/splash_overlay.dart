import 'package:flutter/material.dart';

/// Cinematic splash that sits over the entire app on first launch.
/// Fades out after ~2 seconds and removes itself — zero router changes needed.
class SplashOverlay extends StatefulWidget {
  final Widget child;
  const SplashOverlay({super.key, required this.child});

  @override
  State<SplashOverlay> createState() => _SplashOverlayState();
}

class _SplashOverlayState extends State<SplashOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _inCtrl;
  late final AnimationController _outCtrl;
  late final Animation<double>   _fadeIn;
  late final Animation<double>   _scaleIn;
  late final Animation<double>   _glowIn;
  late final Animation<double>   _fadeOut;
  bool _done = false;

  static const _inMs  = 800;
  static const _holdMs = 1000;
  static const _outMs = 550;

  @override
  void initState() {
    super.initState();

    _inCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: _inMs))
      ..forward();
    _fadeIn  = CurvedAnimation(parent: _inCtrl, curve: Curves.easeOut);
    _scaleIn = Tween<double>(begin: 1.10, end: 1.0)
        .animate(CurvedAnimation(parent: _inCtrl, curve: Curves.easeOut));
    _glowIn  = CurvedAnimation(parent: _inCtrl, curve: Curves.easeOut);

    _outCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: _outMs));
    _fadeOut = CurvedAnimation(parent: _outCtrl, curve: Curves.easeIn);

    Future.delayed(const Duration(milliseconds: _inMs + _holdMs), () {
      if (!mounted) return;
      _outCtrl.forward().then((_) {
        if (mounted) setState(() => _done = true);
      });
    });
  }

  @override
  void dispose() {
    _inCtrl.dispose();
    _outCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return widget.child;

    return Stack(
      children: [
        widget.child,
        FadeTransition(
          opacity: Tween<double>(begin: 1.0, end: 0.0).animate(_fadeOut),
          child: const ColoredBox(
            color: Color(0xFF050508),
            child: SizedBox.expand(),
          ),
        ),
        // Logo layer fades out slightly before the black scrim
        FadeTransition(
          opacity: Tween<double>(begin: 1.0, end: 0.0).animate(
            CurvedAnimation(parent: _outCtrl, curve: const Interval(0.0, 0.7)),
          ),
          child: Center(
            child: FadeTransition(
              opacity: _fadeIn,
              child: ScaleTransition(
                scale: _scaleIn,
                child: _SplashLogo(glowAnim: _glowIn),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SplashLogo extends AnimatedWidget {
  const _SplashLogo({required Animation<double> glowAnim})
      : super(listenable: glowAnim);

  @override
  Widget build(BuildContext context) {
    final t = (listenable as Animation<double>).value;
    const purple = Color(0xFF7C3AED);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Outer glow ring
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: purple.withAlpha((0x66 * t).round()),
                blurRadius: 60 * t,
                spreadRadius: 2,
              ),
              BoxShadow(
                color: purple.withAlpha((0x33 * t).round()),
                blurRadius: 120 * t,
                spreadRadius: 4,
              ),
            ],
          ),
          child: Text(
            'ViBE',
            style: TextStyle(
              color:      Colors.white,
              fontSize:   88,
              fontWeight: FontWeight.w900,
              letterSpacing: -4,
              shadows: [
                Shadow(
                  color:      purple.withAlpha((0xCC * t).round()),
                  blurRadius: 24 * t,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'YOUR MUSIC',
          style: TextStyle(
            color:         Colors.white.withAlpha((0x55 * t).round()),
            fontSize:      12,
            fontWeight:    FontWeight.w300,
            letterSpacing: 6,
          ),
        ),
      ],
    );
  }
}
