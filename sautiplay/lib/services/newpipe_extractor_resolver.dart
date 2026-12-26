import 'dart:async';

import 'package:flutter/services.dart';

import 'stream_cancel_token.dart';
import 'stream_resolver_worker.dart';
import 'stream_selection.dart';

const String kNewPipeExtractorChannel =
    'com.wambugu.sautiflow/newpipe_extractor';

/// Builds the canonical watch/media URL expected by NewPipe Extractor.
///
/// Full HTTP/HTTPS URLs (YouTube, SoundCloud, Bandcamp, PeerTube,
/// media.ccc.de, etc.) are passed through untouched; bare YouTube video IDs
/// expand to the canonical `youtube.com/watch?v=` URL.
String newPipeTargetUrl(String videoIdOrUrl) {
  final value = videoIdOrUrl.trim();
  if (value.startsWith('http://') || value.startsWith('https://')) {
    return value;
  }
  return 'https://www.youtube.com/watch?v=${Uri.encodeQueryComponent(value)}';
}

/// Typed representation of an audio stream returned by native NewPipeExtractor.
class NewPipeAudioStream {
  final String id;
  final String url;
  final bool isUrl;
  final String? deliveryMethod;
  final String? format;
  final String? mimeType;
  final int averageBitrate;
  final int bitrate;
  final String? codec;
  final int itag;
  final String? quality;
  final String? audioTrackId;
  final String? audioLocale;

  const NewPipeAudioStream({
    this.id = '',
    required this.url,
    this.isUrl = true,
    this.deliveryMethod,
    this.format,
    this.mimeType,
    this.averageBitrate = 0,
    this.bitrate = 0,
    this.codec,
    this.itag = -1,
    this.quality,
    this.audioTrackId,
    this.audioLocale,
  });

  factory NewPipeAudioStream.fromMap(Map<Object?, Object?> map) {
    return NewPipeAudioStream(
      id: (map['id'] ?? '').toString(),
      url: (map['url'] as String?) ?? '',
      isUrl: map['isUrl'] as bool? ?? true,
      deliveryMethod: map['deliveryMethod'] as String?,
      format: map['format'] as String?,
      mimeType: map['mimeType'] as String?,
      averageBitrate: (map['averageBitrate'] as num?)?.toInt() ?? 0,
      bitrate: (map['bitrate'] as num?)?.toInt() ?? 0,
      codec: map['codec'] as String?,
      itag: (map['itag'] as num?)?.toInt() ?? -1,
      quality: map['quality'] as String?,
      audioTrackId: map['audioTrackId'] as String?,
      audioLocale: map['audioLocale'] as String?,
    );
  }
}

/// Typed representation of stream metadata returned by native NewPipeExtractor.
class NewPipeStreamInfo {
  final String id;
  final String name;
  final String originalUrl;
  final String url;
  final int serviceId;
  final String serviceName;
  final String uploaderName;
  final int durationSeconds;
  final String? hlsUrl;
  final String? dashMpdUrl;
  final List<NewPipeAudioStream> audioStreams;

  const NewPipeStreamInfo({
    this.id = '',
    this.name = '',
    this.originalUrl = '',
    this.url = '',
    this.serviceId = 0,
    this.serviceName = '',
    this.uploaderName = '',
    this.durationSeconds = -1,
    this.hlsUrl,
    this.dashMpdUrl,
    this.audioStreams = const [],
  });

  factory NewPipeStreamInfo.fromMap(Map<Object?, Object?> map) {
    final rawStreams = map['audioStreams'] as List<Object?>? ?? const [];
    final parsedStreams = <NewPipeAudioStream>[];
    for (final item in rawStreams) {
      if (item is Map<Object?, Object?>) {
        parsedStreams.add(NewPipeAudioStream.fromMap(item));
      }
    }
    return NewPipeStreamInfo(
      id: (map['id'] ?? '').toString(),
      name: (map['name'] as String?) ?? '',
      originalUrl: (map['originalUrl'] as String?) ?? '',
      url: (map['url'] as String?) ?? '',
      serviceId: (map['serviceId'] as num?)?.toInt() ?? 0,
      serviceName: (map['serviceName'] as String?) ?? '',
      uploaderName: (map['uploaderName'] as String?) ?? '',
      durationSeconds: (map['duration'] as num?)?.toInt() ?? -1,
      hlsUrl: map['hlsUrl'] as String?,
      dashMpdUrl: map['dashMpdUrl'] as String?,
      audioStreams: parsedStreams,
    );
  }
}

