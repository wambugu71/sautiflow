import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:dart_ytmusic_api/dart_ytmusic_api.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/cached_stream_item.dart';
import 'lyrics_service.dart';

typedef TrackCover = ({Uint8List bytes, String? url});
typedef CoverMatch = ({String title, String artist, Uint8List bytes});

class TrackArtworkService {
  TrackArtworkService({
    this.createClient = http.Client.new,
    this.supportDirectory = getApplicationSupportDirectory,
  });

  static final instance = TrackArtworkService();
  final http.Client Function() createClient;
  final Future<Directory> Function() supportDirectory;
  static const _maxBytes = 8 * 1024 * 1024;
  static final _videoId = RegExp(r'^[a-zA-Z0-9_-]{11}$');
  final _memory = <String, TrackCover>{};
  final _pending = <String, Future<TrackCover?>>{};

  /// Prefer square Music covers. Video thumbnails are a fallback for tracks
  /// without a cover, including older records containing an ID instead of a URL.
  static List<String> candidates(String videoId, String? thumbnail) {
    final uri = Uri.tryParse(thumbnail?.trim() ?? '');
    final urls = <String>{};
    final youtube = _videoId.hasMatch(videoId);
    if (uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty) {
      final host = uri.host;
      final videoThumbnail =
          host.endsWith('.ytimg.com') || host == 'img.youtube.com';
      if (host.endsWith('.googleusercontent.com') ||
          host.endsWith('.ggpht.com')) {
        final size = RegExp(r'=(?:w(\d+)-h(\d+)|s(\d+))(?=-|$)');
        final match = size.firstMatch(uri.path);
        if (match != null && int.parse(match[1] ?? match[3]!) < 768) {
          final large = match[3] == null ? '=w768-h768' : '=s768';
          urls.add(
              uri.replace(path: uri.path.replaceFirst(size, large)).toString());
        }
      }
      if (!youtube || !videoThumbnail) urls.add(uri.toString());
    }
    if (youtube) {
      final base = 'https://i.ytimg.com/vi/$videoId';
      urls.add('$base/maxresdefault.jpg');
      urls.add('$base/hqdefault.jpg');
    }
    return urls.toList();
  }

  // Check both dimensions and decodability, without retaining a full-size
  // bitmap. YouTube may return a tiny placeholder even for a large image URL.
  static Future<bool> _valid(Uint8List bytes,
      {bool requireMedium = true}) async {
    if (bytes.isEmpty || bytes.length > _maxBytes) return false;
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (requireMedium &&
          (descriptor.width < 320 || descriptor.height < 240)) {
        return false;
      }
      if (descriptor.width * descriptor.height > 16000000) return false;
      codec =
          await descriptor.instantiateCodec(targetWidth: 16, targetHeight: 16);
      final frame = await codec.getNextFrame();
      frame.image.dispose();
      return true;
    } catch (_) {
      return false;
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  Future<Uint8List?> _fetch(http.Client client, String url) async {
    final response = await client.send(http.Request('GET', Uri.parse(url)));
    if (response.statusCode != 200 ||
        (response.contentLength ?? 0) > _maxBytes) {
      await response.stream.listen(null).cancel();
      return null;
    }
    final data = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      if (data.length + chunk.length > _maxBytes) return null;
      data.add(chunk);
    }
    return data.takeBytes();
  }

  Future<TrackCover?> _download(
      String key, List<String> urls, bool requireMedium) async {
    final client = createClient();
    try {
      for (final url in urls) {
        try {
          final bytes =
              await _fetch(client, url).timeout(const Duration(seconds: 6));
          if (bytes == null ||
              !await _valid(bytes, requireMedium: requireMedium)) {
            continue;
          }
          final cover = (bytes: bytes, url: url);
          if (_memory.length >= 48) _memory.remove(_memory.keys.first);
          _memory[key] = cover;
          return cover;
        } on TimeoutException {
          break;
        } on http.ClientException {
          break;
        } catch (_) {
          // Try the next size if the server returned an unusable image.
        }
      }
      return null;
    } finally {
      client.close();
    }
  }

