import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'services/app_state_service.dart';
import 'services/direct_failure.dart';
import 'services/stream_cancel_token.dart';
import 'services/stream_resolver_worker.dart';
import 'services/stream_selection.dart';
import 'services/newpipe_extractor_resolver.dart';

export 'services/direct_failure.dart'
    show DirectFailureKind, classifyDirectFailure, isIpWideBlock;
export 'services/stream_cancel_token.dart' show StreamCancelToken;
export 'services/stream_resolver_worker.dart'
    show WorkerDirectResponse, WorkerSaveTubeResponse;
export 'services/stream_selection.dart'
    show AudioQualityPreset, AudioStreamSelector, StreamCandidate;

/// Adaptive circuit-breaker state for direct YouTube extraction.
enum CircuitState {
  closed,
  open,
  halfOpen,
}

/// On-device direct extraction engines, in resolution order.
enum DirectProvider {
  /// Primary engine: `youtube_explode_dart` in the resolver isolate.
  youtubeExplode('direct', 'youtube_explode'),

  /// Android fallback engine: direct NewPipeExtractor via MethodChannel.
  newpipe('newpipe', 'newpipe');

  /// Value recorded on [StreamResolutionResult.sourceProvider].
  final String sourceProvider;

  /// Human-readable label used in diagnostics and logs.
  final String label;

  const DirectProvider(this.sourceProvider, this.label);
}

/// Parses the `&expire=<unix_seconds>` query parameter from a direct `googlevideo.com`
/// URL and subtracts a 10-minute safety buffer, falling back to +5.5 hours.
DateTime computeDirectExpiry(String url, {DateTime? now}) {
  final baseline = now ?? DateTime.now();
  final defaultExpiry = baseline.add(const Duration(hours: 5, minutes: 30));
  final uri = Uri.tryParse(url);
  final expireRaw = uri?.queryParameters['expire'];
  if (expireRaw == null || expireRaw.isEmpty) {
    return defaultExpiry;
  }
  final expireSeconds = int.tryParse(expireRaw);
  if (expireSeconds == null || expireSeconds <= 0) {
    return defaultExpiry;
  }

  final expireTime =
      DateTime.fromMillisecondsSinceEpoch(expireSeconds * 1000, isUtc: true)
          .toLocal();
  final buffered = expireTime.subtract(const Duration(minutes: 10));
  final minExpiry = baseline.add(const Duration(minutes: 5));
  if (buffered.isBefore(minExpiry)) {
    return expireTime.isAfter(baseline) ? minExpiry : defaultExpiry;
  }
  if (buffered.isAfter(defaultExpiry)) {
    return defaultExpiry;
  }
  return buffered;
}

/// Parses a SaveTube JSON response payload into a [StreamResolutionResult].
StreamResolutionResult? parseSaveTubeResponse(
  String body,
  String videoId, {
  DateTime? now,
}) {
  if (body.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return null;
    if (decoded['status'] != true) return null;

    final result = decoded['result'];
    if (result is! Map<String, dynamic>) return null;

    final downloadUrl = (result['download_url'] as String?)?.trim();
    if (downloadUrl == null || downloadUrl.isEmpty) return null;

    final parsedUri = Uri.tryParse(downloadUrl);
    if (parsedUri == null ||
        (parsedUri.scheme != 'http' && parsedUri.scheme != 'https') ||
        parsedUri.host.isEmpty) {
      return null;
    }

    final rawFormat = (result['format'] as String?)?.trim().toLowerCase();
    final format = (rawFormat != null && rawFormat.isNotEmpty) ? rawFormat : 'mp3';
    final durationSeconds = (result['duration'] as num?)?.toInt();
    final isRemoteCached = result['cached'] == true;

    double bitrateKbps = 128.0;
    final bitrateMatch = RegExp(r'-(\d{2,3})-').firstMatch(downloadUrl);
    if (bitrateMatch != null) {
      final parsedBitrate = double.tryParse(bitrateMatch.group(1)!);
      if (parsedBitrate != null) {
        bitrateKbps = parsedBitrate.clamp(32.0, 320.0);
      }
    }

    final resolvedAt = now ?? DateTime.now();
    return StreamResolutionResult(
      videoId: videoId,
      url: downloadUrl,
      bitrateKbps: bitrateKbps,
      container: format,
      audioCodec: format,
      fromCache: false,
      isFallback: true,
      durationSeconds: durationSeconds,
      isRemoteCached: isRemoteCached,
      sourceProvider: 'savetube',
      resolvedAt: resolvedAt,
      expiresAt: resolvedAt.add(const Duration(minutes: 25)),
    );
  } catch (_) {
    return null;
  }
}

/// Adaptive circuit breaker for direct YouTube extraction.
///
/// Opens immediately on bot-check / 403 / 429 blocks or after repeated transient
/// network failures, bypassing doomed direct extraction attempts until cooldown
/// expires, then tests recovery with a single half-open probe.
class DirectExtractorCircuitBreaker {
  final DateTime Function() _now;

  CircuitState _state = CircuitState.closed;
  DateTime? _openUntil;
  int _backoffLevel = 0;
  int _consecutiveTransient = 0;
  DateTime? _transientWindowStart;

  DirectExtractorCircuitBreaker({DateTime Function()? now})
      : _now = now ?? DateTime.now;

  CircuitState get state {
    if (_state == CircuitState.open &&
        _openUntil != null &&
        !_now().isBefore(_openUntil!)) {
      _state = CircuitState.halfOpen;
    }
    return _state;
  }

  bool get isOpen => state == CircuitState.open;

  DateTime? get openUntil => _openUntil;

