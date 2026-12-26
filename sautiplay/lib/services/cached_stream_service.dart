import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../album_detail_screen.dart';
import '../database/preferences_store.dart';

import '../models/cached_stream_item.dart';
import '../streaming_service.dart';
import 'track_artwork_service.dart';

enum AlbumBatchState {
  idle,
  downloading,
  completed,
  failed,
  cancelled,
}

/// Represents the reactive progress state of an album batch download.
class AlbumDownloadProgress {
  final String albumKey;
  final String albumTitle;
  final String? albumArtist;
  final String? albumArtUrl;
  final int totalTracks;
  final int completedTracks;
  final int failedTracks;
  final String? currentTrackTitle;
  final AlbumBatchState state;
  final String? errorMessage;

  const AlbumDownloadProgress({
    required this.albumKey,
    required this.albumTitle,
    this.albumArtist,
    this.albumArtUrl,
    required this.totalTracks,
    this.completedTracks = 0,
    this.failedTracks = 0,
    this.currentTrackTitle,
    this.state = AlbumBatchState.downloading,
    this.errorMessage,
  });

  double get progress => totalTracks > 0 ? (completedTracks / totalTracks) : 0.0;
  bool get isRunning => state == AlbumBatchState.downloading;
  bool get isCompleted => state == AlbumBatchState.completed;
  bool get isFailed => state == AlbumBatchState.failed;
  bool get isCancelled => state == AlbumBatchState.cancelled;

