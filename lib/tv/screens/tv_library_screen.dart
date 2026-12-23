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

class TvLibraryScreen extends ConsumerStatefulWidget {
  const TvLibraryScreen({super.key});

  @override
  ConsumerState<TvLibraryScreen> createState() => _TvLibraryScreenState();
}

class _TvLibraryScreenState extends ConsumerState<TvLibraryScreen> {
  List<Map<String, dynamic>> _albums   = [];
  List<Map<String, dynamic>> _artists  = [];
  bool _loading        = true;
  bool _artistsLoading = false;
  int  _tab            = 0;

  final _albumsFirstFocus  = FocusNode(debugLabel: 'albumFirst');
  final _artistsFirstFocus = FocusNode(debugLabel: 'artistFirst');

  @override
  void initState() {
    super.initState();
    _loadAlbums();
  }

  @override
  void dispose() {
    _albumsFirstFocus.dispose();
    _artistsFirstFocus.dispose();
    super.dispose();
  }

  Future<void> _loadAlbums() async {
    try {
      final result = await JellyfinApi.getAlbums();
      final items  = (result['Items'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      if (mounted) {
        setState(() { _albums = items; _loading = false; });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _albumsFirstFocus.requestFocus();
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadArtists() async {
    if (_artistsLoading || _artists.isNotEmpty) return;
    setState(() => _artistsLoading = true);
    try {
      final result = await JellyfinApi.getArtists();
      final items  = (result['Items'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      if (mounted) {
        setState(() { _artists = items; _artistsLoading = false; });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _artistsFirstFocus.requestFocus();
        });
      }
    } catch (_) {
      if (mounted) setState(() => _artistsLoading = false);
    }
  }

  void _onArtistTap(Map<String, dynamic> artist) {
    final id   = artist['Id']   as String? ?? '';
    final name = artist['Name'] as String? ?? '';
    if (id.isEmpty) return;
    Navigator.of(context).push(PageRouteBuilder(
      pageBuilder: (_, anim, __) => FadeTransition(
        opacity: anim,
        child: TvArtistAlbumsScreen(artistId: id, artistName: name),
      ),
      transitionDuration: const Duration(milliseconds: 250),
    ));
  }

  void _onAlbumTap(Map<String, dynamic> album) {
    final id    = album['Id']          as String? ?? '';
    final name  = album['Name']        as String? ?? '';
    final artist = album['AlbumArtist'] as String? ?? '';
    if (id.isEmpty) return;
    Navigator.of(context).push(PageRouteBuilder(
      pageBuilder: (_, anim, __) => FadeTransition(
        opacity: anim,
        child: TvAlbumDetailScreen(
          albumId:    id,
          albumName:  name,
          artistName: artist,
          artUrl:     JellyfinApi.imageUrl(id, size: 600),
        ),
      ),
      transitionDuration: const Duration(milliseconds: 250),
    ));
  }

  @override
  Widget build(BuildContext context) {
    // Only watch the colors we actually need — NOT a hovered-art provider.
    // The old _hoveredArtProvider caused a full library rebuild on every
    // D-pad focus change. Removed entirely; the ambient background now uses
    // the already-extracted album palette which updates per track, not per hover.
    final accent = ref.watch(ambientThemeProvider).waveformActive;

    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF7C3AED), strokeWidth: 2),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 28, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Your Library',
                style: TextStyle(
                  color: Colors.white, fontSize: 26,
                  fontWeight: FontWeight.w800, letterSpacing: -0.3,
                ),
              ),
              const Spacer(),
              _TabPill(
                labels:   const ['Albums', 'Artists'],
                selected: _tab,
                accent:   accent,
                onSelect: (i) {
                  setState(() => _tab = i);
                  if (i == 1) _loadArtists();
                },
              ),
            ],
          ),
          const SizedBox(height: 24),
          Expanded(
            child: _tab == 0
                ? _AlbumGrid(
                    albums:         _albums,
                    accent:         accent,
                    firstFocusNode: _albumsFirstFocus,
                    onTap:          _onAlbumTap,
                  )
                : (_artistsLoading
                    ? const Center(child: CircularProgressIndicator(
                        color: Color(0xFF7C3AED), strokeWidth: 2))
                    : _ArtistGrid(
                        artists:        _artists,
                        accent:         accent,
                        firstFocusNode: _artistsFirstFocus,
                        onTap:          _onArtistTap,
                      )),
          ),
        ],
      ),
    );
  }
}

