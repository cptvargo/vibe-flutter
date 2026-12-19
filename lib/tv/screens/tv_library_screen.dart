import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../api/jellyfin_api.dart';
import '../../api/jellyfin_models.dart';
import '../../providers.dart';
import '../../theme/ambient_theme.dart';
import '../widgets/tv_ambient_bg.dart';
import 'tv_now_playing_screen.dart';

// When the user D-pads over an album, the whole background shifts to that
// album's palette. We track the "hovered" album's art URL for the preview.
final _hoveredArtProvider = StateProvider<String?>((ref) => null);

class TvLibraryScreen extends ConsumerStatefulWidget {
  const TvLibraryScreen({super.key});

  @override
  ConsumerState<TvLibraryScreen> createState() => _TvLibraryScreenState();
}

class _TvLibraryScreenState extends ConsumerState<TvLibraryScreen> {
  List<Map<String, dynamic>> _albums   = [];
  bool                       _loading  = true;
  int                        _tab      = 0; // 0=albums, 1=artists

  @override
  void initState() {
    super.initState();
    _loadAlbums();
  }

  Future<void> _loadAlbums() async {
    try {
      final result = await JellyfinApi.getAlbums();
      final items  = (result['Items'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      if (mounted) setState(() { _albums = items; _loading = false; });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onAlbumFocus(String? artUrl) {
    ref.read(_hoveredArtProvider.notifier).state = artUrl;
  }

  void _onAlbumTap(Map<String, dynamic> album) {
    final id    = album['Id']   as String? ?? '';
    final name  = album['Name'] as String? ?? '';
    final artist = (album['AlbumArtist'] as String?) ?? '';
    if (id.isEmpty) return;
    Navigator.of(context).push(PageRouteBuilder(
      pageBuilder: (_, anim, __) => FadeTransition(
        opacity: anim,
        child:   TvAlbumDetailScreen(
          albumId:    id,
          albumName:  name,
          artistName: artist,
          artUrl:     JellyfinApi.imageUrl(id, size: 600),
        ),
      ),
      transitionDuration: const Duration(milliseconds: 350),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final ambient    = ref.watch(ambientThemeProvider);
    final hoveredArt = ref.watch(_hoveredArtProvider);

    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(
          color: Color(0xFF7C3AED), strokeWidth: 2,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 28, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row: title + tab switcher
          Row(
            children: [
              const Text(
                'Your Library',
                style: TextStyle(
                  color:      Colors.white,
                  fontSize:   26,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
              const Spacer(),
              _TabPill(
                labels:   const ['Albums', 'Artists'],
                selected: _tab,
                accent:   ambient.waveformActive,
                onSelect: (i) => setState(() => _tab = i),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Album grid
          Expanded(
            child: _AlbumGrid(
              albums:      _albums,
              accent:      ambient.waveformActive,
              hoveredArt:  hoveredArt,
              onFocus:     _onAlbumFocus,
              onTap:       _onAlbumTap,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Album grid with per-item focus ────────────────────────────────────────────
class _AlbumGrid extends StatelessWidget {
  final List<Map<String, dynamic>> albums;
  final Color   accent;
  final String? hoveredArt;
  final void Function(String? artUrl) onFocus;
  final void Function(Map<String, dynamic> album) onTap;

  const _AlbumGrid({
    required this.albums,
    required this.accent,
    required this.hoveredArt,
    required this.onFocus,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cols   = _cols(context);
    final cardSz = _cardSz(context);

    return GridView.builder(
      padding:         const EdgeInsets.only(bottom: 32),
      gridDelegate:    SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount:   cols,
        crossAxisSpacing: 20,
        mainAxisSpacing:  28,
        childAspectRatio: cardSz / (cardSz + 44),
      ),
      itemCount: albums.length,
      itemBuilder: (context, index) {
        final album = albums[index];
        final id    = album['Id']   as String? ?? '';
        final name  = album['Name'] as String? ?? '';
        final artist = (album['AlbumArtist'] as String?) ?? '';
        final artUrl = JellyfinApi.imageUrl(id, size: 300);

        return _GridCard(
          albumId:    id,
          artUrl:     artUrl,
          name:       name,
          artist:     artist,
          cardSize:   cardSz,
          accent:     accent,
          onFocus:    () => onFocus(artUrl),
          onBlur:     () => onFocus(null),
          onTap:      () => onTap(album),
        );
      },
    );
  }

  static int    _cols(BuildContext ctx) {
    final w = MediaQuery.of(ctx).size.width;
    if (w > 1400) return 7;
    if (w > 1100) return 6;
    if (w >  800) return 5;
    return 4;
  }

  static double _cardSz(BuildContext ctx) {
    final w = MediaQuery.of(ctx).size.width;
    final cols = _cols(ctx).toDouble();
    return ((w - 56 - 20 * (cols - 1)) / cols).clamp(100.0, 240.0);
  }
}

class _GridCard extends StatefulWidget {
  final String    albumId;
  final String    artUrl;
  final String    name;
  final String    artist;
  final double    cardSize;
  final Color     accent;
  final VoidCallback onFocus;
  final VoidCallback onBlur;
  final VoidCallback onTap;

  const _GridCard({
    required this.albumId,
    required this.artUrl,
    required this.name,
    required this.artist,
    required this.cardSize,
    required this.accent,
    required this.onFocus,
    required this.onBlur,
    required this.onTap,
  });

  @override
  State<_GridCard> createState() => _GridCardState();
}

class _GridCardState extends State<_GridCard>
    with SingleTickerProviderStateMixin {
  bool _focused = false;
  late final AnimationController _scaleCtrl;
  late final Animation<double>   _scale;

  @override
  void initState() {
    super.initState();
    _scaleCtrl = AnimationController(
      vsync:    this,
      duration: const Duration(milliseconds: 160),
    );
    _scale = Tween(begin: 1.0, end: 1.08)
        .animate(CurvedAnimation(parent: _scaleCtrl, curve: Curves.easeOut));
  }

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  void _onFocusChange(bool hasFocus) {
    setState(() => _focused = hasFocus);
    if (hasFocus) {
      _scaleCtrl.forward();
      HapticFeedback.selectionClick();
      widget.onFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _focused) {
          Scrollable.maybeOf(context)?.position.ensureVisible(
            context.findRenderObject()!,
            alignment: 0.3,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      });
    } else {
      _scaleCtrl.reverse();
      widget.onBlur();
    }
  }

  @override
  Widget build(BuildContext context) {
    final sz = widget.cardSize;

    return AnimatedBuilder(
      animation: _scale,
      builder: (_, child) => Transform.scale(scale: _scale.value, child: child),
      child: Focus(
        onFocusChange: _onFocusChange,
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Art with glow ring on focus
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width:  sz,
                height: sz,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _focused ? widget.accent : Colors.transparent,
                    width: 2.5,
                  ),
                  boxShadow: [
                    if (_focused)
                      BoxShadow(
                        color:       widget.accent.withAlpha(0xBB),
                        blurRadius:  28,
                        spreadRadius: 0,
                      )
                    else
                      const BoxShadow(
                        color:      Colors.black54,
                        blurRadius: 10,
                        offset:     Offset(0, 4),
                      ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8.5),
                  child: CachedNetworkImage(
                    imageUrl:    widget.artUrl,
                    fit:         BoxFit.cover,
                    placeholder: (_, _) =>
                        Container(color: const Color(0xFF16162A)),
                    errorWidget: (_, _, _) => Container(
                      color: const Color(0xFF16162A),
                      child: const Icon(Icons.album_rounded,
                          color: Colors.white24, size: 40),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color:      _focused ? Colors.white : Colors.white.withAlpha(0xCC),
                  fontSize:   13,
                  fontWeight: _focused ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
              Text(
                widget.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color:    Colors.white.withAlpha(0x55),
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Tab pill switcher ────────────────────────────────────────────────────────
class _TabPill extends StatelessWidget {
  final List<String> labels;
  final int          selected;
  final Color        accent;
  final void Function(int) onSelect;

  const _TabPill({
    required this.labels,
    required this.selected,
    required this.accent,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding:    const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color:        Colors.white.withAlpha(0x0F),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          for (int i = 0; i < labels.length; i++)
            _PillItem(
              label:    labels[i],
              active:   i == selected,
              accent:   accent,
              onSelect: () => onSelect(i),
            ),
        ],
      ),
    );
  }
}

class _PillItem extends StatefulWidget {
  final String    label;
  final bool      active;
  final Color     accent;
  final VoidCallback onSelect;
  const _PillItem({required this.label, required this.active,
      required this.accent, required this.onSelect});
  @override
  State<_PillItem> createState() => _PillItemState();
}

class _PillItemState extends State<_PillItem> {
  bool _focused = false;
  @override
  Widget build(BuildContext context) {
    final on = widget.active || _focused;
    return Focus(
      onFocusChange: (v) => setState(() => _focused = v),
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
             event.logicalKey == LogicalKeyboardKey.enter)) {
          widget.onSelect();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onSelect,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding:  const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
          decoration: BoxDecoration(
            color:        on ? widget.accent.withAlpha(0x33) : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: widget.active ? widget.accent.withAlpha(0x66) : Colors.transparent,
            ),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              color:    on ? Colors.white : Colors.white.withAlpha(0x77),
              fontSize: 14,
              fontWeight: on ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
//  TV Album Detail Screen
// ════════════════════════════════════════════════════════════════════════════
class TvAlbumDetailScreen extends ConsumerStatefulWidget {
  final String albumId;
  final String albumName;
  final String artistName;
  final String artUrl;

  const TvAlbumDetailScreen({
    super.key,
    required this.albumId,
    required this.albumName,
    required this.artistName,
    required this.artUrl,
  });

  @override
  ConsumerState<TvAlbumDetailScreen> createState() => _TvAlbumDetailState();
}

class _TvAlbumDetailState extends ConsumerState<TvAlbumDetailScreen> {
  List<Map<String, dynamic>> _tracks  = [];
  bool                       _loading = true;

  @override
  void initState() {
    super.initState();
    _loadTracks();
  }

  Future<void> _loadTracks() async {
    try {
      final result = await JellyfinApi.getAlbumTracks(widget.albumId);
      final items  = (result['Items'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      if (mounted) setState(() { _tracks = items; _loading = false; });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _playFrom(int index) async {
    if (_tracks.isEmpty) return;
    final handler = ref.read(audioHandlerProvider);
    final vibeTrackList = _tracks.map((j) => VibeTrack.fromJellyfin(j)).toList();
    await handler.playTracks(vibeTrackList, startIndex: index);
  }

  Future<void> _playAll() => _playFrom(0);

  @override
  Widget build(BuildContext context) {
    final ambient = ref.watch(ambientThemeProvider);

    return Scaffold(
      backgroundColor: Colors.black,
      body: MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
        child: Focus(
          autofocus: false,
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent &&
                (event.logicalKey == LogicalKeyboardKey.goBack ||
                 event.logicalKey == LogicalKeyboardKey.escape)) {
              Navigator.maybePop(context);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              TvAmbientBackground(ambient: ambient, artUrl: widget.artUrl),
              const ColoredBox(color: Color(0x44000000)),
              SafeArea(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── LEFT: art + info ──────────────────────────────────
                    SizedBox(
                      width: MediaQuery.of(context).size.width * 0.38,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(40, 32, 32, 32),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Back
                            _DetailBackButton(
                              accent: ambient.waveformActive,
                              onTap:  () => Navigator.maybePop(context),
                            ),
                            const SizedBox(height: 28),
                            // Art
                            AspectRatio(
                              aspectRatio: 1,
                              child: Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(16),
                                  boxShadow: [
                                    BoxShadow(
                                      color:      Colors.black.withAlpha(0xBB),
                                      blurRadius: 50,
                                      offset:     const Offset(0, 20),
                                    ),
                                    BoxShadow(
                                      color:      ambient.artworkGlow.withAlpha(0x44),
                                      blurRadius: 40,
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(16),
                                  child: CachedNetworkImage(
                                    imageUrl:    widget.artUrl,
                                    fit:         BoxFit.cover,
                                    placeholder: (_, _) =>
                                        Container(color: const Color(0xFF16162A)),
                                    errorWidget: (_, _, _) =>
                                        Container(color: const Color(0xFF16162A)),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                            Text(
                              widget.albumName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color:      Colors.white,
                                fontSize:   22,
                                fontWeight: FontWeight.w700,
                                height:     1.2,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              widget.artistName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color:    Colors.white.withAlpha(0xBB),
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: 20),
                            // Play button
                            _DetailPlayButton(
                              accent: ambient.waveformActive,
                              color:  ambient.playButtonColor,
                              onTap:  _playAll,
                            ),
                          ],
                        ),
                      ),
                    ),

                    Container(
                      width: 1,
                      color: Colors.white.withAlpha(0x0F),
                    ),

                    // ── RIGHT: track list ──────────────────────────────────
                    Expanded(
                      child: _loading
                          ? const Center(child: CircularProgressIndicator(
                              color: Color(0xFF7C3AED), strokeWidth: 2))
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(32, 32, 32, 32),
                              itemCount: _tracks.length,
                              itemBuilder: (context, index) {
                                final t = _tracks[index];
                                return _TrackRow(
                                  index:  index,
                                  track:  t,
                                  accent: ambient.waveformActive,
                                  onTap:  () => _playFrom(index),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailBackButton extends StatefulWidget {
  final Color        accent;
  final VoidCallback onTap;
  const _DetailBackButton({required this.accent, required this.onTap});
  @override State<_DetailBackButton> createState() => _DetailBackButtonState();
}

class _DetailBackButtonState extends State<_DetailBackButton> {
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
          padding:  const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: _focused ? widget.accent.withAlpha(0x22) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: _focused ? widget.accent.withAlpha(0x66) : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.arrow_back_rounded,
                  size: 18, color: Colors.white.withAlpha(0xBB)),
              const SizedBox(width: 6),
              Text('Back', style: TextStyle(
                color: Colors.white.withAlpha(0xBB), fontSize: 14)),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailPlayButton extends StatefulWidget {
  final Color        accent;
  final Color        color;
  final VoidCallback onTap;
  const _DetailPlayButton(
      {required this.accent, required this.color, required this.onTap});
  @override State<_DetailPlayButton> createState() => _DetailPlayButtonState();
}

class _DetailPlayButtonState extends State<_DetailPlayButton> {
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
          padding:  const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
          decoration: BoxDecoration(
            color:        _focused
                ? Color.lerp(widget.color, Colors.white, 0.15)
                : widget.color,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color:      widget.color.withAlpha(_focused ? 0xBB : 0x66),
                blurRadius: _focused ? 24 : 16,
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: const [
              Icon(Icons.play_arrow_rounded, color: Colors.white, size: 24),
              SizedBox(width: 8),
              Text('Play All',
                  style: TextStyle(
                    color:      Colors.white,
                    fontSize:   16,
                    fontWeight: FontWeight.w700,
                  )),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrackRow extends StatefulWidget {
  final int                  index;
  final Map<String, dynamic> track;
  final Color                accent;
  final VoidCallback         onTap;

  const _TrackRow({
    required this.index,
    required this.track,
    required this.accent,
    required this.onTap,
  });

  @override State<_TrackRow> createState() => _TrackRowState();
}

class _TrackRowState extends State<_TrackRow> {
  bool _focused = false;

  static String _fmtDur(int? ms) {
    if (ms == null || ms == 0) return '';
    final totalSec = ms ~/ 10000000;
    final m = totalSec ~/ 60;
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final name   = widget.track['Name']     as String? ?? '';
    final num    = widget.track['IndexNumber'] as int? ?? (widget.index + 1);
    final runMs  = widget.track['RunTimeTicks'] as int?;
    final accent = widget.accent;

    return Focus(
      onFocusChange: (v) {
        setState(() => _focused = v);
        if (v) {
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
      },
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
          duration: const Duration(milliseconds: 140),
          margin:   const EdgeInsets.only(bottom: 4),
          padding:  const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color:        _focused
                ? accent.withAlpha(0x22)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _focused ? accent.withAlpha(0x55) : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              // Track number
              SizedBox(
                width: 32,
                child: Text(
                  '$num',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color:    _focused
                        ? accent
                        : Colors.white.withAlpha(0x44),
                    fontSize: 14,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 20),
              // Title
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color:      _focused ? Colors.white : Colors.white.withAlpha(0xCC),
                    fontSize:   16,
                    fontWeight: _focused ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
              // Duration
              if (runMs != null)
                Text(
                  _fmtDur(runMs),
                  style: TextStyle(
                    color:    Colors.white.withAlpha(0x55),
                    fontSize: 14,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
