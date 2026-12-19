import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class TvFocusCard extends StatefulWidget {
  final String? imageUrl;
  final String  title;
  final String? subtitle;
  final double  size;
  final Color   accentColor;
  final bool    isPlaying;
  final VoidCallback? onTap;

  const TvFocusCard({
    super.key,
    this.imageUrl,
    required this.title,
    this.subtitle,
    required this.size,
    required this.accentColor,
    this.isPlaying = false,
    this.onTap,
  });

  @override
  State<TvFocusCard> createState() => _TvFocusCardState();
}

class _TvFocusCardState extends State<TvFocusCard> {
  bool _focused = false;

  void _onFocusChange(bool hasFocus) {
    if (!mounted) return;
    setState(() => _focused = hasFocus);
    if (hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _focused) {
          Scrollable.maybeOf(context)?.position.ensureVisible(
            context.findRenderObject()!,
            alignment: 0.5,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.accentColor;
    final sz     = widget.size;

    // Wrap in RepaintBoundary: changing focus on one card won't repaint neighbours.
    return RepaintBoundary(
      child: Focus(
        onFocusChange: _onFocusChange,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.select ||
               event.logicalKey == LogicalKeyboardKey.enter ||
               event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
            widget.onTap?.call();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          onTap: widget.onTap,
          // AnimatedScale is a single widget — no AnimationController overhead.
          child: AnimatedScale(
            scale:    _focused ? 1.08 : 1.0,
            duration: const Duration(milliseconds: 150),
            curve:    Curves.easeOut,
            // ClipRect prevents the scale bleed from triggering overflow errors
            // in the parent SizedBox.
            child: ClipRect(
              clipBehavior: Clip.none,
              child: SizedBox(
                width: sz,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width:  sz,
                      height: sz,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        // Simple accent border on focus — no expensive box shadows.
                        border: Border.all(
                          color: _focused ? accent : Colors.transparent,
                          width: 3,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            widget.imageUrl != null
                                ? CachedNetworkImage(
                                    imageUrl:    widget.imageUrl!,
                                    fit:         BoxFit.cover,
                                    placeholder: (_, _) =>
                                        const ColoredBox(color: Color(0xFF16162A)),
                                    errorWidget: (_, _, _) => const _PlaceholderArt(),
                                  )
                                : const _PlaceholderArt(),

                            if (widget.isPlaying)
                              const DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin:  Alignment.bottomCenter,
                                    end:    Alignment.topCenter,
                                    colors: [Color(0xCC000000), Colors.transparent],
                                    stops:  [0.0, 0.5],
                                  ),
                                ),
                              ),
                            if (widget.isPlaying)
                              Positioned(
                                bottom: 6, left: 6,
                                child: Icon(Icons.graphic_eq_rounded,
                                    color: accent, size: 14),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color:      _focused ? Colors.white : Colors.white.withAlpha(0xCC),
                          fontSize:   13,
                          fontWeight: _focused ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                    ),
                    if (widget.subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 2, top: 2),
                        child: Text(
                          widget.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color:    Colors.white.withAlpha(0x60),
                            fontSize: 11,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlaceholderArt extends StatelessWidget {
  const _PlaceholderArt();
  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: Color(0xFF16162A),
    child: Center(
      child: Icon(Icons.album_rounded, color: Colors.white24, size: 36),
    ),
  );
}
