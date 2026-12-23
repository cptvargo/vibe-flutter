import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final castServiceProvider = Provider<CastService>((_) => CastService._());

class CastService {
  static const _ch = MethodChannel('com.playvibemusic.vibe/cast');

  // Global callback — fires before onSessionChanged, not gated by any screen.
  // main.dart wires this to manage setCastBlocked + castConnectedProvider.
  void Function(bool connected)? onSessionChangedGlobal;

  // Callback fired when Cast session starts or ends (Android → Flutter).
  void Function(bool connected)? onSessionChanged;

  // Callback fired when the Cast device finishes a track naturally.
  void Function()? onTrackFinished;

  // Callback fired every ~500ms with current Cast position and duration (ms).
  void Function(int positionMs, int durationMs)? onPositionUpdated;

  CastService._() {
    if (defaultTargetPlatform == TargetPlatform.android) {
      _ch.setMethodCallHandler(_handleNative);
    }
  }

  Future<void> _handleNative(MethodCall call) async {
    switch (call.method) {
      case 'onSessionStarted':
        onSessionChangedGlobal?.call(true);
        onSessionChanged?.call(true);
      case 'onSessionEnded':
        onSessionChangedGlobal?.call(false);
        onSessionChanged?.call(false);
      case 'onCastTrackFinished':
        onTrackFinished?.call();
      case 'onCastPositionUpdated':
        final args = call.arguments as Map;
        onPositionUpdated?.call(
          (args['position'] as num).toInt(),
          (args['duration'] as num).toInt(),
        );
    }
  }

  Future<bool> isAvailable() async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _ch.invokeMethod<bool>('isAvailable') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isConnected() async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _ch.invokeMethod<bool>('isConnected') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<String?> getDeviceName() async {
    try {
      return await _ch.invokeMethod<String>('getDeviceName');
    } catch (_) {
      return null;
    }
  }

  // Open Cast device chooser and load the given track once a session starts.
  Future<void> castTrack(MediaItem item) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final extras = item.extras ?? {};
    final url = (extras['remoteUrl'] as String?)
        ?? (extras['url'] as String?)
        ?? '';
    if (url.isEmpty) return;

    try {
      await _ch.invokeMethod('castCurrentTrack', {
        'url':    url,
        'title':  item.title,
        'artist': item.artist ?? '',
        'album':  item.album ?? '',
        'artUrl': extras['artworkHttpsUrl'] as String?,
      });
    } on PlatformException catch (e) {
      debugPrint('CastService.castTrack error: $e');
    }
  }

  Future<void> castPlay() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try { await _ch.invokeMethod('castPlay'); } on PlatformException catch (_) {}
  }

  Future<void> castPause() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try { await _ch.invokeMethod('castPause'); } on PlatformException catch (_) {}
  }

  Future<void> castSeek(int positionMs) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try { await _ch.invokeMethod('castSeek', {'positionMs': positionMs}); }
    on PlatformException catch (_) {}
  }

  Future<void> stopCasting() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try { await _ch.invokeMethod('stopCasting'); } on PlatformException catch (_) {}
  }
}
