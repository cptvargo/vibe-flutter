import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import '../api/jellyfin_api.dart';
import '../api/jellyfin_models.dart';

class DownloadService {
  static const _boxName = 'vibe_downloads_v1';
  static Box<Map>? _box;
  static String?   _dir;

  static final _active     = <String, double>{};
  static final _activeInfo = <String, (String title, String artist)>{};
  static final _errors     = <String, String>{};

  static final _onChange = StreamController<void>.broadcast();
  static Stream<void> get onChange => _onChange.stream;

  // Persistent HTTP client — reuses TCP connections across all parallel downloads.
  static final _httpClient = HttpClient()
    ..autoUncompress = false
    ..idleTimeout = const Duration(seconds: 60);

  static Future<void> init() async {
    _box = await Hive.openBox<Map>(_boxName);
    final docDir = await getApplicationDocumentsDirectory();
    _dir = '${docDir.path}/vibe_downloads';
    await Directory(_dir!).create(recursive: true);
    await _migrateUnknownExtensions();
  }

  // Earlier builds saved files as .audio — an extension iOS AVPlayer cannot
  // identify via UTI lookup, causing silent playback failure. Delete any such
  // entries so they are re-downloaded with the correct extension.
  static Future<void> _migrateUnknownExtensions() async {
    final stale = <String>[
      for (final key in (_box?.keys ?? []))
        if (_box?.get(key)?['filePath']?.toString().endsWith('.audio') == true)
          key as String,
    ];
    for (final id in stale) {
      final data = _box?.get(id);
      final stored = data?['filePath'] as String?;
      if (stored != null) {
        final path = _resolvePath(stored);
        if (path != null) {
          try { await File(path).delete(); } catch (_) {}
        }
      }
      await _box?.delete(id);
    }
  }

  // Map the Content-Type MIME type to a file extension that both iOS
  // (AVPlayer / UTI lookup) and Android (ExoPlayer) can recognise.
  static String _extForContentType(String? contentType) {
    if (contentType == null) return '.mp3';
    final mime = contentType.split(';').first.trim().toLowerCase();
    return switch (mime) {
      'audio/mpeg' || 'audio/mp3'                  => '.mp3',
      'audio/flac' || 'audio/x-flac'               => '.flac',
      'audio/mp4' || 'audio/x-m4a' || 'video/mp4' => '.m4a',
      'audio/aac' || 'audio/aacp'                  => '.aac',
      'audio/ogg' || 'application/ogg'             => '.ogg',
      'audio/wav' || 'audio/x-wav' || 'audio/wave' => '.wav',
      'audio/aiff' || 'audio/x-aiff'               => '.aiff',
      _                                             => '.mp3',
    };
  }

  // Resolve a stored filePath value to a real filesystem path.
  // Old builds stored absolute paths; new builds store just the filename.
  // Both are handled here so existing downloads survive the migration.
  // Returns null if _dir isn't initialised yet (init() not called).
  static String? _resolvePath(String stored) {
    if (_dir == null) return null;
    final name = (stored.contains('/') || stored.contains('\\'))
        ? stored.split(RegExp(r'[/\\]')).last   // legacy absolute → strip to filename
        : stored;
    return '$_dir/$name';
  }

  // ── Status helpers ────────────────────────────────────────────────────────

  static bool   isDownloaded(String id)  => _box?.containsKey(id) == true;
  static bool   isDownloading(String id) => _active.containsKey(id);
  static double progress(String id)      => _active[id] ?? 0.0;
  static String? errorFor(String id)     => _errors[id];

  static bool get hasActiveDownloads => _active.isNotEmpty;
  static int  get activeCount        => _active.length;
  static List<String> get activeItemIds => _active.keys.toList();

  static (String title, String artist)? activeInfo(String id) => _activeInfo[id];

  // ── Data access ───────────────────────────────────────────────────────────

  static Map<String, dynamic>? getDownloadData(String id) {
    final raw = _box?.get(id);
    return raw != null ? Map<String, dynamic>.from(raw) : null;
  }

  // All downloads sorted newest-first (for the flat list view only).
  static List<Map<String, dynamic>> getDownloads() {
    return (_box?.values ?? [])
        .map((m) => Map<String, dynamic>.from(m))
        .toList()
      ..sort((a, b) {
        final ad = a['downloadedAt'] as String? ?? '';
        final bd = b['downloadedAt'] as String? ?? '';
        return bd.compareTo(ad);
      });
  }

  // Synchronous lookup used by the audio handler at play time.
  static String? localPathSync(String id) {
    final stored = _box?.get(id)?['filePath'] as String?;
    return stored != null ? _resolvePath(stored) : null;
  }

  static VibeTrack trackFromData(Map<String, dynamic> data) => VibeTrack(
    id:          data['itemId']    as String,
    url:         Uri.file(_resolvePath(data['filePath'] as String) ?? data['filePath'] as String).toString(),
    title:       data['title']    as String? ?? '',
    artist:      data['artist']   as String? ?? '',
    album:       data['album']    as String? ?? '',
    albumId:     data['albumId']  as String?,
    artistId:    data['artistId'] as String?,
    artworkUrl:        data['artworkUrl'] as String? ?? '',
    colorUrl:          data['colorUrl']   as String? ?? '',
    blurHash:          data['blurHash']   as String?,
    duration:          Duration(microseconds: data['durationMicros'] as int? ?? 0),
    normalizationGain: (data['normalizationGain'] as num?)?.toDouble(),
    raw:               {},
  );

