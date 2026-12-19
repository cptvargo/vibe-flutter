import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../tv_tab.dart';

const _kRailW = 68.0;

class TvLeftRail extends StatelessWidget {
  final TvTab   selected;
  final Color   accentColor;
  final void Function(TvTab) onSelect;

  const TvLeftRail({
    super.key,
    required this.selected,
    required this.accentColor,
    required this.onSelect,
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
                color: accentColor,
                fontSize: 28,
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
            onTap:       () => onSelect(TvTab.home),
          ),
          const SizedBox(height: 8),
          _RailItem(
            icon:        Icons.grid_view_rounded,
            label:       'Library',
            selected:    selected == TvTab.library,
            accentColor: accentColor,
            onTap:       () => onSelect(TvTab.library),
          ),
          const SizedBox(height: 8),
          _RailItem(
            icon:        Icons.search_rounded,
            label:       'Search',
            selected:    selected == TvTab.search,
            accentColor: accentColor,
            onTap:       () => onSelect(TvTab.search),
          ),

          const Spacer(),

          // Bottom: settings placeholder
          _RailItem(
            icon:        Icons.tune_rounded,
            label:       'Settings',
            selected:    false,
            accentColor: accentColor,
            onTap:       () {},
          ),
          const SizedBox(height: 28),
        ],
      ),
    );
  }
}

class _RailItem extends StatefulWidget {
  final IconData icon;
  final String   label;
  final bool     selected;
  final Color    accentColor;
  final VoidCallback onTap;

  const _RailItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.accentColor,
    required this.onTap,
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
          duration: const Duration(milliseconds: 180),
          width:  _kRailW,
          height: 52,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: active
                ? widget.accentColor.withAlpha(0x22)
                : Colors.transparent,
            boxShadow: active && widget.selected
                ? [BoxShadow(
                    color:      widget.accentColor.withAlpha(0x33),
                    blurRadius: 16,
                  )]
                : [],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(
                widget.icon,
                size:  24,
                color: active
                    ? widget.accentColor
                    : Colors.white.withAlpha(0x55),
              ),
              // Active indicator — thin bar on the right edge
              if (widget.selected)
                Positioned(
                  right: 0,
                  top:   8,
                  bottom: 8,
                  child: Container(
                    width: 3,
                    decoration: BoxDecoration(
                      color:        widget.accentColor,
                      borderRadius: BorderRadius.circular(2),
                      boxShadow: [
                        BoxShadow(
                          color:      widget.accentColor.withAlpha(0xAA),
                          blurRadius: 8,
                        ),
                      ],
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
