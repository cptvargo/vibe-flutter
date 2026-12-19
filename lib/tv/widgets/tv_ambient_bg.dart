import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../theme/ambient_theme.dart';

class TvAmbientBackground extends StatefulWidget {
  final AmbientTheme ambient;
  final String?     artUrl;
  final bool        isPlaying;

  const TvAmbientBackground({
    super.key,
    required this.ambient,
    this.artUrl,
    this.isPlaying = false,
  });

  @override
  State<TvAmbientBackground> createState() => _TvAmbientBackgroundState();
}

class _TvAmbientBackgroundState extends State<TvAmbientBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breathCtrl;

  @override
  void initState() {
    super.initState();
    _breathCtrl = AnimationController(
      vsync:    this,
      // Slower on TV so we're not thrashing the GPU at 60fps for a subtle glow
      duration: const Duration(seconds: 20),
    );
    if (widget.isPlaying) _breathCtrl.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(TvAmbientBackground old) {
    super.didUpdateWidget(old);
    if (widget.isPlaying == old.isPlaying) return;
    if (widget.isPlaying) {
      _breathCtrl.repeat(reverse: true);
    } else {
      _breathCtrl.stop();
    }
  }

  @override
  void dispose() {
    _breathCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glow = widget.ambient.glowColor;
    final gs   = widget.ambient.glowScale;

    return Stack(
      fit: StackFit.expand,
      children: [
        // ── Static base — never redraws on animation ticks ─────────────
        ColoredBox(color: widget.ambient.backgroundDark),

        // Blurred artwork tint — isolated in its own RepaintBoundary so
        // the animation layer above cannot trigger a repaint here.
        // Sigma 40 (was 90) — still fully blurred, ~4× cheaper on GPU.
        if (widget.artUrl != null)
          RepaintBoundary(
            child: Opacity(
              opacity: (0.22 + 0.18 * gs).clamp(0.0, 1.0),
              child: CachedNetworkImage(
                imageUrl: widget.artUrl!,
                fit: BoxFit.cover,
                imageBuilder: (_, imageProvider) => ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40, tileMode: TileMode.mirror),
                  child: Image(
                    image:  imageProvider,
                    fit:    BoxFit.cover,
                    width:  double.infinity,
                    height: double.infinity,
                  ),
                ),
                placeholder: (_, _) => const SizedBox.shrink(),
                errorWidget:  (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),

        const ColoredBox(color: Color(0x55000000)),

        // ── Animated glow layer — only cheap gradient draws here ────────
        // RepaintBoundary keeps this layer's repaints from propagating up.
        RepaintBoundary(
          child: AnimatedBuilder(
            animation: _breathCtrl,
            builder: (_, __) {
              final t = _breathCtrl.value;
              final coreA = (200 * gs * (0.72 + 0.28 * t)).round().clamp(0, 255);
              final midA  = (88  * gs * (0.62 + 0.38 * t)).round().clamp(0, 255);
              final haloA = (55  * gs * (0.65 + 0.35 * t)).round().clamp(0, 255);
              final riseA = (110 * gs * (0.60 + 0.40 * t)).round().clamp(0, 255);

              return Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0.0, -0.35),
                        radius: 0.95,
                        colors: [
                          glow.withAlpha(coreA),
                          glow.withAlpha(midA),
                          glow.withAlpha(0),
                        ],
                        stops: const [0.0, 0.42, 1.0],
                      ),
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0.0, -0.12),
                        radius: 1.30,
                        colors: [glow.withAlpha(haloA), glow.withAlpha(0)],
                      ),
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(-0.5, 1.6),
                        radius: 1.5,
                        colors: [glow.withAlpha(riseA), glow.withAlpha(0)],
                      ),
                    ),
                  ),
                  // Vignette is static — could be outside AnimatedBuilder,
                  // but it's cheap (single gradient, no image) so leave it here.
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment.center,
                        radius: 1.4,
                        colors: [
                          Colors.transparent,
                          Colors.black.withAlpha(0x88),
                        ],
                        stops: const [0.5, 1.0],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
