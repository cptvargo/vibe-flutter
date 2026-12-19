import 'dart:math';
import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../audio/audio_handler.dart';
import '../../providers.dart';
import '../../theme/ambient_theme.dart';
import '../widgets/tv_ambient_bg.dart';

class TvNowPlayingScreen extends ConsumerStatefulWidget {
  const TvNowPlayingScreen({super.key});

  @override
  ConsumerState<TvNowPlayingScreen> createState() => _TvNowPlayingScreenState();
}

class _TvNowPlayingScreenState extends ConsumerState<TvNowPlayingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _enterCtrl;
  late final Animation<double>   _enterAnim;

  @override
  void initState() {
    super.initState();
    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    )..forward();
    _enterAnim = CurvedAnimation(parent: _enterCtrl, curve: Curves.easeOut);
  }

  @override
  void dispose() {
    _enterCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final handler = ref.read(audioHandlerProvider);
    final ambient = ref.watch(ambientThemeProvider);

    return PopScope(
      onPopInvokedWithResult: (_, _) => _enterCtrl.reverse(),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
          child: Focus(
            autofocus: true,
            onKeyEvent: (node, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;
              final key = event.logicalKey;
              if (key == LogicalKeyboardKey.goBack ||
                  key == LogicalKeyboardKey.escape) {
                Navigator.maybePop(context);
                return KeyEventResult.handled;
              }
              // D-pad left/right on the top-level = skip tracks
              if (key == LogicalKeyboardKey.arrowLeft) {
                handler.skipToPrevious();
                return KeyEventResult.handled;
              }
              if (key == LogicalKeyboardKey.arrowRight) {
                handler.skipToNext();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: StreamBuilder<MediaItem?>(
              stream: handler.mediaItem,
              builder: (context, snap) {
                final item = snap.data;
                final artUrl = (item?.extras?['artworkHttpsUrl'] as String?)
                    ?? item?.artUri?.toString();

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    TvAmbientBackground(ambient: ambient, artUrl: artUrl),

                    // Extra darkening so art and text pop
                    const ColoredBox(color: Color(0x33000000)),

                    FadeTransition(
                      opacity: _enterAnim,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.04),
                          end:   Offset.zero,
                        ).animate(_enterAnim),
                        child: _NowPlayingLayout(
                          handler: handler,
                          item:    item,
                          artUrl:  artUrl,
                          ambient: ambient,
                          onDismiss: () => Navigator.maybePop(context),
                        ),
                      ),
                    ),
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

class _NowPlayingLayout extends StatelessWidget {
  final VibeAudioHandler handler;
  final MediaItem?       item;
  final String?          artUrl;
  final AmbientTheme     ambient;
  final VoidCallback     onDismiss;

  const _NowPlayingLayout({
    required this.handler,
    required this.item,
    required this.artUrl,
    required this.ambient,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final size   = MediaQuery.of(context).size;
    final artSz  = (size.height * 0.68).clamp(240.0, 520.0);

    return SafeArea(
      child: Row(
        children: [
          // ── LEFT: massive album art ───────────────────────────────────
          SizedBox(
            width: size.width * 0.46,
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Back button above art
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 32, bottom: 20),
                      child: _DismissButton(onTap: onDismiss, ambient: ambient),
                    ),
                  ),
                  _ArtworkStage(
                    artUrl:  artUrl,
                    size:    artSz,
                    ambient: ambient,
                  ),
                  const SizedBox(height: 20),
                  // Skip hint under art
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.arrow_back_ios_rounded,
                          size: 11, color: Colors.white.withAlpha(0x33)),
                      const SizedBox(width: 6),
                      Text(
                        'D-pad to skip',
                        style: TextStyle(
                          color: Colors.white.withAlpha(0x33),
                          fontSize: 11,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(Icons.arrow_forward_ios_rounded,
                          size: 11, color: Colors.white.withAlpha(0x33)),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Thin separator
          Container(
            width: 1,
            margin: const EdgeInsets.symmetric(vertical: 48),
            color: Colors.white.withAlpha(0x0F),
          ),

          // ── RIGHT: editorial info + controls ─────────────────────────
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(48, 0, 40, 0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // "NOW PLAYING" label
                  Text(
                    'NOW PLAYING',
                    style: TextStyle(
                      color: ambient.waveformActive.withAlpha(0xBB),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 3,
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Track title — HUGE
                  Text(
                    item?.title ?? '—',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color:      Colors.white,
                      fontSize:   38,
                      fontWeight: FontWeight.w800,
                      height:     1.1,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Artist
                  Text(
                    item?.artist ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color:    Colors.white.withAlpha(0xCC),
                      fontSize: 22,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 4),

                  // Album
                  Text(
                    item?.album ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color:    Colors.white.withAlpha(0x60),
                      fontSize: 16,
                    ),
                  ),

                  const SizedBox(height: 40),

                  // Progress bar
                  _TvProgressBar(handler: handler, ambient: ambient),

                  const SizedBox(height: 36),

                  // Main transport controls
                  _TransportControls(handler: handler, ambient: ambient),

                  const SizedBox(height: 48),

                  // Up Next queue preview
                  _UpNextPreview(handler: handler, ambient: ambient),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Large album art with glow halo ───────────────────────────────────────────
class _ArtworkStage extends StatelessWidget {
  final String?      artUrl;
  final double       size;
  final AmbientTheme ambient;

  const _ArtworkStage({
    required this.artUrl,
    required this.size,
    required this.ambient,
  });

  @override
  Widget build(BuildContext context) {
    // Glow halos are Positioned so they paint outside the box without
    // contributing to the Stack's layout size. Previously they were non-
    // Positioned (size×1.25 and size×1.08), which expanded the Stack to
    // size×1.25 and caused "bottom overflowed" in the parent Column.
    final outerPad = size * 0.125; // half of (1.25 - 1.0) * size
    final innerPad = size * 0.04;  // half of (1.08 - 1.0) * size
    final glowAlpha = ambient.glowScale.clamp(0.0, 1.0);

    return SizedBox(
      width:  size,
      height: size,
      child: Stack(
        alignment:    Alignment.center,
        clipBehavior: Clip.none,
        children: [
          // Outer glow — Positioned so it paints outside without affecting layout
          Positioned(
            left:   -outerPad,
            right:  -outerPad,
            top:    -outerPad,
            bottom: -outerPad,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    ambient.artworkGlow.withAlpha((0x66 * glowAlpha).round()),
                    ambient.artworkGlow.withAlpha(0),
                  ],
                  stops: const [0.3, 1.0],
                ),
              ),
            ),
          ),
          // Inner glow — same treatment
          Positioned(
            left:   -innerPad,
            right:  -innerPad,
            top:    -innerPad,
            bottom: -innerPad,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    ambient.artworkGlow.withAlpha((0x99 * glowAlpha).round()),
                    ambient.artworkGlow.withAlpha(0),
                  ],
                  stops: const [0.25, 1.0],
                ),
              ),
            ),
          ),
          // Art — the only non-Positioned child, so it sets the Stack layout
          Container(
            width:  size,
            height: size,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color:        Colors.black.withAlpha(0xAA),
                  blurRadius:   40,
                  offset:       const Offset(0, 12),
                  spreadRadius: -8,
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: artUrl != null
                  ? CachedNetworkImage(
                      imageUrl:    artUrl!,
                      fit:         BoxFit.cover,
                      placeholder: (_, _) =>
                          const ColoredBox(color: Color(0xFF16162A)),
                      errorWidget: (_, _, _) =>
                          const ColoredBox(color: Color(0xFF16162A)),
                    )
                  : const ColoredBox(
                      color: Color(0xFF16162A),
                      child: Center(
                        child: Icon(Icons.album_rounded,
                            color: Colors.white24, size: 60),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Minimal glowing progress bar ─────────────────────────────────────────────
class _TvProgressBar extends StatefulWidget {
  final VibeAudioHandler handler;
  final AmbientTheme     ambient;
  const _TvProgressBar({required this.handler, required this.ambient});

  @override
  State<_TvProgressBar> createState() => _TvProgressBarState();
}

class _TvProgressBarState extends State<_TvProgressBar> {
  bool _focused = false;

  static String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration>(
      stream: widget.handler.positionStream,
      builder: (context, posSnap) {
        final pos = posSnap.data ?? Duration.zero;
        final dur = widget.handler.duration ?? Duration.zero;
        final progress = dur.inMilliseconds > 0
            ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
            : 0.0;
        final accent = widget.ambient.waveformActive;

        return Focus(
          onFocusChange: (v) => setState(() => _focused = v),
          onKeyEvent: (node, event) {
            if (event is! KeyDownEvent) return KeyEventResult.ignored;
            if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
              final target = pos - const Duration(seconds: 10);
              widget.handler.seek(target < Duration.zero ? Duration.zero : target);
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
              final target = pos + const Duration(seconds: 10);
              widget.handler.seek(
                  target > dur ? dur : target);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Bar
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                height: _focused ? 6 : 3,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final w = constraints.maxWidth;
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // Track background
                        Positioned.fill(
                          child: Container(
                            decoration: BoxDecoration(
                              color:        Colors.white.withAlpha(0x22),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                        // Played portion
                        Positioned(
                          left: 0, top: 0, bottom: 0,
                          width: (w * progress).clamp(0, w),
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  widget.ambient.waveformAnchor,
                                  accent,
                                ],
                              ),
                              borderRadius: BorderRadius.circular(3),
                              boxShadow: [
                                BoxShadow(
                                  color:      accent.withAlpha(0xAA),
                                  blurRadius: 8,
                                ),
                              ],
                            ),
                          ),
                        ),
                        // Glowing dot at playhead
                        if (progress > 0.0 && progress < 1.0)
                          Positioned(
                            left: (w * progress).clamp(0, w) - 5,
                            top:  _focused ? -4 : -3,
                            child: Container(
                              width:  _focused ? 14 : 10,
                              height: _focused ? 14 : 10,
                              decoration: BoxDecoration(
                                color:  Colors.white,
                                shape:  BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color:      accent,
                                    blurRadius: 10,
                                    spreadRadius: 1,
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              // Timestamps
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(_fmt(pos),
                      style: TextStyle(
                        color: Colors.white.withAlpha(0x77),
                        fontSize: 13,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      )),
                  if (_focused)
                    Text('← → seek 10s',
                        style: TextStyle(
                          color: accent.withAlpha(0x99),
                          fontSize: 11,
                          letterSpacing: 0.4,
                        )),
                  Text(_fmt(dur),
                      style: TextStyle(
                        color: Colors.white.withAlpha(0x77),
                        fontSize: 13,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      )),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

// ── Transport controls ────────────────────────────────────────────────────────
class _TransportControls extends StatelessWidget {
  final VibeAudioHandler handler;
  final AmbientTheme     ambient;

  const _TransportControls({required this.handler, required this.ambient});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PlaybackState>(
      stream: handler.playbackState,
      builder: (context, snap) {
        final isPlaying = snap.data?.playing ?? false;

        return Row(
          children: [
            _TvIconButton(
              icon:        Icons.skip_previous_rounded,
              size:        40,
              accentColor: ambient.waveformActive,
              onTap:       handler.skipToPrevious,
            ),
            const SizedBox(width: 24),
            _TvIconButton(
              icon:        isPlaying
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
              size:        56,
              accentColor: ambient.playButtonColor,
              filled:      true,
              onTap:       isPlaying ? handler.pause : handler.play,
            ),
            const SizedBox(width: 24),
            _TvIconButton(
              icon:        Icons.skip_next_rounded,
              size:        40,
              accentColor: ambient.waveformActive,
              onTap:       handler.skipToNext,
            ),
            const SizedBox(width: 32),
            StreamBuilder<bool>(
              stream: handler.shuffleModeEnabledStream,
              builder: (_, snap) {
                final on = snap.data ?? false;
                return _TvIconButton(
                  icon:        Icons.shuffle_rounded,
                  size:        26,
                  accentColor: on
                      ? ambient.waveformActive
                      : Colors.white.withAlpha(0x44),
                  onTap: () => handler.setShuffleMode(
                    on
                        ? AudioServiceShuffleMode.none
                        : AudioServiceShuffleMode.all,
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

// ── Queue preview — Up Next ───────────────────────────────────────────────────
class _UpNextPreview extends StatelessWidget {
  final VibeAudioHandler handler;
  final AmbientTheme     ambient;

  const _UpNextPreview({required this.handler, required this.ambient});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<MediaItem>>(
      stream: handler.queue,
      builder: (context, qSnap) {
        return StreamBuilder<MediaItem?>(
          stream: handler.mediaItem,
          builder: (context, mSnap) {
            final allTracks = qSnap.data ?? handler.queue.value;
            final currentId = mSnap.data?.id;
            final currentIdx = allTracks.indexWhere((t) => t.id == currentId);
            final upNext = currentIdx >= 0 && currentIdx + 1 < allTracks.length
                ? allTracks.sublist(currentIdx + 1, min(currentIdx + 4, allTracks.length))
                : <MediaItem>[];

            if (upNext.isEmpty) return const SizedBox.shrink();

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'UP NEXT',
                  style: TextStyle(
                    color:       ambient.waveformActive.withAlpha(0xBB),
                    fontSize:    11,
                    fontWeight:  FontWeight.w600,
                    letterSpacing: 3,
                  ),
                ),
                const SizedBox(height: 14),
                ...upNext.map((t) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      if (t.artUri != null)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: CachedNetworkImage(
                            imageUrl: t.artUri.toString(),
                            width: 36, height: 36,
                            fit: BoxFit.cover,
                            errorWidget: (_, _, _) =>
                                Container(width: 36, height: 36,
                                    color: const Color(0xFF16162A)),
                          ),
                        )
                      else
                        Container(width: 36, height: 36,
                            decoration: BoxDecoration(
                              color: const Color(0xFF16162A),
                              borderRadius: BorderRadius.circular(4),
                            )),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(t.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                )),
                            Text(t.artist ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withAlpha(0x60),
                                  fontSize: 12,
                                )),
                          ],
                        ),
                      ),
                    ],
                  ),
                )),
              ],
            );
          },
        );
      },
    );
  }
}

// ── Dismiss / back button ─────────────────────────────────────────────────────
class _DismissButton extends StatefulWidget {
  final VoidCallback onTap;
  final AmbientTheme ambient;
  const _DismissButton({required this.onTap, required this.ambient});

  @override
  State<_DismissButton> createState() => _DismissButtonState();
}

class _DismissButtonState extends State<_DismissButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      onFocusChange: (v) => setState(() => _focused = v),
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
             event.logicalKey == LogicalKeyboardKey.enter)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color:        _focused
                ? widget.ambient.waveformActive.withAlpha(0x22)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: _focused
                  ? widget.ambient.waveformActive.withAlpha(0x88)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.keyboard_arrow_down_rounded,
                  size:  20,
                  color: Colors.white.withAlpha(0x99)),
              const SizedBox(width: 6),
              Text('Back',
                  style: TextStyle(
                    color:    Colors.white.withAlpha(0x99),
                    fontSize: 14,
                  )),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Generic focusable icon button ────────────────────────────────────────────
class _TvIconButton extends StatefulWidget {
  final IconData     icon;
  final double       size;
  final Color        accentColor;
  final bool         filled;
  final VoidCallback onTap;

  const _TvIconButton({
    required this.icon,
    required this.size,
    required this.accentColor,
    this.filled = false,
    required this.onTap,
  });

  @override
  State<_TvIconButton> createState() => _TvIconButtonState();
}

class _TvIconButtonState extends State<_TvIconButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final accent = widget.accentColor;
    final btnSz  = widget.size + 20.0;

    return Focus(
      onFocusChange: (v) => setState(() => _focused = v),
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
             event.logicalKey == LogicalKeyboardKey.enter)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width:  btnSz,
          height: btnSz,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.filled
                ? (_focused
                    ? Color.lerp(accent, Colors.white, 0.15)
                    : accent)
                : (_focused
                    ? accent.withAlpha(0x22)
                    : Colors.transparent),
            boxShadow: (widget.filled || _focused)
                ? [BoxShadow(
                    color:      accent.withAlpha(_focused ? 0xAA : 0x66),
                    blurRadius: _focused ? 24 : 16,
                  )]
                : [],
          ),
          child: Icon(
            widget.icon,
            size:  widget.size,
            color: widget.filled
                ? Colors.white
                : (_focused ? accent : Colors.white.withAlpha(0xCC)),
          ),
        ),
      ),
    );
  }
}
