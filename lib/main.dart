import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'audio/audio_handler.dart';
import 'config/jellyfin_config.dart';
import 'config/vibe_config.dart';
import 'navigation/router.dart';
import 'tv/tv_app.dart';
import 'widgets/splash_overlay.dart';
import 'providers/connection_notifier.dart';
import 'theme/palette_service.dart';
import 'services/download_service.dart';
import 'services/offline_playlist_service.dart';
import 'services/recently_played_service.dart';
import 'services/last_played_service.dart';
import 'services/on_deck_service.dart';
import 'services/cast_service.dart';
import 'providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Load prefs early so we can restore orientation before the first frame.
  final prefs = await SharedPreferences.getInstance();

  if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) {
    // Allow free rotation — landscape/portrait layout adapts automatically.
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);

    // Draw edge-to-edge (content behind status bar / nav bar)
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

    // White status bar icons — matches our dark UI on both platforms
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor:             Colors.transparent,
      statusBarIconBrightness:    Brightness.light,
      statusBarBrightness:        Brightness.dark,
      systemNavigationBarColor:   Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
    ));
  }

  await Supabase.initialize(
    url:            VibeConfig.supabaseUrl,
    publishableKey: VibeConfig.supabaseAnon,
  );

  await Hive.initFlutter();
  // Load Jellyfin credentials before any screen renders.
  await JellyfinConfig.load();
  await connectionNotifier.load();
  await DownloadService.init();
  await OfflinePlaylistService.init();
  await PaletteService.init();
  await RecentlyPlayedService.init();
  await OnDeckService.init();
  // VibeOutService is initialized in MainShell.initState so it runs after
  // credentials are established (demo or real), not at cold start with defaults.

  final handler = await AudioService.init(
    builder: () => VibeAudioHandler(),
    config: AudioServiceConfig(
      androidNotificationChannelId:   'com.playvibemusic.vibe.audio',
      androidNotificationChannelName: 'Vibe',
      androidNotificationIcon:        'drawable/ic_notification',
      androidNotificationOngoing:     false,
      androidStopForegroundOnPause:   true,
      // audio_service's iOS native layer only sets MPMediaItemArtwork when
      // extras['artCacheFile'] is present — a temp file written by Flutter's
      // pre-fetch. Without preloadArtwork:true on iOS that key is never set
      // and the lock screen shows no artwork.
      preloadArtwork:    true,
      artDownscaleWidth:  512,
      artDownscaleHeight: 512,
      // Brand tint for the notification header and action icons.
      notificationColor: const Color(0xFF7C3AED),
      // ±10 s seek intervals used by the rewind/fastForward notification buttons.
      rewindInterval:      const Duration(seconds: 10),
      fastForwardInterval: const Duration(seconds: 10),
    ),
  );

  // Configure audio session for music playback on both platforms.
  // On iOS this sets AVAudioSessionCategoryPlayback (plays in background,
  // pauses correctly on calls/Siri). On Android it requests audio focus.
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.music());

  // Restore the last played track so the mini player shows on cold start.
  // The audio source is NOT loaded here — it loads on the first play tap
  // to avoid unnecessary network use at startup.
  final lastPlayed = await LastPlayedService.load();
  if (lastPlayed != null) handler.mediaItem.add(lastPlayed);

  // Restore shuffle preference saved before last process kill (car stop, OOM).
  if (prefs.getBool('vibe_shuffle_v1') == true) {
    await handler.setShuffleMode(AudioServiceShuffleMode.all);
  }

  // Restore repeat mode preference saved before last process kill (car stop, OOM).
  final repeatIdx = prefs.getInt('vibe_repeat_v1') ?? 0;
  if (repeatIdx > 0 && repeatIdx < AudioServiceRepeatMode.values.length) {
    await handler.setRepeatMode(AudioServiceRepeatMode.values[repeatIdx]);
  }

  // Auto-resume when a Bluetooth output device connects — covers car stereo
  // (A2DP), headsets (SCO), and BT LE audio reconnect after disconnect.
  // Guard: skip if the user explicitly paused; only auto-resume system-pauses.
  session.devicesChangedEventStream.listen((event) {
    // ignore: experimental_member_use
    final btAdded = event.devicesAdded.any((d) =>
      // ignore: experimental_member_use
      d.type == AudioDeviceType.bluetoothA2dp ||
      // ignore: experimental_member_use
      d.type == AudioDeviceType.bluetoothSco  ||
      // ignore: experimental_member_use
      d.type == AudioDeviceType.bluetoothLe);
    if (btAdded &&
        !handler.playbackState.value.playing &&
        !handler.userPaused &&
        handler.mediaItem.value != null) {
      handler.play();
    }
  });

  // Pause when the audio output becomes noisy (headphone unplug, BT disconnect).
  // Uses systemPause so _userPaused is NOT set — BT reconnect can still auto-resume.
  session.becomingNoisyEventStream.listen((_) {
    if (handler.playbackState.value.playing) handler.systemPause();
  });

  const _isTV = bool.fromEnvironment('TV', defaultValue: false);

  // Build a single ProviderContainer so we can read castServiceProvider here
  // and wire the Cast callbacks permanently — before any screen mounts.
  // These callbacks must survive screen navigation so auto-advance and track
  // reloads work regardless of which screen is currently visible.
  final container = ProviderContainer(
    overrides: [audioHandlerProvider.overrideWithValue(handler)],
  );
  final castSvc = container.read(castServiceProvider);

  // Manage _castBlocked + castConnectedProvider globally — not tied to any screen.
  // This fires before the player screen's onSessionChanged so the flag is correct
  // even when the player screen is not mounted.
  castSvc.onSessionChangedGlobal = (connected) {
    handler.setCastBlocked(connected);
    container.read(castConnectedProvider.notifier).state = connected;
  };

  // When Cast finishes a track naturally, advance the queue globally.
  castSvc.onTrackFinished = () => handler.skipToNext();

  // When a skip completes while casting, reload the new track on the Cast device.
  handler.onCastTrackReady = (item) => castSvc.castTrack(item);

  // Keep Cast position providers in sync globally — not tied to any screen.
  castSvc.onPositionUpdated = (posMs, durMs) {
    container.read(castPositionMsProvider.notifier).state = posMs;
    container.read(castDurationMsProvider.notifier).state = durMs;
  };

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: _isTV ? const TvVibeApp() : const VibeApp(),
    ),
  );
}

class VibeApp extends ConsumerWidget {
  const VibeApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title:                      'Vibe',
      debugShowCheckedModeBanner: false,
      routerConfig:               router,
      scrollBehavior:             const _VibeScrollBehavior(),
      builder: (context, child) => SplashScreen(child: child!),
      theme: ThemeData(
        brightness:              Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        colorScheme: ColorScheme.dark(primary: const Color(0xFF7C3AED)),
      ),
    );
  }
}

// Bouncing physics on every platform — the iOS feel we want for a music app.
// dragDevices includes mouse so click-drag works on Windows/desktop for
// PageViews, ListViews, etc. (Flutter excludes mouse by default on desktop).
class _VibeScrollBehavior extends ScrollBehavior {
  const _VibeScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.trackpad,
  };

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}
