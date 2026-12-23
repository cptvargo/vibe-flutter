import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../api/jellyfin_api.dart';
import '../../api/jellyfin_models.dart';
import '../../audio/audio_handler.dart';
import '../../providers.dart';
import '../../services/on_deck_service.dart';
import '../../services/recently_played_service.dart';
import '../../theme/ambient_theme.dart';
import '../widgets/tv_carousel.dart';
import '../widgets/tv_focus_card.dart';
import 'tv_now_playing_screen.dart';

class TvHomeScreen extends ConsumerStatefulWidget {
  const TvHomeScreen({super.key});

  @override
  ConsumerState<TvHomeScreen> createState() => _TvHomeScreenState();
}

class _TvHomeScreenState extends ConsumerState<TvHomeScreen> {
  List<TvCarouselItem> _onDeck       = [];
  List<TvCarouselItem> _recentAlbums = [];
  bool                 _loading      = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // On Deck from local sessions
    final sessions   = OnDeckService.getAllSessions();
    final recentTracks = RecentlyPlayedService.tracks;

    final deckItems = sessions.take(8).map((s) {
      final artUrl = JellyfinApi.imageUrl(s.albumId, size: 300);
      return TvCarouselItem(
        id:       s.albumId,
        imageUrl: artUrl,
        title:    s.albumTitle,
        subtitle: s.artist,
      );
    }).toList();

    // Recently played albums (deduplicated)
    final seen = <String>{};
    final recentItems = <TvCarouselItem>[];
    for (final t in recentTracks) {
      final aid = t.albumId;
      if (aid == null || seen.contains(aid)) continue;
      seen.add(aid);
      recentItems.add(TvCarouselItem(
        id:       aid,
        imageUrl: JellyfinApi.imageUrl(aid, size: 300),
        title:    t.album,
        subtitle: t.artist,
      ));
      if (recentItems.length >= 10) break;
    }

    // Pull recently added from Jellyfin if online
    List<TvCarouselItem> networkRecent = [];
    try {
      final result  = await JellyfinApi.getRecentAlbums(limit: 12);
      final rawList = (result['Items'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      networkRecent = rawList.map((a) {
        final id    = a['Id'] as String? ?? '';
        final name  = a['Name'] as String? ?? '';
        final artist = (a['AlbumArtist'] as String?)
            ?? (a['AlbumArtists'] as List?)?.firstOrNull?['Name'] as String?
            ?? '';
        return TvCarouselItem(
          id:       id,
          imageUrl: JellyfinApi.imageUrl(id, size: 300),
          title:    name,
          subtitle: artist,
        );
      }).where((i) => i.id.isNotEmpty).toList();
    } catch (_) {}

    if (mounted) {
      setState(() {
        _onDeck       = deckItems.isNotEmpty ? deckItems : recentItems;
        _recentAlbums = networkRecent.isNotEmpty ? networkRecent : recentItems;
        _loading      = false;
      });
    }
  }

  void _openNowPlaying(BuildContext ctx) {
    Navigator.of(ctx).push(
      PageRouteBuilder(
        pageBuilder: (_, anim, __) => FadeTransition(
          opacity: anim,
          child:   const TvNowPlayingScreen(),
        ),
        transitionDuration: const Duration(milliseconds: 400),
        barrierColor:       Colors.black54,
      ),
    );
  }

  Future<void> _playAlbum(String albumId) async {
    try {
      final result = await JellyfinApi.getAlbumTracks(albumId);
      final raw    = (result['Items'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      if (raw.isEmpty || !mounted) return;
      final tracks = raw.map((j) => VibeTrack.fromJellyfin(j)).toList();
      final handler = ref.read(audioHandlerProvider);
      await handler.playTracks(tracks);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final handler = ref.read(audioHandlerProvider);
    final ambient = ref.watch(ambientThemeProvider);

    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 20, 24, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── LEFT: The Stage ───────────────────────────────────────────
          SizedBox(
            width: MediaQuery.of(context).size.width * 0.34,
            child: _TheStage(
              handler:         handler,
              ambient:         ambient,
              onOpenPlayer:    () => _openNowPlaying(context),
            ),
          ),

          const SizedBox(width: 40),

          // ── RIGHT: Content sections ───────────────────────────────────
          Expanded(
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(
                      color: Color(0xFF7C3AED),
                      strokeWidth: 2,
                    ),
                  )
                : _ContentSections(
                    onDeck:       _onDeck,
                    recentAlbums: _recentAlbums,
                    ambient:      ambient,
                    currentTrackId: handler.mediaItem.value?.extras?['albumId'] as String?,
                    onAlbumTap:   _playAlbum,
                  ),
          ),
        ],
      ),
    );
  }
}