// ── Album grid ────────────────────────────────────────────────────────────────
class _AlbumGrid extends StatelessWidget {
  final List<Map<String, dynamic>> albums;
  final Color      accent;
  final FocusNode? firstFocusNode;
  final void Function(Map<String, dynamic>) onTap;

  const _AlbumGrid({
    required this.albums,
    required this.accent,
    required this.onTap,
    this.firstFocusNode,
  });

  static int _cols(BuildContext ctx) {
    final w = MediaQuery.of(ctx).size.width;
    if (w > 1400) return 7;
    if (w > 1100) return 6;
    if (w >  800) return 5;
    return 4;
  }

  @override
  Widget build(BuildContext context) {
    final cols = _cols(context);

    // LayoutBuilder gives us the actual rendered grid width — not MediaQuery
    // screen width — so cardSz always matches the real cell width.
    // Using mainAxisExtent instead of childAspectRatio eliminates the
    // aspect-ratio mismatch that caused "bottom overflowed" errors.
    return LayoutBuilder(
      builder: (context, constraints) {
        final gridWidth = constraints.maxWidth;
        final cardSz = ((gridWidth - 20.0 * (cols - 1)) / cols).clamp(80.0, 240.0);
        // mainAxisExtent = image height + 8 gap + ~18 title + ~14 subtitle + 10 slack
        final cellHeight = cardSz + 50;

        return FocusTraversalGroup(
          policy: ReadingOrderTraversalPolicy(),
          child: GridView.builder(
          padding:      const EdgeInsets.only(bottom: 32),
          cacheExtent:  800,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount:   cols,
            crossAxisSpacing: 20,
            mainAxisSpacing:  28,
            mainAxisExtent:   cellHeight,
          ),
          itemCount: albums.length,
          itemBuilder: (context, index) {
            final album  = albums[index];
            final id     = album['Id']          as String? ?? '';
            final name   = album['Name']        as String? ?? '';
            final artist = album['AlbumArtist'] as String? ?? '';
            final artUrl = JellyfinApi.imageUrl(id, size: 300);

            return _GridCard(
              artUrl:    artUrl,
              name:      name,
              artist:    artist,
              cardSize:  cardSz,
              accent:    accent,
              focusNode: index == 0 ? firstFocusNode : null,
              onTap:     () => onTap(album),
            );
          },
        ));  // FocusTraversalGroup + GridView
      },
    );
  }
}

// ── Artist grid ───────────────────────────────────────────────────────────────
class _ArtistGrid extends StatelessWidget {
  final List<Map<String, dynamic>> artists;
  final Color      accent;
  final FocusNode? firstFocusNode;
  final void Function(Map<String, dynamic>) onTap;

  const _ArtistGrid({
    required this.artists,
    required this.accent,
    required this.onTap,
    this.firstFocusNode,
  });

  static int _cols(BuildContext ctx) {
    final w = MediaQuery.of(ctx).size.width;
    if (w > 1400) return 7;
    if (w > 1100) return 6;
    if (w >  800) return 5;
    return 4;
  }

  @override
  Widget build(BuildContext context) {
    if (artists.isEmpty) {
      return Center(
        child: Text(
          'No artists found',
          style: TextStyle(color: Colors.white.withAlpha(0x55), fontSize: 16),
        ),
      );
    }
    final cols = _cols(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardSz = ((constraints.maxWidth - 20.0 * (cols - 1)) / cols)
            .clamp(80.0, 240.0);
        return FocusTraversalGroup(
          policy: ReadingOrderTraversalPolicy(),
          child: GridView.builder(
          padding:      const EdgeInsets.only(bottom: 32),
          cacheExtent:  800,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount:   cols,
            crossAxisSpacing: 20,
            mainAxisSpacing:  28,
            mainAxisExtent:   cardSz + 50,
          ),
          itemCount: artists.length,
          itemBuilder: (context, index) {
            final artist = artists[index];
            final id     = artist['Id']   as String? ?? '';
            final name   = artist['Name'] as String? ?? '';
            final imgUrl = id.isNotEmpty ? JellyfinApi.imageUrl(id, size: 300) : null;

            return _ArtistCard(
              id:        id,
              imgUrl:    imgUrl,
              name:      name,
              cardSize:  cardSz,
              accent:    accent,
              focusNode: index == 0 ? firstFocusNode : null,
              onTap:     () => onTap(artist),
            );
          },
        ));  // FocusTraversalGroup + GridView
      },
    );
  }
}

