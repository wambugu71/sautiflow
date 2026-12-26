import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:dart_ytmusic_api/dart_ytmusic_api.dart'; // Added
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'database/app_database.dart';
import 'models/track_metadata.dart';
import 'database/migration_helper.dart';
import 'database/preferences_store.dart';
import 'package:showcaseview/showcaseview.dart';
import 'package:flutter_m3shapes_extended/flutter_m3shapes_extended.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sautiflow/sautiflow.dart';
import 'services/app_theme_service.dart';
import 'services/artwork_theme_service.dart';
import 'services/track_artwork_service.dart';
import 'widgets/album_art_search_dialog.dart';
import 'services/file_deletion_helper.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalMaterialLocalizations;
import 'services/app_locale_service.dart';
import 'services/proximity_gesture_service.dart';
import 'l10n/app_strings.dart';

import 'album_detail_screen.dart'; // For TrackInfo
import 'effects_screen.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'eq_screen.dart';
import 'isolate_player.dart';
import 'artist_profile_screen.dart';
import 'mini_player.dart';
import 'models/cached_stream_item.dart';
import 'models/liked_song.dart';
import 'models/recently_played_track.dart';
import 'now_playing_screen.dart';
import 'recently_played_screen.dart';
import 'services/app_state_service.dart';
import 'services/audio_output_target_resolver.dart';
import 'services/cached_stream_service.dart';
import 'services/lastfm_service.dart';
import 'services/liked_songs_service.dart';
import 'services/recently_played_service.dart';
import 'settings_screen.dart';
import 'shimmer_mini_player.dart';
import 'widgets/app_showcase.dart';
import 'widgets/sauti_icons.dart';
import 'package:sautiplay/services/chromecast_service.dart';
import 'package:sautiplay/services/dlna_service.dart';
import 'package:sautiplay/services/dlna_renderer_service.dart';
import 'package:sautiplay/services/local_media_server.dart';
import 'services/ftp_service.dart';
import 'services/audio_hardware_inspector.dart';
import 'services/app_update_service.dart';
import 'services/projectm_preset_manager.dart';
import 'streaming_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DatabaseMigrationHelper.migrateIfNeeded();
  ArtworkThemeService.instance.attachDatabase(AppDatabase.instance);
  await LikedSongsService.instance.init();
  unawaited(ProjectMPresetManager.instance.initialize());
  // Metadata God removed in favor of audiotags
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('[flutter-error] ${details.exceptionAsString()}');
    if (details.stack != null) {
      debugPrint('${details.stack}');
    }
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('[platform-error] $error');
    debugPrint('$stack');
    return false;
  };

  runApp(const DemoApp());
}

// ─── App root ─────────────────────────────────────────────────────────────────
class DemoApp extends StatefulWidget {
  const DemoApp({super.key});

  @override
  State<DemoApp> createState() => _DemoAppState();
}

class _DemoAppState extends State<DemoApp> with SingleTickerProviderStateMixin {
  late final AnimationController _themeAnimController;
  AppThemeData _currentThemeData = AppThemeService.themes.first;
  AppThemeData _fromThemeData = AppThemeService.themes.first;
  AppThemeData _toThemeData = AppThemeService.themes.first;
  Shapes _albumArtShape = Shapes.slanted;
  bool _useM3EAlbumArtShape = false;
  String _fontFamily = 'System';
  bool _useM3ETypography = true;
  double _fontRond = 0.0;
  double _bodyFontRond = 0.0;
  Locale? _locale;
  StreamSubscription<AppThemeId>? _themeSub;
  StreamSubscription<Shapes>? _shapeSub;
  StreamSubscription<bool>? _useM3EShapeSub;
  StreamSubscription<String>? _fontFamilySub;
  StreamSubscription<bool>? _useM3ETypographySub;
  StreamSubscription<double>? _fontRondSub;
  StreamSubscription<double>? _bodyFontRondSub;
  StreamSubscription<Locale?>? _localeSub;

  @override
  void initState() {
    super.initState();
    _themeAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    )..addListener(() {
        final t = Curves.easeInOutCubic.transform(_themeAnimController.value);
        setState(() {
          _currentThemeData =
              AppThemeData.lerp(_fromThemeData, _toThemeData, t);
        });
      });

    _loadTheme();
    _loadLocale();
    _themeSub = AppThemeService.instance.themeChanged.stream.listen((id) {
      if (mounted) {
        final target = AppThemeService.instance.currentData;
        if (target.id == _toThemeData.id &&
            target.hasSameColors(_toThemeData)) {
          return;
        }
        final reduceMotion =
            MediaQuery.maybeDisableAnimationsOf(context) ?? false;
        if (reduceMotion) {
          _themeAnimController.stop();
          setState(() {
            _fromThemeData = target;
            _toThemeData = target;
            _currentThemeData = target;
          });
          return;
        }
        _fromThemeData = _currentThemeData;
        _toThemeData = target;
        _themeAnimController.forward(from: 0.0);
      }
    });
    _shapeSub =
        AppThemeService.instance.albumArtShapeChanged.stream.listen((shape) {
      if (mounted) {
        setState(() {
          _albumArtShape = shape;
        });
      }
    });
    _useM3EShapeSub = AppThemeService.instance.useM3EAlbumArtShapeChanged.stream
        .listen((enabled) {
      if (mounted) {
        setState(() {
          _useM3EAlbumArtShape = enabled;
        });
      }
    });
    _fontFamilySub = AppThemeService.instance.fontFamilyChanged.stream
        .listen((family) {
      if (mounted) {
        setState(() {
          _fontFamily = family;
        });
      }
    });
    _useM3ETypographySub = AppThemeService.instance.useM3ETypographyChanged.stream
        .listen((enabled) {
      if (mounted) {
        setState(() {
          _useM3ETypography = enabled;
        });
      }
    });
    _fontRondSub = AppThemeService.instance.fontRondChanged.stream
        .listen((rond) {
      if (mounted) {
        setState(() {
          _fontRond = rond;
        });
      }
    });
    _bodyFontRondSub = AppThemeService.instance.bodyFontRondChanged.stream
        .listen((bodyRond) {
      if (mounted) {
        setState(() {
          _bodyFontRond = bodyRond;
        });
      }
    });
    _localeSub = AppLocaleService.instance.localeChanged.stream.listen((loc) {
      if (mounted) {
        setState(() {
          _locale = loc;
        });
      }
    });
  }

  Future<void> _loadTheme() async {
    await AppThemeService.instance.loadTheme();
    if (mounted) {
      setState(() {
        _toThemeData = AppThemeService.instance.currentData;
        _fromThemeData = _toThemeData;
        _currentThemeData = _toThemeData;
        _albumArtShape = AppThemeService.instance.albumArtShape;
        _useM3EAlbumArtShape = AppThemeService.instance.useM3EAlbumArtShape;
        _fontFamily = AppThemeService.instance.fontFamily;
        _useM3ETypography = AppThemeService.instance.useM3ETypography;
        _fontRond = AppThemeService.instance.fontRond;
        _bodyFontRond = AppThemeService.instance.bodyFontRond;
      });
    }
  }

  Future<void> _loadLocale() async {
    await AppLocaleService.instance.loadLocale();
    if (mounted) {
      setState(() {
        _locale = AppLocaleService.instance.currentLocale;
      });
    }
  }

  @override
  void dispose() {
    _themeAnimController.dispose();
    _themeSub?.cancel();
    _shapeSub?.cancel();
    _useM3EShapeSub?.cancel();
    _fontFamilySub?.cancel();
    _useM3ETypographySub?.cancel();
    _fontRondSub?.cancel();
    _bodyFontRondSub?.cancel();
    _localeSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppThemeProvider(
      themeData: _currentThemeData,
      albumArtShape: _albumArtShape,
      useM3EAlbumArtShape: _useM3EAlbumArtShape,
      fontFamily: _fontFamily,
      useM3ETypography: _useM3ETypography,
      fontRond: _fontRond,
      bodyFontRond: _bodyFontRond,
      child: M3EMaterialApp(
        title: 'SautiPlay',
        data: _currentThemeData.toM3EThemeData(
          fontFamily: _fontFamily,
          rond: _fontRond,
          bodyRond: _bodyFontRond,
          useM3ETypography: _useM3ETypography,
        ),
        autoTheming: false,
        dynamicColoring: false,
        drawUnderSystemBars: false,
        theme: _currentThemeData.toThemeData(
          fontFamily: _fontFamily,
          rond: _fontRond,
          bodyRond: _bodyFontRond,
          useM3ETypography: _useM3ETypography,
        ),
        themeAnimationDuration: Duration.zero,
        locale: _locale,
        supportedLocales: const [
          Locale('en'),
          Locale('sw'),
          Locale('am'),
        ],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        // ignore: deprecated_member_use
        appBuilder: (context, child) => MaterialUiCompatibilityBridge(
          child: child ?? const SizedBox.shrink(),
        ),
        home: const PlayerShell(),
      ),
    );
  }
}

enum EqScreenMode {
  multibandEq('Enable Multiband EQ'),
  mixEq('Enable Mix EQ');

  const EqScreenMode(this.label);
  final String label;
}

class PlayerShell extends StatefulWidget {
  const PlayerShell({super.key});

  @override
  State<PlayerShell> createState() => _PlayerShellState();
}

class _PlayerShellState extends State<PlayerShell> with WidgetsBindingObserver {
  final IsolateAudioPlayer _player = IsolateAudioPlayer();

  final ValueNotifier<PlayerStatus> _status = ValueNotifier(
    const PlayerStatus(
      positionSeconds: 0,
      durationSeconds: 0,
      isPlaying: false,
      currentIndex: -1,
      playlistCount: 0,
      shuffleEnabled: false,
      loopMode: LoopMode.off,
    ),
  );
  final ValueNotifier<TrackMetadata> _metadata = ValueNotifier(
    const TrackMetadata('Unknown Artist', null),
  );

  final List<AudioSource> _playlist = <AudioSource>[];
  final List<TrackInfo> _currentUiQueue = <TrackInfo>[];
  final List<String> _logs = <String>[];
  final ValueNotifier<int> _logUpdateCounter = ValueNotifier(0);
  int _tabIndex = 0;
  int _lastSavedIndex = -1;
  bool _lastPlayingState = false;

  // Metadata mapping for online tracks stored in local temporary files
  final Map<Uri, TrackInfo> _onlineTrackMetadata = {};
  final Map<Uri, StreamResolutionResult> _resolvedStreamInfo = {};

  bool _nativeNetworkStreamingSupported = false;
  bool _allowInvalidTlsForDownloads = false;
  int _lastPublishedNowPlayingIndex = -1;
  String? _lastPublishedNowPlayingUri;
  int _lastPublishedDurationSecs = 0;
  int _nowPlayingPublishGeneration = 0;
  int _playbackSessionId = 0;
  int _metadataRequestId = 0;
  bool _isArtworkFetchPending = false;
  AppThemeId _lastObservedThemeId = AppThemeService.instance.current;
  StreamSubscription<AppThemeId>? _themeModeSub;

  // FTP Background Downloading State
  List<FtpFileEntry> _pendingFtpDownloads = [];
  FtpConfig? _activeFtpConfig;
  bool _isFtpDownloading = false;
  bool _isLoading = false; // Added loading state for miniplayer
  bool _isPlayerBuffering = false;

  StreamSubscription? _statusSubscription;
  StreamSubscription? _logSubscription;
  StreamSubscription? _replayGainSubscription;
  StreamSubscription<AudioFocusSettings>? _audioFocusSubscription;
  StreamSubscription? _bufferingSubscription;
  StreamSubscription<StreamTelemetry>? _telemetrySubscription;
  StreamSubscription<String>? _streamingLogSubscription;
  StreamSubscription<AudioHardwareSpecs>? _hardwareSubscription;
  final Set<String> _retriedStreamVideoIds = <String>{};
  String _lastLoggedStreamError = '';

  final List<double> _eqFrequencies = const [
    31.25,
    62.5,
    125,
    250,
    500,
    1000,
    2000,
    4000,
    8000,
    16000
  ];

  AudioFormat _outputFormat = AudioFormat.f32;
  int _outputSampleRate = 0; // 0=Native
  ResolvedOutputTarget? _lastResolvedOutputTarget;
  String? _lastPushedHwCapSignature;
  int _outputChannels = 2; // Stereo
  bool _crossfadeEnabled = false;
  int _crossfadeDurationMs = 250;

  bool _exclusiveMode = false;

  bool _wasCastOutputActive = false;
  int? _savedPreCastOutputRate;
  String? _lastCastSyncKey;
  int _castSyncGeneration = 0;

  void _onCastOutputConfigChanged() {
    if (!mounted) return;
    final chromecast = ChromecastService.instance;
    final dlna = DlnaService.instance;

    // Keep Chromecast and DLNA mutually exclusive when either connects.
    if (chromecast.activeDevice != null && dlna.activeRenderer != null) {
      dlna.setActiveRenderer(null);
      return;
    }

    if (chromecast.activeDevice == null && dlna.activeRenderer == null) {
      if (_wasCastOutputActive) {
        _restoreLocalAfterCast();
      }
      return;
    }

    final idx = _status.value.currentIndex;
    if (idx < 0 || idx >= _playlist.length) {
      if (!_wasCastOutputActive) {
        _savedPreCastOutputRate = _outputSampleRate;
        _wasCastOutputActive = true;
        _player.setLocalOutputMuted(true);
      }
      return;
    }

    final source = _playlist[idx];
    final meta = _metadata.value;
    final durSecs = _durationFromSource(source);
    final castTitle = (meta.title != null && meta.title!.isNotEmpty)
        ? meta.title!
        : _cleanCastTitle(_nameFromSource(source));
    unawaited(_syncActiveCastOutput(
      source: source,
      title: castTitle,
      artist: meta.artist,
      album: meta.album ?? '',
      artworkBytes: meta.albumArt,
      durationSeconds: durSecs != null && durSecs > 0 ? durSecs.toDouble() : null,
    ));
  }

  void _retriggerLiveCastOnSeek() {
    if (!mounted) return;
    if (ChromecastService.instance.activeDevice == null &&
        DlnaService.instance.activeRenderer == null) {
      return;
    }
    final idx = _status.value.currentIndex;
    if (idx < 0 || idx >= _playlist.length) return;
    final source = _playlist[idx];
    final meta = _metadata.value;
    final durSecs = _durationFromSource(source);
    final castTitle = (meta.title != null && meta.title!.isNotEmpty)
        ? meta.title!
        : _cleanCastTitle(_nameFromSource(source));
    Future.delayed(const Duration(milliseconds: 80), () {
      if (!mounted) return;
      _player.flushCastPcmTap();
      unawaited(_syncActiveCastOutput(
        source: source,
        title: castTitle,
        artist: meta.artist,
        album: meta.album ?? '',
        artworkBytes: meta.albumArt,
        durationSeconds:
            durSecs != null && durSecs > 0 ? durSecs.toDouble() : null,
        force: true,
      ));
    });
  }

  void _restoreLocalAfterCast() {
    _castSyncGeneration++;
    _wasCastOutputActive = false;
    _lastCastSyncKey = null;
    LocalMediaServer.instance.stopLiveWavStream();
    _player.setCastPcmTap(enabled: false);
    _player.setLocalOutputMuted(false);

    final restoreRate = _savedPreCastOutputRate;
    _savedPreCastOutputRate = null;
    if (restoreRate != null && restoreRate > 0) {
      _player.setOutputSampleRate(restoreRate);
    } else if (_outputSampleRate > 0) {
      _player.setOutputSampleRate(_outputSampleRate);
    } else {
      _player.setOutputSampleRate(0);
    }
  }

  static String _cleanCastTitle(String raw) {
    final trimmed = raw.trim();
    final dot = trimmed.lastIndexOf('.');
    if (dot > 0 && trimmed.length - dot <= 6) {
      final ext = trimmed.substring(dot + 1).toLowerCase();
      const audioExts = {
        'flac', 'wav', 'mp3', 'm4a', 'mp4', 'aac', 'ogg', 'opus',
        'wv', 'ape', 'tak', 'mpc', 'aif', 'aiff', 'dsf', 'dff', 'wma',
      };
      if (audioExts.contains(ext)) {
        return trimmed.substring(0, dot);
      }
    }
    return trimmed;
  }