// ── The Stage: now-playing hero on the left ───────────────────────────────────
class _TheStage extends StatefulWidget {
  final VibeAudioHandler handler;
  final AmbientTheme     ambient;
  final VoidCallback     onOpenPlayer;

  const _TheStage({
    required this.handler,
    required this.ambient,
    required this.onOpenPlayer,
  });

  @override
  State<_TheStage> createState() => _TheStageState();
}

class _TheStageState extends State<_TheStage> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final accent      = widget.ambient.waveformActive;
    final screenH     = MediaQuery.of(context).size.height;
    // Subtract mini player bar (68px) so Stage fits in the reduced content area.
    final artSz       = ((screenH - 68) * 0.40).clamp(160.0, 350.0);

    return StreamBuilder<MediaItem?>(
      stream: widget.handler.mediaItem,
      builder: (context, snap) {
        final item   = snap.data;
        final artUrl = (item?.extras?['artworkHttpsUrl'] as String?)
            ?? item?.artUri?.toString();

        return Focus(
          onFocusChange: (v) => setState(() => _focused = v),
          onKeyEvent: (node, event) {
            if (event is! KeyDownEvent) return KeyEventResult.ignored;
            if (event.logicalKey == LogicalKeyboardKey.select ||
                event.logicalKey == LogicalKeyboardKey.enter) {
              widget.onOpenPlayer();
              return KeyEventResult.handled;
            }
            // Do NOT intercept D-pad arrows here — let them drive focus
            // traversal normally. D-pad Right moves focus to the On Deck
            // carousel; D-pad Left bubbles up to the shell boundary handler
            // which then jumps to the left rail.
            return KeyEventResult.ignored;
          },
          child: GestureDetector(
            onTap: widget.onOpenPlayer,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: _focused
                      ? accent.withAlpha(0x88)
                      : Colors.white.withAlpha(0x0A),
                  width: _focused ? 1.5 : 1,
                ),
                color: _focused
                    ? Colors.white.withAlpha(0x08)
                    : Colors.black.withAlpha(0x22),
                boxShadow: _focused
                    ? [BoxShadow(
                        color:      accent.withAlpha(0x33),
                        blurRadius: 40,
                        spreadRadius: 0,
                      )]
                    : [],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Section label
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      item != null ? 'THE STAGE' : 'NOTHING PLAYING',
                      style: TextStyle(
                        color:       accent.withAlpha(0xBB),
                        fontSize:    10,
                        fontWeight:  FontWeight.w600,
                        letterSpacing: 3,
                      ),
                    ),
                  ),

                  // Album art
                  Center(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width:  artSz,
                      height: artSz,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(
                            color:      Colors.black.withAlpha(0xBB),
                            blurRadius: 50,
                            offset:     const Offset(0, 16),
                            spreadRadius: -8,
                          ),
                          if (_focused)
                            BoxShadow(
                              color:      accent.withAlpha(0x55),
                              blurRadius: 40,
                              spreadRadius: 0,
                            ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: artUrl != null
                            ? CachedNetworkImage(
                                imageUrl:    artUrl,
                                fit:         BoxFit.cover,
                                placeholder: (_, _) =>
                                    Container(color: const Color(0xFF16162A)),
                                errorWidget: (_, _, _) =>
                                    Container(color: const Color(0xFF16162A)),
                              )
                            : Container(
                                color: const Color(0xFF16162A),
                                child: const Icon(Icons.album_rounded,
                                    color: Colors.white24, size: 60),
                              ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 20),

                  // Track info
                  if (item != null) ...[
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color:      Colors.white,
                        fontSize:   20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.artist ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color:    Colors.white.withAlpha(0xBB),
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.album ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color:    Colors.white.withAlpha(0x66),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 16),
                    // Minimal inline progress line
                    _StageProgressLine(
                      handler: widget.handler,
                      accent:  accent,
                    ),
                    const SizedBox(height: 16),
                    // Mini transport
                    _StageTransport(
                      handler: widget.handler,
                      accent:  accent,
                    ),
                  ] else ...[
                    Text(
                      'Start playing music\nfrom your library',
                      style: TextStyle(
                        color:    Colors.white.withAlpha(0x60),
                        fontSize: 15,
                        height:   1.5,
                      ),
                    ),
                  ],

                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// ── Thin inline progress line in the stage card ───────────────────────────────
class _StageProgressLine extends StatelessWidget {
  final VibeAudioHandler handler;
  final Color            accent;
  const _StageProgressLine({required this.handler, required this.accent});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration>(
      stream: handler.positionStream,
      builder: (context, snap) {
        final pos = snap.data ?? Duration.zero;
        final dur = handler.duration ?? Duration.zero;
        final progress = dur.inMilliseconds > 0
            ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
            : 0.0;

        return ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            value:            progress,
            backgroundColor:  Colors.white.withAlpha(0x1F),
            valueColor:       AlwaysStoppedAnimation<Color>(accent),
            minHeight:        3,
          ),
        );
      },
    );
  }
}

