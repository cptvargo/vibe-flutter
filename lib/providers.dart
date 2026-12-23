import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'api/jellyfin_models.dart';
import 'audio/audio_handler.dart';
import 'services/artist_mix_service.dart';
import 'services/fire_mix_service.dart';
import 'services/preset_mix_service.dart';
import 'theme/ambient_theme.dart';
import 'theme/palette_service.dart';
import 'theme/vibe_theme.dart';

export 'services/artist_mix_service.dart' show ArtistMixEntry;
export 'providers/dj_mode_notifier.dart' show DjModeNotifier, djModeProvider;

// Audio handler — initialized in main.dart and overridden in ProviderScope
final audioHandlerProvider = Provider<VibeAudioHandler>(
  (ref) => throw UnimplementedError('audioHandlerProvider must be overridden'),
);

// True while the full player screen is on the navigation stack
final playerOpenProvider = StateProvider<bool>((ref) => false);

// True when a Cast (Chromecast) session is active
final castConnectedProvider = StateProvider<bool>((ref) => false);

// True when Cast is actively playing (false = paused or not connected)
final castPlayingProvider = StateProvider<bool>((ref) => false);

// Cast playback position and duration in milliseconds (0 when not casting)
final castPositionMsProvider = StateProvider<int>((ref) => 0);
final castDurationMsProvider = StateProvider<int>((ref) => 0);

// True when the currently playing track is from the AI library
final isAIProvider = StateProvider<bool>((ref) => false);

// Current palette — updated when track changes
final paletteProvider = StateProvider<VibePalette>((ref) => VibePalette.fallback);

// Current theme — Synthwave when AI tab is active, regular otherwise
final themeProvider = Provider<VibeTheme>((ref) {
  final palette = ref.watch(paletteProvider);
  final isAI    = ref.watch(isAIProvider);
  return isAI ? VibeTheme.synthwave(palette) : VibeTheme.from(palette);
});

// Player theme — always palette-based regardless of active tab.
// Used by MiniPlayer and PlayerScreen so colors follow the playing track,
// not whichever tab the user has open.
final playerThemeProvider = Provider<VibeTheme>((ref) {
  final palette = ref.watch(paletteProvider);
  return VibeTheme.from(palette);
});

// Ambient theme — rich multi-color palette for premium visual effects in the player
final ambientThemeProvider = Provider<AmbientTheme>((ref) {
  return AmbientTheme.from(ref.watch(paletteProvider));
});

// Fire Mix — tracks the user has marked as fire; persisted to SharedPreferences
class FireMixNotifier extends StateNotifier<List<VibeTrack>> {
  FireMixNotifier() : super([]) {
    _load();
  }

  Future<void> _load() async {
    state = await FireMixService.load();
  }

  Future<void> toggle(VibeTrack track) async {
    final alreadyFired = state.any((t) => t.id == track.id);
    state = alreadyFired
        ? state.where((t) => t.id != track.id).toList()
        : [...state, track];
    await FireMixService.save(state);
  }

  bool contains(String trackId) => state.any((t) => t.id == trackId);
}

final fireMixProvider =
    StateNotifierProvider<FireMixNotifier, List<VibeTrack>>(
  (ref) => FireMixNotifier(),
);

// Artist Mix — up to 7 pinned artists whose songs are merged and shuffled on play
class ArtistMixNotifier extends StateNotifier<List<ArtistMixEntry>> {
  ArtistMixNotifier() : super([]) { _load(); }

  Future<void> _load() async => state = await ArtistMixService.load();

  Future<void> add(ArtistMixEntry artist) async {
    if (state.length >= 7 || state.any((a) => a.id == artist.id)) return;
    state = [...state, artist];
    await ArtistMixService.save(state);
  }

  Future<void> remove(String artistId) async {
    state = state.where((a) => a.id != artistId).toList();
    await ArtistMixService.save(state);
  }

  bool contains(String artistId) => state.any((a) => a.id == artistId);
}

final artistMixProvider =
    StateNotifierProvider<ArtistMixNotifier, List<ArtistMixEntry>>(
  (ref) => ArtistMixNotifier(),
);

// Preset mixes — generated once per day, cached in SharedPreferences.
// Invalidate by calling PresetMixService.invalidate() then ref.invalidate(presetMixesProvider).
final presetMixesProvider = FutureProvider<List<VibeMix>>((ref) {
  return PresetMixService.getMixes();
});

