import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../audio/audio_handler.dart';
import '../providers.dart';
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

  @override
  void initState() {
    super.initState();
    _resetIdleTimer();
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    super.dispose();
  }

  void _resetIdleTimer() {
    _idleTimer?.cancel();
    if (_dimmed) setState(() => _dimmed = false);
    // Dim after 90 seconds of no input (screensaver-lite mode)
    _idleTimer = Timer(const Duration(seconds: 90), () {
      if (mounted) setState(() => _dimmed = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ambient = ref.watch(ambientThemeProvider);
    final handler = ref.read(audioHandlerProvider);
    final artUrl  = handler.mediaItem.value?.extras?['artworkHttpsUrl'] as String?
                 ?? handler.mediaItem.value?.artUri?.toString();

    return Scaffold(
      backgroundColor: Colors.black,
      body: MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
        child: KeyboardListener(
          focusNode: FocusNode()..requestFocus(),
          onKeyEvent: (_) => _resetIdleTimer(),
          child: GestureDetector(
            onTap: _resetIdleTimer,
            behavior: HitTestBehavior.translucent,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // ── Ambient background (whole screen) ──────────────────
                StreamBuilder<PlaybackState>(
                  stream: handler.playbackState,
                  builder: (_, snap) => TvAmbientBackground(
                    ambient:   ambient,
                    artUrl:    artUrl,
                    isPlaying: snap.data?.playing ?? false,
                  ),
                ),

                // ── Main layout: left rail + content ───────────────────
                Row(
                  children: [
                    // Slim nav rail
                    TvLeftRail(
                      selected:    _tab,
                      accentColor: ambient.waveformActive,
                      onSelect:    (tab) => setState(() => _tab = tab),
                    ),
                    // Hair-thin separator
                    Container(
                      width: 1,
                      color: Colors.white.withAlpha(0x0D),
                    ),
                    // Active screen
                    Expanded(
                      child: AnimatedSwitcher(
                        duration:        const Duration(milliseconds: 280),
                        switchInCurve:   Curves.easeOut,
                        switchOutCurve:  Curves.easeIn,
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: child,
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
                  ],
                ),

                // ── Idle dim overlay ───────────────────────────────────
                AnimatedOpacity(
                  opacity:  _dimmed ? 0.75 : 0.0,
                  duration: const Duration(seconds: 2),
                  child:    const ColoredBox(color: Colors.black),
                ),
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
        ),
      ),
    );
  }
}

// ── Idle/screensaver overlay ──────────────────────────────────────────────────
class _IdleOverlay extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onWake,
      child: Focus(
        autofocus: true,
        onKeyEvent: (_, __) {
          onWake();
          return KeyEventResult.handled;
        },
        child: StreamBuilder<MediaItem?>(
          stream: handler.mediaItem,
          builder: (context, snap) {
            final item = snap.data;
            return Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Color(0xCC000000)),
                Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (item != null) ...[
                        // Large clock-style track display
                        Text(
                          item.title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color:      Colors.white,
                            fontSize:   48,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          item.artist ?? '',
                          style: TextStyle(
                            color:    Colors.white.withAlpha(0x99),
                            fontSize: 24,
                          ),
                        ),
                      ] else ...[
                        Text(
                          'ViBE',
                          style: TextStyle(
                            color:      ambient.waveformActive,
                            fontSize:   64,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -2,
                          ),
                        ),
                      ],
                      const SizedBox(height: 48),
                      Text(
                        'Press any button to wake',
                        style: TextStyle(
                          color:       Colors.white.withAlpha(0x44),
                          fontSize:    14,
                          letterSpacing: 1.5,
                        ),
                      ),
                    ],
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