  void recordSuccess() {
    _state = CircuitState.closed;
    _openUntil = null;
    _backoffLevel = 0;
    _consecutiveTransient = 0;
    _transientWindowStart = null;
  }

  void recordFailure(DirectFailureKind kind) {
    final current = _now();
    final currentState = state;

    switch (kind) {
      case DirectFailureKind.hardBlock:
        final minutes = math.min(45, 15 * (1 << _backoffLevel));
        _backoffLevel = math.min(2, _backoffLevel + 1);
        _state = CircuitState.open;
        _openUntil = current.add(Duration(minutes: minutes));
        _consecutiveTransient = 0;
        _transientWindowStart = null;
        break;

      case DirectFailureKind.transient:
        if (currentState == CircuitState.halfOpen) {
          final minutes = math.min(30, 10 * (1 << _backoffLevel));
          _backoffLevel = math.min(2, _backoffLevel + 1);
          _state = CircuitState.open;
          _openUntil = current.add(Duration(minutes: minutes));
          _consecutiveTransient = 0;
          _transientWindowStart = null;
          return;
        }

        if (_transientWindowStart == null ||
            current.difference(_transientWindowStart!) >
                const Duration(seconds: 60)) {
          _transientWindowStart = current;
          _consecutiveTransient = 1;
        } else {
          _consecutiveTransient++;
        }

        if (_consecutiveTransient >= 2) {
          final minutes = math.min(30, 10 * (1 << _backoffLevel));
          _backoffLevel = math.min(2, _backoffLevel + 1);
          _state = CircuitState.open;
          _openUntil = current.add(Duration(minutes: minutes));
          _consecutiveTransient = 0;
          _transientWindowStart = null;
        }
        break;

      case DirectFailureKind.unavailable:
        if (currentState == CircuitState.halfOpen) {
          final minutes = math.min(30, 10 * (1 << _backoffLevel));
          _backoffLevel = math.min(2, _backoffLevel + 1);
          _state = CircuitState.open;
          _openUntil = current.add(Duration(minutes: minutes));
        }
        break;
    }
  }

  void reset() {
    recordSuccess();
  }
}

/// Metadata model describing a resolved audio stream.
class StreamResolutionResult {
  final String videoId;
  final String url;
  final double bitrateKbps;
  final String container;
  final String audioCodec;
  final int? itag;
  final bool fromCache;
  final bool isFallback;
  final int? durationSeconds;
  final bool isRemoteCached;
  final String sourceProvider;
  final DateTime resolvedAt;
  final DateTime expiresAt;

