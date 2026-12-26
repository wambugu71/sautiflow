import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'direct_failure.dart';
import 'stream_cancel_token.dart';
import 'stream_selection.dart';

/// Result returned by [StreamResolverWorker.resolveDirect].
class WorkerDirectResponse {
  final bool ok;
  final String? url;
  final double? bitrateKbps;
  final String? container;
  final String? audioCodec;
  final int? itag;
  final String? errorType;
  final String? errorMessage;

  const WorkerDirectResponse({
    required this.ok,
    this.url,
    this.bitrateKbps,
    this.container,
    this.audioCodec,
    this.itag,
    this.errorType,
    this.errorMessage,
  });

  bool get isCancelled => errorType == 'Cancelled';

  factory WorkerDirectResponse.fromMap(Map<Object?, Object?> map) {
    return WorkerDirectResponse(
      ok: map['ok'] == true,
      url: map['url'] as String?,
      bitrateKbps: (map['bitrateKbps'] as num?)?.toDouble(),
      container: map['container'] as String?,
      audioCodec: map['audioCodec'] as String?,
      itag: (map['itag'] as num?)?.toInt(),
      errorType: map['errorType'] as String?,
      errorMessage: map['errorMessage'] as String?,
    );
  }
}

/// Result returned by [StreamResolverWorker.resolveSaveTube].
class WorkerSaveTubeResponse {
  final bool ok;
  final int? statusCode;
  final String? body;
  final String? errorType;
  final String? errorMessage;

  const WorkerSaveTubeResponse({
    required this.ok,
    this.statusCode,
    this.body,
    this.errorType,
    this.errorMessage,
  });

  bool get isCancelled => errorType == 'Cancelled';

  factory WorkerSaveTubeResponse.fromMap(Map<Object?, Object?> map) {
    return WorkerSaveTubeResponse(
      ok: map['ok'] == true,
      statusCode: (map['statusCode'] as num?)?.toInt(),
      body: map['body'] as String?,
      errorType: map['errorType'] as String?,
      errorMessage: map['errorMessage'] as String?,
    );
  }
}

const String _kBrowserUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

/// Manages a single lazy, long-lived background [Isolate] for YouTube stream
/// extraction and SaveTube JSON requests.
///
/// Features:
/// - Reuses one [YoutubeExplode] client and one pooled [HttpClient] (TCP/TLS keep-alive).
/// - Two-lane priority scheduler (`high` user taps run ahead of `low` lookahead).
/// - Cooperative cancellation (`StreamCancelToken`) that aborts active HTTP requests.
class StreamResolverWorker {
  StreamResolverWorker._();

  static final StreamResolverWorker instance = StreamResolverWorker._();

  /// When `true`, skips spawning a background isolate (useful for deterministic
  /// unit tests).
  static bool useDirectInProcessForTest = false;

  Isolate? _isolate;
  SendPort? _workerSendPort;
  ReceivePort? _mainReceivePort;
  ReceivePort? _exitPort;
  StreamSubscription<dynamic>? _mainSub;
  StreamSubscription<dynamic>? _exitSub;
  Completer<SendPort>? _startingCompleter;

  int _nextRequestId = 1;
  final Map<int, Completer<Map<Object?, Object?>>> _pending = {};

  _WorkerExecutionContext? _inProcessContext;

  /// Resolves a direct YouTube audio stream URL inside the worker isolate.
  Future<WorkerDirectResponse> resolveDirect({
    required String videoId,
    required AudioQualityPreset quality,
    required bool preferAac,
    Duration timeout = const Duration(seconds: 7),
    String priority = 'high',
    StreamCancelToken? cancelToken,
  }) async {
    final map = await _dispatch(
      {
        'type': 'direct',
        'videoId': videoId,
        'qualityIndex': quality.index,
        'preferAac': preferAac,
        'timeoutMs': timeout.inMilliseconds,
        'priority': priority,
      },
      timeout: timeout + const Duration(seconds: 2),
      cancelToken: cancelToken,
    );
    return WorkerDirectResponse.fromMap(map);
  }

