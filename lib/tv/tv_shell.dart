import 'dart:async';
import 'dart:ui';
import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../audio/audio_handler.dart';
import '../providers.dart';
import '../theme/palette_service.dart';
import '../theme/ambient_theme.dart';
import 'tv_tab.dart';
import 'widgets/tv_ambient_bg.dart';
import 'widgets/tv_left_rail.dart';
import 'screens/tv_home_screen.dart';
import 'screens/tv_library_screen.dart';
import 'screens/tv_mix_screen.dart';
import 'screens/tv_now_playing_screen.dart';
import 'screens/tv_search_screen.dart';

class TvShell extends ConsumerStatefulWidget {
  const TvShell({super.key});

  @override
  ConsumerState<TvShell> createState() => _TvShellState();
}

class _TvShellState extends ConsumerState<TvShell> {
  TvTab  _tab = TvTab.home;
  Timer? _idleTimer;

  StreamSubscription<MediaItem?>? _mediaSub;
  String? _currentTrackId;

  final _homeFocus    = FocusNode(debugLabel: 'rail-home');
  final _libraryFocus = FocusNode(debugLabel: 'rail-library');
  final _mixFocus     = FocusNode(debugLabel: 'rail-mix');
  final _searchFocus  = FocusNode(debugLabel: 'rail-search');

  @override
  void initState() {
    super.initState();
    _resetIdleTimer();
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _listenToTrackChanges();
      _homeFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    _mediaSub?.cancel();
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _homeFocus.dispose();
    _libraryFocus.dispose();
    _mixFocus.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  // ── Idle / screensaver ─────────────────────────────────────────────────────

  bool _onHardwareKey(KeyEvent event) {
    if (event is KeyDownEvent) _resetIdleTimer();
    return false;
  }

  void _resetIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = Timer(const Duration(seconds: 90), _pushScreensaver);
  }

  void _pushScreensaver() {
    if (!mounted) return;
    Navigator.push(
      context,
      PageRouteBuilder(
        opaque:                  true,
        barrierColor:            Colors.transparent,
        pageBuilder:             (_, anim, __) => FadeTransition(
          opacity: anim,
          child: TvScreensaverScreen(
            handler: ref.read(audioHandlerProvider),
            ambient: ref.read(ambientThemeProvider),
          ),
        ),
        transitionDuration:        const Duration(milliseconds: 500),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        transitionsBuilder:        (_, anim, __, child) => child,
      ),
    );
  }

  // ── Open full player ───────────────────────────────────────────────────────

  void _openPlayer() {
    Navigator.push(
      context,
      PageRouteBuilder(
        pageBuilder: (_, anim, __) => FadeTransition(
          opacity: anim,
          child: const TvNowPlayingScreen(),
        ),
        transitionDuration: const Duration(milliseconds: 250),
      ),
    );
  }

  // ── Palette / ambient ──────────────────────────────────────────────────────

  void _listenToTrackChanges() {
    final handler = ref.read(audioHandlerProvider);
    _mediaSub = handler.mediaItem.listen((item) async {
      if (!mounted || item == null) return;
      _currentTrackId = item.id;
      final capturedId = item.id;

      final blurHash  = item.extras?['blurHash'] as String?;
      final bootstrap = PaletteService.fromBlurHash(blurHash);
      if (bootstrap != null && mounted && _currentTrackId == capturedId) {
        ref.read(paletteProvider.notifier).state = bootstrap;
      }

      final colorUrl = item.extras?['colorUrl'] as String?;
      if (colorUrl == null || colorUrl.isEmpty) return;
      final palette = await PaletteService.extractFromUrl(colorUrl, capturedId);
      if (palette != null && mounted && _currentTrackId == capturedId) {
        ref.read(paletteProvider.notifier).state = palette;
      }
    });
  }

  FocusNode get _activeFocusForTab => switch (_tab) {
    TvTab.home    => _homeFocus,
    TvTab.library => _libraryFocus,
    TvTab.mix     => _mixFocus,
    TvTab.search  => _searchFocus,
  };

