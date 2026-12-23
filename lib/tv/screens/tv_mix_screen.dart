import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../api/jellyfin_api.dart';
import '../../api/jellyfin_models.dart';
import '../../providers.dart';
import '../../services/smart_shuffle.dart';
import '../../theme/ambient_theme.dart';
import 'tv_now_playing_screen.dart';

class TvMixScreen extends ConsumerStatefulWidget {
  const TvMixScreen({super.key});

  @override
  ConsumerState<TvMixScreen> createState() => _TvMixScreenState();
}

class _TvMixScreenState extends ConsumerState<TvMixScreen> {
  List<Map<String, dynamic>>             _artists  = [];
  final Map<String, Map<String, dynamic>> _selected = {};
  bool _loading = true;
  bool _playing = false;

  final _firstCardFocus = FocusNode(debugLabel: 'mixFirst');
  final _playFocus      = FocusNode(debugLabel: 'mixPlay');

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _firstCardFocus.dispose();
    _playFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        JellyfinApi.getArtists(limit: 500),
        JellyfinApi.getAIArtists(limit: 200),
      ]);
      final seen  = <String>{};
      final items = [
        ...((results[0]['Items'] as List?) ?? []).cast<Map<String, dynamic>>(),
        ...((results[1]['Items'] as List?) ?? []).cast<Map<String, dynamic>>(),
      ].where((a) {
        final name = (a['Name'] as String? ?? '').trim().toLowerCase();
        return name.isNotEmpty && seen.add(name);
      }).toList()
        ..sort((a, b) => (a['Name'] as String? ?? '')
            .toLowerCase()
            .compareTo((b['Name'] as String? ?? '').toLowerCase()));
      if (mounted) {
        setState(() { _artists = items; _loading = false; });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _firstCardFocus.requestFocus();
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toggle(Map<String, dynamic> artist) {
    final id = artist['Id'] as String? ?? '';
    setState(() {
      if (_selected.containsKey(id)) {
        _selected.remove(id);
      } else {
        _selected[id] = artist;
      }
    });
  }

  Future<void> _playMix() async {
    if (_selected.isEmpty || _playing) return;
    setState(() => _playing = true);
    try {
      final futures = _selected.keys.map((id) async {
        final res = await JellyfinApi.getArtistAllTracks(id);
        return ((res['Items'] as List?) ?? []).cast<Map<String, dynamic>>();
      });
      final results = await Future.wait(futures);
      // Balance: cap each artist to the smallest catalog size, then shuffle
      final minCount = results.fold(999999, (m, l) => l.length < m ? l.length : m);
      final balanced = results.expand((l) {
        if (l.length <= minCount) return l;
        return (List<Map<String, dynamic>>.from(l)..shuffle()).take(minCount).toList();
      }).toList();
      final tracks = smartShuffle(
        balanced.map(VibeTrack.fromJellyfin).toList(),
        (t) => t.artist,
      );
      if (tracks.isEmpty || !mounted) return;
      await ref.read(audioHandlerProvider).playTracks(tracks, playbackContext: 'station');
      if (!mounted) return;
      Navigator.of(context).push(PageRouteBuilder(
        pageBuilder: (_, anim, __) =>
            FadeTransition(opacity: anim, child: const TvNowPlayingScreen()),
        transitionDuration: const Duration(milliseconds: 280),
      ));
    } catch (_) {}
    if (mounted) setState(() => _playing = false);
  }

  static int _cols(BuildContext ctx) {
    final w = MediaQuery.of(ctx).size.width;
    if (w > 1400) return 7;
    if (w > 1100) return 6;
    if (w >  800) return 5;
    return 4;
  }

  @override
  Widget build(BuildContext context) {
    final accent       = ref.watch(ambientThemeProvider).waveformActive;
    final hasSelection = _selected.isNotEmpty;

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
          // ── Header ──────────────────────────────────────────────────────────
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Artist Mix',
                    style: TextStyle(
                      color: Colors.white, fontSize: 26,
                      fontWeight: FontWeight.w800, letterSpacing: -0.3,
                    ),
                  ),
                  Text(
                    hasSelection
                        ? '${_selected.length} artist${_selected.length == 1 ? '' : 's'} selected'
                        : 'Press select to pick artists',
                    style: TextStyle(
                      color: hasSelection
                          ? accent.withAlpha(0xCC)
                          : Colors.white.withAlpha(0x44),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              if (hasSelection)
                _PlayMixButton(
                  accent:    accent,
                  playing:   _playing,
                  focusNode: _playFocus,
                  onTap:     _playMix,
                ),
            ],
          ),

          const SizedBox(height: 20),

          // ── Selection strip ──────────────────────────────────────────────────
          if (hasSelection)
            _SelectionStrip(
              selected: _selected,
              accent:   accent,
              onRemove: (id) => setState(() => _selected.remove(id)),
            ),

          if (hasSelection) const SizedBox(height: 16),

          // ── Artist grid ──────────────────────────────────────────────────────
          Expanded(
            child: FocusTraversalGroup(
              policy: ReadingOrderTraversalPolicy(),
              child: LayoutBuilder(
                builder: (ctx, constraints) {
                  final cols   = _cols(ctx);
                  final cardSz = ((constraints.maxWidth - 20.0 * (cols - 1)) / cols)
                      .clamp(80.0, 200.0);
                  return GridView.builder(
                    padding:      const EdgeInsets.only(bottom: 32),
                    cacheExtent:  800,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount:   cols,
                      crossAxisSpacing: 20,
                      mainAxisSpacing:  28,
                      mainAxisExtent:   cardSz + 54,
                    ),
                    itemCount:  _artists.length,
                    itemBuilder: (ctx, index) {
                      final artist = _artists[index];
                      final id     = artist['Id']   as String? ?? '';
                      final name   = artist['Name'] as String? ?? '';
                      final imgUrl = id.isNotEmpty
                          ? JellyfinApi.imageUrl(id, size: 300)
                          : null;
                      return _MixArtistCard(
                        id:        id,
                        imgUrl:    imgUrl,
                        name:      name,
                        cardSize:  cardSz,
                        accent:    accent,
                        selected:  _selected.containsKey(id),
                        focusNode: index == 0 ? _firstCardFocus : null,
                        onTap:     () => _toggle(artist),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Horizontal strip of selected artist chips ─────────────────────────────────
class _SelectionStrip extends StatelessWidget {
  final Map<String, Map<String, dynamic>> selected;
  final Color accent;
  final void Function(String id) onRemove;

  const _SelectionStrip({
    required this.selected,
    required this.accent,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final items = selected.entries.toList();
    return SizedBox(
      height: 56,
      child: ListView.separated(
        scrollDirection:  Axis.horizontal,
        itemCount:        items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (_, i) {
          final id   = items[i].key;
          final name = items[i].value['Name'] as String? ?? '';
          final url  = id.isNotEmpty ? JellyfinApi.imageUrl(id, size: 80) : null;
          return Tooltip(
            message: name,
            child: GestureDetector(
              onTap: () => onRemove(id),
              child: Stack(
                children: [
                  Container(
                    width:  48,
                    height: 48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: accent, width: 2),
                    ),
                    child: ClipOval(
                      child: url != null
                          ? CachedNetworkImage(
                              imageUrl: url,
                              fit:      BoxFit.cover,
                              errorWidget: (_, __, ___) =>
                                  _ArtistInitial(name: name, sz: 48),
                            )
                          : _ArtistInitial(name: name, sz: 48),
                    ),
                  ),
                  Positioned(
                    top: 0, right: 0,
                    child: Container(
                      width:  16,
                      height: 16,
                      decoration: BoxDecoration(
                        color:  accent,
                        shape:  BoxShape.circle,
                      ),
                      child: const Icon(Icons.close_rounded,
                          color: Colors.white, size: 10),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// ── Play Mix button ───────────────────────────────────────────────────────────
class _PlayMixButton extends StatefulWidget {
  final Color        accent;
  final bool         playing;
  final FocusNode    focusNode;
  final VoidCallback onTap;

  const _PlayMixButton({
    required this.accent,
    required this.playing,
    required this.focusNode,
    required this.onTap,
  });

  @override
  State<_PlayMixButton> createState() => _PlayMixButtonState();
}

class _PlayMixButtonState extends State<_PlayMixButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: widget.focusNode,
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
          padding:  const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
          decoration: BoxDecoration(
            color: _focused
                ? Color.lerp(widget.accent, Colors.white, 0.15)
                : widget.accent,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color:      widget.accent.withAlpha(_focused ? 0xBB : 0x66),
                blurRadius: _focused ? 28 : 16,
              ),
            ],
          ),
          child: widget.playing
              ? const SizedBox(
                  width:  18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                )
              : const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.shuffle_rounded, color: Colors.white, size: 20),
                    SizedBox(width: 10),
                    Text(
                      'Play Mix',
                      style: TextStyle(
                        color:      Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize:   16,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

// ── Individual artist card with selection toggle ──────────────────────────────
class _MixArtistCard extends StatefulWidget {
  final String     id;
  final String?    imgUrl;
  final String     name;
  final double     cardSize;
  final Color      accent;
  final bool       selected;
  final FocusNode? focusNode;
  final VoidCallback onTap;

  const _MixArtistCard({
    required this.id,
    required this.imgUrl,
    required this.name,
    required this.cardSize,
    required this.accent,
    required this.selected,
    required this.onTap,
    this.focusNode,
  });

  @override
  State<_MixArtistCard> createState() => _MixArtistCardState();
}

class _MixArtistCardState extends State<_MixArtistCard> {
  bool _focused = false;

  void _onFocusChange(bool v) {
    if (!mounted) return;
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
  }

  @override
  Widget build(BuildContext context) {
    final sz     = widget.cardSize;
    final accent = widget.accent;

    return RepaintBoundary(
      child: Focus(
        focusNode:    widget.focusNode,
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
              mainAxisSize: MainAxisSize.min,
              children: [
                // Circle avatar with accent ring on selection/focus
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width:  sz,
                  height: sz,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: widget.selected
                          ? accent
                          : (_focused ? accent.withAlpha(0xBB) : Colors.transparent),
                      width: widget.selected ? 3 : 2,
                    ),
                  ),
                  child: ClipOval(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        widget.imgUrl != null
                            ? CachedNetworkImage(
                                imageUrl:    widget.imgUrl!,
                                fit:         BoxFit.cover,
                                placeholder: (_, _) =>
                                    _ArtistInitial(name: widget.name, sz: sz),
                                errorWidget: (_, _, _) =>
                                    _ArtistInitial(name: widget.name, sz: sz),
                              )
                            : _ArtistInitial(name: widget.name, sz: sz),
                        if (widget.selected)
                          Container(
                            color: accent.withAlpha(0x55),
                            child: const Icon(Icons.check_rounded,
                                color: Colors.white, size: 32),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  widget.name,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: widget.selected
                        ? Colors.white
                        : (_focused ? Colors.white : Colors.white.withAlpha(0xCC)),
                    fontSize:   12,
                    fontWeight: (widget.selected || _focused)
                        ? FontWeight.w600
                        : FontWeight.w400,
                    height: 1.3,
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

class _ArtistInitial extends StatelessWidget {
  final String name;
  final double sz;
  const _ArtistInitial({required this.name, required this.sz});

  @override
  Widget build(BuildContext context) {
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';
    return ColoredBox(
      color: const Color(0xFF16162A),
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
            color:      Colors.white.withAlpha(0x88),
            fontSize:   sz * 0.35,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
