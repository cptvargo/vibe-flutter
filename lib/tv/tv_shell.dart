import 'dart:async';
import 'dart:ui';
import 'package:audio_service/audio_service.dart';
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
import 'screens/tv_search_screen.dart';

class TvShell extends ConsumerStatefulWidget {
  const TvShell({super.key});

  @override
  ConsumerState<TvShell> createState() => _TvShellState();
}

class _TvShellState extends ConsumerState<TvShell> {
  TvTab  _tab      = TvTab.home;
  bool   _dimmed   = false;
  Timer? _idleTimer;

  StreamSubscription<MediaItem?>? _mediaSub;
  String? _currentTrackId;

  // FocusNodes for each rail item so we can programmatically jump to the rail
  // when the user presses D-pad Left from the content area.
  final _homeFocus    = FocusNode(debugLabel: 'rail-home');
  final _libraryFocus = FocusNode(debugLabel: 'rail-library');
  final _searchFocus  = FocusNode(debugLabel: 'rail-search');

  @override
  void initState() {
    super.initState();
    _resetIdleTimer();
    // Use HardwareKeyboard so we can detect keys without consuming them —
    // the focus tree still gets every event normally.
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _listenToTrackChanges();
      // Start focus on the home rail item so the user can navigate immediately.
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
    _searchFocus.dispose();
    super.dispose();
  }

  // ── Idle timer ─────────────────────────────────────────────────────────────

  bool _onHardwareKey(KeyEvent event) {
    if (event is KeyDownEvent) _resetIdleTimer();
    return false; // never consume — let the focus tree handle it
  }

  void _resetIdleTimer() {
    _idleTimer?.cancel();
    if (_dimmed && mounted) setState(() => _dimmed = false);
    _idleTimer = Timer(const Duration(seconds: 90), () {
      if (mounted) setState(() => _dimmed = true);
    });
  }

  // ── Palette / ambient color extraction (mirrors main_shell.dart) ───────────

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

  // ── Jump focus to the rail when D-pad Left is pressed in content ───────────

  FocusNode get _activeFocusForTab => switch (_tab) {
    TvTab.home    => _homeFocus,
    TvTab.library => _libraryFocus,
    TvTab.search  => _searchFocus,
  };

  @override
  Widget build(BuildContext context) {
    final ambient = ref.watch(ambientThemeProvider);
    final handler = ref.read(audioHandlerProvider);
    final artUrl  = handler.mediaItem.value?.extras?['artworkHttpsUrl'] as String?
                 ?? handler.mediaItem.value?.artUri?.toString();

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // ── Ambient background ─────────────────────────────────────
            StreamBuilder<PlaybackState>(
              stream: handler.playbackState,
              builder: (_, snap) => TvAmbientBackground(
                ambient:   ambient,
                artUrl:    artUrl,
                isPlaying: snap.data?.playing ?? false,
              ),
            ),

            // ── Main layout: left rail + content ───────────────────────
            Row(
              children: [
                // ── Left rail (always receives D-pad Left from content) ─
                TvLeftRail(
                  selected:        _tab,
                  accentColor:     ambient.waveformActive,
                  onSelect:        (tab) {
                    setState(() => _tab = tab);
                    // After switching tabs, return focus to content —
                    // the new screen will auto-focus its first element.
                  },
                  homeFocusNode:    _homeFocus,
                  libraryFocusNode: _libraryFocus,
                  searchFocusNode:  _searchFocus,
                  onRailRight: () {
                    // D-pad Right on rail → move focus into the content area.
                    // The content's FocusTraversalGroup picks the nearest node.
                    FocusScope.of(context).focusInDirection(TraversalDirection.right);
                  },
                ),

                Container(width: 1, color: Colors.white.withAlpha(0x0D)),

                // ── Content area ───────────────────────────────────────
                Expanded(
                  child: Focus(
                    // Intercept D-pad Left at the content boundary to jump
                    // back to the rail.
                    onKeyEvent: (node, event) {
                      if (event is KeyDownEvent &&
                          event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                        // Only jump to rail when already at the leftmost focusable
                        // element (i.e. normal traversal found nothing to the left).
                        final moved = node.focusInDirection(TraversalDirection.left);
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
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim, child: child,
                      ),
                      child: KeyedSubtree(
                        key: ValueKey(_tab),
                        child: switch (_tab) {
                          TvTab.home    => const TvHomeScreen(),
                          TvTab.library => const TvLibraryScreen(),
                          TvTab.search  => const TvSearchScreen(),
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),

            // ── Cinematic screensaver ──────────────────────────────────
            if (_dimmed)
              _IdleOverlay(
                artUrl:  artUrl,
                handler: handler,
                ambient: ambient,
                onWake:  _resetIdleTimer,
              ),
          ],
        ),
      ),
      ), // SafeArea
    );
  }
}

// ── Cinematic screensaver overlay ────────────────────────────────────────────
class _IdleOverlay extends StatefulWidget {
  final String?          artUrl;
  final VibeAudioHandler handler;
  final AmbientTheme     ambient;
  final VoidCallback     onWake;

  const _IdleOverlay({
    required this.artUrl,
    required this.handler,
    required this.ambient,
    required this.onWake,
  });

  @override
  State<_IdleOverlay> createState() => _IdleOverlayState();
}

class _IdleOverlayState extends State<_IdleOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _kenBurns;
  late final Animation<double>   _scale;
  late final Animation<Offset>   _pan;
  Timer?  _clockTimer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _kenBurns = AnimationController(
      vsync:    this,
      duration: const Duration(seconds: 30),
    )..repeat(reverse: true);

