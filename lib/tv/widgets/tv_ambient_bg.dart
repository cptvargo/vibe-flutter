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
      vsync: this,
      duration: const Duration(seconds: 14),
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
    return AnimatedBuilder(
      animation: _breathCtrl,
      builder: (context, _) {
        final t    = _breathCtrl.value;
        final glow = widget.ambient.glowColor;
        final gs   = widget.ambient.glowScale;

        final coreA  = (200 * gs * (0.72 + 0.28 * t)).round().clamp(0, 255);
        final midA   = (88  * gs * (0.62 + 0.38 * t)).round().clamp(0, 255);
        final haloA  = (55  * gs * (0.65 + 0.35 * t)).round().clamp(0, 255);
        final riseA  = (110 * gs * (0.60 + 0.40 * t)).round().clamp(0, 255);

        return Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: widget.ambient.backgroundDark),

            // Blurred artwork tint — always present so idle screen has album color.
            if (widget.artUrl != null)
              Opacity(
                opacity: 0.22 + 0.18 * gs,
                child: CachedNetworkImage(
                  imageUrl: widget.artUrl!,
                  fit: BoxFit.cover,
                  imageBuilder: (_, imageProvider) => ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 90, sigmaY: 90),
                    child: Image(
                      image: imageProvider,
                      fit: BoxFit.cover,
                      width: double.infinity,
                      height: double.infinity,
                    ),
                  ),
                  placeholder: (_, _) => const SizedBox.shrink(),
                  errorWidget:  (_, _, _) => const SizedBox.shrink(),
                ),
              ),

            const ColoredBox(color: Color(0x55000000)),

            // Top center radial glow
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

            // Wide halo
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0.0, -0.12),
                  radius: 1.30,
                  colors: [glow.withAlpha(haloA), glow.withAlpha(0)],
                ),
              ),
            ),

            // Color rises from bottom — art sits here
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-0.5, 1.6),
                  radius: 1.5,
                  colors: [glow.withAlpha(riseA), glow.withAlpha(0)],
                ),
              ),
            ),

            // Vignette — deepens corners so text stays readable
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
    );
  }
}