  /// Queries the SaveTube fallback endpoint inside the worker isolate.
  Future<WorkerSaveTubeResponse> resolveSaveTube({
    required String baseUrl,
    required String videoId,
    Duration timeout = const Duration(seconds: 28),
    String priority = 'high',
    StreamCancelToken? cancelToken,
  }) async {
    final map = await _dispatch(
      {
        'type': 'savetube',
        'baseUrl': baseUrl,
        'videoId': videoId,
        'timeoutMs': timeout.inMilliseconds,
        'priority': priority,
      },
      timeout: timeout + const Duration(seconds: 2),
      cancelToken: cancelToken,
    );
    return WorkerSaveTubeResponse.fromMap(map);
  }

  /// Sends a lightweight HEAD request to warm up TCP/TLS and serverless routing.
  Future<void> prewarm(String baseUrl) async {
    try {
      await _dispatch({
        'type': 'prewarm',
        'baseUrl': baseUrl,
        'priority': 'low',
      }, timeout: const Duration(seconds: 5));
    } catch (_) {}
  }

  /// Tears down the background worker isolate and all pooled HTTP resources.
  Future<void> dispose() async {
    _inProcessContext?.dispose();
    _inProcessContext = null;

    final port = _workerSendPort;
    _workerSendPort = null;
    _startingCompleter = null;

    if (port != null) {
      try {
        port.send({'type': 'dispose'});
      } catch (_) {}
    }

    _failPending('Worker disposed');

    await _mainSub?.cancel();
    _mainSub = null;
    _mainReceivePort?.close();
    _mainReceivePort = null;

    await _exitSub?.cancel();
    _exitSub = null;
    _exitPort?.close();
    _exitPort = null;

    _isolate?.kill(priority: Isolate.beforeNextEvent);
    _isolate = null;
  }

  Future<Map<Object?, Object?>> _dispatch(
    Map<String, Object?> payload, {
    required Duration timeout,
    StreamCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) {
      return {
        'ok': false,
        'errorType': 'Cancelled',
        'errorMessage': 'Request cancelled before dispatch',
      };
    }

    if (useDirectInProcessForTest) {
      final id = _nextRequestId++;
      final ctx = _inProcessContext ??= _WorkerExecutionContext();
      void onCancel() {
        ctx.cancelRequest(id);
      }
      cancelToken?.addListener(onCancel);
      try {
        return await ctx.handleMessage({...payload, 'id': id});
      } finally {
        cancelToken?.removeListener(onCancel);
      }
    }

    try {
      final workerPort = await _ensureWorker();
      if (cancelToken?.isCancelled == true) {
        return {
          'ok': false,
          'errorType': 'Cancelled',
          'errorMessage': 'Request cancelled before send',
        };
      }

      final id = _nextRequestId++;
      final completer = Completer<Map<Object?, Object?>>();
      _pending[id] = completer;

      void onCancel() {
        final pending = _pending.remove(id);
        if (pending != null && !pending.isCompleted) {
          pending.complete({
            'id': id,
            'ok': false,
            'errorType': 'Cancelled',
            'errorMessage': 'Request cancelled',
          });
        }
        try {
          workerPort.send({'type': 'cancel', 'id': id});
        } catch (_) {}
      }

      cancelToken?.addListener(onCancel);

      try {
        workerPort.send({...payload, 'id': id});
        return await completer.future.timeout(timeout);
      } on TimeoutException catch (e) {
        _pending.remove(id);
        return {
          'id': id,
          'ok': false,
          'errorType': 'TimeoutException',
          'errorMessage': 'Worker request timed out: $e',
        };
      } catch (e) {
        _pending.remove(id);
        return {
          'id': id,
          'ok': false,
          'errorType': e.runtimeType.toString(),
          'errorMessage': e.toString(),
        };
      } finally {
        cancelToken?.removeListener(onCancel);
      }
    } catch (_) {
      // Fallback to in-process execution if spawning the worker isolate fails
      // (e.g., restricted Release/AOT environment).
      final id = _nextRequestId++;
      final ctx = _inProcessContext ??= _WorkerExecutionContext();
      void onCancel() {
        ctx.cancelRequest(id);
      }
      cancelToken?.addListener(onCancel);
      try {
        return await ctx.handleMessage({...payload, 'id': id});
      } finally {
        cancelToken?.removeListener(onCancel);
      }
    }
  }

