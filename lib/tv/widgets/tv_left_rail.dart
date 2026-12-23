import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../tv_tab.dart';

const _kRailW = 86.0;

class TvLeftRail extends StatelessWidget {
  final TvTab      selected;
  final Color      accentColor;
  final void Function(TvTab) onSelect;
  final VoidCallback           onRailRight;

  // External FocusNodes owned by TvShell so the shell can jump focus here
  // when the user presses D-pad Left from the content area.
  final FocusNode homeFocusNode;
  final FocusNode libraryFocusNode;
  final FocusNode mixFocusNode;
  final FocusNode searchFocusNode;

  const TvLeftRail({
    super.key,
    required this.selected,
    required this.accentColor,
    required this.onSelect,
    required this.onRailRight,
    required this.homeFocusNode,
    required this.libraryFocusNode,
    required this.mixFocusNode,
    required this.searchFocusNode,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _kRailW,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const SizedBox(height: 28),

          // ViBE wordmark — just the V
          Padding(
            padding: const EdgeInsets.only(bottom: 36),
            child: Text(
              'V',
              style: TextStyle(
                color:      accentColor,
                fontSize:   28,
                fontWeight: FontWeight.w900,
                letterSpacing: -1,
              ),
            ),
          ),

          _RailItem(
            icon:        Icons.home_rounded,
            label:       'Home',
            selected:    selected == TvTab.home,
            accentColor: accentColor,
            focusNode:   homeFocusNode,
            onTap:       () => onSelect(TvTab.home),
            onRight:     onRailRight,
          ),
          const SizedBox(height: 8),
          _RailItem(
            icon:        Icons.grid_view_rounded,
            label:       'Library',
            selected:    selected == TvTab.library,
            accentColor: accentColor,
            focusNode:   libraryFocusNode,
            onTap:       () => onSelect(TvTab.library),
            onRight:     onRailRight,
          ),
          const SizedBox(height: 8),
          _RailItem(
            icon:        Icons.shuffle_rounded,
            label:       'Mix',
            selected:    selected == TvTab.mix,
            accentColor: accentColor,
            focusNode:   mixFocusNode,
            onTap:       () => onSelect(TvTab.mix),
            onRight:     onRailRight,
          ),
          const SizedBox(height: 8),
          _RailItem(
            icon:        Icons.search_rounded,
            label:       'Search',
            selected:    selected == TvTab.search,
            accentColor: accentColor,
            focusNode:   searchFocusNode,
            onTap:       () => onSelect(TvTab.search),
            onRight:     onRailRight,
          ),

          const Spacer(),

          _RailItem(
            icon:        Icons.tune_rounded,
            label:       'Settings',
            selected:    false,
            accentColor: accentColor,
            focusNode:   FocusNode(),
            onTap:       () {},
            onRight:     onRailRight,
          ),
          const SizedBox(height: 28),
        ],
      ),
    );
  }
}

class _RailItem extends StatefulWidget {
  final IconData     icon;
  final String       label;
  final bool         selected;
  final Color        accentColor;
  final FocusNode    focusNode;
  final VoidCallback onTap;
  final VoidCallback onRight;

  const _RailItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.accentColor,
    required this.focusNode,
    required this.onTap,
    required this.onRight,
  });

  @override
  State<_RailItem> createState() => _RailItemState();
}

class _RailItemState extends State<_RailItem> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.selected || _focused;

    return Focus(
      focusNode:    widget.focusNode,
      onFocusChange: (v) => setState(() => _focused = v),
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;

        if (event.logicalKey == LogicalKeyboardKey.select ||
            event.logicalKey == LogicalKeyboardKey.enter  ||
            event.logicalKey == LogicalKeyboardKey.gameButtonA) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        // D-pad Right from the rail → move into content
        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          widget.onRight();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width:  _kRailW,
          height: 60,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: active
                ? widget.accentColor.withAlpha(0x22)
                : Colors.transparent,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                widget.icon,
                size:  22,
                color: active
                    ? widget.accentColor
                    : Colors.white.withAlpha(0x55),
              ),
              const SizedBox(height: 4),
              Text(
                widget.label.toUpperCase(),
                style: TextStyle(
                  color: active
                      ? widget.accentColor
                      : Colors.white.withAlpha(0x44),
                  fontSize:      8,
                  fontWeight:    FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
              // Selected indicator — 2px line at bottom of item, no shadow
              if (widget.selected)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Container(
                    width:  24,
                    height: 2,
                    decoration: BoxDecoration(
                      color:        widget.accentColor,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
