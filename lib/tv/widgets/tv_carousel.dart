import 'package:flutter/material.dart';
import 'tv_focus_card.dart';

class TvCarouselItem {
  final String  id;
  final String? imageUrl;
  final String  title;
  final String? subtitle;
  final bool    isPlaying;

  const TvCarouselItem({
    required this.id,
    this.imageUrl,
    required this.title,
    this.subtitle,
    this.isPlaying = false,
  });
}

class TvCarousel extends StatefulWidget {
  final String title;
  final List<TvCarouselItem> items;
  final double cardSize;
  final Color  accentColor;
  final void Function(TvCarouselItem item)? onItemTap;

  const TvCarousel({
    super.key,
    required this.title,
    required this.items,
    this.cardSize = 164,
    required this.accentColor,
    this.onItemTap,
  });

  @override
  State<TvCarousel> createState() => _TvCarouselState();
}

class _TvCarouselState extends State<TvCarousel> {
  final _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final cardSz = widget.cardSize;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 14),
          child: Text(
            widget.title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 19,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.1,
            ),
          ),
        ),
        ClipRect(
         child: SizedBox(
          height: cardSz + 60,
          child: ListView.separated(
            controller:      _scrollCtrl,
            scrollDirection: Axis.horizontal,
            padding:         const EdgeInsets.only(left: 2, right: 40),
            itemCount:       widget.items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 18),
            itemBuilder: (context, index) {
              final item = widget.items[index];
              return TvFocusCard(
                imageUrl:    item.imageUrl,
                title:       item.title,
                subtitle:    item.subtitle,
                size:        cardSz,
                accentColor: widget.accentColor,
                isPlaying:   item.isPlaying,
                onTap:       () => widget.onItemTap?.call(item),
              );
            },
          ),
         )),
      ],
    );
  }
}