class _ArtistCard extends StatefulWidget {
  final String     id;
  final String?    imgUrl;
  final String     name;
  final double     cardSize;
  final Color      accent;
  final FocusNode? focusNode;
  final VoidCallback onTap;

  const _ArtistCard({
    required this.id,
    required this.imgUrl,
    required this.name,
    required this.cardSize,
    required this.accent,
    required this.onTap,
    this.focusNode,
  });

  @override State<_ArtistCard> createState() => _ArtistCardState();
}

class _ArtistCardState extends State<_ArtistCard> {
  bool _focused = false;

  void _onFocusChange(bool hasFocus) {
    if (!mounted) return;
    setState(() => _focused = hasFocus);
  }

  @override
  Widget build(BuildContext context) {
    final sz = widget.cardSize;
    return RepaintBoundary(
      child: Focus(
        focusNode:     widget.focusNode,
        onFocusChange: _onFocusChange,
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
          child: AnimatedScale(
            scale:    _focused ? 1.06 : 1.0,
            duration: const Duration(milliseconds: 150),
            curve:    Curves.easeOut,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Circular artist image
                Container(
                  width:  sz,
                  height: sz,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _focused ? widget.accent : Colors.transparent,
                      width: 3,
                    ),
                  ),
                  child: ClipOval(
                    child: widget.imgUrl != null
                        ? CachedNetworkImage(
                            imageUrl:    widget.imgUrl!,
                            fit:         BoxFit.cover,
                            placeholder: (_, _) =>
                                const ColoredBox(color: Color(0xFF16162A)),
                            errorWidget: (_, _, _) => const ColoredBox(
                              color: Color(0xFF16162A),
                              child: Center(
                                child: Icon(Icons.person_rounded,
                                    color: Colors.white24, size: 40),
                              ),
                            ),
                          )
                        : const ColoredBox(
                            color: Color(0xFF16162A),
                            child: Center(
                              child: Icon(Icons.person_rounded,
                                  color: Colors.white24, size: 40),
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  widget.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color:      _focused ? Colors.white : Colors.white.withAlpha(0xCC),
                    fontSize:   13,
                    fontWeight: _focused ? FontWeight.w600 : FontWeight.w400,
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

// ── Grid card — performance-optimised for armeabi-v7a TV hardware ─────────────
// - RepaintBoundary: focus change on one card doesn't repaint neighbours
// - AnimatedScale: no AnimationController per card (was N concurrent tickers)
// - No BoxShadow: GPU compositing layer eliminated
// - mainAxisSize.min: Column never tries to expand beyond its content
class _GridCard extends StatefulWidget {
  final String     artUrl;
  final String     name;
  final String     artist;
  final double     cardSize;
  final Color      accent;
  final FocusNode? focusNode;
  final VoidCallback onTap;

  const _GridCard({
    required this.artUrl,
    required this.name,
    required this.artist,
    required this.cardSize,
    required this.accent,
    required this.onTap,
    this.focusNode,
  });

  @override
  State<_GridCard> createState() => _GridCardState();
}

class _GridCardState extends State<_GridCard> {
  bool _focused = false;

  void _onFocusChange(bool hasFocus) {
    if (!mounted) return;
    setState(() => _focused = hasFocus);
  }

  @override
  Widget build(BuildContext context) {
    final sz = widget.cardSize;

    return RepaintBoundary(
      child: Focus(
        focusNode:     widget.focusNode,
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
          child: AnimatedScale(
            scale:    _focused ? 1.06 : 1.0,
            duration: const Duration(milliseconds: 150),
            curve:    Curves.easeOut,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width:  sz,
                  height: sz,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _focused ? widget.accent : Colors.transparent,
                      width: 3,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: CachedNetworkImage(
                      imageUrl:    widget.artUrl,
                      fit:         BoxFit.cover,
                      placeholder: (_, _) =>
                          const ColoredBox(color: Color(0xFF16162A)),
                      errorWidget: (_, _, _) => const ColoredBox(
                        color: Color(0xFF16162A),
                        child: Center(
                          child: Icon(Icons.album_rounded,
                              color: Colors.white24, size: 32),
                        ),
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
      ),
    );
  }
}

// ── Tab pill switcher ─────────────────────────────────────────────────────────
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
      padding: const EdgeInsets.all(4),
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
              color:      on ? Colors.white : Colors.white.withAlpha(0x77),
              fontSize:   14,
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

  final _playAllFocus = FocusNode(debugLabel: 'albumPlayAll');

  @override
  void initState() {
    super.initState();
    _loadTracks();
  }

  @override
  void dispose() {
    _playAllFocus.dispose();
    super.dispose();
  }

  Future<void> _loadTracks() async {
    try {
      final result = await JellyfinApi.getAlbumTracks(widget.albumId);
      final items  = (result['Items'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      if (mounted) {
        setState(() { _tracks = items; _loading = false; });
        // First track gets autoFocus: true in the builder below.
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _playFrom(int index) async {
    if (_tracks.isEmpty) return;
    final handler = ref.read(audioHandlerProvider);
    final vibeTrackList = _tracks.map((j) => VibeTrack.fromJellyfin(j)).toList();
    await handler.playTracks(vibeTrackList, startIndex: index);
    if (!mounted) return;
    Navigator.of(context).push(PageRouteBuilder(
      pageBuilder: (_, anim, __) =>
          FadeTransition(opacity: anim, child: const TvNowPlayingScreen()),
      transitionDuration: const Duration(milliseconds: 280),
    ));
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
                    SizedBox(
                      width: MediaQuery.of(context).size.width * 0.38,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(40, 32, 32, 32),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _DetailBackButton(
                              accent: ambient.waveformActive,
                              onTap:  () => Navigator.maybePop(context),
                            ),
                            const SizedBox(height: 28),
                            Expanded(
                              child: AspectRatio(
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
                                        const ColoredBox(color: Color(0xFF16162A)),
                                    errorWidget: (_, _, _) =>
                                        const ColoredBox(color: Color(0xFF16162A)),
                                  ),
                                ),
                              ),
                            )),  // AspectRatio + Expanded
                            const SizedBox(height: 20),
                            Text(
                              widget.albumName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white, fontSize: 22,
                                fontWeight: FontWeight.w700, height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              widget.artistName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withAlpha(0xBB), fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: 20),
                            _DetailPlayButton(
                              accent:    ambient.waveformActive,
                              color:     ambient.playButtonColor,
                              onTap:     _playAll,
                              focusNode: _playAllFocus,
                            ),
                          ],
                        ),
                      ),
                    ),

                    Container(width: 1, color: Colors.white.withAlpha(0x0F)),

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
                                  index:     index,
                                  track:     t,
                                  accent:    ambient.waveformActive,
                                  onTap:     () => _playFrom(index),
                                  autoFocus: index == 0,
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
  final FocusNode?   focusNode;
  final String       label;
  final IconData     icon;
  final bool         loading;
  const _DetailPlayButton({
    required this.accent,
    required this.color,
    required this.onTap,
    this.focusNode,
    this.label   = 'Play All',
    this.icon    = Icons.play_arrow_rounded,
    this.loading = false,
  });
  @override State<_DetailPlayButton> createState() => _DetailPlayButtonState();
}

class _DetailPlayButtonState extends State<_DetailPlayButton> {
  bool _focused = false;
  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode:     widget.focusNode,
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
          child: widget.loading
              ? const SizedBox(
                  width: 20, height: 20,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(widget.icon, color: Colors.white, size: 24),
                    const SizedBox(width: 8),
                    Text(widget.label, style: const TextStyle(
                      color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700,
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
  final bool                 autoFocus;
  final VoidCallback         onTap;

  const _TrackRow({
    required this.index,
    required this.track,
    required this.accent,
    required this.onTap,
    this.autoFocus = false,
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
    final name   = widget.track['Name']        as String? ?? '';
    final num    = widget.track['IndexNumber'] as int? ?? (widget.index + 1);
    final runMs  = widget.track['RunTimeTicks'] as int?;
    final accent = widget.accent;

    return Focus(
      autofocus:     widget.autoFocus,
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
          duration: const Duration(milliseconds: 140),
          margin:   const EdgeInsets.only(bottom: 4),
          padding:  const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color:        _focused ? accent.withAlpha(0x22) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _focused ? accent.withAlpha(0x55) : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 32,
                child: Text(
                  '$num',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: _focused ? accent : Colors.white.withAlpha(0x44),
                    fontSize: 14,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 20),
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
              if (runMs != null)
                Text(
                  _fmtDur(runMs),
                  style: TextStyle(
                    color: Colors.white.withAlpha(0x55),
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

// ════════════════════════════════════════════════════════════════════════════
//  TV Artist Page — two-panel layout: hero image left, discography right
// ════════════════════════════════════════════════════════════════════════════
class TvArtistAlbumsScreen extends ConsumerStatefulWidget {
  final String artistId;
  final String artistName;

  const TvArtistAlbumsScreen({
    super.key,
    required this.artistId,
    required this.artistName,
  });

  @override
  ConsumerState<TvArtistAlbumsScreen> createState() => _TvArtistAlbumsState();
}

class _TvArtistAlbumsState extends ConsumerState<TvArtistAlbumsScreen> {
  List<Map<String, dynamic>> _albums   = [];
  int                        _total    = 0;
  bool                       _loading  = true;
  bool                       _shuffling = false;

  final _shuffleFocus   = FocusNode(debugLabel: 'artistShuffle');
  final _gridFirstFocus = FocusNode(debugLabel: 'artistAlbumFirst');

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _shuffleFocus.dispose();
    _gridFirstFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final result = await JellyfinApi.getArtistAlbums(widget.artistId);
      final items  = (result['Items'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      if (mounted) {
        setState(() { _albums = items; _total = result['TotalRecordCount'] as int? ?? items.length; _loading = false; });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _shuffleFocus.requestFocus();
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _shuffleAll() async {
    if (_shuffling) return;
    setState(() => _shuffling = true);
    try {
      final res    = await JellyfinApi.getArtistAllTracks(widget.artistId);
      final raw    = ((res['Items'] as List?) ?? []).cast<Map<String, dynamic>>();
      if (raw.isEmpty || !mounted) return;
      final tracks = List.of(raw.map(VibeTrack.fromJellyfin))..shuffle();
      await ref.read(audioHandlerProvider).playTracks(tracks, playbackContext: 'album');
      if (!mounted) return;
      Navigator.of(context).push(PageRouteBuilder(
        pageBuilder: (_, anim, __) =>
            FadeTransition(opacity: anim, child: const TvNowPlayingScreen()),
        transitionDuration: const Duration(milliseconds: 280),
      ));
    } catch (_) {}
    if (mounted) setState(() => _shuffling = false);
  }

  void _openAlbum(Map<String, dynamic> album) {
    final id     = album['Id']          as String? ?? '';
    final name   = album['Name']        as String? ?? '';
    final artist = album['AlbumArtist'] as String? ?? widget.artistName;
    if (id.isEmpty) return;
    Navigator.of(context).push(PageRouteBuilder(
      pageBuilder: (_, anim, __) => FadeTransition(
        opacity: anim,
        child: TvAlbumDetailScreen(
          albumId:    id,
          albumName:  name,
          artistName: artist,
          artUrl:     JellyfinApi.imageUrl(id, size: 600),
        ),
      ),
      transitionDuration: const Duration(milliseconds: 250),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final ambient   = ref.watch(ambientThemeProvider);
    final artUrl    = JellyfinApi.imageUrl(widget.artistId, size: 600);

    return Scaffold(
      backgroundColor: Colors.black,
      body: MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
        child: Focus(
          autofocus: false,
          onKeyEvent: (_, event) {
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
              TvAmbientBackground(ambient: ambient, artUrl: artUrl),
              const ColoredBox(color: Color(0x55000000)),
              SafeArea(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── Left panel: artist hero ──────────────────────────────
                    SizedBox(
                      width: MediaQuery.of(context).size.width * 0.33,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(40, 32, 28, 32),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _DetailBackButton(
                              accent: ambient.waveformActive,
                              onTap:  () => Navigator.maybePop(context),
                            ),
                            const SizedBox(height: 28),

                            // Artist image — large circle
                            Center(
                              child: Container(
                                constraints: BoxConstraints(
                                  maxWidth:  MediaQuery.of(context).size.width * 0.22,
                                  maxHeight: MediaQuery.of(context).size.width * 0.22,
                                ),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color:      Colors.black.withAlpha(0xBB),
                                      blurRadius: 50,
                                      offset:     const Offset(0, 16),
                                      spreadRadius: -8,
                                    ),
                                    BoxShadow(
                                      color:      ambient.artworkGlow.withAlpha(0x44),
                                      blurRadius: 40,
                                    ),
                                  ],
                                ),
                                child: ClipOval(
                                  child: CachedNetworkImage(
                                    imageUrl:    artUrl,
                                    fit:         BoxFit.cover,
                                    placeholder: (_, _) => _ArtistHeroPlaceholder(
                                        name: widget.artistName),
                                    errorWidget: (_, _, _) => _ArtistHeroPlaceholder(
                                        name: widget.artistName),
                                  ),
                                ),
                              ),
                            ),

                            const SizedBox(height: 24),

                            // Artist name
                            Text(
                              widget.artistName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color:      Colors.white,
                                fontSize:   24,
                                fontWeight: FontWeight.w800,
                                height:     1.2,
                                letterSpacing: -0.3,
                              ),
                            ),

                            const SizedBox(height: 8),

                            // Album / track count
                            if (!_loading)
                              Text(
                                '${_albums.length} album${_albums.length == 1 ? '' : 's'}',
                                style: TextStyle(
                                  color:    Colors.white.withAlpha(0x66),
                                  fontSize: 14,
                                ),
                              ),

                            const SizedBox(height: 24),

                            // Shuffle All button
                            _DetailPlayButton(
                              label:     'Shuffle All',
                              icon:      Icons.shuffle_rounded,
                              accent:    ambient.waveformActive,
                              color:     ambient.playButtonColor,
                              focusNode: _shuffleFocus,
                              loading:   _shuffling,
                              onTap:     _shuffleAll,
                            ),
                          ],
                        ),
                      ),
                    ),

                    Container(width: 1, color: Colors.white.withAlpha(0x0F)),

                    // ── Right panel: discography grid ────────────────────────
                    Expanded(
                      child: _loading
                          ? const Center(child: CircularProgressIndicator(
                              color: Color(0xFF7C3AED), strokeWidth: 2))
                          : Padding(
                              padding: const EdgeInsets.fromLTRB(32, 32, 32, 24),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Discography',
                                    style: TextStyle(
                                      color:         Colors.white.withAlpha(0xBB),
                                      fontSize:      13,
                                      fontWeight:    FontWeight.w600,
                                      letterSpacing: 2,
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  Expanded(
                                    child: _AlbumGrid(
                                      albums:         _albums,
                                      accent:         ambient.waveformActive,
                                      firstFocusNode: _gridFirstFocus,
                                      onTap:          _openAlbum,
                                    ),
                                  ),
                                ],
                              ),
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

class _ArtistHeroPlaceholder extends StatelessWidget {
  final String name;
  const _ArtistHeroPlaceholder({required this.name});

  @override
  Widget build(BuildContext context) {
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';
    return ColoredBox(
      color: const Color(0xFF16162A),
      child: Center(
        child: Text(
          initial,
          style: const TextStyle(
            color:      Colors.white38,
            fontSize:   64,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