  Future<void> _syncActiveCastOutput({
    required AudioSource source,
    required String title,
    required String artist,
    String album = '',
    Uint8List? artworkBytes,
    double? durationSeconds,
    bool force = false,
  }) async {
    final chromecast = ChromecastService.instance;
    final dlna = DlnaService.instance;
    final activeCast = chromecast.activeDevice;
    final activeDlna = dlna.activeRenderer;
    if (activeCast == null && activeDlna == null) {
      if (_wasCastOutputActive) {
        _restoreLocalAfterCast();
      }
      return;
    }

    if (!_wasCastOutputActive) {
      _savedPreCastOutputRate = _outputSampleRate;
      _wasCastOutputActive = true;
    }
    _player.setLocalOutputMuted(true);

    final mode = chromecast.audioMode;
    final ceilingRate = chromecast.maxSampleRate.hz;
    final targetKey = activeCast != null
        ? 'cast:${activeCast.id}'
        : 'dlna:${activeDlna!.name}';
    final syncKey =
        '$targetKey|${mode.name}|$ceilingRate|${source.uri}|${source.clipStart?.inMilliseconds ?? 0}';
    if (!force && syncKey == _lastCastSyncKey) {
      return;
    }
    _lastCastSyncKey = syncKey;
    final gen = ++_castSyncGeneration;

    LocalMediaServer.instance.setArtworkBytes(artworkBytes);
    final artworkUrl = await LocalMediaServer.instance.ensureArtworkUrl();
    if (!mounted || gen != _castSyncGeneration) return;

    int srcSampleRate = 48000;
    int srcBitDepth = 16;
    int srcChannels = _outputChannels > 0 ? _outputChannels : 2;
    bool srcIsFloat = false;
    String? srcFormatName;

    final filePath =
        source.uri.scheme == 'file' ? _safeFilePathFromUri(source.uri) : null;
    bool gotFileInfo = false;
    if (filePath != null) {
      final stripped = CueVirtualPath.strip(filePath);
      final info = await _player.inspectFile(stripped);
      if (!mounted || gen != _castSyncGeneration) return;
      if (info != null) {
        gotFileInfo = true;
        if (info['sampleRate'] is int && (info['sampleRate'] as int) > 0) {
          srcSampleRate = info['sampleRate'] as int;
        }
        if (info['bitDepth'] is int && (info['bitDepth'] as int) > 0) {
          srcBitDepth = info['bitDepth'] as int;
        }
        if (info['channels'] is int && (info['channels'] as int) > 0) {
          srcChannels = info['channels'] as int;
        }
        srcIsFloat = info['isFloat'] == true;
        srcFormatName = info['formatName'] as String?;
      }
    }
    if (!gotFileInfo) {
      try {
        final ps = await _player.getPipelineState();
        if (!mounted || gen != _castSyncGeneration) return;
        if (ps.inputSampleRate > 0) srcSampleRate = ps.inputSampleRate;
        if (ps.inputChannels > 0) srcChannels = ps.inputChannels;
      } catch (_) {}
    }

    final isChromecast = activeCast != null;
    final DlnaRendererCapabilities? dlnaCaps = activeDlna != null
        ? await dlna.fetchRendererCapabilities(activeDlna)
        : null;
    if (!mounted || gen != _castSyncGeneration) return;

    final int effectiveCeilingRate =
        (dlnaCaps != null && dlnaCaps.maxSampleRateHz() != null)
            ? math.min(ceilingRate, dlnaCaps.maxSampleRateHz()!)
            : ceilingRate;
    final bool dlnaSupportsDirectMime = activeDlna == null ||
        dlnaCaps == null ||
        !dlnaCaps.isKnown ||
        filePath == null ||
        dlnaCaps.supportsMime(
            LocalMediaServer.mimeTypeForPathOrExt(CueVirtualPath.strip(filePath)));

    final canDirect = filePath != null &&
        mode == CastAudioMode.bitPerfect &&
        dlnaSupportsDirectMime &&
        ChromecastService.canPassThroughDirectly(
          uri: source.uri,
          isClipped: source.isClipped,
          sampleRate: srcSampleRate,
          bitDepth: srcBitDepth,
          isFloat: srcIsFloat,
          ceilingRate: effectiveCeilingRate,
          isChromecast: isChromecast,
          formatName: srcFormatName,
        );

    if (canDirect) {
      LocalMediaServer.instance.stopLiveWavStream();
      _player.setCastPcmTap(enabled: false);
      final stripped = CueVirtualPath.strip(filePath);
      final castUrl = await LocalMediaServer.instance.serveFile(stripped);
      if (!mounted || gen != _castSyncGeneration || castUrl == null) return;

      if (activeCast != null) {
        final mime = LocalMediaServer.mimeTypeForPathOrExt(stripped);
        await chromecast.castMedia(
          url: castUrl,
          contentType: mime,
          title: title,
          artist: artist,
          album: album.isNotEmpty ? album : null,
          artworkUrl: artworkUrl,
          durationSeconds: durationSeconds,
          isLiveStream: false,
          startPositionSeconds: math.max(0.0, _status.value.positionSeconds),
        );
      } else if (activeDlna != null) {
        final mime = LocalMediaServer.mimeTypeForPathOrExt(stripped);
        await dlna.castAudioUrl(
          renderer: activeDlna,
          audioUrl: castUrl,
          title: title,
          artist: artist,
          album: album,
          artworkUrl: artworkUrl,
          durationSeconds: durationSeconds,
          mimeType: mime,
          isLiveStream: false,
        );
      }
      return;
    }

    // 24-bit / up-to-192 kHz LPCM WAV or DLNA LPCM stream (With DSP Present, or
    // Bit-Perfect fallback for DSD / 32-bit float / >ceiling / CUE / unsupported).
    final targetSr = ChromecastService.resolveCastTargetSampleRate(
      srcSampleRate,
      effectiveCeilingRate,
    );
    final targetCh = _outputChannels > 0 ? _outputChannels : srcChannels;
    final bypassDsp = mode == CastAudioMode.bitPerfect;
    final liveFormat = activeDlna != null
        ? (dlnaCaps?.preferredLiveFormat() ?? LiveCastStreamFormat.wav24)
        : LiveCastStreamFormat.wav24;

    _player.setCastPcmTap(enabled: true, bypassDsp: bypassDsp);
    _player.setOutputSampleRate(targetSr);
    _player.flushCastPcmTap();
    // Give the player isolate a moment to arm the tap & apply targetSr
    // before the renderer opens the live HTTP stream.
    await Future.delayed(const Duration(milliseconds: 60));
    if (!mounted || gen != _castSyncGeneration) return;

    final liveUrl = await LocalMediaServer.instance.serveLive24BitWav(
      engineAddress: _player.engineAddress,
      sampleRate: targetSr,
      channels: targetCh,
      isPlaying: () => _status.value.isPlaying,
      format: liveFormat,
    );
    if (!mounted || gen != _castSyncGeneration || liveUrl == null) return;

    if (activeCast != null) {
      await chromecast.castMedia(
        url: liveUrl,
        contentType: 'audio/wav',
        title: title,
        artist: artist,
        album: album.isNotEmpty ? album : null,
        artworkUrl: artworkUrl,
        isLiveStream: true,
      );
    } else if (activeDlna != null) {
      final String liveMime;
      final String? protoOverride;
      switch (liveFormat) {
        case LiveCastStreamFormat.wav24:
          liveMime = 'audio/wav';
          protoOverride =
              'http-get:*:audio/wav:DLNA.ORG_OP=00;DLNA.ORG_CI=1;DLNA.ORG_FLAGS=01700000000000000000000000000000';
        case LiveCastStreamFormat.lpcm24:
          liveMime = 'audio/L24;rate=$targetSr;channels=$targetCh';
          protoOverride =
              'http-get:*:audio/L24;rate=$targetSr;channels=$targetCh:DLNA.ORG_PN=LPCM;DLNA.ORG_OP=00;DLNA.ORG_CI=1;DLNA.ORG_FLAGS=01700000000000000000000000000000';
        case LiveCastStreamFormat.lpcm16:
          liveMime = 'audio/L16;rate=$targetSr;channels=$targetCh';
          protoOverride =
              'http-get:*:audio/L16;rate=$targetSr;channels=$targetCh:DLNA.ORG_PN=LPCM;DLNA.ORG_OP=00;DLNA.ORG_CI=1;DLNA.ORG_FLAGS=01700000000000000000000000000000';
      }
      await dlna.castAudioUrl(
        renderer: activeDlna,
        audioUrl: liveUrl,
        title: title,
        artist: artist,
        album: album,
        artworkUrl: artworkUrl,
        durationSeconds: durationSeconds,
        mimeType: liveMime,
        protocolInfoOverride: protoOverride,
        isLiveStream: true,
      );
    }
  }

  bool _analyzerEnabled = true;
  String _analyzerType = 'bar';
  int _analyzerSampleSize = 1024;
  String _analyzerWindowType = 'hann';
  bool _analyzerAutoFit = true;
  bool _analyzerShowGrids = true;
  bool _analyzerLogScale = true;
  String _spectrumStyle = 'minimal';

  int _lastPlaybackTrackIndex = -1;
  double _lastPlaybackMaxPosition = 0.0;
  double _lastPlaybackDuration = 0.0;
  AudioSource? _lastPlaybackSource;
  final Set<String> _cachedTrackIdsThisSession = <String>{};
  DateTime? _lastOfflineSnackBarTime;
  int _lastQueueSaveTimeMs = 0;
  bool _permissionCheckInFlight = false;
  bool _recheckedNotificationOnPlayback = false;