  @override
  Widget build(BuildContext context) {
    final ambient = ref.watch(ambientThemeProvider);
    final handler = ref.read(audioHandlerProvider);

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // ── Ambient background ────────────────────────────────────
              StreamBuilder<MediaItem?>(
                stream: handler.mediaItem,
                builder: (_, snap) {
                  final artUrl = snap.data?.extras?['artworkHttpsUrl'] as String?
                              ?? snap.data?.artUri?.toString();
                  return TvAmbientBackground(ambient: ambient, artUrl: artUrl);
                },
              ),

              // ── Main layout: rail + content + mini player ─────────────
              Column(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        TvLeftRail(
                          selected:         _tab,
                          accentColor:      ambient.waveformActive,
                          onSelect:         (tab) => setState(() => _tab = tab),
                          homeFocusNode:    _homeFocus,
                          libraryFocusNode: _libraryFocus,
                          mixFocusNode:     _mixFocus,
                          searchFocusNode:  _searchFocus,
                          onRailRight: () => FocusScope.of(context)
                              .focusInDirection(TraversalDirection.right),
                        ),

                        Container(width: 1, color: Colors.white.withAlpha(0x0D)),

                        Expanded(
                          child: Focus(
                            canRequestFocus: false,
                            onKeyEvent: (node, event) {
                              if (event is KeyDownEvent &&
                                  event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                                final moved = node.focusInDirection(
                                    TraversalDirection.left);
                                if (!moved) {
                                  _activeFocusForTab.requestFocus();
                                  return KeyEventResult.handled;
                                }
                              }
                              return KeyEventResult.ignored;
                            },
                            child: AnimatedSwitcher(
                              duration:       const Duration(milliseconds: 280),
                              switchInCurve:  Curves.easeOut,
                              switchOutCurve: Curves.easeIn,
                              transitionBuilder: (child, anim) =>
                                  FadeTransition(opacity: anim, child: child),
                              child: KeyedSubtree(
                                key: ValueKey(_tab),
                                child: switch (_tab) {
                                  TvTab.home    => const TvHomeScreen(),
                                  TvTab.library => const TvLibraryScreen(),
                                  TvTab.mix     => const TvMixScreen(),
                                  TvTab.search  => const TvSearchScreen(),
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // ── Mini player bar ───────────────────────────────────
                  _MiniPlayerBar(
                    handler:       handler,
                    ambient:       ambient,
                    onOpenPlayer:  _openPlayer,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Mini player bar ──────────────────────────────────────────────────────────

class _MiniPlayerBar extends StatefulWidget {
  final VibeAudioHandler handler;
  final AmbientTheme     ambient;
  final VoidCallback     onOpenPlayer;

  const _MiniPlayerBar({
    required this.handler,
    required this.ambient,
    required this.onOpenPlayer,
  });

  @override
  State<_MiniPlayerBar> createState() => _MiniPlayerBarState();
}

class _MiniPlayerBarState extends State<_MiniPlayerBar> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<MediaItem?>(
      stream: widget.handler.mediaItem,
      builder: (_, snap) {
        final item = snap.data;
        if (item == null) return const SizedBox.shrink();

        final artUrl = item.extras?['artworkHttpsUrl'] as String?
                    ?? item.artUri?.toString();
        final accent = widget.ambient.waveformActive;

        return Container(
          height: 68,
          decoration: BoxDecoration(
            color:  const Color(0xCC000000),
            border: Border(
              top: BorderSide(color: Colors.white.withAlpha(0x14)),
            ),
          ),
          child: Focus(
            onFocusChange: (v) => setState(() => _focused = v),
            onKeyEvent: (_, event) {
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.select ||
                   event.logicalKey == LogicalKeyboardKey.enter)) {
                widget.onOpenPlayer();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: GestureDetector(
              onTap: widget.onOpenPlayer,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                color: _focused
                    ? accent.withAlpha(0x18)
                    : Colors.transparent,
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(
                  children: [
                    // Album art
                    Container(
                      width:  44,
                      height: 44,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        color:        const Color(0xFF16162A),
                        boxShadow: [
                          BoxShadow(
                            color:      Colors.black.withAlpha(0xAA),
                            blurRadius: 12,
                          ),
                        ],
                      ),
                      child: artUrl != null
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: CachedNetworkImage(
                                imageUrl: artUrl,
                                fit:      BoxFit.cover,
                                errorWidget: (_, __, ___) =>
                                    const SizedBox.shrink(),
                              ),
                            )
                          : const Icon(Icons.music_note_rounded,
                              color: Colors.white24, size: 20),
                    ),

                    const SizedBox(width: 16),

                    // Track info
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color:      _focused
                                  ? Colors.white
                                  : Colors.white.withAlpha(0xEE),
                              fontSize:   14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            item.artist ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color:    Colors.white.withAlpha(0x66),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(width: 16),

                    // Play / pause
                    _MiniPlayPause(
                      handler: widget.handler,
                      accent:  accent,
                    ),

                    const SizedBox(width: 20),

                    // Open player hint
                    Icon(
                      Icons.keyboard_arrow_up_rounded,
                      color: _focused
                          ? accent.withAlpha(0xBB)
                          : Colors.white.withAlpha(0x33),
                      size: 20,
                    ),

                    const SizedBox(width: 4),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ── Mini play/pause button ────────────────────────────────────────────────────

class _MiniPlayPause extends StatefulWidget {
  final VibeAudioHandler handler;
  final Color            accent;

  const _MiniPlayPause({required this.handler, required this.accent});

  @override
  State<_MiniPlayPause> createState() => _MiniPlayPauseState();
}

class _MiniPlayPauseState extends State<_MiniPlayPause> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PlaybackState>(
      stream: widget.handler.playbackState,
      builder: (_, snap) {
        final playing = snap.data?.playing ?? false;

        return Focus(
          onFocusChange: (v) => setState(() => _focused = v),
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent &&
                (event.logicalKey == LogicalKeyboardKey.select ||
                 event.logicalKey == LogicalKeyboardKey.enter)) {
              playing ? widget.handler.pause() : widget.handler.play();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: GestureDetector(
            onTap: playing ? widget.handler.pause : widget.handler.play,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width:  44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _focused
                    ? widget.accent.withAlpha(0x33)
                    : Colors.transparent,
              ),
              child: Icon(
                playing
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                size:  26,
                color: _focused
                    ? widget.accent
                    : Colors.white.withAlpha(0xBB),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ── Cinematic screensaver — pushed as Navigator route ────────────────────────
// Appears on top of ANY screen (now playing, album detail, etc.)

class TvScreensaverScreen extends StatefulWidget {
  final VibeAudioHandler handler;
  final AmbientTheme     ambient;

  const TvScreensaverScreen({
    super.key,
    required this.handler,
    required this.ambient,
  });

  @override
  State<TvScreensaverScreen> createState() => _TvScreensaverScreenState();
}

class _TvScreensaverScreenState extends State<TvScreensaverScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _kenBurns;
  late final Animation<double>   _scale;
  Timer?   _clockTimer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _kenBurns = AnimationController(
      vsync:    this,
      duration: const Duration(seconds: 30),
    )..repeat(reverse: true);
    _scale = Tween<double>(begin: 1.0, end: 1.04).animate(
      CurvedAnimation(parent: _kenBurns, curve: Curves.easeInOut),
    );
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _kenBurns.dispose();
    _clockTimer?.cancel();
    super.dispose();
  }

  String _pad(int n) => n.toString().padLeft(2, '0');

  String get _timeStr {
    final h = _now.hour > 12 ? _now.hour - 12 : (_now.hour == 0 ? 12 : _now.hour);
    return '${_pad(h)}:${_pad(_now.minute)}';
  }

  String get _ampm => _now.hour >= 12 ? 'PM' : 'AM';

  String get _dateStr {
    const days   = ['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
    const months = ['January','February','March','April','May','June',
                    'July','August','September','October','November','December'];
    return '${days[_now.weekday - 1]}, ${months[_now.month - 1]} ${_now.day}';
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.ambient.waveformActive;

    return Scaffold(
      backgroundColor: const Color(0xFF050508),
      body: GestureDetector(
      onTap: () => Navigator.maybePop(context),
      child: Focus(
        autofocus: true,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent) {
            Navigator.maybePop(context);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: StreamBuilder<MediaItem?>(
          stream: widget.handler.mediaItem,
          builder: (context, snap) {
            final item   = snap.data;
            final artUrl = item?.extras?['artworkHttpsUrl'] as String?
                        ?? item?.artUri?.toString();

            final hdUrl = artUrl != null
                ? artUrl
                    .replaceAll(RegExp(r'fillHeight=\d+'), 'fillHeight=1080')
                    .replaceAll(RegExp(r'fillWidth=\d+'),  'fillWidth=1080')
                : null;

            return Stack(
              fit: StackFit.expand,
              children: [
                // Blurred background
                if (hdUrl != null)
                  ImageFiltered(
                    imageFilter: ImageFilter.blur(
                        sigmaX: 50, sigmaY: 50, tileMode: TileMode.mirror),
                    child: Image.network(hdUrl, fit: BoxFit.cover),
                  )
                else
                  const ColoredBox(color: Color(0xFF0A0A0A)),

                const ColoredBox(color: Color(0x88000000)),

                // Crisp album art — Ken Burns
                if (hdUrl != null)
                  Center(
                    child: AnimatedBuilder(
                      animation: _kenBurns,
                      builder: (_, __) => Transform.scale(
                        scale: _scale.value,
                        child: Container(
                          constraints: BoxConstraints(
                            maxHeight: MediaQuery.of(context).size.height * 0.78,
                            maxWidth:  MediaQuery.of(context).size.height * 0.78,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color:        Colors.black.withAlpha(0xDD),
                                blurRadius:   80,
                                offset:       const Offset(0, 24),
                                spreadRadius: -16,
                              ),
                              BoxShadow(
                                color:      accent.withAlpha(0x33),
                                blurRadius: 60,
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(20),
                            child: Image.network(
                              hdUrl,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) =>
                                  const SizedBox.shrink(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                // Gradient scrim at bottom
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin:  Alignment.topCenter,
                      end:    Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.transparent,
                        Color(0xAA000000),
                        Color(0xEE000000),
                      ],
                      stops: [0.0, 0.55, 0.78, 1.0],
                    ),
                  ),
                ),

                // Clock — top-left corner
                Positioned(
                  top: 32, left: 44,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            _timeStr,
                            style: TextStyle(
                              color:         Colors.white.withAlpha(0xDD),
                              fontSize:      44,
                              fontWeight:    FontWeight.w300,
                              letterSpacing: -1,
                              height:        1.0,
                            ),
                          ),
                          Text(
                            ' $_ampm',
                            style: TextStyle(
                              color:         Colors.white.withAlpha(0x77),
                              fontSize:      16,
                              fontWeight:    FontWeight.w300,
                              letterSpacing: 1,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _dateStr,
                        style: TextStyle(
                          color:         Colors.white.withAlpha(0x55),
                          fontSize:      13,
                          fontWeight:    FontWeight.w300,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),

                // Now playing info — bottom
                if (item != null)
                  Positioned(
                    left:   56,
                    bottom: 56,
                    right:  56,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (artUrl != null)
                          Container(
                            width:  72,
                            height: 72,
                            margin: const EdgeInsets.only(right: 20),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              boxShadow: [
                                BoxShadow(
                                  color:      Colors.black.withAlpha(0xAA),
                                  blurRadius: 20,
                                  offset:     const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.network(artUrl, fit: BoxFit.cover),
                            ),
                          ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color:         Colors.white,
                                  fontSize:      22,
                                  fontWeight:    FontWeight.w600,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${item.artist ?? ''}  ·  ${item.album ?? ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color:      Colors.white.withAlpha(0x88),
                                  fontSize:   16,
                                  fontWeight: FontWeight.w300,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(left: 24),
                          child: Text(
                            'ViBE',
                            style: TextStyle(
                              color:         accent.withAlpha(0xCC),
                              fontSize:      28,
                              fontWeight:    FontWeight.w900,
                              letterSpacing: -1,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Positioned(
                    right:  56,
                    bottom: 56,
                    child: Text(
                      'ViBE',
                      style: TextStyle(
                        color:         accent.withAlpha(0xCC),
                        fontSize:      36,
                        fontWeight:    FontWeight.w900,
                        letterSpacing: -1,
                      ),
                    ),
                  ),

                // Wake hint
                Positioned(
                  bottom: 24,
                  left: 0, right: 0,
                  child: Text(
                    'PRESS ANY BUTTON TO WAKE',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color:         Colors.white.withAlpha(0x28),
                      fontSize:      11,
                      letterSpacing: 3,
                      fontWeight:    FontWeight.w400,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
      ),
    );
  }
}