  const StreamResolutionResult({
    required this.videoId,
    required this.url,
    required this.bitrateKbps,
    required this.container,
    required this.audioCodec,
    this.itag,
    this.fromCache = false,
    this.isFallback = false,
    this.durationSeconds,
    this.isRemoteCached = false,
    this.sourceProvider = 'direct',
    required this.resolvedAt,
    required this.expiresAt,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  StreamResolutionResult copyAsCached() {
    return StreamResolutionResult(
      videoId: videoId,
      url: url,
      bitrateKbps: bitrateKbps,
      container: container,
      audioCodec: audioCodec,
      itag: itag,
      fromCache: true,
      isFallback: isFallback,
      durationSeconds: durationSeconds,
      isRemoteCached: isRemoteCached,
      sourceProvider: sourceProvider,
      resolvedAt: resolvedAt,
      expiresAt: expiresAt,
    );
  }
}

/// High-efficiency stream resolver for YouTube audio.
///
/// Features:
/// 1. Direct on-device extraction inside a persistent worker isolate.
/// 2. Audio quality presets (Low, Medium, High, Audiophile).
/// 3. Adaptive circuit breaker + interactive hedged fallback to SaveTube API.
/// 4. Bounded LRU cache (64 entries) with `expire=`-aware YouTube TTL and
///    25-minute SaveTube TTL.
/// 5. In-flight request coalescing to avoid duplicate network calls.
class StreamingService {
  static const String defaultFallbackEndpoint = String.fromEnvironment(
    'STREAM_URL_1',
    defaultValue: 'https://savetube-api-t7eb.vercel.app/download',
  );

  @visibleForTesting
  static String? fallbackEndpointOverride;

  @visibleForTesting
  static bool? hostedFallbackEnabledOverride;

  @visibleForTesting
  static bool? androidPlatformOverride;

  @visibleForTesting
  static Future<WorkerDirectResponse> Function({
    required String videoId,
    required AudioQualityPreset quality,
    required bool preferAac,
    required Duration timeout,
  })? directResolverOverride;

  /// Override for the Android `newpipe` (NewPipeExtractor) engine.
  @visibleForTesting
  static Future<WorkerDirectResponse> Function({
    required String videoId,
    required AudioQualityPreset quality,
    required bool preferAac,
    required Duration timeout,
  })? newpipeResolverOverride;

  /// Whether the Android-only second direct extraction engine is enabled.
  ///
  /// Uses `dart:io Platform.isAndroid` (not `defaultTargetPlatform`, which is
  /// forced to Android under `flutter test` on desktop hosts).
  static bool get isAndroidPlatform =>
      androidPlatformOverride ?? (!kIsWeb && Platform.isAndroid);

  static String get activeFallbackEndpoint {
    final override = fallbackEndpointOverride;
    if (override != null && override.isNotEmpty) {
      return override;
    }
    return defaultFallbackEndpoint;
  }

  static final DirectExtractorCircuitBreaker _circuitBreaker =
      DirectExtractorCircuitBreaker();
  static final DirectExtractorCircuitBreaker _newpipeCircuitBreaker =
      DirectExtractorCircuitBreaker();
  static NewPipeExtractorResolver? _newpipeResolver;

  @visibleForTesting
  static DirectExtractorCircuitBreaker get circuitBreaker => _circuitBreaker;

  @visibleForTesting
  static DirectExtractorCircuitBreaker get newpipeCircuitBreaker =>
      _newpipeCircuitBreaker;

  static DirectExtractorCircuitBreaker _breakerFor(DirectProvider provider) {
    switch (provider) {
      case DirectProvider.youtubeExplode:
        return _circuitBreaker;
      case DirectProvider.newpipe:
        return _newpipeCircuitBreaker;
    }
  }

  /// Direct engines that participate in resolution on this platform.
  ///
  /// Android adds the native `newpipe` (NewPipeExtractor) engine after `youtube_explode`.
  /// Other platforms keep the single `youtube_explode` engine.
  static List<DirectProvider> get activeDirectProviders => isAndroidPlatform
      ? const [
          DirectProvider.youtubeExplode,
          DirectProvider.newpipe,
        ]
      : const [DirectProvider.youtubeExplode];

  static List<DirectExtractorCircuitBreaker> get _activeDirectBreakers =>
      [for (final provider in activeDirectProviders) _breakerFor(provider)];

  /// True only when every active direct engine is circuit-open.
  static bool get isDirectCircuitOpen =>
      _activeDirectBreakers.every((breaker) => breaker.isOpen);

  static CircuitState get directCircuitState {
    final states = [for (final b in _activeDirectBreakers) b.state];
    if (states.every((state) => state == CircuitState.open)) {
      return CircuitState.open;
    }
    if (states.any((state) => state == CircuitState.closed)) {
      return CircuitState.closed;
    }
    return CircuitState.halfOpen;
  }

  static void resetCircuitBreaker() {
    _circuitBreaker.reset();
    _newpipeCircuitBreaker.reset();
  }

  static NewPipeExtractorResolver _getNewPipeResolver() {
    return _newpipeResolver ??= NewPipeExtractorResolver();
  }

  static const int _maxCacheEntries = 64;
  static const int _maxNegativeCacheEntries = 64;
  static const Duration _negativeCacheTtl = Duration(seconds: 45);

  static final LinkedHashMap<String, StreamResolutionResult> _cache =
      LinkedHashMap<String, StreamResolutionResult>();
  static final LinkedHashMap<String, DateTime> _negativeCache =
      LinkedHashMap<String, DateTime>();
  static final Map<String, _CoalescedResolution> _inFlight = {};

  static final StreamController<String> _logController =
      StreamController<String>.broadcast();
  static Stream<String> get logStream => _logController.stream;
  static String? lastDiagnosticMessage;

  static void _log(String msg) {
    lastDiagnosticMessage = msg;
    debugPrint(msg);
    if (!_logController.isClosed) {
      _logController.add(msg);
    }
  }

  static DateTime? _lastWarmUpAt;
  static YoutubeExplode? _downloadClient;

  static String _cacheKey(
    String videoId,
    AudioQualityPreset quality,
    bool preferAac,
  ) {
    return '${videoId}_${quality.name}_$preferAac';
  }

  static String _fallbackCacheKey(String videoId) => '${videoId}__fallback';

  static StreamResolutionResult? _getValidCached(String key) {
    final cached = _cache[key];
    if (cached == null) return null;
    if (cached.isExpired) {
      _cache.remove(key);
      return null;
    }
    // Refresh LRU recency
    _cache.remove(key);
    _cache[key] = cached;
    return cached.copyAsCached();
  }

  static void _putCache(String key, StreamResolutionResult result) {
    _cache.remove(key);
    while (_cache.length >= _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = result;
    _negativeCache.remove(result.videoId);
  }

  static bool _isNegativelyCached(String videoId) {
    final expiresAt = _negativeCache[videoId];
    if (expiresAt == null) return false;
    if (DateTime.now().isAfter(expiresAt)) {
      _negativeCache.remove(videoId);
      return false;
    }
    // Refresh LRU order
    _negativeCache.remove(videoId);
    _negativeCache[videoId] = expiresAt;
    return true;
  }

  static void _putNegativeCache(String videoId) {
    if (videoId.isEmpty) return;
    _negativeCache.remove(videoId);
    while (_negativeCache.length >= _maxNegativeCacheEntries) {
      _negativeCache.remove(_negativeCache.keys.first);
    }
    _negativeCache[videoId] = DateTime.now().add(_negativeCacheTtl);
  }

  /// Resolves a single videoId to a direct streaming URL string.
  static Future<String?> resolveStreamUrl(
    String videoId, {
    AudioQualityPreset? quality,
    bool? preferAac,
    bool allowFallback = true,
    bool forceFallback = false,
    bool interactive = true,
    StreamCancelToken? cancelToken,
  }) async {
    final result = await resolveStreamDetailed(
      videoId,
      quality: quality,
      preferAac: preferAac,
      allowFallback: allowFallback,
      forceFallback: forceFallback,
      interactive: interactive,
      cancelToken: cancelToken,
    );
    return result?.url;
  }

  /// Resolves a single videoId with detailed metadata, quality options,
  /// adaptive circuit-breaking, and SaveTube fallback resilience.
  static Future<StreamResolutionResult?> resolveStreamDetailed(
    String videoId, {
    AudioQualityPreset? quality,
    bool? preferAac,
    bool allowFallback = true,
    bool forceFallback = false,
    bool interactive = true,
    StreamCancelToken? cancelToken,
  }) async {
    if (videoId.isEmpty || cancelToken?.isCancelled == true) return null;

    final activeQuality =
        quality ?? await AppStateService.instance.loadStreamingQualityPreset();
    final activePreferAac =
        preferAac ?? await AppStateService.instance.loadPreferNativeAac();
    final isFallbackEnabled = allowFallback &&
        (hostedFallbackEnabledOverride ??
            await AppStateService.instance.loadEnableHostedFallback());

    if (cancelToken?.isCancelled == true) return null;
    if (forceFallback && !isFallbackEnabled) {
      _log('[StreamingService] Forced fallback disabled for $videoId');
      return null;
    }

    final key = _cacheKey(videoId, activeQuality, activePreferAac);
    final fbKey = _fallbackCacheKey(videoId);

    // 1. Check LRU cache (positive and short negative cache)
    if (!forceFallback) {
      final cachedDirect = _getValidCached(key);
      if (cachedDirect != null) {
        _log(
            '[StreamingService] ✓ Cache hit for $videoId (${cachedDirect.bitrateKbps.toStringAsFixed(1)} kbps, ${cachedDirect.sourceProvider})');
        return cachedDirect;
      }
      if (isFallbackEnabled && isDirectCircuitOpen) {
        final cachedFb = _getValidCached(fbKey);
        if (cachedFb != null) {
          _log(
              '[StreamingService] ✓ Fallback cache hit for $videoId (circuit open)');
          return cachedFb;
        }
      }
      if (_isNegativelyCached(videoId)) {
        _log('[StreamingService] ⏭️ Negative cache hit for $videoId');
        return null;
      }
    } else {
      final cachedFb = _getValidCached(fbKey);
      if (cachedFb != null) {
        _log(
            '[StreamingService] ✓ Forced fallback cache hit for $videoId');
        return cachedFb;
      }
    }

    // 2. Coalesce identical concurrent requests safely with per-waiter cancellation
    final useFallbackDirectly =
        (forceFallback || isDirectCircuitOpen) && isFallbackEnabled;
    final inFlightKey = useFallbackDirectly
        ? fbKey
        : '${key}_${forceFallback}_${isFallbackEnabled}_$interactive';

    var entry = _inFlight[inFlightKey];
    if (entry == null) {
      final internalToken = StreamCancelToken();
      final future = _resolveUncached(
        videoId: videoId,
        cacheKey: key,
        fallbackCacheKey: fbKey,
        quality: activeQuality,
        preferAac: activePreferAac,
        isFallbackEnabled: isFallbackEnabled,
        forceFallback: forceFallback,
        interactive: interactive,
        cancelToken: internalToken,
      );
      entry = _CoalescedResolution(future: future, internalToken: internalToken);
      _inFlight[inFlightKey] = entry;
      unawaited(
        future.whenComplete(() {
          if (identical(_inFlight[inFlightKey], entry)) {
            _inFlight.remove(inFlightKey);
          }
        }),
      );
    }

    return _awaitCoalesced(entry, cancelToken);
  }

  static Future<StreamResolutionResult?> _awaitCoalesced(
    _CoalescedResolution entry,
    StreamCancelToken? callerToken,
  ) {
    if (callerToken == null) {
      entry.activeWaiters++;
      return entry.future.whenComplete(() {
        entry.activeWaiters--;
      });
    }
    if (callerToken.isCancelled) {
      return Future<StreamResolutionResult?>.value(null);
    }

    entry.activeWaiters++;
    final waiterCompleter = Completer<StreamResolutionResult?>();
    bool decremented = false;

    void releaseWaiter() {
      if (!decremented) {
        decremented = true;
        entry.activeWaiters--;
      }
    }

    void onCallerCancel() {
      releaseWaiter();
      if (entry.activeWaiters <= 0) {
        entry.internalToken.cancel();
      }
      if (!waiterCompleter.isCompleted) {
        waiterCompleter.complete(null);
      }
    }

    callerToken.addListener(onCallerCancel);

    entry.future.then((res) {
      callerToken.removeListener(onCallerCancel);
      releaseWaiter();
      if (!waiterCompleter.isCompleted) {
        waiterCompleter.complete(callerToken.isCancelled ? null : res);
      }
    }, onError: (Object e, StackTrace st) {
      callerToken.removeListener(onCallerCancel);
      releaseWaiter();
      if (!waiterCompleter.isCompleted) {
        waiterCompleter.complete(null);
      }
    });

    return waiterCompleter.future;
  }

  static Future<StreamResolutionResult?> _resolveUncached({
    required String videoId,
    required String cacheKey,
    required String fallbackCacheKey,
    required AudioQualityPreset quality,
    required bool preferAac,
    required bool isFallbackEnabled,
    required bool forceFallback,
    required bool interactive,
    required StreamCancelToken cancelToken,
  }) async {
    if (cancelToken.isCancelled) return null;
    final priority = interactive ? 'high' : 'low';
    final circuitState = directCircuitState;

    // Keep background work paused during cooldown. If direct is the only
    // route, let an explicit play request probe it without resetting the breaker.
    final directOnlyCooldown =
        circuitState == CircuitState.open && !isFallbackEnabled;
    if (directOnlyCooldown && !interactive) return null;
    if (forceFallback || (isFallbackEnabled && circuitState == CircuitState.open)) {
      _log(
          '[StreamingService] ⚡ Routing $videoId straight to SaveTube (${forceFallback ? "forced" : "circuit open"})');
      final fbOutcome = await _resolveSaveTubeFallback(
        videoId,
        priority: priority,
        cancelToken: cancelToken,
      );
      if (fbOutcome.result != null) {
        _putCache(fallbackCacheKey, fbOutcome.result!);
        return fbOutcome.result;
      }
      if (circuitState == CircuitState.open &&
          !forceFallback &&
          fbOutcome.isInvalidPayload &&
          !cancelToken.isCancelled) {
        _putNegativeCache(videoId);
      }
      return null;
    }

    final baseDirectTimeout = circuitState != CircuitState.closed
        ? const Duration(seconds: 5)
        : (interactive
            ? const Duration(seconds: 7)
            : const Duration(seconds: 10));
    // Android runs an ordered engine chain, so give each engine a usable slice
    // of the overall direct budget rather than letting the first consume it all.
    final directTimeout = isAndroidPlatform
        ? baseDirectTimeout + const Duration(seconds: 2)
        : baseDirectTimeout;

    // Hedged interactive fallback when circuit is closed:
    // Give direct extraction a 3.5s head start; if still pending, race SaveTube.
    if (interactive &&
        isFallbackEnabled &&
        circuitState == CircuitState.closed) {
      return _resolveHedgedInteractive(
        videoId: videoId,
        cacheKey: cacheKey,
        fallbackCacheKey: fallbackCacheKey,
        quality: quality,
        preferAac: preferAac,
        directTimeout: directTimeout,
        cancelToken: cancelToken,
      );
    }

    // Non-hedged path (lookahead, half-open probe, or fallback disabled)
    final directOutcome = await _resolveDirect(
      videoId: videoId,
      quality: quality,
      preferAac: preferAac,
      timeout: directTimeout,
      priority: priority,
      cancelToken: cancelToken,
      probeOpenCircuits: interactive,
    );
    if (directOutcome.result != null) {
      _putCache(cacheKey, directOutcome.result!);
      return directOutcome.result;
    }
    if (cancelToken.isCancelled || directOutcome.isCancelled) {
      return null;
    }

    if (isFallbackEnabled) {
      _log(
          '[StreamingService] ⚠️ Direct extraction failed for $videoId; trying SaveTube fallback...');
      final fbOutcome = await _resolveSaveTubeFallback(
        videoId,
        priority: priority,
        cancelToken: cancelToken,
      );
      if (fbOutcome.result != null) {
        _putCache(fallbackCacheKey, fbOutcome.result!);
        return fbOutcome.result;
      }
      if (directOutcome.failureKind == DirectFailureKind.unavailable &&
          fbOutcome.isInvalidPayload &&
          !cancelToken.isCancelled) {
        _putNegativeCache(videoId);
      }
    } else if (directOutcome.failureKind == DirectFailureKind.unavailable &&
        !cancelToken.isCancelled) {
      _putNegativeCache(videoId);
    }

    if (isFallbackEnabled) {
      _log('[StreamingService] ❌ All resolution methods failed for $videoId');
    }
    return null;
  }

  static Future<StreamResolutionResult?> _resolveHedgedInteractive({
    required String videoId,
    required String cacheKey,
    required String fallbackCacheKey,
    required AudioQualityPreset quality,
    required bool preferAac,
    required Duration directTimeout,
    required StreamCancelToken cancelToken,
  }) async {
    final completer = Completer<StreamResolutionResult?>();
    bool directDone = false;
    bool fallbackStarted = false;
    bool fallbackDone = false;
    DirectFailureKind? directFailureKind;
    bool fbInvalidPayload = false;
    Timer? hedgeTimer;

    void onCancel() {
      hedgeTimer?.cancel();
      if (!completer.isCompleted) {
        completer.complete(null);
      }
    }

    void completeWithResult(StreamResolutionResult result, String key) {
      if (cancelToken.isCancelled || completer.isCompleted) return;
      _putCache(key, result);
      completer.complete(result);
      // Stop the losing branch; the winning result is already delivered.
      cancelToken.cancel();
    }

    void finishIfBothFailed() {
      if (completer.isCompleted) return;
      if (directFailureKind == DirectFailureKind.unavailable &&
          fbInvalidPayload &&
          !cancelToken.isCancelled) {
        _putNegativeCache(videoId);
      }
      completer.complete(null);
    }

    void startFallback() {
      if (fallbackStarted || cancelToken.isCancelled) return;
      fallbackStarted = true;
      _log(
          '[StreamingService] ⏱️ Hedged SaveTube fallback triggered for $videoId');
      unawaited(
        _resolveSaveTubeFallback(
          videoId,
          priority: 'high',
          cancelToken: cancelToken,
        )
            .catchError((Object e) {
              _log('[StreamingService] Hedged SaveTube error for $videoId: $e');
              return const _SaveTubeAttemptOutcome();
            })
            .then((fbOutcome) {
          fallbackDone = true;
          fbInvalidPayload = fbOutcome.isInvalidPayload;
          if (fbOutcome.result != null) {
            completeWithResult(fbOutcome.result!, fallbackCacheKey);
          } else if (directDone) {
            finishIfBothFailed();
          }
        }),
      );
    }

    hedgeTimer = Timer(const Duration(milliseconds: 3500), startFallback);
    cancelToken.addListener(onCancel);
    if (cancelToken.isCancelled) {
      hedgeTimer.cancel();
      if (!completer.isCompleted) {
        completer.complete(null);
      }
      cancelToken.removeListener(onCancel);
      return completer.future;
    }

    unawaited(
      _resolveDirect(
        videoId: videoId,
        quality: quality,
        preferAac: preferAac,
        timeout: directTimeout,
        priority: 'high',
        cancelToken: cancelToken,
        probeOpenCircuits: false,
      )
          .catchError((Object e) {
            _log('[StreamingService] Hedged direct error for $videoId: $e');
            return const _DirectAttemptOutcome();
          })
          .then((directOutcome) {
        directDone = true;
        directFailureKind = directOutcome.failureKind;
        hedgeTimer?.cancel();
        if (directOutcome.result != null) {
          completeWithResult(directOutcome.result!, cacheKey);
        } else if (cancelToken.isCancelled || directOutcome.isCancelled) {
          if (!completer.isCompleted) {
            completer.complete(null);
          }
        } else if (!fallbackStarted) {
          startFallback();
        } else if (fallbackDone) {
          finishIfBothFailed();
        }
      }),
    );

    return completer.future.whenComplete(() {
      hedgeTimer?.cancel();
      cancelToken.removeListener(onCancel);
    });
  }

  static Future<_DirectAttemptOutcome> _resolveDirect({
    required String videoId,
    required AudioQualityPreset quality,
    required bool preferAac,
    required Duration timeout,
    required String priority,
    required StreamCancelToken cancelToken,
    required bool probeOpenCircuits,
  }) async {
    if (cancelToken.isCancelled) {
      return const _DirectAttemptOutcome(isCancelled: true);
    }

    final providers = activeDirectProviders;
    final allOpenAtEntry =
        providers.every((provider) => _breakerFor(provider).isOpen);
    final allowOpenProbe = probeOpenCircuits && allOpenAtEntry;

    // Snapshot the engines worth trying. Circuit state is re-checked before
    // each attempt so a breaker tripped by a concurrent request is respected.
    final planned = <DirectProvider>[
      for (final provider in providers)
        if (!_breakerFor(provider).isOpen || allowOpenProbe) provider,
    ];
    if (planned.isEmpty) {
      return const _DirectAttemptOutcome();
    }

    final deadline = DateTime.now().add(timeout);
    DirectFailureKind? lastFailureKind;
    for (var i = 0; i < planned.length; i++) {
      if (cancelToken.isCancelled) {
        return const _DirectAttemptOutcome(isCancelled: true);
      }
      final provider = planned[i];
      if (_breakerFor(provider).isOpen && !allowOpenProbe) {
        continue;
      }

      final remaining = deadline.difference(DateTime.now());
      if (remaining.inMilliseconds < 250) {
        break;
      }
      final attemptTimeout = _allocateProviderTimeout(
        remaining,
        planned.length - i,
      );
      final outcome = await _attemptDirectProvider(
        provider: provider,
        videoId: videoId,
        quality: quality,
        preferAac: preferAac,
        timeout: attemptTimeout,
        priority: priority,
        cancelToken: cancelToken,
      );
      if (outcome.result != null) return outcome;
      if (outcome.isCancelled || cancelToken.isCancelled) {
        return const _DirectAttemptOutcome(isCancelled: true);
      }
      lastFailureKind = outcome.failureKind;
    }

    return _DirectAttemptOutcome(failureKind: lastFailureKind);
  }

  /// Budgets one engine's timeout while reserving time for the engines after
  /// it in the chain.
  static Duration _allocateProviderTimeout(
    Duration remaining,
    int providersRemaining,
  ) {
    if (providersRemaining <= 1) return remaining;
    final totalMs = remaining.inMilliseconds;
    if (totalMs <= 1000) return remaining;
    final reserveMs = 2000 * (providersRemaining - 1);
    final maxShareMs = totalMs - reserveMs;
    var shareMs = (totalMs * 0.55).round();
    if (shareMs < 1500) shareMs = 1500;
    if (maxShareMs >= 1000 && shareMs > maxShareMs) {
      shareMs = maxShareMs;
    }
    if (shareMs <= 0 || shareMs >= totalMs) return remaining;
    return Duration(milliseconds: shareMs);
  }

  static Future<WorkerDirectResponse> _invokeDirectProvider({
    required DirectProvider provider,
    required String videoId,
    required AudioQualityPreset quality,
    required bool preferAac,
    required Duration timeout,
    required String priority,
    required StreamCancelToken cancelToken,
  }) {
    switch (provider) {
      case DirectProvider.youtubeExplode:
        final resolver = directResolverOverride;
        if (resolver != null) {
          return resolver(
            videoId: videoId,
            quality: quality,
            preferAac: preferAac,
            timeout: timeout,
          );
        }
        return StreamResolverWorker.instance.resolveDirect(
          videoId: videoId,
          quality: quality,
          preferAac: preferAac,
          timeout: timeout,
          priority: priority,
          cancelToken: cancelToken,
        );

      case DirectProvider.newpipe:
        final resolver = newpipeResolverOverride;
        if (resolver != null) {
          return resolver(
            videoId: videoId,
            quality: quality,
            preferAac: preferAac,
            timeout: timeout,
          );
        }
        return _getNewPipeResolver().resolve(
          videoId: videoId,
          quality: quality,
          preferAac: preferAac,
          timeout: timeout,
          cancelToken: cancelToken,
        );
    }
  }

  static Future<_DirectAttemptOutcome> _attemptDirectProvider({
    required DirectProvider provider,
    required String videoId,
    required AudioQualityPreset quality,
    required bool preferAac,
    required Duration timeout,
    required String priority,
    required StreamCancelToken cancelToken,
  }) async {
    final breaker = _breakerFor(provider);
    try {
      final response = await _invokeDirectProvider(
        provider: provider,
        videoId: videoId,
        quality: quality,
        preferAac: preferAac,
        timeout: timeout,
        priority: priority,
        cancelToken: cancelToken,
      );

      if (cancelToken.isCancelled || response.isCancelled) {
        return const _DirectAttemptOutcome(isCancelled: true);
      }

      if (response.ok && response.url != null && response.url!.isNotEmpty) {
        breaker.recordSuccess();
        final now = DateTime.now();
        final result = StreamResolutionResult(
          videoId: videoId,
          url: response.url!,
          bitrateKbps: response.bitrateKbps ?? 128.0,
          container: response.container ?? 'webm',
          audioCodec: response.audioCodec ?? 'opus',
          itag: response.itag,
          fromCache: false,
          isFallback: false,
          sourceProvider: provider.sourceProvider,
          resolvedAt: now,
          expiresAt: computeDirectExpiry(response.url!, now: now),
        );
        _log(
            '[StreamingService] ✓ ${provider.label} resolved $videoId (${result.bitrateKbps.toStringAsFixed(1)} kbps)');
        return _DirectAttemptOutcome(result: result);
      }

      final failureKind = classifyDirectFailure(
        response.errorType ?? '',
        response.errorMessage,
      );
      breaker.recordFailure(failureKind);
      _log(
          '[StreamingService] ${provider.label} extraction failed ($failureKind) for $videoId: ${response.errorMessage}');
      return _DirectAttemptOutcome(failureKind: failureKind);
    } catch (e) {
      if (cancelToken.isCancelled) {
        return const _DirectAttemptOutcome(isCancelled: true);
      }
      final failureKind = classifyDirectFailure(e);
      breaker.recordFailure(failureKind);
      _log(
          '[StreamingService] ${provider.label} extraction threw ($failureKind) for $videoId: $e');
      return _DirectAttemptOutcome(failureKind: failureKind);
    }
  }

  static Future<_SaveTubeAttemptOutcome> _resolveSaveTubeFallback(
    String videoId, {
    String priority = 'high',
    StreamCancelToken? cancelToken,
  }) async {
    final endpoint = activeFallbackEndpoint;
    if (endpoint.isEmpty || cancelToken?.isCancelled == true) {
      return const _SaveTubeAttemptOutcome();
    }

    try {
      final res = await StreamResolverWorker.instance.resolveSaveTube(
        baseUrl: endpoint,
        videoId: videoId,
        timeout: const Duration(seconds: 28),
        priority: priority,
        cancelToken: cancelToken,
      );
      if (cancelToken?.isCancelled == true || res.isCancelled) {
        return const _SaveTubeAttemptOutcome(isCancelled: true);
      }
      if (!res.ok || res.body == null) {
        _log(
            '[StreamingService] SaveTube request failed for $videoId: ${res.errorMessage ?? 'HTTP ${res.statusCode}'}');
        return const _SaveTubeAttemptOutcome();
      }

      final parsed = parseSaveTubeResponse(res.body!, videoId);
      if (parsed == null) {
        final snippet = res.body!.replaceAll(RegExp(r'\s+'), ' ').trim();
        final preview =
            snippet.length > 200 ? snippet.substring(0, 200) : snippet;
        _log(
            '[StreamingService] SaveTube returned invalid/false payload for $videoId: $preview');
        return const _SaveTubeAttemptOutcome(isInvalidPayload: true);
      }

      _log(
          '[StreamingService] ✓ SaveTube resolved $videoId (${parsed.bitrateKbps.toStringAsFixed(0)}k ${parsed.container}, remoteCached=${parsed.isRemoteCached})');
      return _SaveTubeAttemptOutcome(result: parsed);
    } catch (e) {
      _log('[StreamingService] SaveTube exception for $videoId: $e');
      return const _SaveTubeAttemptOutcome();
    }
  }

  /// Reports a playback-time failure (e.g. FFmpeg HTTP 403 on `googlevideo.com`).
  ///
  /// Evicts [videoId] from the in-memory cache and, when the failed source was
  /// direct, trips the breaker for the engine that produced it so recovery and
  /// subsequent tracks route through the remaining chain.
  static void reportPlaybackFailure(
    String videoId, {
    required bool wasFallback,
    int? errorCode,
    String? sourceProvider,
  }) {
    evictFromCache(videoId);
    if (!wasFallback) {
      final isAuthBlock = errorCode == 403 || errorCode == 429;
      final kind =
          isAuthBlock ? DirectFailureKind.hardBlock : DirectFailureKind.transient;
      final provider = sourceProvider == DirectProvider.newpipe.sourceProvider
          ? DirectProvider.newpipe
          : DirectProvider.youtubeExplode;
      _log(
          '[StreamingService] Playback failure on ${provider.label} URL for $videoId (code=${errorCode ?? -1}, kind=$kind)');
      _breakerFor(provider).recordFailure(kind);
    }
  }

  /// Event-driven, debounced pre-warm for the SaveTube Vercel endpoint.
  ///
  /// Only runs when every direct circuit breaker is [CircuitState.open]
  /// and at most once every 4 minutes. Never polls in the background.
  static Future<void> warmUpFallbackIfNeeded({
    bool? allowFallbackOverride,
  }) async {
    if (!isDirectCircuitOpen) return;
    final endpoint = activeFallbackEndpoint;
    if (endpoint.isEmpty) return;

    final isEnabled = allowFallbackOverride ??
        hostedFallbackEnabledOverride ??
        await AppStateService.instance.loadEnableHostedFallback();
    if (!isEnabled) return;

    final now = DateTime.now();
    if (_lastWarmUpAt != null &&
        now.difference(_lastWarmUpAt!) < const Duration(minutes: 4)) {
      return;
    }
    _lastWarmUpAt = now;
    await StreamResolverWorker.instance.prewarm(endpoint);
  }

  /// Downloads audio for [videoId] directly to [targetFile] via chunked parallel streams.
  ///
  /// This path uses the primary `youtube_explode` engine only. Returns the
  /// stream container format (e.g. 'webm' or 'm4a') if successful, or `null`
  /// on failure or when the `youtube_explode` breaker is open.
  static Future<String?> downloadAudioStreamToFile({
    required String videoId,
    required File targetFile,
    AudioQualityPreset? quality,
    bool? preferAac,
  }) async {
    if (_circuitBreaker.isOpen) {
      return null;
    }

    final activeQuality =
        quality ?? await AppStateService.instance.loadStreamingQualityPreset();
    final activePreferAac =
        preferAac ?? await AppStateService.instance.loadPreferNativeAac();

    var client = _downloadClient ??= YoutubeExplode();
    final clientLadder = [
      (client: YoutubeApiClient.visionos, requireWatchPage: false),
      (client: YoutubeApiClient.androidVr, requireWatchPage: false),
      (client: YoutubeApiClient.ios, requireWatchPage: false),
      (client: YoutubeApiClient.tv, requireWatchPage: true),
    ];
    try {
      for (final entry in clientLadder) {
        final ytClient = entry.client;
        if (_circuitBreaker.isOpen) break;
        try {
          final targetVideoId = VideoId(videoId);
          final manifest = await client.videos.streams
              .getManifest(
                targetVideoId,
                ytClients: [ytClient],
                requireWatchPage: entry.requireWatchPage,
              )
              .timeout(const Duration(seconds: 10));
          final streamInfo = AudioStreamSelector.selectStream(
            manifest,
            quality: activeQuality,
            preferAac: activePreferAac,
          );

          final sink = targetFile.openWrite();
          await client.videos.streamsClient.get(streamInfo).pipe(sink);
          await sink.flush();
          await sink.close();

          if (targetFile.existsSync() && targetFile.lengthSync() > 1024) {
            _circuitBreaker.recordSuccess();
            final container = streamInfo.container.name;
            return container == 'mp4' ? 'm4a' : container;
          }
        } catch (e) {
          final ipBlocked = isIpWideBlock(e);
          final kind = classifyDirectFailure(e);
          _log(
              '[StreamingService] Direct download (${ytClient.payload['context']?['client']?['clientName']}) failed ($kind, ipBlocked=$ipBlocked) for $videoId: $e');
          if (e is HttpClientClosedException ||
              e.toString().contains('HttpClientClosedException')) {
            try {
              client.close();
            } catch (_) {}
            client = YoutubeExplode();
            _downloadClient = client;
          }
          if (ipBlocked) {
            _circuitBreaker.recordFailure(DirectFailureKind.hardBlock);
            break;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  /// Concurrently resolves a list of videoIds with concurrency-controlled pooling.
  ///
  /// Preserves list order and returns `null` for failed tracks.
  static Future<List<String?>> resolveBatchStreamUrls(
    List<String> videoIds, {
    AudioQualityPreset? quality,
    bool? preferAac,
    bool allowFallback = true,
    int maxConcurrent = 4,
  }) async {
    if (videoIds.isEmpty) return [];

    final results = List<String?>.filled(videoIds.length, null);
    final activeQuality =
        quality ?? await AppStateService.instance.loadStreamingQualityPreset();
    final activePreferAac =
        preferAac ?? await AppStateService.instance.loadPreferNativeAac();

    final unresolvedIndices = <int>[];
    for (int i = 0; i < videoIds.length; i++) {
      final key = _cacheKey(videoIds[i], activeQuality, activePreferAac);
      final cached = _getValidCached(key) ??
          (isDirectCircuitOpen
              ? _getValidCached(_fallbackCacheKey(videoIds[i]))
              : null);
      if (cached != null) {
        results[i] = cached.url;
      } else {
        unresolvedIndices.add(i);
      }
    }

    if (unresolvedIndices.isEmpty) {
      return results;
    }

    for (int chunkStart = 0;
        chunkStart < unresolvedIndices.length;
        chunkStart += maxConcurrent) {
      final chunkEnd = (chunkStart + maxConcurrent < unresolvedIndices.length)
          ? chunkStart + maxConcurrent
          : unresolvedIndices.length;

      final chunkIndices = unresolvedIndices.sublist(chunkStart, chunkEnd);
      final futures = chunkIndices.map((idx) async {
        final res = await resolveStreamDetailed(
          videoIds[idx],
          quality: activeQuality,
          preferAac: activePreferAac,
          allowFallback: allowFallback,
          interactive: false,
        );
        results[idx] = res?.url;
      });

      await Future.wait(futures);
    }

    return results;
  }

  /// Clears in-memory URL and negative caches.
  static void clearCache() {
    _cache.clear();
    _negativeCache.clear();
  }

  /// Evicts cached stream and negative entries for a specific [videoId].
  static void evictFromCache(String videoId) {
    if (videoId.isEmpty) return;
    _negativeCache.remove(videoId);
    _cache.removeWhere(
      (key, value) => value.videoId == videoId || key.startsWith('${videoId}_'),
    );
  }

  /// Closes underlying worker isolate and download clients.
  static void dispose() {
    _cache.clear();
    _negativeCache.clear();
    _inFlight.clear();
    _lastWarmUpAt = null;
    _newpipeResolver = null;
    try {
      _downloadClient?.close();
    } catch (_) {}
    _downloadClient = null;
    unawaited(StreamResolverWorker.instance.dispose());
  }
}

class _CoalescedResolution {
  final Future<StreamResolutionResult?> future;
  final StreamCancelToken internalToken;
  int activeWaiters = 0;

  _CoalescedResolution({
    required this.future,
    required this.internalToken,
  });
}

class _DirectAttemptOutcome {
  final StreamResolutionResult? result;
  final DirectFailureKind? failureKind;
  final bool isCancelled;

  const _DirectAttemptOutcome({
    this.result,
    this.failureKind,
    this.isCancelled = false,
  });
}

class _SaveTubeAttemptOutcome {
  final StreamResolutionResult? result;
  final bool isInvalidPayload;
  final bool isCancelled;

  const _SaveTubeAttemptOutcome({
    this.result,
    this.isInvalidPayload = false,
    this.isCancelled = false,
  });
}