  void _showOfflineSnackBar({String? message, bool important = false}) {
    if (!mounted) return;
    final now = DateTime.now();
    if (!important &&
        _lastOfflineSnackBarTime != null &&
        now.difference(_lastOfflineSnackBarTime!).inSeconds < 10) {
      return; // Debounce routine connectivity notices
    }
    _lastOfflineSnackBarTime = now;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              important ? Icons.error_outline_rounded : Icons.wifi_off_rounded,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message ?? 'No internet connection. Reconnect to resume streaming.',
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ],
        ),
        duration: Duration(seconds: important ? 5 : 4),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // Showcase Keys for Feature Tour
  final GlobalKey _homeTabKey = GlobalKey();
  final GlobalKey _libraryTabKey = GlobalKey();
  final GlobalKey _effectsTabKey = GlobalKey();
  final GlobalKey _effectsKnobKey = GlobalKey();
  final GlobalKey _miniPlayerKey = GlobalKey();
  final GlobalKey _settingsTabKey = GlobalKey();
  final GlobalKey<LibraryScreenState> _libraryScreenKey = GlobalKey<LibraryScreenState>();
  int _librarySubTabIndex = 0;

  void _goToLibraryTracks() {
    setState(() {
      _tabIndex = 1;
      _librarySubTabIndex = 1;
    });
    _libraryScreenKey.currentState?.switchToTab(1);
  }

  BuildContext? _showcaseContext;

  Future<void> _checkAndShowOnboarding({bool force = false}) async {
    final prefs = PreferencesStore.instance;
    final done = prefs.getBool('showcase_completed') ?? false;
    if ((!done || force) && _showcaseContext != null) {
      if (mounted) {
        ShowCaseWidget.of(_showcaseContext!).startShowCase([
          _homeTabKey,
          _libraryTabKey,
          _effectsTabKey,
          _effectsKnobKey,
          _settingsTabKey,
        ]);
        await prefs.setBool('showcase_completed', true);
      }
    }
  }

  Future<void> _checkAppUpdateOnLaunch() async {
    final prefs = PreferencesStore.instance;
    final showcaseDone = prefs.getBool('showcase_completed') ?? false;
    // Allow cold-start UI animations and audio hardware detection to settle smoothly
    await Future.delayed(Duration(milliseconds: showcaseDone ? 2500 : 8000));
    if (!mounted) return;
    await AppUpdateService.instance.checkOnLaunch(context);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tabIndex = PreferencesStore.instance.getInt('app_main_tab_index', defaultValue: 0)!;

    // Initialize the engine with defaults
    _player.init(enableSystemAudio: true);
    _player.onToggleFavorite = _handleNotificationToggleFavorite;
    LikedSongsService.instance.likedSongsNotifier.addListener(_syncNotificationFavoriteStatus);

    // Initialize proximity wave gestures for hands-free track navigation
    ProximityGestureService.instance.init(
      onNext: () {
        if (_currentUiQueue.isNotEmpty) {
          _handleNextTrack();
        }
      },
      onPrevious: () {
        if (_currentUiQueue.isNotEmpty) {
          _player.previous();
        }
      },
      onGestureAction: (action) {
        final label = action == ProximityGestureAction.nextTrack
            ? 'Next song'
            : 'Previous song';
        _logs.insert(0, '[gesture] Proximity wave: $label');
      },
      statusStream: _player.statusStream,
    );

    // Initialize the multiband EQ (safe to call even if unnecessary, but good practice)
    _player.initMultibandEq(_eqFrequencies);
    _nativeNetworkStreamingSupported = _player.isNetworkStreamingSupported();
    _logs.insert(
      0,
      _nativeNetworkStreamingSupported
          ? '[init] Native URL byte-streaming: enabled'
          : '[init] Native URL byte-streaming: disabled (download fallback for URLs)',
    );
    final initErr = _player.getLastError();
    if (initErr.isNotEmpty) {
      _logs.insert(0, '[init] $initErr');
    }
    _statusSubscription = _player.statusStream.listen((s) {
      // Save position periodically (every ~3s) or immediately on state/track change
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final songChanged = s.currentIndex != _lastSavedIndex;
      final playStateChanged = s.isPlaying != _lastPlayingState;
      final intervalElapsed = s.isPlaying && (nowMs - _lastQueueSaveTimeMs >= 3000);

      if (songChanged || playStateChanged || intervalElapsed) {
        _lastQueueSaveTimeMs = nowMs;
        _lastSavedIndex = s.currentIndex;
        _lastPlayingState = s.isPlaying;
        AppStateService.instance.saveQueue(
          tracks: _currentUiQueue.map((t) => t.toJson()).toList(),
          index: s.currentIndex,
          positionMs: (s.positionSeconds * 1000).toInt(),
        );
      }

      _handleTrackPlaybackProgress(s);
      _status.value = s;
      _publishNowPlayingFromStatus(s);
    });
    _logSubscription = _player.logStream.listen((line) {
      _logs.insert(0, '[${DateTime.now().toIso8601String()}] $line');
      if (_logs.length > 200) {
        _logs.removeRange(200, _logs.length);
      }
      _logUpdateCounter.value++;
    });
    _bufferingSubscription = _player.bufferingStream.listen((buffering) {
      if (mounted && _isPlayerBuffering != buffering) {
        setState(() => _isPlayerBuffering = buffering);
      }
    });
    _telemetrySubscription = _player.streamTelemetryStream.listen((tel) {
      if (!mounted) return;
      if (tel.state == StreamPlaybackState.error || tel.errorCode != 0) {
        final detailMsg =
            tel.errorMessage.isNotEmpty ? ' - ${tel.errorMessage}' : '';
        final errMsg =
            'Stream playback failed (code ${tel.errorCode}$detailMsg)';
        final rawIdx = _status.value.currentIndex;
        final idx = (rawIdx >= 0 && rawIdx < _playlist.length)
            ? rawIdx
            : (_playlist.isNotEmpty ? 0 : -1);
        final curSource =
            (idx >= 0 && idx < _playlist.length) ? _playlist[idx] : null;
        final track =
            (curSource != null ? _onlineTrackMetadata[curSource.uri] : null) ??
                ((idx >= 0 && idx < _currentUiQueue.length)
                    ? _currentUiQueue[idx]
                    : null);
        final errKey = '${track?.videoId ?? curSource?.uri}_$errMsg';
        if (_lastLoggedStreamError != errKey) {
          _lastLoggedStreamError = errKey;
          _logs.insert(0, '[stream-error] $errMsg');
          _logUpdateCounter.value++;
          if (track != null && track.videoId.isNotEmpty) {
            unawaited(_recoverFromStreamError(
              track,
              idx,
              errorCode: tel.errorCode,
            ));
          }
        }
      } else if (tel.state == StreamPlaybackState.playing ||
          tel.state == StreamPlaybackState.ready) {
        _lastLoggedStreamError = '';
        _retriedStreamVideoIds.clear();
      }
    });

    _hardwareSubscription =
        AudioHardwareInspector.hardwareStream(_player).listen((specs) {
      if (!mounted) return;
      _syncEngineToHardwareSpecs(specs);
    });

    ChromecastService.instance.addListener(_onCastOutputConfigChanged);
    DlnaService.instance.addListener(_onCastOutputConfigChanged);
    ChromecastService.instance.onLiveTapSeek = (_) => _retriggerLiveCastOnSeek();
    DlnaService.instance.onLiveTapSeek = (_) => _retriggerLiveCastOnSeek();

    if (Platform.isAndroid) {
      unawaited(_ensureNotificationPermission());
    }

    // Load persisted app state (settings, queue, etc.)
    unawaited(_loadAppState());
    LastFmService.instance.init();
    LastFmService.instance.logStream.listen((line) {
      _logs.insert(0, '[${DateTime.now().toIso8601String()}] $line');
      if (_logs.length > 200) {
        _logs.removeRange(200, _logs.length);
      }
      _logUpdateCounter.value++;
    });
    _streamingLogSubscription = StreamingService.logStream.listen((line) {
      if (!mounted) return;
      _logs.insert(0, '[${DateTime.now().toIso8601String()}] $line');
      if (_logs.length > 200) {
        _logs.removeRange(200, _logs.length);
      }
      _logUpdateCounter.value++;
    });

    _metadata.addListener(_applyReplayGain);
    _metadata.addListener(_extractArtworkTheme);
    _lastObservedThemeId = AppThemeService.instance.current;
    _themeModeSub = AppThemeService.instance.themeChanged.stream.listen((id) {
      if (!mounted) return;
      if (id == AppThemeId.dynamicAlbumArt &&
          _lastObservedThemeId != AppThemeId.dynamicAlbumArt) {
        _extractArtworkTheme();
        final idx = _status.value.currentIndex;
        if (idx >= 0) {
          unawaited(_prefetchUpcomingArtworkThemes(idx));
        }
      }
      _lastObservedThemeId = id;
    });
    _replayGainSubscription =
        AppStateService.instance.replayGainChanged.stream.listen((_) {
      _applyReplayGain();
    });
    _audioFocusSubscription = AppStateService
        .instance.audioFocusSettingsChanged.stream
        .listen((settings) {
      _player.updateAudioFocusSettings(settings);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkAndShowOnboarding();
      _checkAppUpdateOnLaunch();
    });

    // DLNA receiver (act as a cast target for other devices)
    unawaited(_initDlnaRenderer());
  }

  void _syncEngineToHardwareSpecs(AudioHardwareSpecs specs) {
    final isCasting = ChromecastService.instance.activeDevice != null ||
        DlnaService.instance.activeRenderer != null;
    if (isCasting) return;

    // Skip pushing Flutter-side capability guesses when USB Direct kernel-bypass is active;
    // AndroidUsbDacSink already populates exact UAC1/UAC2 descriptor rates directly in C++.
    if (!specs.isUsbDirectBypass) {
      final int nativeRate = specs.isBluetooth && (specs.btSampleRate ?? 0) > 0
          ? specs.btSampleRate!
          : specs.sampleRate;
      final String capSignature =
          '$nativeRate|${specs.bitDepth}|${specs.isFixedClock}|${specs.isBluetooth}|${specs.directMultiRate}|${specs.supportedSampleRates.join(",")}';
      if (capSignature != _lastPushedHwCapSignature) {
        _lastPushedHwCapSignature = capSignature;
        _player.setHardwareOutputCapabilities(
          nativeSampleRate: nativeRate,
          maxBitDepth: specs.bitDepth,
          isFixedClock: specs.isFixedClock,
          isBluetooth: specs.isBluetooth,
          directMultiRate: specs.directMultiRate,
          supportedRates: specs.supportedSampleRates,
        );
      }
    }

    if (!Platform.isAndroid) return;
    // Do not fight USB Direct kernel-bypass driver which manages its own UAC2 stream.
    if (specs.isUsbDirectBypass) return;

    final target = AudioOutputTargetResolver.resolve(
      specs: specs,
      userSampleRateHz: _outputSampleRate,
      userFormat: _outputFormat,
    );

    if (target == _lastResolvedOutputTarget) return;
    _lastResolvedOutputTarget = target;

    // Only auto-retarget when user has not locked a manual sample rate,
    // or when syncing format to a Bluetooth / USB DAC sink.
    if (!target.isUserOverride) {
      _player.setOutputFormat(target.format);
      if (target.sampleRateHz > 0 &&
          (!specs.isFixedClock || specs.isBluetooth)) {
        _player.setOutputSampleRate(target.sampleRateHz);
      }
    }
  }

  /// Plays a URL pushed from a DLNA controller (receiver mode).
  void playDlnaCast(
    String url,
    String title,
    String artist, {
    String? album,
    String? artworkUrl,
  }) {
    _playbackSessionId++;
    final session = _playbackSessionId;
    final cleanTitle = _cleanCastTitle(title);
    final src = AudioSource.network(url, title: cleanTitle, artist: artist);
    final trackInfo = TrackInfo(
      videoId: url,
      title: cleanTitle,
      artist: artist,
      thumbnailUrl: artworkUrl,
    );
    _onlineTrackMetadata[src.uri] = trackInfo;

    if (!mounted || _playbackSessionId != session) return;

    setState(() {
      _currentUiQueue.clear();
      _currentUiQueue.add(trackInfo);
      _playlist.clear();
      _playlist.add(src);
    });

    _isArtworkFetchPending = artworkUrl != null && artworkUrl.isNotEmpty;
    _metadata.value = TrackMetadata(
      artist,
      null,
      title: cleanTitle,
      album: album,
    );

    _player.setAudioSources(
      _playlist,
      initialIndex: 0,
      initialPosition: Duration.zero,
      useLazyPreparation: true,
    );
  }

  Future<void> _initDlnaRenderer() async {
    await DlnaRendererService.instance.restoreName();
    await DlnaRendererService.instance
        .configure(bridge: _SautiRendererBridge(this));
    final prefs = PreferencesStore.instance;
    if (prefs.getBool('dlna_receiver_enabled') == true) {
      final ok = await DlnaRendererService.instance.start();
      if (ok) {
        _logs.insert(0,
            '[dlna] Receiving casts as "${DlnaRendererService.instance.friendlyName}"');
      }
    }
  }

  void _extractArtworkTheme() {
    if (AppThemeService.instance.current != AppThemeId.dynamicAlbumArt) {
      return;
    }
    final meta = _metadata.value;
    final source = (_status.value.currentIndex >= 0 &&
            _status.value.currentIndex < _playlist.length)
        ? _playlist[_status.value.currentIndex]
        : null;
    final trackKey = source?.uri.toString() ?? 'none';
    unawaited(
      ArtworkThemeService.instance.extractAndEmit(
        trackKey: trackKey,
        artBytes: meta.albumArt,
        isDark: true,
        isArtworkPending: _isArtworkFetchPending,
        respectModeGate: true,
      ),
    );
  }

  Future<void> _applyReplayGain() async {
    if (_isArtworkFetchPending) return;
    final rgState = await AppStateService.instance.loadReplayGainSettings();
    final metadata = _metadata.value;

    double gainDb = rgState.preamp;

    if (rgState.mode == ReplayGainMode.track) {
      if (metadata.replayGainTrack != null) {
        gainDb += metadata.replayGainTrack!;
      }
    } else if (rgState.mode == ReplayGainMode.album) {
      if (metadata.replayGainAlbum != null) {
        gainDb += metadata.replayGainAlbum!;
      } else if (metadata.replayGainTrack != null) {
        gainDb += metadata.replayGainTrack!;
      }
    } else {
      gainDb = 0.0;
    }

    _player.setReplayGain(gainDb);
    _logs.insert(
      0,
      '[replaygain] Track: ${metadata.replayGainTrack?.toStringAsFixed(2) ?? "none"} dB, '
      'Album: ${metadata.replayGainAlbum?.toStringAsFixed(2) ?? "none"} dB '
      '-> Mode: ${rgState.mode.name}, applied: ${gainDb.toStringAsFixed(2)} dB',
    );
    if (mounted) setState(() {});
  }

  Future<void> _loadAppState() async {
    final cacheReady = CachedStreamService.instance.init();
    final engine = await AppStateService.instance.loadEngineSettings();

    setState(() {
      _outputFormat = AudioFormat.values[engine.outputFormatIndex];
      _outputSampleRate = engine.sampleRate;
      _outputChannels = engine.channels;
      _crossfadeEnabled = engine.crossfadeEnabled;
      _crossfadeDurationMs = engine.crossfadeMs;
      _analyzerEnabled = engine.analyzerEnabled;
      _analyzerType = engine.analyzerType;
      _analyzerSampleSize = engine.analyzerSampleSize;
      _analyzerWindowType = engine.analyzerWindowType;
      _allowInvalidTlsForDownloads = engine.allowInvalidTls;
      _exclusiveMode = engine.exclusiveMode;
      _analyzerAutoFit = engine.analyzerAutoFit;
      _analyzerShowGrids = engine.analyzerShowGrids;
      _analyzerLogScale = engine.analyzerLogScale;
      _spectrumStyle = engine.spectrumStyle;
    });

    // Load startup DSP / output config preferences upfront so desktop applies one batched restart
    final phaseSaved = await AppStateService.instance.loadPhaseInversion();
    final is64Bit = await AppStateService.instance.load64BitProcessingEnabled();
    final autoBp = await AppStateService.instance.loadAutoBitPerfectEnabled();
    final spSaved = await AppStateService.instance.loadSpeakerProtection();
    final loudnessSaved =
        await AppStateService.instance.loadLoudnessNormalizer();
    final lookaheadSaved =
        await AppStateService.instance.loadLookaheadLimiter();
    final bufferProfile =
        await AppStateService.instance.loadStreamBufferProfile();
    final ui = await AppStateService.instance.loadUiSettings();

    if (Platform.isAndroid) {
      _player.setOutputFormat(_outputFormat);
      _player.setOutputSampleRate(_outputSampleRate);
      if (engine.dacValidBitDepth > 0) {
        _player.setDacValidBitDepth(engine.dacValidBitDepth);
      }
      final savedDapFamily =
          await AppStateService.instance.loadDapDriverProfile();
      if (savedDapFamily != -1) {
        _player.setDapDriverProfile(DapFamily.fromInt(savedDapFamily));
      }
      if (engine.outputBackend > 0) {
        final savedBackend = AudioOutputBackend.fromInt(engine.outputBackend);
        if (savedBackend == AudioOutputBackend.usbDirect) {
          await _player.requestUsbDacPermission();
        }
        _player.setOutputBackend(savedBackend);
      }
      _player.setExclusiveMode(_exclusiveMode);
      _player.setAutoSampleRateMatchEnabled(autoBp);
      _player.setEngineResampleAlgorithm(ui.resampleAlgorithm);
      _player.setEngineDitherMode(ui.ditherMode);
    } else {
      _player.applyOutputConfig(
        format: _outputFormat,
        sampleRate: _outputSampleRate,
        exclusiveMode: _exclusiveMode,
        autoSampleRate: autoBp,
        resampleAlgorithm: ui.resampleAlgorithm,
        ditherMode: ui.ditherMode,
        dacValidBitDepth: engine.dacValidBitDepth > 0 ? engine.dacValidBitDepth : null,
      );
    }

    _player.setCrossfadeEnabled(_crossfadeEnabled);
    _player.setCrossfadeDurationMs(_crossfadeDurationMs);
    _player.setStreamBufferProfile(bufferProfile);
    _player.setAnalyzerEnabled(_analyzerEnabled);
    _player.configureAnalyzer(
      frameSize: _analyzerSampleSize,
      windowType: _analyzerWindowType,
    );

    _player.set64BitProcessingEnabled(is64Bit);
    _player.setDsdOutputMode(DsdOutputMode.fromValue(engine.dsdOutputMode));
    _player.setDsdD2pSampleRate(engine.dsdD2pSampleRate);
    _player.setDsdGainBoostDb(engine.dsdGainBoostDb);
    _player.setLoudnessCrossfadeEnabled(engine.loudnessCrossfadeEnabled);
    _player.setLoudnessNormalizerEnabled(loudnessSaved.enabled);
    _player.setLoudnessNormalizerTarget(loudnessSaved.targetLUFS);
    _player.setLookaheadLimiterParams(
      ceilingDBTP: lookaheadSaved.ceilingDBTP,
      attackMs: lookaheadSaved.attackMs,
      releaseMs: lookaheadSaved.releaseMs,
    );
    _player.setLookaheadLimiterEnabled(lookaheadSaved.enabled);
    _player.setClippingDetectionEnabled(true);
    _player.setPhaseInversion(
      invertLeft: phaseSaved.invertLeft,
      invertRight: phaseSaved.invertRight,
    );
    _player.setSpeakerProtectionParams(
      enabled: spSaved.enabled,
      subsonicCutoffHz: spSaved.subsonicCutoffHz,
      ultrasonicCutoffHz: spSaved.ultrasonicCutoffHz,
      limiterThreshold: spSaved.limiterThreshold,
      safetyAttenuationDb: spSaved.safetyAttenuationDb,
    );

    // Apply saved playback speed
    final savedPitch = await AppStateService.instance.loadPlaybackSpeed();
    if ((savedPitch - 1.0).abs() > 0.01) {
      _player.setPitch(savedPitch);
    }

    // Apply saved Auto DJ & Automix configuration
    final automixSaved = await AppStateService.instance.loadAutomixConfig();
    _player.setAutomixConfig(AutomixConfig(
      enabled: automixSaved.enabled,
      style: AutomixStyle.fromString(automixSaved.style),
      transitionBars: automixSaved.transitionBars,
      tempoSyncEnabled: automixSaved.tempoSync,
      keyLockEnabled: automixSaved.harmonicKeyLock,
    ));

    // Apply Sauti DSP Suite settings
    await EqScreen.applySavedStateToEngine(_player);

    // Load and restore queue
    final focusSettings =
        await AppStateService.instance.loadAudioFocusSettings();
    final queueData = await AppStateService.instance.loadQueue();
    await cacheReady;
    if (!mounted) return;
    if (queueData.tracks.isNotEmpty) {
      _logs.insert(0,
          '[init] Restoring saved queue (${queueData.tracks.length} tracks)...');
      final tracks =
          queueData.tracks.map((t) => TrackInfo.fromJson(t)).toList();

      _playbackSessionId++;
      final session = _playbackSessionId;

      final sources = <AudioSource>[];
      for (final t in tracks) {
        if (_isLocalTrack(t)) {
          final src = _localSourceFromTrack(t);
          if (src != null) {
            sources.add(src);
          }
        } else {
          final cached =
              CachedStreamService.instance.getCachedItem(t.videoId);
          if (cached != null && File(cached.filePath).existsSync()) {
            final src = AudioSource.uri(File(cached.filePath).uri);
            sources.add(src);
            _onlineTrackMetadata[src.uri] = t;
          } else if (t.videoId.startsWith('http://') ||
              t.videoId.startsWith('https://')) {
            final src = await _materializeSource(Uri.parse(t.videoId));
            if (src != null) {
              sources.add(src);
              _onlineTrackMetadata[src.uri] = t;
            }
          }
        }
      }

      if (sources.isNotEmpty && mounted && _playbackSessionId == session) {
        setState(() {
          _currentUiQueue.clear();
          _currentUiQueue.addAll(tracks);
          _playlist.clear();
          _playlist.addAll(sources);
        });

        int initialIndex = queueData.index;
        if (initialIndex < 0 || initialIndex >= sources.length) {
          initialIndex = 0;
        }

        _player.setAudioSources(
          _playlist,
          initialIndex: initialIndex,
          initialPosition: Duration(milliseconds: queueData.positionMs),
          useLazyPreparation: true,
          autoPlay: focusSettings.resumeOnStart,
        );

        _logs.insert(0,
            '[init] Queue restored at index $initialIndex position ${queueData.positionMs}ms');
      }
    }
  }

  void _saveQueue() {
    AppStateService.instance.saveQueue(
      tracks: _currentUiQueue.map((t) => t.toJson()).toList(),
      index: _status.value.currentIndex,
      positionMs: (_status.value.positionSeconds * 1000).toInt(),
    );
  }

  void _saveEngineSettings() {
    AppStateService.instance.saveEngineSettings(
      outputFormatIndex: _outputFormat.index,
      sampleRate: _outputSampleRate,
      channels: _outputChannels,
      crossfadeEnabled: _crossfadeEnabled,
      crossfadeMs: _crossfadeDurationMs,
      analyzerEnabled: _analyzerEnabled,
      analyzerType: _analyzerType,
      analyzerSampleSize: _analyzerSampleSize,
      analyzerWindowType: _analyzerWindowType,
      allowInvalidTls: _allowInvalidTlsForDownloads,
      exclusiveMode: _exclusiveMode,
      analyzerAutoFit: _analyzerAutoFit,
      analyzerShowGrids: _analyzerShowGrids,
      analyzerLogScale: _analyzerLogScale,
      spectrumStyle: _spectrumStyle,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _saveQueue();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveQueue();
    _statusSubscription?.cancel();
    _logSubscription?.cancel();
    _replayGainSubscription?.cancel();
    _audioFocusSubscription?.cancel();
    _bufferingSubscription?.cancel();
    _telemetrySubscription?.cancel();
    _streamingLogSubscription?.cancel();
    _hardwareSubscription?.cancel();
    _lookaheadDebounceTimer?.cancel();
    _lookaheadCancelToken?.cancel();
    _activeQueueJumpCancelToken?.cancel();
    _metadata.removeListener(_applyReplayGain);
    _metadata.removeListener(_extractArtworkTheme);
    _themeModeSub?.cancel();
    LikedSongsService.instance.likedSongsNotifier.removeListener(_syncNotificationFavoriteStatus);
    ChromecastService.instance.removeListener(_onCastOutputConfigChanged);
    DlnaService.instance.removeListener(_onCastOutputConfigChanged);
    ChromecastService.instance.onLiveTapSeek = null;
    LocalMediaServer.instance.stopLiveWavStream();
    DlnaRendererService.instance.stopInternal();
    ProximityGestureService.instance.dispose();
    _status.dispose();
    _player.dispose();
    StreamingService.dispose();
    super.dispose();
  }

  Future<void> _ensureNotificationPermission({bool includeBluetooth = true}) async {
    if (!Platform.isAndroid || _permissionCheckInFlight) return;
    _permissionCheckInFlight = true;
    try {
      final notif = await Permission.notification.status;
      if (!notif.isGranted && !notif.isPermanentlyDenied) {
        final req = await Permission.notification.request();
        if (req.isGranted) {
          _player.refreshSystemNotification();
        } else {
          _logs.insert(
            0,
            '[permission] Notification permission denied. Media notification may not appear.',
          );
          if (req.isPermanentlyDenied) {
            _logs.insert(
              0,
              '[permission] Notification permission permanently denied. Open app settings.',
            );
          }
        }
      }

      if (includeBluetooth) {
        try {
          final bt = await Permission.bluetoothConnect.status;
          var btGranted = bt.isGranted;
          if (!btGranted && !bt.isPermanentlyDenied) {
            final btReq = await Permission.bluetoothConnect.request();
            btGranted = btReq.isGranted;
          }
          if (btGranted) {
            await const MethodChannel('com.wambugu.sautiflow/hardware')
                .invokeMethod<void>('refreshBluetoothProfile');
          }
        } catch (_) {}
      }
    } finally {
      _permissionCheckInFlight = false;
    }
  }

  Future<void> _recheckNotificationPermissionOnPlayback() async {
    if (!Platform.isAndroid ||
        _permissionCheckInFlight ||
        _recheckedNotificationOnPlayback) {
      return;
    }
    _recheckedNotificationOnPlayback = true;
    final status = await Permission.notification.status;
    if (status.isGranted || status.isPermanentlyDenied) {
      return;
    }
    await _ensureNotificationPermission(includeBluetooth: false);
  }

  void _publishNowPlayingFromStatus(PlayerStatus status) {
    if (Platform.isAndroid && status.isPlaying) {
      unawaited(_recheckNotificationPermissionOnPlayback());
    }
    final idx = status.currentIndex;
    if (idx < 0 || idx >= _playlist.length) return;

    final source = _playlist[idx];
    final sourceUri = source.isClipped
        ? '${source.uri}#${source.clipStart?.inMilliseconds ?? 0}-${source.clipEnd?.inMilliseconds ?? -1}'
        : source.uri.toString();
    final title = _nameFromSource(source);

    final overrideDuration = _durationFromSource(source);
    final finalDurationSecs = (overrideDuration != null && overrideDuration > 0)
        ? overrideDuration
        : status.durationSeconds.toInt();

    // Re-publish system audio notification when either track index OR track URI changes,
    // so replacing a queue at index 0 still updates the notification.
    final isNewTrack =
        idx != _lastPublishedNowPlayingIndex ||
        sourceUri != _lastPublishedNowPlayingUri;
    final durationBecameKnown =
        !isNewTrack && _lastPublishedDurationSecs <= 0 && finalDurationSecs > 0;

    if (isNewTrack) {
      _lastPublishedNowPlayingIndex = idx;
      _lastPublishedNowPlayingUri = sourceUri;
      _lastPublishedDurationSecs = finalDurationSecs;
      final gen = ++_nowPlayingPublishGeneration;

      // Immediately publish basic track info so the Android notification never
      // appears without a MediaItem while artwork/metadata are still loading.
      final initialOnline = _onlineTrackMetadata[source.uri];
      final initialArtist = initialOnline?.artist ?? _subtitleFromSource(source);
      unawaited(
        _player.updateNowPlaying(
          id: 'track_${idx}_$sourceUri',
          title: title,
          artist: initialArtist,
          duration: Duration(milliseconds: finalDurationSecs * 1000),
          artUri: initialOnline == null || source.uri.scheme == 'file'
              ? null
              : TrackArtworkService.candidates(initialOnline.videoId,
                      initialOnline.thumbnailUrl)
                  .firstOrNull,
        ),
      );

      _updateMetadata(source).then((_) async {
        if (!mounted || gen != _nowPlayingPublishGeneration) return;

        // --- Chromecast & DLNA Casting ---
        if (ChromecastService.instance.activeDevice != null ||
            DlnaService.instance.activeRenderer != null) {
          final durSecs = _durationFromSource(source) ?? 0;
          final meta = _metadata.value;
          final castTitle = (meta.title != null && meta.title!.isNotEmpty)
              ? meta.title!
              : _cleanCastTitle(title);
          await _syncActiveCastOutput(
            source: source,
            title: castTitle,
            artist: meta.artist,
            album: meta.album ?? '',
            artworkBytes: meta.albumArt,
            durationSeconds: durSecs > 0 ? durSecs.toDouble() : null,
          );
        }

        if (!mounted || gen != _nowPlayingPublishGeneration) return;

        // Lookahead: ensure immediate next track in the queue is resolved and ready in the engine
        _ensureLookaheadForActiveTrack(source);

        // Pre-fetch next track's ReplayGain and Dynamic Theme artwork
        _prefetchNextTrack(idx);

        String? artUri;
        try {
          artUri = await _resolveNowPlayingArtUri(
            source,
            _metadata.value.albumArt,
          );
        } catch (_) {
          artUri = initialOnline?.thumbnailUrl;
        }
        if (!mounted || gen != _nowPlayingPublishGeneration) return;

        final finalArtist = _metadata.value.artist;

        String currentTrackId = title;
        if (_onlineTrackMetadata.containsKey(source.uri)) {
          currentTrackId = _onlineTrackMetadata[source.uri]!.videoId;
        } else if (idx >= 0 &&
            idx < _currentUiQueue.length &&
            _sourceMatchesTrack(source, _currentUiQueue[idx])) {
          currentTrackId = _currentUiQueue[idx].videoId;
        } else if (source.uri.scheme == 'file') {
          final path = _safeFilePathFromUri(source.uri);
          if (path != null) currentTrackId = path;
        }
        bool isCurrentLiked = false;
        try {
          isCurrentLiked =
              await LikedSongsService.instance.isLiked(currentTrackId);
        } catch (_) {}
        if (!mounted || gen != _nowPlayingPublishGeneration) return;

        final latestSecs = (_lastPublishedDurationSecs > 0)
            ? _lastPublishedDurationSecs
            : finalDurationSecs;

        unawaited(
          _player.updateNowPlaying(
            id: 'track_${idx}_$sourceUri',
            title: title,
            artist: finalArtist,
            duration: Duration(milliseconds: latestSecs * 1000),
            artUri: artUri,
            isFavorite: isCurrentLiked,
          ),
        );

        unawaited(
          LastFmService.instance.onTrackStarted(
            title: title,
            artist: finalArtist,
            durationSeconds: latestSecs,
          ),
        );

        // Record in History
        String videoIdToSave = title; // fallback
        String? thumbnailUrlToSave;
        String? artistIdToSave;
        if (_onlineTrackMetadata.containsKey(source.uri)) {
          videoIdToSave = _onlineTrackMetadata[source.uri]!.videoId;
          thumbnailUrlToSave = _onlineTrackMetadata[source.uri]!.thumbnailUrl;
          artistIdToSave = _onlineTrackMetadata[source.uri]!.artistId;
        } else if (idx >= 0 &&
            idx < _currentUiQueue.length &&
            _sourceMatchesTrack(source, _currentUiQueue[idx])) {
          videoIdToSave = _currentUiQueue[idx].videoId;
          thumbnailUrlToSave = _currentUiQueue[idx].thumbnailUrl;
          artistIdToSave = _currentUiQueue[idx].artistId;
        } else if (source.uri.scheme == 'file') {
          final path = _safeFilePathFromUri(source.uri);
          if (path != null) videoIdToSave = path;
        }
        if (artistIdToSave == null &&
            idx >= 0 &&
            idx < _currentUiQueue.length) {
          artistIdToSave = _currentUiQueue[idx].artistId;
        }

        unawaited(
          RecentlyPlayedService.instance.addTrack(
            RecentlyPlayedTrack(
              videoId: videoIdToSave,
              title: title,
              artist: finalArtist,
              artistId: artistIdToSave,
              thumbnailUrl: thumbnailUrlToSave,
              durationSeconds: latestSecs,
              playedAt: DateTime.now(),
            ),
          ),
        );
      });
    } else if (durationBecameKnown) {
      _lastPublishedDurationSecs = finalDurationSecs;
      final gen = _nowPlayingPublishGeneration;
      _resolveNowPlayingArtUri(source, _metadata.value.albumArt).then((artUri) {
        if (!mounted || gen != _nowPlayingPublishGeneration) return;
        unawaited(
          _player.updateNowPlaying(
            id: 'track_${idx}_$sourceUri',
            title: title,
            artist: _metadata.value.artist,
            duration: Duration(milliseconds: finalDurationSecs * 1000),
            artUri: artUri,
          ),
        );
      });
    } else {
      // Ensure metadata (including album art) is loaded if not already
      _updateMetadata(source);
    }
  }

  Future<void> _syncNotificationFavoriteStatus() async {
    final idx = _status.value.currentIndex;
    if (idx < 0 || idx >= _playlist.length) return;
    final source = _playlist[idx];
    String currentTrackId = '';
    if (_onlineTrackMetadata.containsKey(source.uri)) {
      currentTrackId = _onlineTrackMetadata[source.uri]!.videoId;
    } else if (idx >= 0 &&
        idx < _currentUiQueue.length &&
        _sourceMatchesTrack(source, _currentUiQueue[idx])) {
      currentTrackId = _currentUiQueue[idx].videoId;
    } else if (source.uri.scheme == 'file') {
      final path = _safeFilePathFromUri(source.uri);
      if (path != null) currentTrackId = path;
    }
    if (currentTrackId.isEmpty) return;
    final isLiked = await LikedSongsService.instance.isLiked(currentTrackId);
    _player.setFavorite(isLiked);
  }

  Future<void> _handleNotificationToggleFavorite() async {
    final idx = _status.value.currentIndex;
    if (idx < 0 || idx >= _playlist.length) return;
    final source = _playlist[idx];
    String trackId = '';
    String title = _nameFromSource(source);
    String artist = _metadata.value.artist;
    String? artistId;
    String? thumbUrl;

    if (_onlineTrackMetadata.containsKey(source.uri)) {
      final info = _onlineTrackMetadata[source.uri]!;
      trackId = info.videoId;
      title = info.title;
      artist = info.artist;
      artistId = info.artistId;
      thumbUrl = info.thumbnailUrl;
    } else if (idx >= 0 &&
        idx < _currentUiQueue.length &&
        _sourceMatchesTrack(source, _currentUiQueue[idx])) {
      final info = _currentUiQueue[idx];
      trackId = info.videoId;
      if (info.title.isNotEmpty) title = info.title;
      if (info.artist.isNotEmpty && info.artist != 'Local File') {
        artist = info.artist;
      }
      artistId = info.artistId;
      thumbUrl = info.thumbnailUrl;
    } else if (source.uri.scheme == 'file') {
      final path = _safeFilePathFromUri(source.uri);
      if (path != null) {
        trackId = path;
      }
    } else {
      trackId = source.uri.toString();
    }

    if (trackId.isEmpty) return;

    final isLiked = await LikedSongsService.instance.isLiked(trackId);
    if (isLiked) {
      await LikedSongsService.instance.removeLikedSong(trackId);
      _player.setFavorite(false);
    } else {
      await LikedSongsService.instance.addLikedSong(
        LikedSong(
          videoId: trackId,
          title: title,
          artist: artist,
          artistId: artistId,
          thumbnailUrl: thumbUrl,
          durationSeconds: _status.value.durationSeconds.round(),
          likedAt: DateTime.now(),
        ),
      );
      _player.setFavorite(true);
    }
  }

  Future<String?> _resolveNowPlayingArtUri(
    AudioSource source,
    Uint8List? albumArt,
  ) async {
    if (albumArt != null && albumArt.isNotEmpty) {
      return _buildNowPlayingArtUri(albumArt);
    }
    return _onlineTrackMetadata[source.uri]?.thumbnailUrl;
  }

  Future<String?> _buildNowPlayingArtUri(Uint8List? albumArt) async {
    if (albumArt == null || albumArt.isEmpty) return null;
    try {
      final tempDir = Directory.systemTemp;
      try {
        if (tempDir.existsSync()) {
          final files = tempDir.listSync();
          for (final f in files) {
            if (f.path.contains('sautiplay_now_playing_art_')) {
              try {
                f.deleteSync();
              } catch (_) {}
            }
          }
        }
      } catch (_) {}
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final artFile = File(
        '${tempDir.path}${Platform.pathSeparator}sautiplay_now_playing_art_$timestamp.jpg',
      );
      await artFile.writeAsBytes(albumArt, flush: true);
      return artFile.uri.toString();
    } catch (e) {
      _logs.insert(
          0, '[metadata] Failed to persist album art for now playing: $e');
      if (mounted) setState(() {});
      return null;
    }
  }

  AudioSource? _lastMetadataSource;

  static Future<
          ({
            String? title,
            String? album,
            String? artist,
            Uint8List? albumArt,
            double? rgTrack,
            double? rgAlbum
          })>
      _readLocalTrackMetadataOffload(String filePath, {bool getImage = true}) {
    return Isolate.run(() {
      try {
        final metadata =
            NativeAudioMetadata.read(filePath, getImage: getImage);
        return (
          title: metadata.title,
          album: metadata.album,
          artist: metadata.artist,
          albumArt: metadata.pictures.isNotEmpty
              ? metadata.pictures.first.bytes
              : null,
          rgTrack: metadata.trackGainDb != 0.0 ? metadata.trackGainDb : null,
          rgAlbum: metadata.albumGainDb != 0.0 ? metadata.albumGainDb : null,
        );
      } catch (_) {
        return (
          title: null,
          album: null,
          artist: null,
          albumArt: null,
          rgTrack: null,
          rgAlbum: null,
        );
      }
    });
  }

  /// Pre-reads the ReplayGain and Loudness Normalizer values for the next track in the queue and
  /// forwards them to the engine so loudness-aware crossfade and gapless transitions compensate
  /// before the blend or transition even starts.
  Future<void> _prefetchNextTrackReplayGain(int currentIndex) async {
    final nextIndex = currentIndex + 1;
    if (nextIndex >= _playlist.length) return;
    final nextSource = _playlist[nextIndex];

    // Online streams: strictly isolated!
    if (_onlineTrackMetadata.containsKey(nextSource.uri) ||
        nextSource.uri.scheme == 'http' ||
        nextSource.uri.scheme == 'https') {
      _player.setNextReplayGainWithPeak(0.0, 1.0);
      return;
    }

    final loudnessNorm = await AppStateService.instance.loadLoudnessNormalizer();
    final loudnessKey = nextSource.isClipped
        ? '${nextSource.uri}#${nextSource.clipStart?.inMilliseconds ?? 0}-${nextSource.clipEnd?.inMilliseconds ?? 0}'
        : nextSource.uri.toString();
    final cached = AppStateService.instance.getTrackLoudness(loudnessKey);

    final rgState = await AppStateService.instance.loadReplayGainSettings();

    String? filePath;
    final uri = nextSource.uri;
    if (uri.scheme == 'file') {
      filePath = _safeFilePathFromUri(uri);
    } else {
      final str = Uri.decodeFull(uri.toString());
      if (str.startsWith(RegExp(r'^[a-zA-Z]:[\\/]')) || str.startsWith('/')) {
        filePath = str;
      }
    }
    if (filePath != null) {
      filePath = CueVirtualPath.strip(filePath);
      try {
        final nextBpm = await AppDatabase.instance.getLocalTrackBpmByPath(filePath);
        if (nextBpm != null && nextBpm >= 40.0 && nextBpm <= 300.0) {
          _player.setNextTrackBpm(nextBpm);
        }
      } catch (_) {}
    }

    double rgDb = 0.0;
    double trackPeak = 1.0;
    if (rgState.mode != ReplayGainMode.none &&
        (filePath != null ||
            nextSource.replayGainTrackDb != null ||
            nextSource.replayGainAlbumDb != null)) {
      try {
        double? rgTrack = nextSource.replayGainTrackDb;
        double? rgAlbum = nextSource.replayGainAlbumDb;

        if (filePath != null && rgTrack == null && rgAlbum == null) {
          final tags = await _player.readFileTags(filePath);
          if (tags != null &&
              tags['trackGain'] != null &&
              (tags['trackGain'] as num) != 0.0) {
            rgTrack = (tags['trackGain'] as num).toDouble();
          }
          if (tags != null &&
              tags['albumGain'] != null &&
              (tags['albumGain'] as num) != 0.0) {
            rgAlbum = (tags['albumGain'] as num).toDouble();
          }
        }

        if (filePath != null && rgTrack == null && rgAlbum == null) {
          final meta =
              await _readLocalTrackMetadataOffload(filePath, getImage: false);
          rgTrack = meta.rgTrack;
          rgAlbum = meta.rgAlbum;
        }

        final found = (rgState.mode == ReplayGainMode.album)
            ? (rgAlbum ?? rgTrack)
            : (rgTrack ?? rgAlbum);
        rgDb = (found ?? 0.0) + rgState.preamp;
      } catch (_) {}
    }

    if (loudnessNorm.enabled) {
      if (cached != null) {
        final normDb = (loudnessNorm.targetLUFS - cached.lufs).clamp(-24.0, 6.0);
        _player.setNextReplayGainWithPeak(normDb, cached.peak);
        return;
      } else if (rgDb != 0.0) {
        _player.setNextReplayGainWithPeak(rgDb, trackPeak);
        return;
      } else {
        _player.setNextReplayGainWithPeak(0.0, 1.0);
        return;
      }
    }

    if (rgState.mode != ReplayGainMode.none) {
      _player.setNextReplayGainWithPeak(rgDb, trackPeak);
    } else {
      _player.setNextReplayGainWithPeak(0.0, 1.0);
    }
  }

  /// Lookahead pre-fetch pipeline: pre-reads ReplayGain for loudness crossfade
  /// and pre-extracts upcoming tracks' adaptive palettes while current track plays.
  Future<void> _prefetchNextTrack(int currentIndex) async {
    await _prefetchNextTrackReplayGain(currentIndex);
    await _prefetchUpcomingArtworkThemes(currentIndex);
  }

  Future<void> _prefetchUpcomingArtworkThemes(int currentIndex) async {
    if (AppThemeService.instance.current != AppThemeId.dynamicAlbumArt) {
      return;
    }
    for (final offset in const [1, 2]) {
      if (!mounted ||
          AppThemeService.instance.current != AppThemeId.dynamicAlbumArt) {
        return;
      }
      final nextIndex = currentIndex + offset;
      if (nextIndex < 0 || nextIndex >= _playlist.length) continue;
      final nextSource = _playlist[nextIndex];
      try {
        Uint8List? nextArt;
        final track = _onlineTrackMetadata[nextSource.uri];
        if (track != null) {
          final cover = await TrackArtworkService.instance.loadStream(
            track.videoId,
            track.thumbnailUrl,
            cached: _cachedItemFor(track),
            offline: true,
          );
          nextArt = cover?.bytes;
        } else if (nextSource.uri.scheme == 'file') {
          final rawPath = _safeFilePathFromUri(nextSource.uri);
          final path = rawPath != null ? CueVirtualPath.strip(rawPath) : null;
          if (path != null) {
            final meta =
                await _readLocalTrackMetadataOffload(path, getImage: true);
            nextArt = meta.albumArt ??
                await TrackArtworkService.instance.selection(_artworkKey(nextSource));
          }
        }

        if (!mounted ||
            AppThemeService.instance.current != AppThemeId.dynamicAlbumArt) {
          return;
        }
        if (nextArt != null && nextArt.isNotEmpty) {
          unawaited(
            ArtworkThemeService.instance.prefetch(
              trackKey: nextSource.uri.toString(),
              artBytes: nextArt,
              isDark: true,
            ),
          );
        }
      } catch (_) {}
    }
  }

  CachedStreamItem? _cachedItemFor(TrackInfo track) {
    if (track.videoId.contains('/') || track.videoId.contains(r'\')) return null;
    return CachedStreamService.instance.getCachedItem(track.videoId);
  }

  String _artworkKey(AudioSource source) {
    final online = _onlineTrackMetadata[source.uri];
    if (online != null) return online.videoId;
    if (!source.isClipped) return source.uri.toString();
    return '${source.uri}#${source.clipStart?.inMilliseconds ?? 0}-${source.clipEnd?.inMilliseconds ?? -1}';
  }

  Future<void> _findArtwork(BuildContext context, AudioSource source,
      TrackMetadata meta, int requestId) async {
    bool stillCurrent() {
      final index = _status.value.currentIndex;
      return mounted &&
          index >= 0 && index < _playlist.length &&
          _playlist[index] == source &&
          requestId == _metadataRequestId &&
          identical(_metadata.value, meta);
    }
    if (!stillCurrent()) return;
    final track = _onlineTrackMetadata[source.uri];
    final key = _artworkKey(source);
    final bytes = await AlbumArtSearchDialog(
      title: meta.title ?? _nameFromSource(source),
      artist: meta.artist,
      search: TrackArtworkService.instance.search,
    ).show(context, isCurrent: stillCurrent);
    if (bytes == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await TrackArtworkService.instance.saveSelection(key, bytes,
          cached: track == null ? null : _cachedItemFor(track));
    } catch (_) {
      if (context.mounted) {
        messenger.showSnackBar(const SnackBar(
            content: Text('Could not save album art.')));
      }
      return;
    }
    if (!stillCurrent()) return;
    _metadata.value = TrackMetadata(meta.artist, bytes,
        folderArtwork: meta.folderArtwork,
        replayGainTrack: meta.replayGainTrack,
        replayGainAlbum: meta.replayGainAlbum,
        artistId: meta.artistId,
        title: meta.title,
        album: meta.album);
    if (context.mounted) {
      messenger.showSnackBar(const SnackBar(
          content: Text('Album art saved for offline playback.')));
    }
    final artUri = await _buildNowPlayingArtUri(bytes);
    if (!mounted || requestId != _metadataRequestId) return;
    unawaited(_player.updateNowPlaying(
      id: 'track_${_lastPublishedNowPlayingIndex}_$_lastPublishedNowPlayingUri',
      title: _nameFromSource(source),
      artist: meta.artist,
      duration: Duration(seconds: _lastPublishedDurationSecs),
      artUri: artUri,
    ));
  }

  Future<void> _updateMetadata(AudioSource source) async {
    if (_lastMetadataSource == source) return;
    _lastMetadataSource = source;
    final reqId = ++_metadataRequestId;

    String artist = _subtitleFromSource(source);
    String? title = source.title;
    String? album = source.album;
    String? artistId;
    Uint8List? albumArt;
    Uint8List? folderArtwork;
    double? rgTrack = source.replayGainTrackDb;
    double? rgAlbum = source.replayGainAlbumDb;
    _isArtworkFetchPending = true;
    _metadata.value = TrackMetadata(artist, null, title: title, album: album,
        replayGainTrack: rgTrack, replayGainAlbum: rgAlbum);
    final track = _onlineTrackMetadata[source.uri];
    if (track != null) {
      artist = track.artist;
      if (track.title.isNotEmpty) title = track.title;
      artistId = track.artistId;
      final cached = _cachedItemFor(track);
      album = track.album ?? cached?.album ?? album;
      final cover = cached == null
          ? await TrackArtworkService.instance.loadStream(
              track.videoId, track.thumbnailUrl)
          : await CachedStreamService.instance.loadArtwork(cached,
              thumbnailUrl: track.thumbnailUrl);
      albumArt = cover?.bytes;
    } else {
      try {
        final uri = source.uri;
        String? filePath;

        if (uri.scheme == 'file') {
          filePath = _safeFilePathFromUri(uri);
        } else {
          final str = Uri.decodeFull(uri.toString());
          if (str.startsWith(RegExp(r'^[a-zA-Z]:[\\/]')) ||
              str.startsWith('/')) {
            filePath = str;
          }
        }

        if (filePath != null) {
          filePath = CueVirtualPath.strip(filePath);
          try {
            final curBpm = await AppDatabase.instance.getLocalTrackBpmByPath(filePath);
            if (!mounted || reqId != _metadataRequestId || _lastMetadataSource != source) {
              return;
            }
            if (curBpm != null && curBpm >= 40.0 && curBpm <= 300.0) {
              _player.setTrackBpm(curBpm);
            }
          } catch (_) {}
          final hasSourceArtist =
              source.artist != null && source.artist!.isNotEmpty;
          try {
            final meta =
                await _readLocalTrackMetadataOffload(filePath, getImage: true);
            if (!mounted || reqId != _metadataRequestId || _lastMetadataSource != source) {
              return;
            }
            if ((title == null || title.isEmpty) &&
                meta.title != null &&
                meta.title!.isNotEmpty) {
              title = meta.title!;
            }
            if (meta.album != null && meta.album!.isNotEmpty) {
              album = meta.album!;
            }
            if (!hasSourceArtist &&
                meta.artist != null &&
                meta.artist!.isNotEmpty) {
              artist = meta.artist!;
            }
            albumArt = meta.albumArt;
            rgTrack ??= meta.rgTrack;
            rgAlbum ??= meta.rgAlbum;

            // Fallback only if offload was unable to retrieve artist or replaygain
            if ((!hasSourceArtist &&
                    (artist.isEmpty || artist == _subtitleFromSource(source))) ||
                (rgTrack == null && rgAlbum == null)) {
              try {
                final tags = await _player.readFileTags(filePath);
                if (!mounted || reqId != _metadataRequestId || _lastMetadataSource != source) {
                  return;
                }
                if (tags != null) {
                  final artStr = tags['artist'] as String?;
                  if (!hasSourceArtist &&
                      artStr != null &&
                      artStr.isNotEmpty &&
                      (artist.isEmpty || artist == _subtitleFromSource(source))) {
                    artist = artStr;
                  }
                  final tGain = (tags['trackGain'] as num?)?.toDouble();
                  if (tGain != null && tGain != 0.0) rgTrack ??= tGain;
                  final aGain = (tags['albumGain'] as num?)?.toDouble();
                  if (aGain != null && aGain != 0.0) rgAlbum ??= aGain;
                }
              } catch (_) {}
            }

            if (albumArt == null) {
              // Fallback to directory images
              final dir = File(filePath).parent;
              if (dir.existsSync()) {
                final files = await dir.list().toList();
                if (!mounted || reqId != _metadataRequestId || _lastMetadataSource != source) {
                  return;
                }
                for (final f in files) {
                  if (f is File) {
                    final lowerPath = f.path.toLowerCase();
                    if (lowerPath.endsWith('.jpg') ||
                        lowerPath.endsWith('.jpeg') ||
                        lowerPath.endsWith('.png') ||
                        lowerPath.endsWith('.webp')) {
                      folderArtwork = await f.readAsBytes();
                      if (!mounted || reqId != _metadataRequestId || _lastMetadataSource != source) {
                        return;
                      }
                      break;
                    }
                  }
                }
              }
            }
          } catch (e) {
            _logs.insert(0, '[metadata] Read error: $e');
          }
        } else {
          _logs.insert(0, '[metadata] Could not resolve file path for $uri');
          if (mounted) setState(() {});
        }
      } catch (e) {
        _logs.insert(0, '[metadata] Read error: $e');
        if (mounted) setState(() {});
      }
    }

    if (track == null && (albumArt == null || albumArt.isEmpty)) {
      albumArt = await TrackArtworkService.instance.selection(_artworkKey(source));
    }
    if (!mounted || reqId != _metadataRequestId || _lastMetadataSource != source) {
      return;
    }
    _isArtworkFetchPending = false;
    _metadata.value = TrackMetadata(artist, albumArt,
        folderArtwork: folderArtwork,
        replayGainTrack: rgTrack,
        replayGainAlbum: rgAlbum,
        artistId: artistId,
        title: title,
        album: album);

    final idx = _status.value.currentIndex;
    if (idx >= 0 && idx < _currentUiQueue.length) {
      final currentTrack = _currentUiQueue[idx];
      if (currentTrack.artist == 'Local File' &&
          artist != 'Local File' &&
          artist.isNotEmpty) {
        _currentUiQueue[idx] = TrackInfo(
          videoId: currentTrack.videoId,
          title: currentTrack.title,
          artist: artist,
          artistId: currentTrack.artistId ?? artistId,
          thumbnailUrl: currentTrack.thumbnailUrl,
          durationSeconds: currentTrack.durationSeconds,
          startMs: currentTrack.startMs,
          endMs: currentTrack.endMs,
          cueFilePath: currentTrack.cueFilePath,
        );
        if (mounted) setState(() {});
      }
    }
  }

  String? _safeFilePathFromUri(Uri uri) {
    if (uri.scheme != 'file') return null;
    try {
      return uri.toFilePath();
    } catch (_) {
      return null;
    }
  }

  Future<AudioSource?> _materializeSource(Uri uri) async {
    if (uri.scheme == 'file') {
      final filePath = _safeFilePathFromUri(uri);
      if (filePath == null || filePath.isEmpty) {
        _logs.insert(0, '[source] Invalid file URI: $uri');
        return null;
      }
      final file = File(filePath);
      if (!file.existsSync()) {
        _logs.insert(0, '[source] Local file not found: ${file.path}');
        return null;
      }
      return AudioSource.uri(uri);
    }

    if (uri.scheme != 'http' && uri.scheme != 'https') {
      _logs.insert(0, '[source] Unsupported URI scheme: ${uri.scheme}');
      return null;
    }

    // Default to native online streaming via embedded FFmpeg backend (Spotify/ExoPlayer style)
    _logs.insert(0, '[source] Streaming native online source: $uri');
    return AudioSource.network(uri.toString());
  }

  Future<void> _playFolder(List<String> paths, {int initialIndex = 0}) async {
    _isFtpDownloading = false;
    _playbackSessionId++;
    final session = _playbackSessionId;

    final uniquePaths = <String>[];
    final seenPaths = <String>{};
    for (final path in paths) {
      final key = CueVirtualPath.normalizedKey(path);
      if (seenPaths.add(key)) {
        uniquePaths.add(path);
      }
    }

    final sources = <AudioSource>[];
    final uiQueue = <TrackInfo>[];

    for (int i = 0; i < uniquePaths.length; i++) {
      final rawPath = uniquePaths[i];
      if (CueVirtualPath.isVirtual(rawPath)) {
        final info = CueVirtualPath.parse(rawPath);
        final realFile = File(CueVirtualPath.strip(rawPath));
        if (realFile.existsSync()) {
          final src = AudioSource.file(rawPath);
          sources.add(src);
          uiQueue.add(TrackInfo(
            videoId: rawPath,
            title: info?.title ?? p.basename(realFile.path),
            artist: (info != null && info.artist.isNotEmpty)
                ? info.artist
                : 'Local File',
            thumbnailUrl: null,
            durationSeconds: info?.duration?.inSeconds ?? 0,
            startMs: info?.startMs,
            endMs: info?.endMs,
            cueFilePath: info?.cueFilePath,
          ));
        } else if (i < initialIndex) {
          initialIndex--;
        }
        continue;
      }

      final file = File(rawPath);
      final uri = file.absolute.uri;
      final src = await _materializeSource(uri);

      if (!mounted || _playbackSessionId != session) return;

      if (src != null) {
        sources.add(src);
        // Populate UI queue with local file info
        uiQueue.add(TrackInfo(
          videoId: file.absolute.path,
          title: file.uri.pathSegments.where((s) => s.isNotEmpty).last,
          artist: 'Local File',
          thumbnailUrl: null,
        ));
      } else if (i < initialIndex) {
        // If a file before the initialIndex fails to materialize, decrement the index so we stay on track
        initialIndex--;
      }
    }

    if (sources.isEmpty) {
      _logs.insert(0, '[folder] No valid audio sources found in the folder.');
      setState(() {});
      return;
    }

    if (initialIndex < 0 || initialIndex >= sources.length) {
      initialIndex = 0;
    }

    if (!mounted || _playbackSessionId != session) return;

    setState(() {
      _currentUiQueue.clear();
      _currentUiQueue.addAll(uiQueue);

      _playlist
        ..clear()
        ..addAll(sources);
    });

    _player.setAudioSources(
      _playlist,
      initialIndex: initialIndex,
      initialPosition: Duration.zero,
      useLazyPreparation: true,
    );

    _saveQueue();

    final msg = _player.getLastError();
    if (msg.isNotEmpty) {
      _logs.insert(0, '[folder-play] $msg');
      setState(() {});
    }

    _showNowPlayingScreen();
  }

  Future<void> _fetchAndAppendUpNext(String videoId, {int? sessionId}) async {
    final session = sessionId ?? _playbackSessionId;
    _logs.insert(0, '[stream] Fetching "Up Next" suggestions...');
    try {
      final yt = YTMusic();
      await yt.initialize();
      if (!mounted || _playbackSessionId != session) return;
      final upNexts = await yt.getUpNexts(videoId).timeout(const Duration(seconds: 8));

      if (!mounted || _playbackSessionId != session) return;

      if (upNexts.isEmpty) {
        _logs.insert(0, '[stream] No recommendations found.');
        return;
      }

      final newTracks = <TrackInfo>[];
      for (final item in upNexts) {
        // Only include songs, skip videos if needed, but UpNextsDetails usually are songs/videos
        // Filter out the currently playing song if returned
        if (item.videoId == videoId) continue;

        // Find the largest thumbnail
        String? thumbUrl;
        if (item.thumbnails.isNotEmpty) {
          item.thumbnails.sort((a, b) => b.width.compareTo(a.width));
          thumbUrl = item.thumbnails.first.url;
        }

        newTracks.add(TrackInfo(
          videoId: item.videoId,
          title: item.title,
          artist: item.artists.name,
          artistId: item.artists.artistId,
          durationSeconds: item.duration, // integer seconds
          thumbnailUrl: thumbUrl,
        ));
      }

      if (newTracks.isEmpty) return;

      // Cap at 20 tracks max
      if (newTracks.length > 20) {
        newTracks.removeRange(20, newTracks.length);
      }

      if (!mounted || _playbackSessionId != session) return;

      _logs.insert(0, '[stream] Adding ${newTracks.length} tracks to queue...');
      // Update UI queue immediately
      setState(() {
        _currentUiQueue.addAll(newTracks);
      });

      // Lookahead resolution: surf-debounced +1 preload
      _scheduleLookahead(
        (token) => _resolveLookaheadAndAppend(
          newTracks,
          sessionId: session,
          cancelToken: token,
        ),
        immediate: _isTrackLocallyReady(newTracks.first),
      );
    } catch (e) {
      if (!mounted || _playbackSessionId != session) return;
      _logs.insert(0, '[stream] Failed to fetch Up Next: $e');
    }
  }

  void _registerCachedStreamMeta(
    AudioSource src,
    TrackInfo track, {
    String? streamUrl,
  }) {
    if (src.uri.scheme == 'file') {
      // Never let genuinely local music files enter the online-stream cache;
      // only offline copies of online streams belong here.
      if (_isLocalTrack(track)) return;

      final filePath = _safeFilePathFromUri(src.uri);
      if (filePath != null &&
          filePath.isNotEmpty &&
          File(filePath).existsSync()) {
        CachedStreamService.instance.registerCachedStream(
          videoId: track.videoId,
          title: track.title,
          artist: track.artist,
          thumbnailUrl: track.thumbnailUrl,
          durationSeconds: track.durationSeconds,
          album: track.album,
          albumId: track.albumId,
          albumArtist: track.albumArtist,
          trackNumber: track.trackNumber,
          filePath: filePath,
          streamUrl: streamUrl,
          fileSizeBytes: File(filePath).lengthSync(),
        );
      }
    }
  }

  void _handleTrackPlaybackProgress(PlayerStatus s) {
    final curIdx = s.currentIndex;
    if (curIdx < 0 || curIdx >= _playlist.length) return;

    final curSource = _playlist[curIdx];

    // Case 1: Track index changed (track transitioned to next or user switched tracks)
    if (_lastPlaybackTrackIndex != curIdx) {
      if (_lastPlaybackTrackIndex != -1 && _lastPlaybackSource != null) {
        final wasCompleted = _checkIfCompleted(
          maxPosition: _lastPlaybackMaxPosition,
          duration: _lastPlaybackDuration,
        );
        if (wasCompleted) {
          _onTrackPlaybackCompleted(_lastPlaybackSource!, _lastPlaybackTrackIndex);
        }
      }

      _lastPlaybackTrackIndex = curIdx;
      _lastPlaybackSource = curSource;
      _lastPlaybackMaxPosition = s.positionSeconds;
      _lastPlaybackDuration = s.durationSeconds;
    } else {
      // Same track: update maximum playback position reached and duration
      if (s.positionSeconds > _lastPlaybackMaxPosition) {
        _lastPlaybackMaxPosition = s.positionSeconds;
      }
      if (s.durationSeconds > 0) {
        _lastPlaybackDuration = s.durationSeconds;
      }

      // Check single-track repeat / loop wrap-around
      if (_lastPlaybackDuration > 10 &&
          _lastPlaybackMaxPosition >= _lastPlaybackDuration - 3.0 &&
          s.positionSeconds < 3.0) {
        _onTrackPlaybackCompleted(curSource, curIdx);
        _lastPlaybackMaxPosition = s.positionSeconds;
      }

      // Case 2: At end of playlist or stopped near the end of track
      if (!s.isPlaying ||
          (s.durationSeconds > 0 &&
              s.positionSeconds >= s.durationSeconds - 1.5)) {
        final wasCompleted = _checkIfCompleted(
          maxPosition: _lastPlaybackMaxPosition,
          duration: _lastPlaybackDuration,
        );
        if (wasCompleted) {
          _onTrackPlaybackCompleted(curSource, curIdx);
        }
      }
    }

    if (s.isPlaying && s.durationSeconds > 0) {
      unawaited(
        LastFmService.instance.onPlaybackProgress(
          title: _nameFromSource(curSource),
          artist: _metadata.value.artist,
          currentPositionSeconds: s.positionSeconds,
          totalDurationSeconds: s.durationSeconds,
          isPlaying: s.isPlaying,
        ),
      );
    }
  }

  bool _checkIfCompleted({
    required double maxPosition,
    required double duration,
  }) {
    if (duration <= 0) return false;
    if (duration <= 10) {
      return maxPosition >= duration - 1.0;
    }
    return maxPosition >= (duration - 3.0) || (maxPosition / duration) >= 0.90;
  }

  void _onTrackPlaybackCompleted(AudioSource source, int trackIndex) {
    TrackInfo? track = _onlineTrackMetadata[source.uri];
    if (track == null &&
        trackIndex >= 0 &&
        trackIndex < _currentUiQueue.length) {
      track = _currentUiQueue[trackIndex];
    }
    if (track == null) return;

    final videoId = track.videoId;
    if (videoId.isEmpty) return;
    if (_cachedTrackIdsThisSession.contains(videoId)) return;

    final cached = CachedStreamService.instance.getCachedItem(videoId);
    if (cached != null && File(cached.filePath).existsSync()) {
      return;
    }

    _cachedTrackIdsThisSession.add(videoId);

    if (source.uri.scheme == 'file') {
      // Guard: only register files that are offline copies of ONLINE streams.
      // A local song finishing playback (e.g. after switching away from an
      // online playlist) must never be added to the stream cache.
      if (_isLocalTrack(track)) {
        debugPrint(
            '[cache] Skipping cache registration for local track: ${track.title}');
      } else {
        final filePath = _safeFilePathFromUri(source.uri);
        if (filePath != null && File(filePath).existsSync()) {
          CachedStreamService.instance.registerCachedStream(
            videoId: videoId,
            title: track.title,
            artist: track.artist,
            thumbnailUrl: track.thumbnailUrl,
            durationSeconds: track.durationSeconds,
            album: track.album,
            albumId: track.albumId,
            albumArtist: track.albumArtist,
            trackNumber: track.trackNumber,
            filePath: filePath,
            fileSizeBytes: File(filePath).lengthSync(),
          );
        }
      }
    } else if ((source.uri.scheme == 'http' || source.uri.scheme == 'https') &&
        !source.uri.toString().contains('.m3u8') &&
        !source.uri.path.contains('/manifest/')) {
      // Delay so the background download never competes with the next track's
      // startup buffering on slow connections.
      final streamUrl = source.uri.toString();
      final resolvedTrack = track;
      Future<void>.delayed(const Duration(seconds: 20), () {
        _logs.insert(
            0, '[cache] Caching completed song to disk: ${resolvedTrack.title}');
        CachedStreamService.instance.cacheStreamInBackground(
          videoId: videoId,
          streamUrl: streamUrl,
          title: resolvedTrack.title,
          artist: resolvedTrack.artist,
          thumbnailUrl: resolvedTrack.thumbnailUrl,
          durationSeconds: resolvedTrack.durationSeconds,
          album: resolvedTrack.album,
          albumId: resolvedTrack.albumId,
          albumArtist: resolvedTrack.albumArtist,
          trackNumber: resolvedTrack.trackNumber,
          isUserDownload: false, // Volatile stream cache in temp directory
        );
      });
    }

    unawaited(
      LastFmService.instance.onTrackCompleted(
        title: track.title,
        artist: track.artist,
        maxPositionSeconds: _lastPlaybackMaxPosition,
        durationSeconds: _lastPlaybackDuration,
      ),
    );

    // End-of-loaded-playlist auto-heal: If we completed the last loaded track and more remain in UI queue, resolve the next one!
    if (trackIndex >= _playlist.length - 1 && _playlist.length < _currentUiQueue.length) {
      _ensureTrackInPlaylist(_currentUiQueue[_playlist.length]);
    }
  }

  bool _isLocalTrack(TrackInfo track) {
    if (track.videoId.startsWith('http://') ||
        track.videoId.startsWith('https://')) {
      return false;
    }
    final realPath = CueVirtualPath.strip(track.videoId);
    return realPath.contains(r'\') ||
        realPath.contains('/') ||
        File(realPath).existsSync();
  }

  AudioSource? _localSourceFromTrack(TrackInfo track) {
    final realPath = CueVirtualPath.strip(track.videoId);
    final file = File(realPath);
    if (!file.existsSync()) return null;
    final durSecs = track.durationSeconds;
    if (CueVirtualPath.isVirtual(track.videoId) || track.startMs != null) {
      return AudioSource.file(
        track.videoId,
        title: track.title.isNotEmpty ? track.title : null,
        artist: (track.artist.isNotEmpty && track.artist != 'Local File')
            ? track.artist
            : null,
        duration: (durSecs != null && durSecs > 0)
            ? Duration(seconds: durSecs)
            : null,
        clipStart: track.startMs != null
            ? Duration(milliseconds: track.startMs!)
            : null,
        clipEnd:
            track.endMs != null ? Duration(milliseconds: track.endMs!) : null,
      );
    }
    return AudioSource.uri(
      file.uri,
      title: track.title.isNotEmpty ? track.title : null,
      artist: (track.artist.isNotEmpty && track.artist != 'Local File')
          ? track.artist
          : null,
      duration:
          (durSecs != null && durSecs > 0) ? Duration(seconds: durSecs) : null,
    );
  }

  bool _sourceMatchesTrack(AudioSource src, TrackInfo track) {
    if (_onlineTrackMetadata.containsKey(src.uri)) {
      return _onlineTrackMetadata[src.uri]?.videoId == track.videoId;
    }
    if (src.uri.toString() == track.videoId) {
      return true;
    }
    if (src.uri.scheme == 'file') {
      final path = _safeFilePathFromUri(src.uri);
      if (path == null) return false;
      final trackRealPath = CueVirtualPath.strip(track.videoId);
      if (!_pathsMatch(path, trackRealPath)) return false;
      final cueInfo = CueVirtualPath.parse(track.videoId);
      final trackStartMs = track.startMs ?? cueInfo?.startMs;
      if (trackStartMs != null || src.isClipped) {
        return (src.clipStart?.inMilliseconds ?? 0) == (trackStartMs ?? 0);
      }
      return true;
    }
    return false;
  }

  bool _pathsMatch(String a, String b) {
    return a.replaceAll('/', r'\').toLowerCase() ==
        b.replaceAll('/', r'\').toLowerCase();
  }

  bool _isTrackLocallyReady(TrackInfo track) {
    if (_isLocalTrack(track)) return true;
    if (_playlist.any((s) => _sourceMatchesTrack(s, track))) return true;
    final cached = CachedStreamService.instance.getCachedItem(track.videoId);
    return cached != null && File(cached.filePath).existsSync();
  }

  void _scheduleLookahead(
    void Function(StreamCancelToken token) action, {
    bool immediate = false,
  }) {
    _lookaheadDebounceTimer?.cancel();
    _lookaheadCancelToken?.cancel();
    final token = StreamCancelToken();
    _lookaheadCancelToken = token;

    if (immediate) {
      action(token);
      return;
    }

    final session = _playbackSessionId;
    final jumpGen = _queueJumpGeneration;
    _lookaheadDebounceTimer = Timer(const Duration(seconds: 10), () {
      if (!mounted ||
          token.isCancelled ||
          _playbackSessionId != session ||
          _queueJumpGeneration != jumpGen) {
        return;
      }
      action(token);
    });
  }

  void _ensureLookaheadForActiveTrack(AudioSource currentSource) {
    if (_currentUiQueue.isEmpty) return;

    int queueIdx = -1;
    if (_onlineTrackMetadata.containsKey(currentSource.uri)) {
      final curTrack = _onlineTrackMetadata[currentSource.uri]!;
      queueIdx = _currentUiQueue.indexWhere((t) => t.videoId == curTrack.videoId);
    } else if (currentSource.uri.scheme == 'file') {
      queueIdx = _currentUiQueue.indexWhere((t) => _sourceMatchesTrack(currentSource, t));
    }

    if (queueIdx != -1 && queueIdx + 1 < _currentUiQueue.length) {
      final nextTrack = _currentUiQueue[queueIdx + 1];
      final session = _playbackSessionId;
      _scheduleLookahead(
        (token) {
          _ensureTrackInPlaylist(
            nextTrack,
            sessionId: session,
            cancelToken: token,
          ).then((success) {
            if (!success &&
                !token.isCancelled &&
                queueIdx + 2 < _currentUiQueue.length) {
              _ensureTrackInPlaylist(
                _currentUiQueue[queueIdx + 2],
                sessionId: session,
                cancelToken: token,
              );
            }
          });
        },
        immediate: _isTrackLocallyReady(nextTrack),
      );
    }
  }

  Future<bool> _ensureTrackInPlaylist(
    TrackInfo track, {
    int? sessionId,
    StreamCancelToken? cancelToken,
  }) async {
    final session = sessionId ?? _playbackSessionId;
    if (!mounted ||
        _playbackSessionId != session ||
        cancelToken?.isCancelled == true) {
      return false;
    }

    final alreadyInPlaylist = _playlist.any((src) => _sourceMatchesTrack(src, track));
    if (alreadyInPlaylist) return true;

    // Handle genuine local tracks (e.g. from local folder or restored local queue)
    if (_isLocalTrack(track)) {
      final fileSrc = _localSourceFromTrack(track);
      if (fileSrc != null &&
          mounted &&
          _playbackSessionId == session &&
          cancelToken?.isCancelled != true) {
        setState(() {
          _playlist.add(fileSrc);
        });
        _player.addAudioSource(fileSrc);
        return true;
      }
      return false;
    }

    // Check if track is already cached offline on disk
    final cached = CachedStreamService.instance.getCachedItem(track.videoId);
    if (cached != null && File(cached.filePath).existsSync()) {
      if (!mounted ||
          _playbackSessionId != session ||
          cancelToken?.isCancelled == true) {
        return false;
      }
      final fileSrc = AudioSource.uri(File(cached.filePath).uri);
      _onlineTrackMetadata[fileSrc.uri] = track;
      setState(() {
        _playlist.add(fileSrc);
      });
      _player.addAudioSource(fileSrc);
      return true;
    }

    try {
      final detail = await StreamingService.resolveStreamDetailed(
        track.videoId,
        interactive: false,
        cancelToken: cancelToken,
      );
      if (!mounted ||
          _playbackSessionId != session ||
          cancelToken?.isCancelled == true) {
        return false;
      }
      if (detail != null) {
        final src = await _materializeSource(Uri.parse(detail.url));
        if (src != null &&
            mounted &&
            _playbackSessionId == session &&
            cancelToken?.isCancelled != true) {
          _onlineTrackMetadata[src.uri] = track;
          _resolvedStreamInfo[src.uri] = detail;
          _registerCachedStreamMeta(src, track, streamUrl: detail.url);
          setState(() {
            _playlist.add(src);
          });
          _player.addAudioSource(src);
          return true;
        }
      } else {
        _logs.insert(0, '[stream] Could not resolve preload for ${track.title}');
      }
    } catch (e) {
      if (e is SocketException || e is HandshakeException || e is TimeoutException) {
        _showOfflineSnackBar();
      }
    }
    return false;
  }

  Future<void> _recoverFromStreamError(
    TrackInfo track,
    int failedPlaylistIndex, {
    int? errorCode,
  }) async {
    final videoId = track.videoId;
    if (videoId.isEmpty) return;

    final failedSource = (failedPlaylistIndex >= 0 &&
            failedPlaylistIndex < _playlist.length)
        ? _playlist[failedPlaylistIndex]
        : null;
    final failedDetail = failedSource != null
        ? _resolvedStreamInfo[failedSource.uri]
        : null;
    final wasFallback = failedDetail?.isFallback ??
        (failedSource?.uri.host.toLowerCase().contains('savetube') ?? false);

    StreamingService.reportPlaybackFailure(
      videoId,
      wasFallback: wasFallback,
      errorCode: errorCode,
      sourceProvider: failedDetail?.sourceProvider,
    );

    // Retry re-resolving once per videoId to avoid infinite loops
    if (_retriedStreamVideoIds.contains(videoId)) {
      _showOfflineSnackBar(
        message:
            'Stream playback failed for "${track.title}". All stream sources failed.',
        important: true,
      );
      return;
    }
    _retriedStreamVideoIds.add(videoId);

    final session = _playbackSessionId;
    _logs.insert(
      0,
      wasFallback
          ? '[stream-recovery] Refreshing expired fallback URL for "${track.title}"...'
          : '[stream-recovery] Retrying failed direct stream for "${track.title}"...',
    );

    try {
      // Keep the Android chain intact on playback-time direct failures:
      // reportPlaybackFailure trips only the failed engine's breaker, so the
      // retry naturally uses the next engine (NewPipeExtractor) before SaveTube.
      final forceFallback = !wasFallback &&
          !StreamingService.isAndroidPlatform &&
          await AppStateService.instance.loadEnableHostedFallback();
      final detail = await StreamingService.resolveStreamDetailed(
        videoId,
        forceFallback: forceFallback,
        interactive: true,
      );
      if (!mounted || _playbackSessionId != session) return;
      if (detail == null) {
        _showOfflineSnackBar(
          message:
              'Unable to play "${track.title}". All stream sources failed.',
          important: true,
        );
        return;
      }

      final freshSrc = await _materializeSource(Uri.parse(detail.url));
      if (!mounted || _playbackSessionId != session) return;
      if (freshSrc == null) {
        _showOfflineSnackBar(
          message:
              'Unable to play "${track.title}". All stream sources failed.',
          important: true,
        );
        return;
      }

      _onlineTrackMetadata[freshSrc.uri] = track;
      _resolvedStreamInfo[freshSrc.uri] = detail;
      _registerCachedStreamMeta(freshSrc, track, streamUrl: detail.url);

      final targetIdx = (failedPlaylistIndex >= 0 &&
              failedPlaylistIndex < _playlist.length)
          ? failedPlaylistIndex
          : 0;

      setState(() {
        if (targetIdx < _playlist.length) {
          _playlist[targetIdx] = freshSrc;
        } else {
          _playlist.add(freshSrc);
        }
      });

      _player.setAudioSources(
        _playlist,
        initialIndex: targetIdx,
        initialPosition: Duration.zero,
        useLazyPreparation: true,
      );
      _logs.insert(
        0,
        '[stream-recovery] ✓ Re-queued ${detail.sourceProvider} stream for "${track.title}"',
      );
    } catch (e) {
      _logs.insert(0, '[stream-recovery] Failed to recover "${track.title}": $e');
      if (mounted && _playbackSessionId == session) {
        _showOfflineSnackBar(
          message:
              'Unable to play "${track.title}". All stream sources failed.',
          important: true,
        );
      }
    }
  }

  Future<void> _resolveLookaheadAndAppend(
    List<TrackInfo> tracks, {
    int? sessionId,
    StreamCancelToken? cancelToken,
  }) async {
    final session = sessionId ?? _playbackSessionId;
    if (tracks.isEmpty) return;
    if (!mounted ||
        _playbackSessionId != session ||
        cancelToken?.isCancelled == true) {
      return;
    }

    // Sliding-window preload: only resolve the immediate next track (+1) so we
    // don't hammer SaveTube/YouTube or waste mobile bandwidth on unplayed queue items.
    // Subsequent tracks are preloaded lazily via _ensureLookaheadForActiveTrack().
    bool isNetworkDown = false;
    final maxProbe = tracks.length > 1 ? 2 : 1;
    for (int i = 0; i < maxProbe; i++) {
      if (!mounted ||
          _playbackSessionId != session ||
          cancelToken?.isCancelled == true) {
        return;
      }
      final candidate = tracks[i];
      try {
        if (_isLocalTrack(candidate)) {
          final src = _localSourceFromTrack(candidate);
          if (src != null) {
            final alreadyIn =
                _playlist.any((s) => _sourceMatchesTrack(s, candidate));
            if (!alreadyIn) {
              setState(() {
                _playlist.add(src);
              });
              _player.addAudioSource(src);
              _logs.insert(
                  0, '[local] Lookahead added local track: ${candidate.title}');
            }
            return;
          }
        } else {
          final cached =
              CachedStreamService.instance.getCachedItem(candidate.videoId);
          if (cached != null && File(cached.filePath).existsSync()) {
            if (!mounted ||
                _playbackSessionId != session ||
                cancelToken?.isCancelled == true) {
              return;
            }
            final src = AudioSource.uri(File(cached.filePath).uri);
            final alreadyIn = _playlist.any((s) =>
                _onlineTrackMetadata[s.uri]?.videoId == candidate.videoId);
            if (!alreadyIn) {
              _onlineTrackMetadata[src.uri] = candidate;
              setState(() {
                _playlist.add(src);
              });
              _player.addAudioSource(src);
              _logs.insert(
                  0, '[stream] Lookahead loaded from cache: ${candidate.title}');
            }
            return;
          } else {
            final detail = await StreamingService.resolveStreamDetailed(
              candidate.videoId,
              interactive: false,
              cancelToken: cancelToken,
            );
            if (!mounted ||
                _playbackSessionId != session ||
                cancelToken?.isCancelled == true) {
              return;
            }
            if (detail != null) {
              final src = await _materializeSource(Uri.parse(detail.url));
              if (src != null &&
                  mounted &&
                  _playbackSessionId == session &&
                  cancelToken?.isCancelled != true) {
                final alreadyIn = _playlist.any((s) =>
                    _onlineTrackMetadata[s.uri]?.videoId == candidate.videoId);
                if (!alreadyIn) {
                  _onlineTrackMetadata[src.uri] = candidate;
                  _resolvedStreamInfo[src.uri] = detail;
                  _registerCachedStreamMeta(src, candidate,
                      streamUrl: detail.url);
                  setState(() {
                    _playlist.add(src);
                  });
                  _player.addAudioSource(src);
                  _logs.insert(
                      0, '[stream] Lookahead preloaded (${detail.sourceProvider}): ${candidate.title}');
                }
                return;
              }
            } else {
              _logs.insert(
                0,
                '[stream] Lookahead could not resolve: ${candidate.title}',
              );
            }
          }
        }
      } catch (e) {
        if (!mounted ||
            _playbackSessionId != session ||
            cancelToken?.isCancelled == true) {
          return;
        }
        _logs.insert(
            0, '[stream] Lookahead resolve error for ${candidate.title}: $e');
        if (e is SocketException ||
            e is HandshakeException ||
            e is TimeoutException) {
          isNetworkDown = true;
          break;
        }
      }
    }

    if (isNetworkDown) {
      _showOfflineSnackBar();
    }
  }

  /// Plays online tracks from album/playlist detail screen.
  /// Resolves videoIds → MP3 URLs via the streaming API.
  Future<void> _playOnlineTracks(
    List<TrackInfo> tracks, {
    int initialIndex = 0,
  }) async {
    _isFtpDownloading = false;
    if (tracks.isEmpty) return;

    _lastLoggedStreamError = '';
    _retriedStreamVideoIds.clear();
    _lookaheadDebounceTimer?.cancel();
    _lookaheadCancelToken?.cancel();
    _activeQueueJumpCancelToken?.cancel();
    _queueJumpGeneration++;
    _playbackSessionId++;
    final session = _playbackSessionId;

    if (initialIndex < 0 || initialIndex >= tracks.length) {
      initialIndex = 0;
    }
    // Rotate so the tapped track sits at index 0 of both _currentUiQueue and
    // _playlist; following tracks keep their order (initialIndex+1, +2, ...).
    if (initialIndex > 0) {
      tracks = [
        ...tracks.sublist(initialIndex),
        ...tracks.sublist(0, initialIndex),
      ];
      initialIndex = 0;
    }
    final tappedTrack = tracks[initialIndex];
    final AudioSource firstSource;
    _resolvedStreamInfo.clear();

    if (_isLocalTrack(tappedTrack)) {
      final src = _localSourceFromTrack(tappedTrack);
      if (src == null) {
        _logs.insert(0, '[local] File not found: ${tappedTrack.videoId}');
        _showOfflineSnackBar(
            message: 'Local file not found: "${tappedTrack.title}"');
        return;
      }
      firstSource = src;
    } else {
      _logs.insert(0,
          '[stream] Resolving ${tracks.length} tracks (starting at #${initialIndex + 1})...');
      // Populate UI queue immediately for reactive feedback while worker resolves
      setState(() {
        _currentUiQueue.clear();
        _currentUiQueue.addAll(tracks);
        _isLoading = true;
      });
      unawaited(StreamingService.warmUpFallbackIfNeeded());

      // Check if the tapped track is already cached offline on disk
      final cached =
          CachedStreamService.instance.getCachedItem(tappedTrack.videoId);

      if (cached != null && File(cached.filePath).existsSync()) {
        _logs.insert(0,
            '[stream] Playing from offline cache: ${tappedTrack.title} (${CachedStreamService.formatBytes(cached.fileSizeBytes)})');
        firstSource = AudioSource.uri(File(cached.filePath).uri);
        _onlineTrackMetadata[firstSource.uri] = tappedTrack;
      } else {
        // Resolve online stream
        final detail = await StreamingService.resolveStreamDetailed(
          tappedTrack.videoId,
          interactive: true,
        );
        if (!mounted || _playbackSessionId != session) return;
        if (detail == null) {
          final diag = StreamingService.lastDiagnosticMessage;
          _logs.insert(
            0,
            diag != null
                ? '[stream] Failed to resolve ${tappedTrack.title}: $diag'
                : '[stream] Failed to resolve: ${tappedTrack.title}',
          );
          _logUpdateCounter.value++;
          _showOfflineSnackBar(
              message:
                  'Unable to stream "${tappedTrack.title}". All stream sources failed. Check your connection and try again.',
              important: true);
          setState(() {
            _isLoading = false; // Stop loading on failure
          });
          return;
        }
        final firstUrl = detail.url;

        _logs.insert(
          0,
          detail.isFallback
              ? '[stream] ${detail.sourceProvider} fallback: ${detail.bitrateKbps.toStringAsFixed(0)}k ${detail.container.toUpperCase()} (remoteCached=${detail.isRemoteCached}) (${tappedTrack.title})'
              : '[stream] Direct stream: Tag ${detail.itag ?? 0} • ${detail.audioCodec} • ${detail.bitrateKbps.toStringAsFixed(1)} kbps (${tappedTrack.title})',
        );

        final materialized = await _materializeSource(Uri.parse(firstUrl));
        if (!mounted || _playbackSessionId != session) return;
        if (materialized == null) {
          _logs.insert(0, '[stream] Failed to materialize: ${tappedTrack.title}');
          _showOfflineSnackBar(
            message:
                'Unable to play "${tappedTrack.title}". All stream sources failed. Check your connection and try again.',
            important: true,
          );
          setState(() {
            _isLoading = false; // Stop loading on failure
          });
          return;
        }

        firstSource = materialized;
        _onlineTrackMetadata[firstSource.uri] = tappedTrack;
        _resolvedStreamInfo[firstSource.uri] = detail;
        _registerCachedStreamMeta(firstSource, tappedTrack, streamUrl: firstUrl);
      }
    }

    if (!mounted || _playbackSessionId != session) return;

    // Ensure UI queue matches (for local tracks path too) and update playlist
    setState(() {
      if (_currentUiQueue.isEmpty || _currentUiQueue.length != tracks.length) {
        _currentUiQueue.clear();
        _currentUiQueue.addAll(tracks);
      }
      _playlist
        ..clear()
        ..add(firstSource);
    });

    _player.setAudioSources(
      _playlist,
      initialIndex: 0,
      initialPosition: Duration.zero,
      useLazyPreparation: true,
    );

    // Stop loading once audio sources are set and player command sent
    setState(() {
      _isLoading = false;
    });

    _showNowPlayingScreen();

    // If only one track was selected and it's an online stream, fetch "Up Next" suggestions
    if (tracks.length == 1 && !_isLocalTrack(tappedTrack)) {
      _fetchAndAppendUpNext(tappedTrack.videoId, sessionId: session);
    } else if (tracks.length > 1) {
      // Multiple tracks provided: surf-debounced +1 preload (immediate if local/cached)
      final remainingTracks = [
        for (int i = 0; i < tracks.length; i++)
          if (i != initialIndex) tracks[i],
      ];
      _scheduleLookahead(
        (token) => _resolveLookaheadAndAppend(
          remainingTracks,
          sessionId: session,
          cancelToken: token,
        ),
        immediate: _isTrackLocallyReady(remainingTracks.first),
      );
    }
  }

  int _queueJumpGeneration = 0;
  StreamCancelToken? _activeQueueJumpCancelToken;
  Timer? _lookaheadDebounceTimer;
  StreamCancelToken? _lookaheadCancelToken;

  /// Skips to the next queue track. If background lookahead has not yet added
  /// it to the engine playlist, resolves it with priority instead of letting
  /// the engine report "no next track".
  void _handleNextTrack() {
    final idx = _status.value.currentIndex;
    if (idx + 1 < _playlist.length) {
      _player.next();
      return;
    }
    final nextQueueIdx = idx + 1;
    if (nextQueueIdx >= 0 && nextQueueIdx < _currentUiQueue.length) {
      unawaited(_playQueueIndex(nextQueueIdx));
    } else {
      _player.next();
    }
  }

  /// Prioritizes resolving and playing a track from the _currentUiQueue
  /// using latest-tap-wins cancellation so random queue clicks never stall or
  /// disturb other tracks.
  Future<void> _playQueueIndex(int queueIndex) async {
    _isFtpDownloading = false;
    if (queueIndex < 0 || queueIndex >= _currentUiQueue.length) return;

    _activeQueueJumpCancelToken?.cancel();
    _lookaheadDebounceTimer?.cancel();
    _lookaheadCancelToken?.cancel();

    final jumpGen = ++_queueJumpGeneration;
    final cancelToken = StreamCancelToken();
    _activeQueueJumpCancelToken = cancelToken;

    _lastLoggedStreamError = '';
    _retriedStreamVideoIds.clear();
    final session = _playbackSessionId;
    try {
      final targetTrack = _currentUiQueue[queueIndex];
      _logs.insert(0, '[queue] Prioritizing: ${targetTrack.title}');

      // If it's already in the playlist, just jump to it without rebuilding
      final existingIndex =
          _playlist.indexWhere((src) => _sourceMatchesTrack(src, targetTrack));

      if (existingIndex != -1) {
        _player.seekTo(Duration.zero, index: existingIndex);
        _player.play();
      } else {
        bool resolved = false;
        try {
          if (_isLocalTrack(targetTrack)) {
            final src = _localSourceFromTrack(targetTrack);
            if (src != null &&
                mounted &&
                _playbackSessionId == session &&
                _queueJumpGeneration == jumpGen) {
              setState(() {
                _playlist.add(src);
              });
              _player.setAudioSources(
                _playlist,
                initialIndex: _playlist.length - 1,
                initialPosition: Duration.zero,
                useLazyPreparation: true,
              );
              resolved = true;
            }
          } else {
            final cached =
                CachedStreamService.instance.getCachedItem(targetTrack.videoId);
            if (cached != null && File(cached.filePath).existsSync()) {
              final src = AudioSource.uri(File(cached.filePath).uri);
              if (mounted &&
                  _playbackSessionId == session &&
                  _queueJumpGeneration == jumpGen) {
                _onlineTrackMetadata[src.uri] = targetTrack;
                setState(() {
                  _playlist.add(src);
                });
                _player.setAudioSources(
                  _playlist,
                  initialIndex: _playlist.length - 1,
                  initialPosition: Duration.zero,
                  useLazyPreparation: true,
                );
                resolved = true;
              }
            } else {
              final detail = await StreamingService.resolveStreamDetailed(
                targetTrack.videoId,
                interactive: true,
                cancelToken: cancelToken,
              );
              if (!mounted ||
                  _playbackSessionId != session ||
                  _queueJumpGeneration != jumpGen ||
                  cancelToken.isCancelled) {
                return;
              }
              if (detail != null) {
                final src = await _materializeSource(Uri.parse(detail.url));
                if (src != null &&
                    mounted &&
                    _playbackSessionId == session &&
                    _queueJumpGeneration == jumpGen &&
                    !cancelToken.isCancelled) {
                  _onlineTrackMetadata[src.uri] = targetTrack;
                  _resolvedStreamInfo[src.uri] = detail;
                  _registerCachedStreamMeta(src, targetTrack,
                      streamUrl: detail.url);

                  setState(() {
                    _playlist.add(src);
                  });

                  _player.setAudioSources(
                    _playlist,
                    initialIndex: _playlist.length - 1,
                    initialPosition: Duration.zero,
                    useLazyPreparation: true,
                  );
                  resolved = true;
                }
              } else {
                _logs.insert(0, '[queue] Skip: ${targetTrack.title} (no URL)');
                _showOfflineSnackBar(
                    message:
                        'Unable to stream "${targetTrack.title}". All stream sources failed. Trying next track...',
                    important: true);
              }
            }
          }
        } catch (e) {
          if (_queueJumpGeneration == jumpGen) {
            _logs.insert(0, '[queue] Error resolving ${targetTrack.title}: $e');
            _showOfflineSnackBar();
          }
        }

        if (!mounted ||
            _playbackSessionId != session ||
            _queueJumpGeneration != jumpGen) {
          return;
        }

        // If this track failed to resolve (e.g. broken / geo-blocked / offline), auto-skip to next track in queue
        if (!resolved && queueIndex + 1 < _currentUiQueue.length) {
          unawaited(_playQueueIndex(queueIndex + 1));
          return;
        }
      }

      // Surf-debounced lookahead window shift: preload next track in queue
      if (queueIndex + 1 < _currentUiQueue.length &&
          mounted &&
          _playbackSessionId == session &&
          _queueJumpGeneration == jumpGen) {
        final nextTrack = _currentUiQueue[queueIndex + 1];
        _scheduleLookahead(
          (token) => _ensureTrackInPlaylist(
            nextTrack,
            sessionId: session,
            cancelToken: token,
          ),
          immediate: _isTrackLocallyReady(nextTrack),
        );
      }
    } finally {
      if (_queueJumpGeneration == jumpGen &&
          identical(_activeQueueJumpCancelToken, cancelToken)) {
        _activeQueueJumpCancelToken = null;
      }
    }
  }

  void _reorderQueue(int oldIndex, int newIndex) {
    setState(() {
      if (oldIndex < newIndex) {
        newIndex -= 1;
      }
      final item = _currentUiQueue.removeAt(oldIndex);
      _currentUiQueue.insert(newIndex, item);

      // Attempt to reorder _playlist to match if the items are resolved
      final resolvedOldIndex =
          _playlist.indexWhere((src) => _sourceMatchesTrack(src, item));
      if (resolvedOldIndex != -1) {
        // Find the resolved new index based on the nearest resolved neighbor
        // This is complex, so for simplicity we just reorder the UI queue and
        // let the audio engine rely on `_playlist`'s current order unless we
        // fully reconstruct `_playlist`.
        // For now, we will just move the item in `_playlist` to the end if we can't figure it out,
        // or ideally, we'd rebuild `_playlist` securely based on `_currentUiQueue`.

        // Simple reconstruction of `_playlist` based on `_currentUiQueue` order
        final newPlaylist = <AudioSource>[];
        for (final track in _currentUiQueue) {
          final existingSrc = _playlist.firstWhere(
              (src) => _sourceMatchesTrack(src, track),
              orElse: () => AudioSource.uri(Uri()) // Dummy that won't match
              );
          if (existingSrc.uri.toString().isNotEmpty) {
            newPlaylist.add(existingSrc);
          }
        }
        _playlist
          ..clear()
          ..addAll(newPlaylist);

        final currentIndex = _status.value.currentIndex;
        _player.setAudioSources(
          _playlist,
          initialIndex: currentIndex >= 0 && currentIndex < _playlist.length
              ? currentIndex
              : 0,
          initialPosition:
              Duration(seconds: _status.value.positionSeconds.toInt()),
          useLazyPreparation: true,
        );
      }
    });
  }

  void _removeFromQueue(int index) {
    if (index < 0 || index >= _currentUiQueue.length) return;
    setState(() {
      final removedTrack = _currentUiQueue.removeAt(index);

      int playlistIndex = _playlist
          .indexWhere((src) => _sourceMatchesTrack(src, removedTrack));

      if (playlistIndex != -1) {
        _playlist.removeAt(playlistIndex);
      } else if (index < _playlist.length) {
        _playlist.removeAt(index);
      }

      final currentIndex = _status.value.currentIndex;
      if (_playlist.isNotEmpty) {
        int newIndex = currentIndex;
        if (playlistIndex != -1 && playlistIndex < currentIndex) {
          newIndex = (currentIndex - 1).clamp(0, _playlist.length - 1);
        } else if (newIndex >= _playlist.length) {
          newIndex = _playlist.length - 1;
        }

        _player.setAudioSources(
          _playlist,
          initialIndex: newIndex,
          initialPosition:
              Duration(seconds: _status.value.positionSeconds.toInt()),
          useLazyPreparation: true,
        );
      } else {
        _player.stop();
      }
    });
    _saveQueue();
    _logs.insert(0, '[queue] Removed track from queue at index $index');
  }

  void _clearQueue() {
    _playbackSessionId++;
    setState(() {
      _currentUiQueue.clear();
      _playlist.clear();
      _player.stop();
    });
    _saveQueue();
    _logs.insert(0, '[queue] Queue cleared.');
  }

  void _shuffleQueue() {
    if (_currentUiQueue.length <= 1) return;
    setState(() {
      final currentIndex = _status.value.currentIndex;
      TrackInfo? currentTrack;
      AudioSource? currentSource;

      if (currentIndex >= 0 && currentIndex < _currentUiQueue.length) {
        currentTrack = _currentUiQueue[currentIndex];
      }
      if (currentIndex >= 0 && currentIndex < _playlist.length) {
        currentSource = _playlist[currentIndex];
      }

      final remainingTracks = List<TrackInfo>.from(_currentUiQueue);
      if (currentTrack != null) {
        remainingTracks.remove(currentTrack);
      }
      remainingTracks.shuffle();

      _currentUiQueue.clear();
      if (currentTrack != null) {
        _currentUiQueue.add(currentTrack);
      }
      _currentUiQueue.addAll(remainingTracks);

      final newPlaylist = <AudioSource>[];
      if (currentSource != null) {
        newPlaylist.add(currentSource);
      }
      for (final track in remainingTracks) {
        final existingSrc = _playlist.firstWhere(
            (src) => _sourceMatchesTrack(src, track),
            orElse: () => AudioSource.uri(Uri()));
        if (existingSrc.uri.toString().isNotEmpty) {
          newPlaylist.add(existingSrc);
        }
      }

      _playlist
        ..clear()
        ..addAll(newPlaylist);

      _player.setAudioSources(
        _playlist,
        initialIndex: 0,
        initialPosition:
            Duration(seconds: _status.value.positionSeconds.toInt()),
        useLazyPreparation: true,
      );
    });
    _saveQueue();
    _logs.insert(0, '[queue] Queue shuffled.');
  }

  Future<void> _queueNextTrack(TrackInfo track) async {
    _isFtpDownloading = false;
    final AudioSource? src;
    if (_isLocalTrack(track)) {
      src = _localSourceFromTrack(track);
    } else {
      final uri = track.videoId.startsWith('http')
          ? Uri.parse(track.videoId)
          : Uri.file(track.videoId, windows: Platform.isWindows);
      src = await _materializeSource(uri);
    }
    if (src == null) {
      _logs.insert(
          0, '[queue] Failed to materialize source for: ${track.title}');
      return;
    }
    final resolvedSrc = src;

    if (resolvedSrc.uri.scheme != 'file') {
      _onlineTrackMetadata[resolvedSrc.uri] = track;
    }

    final currentIdx = _status.value.currentIndex;
    final insertIdx = (currentIdx >= 0 && currentIdx < _playlist.length)
        ? currentIdx + 1
        : _playlist.length;

    setState(() {
      if (insertIdx >= _currentUiQueue.length) {
        _currentUiQueue.add(track);
        _playlist.add(resolvedSrc);
      } else {
        _currentUiQueue.insert(insertIdx, track);
        _playlist.insert(insertIdx, resolvedSrc);
      }
    });

    _player.setAudioSources(
      _playlist,
      initialIndex: currentIdx >= 0 ? currentIdx : 0,
      initialPosition: Duration(seconds: _status.value.positionSeconds.toInt()),
      useLazyPreparation: true,
    );

    _saveQueue();
    _logs.insert(0, '[queue] Appended to Play Next: ${track.title}');
  }

  Future<void> _handleDeletedTrack(String filePath) async {
    final normTarget = CueVirtualPath.normalizedKey(filePath);
    final isVirtualTarget = CueVirtualPath.isVirtual(filePath);
    final currentIdx = _status.value.currentIndex;
    final isCurrentPlaying = currentIdx >= 0 &&
        currentIdx < _currentUiQueue.length &&
        (isVirtualTarget
            ? CueVirtualPath.normalizedKey(_currentUiQueue[currentIdx].videoId) ==
                normTarget
            : FileDeletionHelper.normalizeFilePath(
                    CueVirtualPath.strip(_currentUiQueue[currentIdx].videoId)) ==
                FileDeletionHelper.normalizeFilePath(filePath));

    if (isCurrentPlaying) {
      if (_currentUiQueue.length > 1) {
        _player.next();
      } else {
        _player.stop();
      }
    }

    setState(() {
      final removedTracks = <TrackInfo>[];
      _currentUiQueue.removeWhere((t) {
        final matches = isVirtualTarget
            ? CueVirtualPath.normalizedKey(t.videoId) == normTarget
            : FileDeletionHelper.normalizeFilePath(
                    CueVirtualPath.strip(t.videoId)) ==
                FileDeletionHelper.normalizeFilePath(filePath);
        if (matches) {
          removedTracks.add(t);
        }
        return matches;
      });
      _playlist.removeWhere((src) {
        if (removedTracks.any((t) => _sourceMatchesTrack(src, t))) {
          return true;
        }
        if (!isVirtualTarget && src.uri.scheme == 'file') {
          final p = _safeFilePathFromUri(src.uri);
          return p != null &&
              FileDeletionHelper.normalizeFilePath(CueVirtualPath.strip(p)) ==
                  FileDeletionHelper.normalizeFilePath(filePath);
        }
        return false;
      });
    });

    if (_playlist.isNotEmpty) {
      int newIndex = _status.value.currentIndex;
      if (newIndex >= _playlist.length) newIndex = _playlist.length - 1;
      if (newIndex < 0) newIndex = 0;
      _player.setAudioSources(
        _playlist,
        initialIndex: newIndex,
        autoPlay: _status.value.isPlaying,
      );
    } else {
      _player.stop();
    }

    _saveQueue();
    _logs.insert(
        0, '[delete] Removed deleted track from active queue and re-synced player: $filePath');
  }

  /// Plays tracks selected from the Recently Played history list.
  Future<void> _playHistoryTracks(
    List<RecentlyPlayedTrack> tracks, {
    int initialIndex = 0,
  }) async {
    if (tracks.isEmpty) return;

    // We can convert RecentlyPlayedTrack to TrackInfo and re-use _playOnlineTracks
    // because it handles both local file paths and online streams smoothly due to our earlier fixes.
    final trackInfos = tracks
        .map((t) => TrackInfo(
              videoId: t.videoId,
              title: t.title,
              artist: t.artist,
              artistId: t.artistId,
              thumbnailUrl: t.thumbnailUrl,
              durationSeconds: t.durationSeconds,
            ))
        .toList();

    await _playOnlineTracks(trackInfos, initialIndex: initialIndex);
  }

  /// Plays tracks selected from the Liked Songs list.
  Future<void> _playLikedSongs(
    List<LikedSong> tracks, {
    int initialIndex = 0,
  }) async {
    if (tracks.isEmpty) return;

    final trackInfos = tracks
        .map((t) => TrackInfo(
              videoId: t.videoId,
              title: t.title,
              artist: t.artist,
              artistId: t.artistId,
              thumbnailUrl: t.thumbnailUrl,
              durationSeconds: t.durationSeconds,
            ))
        .toList();

    await _playOnlineTracks(trackInfos, initialIndex: initialIndex);
  }

  /// Plays tracks selected from the Cached Streams list as an offline playlist queue.
  Future<void> _playCachedStreams(
    List<CachedStreamItem> tracks, {
    int initialIndex = 0,
  }) async {
    _isFtpDownloading = false;
    if (tracks.isEmpty) return;

    _lastLoggedStreamError = '';
    _retriedStreamVideoIds.clear();
    _lookaheadDebounceTimer?.cancel();
    _lookaheadCancelToken?.cancel();
    _activeQueueJumpCancelToken?.cancel();
    _queueJumpGeneration++;
    _playbackSessionId++;
    final session = _playbackSessionId;

    final sources = <AudioSource>[];
    final uiQueue = <TrackInfo>[];
    int resolvedIndex = 0;

    for (int i = 0; i < tracks.length; i++) {
      final t = tracks[i];
      final file = File(t.filePath);
      if (file.existsSync()) {
        final src = AudioSource.uri(file.uri);
        sources.add(src);
        final trackInfo = TrackInfo(
          videoId: t.videoId.isNotEmpty ? t.videoId : t.filePath,
          title: t.title,
          artist: t.artist,
          thumbnailUrl: t.thumbnailUrl,
          durationSeconds: t.durationSeconds,
          album: t.album,
          albumId: t.albumId,
          albumArtist: t.albumArtist,
          trackNumber: t.trackNumber,
        );
        _onlineTrackMetadata[src.uri] = trackInfo;
        uiQueue.add(trackInfo);
        if (i == initialIndex) {
          resolvedIndex = sources.length - 1;
        }
      } else if (t.videoId.isNotEmpty &&
          !t.videoId.contains(Platform.pathSeparator)) {
        // Cached file missing (evicted by OS temp cleaning), queue online stream
        uiQueue.add(TrackInfo(
          videoId: t.videoId,
          title: t.title,
          artist: t.artist,
          thumbnailUrl: t.thumbnailUrl,
          durationSeconds: t.durationSeconds,
          album: t.album,
          albumId: t.albumId,
          albumArtist: t.albumArtist,
          trackNumber: t.trackNumber,
        ));
      }
    }

    if (sources.isEmpty) {
      if (uiQueue.isNotEmpty) {
        await _playOnlineTracks(uiQueue, initialIndex: initialIndex);
      }
      return;
    }

    if (!mounted || _playbackSessionId != session) return;

    setState(() {
      _currentUiQueue
        ..clear()
        ..addAll(uiQueue);

      _playlist
        ..clear()
        ..addAll(sources);
    });

    _player.setAudioSources(
      _playlist,
      initialIndex: resolvedIndex.clamp(0, _playlist.length - 1),
      initialPosition: Duration.zero,
      useLazyPreparation: true,
    );

    _saveQueue();
    _showNowPlayingScreen();
  }

  String _nameFromSource(AudioSource source) {
    if (_onlineTrackMetadata.containsKey(source.uri)) {
      return _onlineTrackMetadata[source.uri]!.title;
    }
    if (source.title != null && source.title!.isNotEmpty) {
      return source.title!;
    }
    final uri = source.uri;
    if (uri.scheme == 'file') {
      final p = _safeFilePathFromUri(uri);
      if (p == null || p.isEmpty) {
        return uri.toString();
      }
      final sep = Platform.pathSeparator;
      final i = p.lastIndexOf(sep);
      return i >= 0 ? p.substring(i + 1) : p;
    }
    if (uri.pathSegments.isNotEmpty) {
      final last = uri.pathSegments.last;
      if (last.isNotEmpty) return last;
    }
    return uri.toString();
  }

  String _subtitleFromSource(AudioSource source) {
    if (_onlineTrackMetadata.containsKey(source.uri)) {
      return _onlineTrackMetadata[source.uri]!.artist;
    }
    if (source.artist != null && source.artist!.isNotEmpty) {
      return source.artist!;
    }
    final uri = source.uri;
    if (uri.scheme == 'file') {
      final p = _safeFilePathFromUri(uri);
      return (p == null || p.isEmpty) ? uri.toString() : p;
    }
    return uri.toString();
  }

  String? _artistIdFromSource(AudioSource source) {
    if (_onlineTrackMetadata.containsKey(source.uri)) {
      return _onlineTrackMetadata[source.uri]!.artistId;
    }
    return null;
  }

  int? _durationFromSource(AudioSource source) {
    if (_onlineTrackMetadata.containsKey(source.uri)) {
      return _onlineTrackMetadata[source.uri]!.durationSeconds;
    }
    if (source.duration != null && source.duration!.inSeconds > 0) {
      return source.duration!.inSeconds;
    }
    return null;
  }

  String _codecFromCurrentTrack() {
    final status = _status.value;
    final idx = status.currentIndex;
    if (idx < 0 || idx >= _playlist.length) return 'AUDIO';
    final src = _playlist[idx];
    final filePath = _safeFilePathFromUri(src.uri);
    final candidate =
        filePath ?? (src.uri.path.isNotEmpty ? src.uri.path : '');
    if (candidate.isEmpty) return 'AUDIO';
    final name = candidate.toLowerCase().split('?').first;
    if (name.endsWith('.flac')) return 'FLAC';
    if (name.endsWith('.dsf')) return 'DSF';
    if (name.endsWith('.dff')) return 'DFF';
    if (name.endsWith('.wav')) return 'WAV';
    if (name.endsWith('.aiff') || name.endsWith('.aif')) return 'AIFF';
    if (name.endsWith('.alac')) return 'ALAC';
    if (name.endsWith('.opus')) return 'OPUS';
    if (name.endsWith('.ogg')) return 'OGG';
    if (name.endsWith('.m4a')) return 'M4A';
    if (name.endsWith('.aac')) return 'AAC';
    if (name.endsWith('.mp3')) return 'MP3';
    if (name.endsWith('.wv')) return 'WV';
    if (name.endsWith('.ape')) return 'APE';
    // Never extract random substrings from track titles or unknown extensions
    return 'AUDIO';
  }

  Future<void> _playNetworkFile(
      String filePath, String title, String artist) async {
    _isFtpDownloading = false;
    _playbackSessionId++;
    final session = _playbackSessionId;
    final file = File(filePath);
    final src = AudioSource.file(filePath, title: title, artist: artist);

    if (!mounted || _playbackSessionId != session) return;

    setState(() {
      _currentUiQueue.clear();
      _currentUiQueue.add(TrackInfo(
        videoId: file.absolute.path,
        title: title,
        artist: artist,
        thumbnailUrl: null,
      ));
      _playlist.clear();
      _playlist.add(src);
    });

    _player.setAudioSources(
      _playlist,
      initialIndex: 0,
      initialPosition: Duration.zero,
      useLazyPreparation: true,
    );

    _saveQueue();

    final msg = _player.getLastError();
    if (msg.isNotEmpty) {
      _logs.insert(0, '[network-play] $msg');
      setState(() {});
    }

    _showNowPlayingScreen();
  }

  Future<void> _playRemoteQueue(
    List<TrackInfo> tracks,
    List<AudioSource> sources,
    int initialIndex,
  ) async {
    if (tracks.isEmpty || sources.isEmpty || tracks.length != sources.length) {
      return;
    }
    _isFtpDownloading = false;
    _playbackSessionId++;
    final safeIndex = initialIndex.clamp(0, tracks.length - 1);

    _currentUiQueue.clear();
    _playlist.clear();
    for (int i = 0; i < tracks.length; i++) {
      _onlineTrackMetadata[sources[i].uri] = tracks[i];
      _currentUiQueue.add(tracks[i]);
      _playlist.add(sources[i]);
    }

    setState(() {});

    _player.setAudioSources(
      _playlist,
      initialIndex: safeIndex,
      initialPosition: Duration.zero,
      useLazyPreparation: true,
    );

    _saveQueue();
    _showNowPlayingScreen();
  }

  Future<void> _playFtpFolder(
      List<dynamic> dynamicEntries, dynamic config, int initialIndex) async {
    final entries = dynamicEntries.cast<FtpFileEntry>();
    if (entries.isEmpty) return;
    final ftpConfig = config as FtpConfig;
    final safeInitialIndex = initialIndex.clamp(0, entries.length - 1);

    _playbackSessionId++;
    final session = _playbackSessionId;

    _isFtpDownloading = false;
    _activeFtpConfig = ftpConfig;
    _pendingFtpDownloads = List.from(entries);

    final messenger = ScaffoldMessenger.of(context);

    try {
      // Stream directly via local HTTP-to-FTP byte-range relay (no full-file
      // download wait before playback starts).
      final firstRelayUrl = await LocalMediaServer.instance
          .registerFtpTrack(ftpConfig, entries[safeInitialIndex]);
      if (!mounted || _playbackSessionId != session) return;

      if (firstRelayUrl != null) {
        _currentUiQueue.clear();
        _playlist.clear();

        for (int i = 0; i < entries.length; i++) {
          final entry = entries[i];
          final relayUrl = i == safeInitialIndex
              ? firstRelayUrl
              : await LocalMediaServer.instance
                  .registerFtpTrack(ftpConfig, entry);
          if (!mounted || _playbackSessionId != session) return;
          if (relayUrl == null) {
            throw StateError('Failed to register FTP relay for ${entry.name}');
          }
          final trackInfo = TrackInfo(
            videoId: relayUrl,
            title: entry.name,
            artist: ftpConfig.name,
            thumbnailUrl: null,
          );
          final src = AudioSource.network(
            relayUrl,
            title: entry.name,
            artist: ftpConfig.name,
          );
          _onlineTrackMetadata[src.uri] = trackInfo;
          _currentUiQueue.add(trackInfo);
          _playlist.add(src);
        }

        setState(() {});

        _player.setAudioSources(
          _playlist,
          initialIndex: safeInitialIndex,
          initialPosition: Duration.zero,
          useLazyPreparation: true,
        );

        _saveQueue();
        _showNowPlayingScreen();
        return;
      }

      // Fallback if local HTTP relay server could not bind: download to cache.
      messenger.showSnackBar(
        SnackBar(
          content: Text('Starting playback for ${entries.length} FTP tracks...'),
          duration: const Duration(seconds: 2),
        ),
      );

      final supportDir = await getApplicationSupportDirectory();
      final cacheDir = p.join(supportDir.path, 'ftp_cache', ftpConfig.id);
      final cacheDirFile = Directory(cacheDir);
      if (!await cacheDirFile.exists()) {
        await cacheDirFile.create(recursive: true);
      }

      if (!mounted || _playbackSessionId != session) return;

      _currentUiQueue.clear();
      _playlist.clear();

      for (var entry in entries) {
        final cachePath = p.join(cacheDir, entry.name);
        _currentUiQueue.add(TrackInfo(
          videoId: cachePath,
          title: entry.name,
          artist: ftpConfig.name,
          thumbnailUrl: null,
        ));
        _playlist.add(AudioSource.file(cachePath,
            title: entry.name, artist: ftpConfig.name));
      }

      setState(() {});

      final initialEntry = entries[safeInitialIndex];
      final initialPath = p.join(cacheDir, initialEntry.name);
      final initialFile = File(initialPath);

      if (!await initialFile.exists()) {
        messenger.showSnackBar(
          SnackBar(
              content:
                  Text('Downloading first track: ${initialEntry.name}...')),
        );
        final ok = await FtpService.downloadFile(
            ftpConfig, initialEntry.path, initialFile);
        if (!ok) {
          throw StateError('Failed to download ${initialEntry.name}');
        }
      }

      if (!mounted || _playbackSessionId != session) return;

      _player.setAudioSources(
        _playlist,
        initialIndex: safeInitialIndex,
        initialPosition: Duration.zero,
        useLazyPreparation: true,
      );

      _saveQueue();
      _showNowPlayingScreen();

      _isFtpDownloading = true;
      _processPendingFtpDownloads(cacheDir, safeInitialIndex);
    } catch (e) {
      debugPrint('[NetworkSources] Error playing FTP folder: $e');
      messenger.showSnackBar(SnackBar(content: Text('Error: $e')));
    }
  }

  Future<void> _processPendingFtpDownloads(
      String cacheDir, int startIndex) async {
    if (_activeFtpConfig == null || _pendingFtpDownloads.isEmpty) {
      _isFtpDownloading = false;
      return;
    }

    // Determine the order to download (start from the track AFTER initialIndex, then loop around if needed)
    final downloadQueue = <FtpFileEntry>[];
    for (int i = startIndex + 1; i < _pendingFtpDownloads.length; i++) {
      downloadQueue.add(_pendingFtpDownloads[i]);
    }
    // We can also download the ones before startIndex if we want, but let's just do forward for now.

    for (var entry in downloadQueue) {
      if (!_isFtpDownloading) break; // User cancelled or started another list

      final filePath = p.join(cacheDir, entry.name);
      final file = File(filePath);

      if (await file.exists()) {
        continue; // Already downloaded
      }

      try {
        debugPrint('[FTP Download] Background fetching: ${entry.name}');
        final success =
            await FtpService.downloadFile(_activeFtpConfig!, entry.path, file);
        if (success) {
          debugPrint('[FTP Download] Finished: ${entry.name}');
        } else {
          debugPrint('[FTP Download] Failed: ${entry.name}');
        }
      } catch (e) {
        debugPrint('[FTP Download] Error on ${entry.name}: $e');
      }
    }
    _isFtpDownloading = false;
  }

  void _openArtistProfile(String artistName, {String? artistId}) {
    final clean = artistName.trim();
    if (clean.isEmpty || clean == 'Unknown Artist' || clean == 'Local File') return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ArtistProfileScreen(
          artistId: artistId,
          artistName: clean,
          onPlayTracks: _playOnlineTracks,
        ),
      ),
    );
  }

void _showNowPlayingScreen() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: false,
      constraints: BoxConstraints(
        maxWidth: MediaQuery.of(context).size.width,
        maxHeight: MediaQuery.of(context).size.height,
      ),
      builder: (context) {
        return ValueListenableBuilder<TrackMetadata>(
          valueListenable: _metadata,
          builder: (context, meta, _) {
            final idx = _status.value.currentIndex;
            final hasTrack =
                _playlist.isNotEmpty && idx >= 0 && idx < _playlist.length;
            final currentSource = hasTrack ? _playlist[idx] : null;

            final currentSourceType = (hasTrack &&
                    !_onlineTrackMetadata.containsKey(currentSource!.uri))
                ? 'local'
                : 'online';

            final currentVideoId = (hasTrack && currentSourceType == 'online')
                ? _onlineTrackMetadata[currentSource!.uri]?.videoId
                : null;

            final currentArtistId = (hasTrack && currentSourceType == 'online')
                ? (_onlineTrackMetadata[currentSource!.uri]?.artistId ??
                    (idx >= 0 && idx < _currentUiQueue.length
                        ? _currentUiQueue[idx].artistId
                        : null))
                : null;

            final requestId = _metadataRequestId;
            return NowPlayingScreen(
              onFindArtwork: currentSource != null && !_isArtworkFetchPending &&
                      (meta.trackArtwork?.isEmpty ?? true)
                  ? () => _findArtwork(context, currentSource, meta, requestId)
                  : null,
              statusNotifier: _status,
              player: _player,
              albumArt: meta.trackArtwork,
              album: meta.album,
              artist: meta.artist,
              artistId: currentArtistId ?? meta.artistId,
              getArtist: (index) {
                if (index >= 0 && index < _currentUiQueue.length && _currentUiQueue[index].artist.isNotEmpty) {
                  return _currentUiQueue[index].artist;
                }
                if (index >= 0 && index < _playlist.length) {
                  return _subtitleFromSource(_playlist[index]);
                }
                return _metadata.value.artist;
              },
              getArtistId: (index) {
                if (index >= 0 && index < _currentUiQueue.length && _currentUiQueue[index].artistId != null) {
                  return _currentUiQueue[index].artistId;
                }
                if (index >= 0 && index < _playlist.length) {
                  return _artistIdFromSource(_playlist[index]);
                }
                return _metadata.value.artistId;
              },
              getStreamUrl: (index) {
                if (index >= 0 && index < _playlist.length) {
                  final uri = _playlist[index].uri;
                  if (uri.scheme == 'http' || uri.scheme == 'https') {
                    return uri.toString();
                  }
                }
                return null;
              },
              codec: _codecFromCurrentTrack(),
              durationOverride:
                  hasTrack ? _durationFromSource(currentSource!) : null,
              videoId: currentVideoId,
              getTitle: (index) => (index >= 0 && index < _playlist.length)
                  ? _nameFromSource(_playlist[index])
                  : 'No track selected',
              onMinimize: () => Navigator.of(context).pop(),
              queue: _currentUiQueue,
              onPlayQueueIndex: _playQueueIndex,
              onReorderQueue: _reorderQueue,
              onRemoveFromQueue: _removeFromQueue,
              onClearQueue: _clearQueue,
              onShuffleQueue: _shuffleQueue,
              sourceType: currentSourceType,
              onPlayTracks: _playOnlineTracks,
              analyzerEnabled: _analyzerEnabled,
              analyzerType: _analyzerType,
              analyzerAutoFit: _analyzerAutoFit,
              analyzerShowGrids: _analyzerShowGrids,
              outputSampleRate: _outputSampleRate,
              outputFormat: _outputFormat,
              onAnalyzerEnabledChanged: (v) {
                setState(() => _analyzerEnabled = v);
                _player.setAnalyzerEnabled(v);
                _saveEngineSettings();
              },
              onNavigateToHistory: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => RecentlyPlayedScreen(
                      onPlayTracks: _playHistoryTracks,
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ShowCaseWidget(
      onStart: (index, key) {
        if (key == _homeTabKey) {
          setState(() => _tabIndex = 0);
          PreferencesStore.instance.setInt('app_main_tab_index', 0);
        } else if (key == _libraryTabKey) {
          setState(() => _tabIndex = 1);
          PreferencesStore.instance.setInt('app_main_tab_index', 1);
        } else if (key == _effectsTabKey || key == _effectsKnobKey) {
          setState(() => _tabIndex = 2);
          PreferencesStore.instance.setInt('app_main_tab_index', 2);
        } else if (key == _settingsTabKey) {
          setState(() => _tabIndex = 3);
          PreferencesStore.instance.setInt('app_main_tab_index', 3);
        }
      },
      onComplete: (index, key) {
        if (mounted) {
          setState(() => _tabIndex = 0);
          PreferencesStore.instance.setInt('app_main_tab_index', 0);
        }
      },
      builder: (showContext) {
        _showcaseContext = showContext;
        return Scaffold(
          backgroundColor: context.bgDark,
          // appBar: AppBar(title: const Text('MiniAudio Playlist Demo')),
          body: IndexedStack(
            index: _tabIndex,
            children: [
              HomeScreen(
                onPlayTracks: _playOnlineTracks,
                onGoToDownloads: _goToLibraryTracks,
                isNested: false,
              ),
              LibraryScreen(
                key: _libraryScreenKey,
                onPlayFolder: _playFolder,
                onPlayLikedSongs: _playLikedSongs,
                onPlayCachedStreams: _playCachedStreams,
                onPlayTracks: _playOnlineTracks,
                onQueueTrack: _queueNextTrack,
                onDeleteTrack: _handleDeletedTrack,
                player: _player,
                onPlayNetworkFile: _playNetworkFile,
                onPlayFtpFolder: _playFtpFolder,
                onPlayRemoteQueue: _playRemoteQueue,
                isNested: false,
                initialTabIndex: _librarySubTabIndex,
              ),
              EffectsScreen(
                isActive: _tabIndex == 2,
                effectsKnobKey: _effectsKnobKey,
                player: _player,
                analyzerEnabled: _analyzerEnabled,
                analyzerType: _analyzerType,
                analyzerAutoFit: _analyzerAutoFit,
                analyzerShowGrids: _analyzerShowGrids,
                analyzerLogScale: _analyzerLogScale,
                outputSampleRate: _outputSampleRate,
                spectrumStyle: _spectrumStyle,
              ),
              SettingsScreen(
                  onTriggerShowcase: () => _checkAndShowOnboarding(force: true),
                  exclusiveMode: _exclusiveMode,
                  onExclusiveModeChanged: (v) {
                    setState(() => _exclusiveMode = v);
                    _saveEngineSettings();
                  },
                  player: _player,
                  analyzerEnabled: _analyzerEnabled,
                  onAnalyzerEnabledChanged: (v) {
                    setState(() => _analyzerEnabled = v);
                    _player.setAnalyzerEnabled(v);
                    _saveEngineSettings();
                  },
                  analyzerType: _analyzerType,
                  onAnalyzerTypeChanged: (v) {
                    setState(() => _analyzerType = v);
                    _saveEngineSettings();
                  },
                  onPlayNetworkFile: _playNetworkFile,
                  onPlayFtpFolder: _playFtpFolder,
                  onPlayRemoteQueue: _playRemoteQueue,
                  analyzerAutoFit: _analyzerAutoFit,
                  onAnalyzerAutoFitChanged: (v) {
                    setState(() => _analyzerAutoFit = v);
                    _saveEngineSettings();
                  },
                  analyzerShowGrids: _analyzerShowGrids,
                  onAnalyzerShowGridsChanged: (v) {
                    setState(() => _analyzerShowGrids = v);
                    _saveEngineSettings();
                  },
                  analyzerLogScale: _analyzerLogScale,
                  onAnalyzerLogScaleChanged: (v) {
                    setState(() => _analyzerLogScale = v);
                    _saveEngineSettings();
                  },
                  spectrumStyle: _spectrumStyle,
                  onSpectrumStyleChanged: (v) {
                    setState(() => _spectrumStyle = v);
                    _saveEngineSettings();
                  },
                  analyzerSampleSize: _analyzerSampleSize,
                  onAnalyzerSampleSizeChanged: (v) {
                    setState(() => _analyzerSampleSize = v);
                    _player.configureAnalyzer(
                      frameSize: v,
                      windowType: _analyzerWindowType,
                    );
                    _saveEngineSettings();
                  },
                  analyzerWindowType: _analyzerWindowType,
                  onAnalyzerWindowTypeChanged: (v) {
                    setState(() => _analyzerWindowType = v);
                    _player.configureAnalyzer(
                      frameSize: _analyzerSampleSize,
                      windowType: v,
                    );
                    _saveEngineSettings();
                  },
                  outputFormat: _outputFormat,
                  onOutputFormatChanged: (v) {
                    setState(() => _outputFormat = v);
                    _saveEngineSettings();
                    AudioHardwareInspector.inspectAsync(_player);
                  },
                  outputSampleRate: _outputSampleRate,
                  onOutputSampleRateChanged: (v) {
                    setState(() {
                      _outputSampleRate = v;
                      _lastResolvedOutputTarget = null;
                    });
                    _saveEngineSettings();
                  },
                  outputChannels: _outputChannels,
                  onOutputChannelsChanged: (v) {
                    setState(() => _outputChannels = v);
                    _saveEngineSettings();
                  },
                  crossfadeEnabled: _crossfadeEnabled,
                  onCrossfadeEnabledChanged: (v) {
                    setState(() => _crossfadeEnabled = v);
                    _player.setCrossfadeEnabled(v);
                    _saveEngineSettings();
                  },
                  crossfadeDurationMs: _crossfadeDurationMs,
                  onCrossfadeDurationMsChanged: (v) {
                    setState(() => _crossfadeDurationMs = v);
                    _player.setCrossfadeDurationMs(v);
                    _saveEngineSettings();
                  },
                  logs: _logs,
                  logUpdateNotifier: _logUpdateCounter,
                  allowInvalidTls: _allowInvalidTlsForDownloads,
                  onAllowInvalidTlsChanged: (selected) {
                    setState(() => _allowInvalidTlsForDownloads = selected);
                    _logs.insert(
                      0,
                      selected
                          ? '[security] Invalid TLS cert acceptance enabled for fallback downloads.'
                          : '[security] Invalid TLS cert acceptance disabled.',
                    );
                    _logUpdateCounter.value++;
                    _saveEngineSettings();
                  },
                  onPollError: () {
                    final msg = _player.getLastError();
                    _logs.insert(
                        0, '[poll] ${msg.isEmpty ? "(no error)" : msg}');
                    _logUpdateCounter.value++;
                  },
                  onClearNativeError: () {
                    _player.clearLastError();
                    _logs.insert(0, '[action] Cleared native error state');
                    _logUpdateCounter.value++;
                  },
                  onClearLogs: () {
                    _logs.clear();
                    _logUpdateCounter.value++;
                  }),
            ],
          ),
          bottomNavigationBar: Container(
            color: context.bgDark,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ValueListenableBuilder<PlayerStatus>(
                  valueListenable: _status,
                  builder: (context, status, _) {
                    if (_isLoading) {
                      return const ShimmerMiniPlayer();
                    }

                    final idx = status.currentIndex;
                    if (_playlist.isEmpty || idx < 0 || idx >= _playlist.length) {
                      return const SizedBox.shrink();
                    }
                    final src = _playlist[idx];
                    final overrideDuration = _durationFromSource(src);
                    final finalDurationSecs =
                        (overrideDuration != null && overrideDuration > 0)
                            ? overrideDuration.toDouble()
                            : status.durationSeconds;

                    final progress = finalDurationSecs > 0
                        ? (status.positionSeconds / finalDurationSecs)
                            .clamp(0.0, 1.0)
                        : 0.0;

                    return ValueListenableBuilder<TrackMetadata>(
                      valueListenable: _metadata,
                      builder: (context, meta, _) {
                        return AppShowcase(
                          showcaseKey: _miniPlayerKey,
                          title: 'Interactive Playback',
                          description:
                              'Tap to expand full controls, or swipe left/right to skip to next/previous song.',
                          currentStep: 4,
                          totalSteps: 5,
                          child: MiniPlayer(
                            title: _nameFromSource(src),
                            artist: meta.artist,
                            albumArt: meta.albumArt,
                            progress: progress,
                            isPlaying: status.isPlaying,
                            isBuffering: _isPlayerBuffering,
                            onPlayPause: () {
                              if (status.isPlaying) {
                                _player.pause();
                              } else {
                                unawaited(_recheckNotificationPermissionOnPlayback());
                                _player.play();
                              }
                            },
                            onNext: _handleNextTrack,
                            onPrevious: () => _player.previous(),
                            onTap: _showNowPlayingScreen,
                            onArtistTap: () {
                              final idx = status.currentIndex;
                              String? curArtistId = meta.artistId;
                              if (curArtistId == null && idx >= 0 && idx < _currentUiQueue.length) {
                                curArtistId = _currentUiQueue[idx].artistId;
                              }
                              _openArtistProfile(meta.artist, artistId: curArtistId);
                            },
                            onSeek: (p) {
                              if (finalDurationSecs > 0) {
                                _player.seekTo(Duration(
                                    milliseconds: (p * finalDurationSecs * 1000).toInt()));
                              }
                            },
                          ),
                        );
                      },
                    );
                  },
                ),
                M3ENavigationBar(
                selectedIndex: _tabIndex,
                onDestinationSelected: (i) {
                  setState(() => _tabIndex = i);
                  PreferencesStore.instance.setInt('app_main_tab_index', i);
                },
                indicatorStyle: M3ENavBarIndicatorStyle.pill,
                labelBehavior: M3ENavBarLabelBehavior.alwaysShow,
                backgroundColor: context.bgDark,
                indicatorColor:
                    context.activeNavigation.withValues(alpha: 0.22),
                destinations: [
                  M3ENavigationBarDestination(
                    icon: AppShowcase(
                      showcaseKey: _homeTabKey,
                      title: 'Welcome to SautiPlay',
                      description:
                          'Your high-fidelity audio hub. Discover trending tracks, online music & curated recommendations.',
                      currentStep: 1,
                      totalSteps: 5,
                      child: const Icon(Icons.home_rounded),
                    ),
                    label: context.strings.navHome,
                  ),
                  M3ENavigationBarDestination(
                    icon: AppShowcase(
                      showcaseKey: _libraryTabKey,
                      title: 'Music Library',
                      description:
                          'Your offline audio vault. Browse local files, playlists, artists, albums & network sources.',
                      currentStep: 2,
                      totalSteps: 5,
                      child: const Icon(SautiIcons.playlists),
                    ),
                    label: context.strings.navLibrary,
                  ),
                  M3ENavigationBarDestination(
                    icon: AppShowcase(
                      showcaseKey: _effectsTabKey,
                      title: 'Sauti DSP & EQ',
                      description:
                          'Tailor your sound with 10-band EQ, Sauti DSP Suite effects & real-time spectrum visualizers.',
                      currentStep: 3,
                      totalSteps: 5,
                      child: const Icon(SautiIcons.audioEngine),
                    ),
                    label: context.strings.navEffects,
                  ),
                  M3ENavigationBarDestination(
                    icon: AppShowcase(
                      showcaseKey: _settingsTabKey,
                      title: 'Settings & Customization',
                      description:
                          'Configure sample rates, exclusive mode, crossfade & re-trigger this tour anytime.',
                      currentStep: 5,
                      totalSteps: 5,
                      child: const Icon(SautiIcons.settings),
                    ),
                    label: context.strings.navSettings,
                  ),
                ],
              ),
               ],
             ),
           ),
         );
       },
     );
   }
 }

/// Bridges incoming DLNA cast requests into SautiPlay's player engine.
class _SautiRendererBridge implements DlnaRendererBridge {
  final _PlayerShellState state;
  _SautiRendererBridge(this.state);

  @override
  Future<void> loadUrl(
    String url, {
    String? title,
    String? artist,
    String? album,
    String? artworkUrl,
  }) async {
    state.playDlnaCast(
      url,
      title ?? 'DLNA Cast',
      artist ?? 'DLNA',
      album: album,
      artworkUrl: artworkUrl,
    );
  }

  @override
  void play() => state._player.play();

  @override
  void pause() => state._player.pause();

  @override
  void stop() => state._player.stop();

  @override
  Future<void> seek(Duration position) async {
    state._player.seekTo(position);
  }

  @override
  void setVolume(double gain) => state._player.setGain(gain.clamp(0.0, 1.0));

  @override
  ({bool playing, Duration position, Duration duration}) snapshot() {
    final st = state._status.value;
    return (
      playing: st.isPlaying,
      position:
          Duration(milliseconds: (st.positionSeconds * 1000).round()),
      duration: Duration(seconds: st.durationSeconds.round()),
    );
  }
}
