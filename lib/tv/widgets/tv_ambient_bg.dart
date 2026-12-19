import 'package:flutter/material.dart';
import '../../theme/ambient_theme.dart';

// Lightweight TV background — pure color + single gradient, zero GPU blur.
// On a 32-bit ARM device (Onn), ImageFilter.blur on a 1920×1080 framebuffer
// costs hundreds of ms per frame. This replaces all of that with two cheap
// DecoratedBox paints that the GPU composites in microseconds.
// The color still shifts per-album because AmbientTheme updates drive rebuilds.
class TvAmbientBackground extends StatelessWidget {
  final AmbientTheme ambient;
  // artUrl + isPlaying kept for API compatibility but unused here.
  final String? artUrl;
  final bool    isPlaying;

  const TvAmbientBackground({
    super.key,
    required this.ambient,
    this.artUrl,
    this.isPlaying = false,
  });

  @override
  Widget build(BuildContext context) {
    final glow = ambient.glowColor;
    final gs   = ambient.glowScale.clamp(0.0, 1.0);

    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: ambient.backgroundDark),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0.0, -0.6),
                radius: 1.1,
                colors: [
                  glow.withAlpha((0x55 * gs).round()),
                  glow.withAlpha((0x22 * gs).round()),
                  Colors.transparent,
                ],
                stops: const [0.0, 0.4, 1.0],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.4, 1.4),
                radius: 1.2,
                colors: [
                  glow.withAlpha((0x44 * gs).round()),
                  Colors.transparent,
                ],
              ),
            ),
          ),
          // Vignette — deepens corners so text is always readable.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment.center,
                radius: 1.4,
                colors: [Colors.transparent, Color(0x88000000)],
                stops: [0.5, 1.0],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
