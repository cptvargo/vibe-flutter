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
    with SingleTickerProviderStateMixin {
  late final AnimationController _outCtrl;
  late final Animation<double>   _fadeOut;
  bool _done = false;

  @override
  void initState() {
    super.initState();

    _outCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 500));
    _fadeOut = CurvedAnimation(parent: _outCtrl, curve: Curves.easeIn);

    // Logo is immediately visible — hold 1.5s then fade out.
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (!mounted) return;
      _outCtrl.forward().then((_) {
        if (mounted) setState(() => _done = true);
      });
    });
  }

  @override
  void dispose() {
    _outCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return widget.child;

    return Scaffold(
      backgroundColor: const Color(0xFF050508),
      body: FadeTransition(
        opacity: Tween<double>(begin: 1.0, end: 0.0).animate(_fadeOut),
        child: const Center(child: _Logo()),
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    const purple = Color(0xFF7C3AED);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [
              BoxShadow(
                color:      Color(0x667C3AED),
                blurRadius: 60,
                spreadRadius: 2,
              ),
              BoxShadow(
                color:      Color(0x337C3AED),
                blurRadius: 120,
                spreadRadius: 4,
              ),
            ],
          ),
          child: const Text(
            'ViBE',
            style: TextStyle(
              color:         Colors.white,
              fontSize:      88,
              fontWeight:    FontWeight.w900,
              letterSpacing: -4,
              shadows: [
                Shadow(
                  color:      Color(0xCC7C3AED),
                  blurRadius: 24,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'YOUR MUSIC',
          style: TextStyle(
            color:         Colors.white.withAlpha(0x55),
            fontSize:      12,
            fontWeight:    FontWeight.w300,
            letterSpacing: 6,
          ),
        ),
      ],
    );
  }
}
