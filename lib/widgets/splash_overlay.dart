import 'package:flutter/material.dart';

/// Full-screen splash shown on cold start. After ~2.4s it replaces itself
/// with [child] so the Navigator stack stays clean.
class SplashScreen extends StatefulWidget {
  final Widget child;
  const SplashScreen({super.key, required this.child});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _inCtrl;
  late final AnimationController _outCtrl;
  late final Animation<double>   _fadeIn;
  late final Animation<double>   _scaleIn;
  late final Animation<double>   _fadeOut;
  bool _done = false;

  @override
  void initState() {
    super.initState();

    _inCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 700))
      ..forward();
    _fadeIn  = CurvedAnimation(parent: _inCtrl, curve: Curves.easeOut);
    _scaleIn = Tween<double>(begin: 1.10, end: 1.0)
        .animate(CurvedAnimation(parent: _inCtrl, curve: Curves.easeOut));

    _outCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 500));
    _fadeOut = CurvedAnimation(parent: _outCtrl, curve: Curves.easeIn);

    // hold 1s after fade-in, then fade out
    Future.delayed(const Duration(milliseconds: 1700), () {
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

    return Scaffold(
      backgroundColor: const Color(0xFF050508),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Fade the whole splash out as one unit
          FadeTransition(
            opacity: Tween<double>(begin: 1.0, end: 0.0).animate(_fadeOut),
            child: Center(
              child: FadeTransition(
                opacity: _fadeIn,
                child: ScaleTransition(
                  scale: _scaleIn,
                  child: _Logo(anim: _fadeIn),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Logo extends AnimatedWidget {
  const _Logo({required Animation<double> anim}) : super(listenable: anim);

  @override
  Widget build(BuildContext context) {
    final t = (listenable as Animation<double>).value;
    const purple = Color(0xFF7C3AED);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color:      purple.withAlpha((0x66 * t).round()),
                blurRadius: 60 * t,
                spreadRadius: 2,
              ),
              BoxShadow(
                color:      purple.withAlpha((0x33 * t).round()),
                blurRadius: 120 * t,
                spreadRadius: 4,
              ),
            ],
          ),
          child: Text(
            'ViBE',
            style: TextStyle(
              color:         Colors.white,
              fontSize:      88,
              fontWeight:    FontWeight.w900,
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