  Future<SendPort> _ensureWorker() async {
    final existing = _workerSendPort;
    if (existing != null) return existing;

    final inFlightStart = _startingCompleter;
    if (inFlightStart != null) return inFlightStart.future;

    final completer = Completer<SendPort>();
    _startingCompleter = completer;

    final mainReceive = ReceivePort();
    final exitPort = ReceivePort();
    _mainReceivePort = mainReceive;
    _exitPort = exitPort;

    _mainSub = mainReceive.listen((message) {
      if (message is SendPort) {
        _workerSendPort = message;
        if (!completer.isCompleted) {
          completer.complete(message);
        }
        return;
      }
      if (message is Map) {
        final id = message['id'] as int?;
        if (id != null) {
          final pendingCompleter = _pending.remove(id);
          if (pendingCompleter != null && !pendingCompleter.isCompleted) {
            pendingCompleter.complete(message);
          }
        }
      }
    });

    _exitSub = exitPort.listen((_) {
      _handleUnexpectedExit();
    });

    try {
      _isolate = await Isolate.spawn<SendPort>(
        _workerEntryPoint,
        mainReceive.sendPort,
        onExit: exitPort.sendPort,
        debugName: 'SautiPlayStreamResolverWorker',
      );
      return await completer.future.timeout(const Duration(seconds: 10));
    } catch (e) {
      if (!completer.isCompleted) {
        completer.completeError(e);
      }
      _handleUnexpectedExit();
      rethrow;
    } finally {
      if (identical(_startingCompleter, completer)) {
        _startingCompleter = null;
      }
    }
  }

  void _handleUnexpectedExit() {
    _workerSendPort = null;
    _isolate = null;
    _startingCompleter = null;
    _failPending('StreamResolverWorker isolate exited unexpectedly');
    unawaited(_mainSub?.cancel());
    _mainSub = null;
    _mainReceivePort?.close();
    _mainReceivePort = null;
    unawaited(_exitSub?.cancel());
    _exitSub = null;
    _exitPort?.close();
    _exitPort = null;
  }

  void _failPending(String reason) {
    if (_pending.isEmpty) return;
    final entries = _pending.entries.toList();
    _pending.clear();
    for (final entry in entries) {
      if (!entry.value.isCompleted) {
        entry.value.complete({
          'id': entry.key,
          'ok': false,
          'errorType': 'WorkerClosed',
          'errorMessage': reason,
        });
      }
    }
  }
}

void _workerEntryPoint(SendPort mainSendPort) {
  final workerReceivePort = ReceivePort();
  mainSendPort.send(workerReceivePort.sendPort);

  final ctx = _WorkerExecutionContext();

  void sendResponse(Map<Object?, Object?> response) {
    try {
      mainSendPort.send(response);
    } catch (_) {}
  }

  workerReceivePort.listen((message) {
    if (message is! Map) return;
    final type = message['type'] as String?;
    if (type == 'dispose') {
      ctx.dispose();
      workerReceivePort.close();
      return;
    }
    if (type == 'cancel') {
      final id = message['id'];
      if (id != null) {
        final cancelled = ctx.cancelRequest(id);
        if (cancelled != null) {
          sendResponse(cancelled);
        }
      }
      return;
    }

    ctx.enqueueMessage(message, sendResponse);
  });
}

class _QueuedLowJob {
  final Map<Object?, Object?> message;
  final void Function(Map<Object?, Object?>) sendResponse;
  _QueuedLowJob(this.message, this.sendResponse);
}

class _WorkerExecutionContext {
  YoutubeExplode? _ytExplode;
  HttpClient? _httpClient;

  final Set<Object> _cancelledIds = <Object>{};
  final Map<Object, HttpClientRequest> _activeHttpRequests = {};
  final Queue<_QueuedLowJob> _lowQueue = Queue<_QueuedLowJob>();
  bool _lowJobRunning = false;