  // Patch stored metadata without touching the audio file.
  static Future<void> updateTrackMetadata(String id, Map<String, dynamic> updates) async {
    final existing = _box?.get(id);
    if (existing == null) return;
    await _box?.put(id, {...Map<String, dynamic>.from(existing), ...updates});
  }

  // ── Storage ───────────────────────────────────────────────────────────────

  static Future<int> storageUsedBytes() async {
    int total = 0;
    for (final data in getDownloads()) {
      final stored = data['filePath'] as String?;
      if (stored != null) {
        try {
          final path = _resolvePath(stored);
          if (path != null) {
            final f = File(path);
            if (await f.exists()) total += await f.length();
          }
        } catch (_) {}
      }
    }
    return total;
  }

  // ── Download ──────────────────────────────────────────────────────────────

  static Future<void> downloadTrack(VibeTrack track, {int fallbackPosition = 0}) async {
    if (isDownloaded(track.id) || isDownloading(track.id)) return;

    _active[track.id]     = 0.0;
    _activeInfo[track.id] = (track.title, track.artist);
    _errors.remove(track.id);
    _onChange.add(null);

    // path is determined after we know the Content-Type of the response.
    String? path;
    try {
      // Serve original file — all library tracks are MP3s (yt-dlp), so static
      // download is fast and correct. Transcoding fails on this server (no FFmpeg).
      final req = await _httpClient.getUrl(
          Uri.parse(JellyfinApi.downloadUrl(track.id, bitrateKbps: null)));
      req.headers.add('X-Emby-Authorization', JellyfinApi.authHeader);
      final res = await req.close();
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode} for track ${track.id}');
      }

      // Derive extension from Content-Type so iOS AVPlayer can identify the
      // format via UTI lookup on the local file:// URL.
      final ext = _extForContentType(res.headers.value('content-type'));
      path = '${_dir!}/${track.id}$ext';

      final total    = res.contentLength; // -1 when server uses chunked encoding (transcoded)
      int   received = 0;