  AlbumDownloadProgress copyWith({
    String? albumKey,
    String? albumTitle,
    String? albumArtist,
    String? albumArtUrl,
    int? totalTracks,
    int? completedTracks,
    int? failedTracks,
    String? currentTrackTitle,
    AlbumBatchState? state,
    String? errorMessage,
  }) {
    return AlbumDownloadProgress(
      albumKey: albumKey ?? this.albumKey,
      albumTitle: albumTitle ?? this.albumTitle,
      albumArtist: albumArtist ?? this.albumArtist,
      albumArtUrl: albumArtUrl ?? this.albumArtUrl,
      totalTracks: totalTracks ?? this.totalTracks,
      completedTracks: completedTracks ?? this.completedTracks,
      failedTracks: failedTracks ?? this.failedTracks,
      currentTrackTitle: currentTrackTitle ?? this.currentTrackTitle,
      state: state ?? this.state,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

/// Service managing offline cached online audio streams and their metadata.
class CachedStreamService {
  static final CachedStreamService instance = CachedStreamService._internal();

  CachedStreamService._internal();

  static const String _storageKey = 'sautiplay_cached_streams_metadata_v1';
  static const String _browserUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  HttpClient? _sharedHttpClient;

  HttpClient _getHttpClient() {
    return _sharedHttpClient ??= (HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..idleTimeout = const Duration(seconds: 30)
      ..maxConnectionsPerHost = 4
      ..autoUncompress = true);
  }

  final ValueNotifier<List<CachedStreamItem>> cachedStreamsNotifier =
      ValueNotifier<List<CachedStreamItem>>([]);

  final ValueNotifier<int> totalSizeBytesNotifier = ValueNotifier<int>(0);

  final Set<String> _activeDownloads = <String>{};

  final ValueNotifier<Set<String>> activeDownloadsNotifier =
      ValueNotifier<Set<String>>(<String>{});

  final Map<String, AlbumDownloadProgress> _albumDownloads = {};

  final ValueNotifier<Map<String, AlbumDownloadProgress>> albumDownloadsNotifier =
      ValueNotifier<Map<String, AlbumDownloadProgress>>({});

  final Set<String> _cancelledAlbumKeys = {};

  bool isDownloading(String videoId) => _activeDownloads.contains(videoId);

  AlbumDownloadProgress? getAlbumDownloadProgress(String albumKey) =>
      _albumDownloads[albumKey];

  bool isAlbumDownloading(String albumKey) =>
      _albumDownloads[albumKey]?.isRunning ?? false;

  void cancelAlbumDownload(String albumKey) {
    _cancelledAlbumKeys.add(albumKey);
    final current = _albumDownloads[albumKey];
    if (current != null) {
      _albumDownloads[albumKey] = current.copyWith(
        state: AlbumBatchState.cancelled,
        errorMessage: 'Download cancelled by user',
      );
      albumDownloadsNotifier.value = Map.unmodifiable(_albumDownloads);
    }
  }

  bool _isInitialized = false;

  static Directory? _persistentDownloadsDir;

  /// Permanent directory for explicit user downloads (e.g. from Now Playing screen).
  /// Stored in [getApplicationDocumentsDirectory] so it is immune to OS "Clear Cache".
  Directory get downloadsDirectory {
    if (_persistentDownloadsDir != null) {
      return _persistentDownloadsDir!;
    }
    final tempDir = Directory.systemTemp;
    return Directory(
        '${tempDir.path}${Platform.pathSeparator}sautiplay_downloads');
  }

  /// Volatile directory for transient stream buffer caching during playback.
  /// Stored in system temp directory so the OS can safely reclaim space if needed.
  Directory get streamCacheDirectory {
    final tempDir = Directory.systemTemp;
    String basePath;
    try {
      basePath = tempDir.resolveSymbolicLinksSync();
    } catch (_) {
      basePath = tempDir.path;
    }
    return Directory(
      '$basePath${Platform.pathSeparator}miniaudiodart_stream_cache',
    );
  }

  /// Default directory for general lookups.
  Directory get cacheDirectory => downloadsDirectory;

  /// Helper to check if a file for [videoId] exists in a specific directory.
  File? _findFileInDir(Directory dir, String videoId) {
    if (videoId.isEmpty || !dir.existsSync()) return null;
    for (final ext in ['webm', 'm4a', 'mp3', 'opus']) {
      final f = File('${dir.path}${Platform.pathSeparator}stream_$videoId.$ext');
      if (f.existsSync() && f.lengthSync() > 1024) {
        return f;
      }
    }
    return null;
  }

  /// Checks whether a given path points to an existing file in either the downloads
  /// or stream cache directory.
  bool _isCacheFile(String filePath) {
    if (filePath.isEmpty) return false;
    final lower = filePath.toLowerCase();
    if (!lower.contains('miniaudiodart_stream_cache') &&
        !lower.contains('sautiplay_downloads')) {
      return false;
    }
    return File(filePath).existsSync();
  }

  /// Searches first in permanent downloads, then in transient stream cache.
  File? findExistingCacheFile(String videoId) {
    if (videoId.isEmpty) return null;
    try {
      // 1. Check permanent user downloads directory first
      final downloadFile = _findFileInDir(downloadsDirectory, videoId);
      if (downloadFile != null) return downloadFile;

      // 2. Check transient stream cache directory second
      final streamFile = _findFileInDir(streamCacheDirectory, videoId);
      if (streamFile != null) return streamFile;
    } catch (_) {}
    return null;
  }

  /// Initializes the service, ensuring both downloads (documents) and stream cache
  /// directories are prepared, and refreshes the cache index.
  Future<void> init() async {
    if (_isInitialized) return;
    _isInitialized = true;
    try {
      final docsDir = await getApplicationDocumentsDirectory();
      _persistentDownloadsDir = Directory(
        p.join(docsDir.path, 'sautiplay_downloads'),
      );
      if (!_persistentDownloadsDir!.existsSync()) {
        await _persistentDownloadsDir!.create(recursive: true);
      }

      // Ensure transient stream cache dir exists
      if (!streamCacheDirectory.existsSync()) {
        await streamCacheDirectory.create(recursive: true);
      }
    } catch (e) {
      debugPrint('[CachedStreamService] Error initializing storage dirs: $e');
    }
    await refreshCache();
  }

  /// Looks up whether an audio stream is already downloaded or cached locally.
  CachedStreamItem? getCachedItem(String videoId) {
    if (videoId.isEmpty) return null;
    for (final item in cachedStreamsNotifier.value) {
      if (item.videoId == videoId) {
        if (File(item.filePath).existsSync()) return item;
        final inDocs =
            File(p.join(downloadsDirectory.path, p.basename(item.filePath)));
        if (inDocs.existsSync()) return item.copyWith(filePath: inDocs.path);
        final inTemp =
            File(p.join(streamCacheDirectory.path, p.basename(item.filePath)));
        if (inTemp.existsSync()) return item.copyWith(filePath: inTemp.path);
      }
    }
    // Also check physical disk in case metadata was not yet refreshed
    final physical = findExistingCacheFile(videoId);
    if (physical != null) {
      final isDownload =
          physical.path.toLowerCase().contains('sautiplay_downloads');
      return CachedStreamItem(
        videoId: videoId,
        title: 'Stream $videoId',
        artist: isDownload ? 'Offline Download' : 'Cached Stream',
        durationSeconds: 0,
        filePath: physical.path,
        fileSizeBytes: physical.lengthSync(),
        cachedAt: physical.lastModifiedSync(),
        isUserDownload: isDownload,
      );
    }
    return null;
  }

  /// Saves an online stream to disk.
  /// - If [isUserDownload] is `true` (e.g. user tapped Download on Now Playing),
  ///   it saves to the Documents directory ([downloadsDirectory]), making it permanent
  ///   and immune to OS cache clearing until the user deletes it.
  /// - If [isUserDownload] is `false` (passive playback streaming buffer),
  ///   it saves to the Temporary directory ([streamCacheDirectory]) so OS can clear it.
  Future<bool> cacheStreamInBackground({
    required String videoId,
    required String streamUrl,
    required String title,
    required String artist,
    String? thumbnailUrl,
    int? durationSeconds,
    bool isUserDownload = false,
    String? album,
    String? albumId,
    String? albumArtist,
    int? trackNumber,
  }) async {
    if (videoId.isEmpty) return false;
    if (_activeDownloads.contains(videoId)) return false;
    _activeDownloads.add(videoId);
    activeDownloadsNotifier.value = Set<String>.unmodifiable(_activeDownloads);

    try {
      final targetDir =
          isUserDownload ? downloadsDirectory : streamCacheDirectory;
      if (!targetDir.existsSync()) {
        targetDir.createSync(recursive: true);
      }

      // If valid file already exists in target directory, register and return immediately
      final existingInTarget = _findFileInDir(targetDir, videoId);
      if (existingInTarget != null) {
        await registerCachedStream(
          videoId: videoId,
          title: title,
          artist: artist,
          thumbnailUrl: thumbnailUrl,
          durationSeconds: durationSeconds,
          filePath: existingInTarget.path,
          streamUrl: streamUrl,
          fileSizeBytes: existingInTarget.lengthSync(),
          isUserDownload: isUserDownload,
          album: album,
          albumId: albumId,
          albumArtist: albumArtist,
          trackNumber: trackNumber,
        );
        return true;
      }

      // Also check the other directory if already downloaded or cached locally
      final otherDir =
          isUserDownload ? streamCacheDirectory : downloadsDirectory;
      final existingInOther = _findFileInDir(otherDir, videoId);
      if (existingInOther != null &&
          existingInOther.existsSync() &&
          existingInOther.lengthSync() > 1024) {
        File finalFile = existingInOther;
        if (isUserDownload) {
          final ext = p.extension(existingInOther.path);
          final destFile = File(
            '${targetDir.path}${Platform.pathSeparator}stream_$videoId$ext',
          );
          existingInOther.copySync(destFile.path);
          finalFile = destFile;
          debugPrint(
              '[CachedStreamService] Promoted stream cache to permanent download: $title');
        }
        await registerCachedStream(
          videoId: videoId,
          title: title,
          artist: artist,
          thumbnailUrl: thumbnailUrl,
          durationSeconds: durationSeconds,
          filePath: finalFile.path,
          streamUrl: streamUrl,
          fileSizeBytes: finalFile.lengthSync(),
          isUserDownload: isUserDownload ||
              finalFile.path.toLowerCase().contains('sautiplay_downloads'),
          album: album,
          albumId: albumId,
          albumArtist: albumArtist,
          trackNumber: trackNumber,
        );
        return true;
      }

      final tempFile = File(
        '${targetDir.path}${Platform.pathSeparator}stream_${videoId}_temp_${DateTime.now().millisecondsSinceEpoch}.tmp',
      );
      String? downloadedContainer;
      String? effectiveSavedUrl;

      final isYoutubeId = !videoId.contains('/') &&
          !videoId.contains(r'\') &&
          !videoId.startsWith('http');
      final lowerStreamUrl = streamUrl.toLowerCase();
      final isFallbackUrl = lowerStreamUrl.contains('savetube') ||
          lowerStreamUrl.contains('.mp3');

      // Step 1 (Default): Direct chunked download via youtube_explode_dart
      bool directAttemptedAndFailed = false;
      if (isYoutubeId &&
          !isFallbackUrl &&
          !StreamingService.isDirectCircuitOpen) {
        downloadedContainer = await StreamingService.downloadAudioStreamToFile(
          videoId: videoId,
          targetFile: tempFile,
        );
        if (downloadedContainer == null) {
          directAttemptedAndFailed = true;
          if (tempFile.existsSync()) {
            try {
              tempFile.deleteSync();
            } catch (_) {}
          }
        } else {
          effectiveSavedUrl = streamUrl;
        }
      }

      // Step 2: Try pre-resolved streamUrl (if provided) via pooled HttpClient
      String? failedPreResolvedUrl;
      if (downloadedContainer == null && streamUrl.isNotEmpty) {
        final dl = await _downloadViaHttpClient(streamUrl, tempFile);
        if (dl.ok) {
          downloadedContainer = _inferContainer(dl.container, null, streamUrl);
          effectiveSavedUrl = streamUrl;
        } else {
          failedPreResolvedUrl = streamUrl;
        }
      }

      // Step 3 (Guaranteed SaveTube Fallback): Resolve fresh fallback URL and download
      if (downloadedContainer == null && isYoutubeId) {
        if (failedPreResolvedUrl != null) {
          StreamingService.evictFromCache(videoId);
        }
        final detail = await StreamingService.resolveStreamDetailed(
          videoId,
          forceFallback:
              directAttemptedAndFailed || failedPreResolvedUrl != null,
          interactive: isUserDownload,
        );
        final fallbackUrl = detail?.url ?? '';
        if (fallbackUrl.isNotEmpty && fallbackUrl != failedPreResolvedUrl) {
          final dl = await _downloadViaHttpClient(fallbackUrl, tempFile);
          if (dl.ok) {
            downloadedContainer =
                _inferContainer(dl.container, detail?.container, fallbackUrl);
            effectiveSavedUrl = fallbackUrl;
          }
        }
      }

      if (downloadedContainer != null &&
          tempFile.existsSync() &&
          tempFile.lengthSync() > 1024) {
        final targetFile = File(
          '${targetDir.path}${Platform.pathSeparator}stream_$videoId.$downloadedContainer',
        );
        if (targetFile.existsSync()) {
          try {
            targetFile.deleteSync();
          } catch (_) {}
        }
        tempFile.renameSync(targetFile.path);

        await registerCachedStream(
          videoId: videoId,
          title: title,
          artist: artist,
          thumbnailUrl: thumbnailUrl,
          durationSeconds: durationSeconds,
          filePath: targetFile.path,
          streamUrl: effectiveSavedUrl ?? streamUrl,
          fileSizeBytes: targetFile.lengthSync(),
          isUserDownload: isUserDownload,
          album: album,
          albumId: albumId,
          albumArtist: albumArtist,
          trackNumber: trackNumber,
        );
        debugPrint(
            '[CachedStreamService] Successfully saved ${isUserDownload ? "permanent download" : "stream cache"}: $title (${formatBytes(targetFile.lengthSync())})');
        return true;
      }

      return false;
    } catch (e) {
      debugPrint('[CachedStreamService] Background cache error for $videoId: $e');
      return false;
    } finally {
      _activeDownloads.remove(videoId);
      activeDownloadsNotifier.value = Set<String>.unmodifiable(_activeDownloads);
    }
  }

  String _inferContainer(
    String? dlContainer,
    String? resolvedContainer,
    String url,
  ) {
    if (dlContainer != null && dlContainer.isNotEmpty) {
      return dlContainer;
    }
    if (resolvedContainer != null && resolvedContainer.isNotEmpty) {
      return resolvedContainer == 'mp4' ? 'm4a' : resolvedContainer;
    }
    final lower = url.toLowerCase();
    if (lower.contains('m4a') || lower.contains('mp4')) return 'm4a';
    if (lower.contains('mp3')) return 'mp3';
    return 'webm';
  }

  Future<({bool ok, String? container})> _downloadViaHttpClient(
    String url,
    File tempFile,
  ) async {
    if (tempFile.existsSync()) {
      try {
        tempFile.deleteSync();
      } catch (_) {}
    }
    try {
      final client = _getHttpClient();
      final req = await client
          .getUrl(Uri.parse(url))
          .timeout(const Duration(seconds: 20));
      final lowerUrl = url.toLowerCase();
      String userAgent = _browserUserAgent;
      if (lowerUrl.contains('googlevideo.com') ||
          lowerUrl.contains('youtube.com')) {
        if (lowerUrl.contains('c=visionos') ||
            lowerUrl.contains('/c/visionos/')) {
          userAgent =
              'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15';
        } else if (lowerUrl.contains('c=android_vr') ||
            lowerUrl.contains('c=android') ||
            lowerUrl.contains('/c/android')) {
          userAgent =
              'com.google.android.youtube/1.56.21 (Linux; U; Android 12; Quest 3) gzip';
        } else if (lowerUrl.contains('c=ios') || lowerUrl.contains('/c/ios/')) {
          userAgent =
              'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)';
        } else if (lowerUrl.contains('c=tvhtml5')) {
          userAgent =
              'Mozilla/5.0 (ChromiumStylePlatform) Cobalt/Version,gzip(gfe)';
          req.headers.set('Origin', 'https://www.youtube.com');
        }
      }
      req.headers.set(HttpHeaders.userAgentHeader, userAgent);
      req.headers.set(HttpHeaders.acceptHeader, '*/*');

      final res = await req.close().timeout(const Duration(seconds: 25));
      if (res.statusCode != 200 && res.statusCode != 206) {
        await res.drain<void>().timeout(const Duration(seconds: 5));
        return (ok: false, container: null);
      }

      final contentType =
          (res.headers.value(HttpHeaders.contentTypeHeader) ?? '').toLowerCase();
      if (contentType.contains('text/html') ||
          contentType.contains('application/json')) {
        await res.drain<void>().timeout(const Duration(seconds: 5));
        debugPrint(
            '[CachedStreamService] Rejected non-audio Content-Type ($contentType) from $url');
        return (ok: false, container: null);
      }

      String? inferredContainer;
      if (contentType.contains('audio/mpeg') ||
          contentType.contains('audio/mp3')) {
        inferredContainer = 'mp3';
      } else if (contentType.contains('audio/mp4') ||
          contentType.contains('audio/aac') ||
          contentType.contains('mp4')) {
        inferredContainer = 'm4a';
      } else if (contentType.contains('audio/webm') ||
          contentType.contains('audio/ogg') ||
          contentType.contains('webm')) {
        inferredContainer = 'webm';
      }

      final sink = tempFile.openWrite();
      await res.pipe(sink);
      await sink.flush();
      await sink.close();
      final valid = tempFile.existsSync() && tempFile.lengthSync() > 1024;
      return (ok: valid, container: inferredContainer);
    } catch (e) {
      debugPrint('[CachedStreamService] HttpClient download error: $e');
      return (ok: false, container: null);
    } finally {
      if (!tempFile.existsSync() || tempFile.lengthSync() <= 1024) {
        try {
          if (tempFile.existsSync()) tempFile.deleteSync();
        } catch (_) {}
      }
    }
  }

  /// Scans the cache folder and persisted records, pruning non-existent files.
  Future<List<CachedStreamItem>> refreshCache() async {
    try {
      final prefs = PreferencesStore.instance;
      final rawList = prefs.getStringList(_storageKey) ?? [];

      final loadedItems = <CachedStreamItem>[];
      final seenVideoIds = <String>{};
      final seenFileNames = <String>{};

      for (final raw in rawList) {
        try {
          final item = CachedStreamItem.fromJson(raw);
          // Resilient file resolution: if stored path moved or container changed,
          // check if it exists in downloadsDirectory or streamCacheDirectory by file name
          String resolvedPath = item.filePath;
          if (!File(resolvedPath).existsSync()) {
            final fileName = p.basename(item.filePath);
            final inDocs = File(p.join(downloadsDirectory.path, fileName));
            final inTemp = File(p.join(streamCacheDirectory.path, fileName));
            if (inDocs.existsSync()) {
              resolvedPath = inDocs.path;
            } else if (inTemp.existsSync()) {
              resolvedPath = inTemp.path;
            }
          }

          // Only files inside the dedicated cache/downloads folders that physically exist
          if (!_isCacheFile(resolvedPath)) continue;

          final isDownload = item.isUserDownload ||
              resolvedPath.toLowerCase().contains('sautiplay_downloads');

          final effectiveItem = (resolvedPath == item.filePath &&
                  isDownload == item.isUserDownload)
              ? item
              : CachedStreamItem(
                  videoId: item.videoId,
                  title: item.title,
                  artist: item.artist,
                  thumbnailUrl: item.thumbnailUrl,
                  durationSeconds: item.durationSeconds,
                  filePath: resolvedPath,
                  streamUrl: item.streamUrl,
                  fileSizeBytes: item.fileSizeBytes,
                  cachedAt: item.cachedAt,
                  isUserDownload: isDownload,
                  album: item.album,
                  albumId: item.albumId,
                  albumArtist: item.albumArtist,
                  trackNumber: item.trackNumber,
                );

          loadedItems.add(effectiveItem);
          seenVideoIds.add(effectiveItem.videoId);
          seenFileNames.add(p.basename(effectiveItem.filePath).toLowerCase());
        } catch (_) {}
      }

      // Also scan disk directories for any tracks
      for (final dir in [downloadsDirectory, streamCacheDirectory]) {
        if (dir.existsSync()) {
          final isDocsDir = dir.path == downloadsDirectory.path;
          final dirFiles = dir.listSync().whereType<File>();
          for (final file in dirFiles) {
            if (!file.path.endsWith('.tmp')) {
              final size = file.existsSync() ? file.lengthSync() : 0;
              if (size > 1024) {
                final fileName = p.basename(file.path);
                final fileNameLower = fileName.toLowerCase();
                final baseWithoutExt = p.basenameWithoutExtension(file.path);
                final cleanVideoId = baseWithoutExt.startsWith('stream_')
                    ? baseWithoutExt.substring(7)
                    : baseWithoutExt;

                if (!seenFileNames.contains(fileNameLower) &&
                    !seenVideoIds.contains(cleanVideoId)) {
                  loadedItems.add(CachedStreamItem(
                    videoId: cleanVideoId,
                    title: 'Stream $cleanVideoId',
                    artist: isDocsDir ? 'Offline Download' : 'Cached Stream',
                    thumbnailUrl: null,
                    durationSeconds: 0,
                    filePath: file.path,
                    streamUrl: null,
                    fileSizeBytes: size,
                    cachedAt: file.lastModifiedSync(),
                    isUserDownload: isDocsDir,
                  ));
                  seenVideoIds.add(cleanVideoId);
                  seenFileNames.add(fileNameLower);
                }
              }
            }
          }
        }
      }

      // Sort: permanent downloads first, then newest
      loadedItems.sort((a, b) {
        if (a.isUserDownload != b.isUserDownload) {
          return a.isUserDownload ? -1 : 1;
        }
        return b.cachedAt.compareTo(a.cachedAt);
      });

      cachedStreamsNotifier.value = List.unmodifiable(loadedItems);
      _updateTotalSize(loadedItems);
      await _persist(loadedItems);

      return loadedItems;
    } catch (e) {
      debugPrint('[CachedStreamService] Error refreshing cache: $e');
      return cachedStreamsNotifier.value;
    }
  }

  /// Registers or updates metadata for a cached audio stream file.
  Future<void> registerCachedStream({
    required String videoId,
    required String title,
    required String artist,
    String? thumbnailUrl,
    required String filePath,
    int? durationSeconds,
    String? streamUrl,
    int? fileSizeBytes,
    bool? isUserDownload,
    String? album,
    String? albumId,
    String? albumArtist,
    int? trackNumber,
  }) async {
    try {
      final file = File(filePath);
      if (!file.existsSync()) return;

      final actualSize = fileSizeBytes ?? file.lengthSync();
      if (actualSize <= 1024) return; // Skip zero or invalid files

      final fileName = p.basename(filePath).toLowerCase();
      final current = List<CachedStreamItem>.from(cachedStreamsNotifier.value);
      final previous =
          current.where((item) => item.videoId == videoId).firstOrNull;
      current.removeWhere((item) =>
          item.videoId == videoId ||
          item.filePath == filePath ||
          p.basename(item.filePath).toLowerCase() == fileName);

      final isDownload = isUserDownload ??
          filePath.toLowerCase().contains('sautiplay_downloads');

      final newItem = CachedStreamItem(
        videoId: videoId,
        title: title.isNotEmpty ? title : 'Stream $videoId',
        artist: artist.isNotEmpty ? artist : 'Online Stream',
        thumbnailUrl: thumbnailUrl == videoId || (thumbnailUrl?.isEmpty ?? true)
            ? previous?.thumbnailUrl
            : thumbnailUrl,
        durationSeconds: durationSeconds ?? previous?.durationSeconds ?? 0,
        filePath: filePath,
        streamUrl: streamUrl,
        fileSizeBytes: actualSize,
        cachedAt: DateTime.now(),
        isUserDownload: isDownload,
        album: album ?? previous?.album,
        albumId: albumId ?? previous?.albumId,
        albumArtist: albumArtist ?? previous?.albumArtist,
        trackNumber: trackNumber ?? previous?.trackNumber,
      );

      current.insert(0, newItem);

      cachedStreamsNotifier.value = List.unmodifiable(current);
      _updateTotalSize(current);
      await _persist(current);

      await loadArtwork(newItem, previous: previous);
    } catch (e) {
      debugPrint('[CachedStreamService] Error registering cached stream: $e');
    }
  }

  /// Keep the working URL in the index when playback repairs a legacy download.
  Future<TrackCover?> loadArtwork(CachedStreamItem item, {
    String? thumbnailUrl,
    CachedStreamItem? previous,
  }) async {
    final hadFile = item.artworkFile.existsSync();
    final cover = await TrackArtworkService.instance.loadStream(
      item.videoId,
      thumbnailUrl ?? item.thumbnailUrl,
      cached: item,
      previous: previous,
    );
    if (cover == null || (hadFile && cover.url == item.thumbnailUrl)) {
      return cover;
    }
    // A removal or a new registration may have occurred during the download.
    final latest = List<CachedStreamItem>.of(cachedStreamsNotifier.value);
    final index = latest.indexOf(item);
    if (index >= 0) {
      latest[index] = item.copyWith(thumbnailUrl: cover.url);
      cachedStreamsNotifier.value = List.unmodifiable(latest);
      if (cover.url != item.thumbnailUrl) await _persist(latest);
    }
    return cover;
  }

  /// Downloads all tracks in an album sequentially and stores full album metadata.
  /// Skips tracks already present in offline cache, manages bandwidth gracefully,
  /// handles network disconnection with clear status updates, and supports cancellation.
  Future<bool> downloadAlbum({
    required String albumTitle,
    String? albumId,
    String? albumArtist,
    String? albumArtUrl,
    required List<TrackInfo> tracks,
  }) async {
    if (tracks.isEmpty) return false;
    final albumKey = (albumId != null && albumId.isNotEmpty)
        ? albumId
        : albumTitle.trim().toLowerCase();

    if (isAlbumDownloading(albumKey)) return false;
    _cancelledAlbumKeys.remove(albumKey);

    // Initial scan: count tracks already cached
    int completedCount = 0;
    final remainingTracks = <TrackInfo>[];
    for (final track in tracks) {
      if (getCachedItem(track.videoId) != null) {
        completedCount++;
      } else {
        remainingTracks.add(track);
      }
    }

    if (remainingTracks.isEmpty) {
      final prog = AlbumDownloadProgress(
        albumKey: albumKey,
        albumTitle: albumTitle,
        albumArtist: albumArtist,
        albumArtUrl: albumArtUrl,
        totalTracks: tracks.length,
        completedTracks: tracks.length,
        failedTracks: 0,
        state: AlbumBatchState.completed,
      );
      _albumDownloads[albumKey] = prog;
      albumDownloadsNotifier.value = Map.unmodifiable(_albumDownloads);
      return true;
    }

    var prog = AlbumDownloadProgress(
      albumKey: albumKey,
      albumTitle: albumTitle,
      albumArtist: albumArtist,
      albumArtUrl: albumArtUrl,
      totalTracks: tracks.length,
      completedTracks: completedCount,
      failedTracks: 0,
      state: AlbumBatchState.downloading,
      currentTrackTitle: remainingTracks.first.title,
    );
    _albumDownloads[albumKey] = prog;
    albumDownloadsNotifier.value = Map.unmodifiable(_albumDownloads);

    int failedCount = 0;
    int consecutiveNetworkErrors = 0;

    for (int i = 0; i < remainingTracks.length; i++) {
      if (_cancelledAlbumKeys.contains(albumKey)) {
        prog = prog.copyWith(
          state: AlbumBatchState.cancelled,
          errorMessage: 'Download cancelled by user',
        );
        _albumDownloads[albumKey] = prog;
        albumDownloadsNotifier.value = Map.unmodifiable(_albumDownloads);
        _cancelledAlbumKeys.remove(albumKey);
        return false;
      }

      final track = remainingTracks[i];
      prog = prog.copyWith(
        currentTrackTitle: track.title,
        completedTracks: completedCount,
        failedTracks: failedCount,
        state: AlbumBatchState.downloading,
      );
      _albumDownloads[albumKey] = prog;
      albumDownloadsNotifier.value = Map.unmodifiable(_albumDownloads);

      final trackNum = track.trackNumber ?? (tracks.indexOf(track) + 1);

      bool success = false;
      try {
        success = await cacheStreamInBackground(
          videoId: track.videoId,
          streamUrl: '',
          title: track.title,
          artist: track.artist,
          thumbnailUrl: track.thumbnailUrl ?? albumArtUrl,
          durationSeconds: track.durationSeconds,
          isUserDownload: true,
          album: albumTitle,
          albumId: albumId,
          albumArtist: albumArtist,
          trackNumber: trackNum,
        );

        if (success) {
          completedCount++;
          consecutiveNetworkErrors = 0;
        } else {
          failedCount++;
          consecutiveNetworkErrors++;
        }
      } catch (e) {
        failedCount++;
        consecutiveNetworkErrors++;
        debugPrint('[CachedStreamService] Error caching track ${track.title} in album $albumTitle: $e');
      }

      if (consecutiveNetworkErrors >= 3) {
        prog = prog.copyWith(
          completedTracks: completedCount,
          failedTracks: failedCount,
          state: AlbumBatchState.failed,
          errorMessage: 'Network connection lost. Tap to resume download.',
        );
        _albumDownloads[albumKey] = prog;
        albumDownloadsNotifier.value = Map.unmodifiable(_albumDownloads);
        return false;
      }

      prog = prog.copyWith(
        completedTracks: completedCount,
        failedTracks: failedCount,
      );
      _albumDownloads[albumKey] = prog;
      albumDownloadsNotifier.value = Map.unmodifiable(_albumDownloads);
    }

    final isAllDone = completedCount >= tracks.length;
    prog = prog.copyWith(
      completedTracks: completedCount,
      failedTracks: failedCount,
      currentTrackTitle: null,
      state: isAllDone
          ? AlbumBatchState.completed
          : (failedCount > 0 ? AlbumBatchState.failed : AlbumBatchState.completed),
      errorMessage: isAllDone
          ? null
          : (failedCount > 0 ? '$failedCount tracks could not be downloaded.' : null),
    );
    _albumDownloads[albumKey] = prog;
    albumDownloadsNotifier.value = Map.unmodifiable(_albumDownloads);

    return isAllDone;
  }

  /// Retrieves all cached tracks belonging to an album, ordered by track number.
  List<CachedStreamItem> getTracksForAlbum(String albumTitle, {String? albumId}) {
    final cleanTitle = albumTitle.trim().toLowerCase();
    final items = cachedStreamsNotifier.value.where((item) {
      if (albumId != null && albumId.isNotEmpty && item.albumId == albumId) {
        return true;
      }
      return (item.album != null && item.album!.trim().toLowerCase() == cleanTitle);
    }).toList();

    items.sort((a, b) {
      if (a.trackNumber != null && b.trackNumber != null) {
        return a.trackNumber!.compareTo(b.trackNumber!);
      }
      return a.cachedAt.compareTo(b.cachedAt);
    });
    return items;
  }

  /// Checks if all tracks of an album are saved offline.
  bool isAlbumFullyCached(String albumTitle, {String? albumId, int? totalTracks}) {
    final tracks = getTracksForAlbum(albumTitle, albumId: albumId);
    if (tracks.isEmpty) return false;
    if (totalTracks != null && totalTracks > 0) {
      return tracks.length >= totalTracks;
    }
    return true;
  }

  /// Gets the count of currently cached tracks for an album.
  int getAlbumCachedCount(String albumTitle, {String? albumId}) {
    return getTracksForAlbum(albumTitle, albumId: albumId).length;
  }

  /// Removes all cached files and metadata for an entire album.
  Future<void> removeAlbumFromCache(String albumTitle, {String? albumId}) async {
    final tracks = getTracksForAlbum(albumTitle, albumId: albumId);
    for (final track in tracks) {
      await removeCachedStream(track.filePath);
    }
    final albumKey = (albumId != null && albumId.isNotEmpty)
        ? albumId
        : albumTitle.trim().toLowerCase();
    _albumDownloads.remove(albumKey);
    albumDownloadsNotifier.value = Map.unmodifiable(_albumDownloads);
  }

  /// Deletes a cached stream file from disk and removes its metadata.
  Future<void> removeCachedStream(String filePath) async {
    try {
      final file = File(filePath);
      if (file.existsSync()) {
        try {
          file.deleteSync();
        } catch (e) {
          debugPrint('[CachedStreamService] Error deleting file $filePath: $e');
        }
      }

      final fileName = p.basename(filePath).toLowerCase();
      for (final item in cachedStreamsNotifier.value) {
        if (item.filePath == filePath && item.artworkFile.existsSync()) {
          try {
            item.artworkFile.deleteSync();
          } on FileSystemException catch (e) {
            debugPrint('[CachedStreamService] Unable to delete cover: $e');
          }
        }
      }
      final current = List<CachedStreamItem>.from(cachedStreamsNotifier.value)
        ..removeWhere((item) =>
            item.filePath == filePath ||
            p.basename(item.filePath).toLowerCase() == fileName);

      cachedStreamsNotifier.value = List.unmodifiable(current);
      _updateTotalSize(current);
      await _persist(current);
    } catch (e) {
      debugPrint('[CachedStreamService] Error removing cached stream: $e');
    }
  }

  /// Clears stream cache files.
  /// If [clearUserDownloads] is false (default), only the volatile stream cache is deleted,
  /// preserving all user downloaded offline songs.
  Future<void> clearAllCache({bool clearUserDownloads = false}) async {
    try {
      if (streamCacheDirectory.existsSync()) {
        final entities = streamCacheDirectory.listSync();
        for (final entity in entities) {
          try {
            entity.deleteSync(recursive: true);
          } catch (_) {}
        }
      }

      if (clearUserDownloads && downloadsDirectory.existsSync()) {
        final entities = downloadsDirectory.listSync();
        for (final entity in entities) {
          try {
            entity.deleteSync(recursive: true);
          } catch (_) {}
        }
      }

      await refreshCache();
    } catch (e) {
      debugPrint('[CachedStreamService] Error clearing all cache: $e');
    }
  }

  void _updateTotalSize(List<CachedStreamItem> items) {
    int total = 0;
    for (final item in items) {
      total += item.fileSizeBytes;
    }
    totalSizeBytesNotifier.value = total;
  }

  Future<void> _persist(List<CachedStreamItem> items) async {
    try {
      final prefs = PreferencesStore.instance;
      final stringList = items.map((e) => e.toJson()).toList();
      await prefs.setStringList(_storageKey, stringList);
    } catch (e) {
      debugPrint('[CachedStreamService] Error saving metadata: $e');
    }
  }

  /// Helper to format a byte count nicely into MB/KB string.
  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