  static const int _maxLowQueueSize = 4;

  YoutubeExplode _getYoutubeExplode() {
    return _ytExplode ??= YoutubeExplode();
  }

  HttpClient _getHttpClient() {
    return _httpClient ??= (HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 45)
      ..maxConnectionsPerHost = 4
      ..autoUncompress = true);
  }

  /// Marks [id] cancelled, aborts any active HTTP request, and removes it if queued.
  Map<Object?, Object?>? cancelRequest(Object id) {
    _cancelledIds.add(id);
    while (_cancelledIds.length > 128) {
      _cancelledIds.remove(_cancelledIds.first);
    }
    try {
      _activeHttpRequests.remove(id)?.abort();
    } catch (_) {}

    _QueuedLowJob? removedJob;
    _lowQueue.removeWhere((job) {
      if (job.message['id'] == id) {
        removedJob = job;
        return true;
      }
      return false;
    });
    if (removedJob != null) {
      _cancelledIds.remove(id);
      return {
        'id': id,
        'ok': false,
        'errorType': 'Cancelled',
        'errorMessage': 'Request cancelled in queue',
      };
    }
    return null;
  }

  void enqueueMessage(
    Map<Object?, Object?> message,
    void Function(Map<Object?, Object?>) sendResponse,
  ) {
    final priority = message['priority'] as String? ?? 'high';
    if (priority != 'low') {
      unawaited(handleMessage(message).then(sendResponse));
      return;
    }

    while (_lowQueue.length >= _maxLowQueueSize) {
      final dropped = _lowQueue.removeFirst();
      dropped.sendResponse({
        'id': dropped.message['id'],
        'ok': false,
        'errorType': 'Cancelled',
        'errorMessage': 'Superseded by newer low-priority request',
      });
    }
    _lowQueue.addLast(_QueuedLowJob(message, sendResponse));
    _pumpLowQueue();
  }

  void _pumpLowQueue() {
    if (_lowJobRunning || _lowQueue.isEmpty) return;
    _lowJobRunning = true;
    final job = _lowQueue.removeFirst();
    unawaited(
      handleMessage(job.message).then((response) {
        job.sendResponse(response);
      }).whenComplete(() {
        _lowJobRunning = false;
        _pumpLowQueue();
      }),
    );
  }

  void dispose() {
    for (final req in _activeHttpRequests.values) {
      try {
        req.abort();
      } catch (_) {}
    }
    _activeHttpRequests.clear();
    _lowQueue.clear();
    _cancelledIds.clear();

    try {
      _ytExplode?.close();
    } catch (_) {}
    _ytExplode = null;

    try {
      _httpClient?.close(force: true);
    } catch (_) {}
    _httpClient = null;
  }

  Future<Map<Object?, Object?>> handleMessage(
    Map<Object?, Object?> message,
  ) async {
    final id = message['id'];
    final type = message['type'] as String?;
    if (id != null && _cancelledIds.remove(id)) {
      return {
        'id': id,
        'ok': false,
        'errorType': 'Cancelled',
        'errorMessage': 'Request cancelled',
      };
    }

    try {
      switch (type) {
        case 'direct':
          return await _handleDirect(id, message);
        case 'savetube':
          return await _handleSaveTube(id, message);
        case 'prewarm':
          return await _handlePrewarm(id, message);
        default:
          return {
            'id': id,
            'ok': false,
            'errorType': 'UnsupportedMessage',
            'errorMessage': 'Unknown worker message type: $type',
          };
      }
    } finally {
      if (id != null) {
        _cancelledIds.remove(id);
        _activeHttpRequests.remove(id);
      }
    }
  }

  Future<Map<Object?, Object?>> _handleDirect(
    Object? id,
    Map<Object?, Object?> message,
  ) async {
    final videoId = message['videoId'] as String? ?? '';
    final qualityIndex = (message['qualityIndex'] as num?)?.toInt() ??
        AudioQualityPreset.audiophile.index;
    final preferAac = message['preferAac'] == true;
    final timeoutMs = (message['timeoutMs'] as num?)?.toInt() ?? 10000;

    final quality = (qualityIndex >= 0 &&
            qualityIndex < AudioQualityPreset.values.length)
        ? AudioQualityPreset.values[qualityIndex]
        : AudioQualityPreset.audiophile;

    final clientLadder = [
      (client: YoutubeApiClient.visionos, requireWatchPage: false),
      (client: YoutubeApiClient.androidVr, requireWatchPage: false),
      (client: YoutubeApiClient.ios, requireWatchPage: false),
      (client: YoutubeApiClient.tv, requireWatchPage: true),
    ];

    final deadline = DateTime.now().add(Duration(milliseconds: timeoutMs));
    Object? lastError;

    for (int i = 0; i < clientLadder.length; i++) {
      final entry = clientLadder[i];
      final ytClient = entry.client;
      if (id != null && _cancelledIds.contains(id)) {
        return {
          'id': id,
          'ok': false,
          'errorType': 'Cancelled',
          'errorMessage': 'Request cancelled',
        };
      }

      final remaining = deadline.difference(DateTime.now());
      if (remaining.inMilliseconds < 500) {
        lastError ??= TimeoutException('Direct extraction deadline reached');
        break;
      }

      final hasMoreClients = i + 1 < clientLadder.length;
      final perClientTimeout = (hasMoreClients && remaining.inMilliseconds > 4500)
          ? const Duration(milliseconds: 4500)
          : remaining;

      try {
        final client = _getYoutubeExplode();
        final manifest = await client.videos.streams
            .getManifest(
              VideoId(videoId),
              ytClients: [ytClient],
              requireWatchPage: entry.requireWatchPage,
            )
            .timeout(perClientTimeout);

        if (id != null && _cancelledIds.contains(id)) {
          return {
            'id': id,
            'ok': false,
            'errorType': 'Cancelled',
            'errorMessage': 'Request cancelled',
          };
        }

        final streamInfo = AudioStreamSelector.selectStream(
          manifest,
          quality: quality,
          preferAac: preferAac,
        );

        return {
          'id': id,
          'ok': true,
          'url': streamInfo.url.toString(),
          'bitrateKbps': streamInfo.bitrate.kiloBitsPerSecond,
          'container': streamInfo.container.name,
          'audioCodec': streamInfo.audioCodec,
          'itag': streamInfo.tag,
        };
      } catch (e) {
        lastError = e;
        if (e is HttpClientClosedException ||
            e.toString().contains('HttpClientClosedException')) {
          try {
            _ytExplode?.close();
          } catch (_) {}
          _ytExplode = YoutubeExplode();
        }
        if (id != null && _cancelledIds.contains(id)) {
          return {
            'id': id,
            'ok': false,
            'errorType': 'Cancelled',
            'errorMessage': 'Request cancelled',
          };
        }
        // Only abort the remaining clients on genuine IP-wide blocks (bot check,
        // login gate, captcha, HTTP 429). A single client's 403 should fall
        // through to the next client in the ladder.
        if (isIpWideBlock(e)) {
          break;
        }
        if (deadline.difference(DateTime.now()).inMilliseconds <= 1000) {
          break;
        }
      }
    }

    return {
      'id': id,
      'ok': false,
      'errorType': (lastError ?? Exception('Direct extraction failed'))
          .runtimeType
          .toString(),
      'errorMessage': '${lastError ?? "Direct extraction failed"}',
    };
  }

  Future<Map<Object?, Object?>> _handleSaveTube(
    Object? id,
    Map<Object?, Object?> message,
  ) async {
    final baseUrl = message['baseUrl'] as String? ?? '';
    final videoId = message['videoId'] as String? ?? '';
    final timeoutMs = (message['timeoutMs'] as num?)?.toInt() ?? 28000;
    final deadline = DateTime.now().add(Duration(milliseconds: timeoutMs));

    final sep = baseUrl.contains('?') ? '&' : '?';
    final apiUri = Uri.parse(
      '$baseUrl${sep}url=https://youtu.be/${Uri.encodeComponent(videoId)}',
    );
    final client = _getHttpClient();

    for (int attempt = 1; attempt <= 2; attempt++) {
      if (id != null && _cancelledIds.contains(id)) {
        return {
          'id': id,
          'ok': false,
          'errorType': 'Cancelled',
          'errorMessage': 'Request cancelled',
        };
      }

      final remaining = deadline.difference(DateTime.now());
      if (remaining.inMilliseconds < 1000) {
        return {
          'id': id,
          'ok': false,
          'errorType': 'TimeoutException',
          'errorMessage': 'SaveTube deadline exceeded',
        };
      }

      try {
        final req = await client.getUrl(apiUri).timeout(remaining);
        if (id != null) {
          if (_cancelledIds.contains(id)) {
            req.abort();
            return {
              'id': id,
              'ok': false,
              'errorType': 'Cancelled',
              'errorMessage': 'Request cancelled',
            };
          }
          _activeHttpRequests[id] = req;
        }

        req.headers.set(HttpHeaders.userAgentHeader, _kBrowserUserAgent);
        req.headers.set(HttpHeaders.acceptHeader, 'application/json');

        final res = await req.close().timeout(remaining);
        if (id != null) {
          _activeHttpRequests.remove(id);
        }

        final isRetryableStatus = res.statusCode == 502 ||
            res.statusCode == 503 ||
            res.statusCode == 504 ||
            res.statusCode == 429;
        if (isRetryableStatus &&
            attempt == 1 &&
            deadline.difference(DateTime.now()) > const Duration(seconds: 5) &&
            !(id != null && _cancelledIds.contains(id))) {
          await res.drain<void>().timeout(const Duration(seconds: 2));
          await Future<void>.delayed(const Duration(milliseconds: 600));
          continue;
        }

        final body = await res
            .transform(utf8.decoder)
            .join()
            .timeout(deadline.difference(DateTime.now()));

        if (res.statusCode < 200 || res.statusCode >= 300) {
          final snippet = body.replaceAll(RegExp(r'\s+'), ' ').trim();
          final preview =
              snippet.length > 200 ? snippet.substring(0, 200) : snippet;
          return {
            'id': id,
            'ok': false,
            'statusCode': res.statusCode,
            'errorMessage': preview.isNotEmpty
                ? 'HTTP ${res.statusCode}: $preview'
                : 'HTTP ${res.statusCode}',
          };
        }

        return {
          'id': id,
          'ok': true,
          'statusCode': res.statusCode,
          'body': body,
        };
      } catch (e) {
        if (id != null) {
          _activeHttpRequests.remove(id);
        }
        if (id != null && _cancelledIds.contains(id)) {
          return {
            'id': id,
            'ok': false,
            'errorType': 'Cancelled',
            'errorMessage': 'Request cancelled',
          };
        }
        final isTransient = e is SocketException ||
            e is HandshakeException ||
            e is TimeoutException ||
            e is HttpException;
        if (isTransient &&
            attempt == 1 &&
            deadline.difference(DateTime.now()) > const Duration(seconds: 5)) {
          await Future<void>.delayed(const Duration(milliseconds: 600));
          continue;
        }
        return {
          'id': id,
          'ok': false,
          'errorType': e.runtimeType.toString(),
          'errorMessage': e.toString(),
        };
      }
    }

    return {
      'id': id,
      'ok': false,
      'errorMessage': 'SaveTube retry exhausted',
    };
  }

  Future<Map<Object?, Object?>> _handlePrewarm(
    Object? id,
    Map<Object?, Object?> message,
  ) async {
    final baseUrl = message['baseUrl'] as String? ?? '';
    try {
      final baseUri = Uri.parse(baseUrl);
      final warmUri = baseUri.replace(path: '/', query: '');
      final client = _getHttpClient();
      final req = await client
          .headUrl(warmUri)
          .timeout(const Duration(seconds: 3));
      req.headers.set(HttpHeaders.userAgentHeader, _kBrowserUserAgent);
      final res = await req.close().timeout(const Duration(seconds: 3));
      await res.drain<void>().timeout(const Duration(seconds: 2));
    } catch (_) {}
    return {'id': id, 'ok': true};
  }
}
