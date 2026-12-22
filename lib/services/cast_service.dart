import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final castServiceProvider = Provider<CastService>((_) => CastService());

class CastService {
  static const _ch = MethodChannel('com.playvibemusic.vibe/cast');

  // Returns false on non-Android or when Play Services are absent.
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
  // Uses 'remoteUrl' extra (Jellyfin stream URL) so local downloads still cast.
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
    } on PlatformException catch (_) {}
  }

  Future<void> stopCasting() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _ch.invokeMethod('stopCasting');
    } on PlatformException catch (_) {}
  }
}