/// NewPipeExtractor reports bitrates in kbps for most extractors, though some
/// services report bps; normalize defensively for quality selection.
double normalizeNewPipeBitrateKbps(NewPipeAudioStream stream) {
  final average = stream.averageBitrate;
  if (average > 0) {
    return average > 1000 ? average / 1000.0 : average.toDouble();
  }
  final fallback = stream.bitrate;
  if (fallback > 0) {
    return fallback > 1000 ? fallback / 1000.0 : fallback.toDouble();
  }
  return 0;
}

bool _isMp4OrAac(NewPipeAudioStream stream) {
  final format = (stream.format ?? '').trim().toLowerCase();
  final mime = (stream.mimeType ?? '').trim().toLowerCase();
  final codec = (stream.codec ?? '').trim().toLowerCase();
  final mp4Format = format.contains('mp4') ||
      format.contains('m4a') ||
      format.contains('mpeg-4') ||
      format.contains('mpeg_4') ||
      format.contains('mpeg4') ||
      format.contains('aac') ||
      mime.contains('mp4');
  return mp4Format || codec.contains('mp4a') || codec.contains('aac');
}

/// Maps NewPipe's media format names onto the container vocabulary used by
/// SautiPlay's `StreamResolutionResult` and `CachedStreamService`.
String normalizeNewPipeContainer(NewPipeAudioStream stream) {
  final format = (stream.format ?? '').trim().toLowerCase();
  final mime = (stream.mimeType ?? '').trim().toLowerCase();
  final codec = (stream.codec ?? '').trim().toLowerCase();
  if (format.contains('mp3') || mime.contains('mpeg')) return 'mp3';
  if (format.contains('flac') || mime.contains('flac')) return 'flac';
  if (format.contains('mp4') ||
      format.contains('m4a') ||
      format.contains('mpeg-4') ||
      format.contains('mpeg_4') ||
      format.contains('mpeg4') ||
      format.contains('aac') ||
      mime.contains('mp4') ||
      codec.contains('mp4a') ||
      codec.contains('aac')) {
    return 'mp4';
  }
  if (format.contains('webm') ||
      format.contains('webma') ||
      format.contains('opus') ||
      mime.contains('webm') ||
      codec.contains('opus') ||
      codec.contains('vorbis')) {
    return 'webm';
  }
  if (format.contains('ogg') || mime.contains('ogg')) return 'ogg';
  if (format.isEmpty) return 'webm';
  return format;
}

String _normalizeNewPipeCodec(NewPipeAudioStream stream, String container) {
  final codec = (stream.codec ?? '').trim();
  if (codec.isNotEmpty) return codec;
  switch (container) {
    case 'mp4':
      return 'aac';
    case 'mp3':
      return 'mp3';
    case 'flac':
      return 'flac';
    default:
      return 'opus';
  }
}

bool _isPlayableDirectStream(NewPipeAudioStream stream) {
  if (!stream.isUrl) return false;
  final delivery = (stream.deliveryMethod ?? '').trim().toUpperCase();
  if (delivery == 'DASH' || delivery == 'TORRENT') {
    return false;
  }
  final uri = Uri.tryParse(stream.url.trim());
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}

/// Selects the best directly playable NewPipe audio stream for the requested
/// quality preset.
NewPipeAudioStream? selectNewPipeAudioStream(
  List<NewPipeAudioStream> streams, {
  AudioQualityPreset quality = AudioQualityPreset.audiophile,
  bool preferAac = false,
}) {
  final playable = <NewPipeAudioStream>[];
  final candidates = <StreamCandidate>[];
  for (final stream in streams) {
    if (!_isPlayableDirectStream(stream)) continue;
    playable.add(stream);
    candidates.add(
      StreamCandidate(
        index: playable.length - 1,
        bitrateKbps: normalizeNewPipeBitrateKbps(stream),
        isMp4OrAac: _isMp4OrAac(stream),
      ),
    );
  }
  if (candidates.isEmpty) return null;
  final chosenIndex = AudioStreamSelector.selectCandidateIndex(
    candidates,
    quality: quality,
    preferAac: preferAac,
  );
  return playable[chosenIndex];
}

/// Pure mapping from a [NewPipeStreamInfo] payload to [WorkerDirectResponse].
WorkerDirectResponse mapNewPipeStreamInfo(
  NewPipeStreamInfo info, {
  required String videoId,
  required AudioQualityPreset quality,
  required bool preferAac,
}) {
  final selected = selectNewPipeAudioStream(
    info.audioStreams,
    quality: quality,
    preferAac: preferAac,
  );
  if (selected == null) {
    return const WorkerDirectResponse(
      ok: false,
      errorType: 'NoAudioStreamsException',
      errorMessage: 'No playable audio-only streams were extracted.',
    );
  }

  final container = normalizeNewPipeContainer(selected);
  return WorkerDirectResponse(
    ok: true,
    url: selected.url.trim(),
    bitrateKbps: normalizeNewPipeBitrateKbps(selected),
    container: container,
    audioCodec: _normalizeNewPipeCodec(selected, container),
    itag: selected.itag > 0 ? selected.itag : null,
  );
}

