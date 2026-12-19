import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers.dart';

class TvSearchScreen extends ConsumerWidget {
  const TvSearchScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = ref.watch(ambientThemeProvider).waveformActive;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.search_rounded,
              size: 56, color: accent.withAlpha(0x66)),
          const SizedBox(height: 20),
          const Text(
            'Search',
            style: TextStyle(
              color:      Colors.white,
              fontSize:   26,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Coming soon',
            style: TextStyle(
              color:    Colors.white.withAlpha(0x55),
              fontSize: 16,
            ),
          ),
        ],
      ),
    );
  }
}