    // Very subtle zoom — 1.0 to 1.04 so the album art stays fully visible
    _scale = Tween<double>(begin: 1.0, end: 1.04).animate(
      CurvedAnimation(parent: _kenBurns, curve: Curves.easeInOut),
    );
    // Pan not needed since we're using BoxFit.cover on a contained art frame
    _pan = Tween<Offset>(
      begin: Offset.zero,
      end:   Offset.zero,
    ).animate(_kenBurns);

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

    return GestureDetector(
      onTap: widget.onWake,
      child: Focus(
        autofocus: true,
        onKeyEvent: (_, __) {
          widget.onWake();
          return KeyEventResult.handled;
        },
        child: StreamBuilder<MediaItem?>(
          stream: widget.handler.mediaItem,
          builder: (context, snap) {
            final item   = snap.data;
            final artUrl = item?.extras?['artworkHttpsUrl'] as String?
                        ?? item?.artUri?.toString()
                        ?? widget.artUrl;

            // Bump the URL to 1080px so the artwork isn't pixelated on TV
            final hdUrl = artUrl != null
                ? artUrl
                    .replaceAll(RegExp(r'fillHeight=\d+'), 'fillHeight=1080')
                    .replaceAll(RegExp(r'fillWidth=\d+'),  'fillWidth=1080')
                : null;

            return Stack(
              fit: StackFit.expand,
              children: [
                // ── Layer 1: blurred full-bleed background ──────────────
                // This fills the screen with the album's color/vibe but
                // stays blurry so it doesn't compete with the crisp art.
                if (hdUrl != null)
                  ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 50, sigmaY: 50, tileMode: TileMode.mirror),
                    child: Image.network(hdUrl, fit: BoxFit.cover),
                  )
                else
                  const ColoredBox(color: Color(0xFF0A0A0A)),

                // Extra darkening so the crisp art pops
                const ColoredBox(color: Color(0x88000000)),

                // ── Layer 2: crisp album art, full cover, Ken Burns ─────
                // BoxFit.contain keeps the entire artwork visible — no
                // faces cropped. The subtle Ken Burns runs on this layer.
                if (hdUrl != null)
                  Center(
                    child: AnimatedBuilder(
                      animation: _kenBurns,
                      builder: (_, __) => Transform.scale(
                        scale: _scale.value,
                        child: Container(
                          constraints: BoxConstraints(
                            maxHeight: MediaQuery.of(context).size.height * 0.60,
                            maxWidth:  MediaQuery.of(context).size.height * 0.60,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color:      Colors.black.withAlpha(0xCC),
                                blurRadius: 60,
                                offset:     const Offset(0, 20),
                                spreadRadius: -10,
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Image.network(
                              hdUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                // ── Dark gradient — heavier at top and bottom ───────────
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end:   Alignment.bottomCenter,
                      colors: [
                        Colors.black.withAlpha(0xCC),
                        Colors.black.withAlpha(0x33),
                        Colors.black.withAlpha(0x33),
                        Colors.black.withAlpha(0xEE),
                      ],
                      stops: const [0.0, 0.25, 0.65, 1.0],
                    ),
                  ),
                ),

                // ── Accent glow at the bottom center ───────────────────
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    height: 300,
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center:  Alignment.bottomCenter,
                        radius:  1.2,
                        colors: [
                          accent.withAlpha(0x44),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),

                // ── Clock — upper center ────────────────────────────────
                Positioned(
                  top:   80,
                  left:  0,
                  right: 0,
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _timeStr,
                            style: TextStyle(
                              color:      Colors.white,
                              fontSize:   120,
                              fontWeight: FontWeight.w200,
                              letterSpacing: -4,
                              height:     1.0,
                              shadows: [
                                Shadow(
                                  color:      Colors.black.withAlpha(0x99),
                                  blurRadius: 24,
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(top: 20, left: 8),
                            child: Text(
                              _ampm,
                              style: TextStyle(
                                color:      Colors.white.withAlpha(0x88),
                                fontSize:   28,
                                fontWeight: FontWeight.w300,
                                letterSpacing: 2,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _dateStr,
                        style: TextStyle(
                          color:       Colors.white.withAlpha(0x77),
                          fontSize:    22,
                          fontWeight:  FontWeight.w300,
                          letterSpacing: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),

                // ── Now playing info — bottom left ──────────────────────
                if (item != null)
                  Positioned(
                    left:   56,
                    bottom: 56,
                    right:  56,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        // Small album art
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
                        // Track info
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
                                  color:      Colors.white,
                                  fontSize:   22,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${item.artist ?? ''}  ·  ${item.album ?? ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color:    Colors.white.withAlpha(0x88),
                                  fontSize: 16,
                                  fontWeight: FontWeight.w300,
                                ),
                              ),
                            ],
                          ),
                        ),

                        // ViBE logo on the far right
                        Padding(
                          padding: const EdgeInsets.only(left: 24),
                          child: Text(
                            'ViBE',
                            style: TextStyle(
                              color:      accent.withAlpha(0xCC),
                              fontSize:   28,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -1,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  // No track — just show the ViBE logo bottom right
                  Positioned(
                    right:  56,
                    bottom: 56,
                    child: Text(
                      'ViBE',
                      style: TextStyle(
                        color:      accent.withAlpha(0xCC),
                        fontSize:   36,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1,
                      ),
                    ),
                  ),

                // ── Wake hint — very subtle ─────────────────────────────
                Positioned(
                  bottom: 24,
                  left: 0, right: 0,
                  child: Text(
                    'PRESS ANY BUTTON TO WAKE',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color:       Colors.white.withAlpha(0x28),
                      fontSize:    11,
                      letterSpacing: 3,
                      fontWeight:  FontWeight.w400,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