      final sink = File(path).openWrite();
      double lastNotified = 0.0;
      await for (final chunk in res) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          final p = received / total;
          if (p - lastNotified >= 0.01 || p >= 1.0) {
            lastNotified = p;
            _active[track.id] = p;
            _onChange.add(null);
          }
        } else {
          // Transcoded stream: no Content-Length — pulse progress based on bytes
          // received so the UI shows activity instead of staying frozen at 0%.
          final p = (received / (10 * 1024 * 1024)).clamp(0.0, 0.95);
          if (p - lastNotified >= 0.02) {
            lastNotified = p;
            _active[track.id] = p;
            _onChange.add(null);
          }
        }
      }
      await sink.flush();
      await sink.close();

      // Guard against truncated downloads (WiFi drop mid-stream) and empty
      // files (iCloud placeholder on-device, 0-byte server response, etc.).
      // M4A files store the duration atom at the end; a partial file has no
      // duration and plays as 00:00.
      if (total > 0 && received < total) {
        throw Exception('Incomplete download: got $received of $total bytes');
      }
      final writtenSize = await File(path).length();
      if (writtenSize == 0) {
        throw Exception('Downloaded file is empty for track ${track.id}');
      }
      // Verify the saved file starts with a known audio magic header so we
      // catch cases where Jellyfin returned an error page instead of audio
      // (e.g. the Content-Length check above was skipped because the server
      // used chunked transfer and didn't set Content-Length).
      await _verifyAudioMagic(path, track.id);

      // Pre-seed CachedNetworkImage's disk cache with artwork so all widgets
      // display images offline. Cache album art at every display size, then
      // cache the artist image as well (used by artist screen hero + avatars).
      await _cacheArtwork(track.artworkUrl);
      if (track.artistId != null && track.artistId!.isNotEmpty) {
        await _cacheArtwork(JellyfinApi.imageUrl(track.artistId!, size: 600));
      }

      // Disc + track numbers come from Jellyfin metadata (raw), which is
      // populated when the track was fetched from the album screen.
      // fallbackPosition is only used when raw is empty (should never happen
      // for normal album downloads, but guards against future edge cases).
      final discNumber  = track.raw['ParentIndexNumber'] as int? ?? 1;
      final trackNumber = track.raw['IndexNumber']       as int? ?? fallbackPosition;

      await _box?.put(track.id, {
        'itemId':        track.id,
        'title':         track.title,
        'artist':        track.artist,
        'albumArtist':   track.raw['AlbumArtist'] as String? ?? track.artist,
        'album':         track.album,
        'albumId':       track.albumId,
        'artistId':      track.artistId,
        'artworkUrl':    track.artworkUrl,
        'colorUrl':      track.colorUrl,
        'blurHash':          track.blurHash,
        'filePath':          path.split(RegExp(r'[/\\]')).last, // filename only
        'durationMicros':    track.duration.inMicroseconds,
        'normalizationGain': track.normalizationGain,
        'discNumber':    discNumber,
        'trackNumber':   trackNumber,
        'downloadedAt':  DateTime.now().toIso8601String(),
      });

      _active.remove(track.id);
      _activeInfo.remove(track.id);
      _onChange.add(null);
    } catch (e) {
      _active.remove(track.id);
      _activeInfo.remove(track.id);
      _errors[track.id] = e.toString();
      _onChange.add(null);
      if (path != null) {
        try { await File(path).delete(); } catch (_) {}
      }
    }
  }

  // Fire-and-forget parallel downloader.
  // Note: download ORDER does not affect playback order.
  // disc/trackNumber come from Jellyfin metadata on the VibeTrack, not from
  // which track happens to finish first.
  static void downloadTracks(List<VibeTrack> tracks, {int concurrency = 6}) {
    Future(() async {
      int idx = 0;
      Future<void> worker() async {
        while (true) {
          final i = idx++;
          if (i >= tracks.length) break;
          await downloadTrack(tracks[i], fallbackPosition: i);
        }
      }
      final slots = List.generate(
        concurrency.clamp(1, tracks.length),
        (_) => worker(),
      );
      await Future.wait(slots);
    });
  }

  // Downloads artwork and stores it in CachedNetworkImage's disk cache under
  // every URL size variant the app uses, so all widgets show artwork offline.
  static Future<void> _cacheArtwork(String artworkUrl) async {
    if (artworkUrl.isEmpty) return;
    try {
      final client = HttpClient();
      // Download at the largest size (600) once.
      final url600 = _artworkVariant(artworkUrl, 600);
      final req = await client.getUrl(Uri.parse(url600));
      req.headers.add('X-Emby-Authorization', JellyfinApi.authHeader);
      final res = await req.close();
      if (res.statusCode != 200) return;
      final bytes = await consolidateHttpClientResponseBytes(res);
      client.close();
      // Store the same bytes under every URL key the UI requests so all
      // CachedNetworkImage calls get a cache hit regardless of their size param.
      final cache = DefaultCacheManager();
      for (final size in const [100, 300, 400, 600]) {
        await cache.putFile(
          _artworkVariant(artworkUrl, size),
          bytes,
          fileExtension: 'jpg',
        );
      }
    } catch (_) {}
  }

  // Replace fillHeight/fillWidth in a Jellyfin image URL with [size].
  static String _artworkVariant(String url, int size) =>
      url
          .replaceAll(RegExp(r'fillHeight=\d+'), 'fillHeight=$size')
          .replaceAll(RegExp(r'fillWidth=\d+'), 'fillWidth=$size');

  // Reads the first 12 bytes of a downloaded file and checks for known audio
  // magic headers. Throws if none match, which causes the caller to delete the
  // file and surface an error rather than storing a non-playable file in Hive.
  static Future<void> _verifyAudioMagic(String path, String trackId) async {
    final f = File(path);
    final raf = await f.open();
    final header = Uint8List(12);
    try {
      await raf.readInto(header);
    } finally {
      await raf.close();
    }
    // MP3: ID3 tag ('ID3') or sync word (0xFF 0xFx)
    final isMP3 = (header[0] == 0x49 && header[1] == 0x44 && header[2] == 0x33) ||
                  (header[0] == 0xFF && (header[1] & 0xE0) == 0xE0);
    // FLAC: 'fLaC'
    final isFLAC = header[0] == 0x66 && header[1] == 0x4C &&
                   header[2] == 0x61 && header[3] == 0x43;
    // M4A / AAC / MP4: bytes 4–7 == 'ftyp'
    final isMp4 = header[4] == 0x66 && header[5] == 0x74 &&
                  header[6] == 0x79 && header[7] == 0x70;
    // OGG
    final isOGG = header[0] == 0x4F && header[1] == 0x67 &&
                  header[2] == 0x67 && header[3] == 0x53;
    // WAV / AIFF: 'RIFF'/'FORM'
    final isWAV  = header[0] == 0x52 && header[1] == 0x49 &&
                   header[2] == 0x46 && header[3] == 0x46;
    final isAIFF = header[0] == 0x46 && header[1] == 0x4F &&
                   header[2] == 0x52 && header[3] == 0x4D;
    if (!isMP3 && !isFLAC && !isMp4 && !isOGG && !isWAV && !isAIFF) {
      throw Exception('Downloaded file for $trackId is not a recognised audio format');
    }
  }

  // ── Delete ────────────────────────────────────────────────────────────────

  static Future<void> deleteDownload(String id) async {
    final data = _box?.get(id);
    if (data != null) {
      final stored = data['filePath'] as String?;
      if (stored != null) {
        final path = _resolvePath(stored);
        if (path != null) {
          try { await File(path).delete(); } catch (_) {}
        }
      }
    }
    await _box?.delete(id);
    _onChange.add(null);
  }
}