// ── Mini transport in the stage card — D-pad focusable ───────────────────────
class _StageTransport extends StatelessWidget {
  final VibeAudioHandler handler;
  final Color            accent;
  const _StageTransport({required this.handler, required this.accent});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PlaybackState>(
      stream: handler.playbackState,
      builder: (context, snap) {
        final isPlaying = snap.data?.playing ?? false;
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _TransportBtn(
              icon:   Icons.skip_previous_rounded,
              size:   26,
              accent: accent,
              onTap:  handler.skipToPrevious,
            ),
            const SizedBox(width: 20),
            _TransportBtn(
              icon:      isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size:      34,
              accent:    accent,
              filled:    true,
              autofocus: true,
              onTap:     isPlaying ? handler.pause : handler.play,
            ),
            const SizedBox(width: 20),
            _TransportBtn(
              icon:   Icons.skip_next_rounded,
              size:   26,
              accent: accent,
              onTap:  handler.skipToNext,
            ),
          ],
        );
      },
    );
  }
}

// RepaintBoundary + no BoxShadow — safe for Onn
class _TransportBtn extends StatefulWidget {
  final IconData     icon;
  final double       size;
  final Color        accent;
  final bool         filled;
  final bool         autofocus;
  final VoidCallback onTap;

  const _TransportBtn({
    required this.icon,
    required this.size,
    required this.accent,
    this.filled    = false,
    this.autofocus = false,
    required this.onTap,
  });

  @override
  State<_TransportBtn> createState() => _TransportBtnState();
}

class _TransportBtnState extends State<_TransportBtn> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final btnSz = widget.size + 16.0;
    return RepaintBoundary(
      child: Focus(
        autofocus: widget.autofocus,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, event) {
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
            width:  btnSz,
            height: btnSz,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.filled
                  ? (_focused
                      ? Color.lerp(widget.accent, Colors.white, 0.15)
                      : widget.accent)
                  : (_focused
                      ? widget.accent.withAlpha(0x28)
                      : Colors.transparent),
            ),
            child: Icon(
              widget.icon,
              size:  widget.size,
              color: widget.filled
                  ? Colors.white
                  : (_focused ? widget.accent : Colors.white.withAlpha(0xBB)),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Right side: content sections ─────────────────────────────────────────────
class _ContentSections extends StatelessWidget {
  final List<TvCarouselItem> onDeck;
  final List<TvCarouselItem> recentAlbums;
  final AmbientTheme         ambient;
  final String?              currentTrackId;
  final void Function(String albumId) onAlbumTap;

  const _ContentSections({
    required this.onDeck,
    required this.recentAlbums,
    required this.ambient,
    required this.currentTrackId,
    required this.onAlbumTap,
  });

  @override
  Widget build(BuildContext context) {
    // Mark the currently-playing album in the carousels
    TvCarouselItem _markPlaying(TvCarouselItem item) =>
        TvCarouselItem(
          id:        item.id,
          imageUrl:  item.imageUrl,
          title:     item.title,
          subtitle:  item.subtitle,
          isPlaying: item.id == currentTrackId,
        );

    final deckMarked   = onDeck.map(_markPlaying).toList();
    final recentMarked = recentAlbums.map(_markPlaying).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (deckMarked.isNotEmpty) ...[
          TvCarousel(
            title:       'Jump Back In',
            items:       deckMarked,
            accentColor: ambient.waveformActive,
            cardSize:    _cardSize(context),
            onItemTap:   (item) => onAlbumTap(item.id),
          ),
          const SizedBox(height: 20),
        ],
        if (recentMarked.isNotEmpty)
          TvCarousel(
            title:       'Recently Added',
            items:       recentMarked,
            accentColor: ambient.waveformActive,
            cardSize:    _cardSize(context),
            onItemTap:   (item) => onAlbumTap(item.id),
          ),
      ],
    );
  }

  static double _cardSize(BuildContext ctx) {
    final h = MediaQuery.of(ctx).size.height;
    // Keep two carousels + 20px gap within the available height.
    // On the Onn (540 logical px): 540*0.20=108, clamped to 115.
    // Two carousels: 2*(33 title + 115+60 card) + 20 gap ≈ 436px < 496 available.
    return (h * 0.20).clamp(115.0, 170.0);
  }
}
