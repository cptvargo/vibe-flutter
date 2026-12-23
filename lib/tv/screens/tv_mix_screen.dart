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

  static int _cols(double width) {
    if (width > 900) return 6;
    if (width > 700) return 5;
    return 4;
  }

  @override
  Widget build(BuildContext context) {
    final accent = ref.watch(ambientThemeProvider).waveformActive;

    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF7C3AED), strokeWidth: 2),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Left sidebar: mix controls ──────────────────────────────────────
        _MixSidebar(
          selected:  _selected,
          accent:    accent,
          playing:   _playing,
          playFocus: _playFocus,
          onRemove:  (id) => setState(() => _selected.remove(id)),
          onPlay:    _playMix,
        ),

        Container(width: 1, color: Colors.white.withAlpha(0x0D)),

        // ── Right: browsable artist grid ────────────────────────────────────
        Expanded(
          child: FocusTraversalGroup(
            policy: ReadingOrderTraversalPolicy(),
            child: LayoutBuilder(
              builder: (ctx, constraints) {
                final cols   = _cols(constraints.maxWidth);
                final cardSz = ((constraints.maxWidth - 20.0 * (cols - 1)) / cols)
                    .clamp(80.0, 180.0);
                return GridView.builder(
                  padding:      const EdgeInsets.fromLTRB(28, 28, 28, 32),
                  cacheExtent:  800,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount:   cols,
                    crossAxisSpacing: 20,
                    mainAxisSpacing:  28,
                    mainAxisExtent:   cardSz + 54,
                  ),
                  itemCount:   _artists.length,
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
    );
  }
}

// ── Left sidebar ──────────────────────────────────────────────────────────────
// No BoxShadow, no blur — plain semi-transparent surface safe for Onn.
class _MixSidebar extends StatelessWidget {
  final Map<String, Map<String, dynamic>> selected;
  final Color      accent;
  final bool       playing;
  final FocusNode  playFocus;
  final void Function(String) onRemove;
  final VoidCallback onPlay;

  const _MixSidebar({
    required this.selected,
    required this.accent,
    required this.playing,
    required this.playFocus,
    required this.onRemove,
    required this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    final hasSelection = selected.isNotEmpty;

    return Container(
      width: 240,
      color: Colors.black.withAlpha(0x33),
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Label
          Text(
            'ARTIST MIX',
            style: TextStyle(
              color:         accent.withAlpha(0xBB),
              fontSize:      10,
              fontWeight:    FontWeight.w700,
              letterSpacing: 3,
            ),
          ),
          const SizedBox(height: 12),

          // Title
          const Text(
            'Build your\npersonal mix',
            style: TextStyle(
              color:      Colors.white,
              fontSize:   22,
              fontWeight: FontWeight.w800,
              height:     1.2,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 8),

          Text(
            hasSelection
                ? '${selected.length} artist${selected.length == 1 ? '' : 's'} selected'
                : 'Select artists from the grid →',
            style: TextStyle(
              color:    Colors.white.withAlpha(hasSelection ? 0xBB : 0x55),
              fontSize: 13,
              height:   1.4,
            ),
          ),

          const SizedBox(height: 28),

          // Divider
          Container(height: 1, color: Colors.white.withAlpha(0x12)),

          const SizedBox(height: 24),

          // Selected artists — simple wrap of circles, no animation
          if (hasSelection) ...[
            Text(
              'SELECTED',
              style: TextStyle(
                color:         Colors.white.withAlpha(0x44),
                fontSize:      9,
                fontWeight:    FontWeight.w700,
                letterSpacing: 2,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: selected.entries.map((e) {
                final id   = e.key;
                final name = e.value['Name'] as String? ?? '';
                final url  = id.isNotEmpty
                    ? JellyfinApi.imageUrl(id, size: 80)
                    : null;
                return GestureDetector(
                  onTap: () => onRemove(id),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width:  44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: accent, width: 1.5),
                        ),
                        child: ClipOval(
                          child: url != null
                              ? CachedNetworkImage(
                                  imageUrl:    url,
                                  fit:         BoxFit.cover,
                                  errorWidget: (_, __, ___) =>
                                      _Initial(name: name, sz: 44, accent: accent),
                                )
                              : _Initial(name: name, sz: 44, accent: accent),
                        ),
                      ),
                      // ✕ badge — no shadow, just flat colored dot
                      Positioned(
                        top: -2, right: -2,
                        child: Container(
                          width:  14,
                          height: 14,
                          decoration: BoxDecoration(
                            color: accent,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.close_rounded,
                              color: Colors.white, size: 9),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 28),
          ],

          const Spacer(),

          // Play Mix button
          _PlayMixButton(
            accent:    accent,
            playing:   playing,
            enabled:   hasSelection,
            focusNode: playFocus,
            onTap:     onPlay,
          ),
        ],
      ),
    );
  }
}

// ── Play Mix button ───────────────────────────────────────────────────────────
// No BoxShadow — the accent fill is enough depth cue on a TV.
class _PlayMixButton extends StatefulWidget {
  final Color        accent;
  final bool         playing;
  final bool         enabled;
  final FocusNode    focusNode;
  final VoidCallback onTap;

  const _PlayMixButton({
    required this.accent,
    required this.playing,
    required this.enabled,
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
    final on = widget.enabled;

    return Focus(
      focusNode: widget.focusNode,
      onFocusChange: (v) => setState(() => _focused = v),
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent && on &&
            (event.logicalKey == LogicalKeyboardKey.select ||
             event.logicalKey == LogicalKeyboardKey.enter)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: on ? widget.onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width:    double.infinity,
          padding:  const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: on
                ? (_focused
                    ? Color.lerp(widget.accent, Colors.white, 0.15)
                    : widget.accent)
                : Colors.white.withAlpha(0x14),
            borderRadius: BorderRadius.circular(14),
          ),
          child: widget.playing
              ? const Center(
                  child: SizedBox(
                    width:  18,
                    height: 18,
                    child:  CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white),
                  ),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.shuffle_rounded,
                      color: on ? Colors.white : Colors.white.withAlpha(0x44),
                      size:  20,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Play Mix',
                      style: TextStyle(
                        color:      on ? Colors.white : Colors.white.withAlpha(0x44),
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

// ── Artist card — same performance pattern as library grid ────────────────────
// RepaintBoundary + AnimatedScale, no BoxShadow, no AnimationController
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
                // Circle with border on focus/selection — no shadow
                Container(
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
                                    _Initial(name: widget.name, sz: sz, accent: accent),
                                errorWidget: (_, _, _) =>
                                    _Initial(name: widget.name, sz: sz, accent: accent),
                              )
                            : _Initial(name: widget.name, sz: sz, accent: accent),
                        // Selection overlay — flat color, no blur
                        if (widget.selected)
                          ColoredBox(
                            color: accent.withAlpha(0x55),
                            child: const Center(
                              child: Icon(Icons.check_rounded,
                                  color: Colors.white, size: 32),
                            ),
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

class _Initial extends StatelessWidget {
  final String name;
  final double sz;
  final Color  accent;
  const _Initial({required this.name, required this.sz, required this.accent});

  @override
  Widget build(BuildContext context) {
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';
    return ColoredBox(
      color: const Color(0xFF16162A),
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
            color:      accent.withAlpha(0xBB),
            fontSize:   sz * 0.35,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