/// Maps Android MethodChannel error codes from `NewPipeExtractorBridge` onto
/// canonical exception type names recognized by `classifyDirectFailure`.
String mapNewPipePlatformErrorType(String code) {
  switch (code) {
    case 're_captcha':
      return 'ReCaptchaException';
    case 'network':
      return 'NetworkException';
    case 'content_not_available':
      return 'ContentNotAvailableException';
    case 'not_found':
      return 'NotFoundException';
    case 'invalid_argument':
      return 'InvalidArgumentException';
    case 'extraction':
    default:
      return 'ExtractionException';
  }
}

/// Direct Android bridge client to `TeamNewPipe/NewPipeExtractor`.
///
/// Extraction runs on a bounded daemon thread pool in Kotlin (`NewPipeExtractorBridge`)
/// and returns results over [MethodChannel] on the root isolate. Callers observe
/// [StreamCancelToken] before and after the await and discard late results
/// without mutating circuit breakers.
class NewPipeExtractorResolver {
  NewPipeExtractorResolver({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(kNewPipeExtractorChannel);

  final MethodChannel _channel;
  bool _initialized = false;
  Future<void>? _initInFlight;

  Future<void> _ensureInitialized({String? language, String? country}) {
    if (_initialized) return Future<void>.value();
    return _initInFlight ??= () async {
      try {
        await _channel.invokeMethod<bool>('init', {
          'language': ?language,
          'country': ?country,
        });
        _initialized = true;
      } finally {
        _initInFlight = null;
      }
    }();
  }

  /// Eagerly initializes native NewPipeExtractor; safe to call repeatedly.
  Future<void> warmUp() async {
    try {
      await _ensureInitialized();
    } catch (_) {
      // Initialization failures surface on the first real resolution attempt.
    }
  }

  /// Returns all streaming services bundled in NewPipeExtractor on Android.
  Future<List<Map<String, Object?>>> getSupportedServices() async {
    await _ensureInitialized();
    final raw = await _channel.invokeMethod<List<Object?>>('getSupportedServices');
    if (raw == null) return const [];
    return [
      for (final item in raw)
        if (item is Map<Object?, Object?>)
          {
            'id': (item['id'] as num?)?.toInt(),
            'name': item['name'] as String?,
          },
    ];
  }

  /// Fetches full extracted stream info for a YouTube video ID or supported URL
  /// (YouTube, SoundCloud, Bandcamp, PeerTube, media.ccc.de).
  Future<NewPipeStreamInfo> getStreamInfo(
    String videoIdOrUrl, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    await _ensureInitialized().timeout(timeout);
    final raw = await _channel
        .invokeMethod<Map<Object?, Object?>>('getStreamInfo', {
          'url': newPipeTargetUrl(videoIdOrUrl),
        })
        .timeout(timeout);
    if (raw == null) {
      throw PlatformException(
        code: 'extraction',
        message: 'NewPipe returned empty stream info.',
      );
    }
    return NewPipeStreamInfo.fromMap(raw);
  }

  Future<WorkerDirectResponse> resolve({
    required String videoId,
    required AudioQualityPreset quality,
    required bool preferAac,
    required Duration timeout,
    StreamCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) {
      return _cancelled();
    }

    try {
      final info = await getStreamInfo(videoId, timeout: timeout);
      if (cancelToken?.isCancelled == true) {
        return _cancelled();
      }
      return mapNewPipeStreamInfo(
        info,
        videoId: videoId,
        quality: quality,
        preferAac: preferAac,
      );
    } on TimeoutException catch (e) {
      return _failure('ExtractorTimeoutException', 'NewPipe timed out: $e');
    } on MissingPluginException catch (e) {
      return _failure(
        'MissingPluginException',
        e.message ?? 'NewPipe channel unavailable on this platform.',
      );
    } on PlatformException catch (e) {
      return _failure(
        mapNewPipePlatformErrorType(e.code),
        e.message ?? e.code,
      );
    } catch (e) {
      return _failure(e.runtimeType.toString(), e.toString());
    }
  }

  static WorkerDirectResponse _cancelled() {
    return const WorkerDirectResponse(
      ok: false,
      errorType: 'Cancelled',
      errorMessage: 'Request cancelled',
    );
  }

  static WorkerDirectResponse _failure(String type, String message) {
    return WorkerDirectResponse(
      ok: false,
      errorType: type,
      errorMessage: message,
    );
  }
}
