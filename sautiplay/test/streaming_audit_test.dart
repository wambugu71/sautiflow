import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sautiflow/sautiflow.dart';
import 'package:sautiplay/services/audio_hardware_inspector.dart';
import 'package:sautiplay/services/chromecast_service.dart';
import 'package:sautiplay/services/stream_resolver_worker.dart';
import 'package:sautiplay/services/newpipe_extractor_resolver.dart';
import 'package:sautiplay/streaming_service.dart';
import 'package:sautiplay/widgets/signal_path.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

void main() {
  group('StreamTelemetry native state parsing', () {
    test('maps native StreamState::Error (-1) to StreamPlaybackState.error', () {
      expect(
        StreamTelemetry.parseNativeState(-1),
        StreamPlaybackState.error,
      );
      const tel = StreamTelemetry(
        state: StreamPlaybackState.error,
        errorCode: 403,
        errorMessage: 'HTTP 403 Forbidden',
      );
      expect(tel.hasError, isTrue);
      expect(tel.errorMessage, 'HTTP 403 Forbidden');
    });

    test('maps 0..5 states accurately and falls back unknown to idle', () {
      expect(StreamTelemetry.parseNativeState(0), StreamPlaybackState.idle);
      expect(StreamTelemetry.parseNativeState(1), StreamPlaybackState.connecting);
      expect(StreamTelemetry.parseNativeState(2), StreamPlaybackState.buffering);
      expect(StreamTelemetry.parseNativeState(3), StreamPlaybackState.ready);
      expect(StreamTelemetry.parseNativeState(4), StreamPlaybackState.playing);
      expect(StreamTelemetry.parseNativeState(5), StreamPlaybackState.ended);
      expect(StreamTelemetry.parseNativeState(99), StreamPlaybackState.idle);
    });
  });

  group('StreamBufferProfile presets', () {
    test('ordered strictly from fastStart -> balanced -> highStability', () {
      expect(
        StreamBufferProfile.fastStart.prebufferMs <
            StreamBufferProfile.balanced.prebufferMs,
        isTrue,
      );
      expect(
        StreamBufferProfile.balanced.prebufferMs <
            StreamBufferProfile.highStability.prebufferMs,
        isTrue,
      );
      expect(
        StreamBufferProfile.highStability.ringDurationSec >=
            StreamBufferProfile.balanced.ringDurationSec,
        isTrue,
      );
    });
  });

  group('AudioStreamSelector preset selection', () {
    final mixedCandidates = [
      const StreamCandidate(index: 0, bitrateKbps: 50.0, isMp4OrAac: false), // Opus 249
      const StreamCandidate(index: 1, bitrateKbps: 48.0, isMp4OrAac: true),  // Low HE-AAC
      const StreamCandidate(index: 2, bitrateKbps: 72.0, isMp4OrAac: false), // Opus 250
      const StreamCandidate(index: 3, bitrateKbps: 96.0, isMp4OrAac: true),  // Mid AAC
      const StreamCandidate(index: 4, bitrateKbps: 128.0, isMp4OrAac: true), // AAC 140
      const StreamCandidate(index: 5, bitrateKbps: 160.0, isMp4OrAac: false), // Opus 251
    ];

    test('preferAac=false differentiates low/medium/high/audiophile', () {
      expect(
        AudioStreamSelector.selectCandidateIndex(
          mixedCandidates,
          quality: AudioQualityPreset.low,
          preferAac: false,
        ),
        1, // lowest bitrate (48k)
      );
      expect(
        AudioStreamSelector.selectCandidateIndex(
          mixedCandidates,
          quality: AudioQualityPreset.medium,
          preferAac: false,
        ),
        2, // 72k
      );
      expect(
        AudioStreamSelector.selectCandidateIndex(
          mixedCandidates,
          quality: AudioQualityPreset.high,
          preferAac: false,
        ),
        4, // 128k AAC (>=100k)
      );
      expect(
        AudioStreamSelector.selectCandidateIndex(
          mixedCandidates,
          quality: AudioQualityPreset.audiophile,
          preferAac: false,
        ),
        5, // 160k Opus
      );
    });

    test('high preset never chooses sub-100k MP4 over 160k Opus', () {
      final lowMp4PlusHighOpus = [
        const StreamCandidate(index: 0, bitrateKbps: 48.0, isMp4OrAac: true),
        const StreamCandidate(index: 1, bitrateKbps: 160.0, isMp4OrAac: false),
      ];
      expect(
        AudioStreamSelector.selectCandidateIndex(
          lowMp4PlusHighOpus,
          quality: AudioQualityPreset.high,
          preferAac: false,
        ),
        1,
      );
    });

    test('preferAac=true tiers medium vs high/audiophile across AAC pool', () {
      expect(
        AudioStreamSelector.selectCandidateIndex(
          mixedCandidates,
          quality: AudioQualityPreset.low,
          preferAac: true,
        ),
        1, // 48k AAC
      );
      expect(
        AudioStreamSelector.selectCandidateIndex(
          mixedCandidates,
          quality: AudioQualityPreset.medium,
          preferAac: true,
        ),
        3, // 96k AAC (not collapsed to 128k!)
      );
      expect(
        AudioStreamSelector.selectCandidateIndex(
          mixedCandidates,
          quality: AudioQualityPreset.high,
          preferAac: true,
        ),
        4, // 128k AAC
      );
    });
  });

  group('buildSignalPath network SwrContext metadata', () {
    test('reports Linear Phase (Kaiser) and 95.0% passband on network streams', () {
      final result = buildSignalPath(
        {
          'hardware': {'outputFormat': 0, 'bitDepth': 32},
          'fileType': 'OPUS',
          'isNetworkStream': true,
          'inputSampleRate': 44100,
          'inputBitDepth': 32,
          'engineSampleRate': 48000,
          'processingSampleRate': 48000,
          'processingChannels': 2,
          'outputSampleRate': 48000,
          'decoderSrcActive': true,
          'deviceSrcActive': false,
          'activeNodeMask': 0,
        },
        const AudioHardwareSpecs(
          deviceName: 'Speaker',
          deviceType: 'Built-in',
          backendName: 'WASAPI',
          sampleRate: 48000,
          channels: 2,
          bitDepth: 32,
          isFloat: true,
          isExclusiveMode: false,
          isDirectPcm: false,
          periodSizeFrames: 480,
          periodCount: 2,
          latencyMs: 10.0,
        ),
        activeDeviceType: 'Built-in',
        isCastingOut: false,
        castMode: CastAudioMode.dspProcessed,
        castMaxSampleRateHz: 96000,
      );

      final decSrc = result.nodes.firstWhere((n) => n.id == 'decoder_src');
      expect(decSrc.liveParams['Pipeline'], 'FFmpeg Decoder + SwrContext');
      expect(decSrc.liveParams['Phase'], 'Linear Phase (Kaiser)');
      expect(decSrc.liveParams['Passband'], '95.0%');
    });
  });

  group('parseSaveTubeResponse', () {
    test('parses valid SaveTube JSON payload with metadata and 25-min TTL', () {
      const sampleJson = '''
{
  "status": true,
  "creator": "Chamod Nimsara",
  "result": {
    "title": "Travis Scott - Days Before Rodeo: The Prayer (Official Audio)",
    "format": "mp3",
    "thumbnail": "https://i.ytimg.com/vi/Ew9L6nAKMis/maxresdefault.jpg",
    "duration": 202,
    "cached": false,
    "download_url": "https://cdn406.savetube.vip/media/Ew9L6nAKMis/travis-scott-days-before-rodeo-the-prayer-official-audio-128-ytshorts.savetube.me.mp3?t=20643624"
  }
}
''';
      final fixedNow = DateTime(2026, 12, 6, 3, 0, 0);
      final parsed = parseSaveTubeResponse(sampleJson, 'Ew9L6nAKMis', now: fixedNow);

      expect(parsed, isNotNull);
      expect(parsed!.videoId, 'Ew9L6nAKMis');
      expect(parsed.isFallback, isTrue);
      expect(parsed.sourceProvider, 'savetube');
      expect(parsed.container, 'mp3');
      expect(parsed.audioCodec, 'mp3');
      expect(parsed.bitrateKbps, 128.0);
      expect(parsed.durationSeconds, 202);
      expect(parsed.isRemoteCached, isFalse);
      expect(
        parsed.url,
        'https://cdn406.savetube.vip/media/Ew9L6nAKMis/travis-scott-days-before-rodeo-the-prayer-official-audio-128-ytshorts.savetube.me.mp3?t=20643624',
      );
      expect(parsed.expiresAt, fixedNow.add(const Duration(minutes: 25)));
    });

    test('rejects status: false, invalid URLs, or malformed JSON', () {
      expect(
        parseSaveTubeResponse('{"status":false,"result":{"download_url":"https://a.com/x.mp3"}}', 'id1'),
        isNull,
      );
      expect(
        parseSaveTubeResponse('{"status":true,"result":{"download_url":"not-a-url"}}', 'id1'),
        isNull,
      );
      expect(
        parseSaveTubeResponse('{"status":true,"result":{}}', 'id1'),
        isNull,
      );
      expect(parseSaveTubeResponse('{broken json', 'id1'), isNull);
    });
  });

  group('classifyDirectFailure', () {
    test('identifies hard blocks (bot gate, 403, 429) vs transient errors', () {
      expect(
        classifyDirectFailure(
          Exception("Sign in to confirm you're not a bot"),
        ),
        DirectFailureKind.hardBlock,
      );
      expect(
        classifyDirectFailure(
          RequestLimitExceededException('HTTP 429 Too Many Requests'),
        ),
        DirectFailureKind.hardBlock,
      );
      expect(
        classifyDirectFailure(
          'YoutubeExplodeException',
          'Video abc returned 403 (stream: 251)',
        ),
        DirectFailureKind.hardBlock,
      );
      expect(
        classifyDirectFailure(const SocketException('Failed host lookup')),
        DirectFailureKind.transient,
      );
      expect(
        classifyDirectFailure(TimeoutException('Timed out')),
        DirectFailureKind.transient,
      );
    });

    test('isIpWideBlock distinguishes IP blocks from single-client 403', () {
      expect(
        isIpWideBlock(Exception("Sign in to confirm you're not a bot")),
        isTrue,
      );
      expect(
        isIpWideBlock(RequestLimitExceededException('HTTP 429 Too Many Requests')),
        isTrue,
      );
      expect(
        isIpWideBlock(
          'YoutubeExplodeException',
          'Video abc returned 403 (stream: 251)',
        ),
        isFalse,
      );
    });
  });

  group('DirectExtractorCircuitBreaker', () {
    test('opens immediately on hardBlock and transitions open -> halfOpen -> closed', () {
      var now = DateTime(2026, 12, 6, 3, 0, 0);
      final breaker = DirectExtractorCircuitBreaker(now: () => now);

      expect(breaker.state, CircuitState.closed);
      breaker.recordFailure(DirectFailureKind.hardBlock);
      expect(breaker.state, CircuitState.open);
      expect(breaker.isOpen, isTrue);

      now = now.add(const Duration(minutes: 15));
      expect(breaker.state, CircuitState.halfOpen);

      breaker.recordSuccess();
      expect(breaker.state, CircuitState.closed);
      expect(breaker.isOpen, isFalse);
    });

    test('opens after 2 transient failures in 60s and backs off on halfOpen failure', () {
      var now = DateTime(2026, 12, 6, 3, 0, 0);
      final breaker = DirectExtractorCircuitBreaker(now: () => now);

      breaker.recordFailure(DirectFailureKind.transient);
      expect(breaker.state, CircuitState.closed);

      now = now.add(const Duration(seconds: 20));
      breaker.recordFailure(DirectFailureKind.transient);
      expect(breaker.state, CircuitState.open);

      now = now.add(const Duration(minutes: 10));
      expect(breaker.state, CircuitState.halfOpen);

      breaker.recordFailure(DirectFailureKind.transient);
      expect(breaker.state, CircuitState.open);
      // Backoff level doubled cooldown to 20 minutes
      now = now.add(const Duration(minutes: 19));
      expect(breaker.state, CircuitState.open);
      now = now.add(const Duration(minutes: 1));
      expect(breaker.state, CircuitState.halfOpen);
    });
  });

  group('computeDirectExpiry', () {
    test('parses expire query parameter minus 10m safety buffer', () {
      final now = DateTime.utc(2026, 12, 6, 3, 0, 0);
      final expireEpoch = now.add(const Duration(hours: 4)).millisecondsSinceEpoch ~/ 1000;
      final url = 'https://rr1---sn.googlevideo.com/videoplayback?expire=$expireEpoch&itag=251';

      final expiry = computeDirectExpiry(url, now: now);
      expect(
        expiry.toUtc(),
        now.add(const Duration(hours: 3, minutes: 50)),
      );
    });
  });

  group('NewPipeExtractor resolver mapping', () {
    NewPipeAudioStream audio({
      required String url,
      bool isUrl = true,
      String? deliveryMethod = 'PROGRESSIVE_HTTP',
      String? format,
      String? mimeType,
      int averageBitrate = 0,
      int bitrate = 0,
      int itag = -1,
      String? codec,
    }) {
      return NewPipeAudioStream(
        id: '1',
        url: url,
        isUrl: isUrl,
        deliveryMethod: deliveryMethod,
        format: format,
        mimeType: mimeType,
        averageBitrate: averageBitrate,
        bitrate: bitrate,
        codec: codec,
        itag: itag,
      );
    }

    NewPipeStreamInfo streamInfo(List<NewPipeAudioStream> audioStreams) {
      return NewPipeStreamInfo(
        id: 'Ew9L6nAKMis',
        name: 'Test Song',
        originalUrl: 'https://www.youtube.com/watch?v=Ew9L6nAKMis',
        url: 'https://www.youtube.com/watch?v=Ew9L6nAKMis',
        serviceName: 'YouTube',
        audioStreams: audioStreams,
      );
    }

    test('newPipeTargetUrl accepts raw video ids and full multi-site URLs', () {
      expect(
        newPipeTargetUrl('Ew9L6nAKMis'),
        'https://www.youtube.com/watch?v=Ew9L6nAKMis',
      );
      expect(
        newPipeTargetUrl(' https://youtu.be/Ew9L6nAKMis '),
        'https://youtu.be/Ew9L6nAKMis',
      );
      expect(
        newPipeTargetUrl('https://soundcloud.com/artist/track'),
        'https://soundcloud.com/artist/track',
      );
    });

    test('bitrate normalization handles kbps and bps payloads', () {
      expect(
        normalizeNewPipeBitrateKbps(
          audio(url: 'https://media.example/a', averageBitrate: 128),
        ),
        128.0,
      );
      expect(
        normalizeNewPipeBitrateKbps(
          audio(url: 'https://media.example/a', averageBitrate: 128000),
        ),
        128.0,
      );
      expect(
        normalizeNewPipeBitrateKbps(
          audio(url: 'https://media.example/a', bitrate: 160),
        ),
        160.0,
      );
      expect(
        normalizeNewPipeBitrateKbps(
          audio(url: 'https://media.example/a', bitrate: 160000),
        ),
        160.0,
      );
      expect(
        normalizeNewPipeBitrateKbps(audio(url: 'https://media.example/a')),
        0,
      );
    });

    test('container mapping matches cached-download vocabulary', () {
      expect(
        normalizeNewPipeContainer(
          audio(url: 'https://media.example/a', format: 'MPEG-4', codec: 'mp4a.40.2'),
        ),
        'mp4',
      );
      expect(
        normalizeNewPipeContainer(
          audio(url: 'https://media.example/a', format: 'M4A'),
        ),
        'mp4',
      );
      expect(
        normalizeNewPipeContainer(
          audio(url: 'https://media.example/a', format: 'WEBM', codec: 'opus'),
        ),
        'webm',
      );
      expect(
        normalizeNewPipeContainer(
          audio(url: 'https://media.example/a', format: 'MP3'),
        ),
        'mp3',
      );
      expect(
        normalizeNewPipeContainer(
          audio(url: 'https://media.example/a', format: 'OGG'),
        ),
        'ogg',
      );
      expect(
        normalizeNewPipeContainer(
          audio(url: 'https://media.example/a', codec: 'mp4a'),
        ),
        'mp4',
      );
      expect(
        normalizeNewPipeContainer(audio(url: 'https://media.example/a')),
        'webm',
      );
    });

    test('maps StreamInfo honoring quality and skips invalid or non-URL/DASH streams', () {
      final info = streamInfo([
        audio(
          url: 'not-a-url',
          format: 'WEBM',
          codec: 'opus',
          averageBitrate: 160,
          itag: 251,
        ),
        audio(
          url: 'https://media.example/manifest.mpd',
          isUrl: false,
          deliveryMethod: 'DASH',
          format: 'WEBM',
          codec: 'opus',
          averageBitrate: 320,
          itag: 251,
        ),
        audio(
          url: 'https://media.example/opus.webm',
          format: 'WEBM',
          codec: 'opus',
          averageBitrate: 160,
          itag: 251,
        ),
        audio(
          url: 'https://media.example/aac.m4a',
          format: 'MPEG-4',
          codec: 'mp4a.40.2',
          averageBitrate: 128000,
          itag: 140,
        ),
      ]);

      final high = mapNewPipeStreamInfo(
        info,
        videoId: 'Ew9L6nAKMis',
        quality: AudioQualityPreset.high,
        preferAac: false,
      );
      expect(high.ok, isTrue);
      expect(high.url, 'https://media.example/aac.m4a');
      expect(high.container, 'mp4');
      expect(high.audioCodec, 'mp4a.40.2');
      expect(high.bitrateKbps, 128.0);
      expect(high.itag, 140);

      final audiophile = mapNewPipeStreamInfo(
        info,
        videoId: 'Ew9L6nAKMis',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
      );
      expect(audiophile.ok, isTrue);
      expect(audiophile.url, 'https://media.example/opus.webm');
      expect(audiophile.container, 'webm');
      expect(audiophile.bitrateKbps, 160.0);
      expect(audiophile.itag, 251);
    });

    test('no playable audio streams returns typed failure', () {
      final response = mapNewPipeStreamInfo(
        streamInfo([audio(url: 'not-a-url', format: 'WEBM')]),
        videoId: 'Ew9L6nAKMis',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
      );
      expect(response.ok, isFalse);
      expect(response.errorType, 'NoAudioStreamsException');
    });

    test('mapped NewPipe platform errors classify into breaker buckets', () {
      expect(
        classifyDirectFailure(mapNewPipePlatformErrorType('re_captcha'), 'challenge'),
        DirectFailureKind.hardBlock,
      );
      expect(
        classifyDirectFailure(mapNewPipePlatformErrorType('network'), 'offline'),
        DirectFailureKind.transient,
      );
      expect(
        classifyDirectFailure('ExtractorTimeoutException', 'timed out'),
        DirectFailureKind.transient,
      );
      expect(
        classifyDirectFailure('MissingPluginException', 'not registered'),
        DirectFailureKind.transient,
      );
      expect(
        classifyDirectFailure(mapNewPipePlatformErrorType('not_found'), 'gone'),
        DirectFailureKind.unavailable,
      );
      expect(
        classifyDirectFailure(mapNewPipePlatformErrorType('content_not_available'), 'age'),
        DirectFailureKind.unavailable,
      );
      expect(
        classifyDirectFailure(mapNewPipePlatformErrorType('invalid_argument'), 'bad'),
        DirectFailureKind.unavailable,
      );
      expect(
        classifyDirectFailure(mapNewPipePlatformErrorType('extraction'), 'parse failed'),
        DirectFailureKind.unavailable,
      );
    });
  });

  group('NewPipeExtractorResolver MethodChannel bridge', () {
    const channel = MethodChannel(kNewPipeExtractorChannel);
    late Future<Object?> Function(MethodCall call) handler;
    var calls = 0;

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      calls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls++;
        if (call.method == 'init') return true;
        return handler(call);
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    Map<String, Object?> streamPayload() => {
          'id': 'Ew9L6nAKMis',
          'serviceName': 'YouTube',
          'audioStreams': [
            {
              'id': '1',
              'url': 'https://media.example/opus.webm',
              'isUrl': true,
              'deliveryMethod': 'PROGRESSIVE_HTTP',
              'format': 'WEBM',
              'averageBitrate': 160,
              'codec': 'opus',
              'itag': 251,
            },
          ],
        };

    test('maps native payload and typed platform errors', () async {
      handler = (call) async => streamPayload();
      final resolver = NewPipeExtractorResolver();

      final ok = await resolver.resolve(
        videoId: 'Ew9L6nAKMis',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
        timeout: const Duration(seconds: 2),
      );
      expect(ok.ok, isTrue);
      expect(ok.url, 'https://media.example/opus.webm');
      expect(ok.container, 'webm');
      expect(ok.audioCodec, 'opus');
      expect(ok.bitrateKbps, 160.0);
      expect(ok.itag, 251);
      expect(calls, 2); // init + getStreamInfo

      handler = (call) async =>
          throw PlatformException(code: 're_captcha', message: 'challenge');
      final blocked = await resolver.resolve(
        videoId: 'Ew9L6nAKMis',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
        timeout: const Duration(seconds: 2),
      );
      expect(blocked.ok, isFalse);
      expect(blocked.errorType, 'ReCaptchaException');
      expect(
        classifyDirectFailure(blocked.errorType ?? '', blocked.errorMessage),
        DirectFailureKind.hardBlock,
      );

      handler = (call) async =>
          throw PlatformException(code: 'network', message: 'offline');
      final network = await resolver.resolve(
        videoId: 'Ew9L6nAKMis',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
        timeout: const Duration(seconds: 2),
      );
      expect(network.ok, isFalse);
      expect(network.errorType, 'NetworkException');
      expect(
        classifyDirectFailure(network.errorType ?? '', network.errorMessage),
        DirectFailureKind.transient,
      );
    });

    test('times out slow native extraction and reports ExtractorTimeoutException', () async {
      handler = (call) async {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        return streamPayload();
      };
      final resolver = NewPipeExtractorResolver();

      final response = await resolver.resolve(
        videoId: 'Ew9L6nAKMis',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
        timeout: const Duration(milliseconds: 30),
      );
      expect(response.ok, isFalse);
      expect(response.errorType, 'ExtractorTimeoutException');
      expect(
        classifyDirectFailure(response.errorType ?? '', response.errorMessage),
        DirectFailureKind.transient,
      );
      // Let the mocked native call settle before the binding is torn down.
      await Future<void>.delayed(const Duration(milliseconds: 140));
    });

    test('pre-cancelled token avoids the native channel', () async {
      handler = (call) async => streamPayload();
      final resolver = NewPipeExtractorResolver();
      final token = StreamCancelToken()..cancel();

      final response = await resolver.resolve(
        videoId: 'Ew9L6nAKMis',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
        timeout: const Duration(seconds: 2),
        cancelToken: token,
      );
      expect(response.ok, isFalse);
      expect(response.isCancelled, isTrue);
      expect(calls, 0);
    });

    test('cancellation during extraction discards the late native result', () async {
      final called = Completer<void>();
      final release = Completer<void>();
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      handler = (call) async {
        if (!called.isCompleted) called.complete();
        await release.future;
        return streamPayload();
      };
      final resolver = NewPipeExtractorResolver();
      final token = StreamCancelToken();

      final future = resolver.resolve(
        videoId: 'Ew9L6nAKMis',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
        timeout: const Duration(seconds: 2),
        cancelToken: token,
      );
      await called.future;
      token.cancel();
      release.complete();

      final response = await future;
      expect(response.ok, isFalse);
      expect(response.isCancelled, isTrue);
    });
  });

  group('StreamingService SaveTube integration (mock HttpServer)', () {
    late HttpServer server;
    late int requestCount;
    late List<Uri> requestedUris;

    setUp(() async {
      requestCount = 0;
      requestedUris = [];
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((HttpRequest req) async {
        requestCount++;
        requestedUris.add(req.uri);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'status': true,
          'creator': 'Chamod Nimsara',
          'result': {
            'title': 'Test Song',
            'format': 'mp3',
            'thumbnail': 'https://i.ytimg.com/vi/Ew9L6nAKMis/maxresdefault.jpg',
            'duration': 202,
            'cached': true,
            'download_url':
                'https://cdn406.savetube.vip/media/Ew9L6nAKMis/test-128-ytshorts.savetube.me.mp3?t=20643624',
          },
        }));
        await req.response.close();
      });

      StreamingService.clearCache();
      StreamingService.resetCircuitBreaker();
      StreamingService.fallbackEndpointOverride =
          'http://127.0.0.1:${server.port}/download';
      StreamingService.hostedFallbackEnabledOverride = true;
      StreamingService.directResolverOverride = null;
      StreamingService.newpipeResolverOverride = null;
      StreamingService.androidPlatformOverride = null;
      StreamResolverWorker.useDirectInProcessForTest = false;
    });

    tearDown(() async {
      StreamingService.fallbackEndpointOverride = null;
      StreamingService.hostedFallbackEnabledOverride = null;
      StreamingService.directResolverOverride = null;
      StreamingService.newpipeResolverOverride = null;
      StreamingService.androidPlatformOverride = null;
      StreamingService.dispose();
      await server.close(force: true);
    });

    test('forceFallback formats youtu.be query, caches result, and coalesces concurrent calls', () async {
      final results = await Future.wait([
        StreamingService.resolveStreamDetailed(
          'Ew9L6nAKMis',
          quality: AudioQualityPreset.audiophile,
          preferAac: false,
          forceFallback: true,
        ),
        StreamingService.resolveStreamDetailed(
          'Ew9L6nAKMis',
          quality: AudioQualityPreset.audiophile,
          preferAac: false,
          forceFallback: true,
        ),
      ]);

      expect(requestCount, 1);
      expect(requestedUris.single.path, '/download');
      expect(
        requestedUris.single.queryParameters['url'],
        'https://youtu.be/Ew9L6nAKMis',
      );
      expect(results[0], isNotNull);
      expect(results[0]!.sourceProvider, 'savetube');
      expect(results[0]!.isFallback, isTrue);
      expect(results[0]!.isRemoteCached, isTrue);
      expect(results[1]?.url, results[0]!.url);

      // Subsequent call hits LRU cache with zero extra HTTP requests
      final cached = await StreamingService.resolveStreamDetailed(
        'Ew9L6nAKMis',
        quality: AudioQualityPreset.low,
        preferAac: true,
        forceFallback: true,
      );
      expect(cached?.fromCache, isTrue);
      expect(requestCount, 1);
    });

    test('direct bot-block trips circuit breaker, falls back to SaveTube, and skips direct on next track', () async {
      int directCalls = 0;
      StreamingService.directResolverOverride = ({
        required String videoId,
        required AudioQualityPreset quality,
        required bool preferAac,
        required Duration timeout,
      }) async {
        directCalls++;
        return const WorkerDirectResponse(
          ok: false,
          errorType: 'VideoUnplayableException',
          errorMessage: "Sign in to confirm you're not a bot",
        );
      };

      final first = await StreamingService.resolveStreamDetailed(
        'Ew9L6nAKMis',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
      );
      expect(directCalls, 1);
      expect(first, isNotNull);
      expect(first!.sourceProvider, 'savetube');
      expect(StreamingService.isDirectCircuitOpen, isTrue);

      final second = await StreamingService.resolveStreamDetailed(
        'dQw4w9WgXcQ',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
      );
      expect(directCalls, 1);
      expect(second, isNotNull);
      expect(second!.sourceProvider, 'savetube');
      expect(StreamingService.isDirectCircuitOpen, isTrue);
      expect(requestCount, 2);
    });

    test('direct-only playback can recover during cooldown', () async {
      StreamingService.hostedFallbackEnabledOverride = false;
      StreamingService.circuitBreaker.recordFailure(DirectFailureKind.hardBlock);
      var attempts = 0;
      StreamingService.directResolverOverride = ({
        required String videoId,
        required AudioQualityPreset quality,
        required bool preferAac,
        required Duration timeout,
      }) async {
        attempts++;
        expect(timeout, const Duration(seconds: 5));
        if (attempts == 1) {
          return const WorkerDirectResponse(ok: false, errorMessage: 'HTTP 403');
        }
        return const WorkerDirectResponse(
          ok: true,
          url: 'https://rr1---sn.googlevideo.com/videoplayback?itag=251',
        );
      };

      Future<StreamResolutionResult?> resolve({bool interactive = true}) =>
          StreamingService.resolveStreamDetailed(
            'OhAAXFCGikg',
            quality: AudioQualityPreset.audiophile,
            preferAac: false,
            interactive: interactive,
          );

      expect(await resolve(interactive: false), isNull);
      expect(attempts, 0);
      expect(await resolve(), isNull);
      expect(StreamingService.isDirectCircuitOpen, isTrue);
      expect(StreamingService.lastDiagnosticMessage, contains('HTTP 403'));
      expect((await resolve())?.isFallback, isFalse);
      expect(StreamingService.isDirectCircuitOpen, isFalse);
      expect(attempts, 2);
      expect(requestCount, 0);
    });

    test('Android chain falls through from youtube_explode to newpipe without SaveTube', () async {
      StreamingService.androidPlatformOverride = true;
      var directCalls = 0;
      var npCalls = 0;
      StreamingService.directResolverOverride = ({
        required String videoId,
        required AudioQualityPreset quality,
        required bool preferAac,
        required Duration timeout,
      }) async {
        directCalls++;
        return const WorkerDirectResponse(
          ok: false,
          errorType: 'VideoUnplayableException',
          errorMessage: "Sign in to confirm you're not a bot",
        );
      };
      StreamingService.newpipeResolverOverride = ({
        required String videoId,
        required AudioQualityPreset quality,
        required bool preferAac,
        required Duration timeout,
      }) async {
        npCalls++;
        return const WorkerDirectResponse(
          ok: true,
          url: 'https://media.example/newpipe.m4a?expire=1',
          bitrateKbps: 128.0,
          container: 'mp4',
          audioCodec: 'mp4a.40.2',
          itag: 140,
        );
      };

      final result = await StreamingService.resolveStreamDetailed(
        'Ew9L6nAKMis',
        quality: AudioQualityPreset.high,
        preferAac: true,
        interactive: false,
      );

      expect(directCalls, 1);
      expect(npCalls, 1);
      expect(requestCount, 0);
      expect(result, isNotNull);
      expect(result!.sourceProvider, 'newpipe');
      expect(result.isFallback, isFalse);
      expect(result.url, 'https://media.example/newpipe.m4a?expire=1');
      expect(result.container, 'mp4');
      expect(result.audioCodec, 'mp4a.40.2');
      expect(result.bitrateKbps, 128.0);
      expect(result.itag, 140);
      expect(StreamingService.circuitBreaker.isOpen, isTrue);
      expect(StreamingService.newpipeCircuitBreaker.isOpen, isFalse);
      expect(StreamingService.isDirectCircuitOpen, isFalse);
    });

    test('Android chain skips youtube_explode when its breaker is open', () async {
      StreamingService.androidPlatformOverride = true;
      StreamingService.circuitBreaker.recordFailure(DirectFailureKind.hardBlock);
      var directCalls = 0;
      var npCalls = 0;
      StreamingService.directResolverOverride = ({
        required String videoId,
        required AudioQualityPreset quality,
        required bool preferAac,
        required Duration timeout,
      }) async {
        directCalls++;
        return const WorkerDirectResponse(
          ok: true,
          url: 'https://media.example/should-not-run.webm',
        );
      };
      StreamingService.newpipeResolverOverride = ({
        required String videoId,
        required AudioQualityPreset quality,
        required bool preferAac,
        required Duration timeout,
      }) async {
        npCalls++;
        return const WorkerDirectResponse(
          ok: true,
          url: 'https://media.example/np.webm?itag=251',
          bitrateKbps: 160.0,
          container: 'webm',
          audioCodec: 'opus',
          itag: 251,
        );
      };

      final result = await StreamingService.resolveStreamDetailed(
        'Ew9L6nAKMis',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
        interactive: false,
      );

      expect(directCalls, 0);
      expect(npCalls, 1);
      expect(requestCount, 0);
      expect(result?.sourceProvider, 'newpipe');
      expect(result?.isFallback, isFalse);
      expect(StreamingService.circuitBreaker.isOpen, isTrue);
      expect(StreamingService.newpipeCircuitBreaker.isOpen, isFalse);
      expect(StreamingService.isDirectCircuitOpen, isFalse);
    });

    test('Android chain falls back to SaveTube when both direct engines fail', () async {
      StreamingService.androidPlatformOverride = true;
      var directCalls = 0;
      var npCalls = 0;
      StreamingService.directResolverOverride = ({
        required String videoId,
        required AudioQualityPreset quality,
        required bool preferAac,
        required Duration timeout,
      }) async {
        directCalls++;
        return const WorkerDirectResponse(
          ok: false,
          errorType: 'ReCaptchaException',
          errorMessage: 'captcha',
        );
      };
      StreamingService.newpipeResolverOverride = ({
        required String videoId,
        required AudioQualityPreset quality,
        required bool preferAac,
        required Duration timeout,
      }) async {
        npCalls++;
        return const WorkerDirectResponse(
          ok: false,
          errorType: 'ReCaptchaException',
          errorMessage: 'captcha',
        );
      };

      final result = await StreamingService.resolveStreamDetailed(
        'Ew9L6nAKMis',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
        interactive: false,
      );

      expect(directCalls, 1);
      expect(npCalls, 1);
      expect(requestCount, 1);
      expect(result, isNotNull);
      expect(result!.sourceProvider, 'savetube');
      expect(result.isFallback, isTrue);
      expect(StreamingService.circuitBreaker.isOpen, isTrue);
      expect(StreamingService.newpipeCircuitBreaker.isOpen, isTrue);
      expect(StreamingService.isDirectCircuitOpen, isTrue);
      expect(StreamingService.directCircuitState, CircuitState.open);

      // Subsequent tracks skip both open engines and route straight to SaveTube.
      final second = await StreamingService.resolveStreamDetailed(
        'dQw4w9WgXcQ',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
        interactive: false,
      );
      expect(second?.sourceProvider, 'savetube');
      expect(directCalls, 1);
      expect(npCalls, 1);
      expect(requestCount, 2);
    });

    test('non-Android chain never invokes newpipe', () async {
      StreamingService.androidPlatformOverride = false;
      var directCalls = 0;
      var npCalls = 0;
      StreamingService.directResolverOverride = ({
        required String videoId,
        required AudioQualityPreset quality,
        required bool preferAac,
        required Duration timeout,
      }) async {
        directCalls++;
        return const WorkerDirectResponse(
          ok: false,
          errorType: 'ReCaptchaException',
          errorMessage: 'captcha',
        );
      };
      StreamingService.newpipeResolverOverride = ({
        required String videoId,
        required AudioQualityPreset quality,
        required bool preferAac,
        required Duration timeout,
      }) async {
        npCalls++;
        return const WorkerDirectResponse(
          ok: true,
          url: 'https://media.example/np.webm',
        );
      };

      final result = await StreamingService.resolveStreamDetailed(
        'Ew9L6nAKMis',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
        interactive: false,
      );

      expect(
        StreamingService.activeDirectProviders,
        const [DirectProvider.youtubeExplode],
      );
      expect(directCalls, 1);
      expect(npCalls, 0);
      expect(requestCount, 1);
      expect(result?.sourceProvider, 'savetube');
      expect(StreamingService.newpipeCircuitBreaker.isOpen, isFalse);
    });

    test('cancel during Android chain prevents newpipe and breaker mutation', () async {
      StreamingService.androidPlatformOverride = true;
      final token = StreamCancelToken();
      final started = Completer<void>();
      final release = Completer<void>();
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      var npCalls = 0;
      StreamingService.directResolverOverride = ({
        required String videoId,
        required AudioQualityPreset quality,
        required bool preferAac,
        required Duration timeout,
      }) async {
        if (!started.isCompleted) started.complete();
        await release.future;
        return const WorkerDirectResponse(
          ok: true,
          url: 'https://media.example/slow.webm',
        );
      };
      StreamingService.newpipeResolverOverride = ({
        required String videoId,
        required AudioQualityPreset quality,
        required bool preferAac,
        required Duration timeout,
      }) async {
        npCalls++;
        return const WorkerDirectResponse(
          ok: true,
          url: 'https://media.example/np.webm',
        );
      };

      final future = StreamingService.resolveStreamDetailed(
        'Ew9L6nAKMis',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
        interactive: false,
        cancelToken: token,
      );
      await started.future;
      token.cancel();
      release.complete();

      final result = await future;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(result, isNull);
      expect(npCalls, 0);
      expect(requestCount, 0);
      expect(StreamingService.circuitBreaker.isOpen, isFalse);
      expect(StreamingService.newpipeCircuitBreaker.isOpen, isFalse);
    });

    test('reportPlaybackFailure targets the failing direct provider breaker on Android', () {
      StreamingService.androidPlatformOverride = true;
      StreamingService.reportPlaybackFailure(
        'vid-np',
        wasFallback: false,
        errorCode: 403,
        sourceProvider: 'newpipe',
      );
      expect(StreamingService.newpipeCircuitBreaker.isOpen, isTrue);
      expect(StreamingService.circuitBreaker.isOpen, isFalse);
      expect(StreamingService.isDirectCircuitOpen, isFalse);

      StreamingService.reportPlaybackFailure(
        'vid-ye',
        wasFallback: false,
        errorCode: 403,
      );
      expect(StreamingService.circuitBreaker.isOpen, isTrue);
      expect(StreamingService.isDirectCircuitOpen, isTrue);
      expect(StreamingService.directCircuitState, CircuitState.open);
    });

    test('reportPlaybackFailure treats non-403/429 errors as transient before opening breaker', () {
      StreamingService.resetCircuitBreaker();
      StreamingService.reportPlaybackFailure('vid1', wasFallback: false, errorCode: -1);
      expect(StreamingService.isDirectCircuitOpen, isFalse);

      // Second transient failure trips the breaker
      StreamingService.reportPlaybackFailure('vid2', wasFallback: false, errorCode: -1);
      expect(StreamingService.isDirectCircuitOpen, isTrue);
    });

    test('reportPlaybackFailure evicts cache and trips circuit breaker on direct failure', () async {
      StreamingService.directResolverOverride = ({
        required String videoId,
        required AudioQualityPreset quality,
        required bool preferAac,
        required Duration timeout,
      }) async {
        return const WorkerDirectResponse(
          ok: true,
          url: 'https://rr1---sn.googlevideo.com/videoplayback?itag=251',
          bitrateKbps: 160.0,
          container: 'webm',
          audioCodec: 'opus',
          itag: 251,
        );
      };

      final direct = await StreamingService.resolveStreamDetailed(
        'Ew9L6nAKMis',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
      );
      expect(direct?.isFallback, isFalse);
      expect(StreamingService.isDirectCircuitOpen, isFalse);

      StreamingService.reportPlaybackFailure('Ew9L6nAKMis', wasFallback: false, errorCode: 403);
      expect(StreamingService.isDirectCircuitOpen, isTrue);

      final recovered = await StreamingService.resolveStreamDetailed(
        'Ew9L6nAKMis',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
        forceFallback: true,
      );
      expect(recovered, isNotNull);
      expect(recovered!.sourceProvider, 'savetube');
      expect(requestCount, 1);
    });

    test('StreamCancelToken cancels slow request cleanly without tripping circuit breaker', () async {
      final token = StreamCancelToken();
      StreamingService.directResolverOverride = ({
        required String videoId,
        required AudioQualityPreset quality,
        required bool preferAac,
        required Duration timeout,
      }) async {
        await Future<void>.delayed(const Duration(seconds: 2));
        return const WorkerDirectResponse(
          ok: true,
          url: 'https://rr1---sn.googlevideo.com/videoplayback?itag=251',
        );
      };

      final future = StreamingService.resolveStreamDetailed(
        'Ew9L6nAKMis',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
        cancelToken: token,
      );

      await Future<void>.delayed(const Duration(milliseconds: 20));
      token.cancel();

      final res = await future;
      expect(res, isNull);
      expect(StreamingService.isDirectCircuitOpen, isFalse);
    });

    test('SaveTube 502/504 transient error retries automatically and succeeds on 2nd attempt', () async {
      int retryHits = 0;
      final retryServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => retryServer.close(force: true));
      retryServer.listen((HttpRequest req) async {
        retryHits++;
        if (retryHits == 1) {
          req.response.statusCode = HttpStatus.badGateway;
          req.response.write('Bad Gateway');
          await req.response.close();
          return;
        }
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'status': true,
          'result': {
            'format': 'mp3',
            'duration': 202,
            'cached': false,
            'download_url':
                'https://cdn406.savetube.vip/media/Ew9L6nAKMis/test-128-ytshorts.savetube.me.mp3?t=1',
          },
        }));
        await req.response.close();
      });

      StreamingService.fallbackEndpointOverride =
          'http://127.0.0.1:${retryServer.port}/download';

      final res = await StreamingService.resolveStreamDetailed(
        'Ew9L6nAKMis',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
        forceFallback: true,
      );
      expect(retryHits, 2);
      expect(res, isNotNull);
      expect(res!.sourceProvider, 'savetube');
    });

    test('negative cache short-circuits unavailable + status:false tracks and evictFromCache clears it', () async {
      int negHits = 0;
      final negServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => negServer.close(force: true));
      negServer.listen((HttpRequest req) async {
        negHits++;
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentType = ContentType.json;
        req.response.write('{"status":false}');
        await req.response.close();
      });

      int directCalls = 0;
      StreamingService.fallbackEndpointOverride =
          'http://127.0.0.1:${negServer.port}/download';
      StreamingService.directResolverOverride = ({
        required String videoId,
        required AudioQualityPreset quality,
        required bool preferAac,
        required Duration timeout,
      }) async {
        directCalls++;
        return const WorkerDirectResponse(
          ok: false,
          errorType: 'VideoUnavailableException',
          errorMessage: 'Video unavailable',
        );
      };

      final first = await StreamingService.resolveStreamDetailed(
        'deadVideo01',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
        interactive: false,
      );
      expect(first, isNull);
      expect(directCalls, 1);
      expect(negHits, 1);

      // Second call within 45s should hit negative cache with 0 network calls
      final second = await StreamingService.resolveStreamDetailed(
        'deadVideo01',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
        interactive: false,
      );
      expect(second, isNull);
      expect(directCalls, 1);
      expect(negHits, 1);

      // Evicting clears negative cache
      StreamingService.evictFromCache('deadVideo01');
      final third = await StreamingService.resolveStreamDetailed(
        'deadVideo01',
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
        interactive: false,
      );
      expect(third, isNull);
      expect(directCalls, 2);
      expect(negHits, 2);
    });

    test('downloadAudioStreamToFile returns null immediately when direct circuit is open', () async {
      StreamingService.circuitBreaker.recordFailure(DirectFailureKind.hardBlock);
      expect(StreamingService.isDirectCircuitOpen, isTrue);

      final tmp = File('${Directory.systemTemp.path}${Platform.pathSeparator}sautiplay_dl_skip_test.tmp');
      final container = await StreamingService.downloadAudioStreamToFile(
        videoId: 'Ew9L6nAKMis',
        targetFile: tmp,
        quality: AudioQualityPreset.audiophile,
        preferAac: false,
      );
      expect(container, isNull);
      expect(tmp.existsSync(), isFalse);
    });
  });
}
