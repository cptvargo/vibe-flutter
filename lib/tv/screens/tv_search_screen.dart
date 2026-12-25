import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../api/jellyfin_api.dart';
import '../../api/jellyfin_models.dart';
import '../../providers.dart';
import 'tv_library_screen.dart';

class TvSearchScreen extends ConsumerStatefulWidget {
  const TvSearchScreen({super.key});

  @override
  ConsumerState<TvSearchScreen> createState() => _TvSearchScreenState();
}

class _TvSearchScreenState extends ConsumerState<TvSearchScreen> {
  final _ctrl             = TextEditingController();
  final _fieldFocus        = FocusNode(debugLabel: 'search-field');
  final _firstResultFocus  = FocusNode(debugLabel: 'search-result-0');
  Timer? _debounce;

  List<Map<String, dynamic>> _results  = [];
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    // Auto-focus the search field when the Search tab is selected.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fieldFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _fieldFocus.dispose();
    _firstResultFocus.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _onChanged(String val) {
    _debounce?.cancel();
    final q = val.trim();
    if (q.isEmpty) {
      setState(() { _results = []; _searching = false; });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 500), () async {
      try {
        final r = await JellyfinApi.search(q);
        final items = (r['Items'] as List?)?.cast<Map<String, dynamic>>() ?? [];
        if (mounted) {
          setState(() { _results = items; _searching = false; });
          if (items.isNotEmpty) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _firstResultFocus.requestFocus();
            });
          }
        }
      } catch (_) {
        if (mounted) setState(() => _searching = false);
      }
    });
  }

  Future<void> _handleTap(Map<String, dynamic> item) async {
    final type = item['Type'] as String? ?? '';
    final id   = item['Id']   as String? ?? '';
    if (id.isEmpty) return;

    if (type == 'Audio') {
      final track = VibeTrack.fromJellyfin(item);
      await ref.read(audioHandlerProvider).playTracks([track]);
    } else if (type == 'MusicAlbum') {
      final name   = item['Name']        as String? ?? '';
      final artist = item['AlbumArtist'] as String? ?? '';
      if (!mounted) return;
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
    } else if (type == 'MusicArtist') {
      final name = item['Name'] as String? ?? '';
      if (!mounted) return;
      Navigator.of(context).push(PageRouteBuilder(
        pageBuilder: (_, anim, __) => FadeTransition(
          opacity: anim,
          child: TvArtistAlbumsScreen(artistId: id, artistName: name),
        ),
        transitionDuration: const Duration(milliseconds: 250),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = ref.watch(ambientThemeProvider).waveformActive;

    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 28, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Search field ────────────────────────────────────────────
          AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            decoration: BoxDecoration(
              color:        Colors.white.withAlpha(0x0F),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _fieldFocus.hasFocus
                    ? accent.withAlpha(0x88)
                    : Colors.white.withAlpha(0x1A),
                width: 1.5,
              ),
            ),
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Icon(Icons.search_rounded,
                      color: accent.withAlpha(0x99), size: 22),
                ),
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    focusNode:  _fieldFocus,
                    onChanged:  _onChanged,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w400,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Search artists, albums, tracks…',
                      hintStyle: TextStyle(
                        color:    Colors.white.withAlpha(0x40),
                        fontSize: 18,
                      ),
                      border:          InputBorder.none,
                      contentPadding:  const EdgeInsets.symmetric(vertical: 16),
                    ),
                    textInputAction: TextInputAction.search,
                    onSubmitted:    _onChanged,
                  ),
                ),
                if (_ctrl.text.isNotEmpty)
                  Focus(
                    onKeyEvent: (_, event) {
                      if (event is KeyDownEvent &&
                          (event.logicalKey == LogicalKeyboardKey.select ||
                           event.logicalKey == LogicalKeyboardKey.enter)) {
                        _ctrl.clear(); _onChanged('');
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: GestureDetector(
                      onTap: () { _ctrl.clear(); _onChanged(''); },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Icon(Icons.clear_rounded,
                            color: Colors.white.withAlpha(0x55), size: 20),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // ── Results ─────────────────────────────────────────────────
          Expanded(
            child: _buildBody(accent),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(Color accent) {
    if (_searching) {
      return Center(
        child: CircularProgressIndicator(color: accent, strokeWidth: 2),
      );
    }
    if (_results.isNotEmpty) {
      return ListView.builder(
        itemCount: _results.length,
        itemBuilder: (context, index) {
          final item    = _results[index];
          final type    = item['Type'] as String? ?? '';
          final id      = item['Id']   as String? ?? '';
          final name    = item['Name'] as String? ?? '';
          // Subtitle: artist name varies by type
          final sub = type == 'Audio'
              ? '${item['AlbumArtist'] ?? item['Artists']?[0] ?? ''}  ·  ${item['Album'] ?? ''}'
              : type == 'MusicAlbum'
                  ? item['AlbumArtist'] as String? ?? ''
                  : ''; // artist

          final imgUrl = id.isNotEmpty
              ? JellyfinApi.imageUrl(id, size: 100)
              : null;

          return _ResultRow(
            type:      type,
            imgUrl:    imgUrl,
            name:      name,
            subtitle:  sub,
            accent:    accent,
            focusNode: index == 0 ? _firstResultFocus : null,
            onTap:     () => _handleTap(item),
          );
        },
      );
    }
    if (_ctrl.text.isNotEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search_off_rounded,
                size: 48, color: Colors.white.withAlpha(0x28)),
            const SizedBox(height: 16),
            Text(
              'No results for "${_ctrl.text}"',
              style: TextStyle(
                color: Colors.white.withAlpha(0x55), fontSize: 16,
              ),
            ),
          ],
        ),
      );
    }
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.search_rounded,
              size: 56, color: accent.withAlpha(0x40)),
          const SizedBox(height: 20),
          const Text(
            'Search ViBE',
            style: TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Artists, albums, and tracks',
            style: TextStyle(
              color:    Colors.white.withAlpha(0x55),
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Single search result row ──────────────────────────────────────────────────
class _ResultRow extends StatefulWidget {
  final String     type;
  final String?    imgUrl;
  final String     name;
  final String     subtitle;
  final Color      accent;
  final FocusNode? focusNode;
  final VoidCallback onTap;

  const _ResultRow({
    required this.type,
    required this.imgUrl,
    required this.name,
    required this.subtitle,
    required this.accent,
    required this.onTap,
    this.focusNode,
  });

  @override State<_ResultRow> createState() => _ResultRowState();
}

class _ResultRowState extends State<_ResultRow> {
  bool _focused = false;

  IconData get _typeIcon => switch (widget.type) {
    'Audio'       => Icons.music_note_rounded,
    'MusicAlbum'  => Icons.album_rounded,
    'MusicArtist' => Icons.person_rounded,
    _             => Icons.library_music_rounded,
  };

  String get _typeLabel => switch (widget.type) {
    'Audio'       => 'TRACK',
    'MusicAlbum'  => 'ALBUM',
    'MusicArtist' => 'ARTIST',
    _             => '',
  };

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: widget.focusNode,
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
          duration: const Duration(milliseconds: 130),
          margin:   const EdgeInsets.only(bottom: 4),
          padding:  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color:        _focused
                ? widget.accent.withAlpha(0x22)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _focused
                  ? widget.accent.withAlpha(0x55)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              // Thumbnail
              Container(
                width: 48, height: 48,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(
                      widget.type == 'MusicArtist' ? 24 : 6),
                  color: const Color(0xFF16162A),
                ),
                child: widget.imgUrl != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(
                            widget.type == 'MusicArtist' ? 24 : 6),
                        child: CachedNetworkImage(
                          imageUrl:    widget.imgUrl!,
                          fit:         BoxFit.cover,
                          errorWidget: (_, _, _) => Icon(_typeIcon,
                              size: 22, color: Colors.white24),
                        ),
                      )
                    : Icon(_typeIcon, size: 22, color: Colors.white24),
              ),

              const SizedBox(width: 16),

              // Text
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color:      _focused ? Colors.white : Colors.white.withAlpha(0xCC),
                        fontSize:   15,
                        fontWeight: _focused ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                    if (widget.subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        widget.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color:    Colors.white.withAlpha(0x55),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // Type badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color:        _focused
                      ? widget.accent.withAlpha(0x33)
                      : Colors.white.withAlpha(0x0A),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  _typeLabel,
                  style: TextStyle(
                    color:       _focused ? widget.accent : Colors.white.withAlpha(0x44),
                    fontSize:    10,
                    fontWeight:  FontWeight.w600,
                    letterSpacing: 1,
                  ),
                ),
              ),

              if (_focused) ...[
                const SizedBox(width: 12),
                Icon(Icons.play_arrow_rounded,
                    size: 20, color: widget.accent.withAlpha(0xBB)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
