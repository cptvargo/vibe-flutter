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

class _TvFocusCardState extends State<TvFocusCard>
    with SingleTickerProviderStateMixin {
  bool _focused = false;
  late final AnimationController _scaleCtrl;
  late final Animation<double>   _scale;

  @override
  void initState() {
    super.initState();
    _scaleCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 160),
    );
    _scale = Tween(begin: 1.0, end: 1.10)
        .animate(CurvedAnimation(parent: _scaleCtrl, curve: Curves.easeOut));
  }

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  void _onFocusChange(bool hasFocus) {
    if (!mounted) return;
    setState(() => _focused = hasFocus);
    if (hasFocus) {
      _scaleCtrl.forward();
      HapticFeedback.selectionClick();
      // Auto-scroll so this card stays visible in its parent scroll view.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _focused) {
          Scrollable.maybeOf(context)?.position.ensureVisible(
            context.findRenderObject()!,
            alignment: 0.5,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      });
    } else {
      _scaleCtrl.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.accentColor;
    final sz     = widget.size;

    return AnimatedBuilder(
      animation: _scale,
      builder: (context, child) => Transform.scale(scale: _scale.value, child: child),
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
          child: SizedBox(
            width: sz,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width:  sz,
                  height: sz,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _focused ? accent : Colors.transparent,
                      width: 3,
                    ),
                    boxShadow: [
                      if (_focused) ...[
                        BoxShadow(
                          color:       accent.withAlpha(0xAA),
                          blurRadius:  28,
                          spreadRadius: 2,
                        ),
                        BoxShadow(
                          color:       accent.withAlpha(0x44),
                          blurRadius:  60,
                          spreadRadius: 0,
                        ),
                      ] else ...[
                        const BoxShadow(
                          color:      Colors.black54,
                          blurRadius: 12,
                          offset:     Offset(0, 4),
                        ),
                      ],
                    ],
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
                                placeholder: (_, _) => Container(color: const Color(0xFF16162A)),
                                errorWidget: (_, _, _) => Container(
                                  color: const Color(0xFF16162A),
                                  child: const Icon(Icons.album_rounded,
                                      color: Colors.white24, size: 40),
                                ),
                              )
                            : Container(
                                color: const Color(0xFF16162A),
                                child: const Icon(Icons.album_rounded,
                                    color: Colors.white24, size: 40),
                              ),
                        // Now-playing indicator overlay
                        if (widget.isPlaying)
                          Container(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.bottomCenter,
                                end:   Alignment.topCenter,
                                colors: [Color(0xCC000000), Colors.transparent],
                                stops: [0.0, 0.6],
                              ),
                            ),
                          ),
                        if (widget.isPlaying)
                          Positioned(
                            bottom: 8, left: 8,
                            child: Row(
                              children: [
                                Icon(Icons.graphic_eq_rounded,
                                    color: accent, size: 16),
                                const SizedBox(width: 4),
                                Text('Playing',
                                    style: TextStyle(
                                      color: accent,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    )),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _focused ? Colors.white : Colors.white.withAlpha(0xCC),
                      fontSize: 13,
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
                        color: Colors.white.withAlpha(0x60),
                        fontSize: 11,
                      ),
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