  Future<TrackCover?> _resolve(String videoId, String? url,
      {bool offline = false}) async {
    final urls = candidates(videoId, url);
    if (urls.isEmpty) return null;
    // A shared album URL can fall back to different video stills.
    final key = '$videoId|${urls.first}';
    final hit = _memory.remove(key);
    if (hit != null) return _memory[key] = hit;
    if (offline) return null;
    return _pending.putIfAbsent(
        key,
        () => _download(key, urls, _videoId.hasMatch(videoId)).whenComplete(() {
              _pending.remove(key);
            }));
  }

  static Future<Uint8List?> _read(File file) async {
    try {
      if (!await file.exists() || await file.length() > _maxBytes) return null;
      final bytes = await file.readAsBytes();
      return await _valid(bytes) ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _write(File file, Uint8List bytes) async {
    await file.parent.create(recursive: true);
    final temp =
        File('${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
    try {
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(file.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  // Manual selections are private to this app, including for read-only music
  // files. A cue track's key includes its clip boundaries.
  Future<File> _selection(String key) async {
    final root = await supportDirectory();
    final id = sha256.convert(utf8.encode(key));
    return File(p.join(root.path, 'track_covers', '$id.cover'));
  }

  Future<Uint8List?> selection(String key) async {
    try {
      return await _read(await _selection(key));
    } catch (_) {
      return null;
    }
  }

  Future<void> saveSelection(String key, Uint8List bytes,
      {CachedStreamItem? cached}) async {
    await _write(await _selection(key), bytes);
    if (cached != null) await _saveCached(cached, bytes);
  }

  Future<void> _saveCached(CachedStreamItem item, Uint8List bytes) async {
    try {
      if (item.exists) await _write(item.artworkFile, bytes);
    } catch (e) {
      debugPrint('Unable to store cached cover: $e');
    }
  }

  /// Playback and downloads share the same lookup. Opening a legacy download
  /// online repairs its missing image for subsequent offline playback.
  Future<TrackCover?> loadStream(
    String videoId,
    String? thumbnail, {
    CachedStreamItem? cached,
    CachedStreamItem? previous,
    bool offline = false,
  }) async {
    if (cached != null) {
      final bytes = await _read(cached.artworkFile);
      if (bytes != null) return (bytes: bytes, url: cached.thumbnailUrl);
    }
    final selected = await selection(videoId);
    final promoted = previous != null && previous.filePath != cached?.filePath
        ? await _read(previous.artworkFile)
        : null;
    final local = selected ?? promoted;
    final cover = local == null
        ? await _resolve(videoId, thumbnail ?? cached?.thumbnailUrl,
            offline: offline)
        : (bytes: local, url: previous?.thumbnailUrl);
    if (cover != null && cached != null) await _saveCached(cached, cover.bytes);
    return cover;
  }

  Future<List<CoverMatch>> search(String query) async {
    if (!await LyricsService.instance.isInternetAvailable()) {
      throw const SocketException('Offline');
    }
    final yt = YTMusic();
    await yt.initialize().timeout(const Duration(seconds: 6));
    final songs =
        await yt.searchSongs(query).timeout(const Duration(seconds: 8));
    final seen = <String>{};
    final results = <Future<CoverMatch?>>[];
    for (final song in songs) {
      final thumbs = [...song.thumbnails]
        ..sort((a, b) => b.width.compareTo(a.width));
      final url = thumbs.firstOrNull?.url;
      final key = candidates(song.videoId, url).firstOrNull;
      if (key == null || !seen.add(key)) continue;
      results.add(_resolve(song.videoId, url).then((cover) => cover == null
          ? null
          : (title: song.name, artist: song.artist.name, bytes: cover.bytes)));
      if (results.length == 4) break;
    }
    return (await Future.wait(results)).whereType<CoverMatch>().toList();
  }
}
