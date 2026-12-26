# Changelog

## v1.3.0 — 2026-12-26

- **[Direct NewPipeExtractor v0.27.1 Android Bridge]** Replaced the `yt_extractor` plugin with a direct Kotlin bridge (`NewPipeExtractorBridge.kt`, `com.wambugu.sautiflow/newpipe_extractor`) backed by `com.github.teamnewpipe:NewPipeExtractor:v0.27.1` and OkHttp 4.12.0 on a bounded 4-thread worker pool, with updated R8/ProGuard keep rules (`proguard-rules.pro`), core library desugaring (`desugar_jdk_libs_nio:2.1.5`), and a multi-site-ready Dart resolver (`newpipe_extractor_resolver.dart`) supporting YouTube IDs and full URLs (YouTube, SoundCloud, Bandcamp, PeerTube, media.ccc.de).
- **[Resilient Streaming Resolver & Circuit Breakers]** Refactored `StreamingService` around a persistent background worker isolate (`stream_resolver_worker.dart`), cooperative request cancellation (`stream_cancel_token.dart`), failure classification (`direct_failure.dart`), per-engine adaptive circuit breakers (`youtube_explode` and `newpipe`), hedged SaveTube fallback with retry and negative caching, `expire=`-aware LRU caching, updated `youtube_explode_dart` probe headers / 403 retry fast-fail, and an expanded Stream Extraction Test screen (`stream_extraction_test_screen.dart`).
- **[FFmpeg Static Media Streaming & Cached Stream Hardening]** Updated `ffmpeg_stream_decoder.cpp` for static media files with browser User-Agent, `multiple_requests`, `reconnect_on_network_error`, `131072`-byte probe size, and ICY metadata restricted to radio streams; hardened `CachedStreamService` with a pooled `HttpClient`, fallback-aware download routing, and local artwork handling.
- **[Vinyl Artwork & Album Art Search]** Added a theme-aware spinning vinyl disc fallback in Now Playing when track artwork is missing (`vinyl_artwork.dart`, `vinyl_artwork_test.dart`), plus online cover search and local caching/application (`track_artwork_service.dart`, `album_art_search_dialog.dart`, `track_artwork_test.dart`, `cached_streams_screen.dart`).
- **[Database & Build Reliability]** Made Drift `AppDatabase` schema migrations idempotent (`_addColumnIfNotExists`, `_createIndexIfNotExists`), fixed Windows CMake install-time native asset copying (`sautiplay/windows/CMakeLists.txt`), updated `projectm_visualizer` build configs, tuned Android Gradle memory limits, and added comprehensive unit tests (`streaming_audit_test.dart`: 39/39 passing).

## v1.2.0 — 2026-11-28

- **[Push Event Queue, Direct Seek, Offline Analysis, Device Selection & Silence Skip/Trim]** Added native push event queue and wakeup callback (`AEEventType`, `ae_set_event_wakeup_callback`, `ae_poll_events`), direct seek by seconds or decoder PCM frame (`ae_seek_to_seconds`, `ae_seek_to_pcm_frame`), stateless offline file analysis (`ae_analyze_file` / `AETrackAnalysis` for EBU R128 LUFS, LRA, true peak dBTP, ReplayGain 2.0, BPM + confidence, and silence bounds), desktop output device enumeration/selection (`ae_list_output_devices`, `ae_set_output_device`, `ae_get_output_device`), and configurable silence skipping & edge trimming (`AESilenceConfig`, `ae_set_silence_config`, `ae_get_skipped_silence_ms`), with Dart FFI bindings, `MiniAudioPlayer` APIs, and `test/audit_features_test.dart`.
- **[Personal SOFA HRTF & 5.1/7.1 Surround Bass Management]** Integrated `libmysofa` (`dsp/sofa_hrtf_dsp.h`, `third_party/libmysofa`, `third_party/zlib`) for AES69 personal SOFA HRTF loading from file or memory (`ae_dsp_load_sofa_hrtf_file/memory`, `AESofaHrtfInfo`) with six bundled SOFA presets in SautiPlay (`MIT KEMAR Normal/Large Pinna`, `ARI DTF NH2`, `ARI HRTF NH898`, `CIPIC Subject 003`, `LISTEN IRC 1002`); added discrete 5.1/7.1 bass management & speaker calibration (`dsp/bass_management_dsp.h`, `AE_DSP_NODE_BASS_MANAGEMENT`, crossover/LFE LPF/gain/mode, per-speaker size/trim/delay) and SautiPlay EQ/isolate integration.
- **[4-Path True-Stereo NUPOLS Convolver & IR Resampling]** Upgraded `FFTConvolverDSP` (`dsp/fft_convolver_dsp.h`) to 4-path true-stereo non-uniformly partitioned overlap-save (NUPOLS) convolution with automatic `r8brain` IR resampling to engine sample rate, hardened native file/memory IR decoding (`ae_dsp_load_convolver_ir_ex/file/memory`, `AEConvolverInfo`), and hardened `WavParser` with unit tests (`sautiplay/test/wav_parser_test.dart`).
- **[Real-Time Reorderable DSP Signal Chain]** Added a real-time-safe 26-node reorderable DSP rack (`AEDspNodeId`, `ae_get_dsp_node_count`, `ae_set_dsp_chain_order`, `ae_get_dsp_chain_order`, `ae_reset_dsp_chain_order`) with a drag-to-reorder SautiPlay UI (`dsp_chain_order_sheet.dart`), profile persistence, diagnostics/signal-path updates, and unit/API tests (`dsp_chain_order_test.dart`, `tests/test_engine_api.cpp`).
- **[Desktop Bit-Perfect, Auto-SR, Resamplers, Dither & AutoMix Overhaul]** Upgraded noise-shaping dither to double-precision history with fixed error-feedback equations and 24 minimum-phase resampler tables; removed `r8b_prime_filter` silence and `src_set_ratio` stepping with RT-safe 2048-frame chunking and preallocated echo buffer; added manual Next/Prev/Jump dual-deck crossfade handoff, 15 ms solo fade-in cap, constant-power LR4 bass-swap, post-crossover Smart Hybrid sweep, and producer-synced tempo glide; added desktop Bit-Perfect & Auto-SR paths (WASAPI fallback ladder, macOS CoreAudio Hog Mode, Linux ALSA direct context, `ae_is_exclusive_mode_active`, `ae_apply_output_config`, unlocked Bit-Perfect toggle, and Bit-Perfect Auto-Match preset).
- **[FFmpeg Streaming & Resampling Hardening]** Upgraded `SwrContext` to 256-tap Kaiser resampling with `rematrix_maxval=1.0`, locked `decoderMutex` in stream telemetry getters, bounded `av_read_frame` retries, fixed `bufferPercent`, `start_time` PTS seek, fMP4 HLS init-map seek, pause/resume wiring, non-Android TLS verification, and `-fno-math-errno` on Android; pinned CI FFmpeg to `n7.1`, fixed `StreamState::Error` (-1) mapping, exposed `StreamBufferProfile` and error messages, and updated SautiPlay bitrate units (kbps), stream preset tiering, and live ICY/stream diagnostics.
- **[Comprehensive DSP Audit & Overhaul (EQ, Dynamics, Crossfeed & Restoration)]** Overhauled `MasterLimiterDSP`, `LookaheadAgcLimiterDSP`, `BroadcastLevellerDSP`, `DynamicLoudnessDSP`, `LimiterState`, `LookAheadLimiterState`, `TruePeakMeterState`, and `BS1770LoudnessMeter` with separated ReplayGain vs Loudness Normalizer, Zone 7 mutual exclusion, accurate PDC latency, and live GR/LUFS/boost meters; overhauled Parametric, Dynamic, and Graphic EQ (`CytomicSVF`, `DynamicEqDSP`, `GraphicEqDSP`, `BaxandallToneDSP`, `SubsonicFilter`, `ToneCrossoverDSP`), `AutoEqParser`/`AutoEqService`, BS2B/Meier/Natural/RACE/OpenStage crossfeed, `Crystalizer`, `AudioClarityDSP`, `DeEsserDSP`, `NoiseGateDSP`, `DownwardExpanderDSP`, `DialogEnhancerDSP`, and `DynamicBassDSP` (with `DynamicSystemDSP` and `DynamicSystemGraph` restored), along with SautiPlay graphs, visualizers, profiles, and C++ verification tests.

## v1.1.1 — 2026-11-26

- **[Studio Reverb Engine Overhaul]** Overhauled all five native reverb topologies (`Hadamard FDN`, `Keith Barr Ring`, `David Griesinger Tank`, `Lattice Reverb`, `Diffusion Reverb`) and `ReverbNode` with isolated per-engine state, accurate decay/damping calibration, and a controlled SautiPlay M3E dropdown (`app_m3e_widgets.dart`).
- **[3-Band LR4 Phase-Coherent Adaptive M/S Stereo Enhancer]** Replaced the EMA center-subtractor in `StereoEnhancementState` (`audio_engine.cpp`) with a 3-band Linkwitz-Riley 4th-order (`160 Hz` / `2400 Hz`) `CytomicSVF` adaptive M/S enhancer featuring correlation guarding, constant-power mono preservation, 30 ms click-free smoothing, and startup state restoration in SautiPlay.
- **[Stereo Imager & Spatial Surround Overhaul]** Upgraded `StereoImagerDSP` (`dsp/stereo_imager_dsp.h`) with full Hilbert quadrature/in-phase pairing across LR4 `250 Hz..9 kHz`, reduced Velvet ambience tilt, and smooth RMS power compensation across all modes, plus Blumlein vectorscope visualization and full profile serialization; overhauled `SpatialSurroundDSP` (`dsp/spatial_surround_dsp.h`) across Cinema Matrix 5.1 (LR4 120 Hz LFE + steered dematrix + spherical HRTF), Binaural HRTF (diffraction/early reflections + speaker RACE XTC), and 3D Acoustic Stage.
- **[Analog Warmth DSP Calibration]** Enabled the 10 Hz DC blocker across all three profiles (`Triode12AX7`, `MagneticTape`, `VintagePreamp`), replaced waveshapers with strictly monotonic `shapeBiasedTanh` curves (zero wavefolding/hard clipping, transparent at `drive = 0`), migrated tape HF damping to a sample-rate-invariant 1st-order TPT bilinear LPF across 1x/2x/4x oversampling, sped anti-pop crossfade to 25 ms, and added PDC latency reporting (`0` / `26.5` / `40` samples).
- **[Vintage Tape Drift Calibration & Preset Sync]** Recalibrated all four `TapeDriftDSP` presets (`SubtleHiFi`, `VintageReelToReel`, `WarpedVinyl`, `CassetteLoFi`) with 100% C++/SautiPlay parity, replaced HF damping with a 1st-order TPT bilinear filter and smooth `19.5..21.5 kHz` rolloff transition, added SR-invariant drift walk, 25 ms parameter de-zippering, 10 ms enable crossfade, and 15 ms (720-sample @ 48 kHz) PDC latency reporting.
- **[Real-Time Callback Safety & PDC Telemetry]** Added non-blocking `dspMutex` (`try_to_lock`) protection around Zone 1–3 in the audio render callback, included Analog Warmth and Tape Drift latencies in `calculate_total_pipeline_latency_samples` and `ae_get_active_dsp_nodes_json`, and rebuilt the Windows native DLLs (`audio_engine.dll` / `sautiflow.dll`).

## v1.1.0 — 2026-11-26

- **[Android Media Notification & Foreground Service Fix]** Added `res/raw/keep.xml` in `sautiplay` and `dependencies/audio_service` so R8 resource shrinking preserves `drawable/ic_notification` and `drawable/audio_service_*` drawables in release APKs (preventing `CustomAction.Builder` crashes in `AudioService.setState()` that blocked foreground-service promotion and caused Android to kill backgrounded playback); hardened `AudioService.java` with separate `isForeground` tracking, `iconId == 0` custom-action guards, and foreground promotion retry.
- **[Android AudioSession & Startup Hardening]** Reset `_audioSessionActive` on permanent/transient focus loss, explicitly re-acquired focus on interruption resume, mirrored `AudioService.asyncError` and system-audio diagnostics to `debugPrint`, added `onTaskRemoved()` cleanup when paused/idle, decoupled `IsolateAudioPlayer` IPC from `AudioService` binding, cached/replayed early now-playing metadata & favorite state, eagerly activated `AudioSession` on `load()` and `setAudioSources(autoPlay: true)`, and added playback-time notification permission rechecks.
- **[3-Band Lookahead AGC + Bass-Safe Brickwall Limiter DSP]** Added `LookaheadAgcLimiterDSP` (`dsp/lookahead_agc_limiter_dsp.h`) with C ABI, Dart FFI bindings (`lib/sauti_dsp.dart`), isolate dispatch, SautiPlay EQ controls, and C++ verification tests (`tests/test_lookahead_agc_limiter.cpp`).
- **[Adaptive Perceptual Artwork Theme Engine]** Added perceptual color analysis, palette personality analyzer, adaptive theme generator, background isolate worker, Drift SQLite `ArtworkPalettes` caching, and unit/lifecycle tests.
- **[CI & Android Build Toolchain]** Upgraded to AGP 9.1.1 / Gradle 9.5.0, registered `third_party/oboe` submodule, fixed `file_picker` Kotlin plugin compatibility and `projectm_visualizer` Windows/Linux CMake builds, and removed unused `metadata_god` dev dependency.

## v1.0.0 — 2026-11-22

- **[Android Oboe Sink & DAP Hi-Res Driver]** Added `OboeAudioSink` (`android_oboe_sink.h`) with AAudio/OpenSLES output (`MA_NO_DEVICE_IO`) and dedicated Hi-Res audio driver support for selected DAPs, resolving JNI crashes when enabling the DAP Hi-Res driver.
- **[Direct USB DAC Driver (libusb)]** Added direct `libusb` UAC 1.0/2.0 hardware driver with SautiPlay Hi-Res USB DAC controls, bypassing Android OS mixing.
- **[Multi-Channel DSD & DoP]** Added seamless multi-channel Native DSD and DoP channel switching in `dsd_processor.h` and `audio_engine.cpp`.
- **[Dynamic Sample-Rate Clamping & Output Bit-Depth]** Derived sample-rate clamping dynamically from hardware/DAC capabilities and user settings to prevent unintended OS SRC; enforced selected output bit depth across engine, platforms, and Now Playing UI.
- **[Uniform F32/F64 DSP Pipeline & Signal Path Diagnostics]** Enforced uniform F32/F64 pipeline precision with zero F32 islands; added interactive Signal Path chain UI (`signal_path_test.dart`) and fixed engine telemetry accuracy, DMA burst starvation, and audible clock continuity. Upgraded crossfeed to a 64-bit path, resolved mathematical issues across EQ, clarity, de-esser, convolver, bass, and dynamics, added Custom preset & multi-band controls to Dynamic System, and enabled Master Peak Limiter with AGC disabled in Bass Extreme.
- **[Chromecast 24-bit/192 kHz, DLNA & Network Sources]** Added Chromecast 24-bit/192 kHz output with Bit-Perfect and DSP modes and polished the Cast Output M3E bottom sheet and DLNA bit-depth reporting; added Network Sources for SFTP (`dartssh2`), SMB (`smb_connect`), Subsonic, WebDAV, and an HTTP-to-FTP/remote byte-range streaming relay.
- **[libprojectM Visualizer Integration]** Integrated `libprojectM` Milkdrop visualizer and optimized the GPU/CPU pipeline with zero-alloc FFT/waveforms, uniform caching, and reduced mobile memory usage.
- **[Audiophile Auto DJ & Automix DSP]** Added smart hybrid mixing with LR4 phase-aligned bass swap, Camelot wheel harmonic analysis, seamless tempo glide, space echo, and safety verification.
- **[CUE Sheets, Smart Playlists & Metadata Intelligence]** Added external and embedded CUE sheet parsing with virtual sub-track playback; added Drift-backed playlists, smart playlist rules, M3U playlist updates, metadata intelligence service, and windowed lazy loading with decoupled playback reactivity.
- **[Now Playing, M3E & Streaming Stability]** Added M3E album art shapes on mobile, adaptive marquee with isolated `RepaintBoundary`, transparent Material wrappers for M3E dialogs/sheets, mobile queue layout polish, Android media notification metadata fixes, and stabilized YouTube Music stream extraction and in-app session sync.

## v0.6.32 — 2026-10-19

- **[Cytomic SVF 64-Bit Parametric EQ & Orfanidis De-Cramping]** Implemented Andy Simper (Cytomic) linear trapezoidal integrated state variable filters in 64-bit double precision across multiband EQ and mastering stages (`dsp/cytomic_svf_dsp.h`). Added Orfanidis prescribed-Nyquist-gain cramping correction for $f_c > 8\text{ kHz}$ at $f_s \le 48\text{ kHz}$, eliminating high-frequency phase and amplitude warping near Nyquist. Provides click-free orthogonal frequency/Q/gain modulation, 30 Hz noise-floor rejection at 192 kHz, and synchronized interactive curve visualization in `parametric_eq_graph.dart`.
- **[Matrix-Compensated Graphic EQ & PCHIP Spline]** Implemented matrix-inverted filter interaction compensation with monotonic PCHIP spline interpolation (`dsp/graphic_eq_matrix.h`), eliminating inter-band gain ripple and peak distortion across 16-band and 32-band modes. Added 2-way dual channel (L/R) independent graphic EQ curves with WMP-style slider coupling, interactive spline editing, and bidirectional reset synchronization with AutoEQ profiles.
- **[Baxandall Tone Controls, Quad Tilt & Psychoacoustic Clarity Master]** Added `BaxandallToneDsp` implementing Peter Baxandall (1952) proportional-Q shelving and Quad 44 650 Hz spectral tilt seesaw. Integrated psychoacoustic mastering in `ClarityDSP` with transient articulation, 4x Chebyshev harmonic exciter, dynamic spectral de-masking, and a 39-sample delay ring buffer for phase-coherent exciter summing without comb filtering.
- **[3 Studio Reverb Engines]** Expanded `ReverbNode` with three studio-grade reverberation algorithms: 8-channel Hadamard Feedback Delay Network (FDN) with Fast Walsh-Hadamard Transform and Jot energy decay, Keith Barr 4-stage recirculating allpass ring with quadrature LFO, and David Griesinger Spin & Wander tank with dual cross-coupled figure-8 loops and random-walk drift. Wired real-time parameter controls, presets, and state persistence in `AppStateService`.
- **[Per-Track Loudness Caching & Lossless Transitions]** Implemented disk-cached SQLite loudness storage (`ae_set_current_track_loudness`) and pre-arming on track jumps. Seeds the BS.1770 meter immediately on gapless and jump transitions to eliminate 2-second gain ramp artefacts. Added intro anti-blast protection (< -30 LUFS and first 20 blocks clamped to 0 dB) and loudness-aware crossfade hand-offs coordinated with the true-peak lookahead limiter.
- **[Audiophile Resampling & Dynamic Mid-Stream Adaptation]** Overhauled FFmpeg stream and local fallback decoding (`ffmpeg_stream_decoder.cpp` / `ffmpeg_stream_decoder.h`): replaced obsolete phase setting with `phase_shift = 10` (1024 polyphase filter phases) for high phase accuracy; configured 64-tap sinc filtering with cutoff 0.97 and Kaiser / Blackman-Nuttall windowing; implemented per-frame tracking of sample rate, format, and channel layout via `av_channel_layout_compare()`, flushing residual audio before rebuilding SwrContext on dynamic HLS bitrate or surround switches. Confined r8brain resampling to worker threads to eliminate bursty audio thread FFT execution.
- **[DSP Audit Flaw Resolutions (D1-D10)]** Resolved comprehensive rate-invariance and real-time safety audit items across 48 kHz and 192 kHz: D1 (RBJ high-shelf sign fix preventing low-shelf inversion), D2 (trigonometric identity modulation reducing tape drift CPU from 9ms to 0.1ms), D3 (rate-scaled clarity differentiator for uniform transient boost), D4 (32-sample sub-block de-esser updates for pole stability), D5 (rate-scaled leaky integrator broadcast leveller), D6 (exponential envelope follower in dialog enhancer), D7 (80 Hz subwoofer lowpass calibration for open-back headphones), D8 (pre-allocated scaletempo ring buffer), D9 (precomputed linear thresholds in noise gate), and D10 (analog warmth dry-path fractional latency delay ring).
- **[True Lookahead Limiter & Lock-Free Execution]** MasterLimiterDSP sliding-window gain ramp eliminating wideband splatter; 4x FIR true-peak oversampling for inter-sample peak suppression; lock-free atomic parameter snapshots across DynamicLoudness, BroadcastLeveller, and MasterLimiter; and continuous sample-accurate tanh soft-clipping in Crystalizer.
- **[24-in-32 Dither Calibration]** Derived LSB scaling from real DAC bit depth, capped float precision to maintain 24-in-32 alignment (low 8 bits == 0), bypassed dither on bit-perfect pass-through, and added dedicated 48 kHz calibrated noise-shaping curves for 16-bit.
- **[Low-Latency Exclusive & Auto Sample-Rate Engine]** Reduced hardware buffer to 256 frames (2 periods) for AAudio MMAP and WASAPI exclusive paths; decoupled exclusive mode from DSP bypass so auto sample-rate mode preserves parametric EQ and effects; dynamically scaled pre-buffering headroom down to 50 ms.
- **[High-Refresh Fullscreen Spectrum & Dual Oscilloscope]** Added 60–120 Hz hardware-vsync fullscreen spectrum visualizer with Hero return flight; added dual-channel oscilloscope with edge-trigger zero-crossing stabilization, Lissajous X-Y phase orbital, phosphor beam bloom, and decaying persistence ghost trails.
- **[Material 3 Expressive Typography & Wavy Seekbar]** Implemented 15-role M3E emphasized scale with variable font axes across 12 selectable fonts; integrated compact M3EChip typography selector; migrated seekbar to `m3e_seekbar` supporting AOSP wavy and standard modes.
- **[Proximity Sensor Wave Gestures]** Added hands-free air wave track navigation via `ProximityGestureService` with optical jitter rejection (<30ms), pocket occlusion safety (>900ms), post-action cooldown, and haptic feedback.
- **[AutoEQ Engine Switching & Preamp Headroom Safety]** Mutual reset and state synchronization between Graphic EQ and Parametric EQ engines on profile application; unconditional preamp headroom restoration on 0 dB switches; exposed Tilt, AllPass, and BandReject filter types in presets and AutoEQ parser.


## v0.6.31 — 2026-10-01

- **[Crossfeed Desync & BS2B Telemetry Alignment]** Resolved crossfeed desync and false positive BS2B telemetry when disabled. Corrected crossfeed DSP node bypass flags, disarmed dormant filter state on mode switch, and kept live diagnostic panel telemetry strictly aligned with active acoustic processing.
- **[Reactive UI & Shimmer Skeletons]** Overhauled artist catalog, album details, playlist screens, search, and home with reactive StateNotifiers, skeleton shimmer loading, and enriched song metadata. Eliminated blank screens and UI pops during async database fetches.
- **[Multi-Storage Folder Navigation & Batch Deletion]** Added deep filesystem navigation for internal storage and physical SD cards. Implemented sticky multi-select action bars on scroll with M3ESegmentedButton controls, batch media deletion, and silent deletion support via Android All Files Access permissions.
- **[Drift SQLite State Migration]** Replaced legacy `shared_preferences` entirely with Drift SQLite running in WAL mode with typed queries and ACID transaction safety. Created `PreferencesStore` with hybrid in-memory sync cache for 0ms startup reads and non-blocking background writes. Added structured tables for `LikedSongs`, `RecentlyPlayed`, and `CachedStreams` with automated one-time migration.
- **[Format-Aware Waveform Extraction & Binary Cache]** Replaced coarse waveform heuristics with format-aware acoustic extraction running in isolated background workers. Persisted extracted waveform geometry in compact binary disk cache for instant playback scrubbing.
- **[Dynamic Theme Palette & 60–120Hz Fluid UI]** Added instant dynamic album art palette extraction with fluid 60–120 Hz theme crossfades. Decoupled drag gestures and scroll physics from heavy backdrop blurs on the now-playing screen to eliminate GPU stalls and frame drops.
- **[Trilingual Localization]** Expanded app-wide localization across English, Swahili (Kiswahili), and Amharic (አማርኛ). Added an in-app language picker in settings with persistent locale restoration on cold start.
- **[Android Audio Focus & Headset Controls]** Added configurable audio focus policies: ducking, transient call pause/resume, resume on audio jack/Bluetooth connect, and permanent audio focus. Added support for double-click (next track) and triple-click (previous track) media headset button clicks. Localized `audio_service`, added notification favorite actions, and refreshed notification icons.
- **[7-Zone Mastering Signal Chain]** Reorganized the core audio processing callback (`audio_engine.cpp`) into a 7-zone mastering topology to resolve routing and placement issues:
  1. *Intermodulation distortion reduction:* repositioned Dattorro figure-8 tank reverb (`ReverbNode`) and spatial wideners downstream of non-linear saturation stages (`AnalogWarmthDSP`, `TapeDriftDSP`). Driving recirculating delay taps through polynomial saturation curves previously generated intermodulation distortion ($|mf_1 \pm nf_2|$); spatialization now runs post-saturation so tape and tube character are applied to the dry signal before spatial diffusion.
  2. *Reverb tail protection:* moved `NoiseGateDSP` and `DownwardExpanderDSP` to Zone 1 (Restoration), upstream of spatialization and reverb. Low-level reverb tails previously crossed the noise gate threshold prematurely, causing chatter and premature cutoff.
  3. *Dynamics ordering:* reordered dynamics processing so compression runs in Zone 4 before master tone shaping, and peak limiting (`MasterLimiterDSP` / `LookAheadLimiterState`) runs in Zone 7 (Mastering and Output). This prevents the limiter from clamping transients before compression makeup gain, eliminating overshoot and pumping while providing true-peak protection across volume, ISO 226 loudness, and AutoEQ convolution gain.
  4. *De-esser placement:* moved split-band `DeEsserDSP` (4–9 kHz) to Zone 2 ahead of spatialization, preventing vocal sibilants from feeding into the reverb tank or spatial diffusors.
  5. *Metering alignment:* moved ITU-R BS.1770 LUFS and true-peak metering to Zone 6 after the Broadcast Leveller AGC so visualizer and loudness telemetry reflect output volume.
  6. *Multichannel and float precision:* retained stereo extraction for Front L/R channels across stereo-only DSP modules while passing Center, LFE, and Surround channels through in 64-bit float precision. Added node latency tracking to the Audio Engine Diagnostic panel.
- **[Dattorro Reverb Calibration]** Corrected DSP scaling in `ReverbNode`: eliminated half-wave LFO clipping in modulated allpasses by storing quiescent center delays with symmetric excursion headroom; corrected loop decay using true Dattorro round-trip delay ($T_{\text{loop}} \approx 0.725\text{s}$) to map room size ($0.0 \dots 1.0$) to physical RT60 times ($0.35\text{s} \dots 14\text{s}$); removed the $1.5\text{ rad}$ cutoff limit on the damping filter to preserve treble above $15\text{ kHz}$ at zero damping; widened pre-filtering ($80\text{ Hz}$ HPF / $15\text{ kHz}$ LPF); normalized M/S stereo width ($1.0 = \text{neutral}$), removing $17.5\%$ anti-phase cross-talk; updated Sautiplay reverb presets.
- **[Real-Time Audio Callback Safety]** Removed dynamic memory allocations and blocking synchronization from the real-time audio thread (`data_callback`). Preallocated `sidechain_buf_` in `AudioClarityDSP` (16,384 samples) and partitioned processing to avoid runtime `.resize()` calls. Clamped buffer allocations to static capacities. Removed console I/O and mutex acquisitions from render callback paths, and removed mutex lock around `decodeProducerCv.notify_one()` to prevent priority inversion.
- **[Custom Sinc Resampling in Pitch Shifter]** Replaced the linear interpolator in `pitchResampler` (`ma_resample_algorithm_linear`) with `ma_resample_algorithm_custom` bound to the engine's custom sinc resampler vtable (`g_customResamplerVTable`), with a 4th-order low-pass filter fallback. Added 4th-order anti-aliasing filtering (`lpfOrder = 4`) to crossfade linear resamplers to reduce high-frequency roll-off during pitch and speed adjustments.
- **[Multi-Rate Psychoacoustic Noise Shaping]** Re-calibrated 5th-order noise shaping filter coefficients across standard (44.1k/48k), high-resolution (88.2k/96k), and ultra-high-resolution (176.4k/192k+) rate tiers for Shibata, Low-Shibata, High-Shibata, Lipshitz, F-weighted, and Modified E-weighted curves. Passed active rate to the dither stage across both 64-bit and 32-bit output paths and resampler conversion.
- **[Spatial Surround Stereo Balance]** Fixed soundstage balance shifts during spatial surround engagement in `SpatialSurroundDSP`. Updated the envelope fade-in to iterate per stereo frame rather than per interleaved sample, applying matching gain to Left and Right channels during the 50 ms ramp. Added `getAntiPop()` accessor.
- **[Analog Warmth Tape Damping Scaling]** Corrected tape damping rate scaling in `AnalogWarmthDSP`. Updated `updateTapeFilter()` to dynamically compute `effective_sr = sample_rate_ * os_mul` across 1x, 2x, and 4x oversampling factors, scaling one-pole tape damping ($0.1250$ at 1x, $0.0625$ at 2x, $0.03125$ at 4x). Added `getTapeDamping()` getter.
- **[Multichannel Support in DSP Suite]** Resolved channel cross-contamination when playing 5.1 (6-channel) or 7.1 (8-channel) streams through the native DSP suite (`audio_engine.cpp`). Native DSP modules expect interleaved stereo pairs $[L, R]$; passing multichannel buffers previously caused Center/LFE and Surround channels to be processed as stereo pairs. Implemented stereo extraction and re-interleaving for both 32-bit float and 64-bit double processing pipelines (`e->dspStereoBuffer` / `e->dspStereoBuffer64`), de-interleaving channels 0 & 1 into an aligned stereo frame, applying DSP across all buffer frames, and writing stereo results back into the multichannel stream while preserving Center, LFE, and Surround channels.
- **[F32 Output Path Memcpy Fix]** Resolved undefined behavior in the F32 hardware path of `data_callback` (`audio_engine.cpp`) where `memcpy` was called with identical source and destination pointers. Guarded the final copy with an identity check `if (finalDstBuffer != pOutput)`.
- **[Base-Rate Nonlinear Saturation Aliasing]** Confined rational soft-clipping in `DynamicBassDSP` strictly to the isolated sub-120 Hz DC-blocked fundamental bass channel where harmonics remain below Nyquist, removing full-band soft-clipping from `shapeMix` and `processDynamicMultiPole`. Replaced saturation in `DynamicSystemDSP` with direct linear assignment from the phase-aligned ladder matrix reconstruction.
- **[De-Esser Soft Knee & Coefficient Modulation]** Replaced the piecewise hard threshold in `DeEsserDSP` with a quadratic soft knee across a 4.0 dB transition width. Throttled `updateShelfCoeffs` recalculation to trigger only when gain changes by $\ge 0.1\text{ dB}$, and implemented continuous 1 ms active biquad coefficient interpolation for click-free parameter adjustments.
- **[Dialog Enhancer Headroom Compensation]** Added automatic headroom trim compensation capping static 3-band boost to a +12 dB ceiling (`headroom_comp_ = 10^((12 - total_boost)/20)`), dynamic headroom attenuation clamping mid-channel peaks to $\le 0.95$ on voice tracks, and sub-block coefficient calculation throttling to 32-sample boundaries.
- **[Bit-Perfect Exclusive Mode & Direct PCM Streaming]** Implemented raw integer PCM delivery directly to the hardware output ring (`pOutput`) when operating in exclusive mode at unity gain without resampling, pitch scaling, or crossfading. Replaced hardcoded float32 decoder output configuration with native format negotiation (`ma_format_unknown` / `e->outputFormat`), allowing 16-bit and 24-bit tracks to bypass float roundtripping. Added a dedicated `SPSCBuffer<uint8_t> pcmDirectRingBuffer` and runtime eligibility evaluation (`evaluate_direct_pcm_eligibility`), bypassing Stage 1 ReplayGain, normalization, effect filters, master gain multiplication, and dither when direct streaming is eligible. Implemented fallback to the 64-bit float pipeline with TPDF dithering when volume is attenuated, and automatic re-engagement of direct PCM upon returning to unity gain. Disarmed track transition fade-in envelopes during exclusive mode, corrected `bypassAppDsp` evaluation during auto sample-rate matching, and exposed `ae_is_direct_pcm_active` in the C API.
- **[ReplayGain Anti-Clipping]** Added anti-clipping headroom ceiling limiting (`maxSafeLinear = 1.0f / peak`) in `apply_initial_track_loudness`, next track preload in `worker_loop`, and manual ReplayGain setters (`ae_set_replay_gain_with_peak`, `ae_set_next_replay_gain_with_peak`), capping linear gain so amplified audio does not exceed 0 dBFS. Extended autonomous BS.1770-4 preview normalization in `compute_preview_lufs` to track true max sample peaks.
- **[Multichannel Delay Sync in TapeDriftDSP]** Expanded `TapeDriftDSP` to 8-channel surround (up to 7.1) and migrated delay buffering to heap-allocated linear memory. Routed all active channels through the fractional Hermite delay line with identical 15 ms nominal delay, synchronizing Center vocals and Surround channels with the Front stereo stage ($\Delta = 0$) while applying decorrelated phase offsets.
- **[Filter State Retention on EQ Adjustments]** Replaced filter reinitialization with in-place coefficient updates (`ma_*_reinit`), preserving internal biquad delay registers (`pR1`, `pR2`), updating filter bands in place rather than clearing vectors, and implementing `FxBand::uninit` lifecycle management across AutoEQ and dynamic parametric modules.
- **[Device Resampler Input Calculation]** Replaced ceiling math for device resampling with required input frame queries via `ma_resampler_get_required_input_frame_count`. Implemented an output drain loop to prevent silence padding when fractional filter latency is withheld, corrected underrun detection to measure consumed frames against required input frames, and guarded latency queries with `std::try_to_lock`.
- **[Sample Rate Change Audio Offset Fix]** Fixed ~350 ms forward audio skipping during sample rate switching, channel reconfigurations, and device restarts. Replaced the producer thread's forward-looking decoder cursor with the consumed audible frame count (`seekBasePcmFrame + playedPcmFrames`) cross-validated with ring buffer read availability.
- **[FFmpeg Decoder Preroll Discard for Accurate Seeking]** Added `pkt_timebase` configuration to stream decoder contexts, implemented automated preroll calculation from codec parameters and transform filterbank warmup requirements, decoded and discarded priming frames prior to the seek point, and stored overlapping frame suffixes into residual buffers for sample-accurate playback alignment (`maxDiff = 0.000000e+00`).
- **[64-Bit Float Precision Pipeline]** Removed intermediate double/float conversions in the 64-bit audio rendering pipeline. Implemented native 64-bit double precision processing with SIMD acceleration in MasterLimiterDSP, templated DynamicRangeCompressor and LookAheadLimiterState for direct double precision delay buffering and gain modulation, made DSP Suite and Pre-FX float conversions conditional on active modules, and routed dithering and integer quantization directly from double precision to S16, S24, S32, and U8 output formats.
- **[Polyphase Oversampler Kernel Redesign]** Redesigned the 2x/4x polyphase half-band oversampler with a 55-tap Remez equiripple linear-phase FIR kernel, increasing stopband aliasing rejection from 33 dB to $\ge 96.1\text{ dB}$ (+58.6 dB suppression) and reducing passband ripple to $< 0.0003\text{ dB}$ across 20 Hz – 19 kHz with exact 1.000000 DC unity gain and SIMD acceleration.

## v0.6.30 — 2026-09-24

- **[r8brain Minimum Phase Standardization & SoXR Removal]** Removed `third_party/libsoxr` and all build dependencies, standardizing on r8brain 24-bit Minimum Phase (Mode 12) as the default engine resampler. Remapped legacy SoX enum indices to r8brain in the C++ backend, implemented startup preference migration in Sautiplay `AppStateService`, and routed FFmpeg stream resampling through `swresample` sinc filtering.
- **[Artist Navigation & Catalog Screen]** Made artist subtitles in `NowPlayingScreen` and `MiniPlayer` navigate directly to the artist profile. Added Top Tracks, Albums, Singles, Featured On playlists, Music Videos, and Similar Artists to `ArtistProfileScreen`. Added `ArtistCatalogScreen` for browsing complete song catalogs and discographies.
- **[Loudness Initialization & Crossfade Normalization]** Added instant loudness initialization (`apply_initial_track_loudness`) before frame 0 render to eliminate volume jumps on track start and playlist jumps. Made crossfades loudness-aware with real-time normalizer gains, preserved normalizer processing during crossfades, accelerated initial convergence on the first 10 blocks in the BS.1770 meter, and corrected closed-loop metering placement with inverted normalizer gains.
- **[AutoEQ Reset Behavior]** Fixed profile clear and bypass behavior so clearing an AutoEQ profile resets master preamp gain to 1.0 (0 dB), clears and disables Parametric EQ, zeroes all 32 bands and disables Graphic EQ, resets persisted EQ states to Flat, restores the inline clear button on the pinned AutoEQ bar, and updates the fallback label to 'None (Flat)'.
- **[Offline Stream Cache]** Added a "Save to Offline Cache" action on the Now Playing screen for online streams. Accelerated stream audio downloads via the YoutubeExplode pipeline and resolved Windows file path sanitization and directory resolution issues for cached streams.
- **[AAudio Buffer Capacity Configuration]** Enabled explicit AAudio buffer capacity configuration (`cfg.aaudio.allowSetBufferCapacity = MA_TRUE`) when period sizes are specified. Guarded hardware querying so default period sizes only serve as fallbacks, updated buffer parameters in device latency reporting, and exposed total buffer depth in the Audio Engine Diagnostic panel.
- **[Settings Screen Layout Updates]** Added `AppSettingsTile` and `AppSettingsValueTile` with multi-line title and subtitle wrapping to eliminate text truncation on smaller screens. Replaced raw DSP parameter names with user-facing labels, reorganized settings into logical categories (Playback & Sound, Sources & Data, System & About), and updated subscreen back buttons to dropdown chevrons.
- **[Log Redaction]** Redacted streaming endpoints, authentication tokens, and sensitive query strings from decoder and network engine diagnostic logs.

## v0.6.29 — 2026-09-20

- **[Cross-Platform SIMD DSP Acceleration]** Added a SIMD abstraction (`dsp/simd_math.h`, `SimdFloat4` / `SimdDouble2`) covering ARM NEON, ARM32 VFPv3/VFPv4, x86 SSE/AVX/FMA, and a scalar fallback. Vectorized 14 compute-intensive modules: SubsonicFilter, Oversampler, AnalogWarmth, FFTConvolver, DynamicBass, ScaleTempo, Clarity, DownwardExpander, DeEsser, DialogEnhancer, SpatialSurround, DynamicSystem, MasterLimiter, and StereoImager, preserving 64-bit double precision across recursive low-frequency biquads. Added a 58-test SIMD test suite.
- **[Six DSP Engines]** Added Tier 1 Dynamic Loudness (ISO 226 equal-loudness contours) and AutoEQ parametric profile importer; Tier 2 Broadcast Leveller (EBU R128 AGC with silence freeze) and Studio Noise Gate (dual-threshold hysteresis, sidechain HPF); Tier 3 Dynamic Parametric EQ (compress/expand modes, 6 bands) and Vintage Tape Drift (Catmull-Rom delay, wow/flutter LFOs). Ordered signal chain: gate → tone/tape/dynEQ → leveller → loudness, with FFI bindings, isolate commands, and five collapsible EQ sections.
- **[OpenStage Acoustic Crossfeed]** Added `sauti::dsp::OpenStageDSP` with spherical-head ITD, RBJ shelving biquads, bilinear all-pass delay, de-zippering, anti-pop ramp, and denormal protection, connected through `CrossfeedNode`, the C API, Dart FFI, and isolate dispatch. Added `OpenStageSoundstageVisualizer` to the EQ screen with animated wavefronts, telemetry, and Speaker Angle, Gain Comp, and Mix controls.
- **[FFmpeg Decoder Unification]** Integrated the custom FFmpeg stream decoder and retired the legacy MP4/AAC path. Local files retry through FFmpeg when native miniaudio decoding fails (`forceFallback` in `FFmpegDecoderInitConfig`, retry in `load_decoder_for_path`, channel-layout normalization in `FFmpegLocalFileSource::open`). Removed minimp4, old test runners, and obsolete license notices.
- **[Partitioned FFT Convolver Hardening]** Added a 20 ms anti-pop crossfade and buffer flushing, computed partition FFTs outside `ir_mutex_` to prevent real-time thread starvation, fixed HeSuVi 14-channel routing (Ch 0 left direct, Ch 7 right direct) in `WavParser`, maintained wet signal continuity across IR hot-swaps, and replaced spectral attenuation with peak-only normalization plus tanh soft-saturation on the wet output.
- **[M3E AutoEQ Profile System]** Added an AutoEQ selector built on Material 3 Expressive components with a headphone profile library, parametric profile importer, and isolate-side application. Pinned the control bar on the effects screen and updated the sliver header with visualizer and profile controls.
- **[Stereo Analyzer & Goniometer]** Extended the analyzer tap with `AEStereoStats` and `ae_poll_analyzer_frame_stereo` / `ae_get_stereo_stats` C ABI entry points to capture interleaved L/R audio and calculate phase correlation, balance, M/S RMS, and width per window under `try_lock`. Connected `MiniAudioPlayer.analyzerStereoStream` to a goniometer scatter plot (45° rotation, phosphor trail) and correlation bar with live and simulation modes.
- **[Waveform Seek Bar Optimization]** Moved waveform extraction to `Isolate.run` with 2 KB windowed I/O and integer math, added a synchronous peak fallback, queue pre-fetching, and a Frame-0 mount notifier. Switched rendering to batched `drawRawPoints` with cached geometry and a direct-canvas playhead thumb inside a `RepaintBoundary` for 60–120 Hz response.
- **[Album Art Shapes & Queue Safety]** Added `AlbumArtShape` configuration in `AppThemeService` and Settings, applied across the mini player, shimmer player, and now-playing screen. Disabled swipe-to-dismiss on queue rows and hid the per-row remove button to prevent accidental queue edits.
- **[EQ Screen Refinements]** Redesigned Dynamic EQ with a response graph and horizontal band cards, expanded it to 6 bands with normalization, enabled the noise gate and AGC leveller meters, and cleaned up labels across Broadcast Leveller, ReplayGain, OpenStage, and the default preset. Restored the Dolby Digital Plus HRIR preset and fixed `WavParser` Float32List typing.
- **[GPL-3.0 Licensing]** Relicensed the engine and app under GPL-3.0 and expanded `THIRD_PARTY_NOTICES.md` to cover bundled C/C++ engine and Dart dependencies.
- **[Documentation Links]** Added a Docs entry to the masthead navigation and footer on the Sautiplay site, linking header release badges and ENGINE cards directly to documentation.

## v0.6.28 — 2026-09-16

- **[Parametric EQ Filter Expansion]** Added 5 filter types: `allpass`, `asuperpass`, `bandreject`, `asuperstop`, and `asupercut`. Implemented Transposed Direct Form II engine processing with analytical coefficient derivation, cascaded Butterworth SOS stages for steep roll-offs and notch suppression, multi-stage transfer function evaluation in `ParametricEqGraph`, and depth controls in Sautiplay.
- **[Native FFmpeg Audio Metadata & Album Art Reader]** Replaced third-party metadata readers with direct libavformat, libavcodec, and libavutil extraction (`read_file_metadata_ffmpeg`). Extracts audio tags, embedded album pictures (`AV_DISPOSITION_ATTACHED_PIC`), and ReplayGain metadata (tags and `AV_PKT_DATA_REPLAYGAIN` packet side-data) with thread isolation for network streams.
- **[DSP Pipeline & Real-Time Safety]** Replaced blocking mutexes with lock-free `try_to_lock` patterns on real-time audio threads. Added oversampling (1x/2x/4x) to AnalogWarmth and AudioClarity DSPs with pre-allocated buffers. Confined soft clipping in dynamic bass processors to prevent foldback aliasing, added initialization safety guards across all DSP filters, and repositioned DSP bypass ahead of ReplayGain/Normalizer for direct bit-perfect playback.
- **[Engine Resampler & Streaming Correctness]** Handled input caps and tail flushing in r8brain and libsamplerate backends, converted integer formats strictly in the float domain, routed post-dither conversions through exact rounding (`f32ToIntExact`), and made algorithm switching atomic and thread-safe. Fixed ICY metadata deadlock and seek/ring-buffer race conditions in network streaming with proper EOF flush handling.
- **[In-App FAQ]** Integrated a dedicated FAQ section in Misc & System settings derived from the user manual, styled with Material 3 Expressive expandable cards, category filtering, search, and bit-perfect playback guidance.
- **[Real-Time ReplayGain Telemetry]** Added track and album ReplayGain gain/peak telemetry to the Audio Engine Diagnostic panel for real-time loudness inspection.
- **[Waveform Seek Bar]** Updated the waveform seek bar with higher-resolution bars and interpolated audio sampling.

## v0.6.27 — 2026-09-08

- **[64-Bit Float DSP Pipeline]** Implemented IEEE 754 double precision (64-bit float) processing across the active DSP chain (SubsonicFilter, Biquad64 EQ, 3-band tone EQ, user gain, soft limiter, and monitor routing) when `use64BitProcessing` is active. Zero runtime allocations achieved via a preallocated 262,144 double-precision buffer in `ae_init()`.
- **[Remez Equiripple Polyphase Oversampler]** Corrected tap chronology inversion in polyphase oversampling to eliminate 20 kHz treble roll-off. Calibrated Remez half-band equiripple filter coefficients for flat passband (<0.75 dB ripple) and exact 1.0000 DC unity gain. Added templated float and double oversamplers (`PolyphaseOversampler2x64` / `4x64`) with C ABI, Dart FFI, and UI integration.
- **[Dattorro Diffuse Tank Reverb]** Upgraded ReverbNode to a Dattorro figure-8 diffuse tank with cascaded dual-channel input diffusers, dual-phase quadrature LFO modulation to eliminate metallic flutter echoes, 160 Hz HPF / 7.5 kHz LPF pre-filtering, physically scaled one-pole damping, and 14 decorrelated stereo taps.
- **[Bell & Tilt Parametric EQ Filters]** Added `AE_EQ_BAND_BELL` and `AE_EQ_BAND_TILT` filter modes to Parametric EQ. Implemented complementary shelving pairs for Tilt filtering with pivot frequency and variable slope. Updated `ParametricEqGraph` with real-time composite frequency response curve evaluation.
- **[FFT Window Functions]** Implemented Hann, Hamming, Blackman-Harris, and Flat-Top FFT windows in C++, Dart FFI, and DSP analysis pipelines with coherent gain compensation, plus an interactive window selector and comparison guide in Settings.
- **[Spectrum Analyzers]** Added `PhysicsDotsVisualizer` (segmented LED matrix with gravity falloff, fast attack, and peak-hold free-fall) and `FluidAreaVisualizer` (cross-band surface tension ripples with floating peak drape), running at 60/120 FPS on custom canvas.
- **[Sample-Rate Aware Scaling & Dynamic Nyquist]** Computed Nyquist limits ($F_s / 2$) dynamically in `FftProcessor` and connected hardware sample-rate inspection to visualizers. Added Logarithmic (octave binning, dB) vs Linear (kHz binning, magnitude) toggle.
- **[EQ Interface Layout]** Decimated Graphic EQ frequency labels for 16- and 32-band layouts on mobile screens. Reordered the DSP chain (ingress polarity/pre-gain, egress balance/safety limiter) and placed Limiters and Loudness cards into dedicated sections.
- **[FFmpeg Stream Resampler Decoupling]** Decoupled online network streams to use FFmpeg's native internal `SwrContext` resampler without routing through external sinc backends. Added defensive flush null-checks and dynamic handle recreation on rate switches in `libsoxr`.
- **[Memory & Queue Optimization]** Offloaded album art decoding to background worker isolates and downscaled raw art to 120x120 cached thumbnails. Lazily mounted `QueueScreen` in PageView and added an interactive draggable fast scrollbar with an animated shortcut dock.

## v0.6.26 — 2026-09-08

- **[In-App Update Detection]** Added automated release detection against the GitHub Releases API with strict OS and CPU ABI matching (`dart:ffi` `Abi.current()`), distinguishing Android ARM64 (`sautiflow_android_arm64.apk`), Android ARMv7 (`sautiflow_android_armv7.apk`), macOS, Windows, and Linux.
- **[Background Isolate Streaming & Resumable Downloads]** Offloaded binary download, chunk streaming, and file writing to a background worker Isolate with throttled progress updates to keep the UI at 120 FPS. Integrated HTTP Range headers (`206 Partial Content`) to automatically resume interrupted downloads.
- **[Material 3 Expressive Dialog]** Implemented `M3EDialog` update prompt with animated `M3EProgressIndicator.linearWavy`, tabular byte sizing (`FontFeature.tabularFigures()`), and in-flight cancel, restart, and resume controls.
- **[Network Drop Watchdog]** Added an 18-second inactivity watchdog to handle silent network drops, with guaranteed file handle closure to prevent file locks.
- **[Android In-App Package Installation]** Connected native `FileProvider` and `REQUEST_INSTALL_PACKAGES` permission in `MainActivity.kt` for APK installation prompts.
- **[Settings Screen Update Status]** Added an interactive "Check for Updates" tile and an "UPDATE AVAILABLE" category badge in Settings.

## v0.6.25 — 2026-09-05

- Bug fixes and performance improvements.
- Added audio backend selection for Android.
- Decoupled home screen UI components.

## v0.6.24 — 2026-09-02

- **[Android Online Stream Architecture Fix]** Resolved online stream playback stalls on Android by implementing a two-stage resampler initialization in `ffmpeg_stream_decoder.cpp`. Falls back from SoXR to FFmpeg's native `SWR_ENGINE_SWR` engine with 32-tap sinc filtering, eliminating `AVERROR(EINVAL)` (-22) failures when `libsoxr` is not present in Android prebuilts.
- **[Track Switch & Decoder Mutex Contention]** Resolved decoder mutex lock starvation in `audio_engine.cpp` during track changes and playlist jumps by releasing `decoderMutex` before waiting on `decodeProducerCv`. Reduced track loading latency from 20+ seconds to ~1 ms.
- **[Stream Probing Zero-Rate Guards]** Guarded `soxr_onInit` and `src_onInit` against unprobed or non-positive sample rates during dynamic stream format discovery, preventing `MA_ERROR` aborts.
- **[Android MediaSession Timeline Telemetry]** Corrected `bufferedPosition` in `mobile_system_audio.dart` to report absolute media timeline position (`currentPositionMs + bufferAheadMs`), preventing Android MediaSession underflow stalls and lockscreen notification dismissals.
- **[Push Stream Start Threshold]** Maintained a 32 KB initial buffer threshold in `pushStream` for immediate audio start on chunked and live radio streams.
- **[Isolate Stream Telemetry]** Connected real-time stream telemetry from `IsolateAudioPlayer` into `MiniAudioSystemAudioController`.

## v0.6.23 — 2026-08-28

- **[Universal Native Streaming Build Support]** Enabled `-DSAUTIFLOW_ENABLE_FFMPEG=1` across all platform build systems (Windows, Linux, Android, iOS, and macOS). Fixed network streaming support detection (`isNetworkStreamingSupported`), eliminated isolate `ArgumentError` exceptions on network source enqueueing, and rebuilt Windows native DLLs.
- **[Dynamic System Bass DSP]** Implemented dual-cascade 4-pole multi-band ladder matrix dynamic bass DSP with 19 acoustic transducer hardware presets and sample-by-sample parameter de-zippering.
- **[Acoustic Hardware Transducer Presets]** Exposed dynamic profile selection and dynamic drive control across the native C++ engine, Dart FFI bindings, and Sautiplay EQ screen.
- **[Audio Engine Quality & Playback Fixes]** Enabled Lookahead Safety Limiter by default to prevent inter-sample clipping, added perceptual cubic volume curve mapping and dB volume controls, integrated ISO 226 equal-loudness contour compensation in the real-time spectrum analyzer, smoothed audio ducking ramps, and added dynamic status polling for lower idle CPU consumption.

## v0.6.22 — 2026-08-20

- **[Synced Lyrics]** Integrated online YouTube Music timed lyrics fetching and offline companion `.lrc` / `.txt` local file import with auto-scroll active line viewport centering, interactive click-to-seek, and frosted album art overlay.
- **[Dynamic Range Processing]** Added Studio Dynamic Range Compressor (threshold, ratio, attack, release, knee, auto-makeup gain), Downward Expander & Adaptive Noise Floor Reducer, and Split-Band / Wide-Band De-Esser.
- **[Subsonic Protection & Resampling Defaults]** Implemented 18 Hz high-pass subsonic filter, 2x polyphase half-band oversampling for saturation stages, multi-arch DAZ/FTZ denormals flushing (x86_64 and ARM64/NEON), and libsoxr sinc resampler defaults.
- **[Material 3 Expressive UI]** Redesigned dark metallic `ModernAudioKnob` with radial glow, optimized mobile album art layering, and added Telegram community links to settings.

## v0.6.21 — 2026-08-14

- **[Native Streaming Engine]** Integrated embedded FFmpeg (`libavformat` + `libavcodec` + `libswresample`) decoding backend into miniaudio with a 10-second lock-free jitter ring buffer, live ICY metadata parsing, and effects pipeline integration.
- **[Spatial Surround Suite]** Added real-time 3D spatial surround suite (Field Expander, Haas Spatializer, ViPER Headphone Surround+, Matrix 5.1 HRTF) with per-sample anti-pop smoothing.
- **[DSP Dynamics & Dither]** Parametric Reverb wet/dry gain staging, BS.1770 loudness normalizer telemetry, and psychoacoustic noise-shaping dither.
- **[Sample-Accurate Crossfade]** Implemented non-blocking crossfade pipeline with graceful abort and stall watchdog.
- **[DLNA & Cast]** Added cross-platform DLNA cast-out and integrated DLNA MediaRenderer receiver.
- **[Sautiplay M3E Redesign]** Updated UI with Material 3 Expressive carousels, reactive search with suggestions, and unified Dark Blue theme.
- **[CI/CD Release Automation]** Automated multi-platform release build generation and Telegram channel release notifications.

## v0.6.20 — 2026-08-04

- **[DSP Engine & Audio Architecture]** Updated Sautiflow engine and Sautiplay app with 64-bit float DSP pipeline, bit-perfect hardware rate matching, Ambiophonics crossfeed, and psychoacoustic noise-shaping dither modes.
- **[Dynamic Cover Art & Theme Engine]** Added Material 3 Isolate-driven cover art color extraction (`ArtworkThemeService`) that generates harmonious palettes from album art without UI stutter.
- **[Waveform Seek Bar]** Added interactive waveform seek bar widget (`WaveformSeekBarWidget`) with background waveform extraction (`WaveformExtractorService`) and pending seek state reset handling across track changes.
- **[GPU GLSL Visualizers]** Added 15 custom GPU GLSL audio-reactive visualizer presets with a pinned mobile control bar and animation pause/resume on playback state changes.
- **[Network Sources & Media Streaming]** Added FTP and DLNA/UPnP network source browser, local folder caching, built-in HTTP local media server (`LocalMediaServer`), and network stream player navigation.
- **[App Onboarding]** Integrated `showcaseview` package with themed `AppShowcase` for step-by-step feature onboarding for new installs.
- **[Library & Storage]** Added Album and Genre hierarchical groupings for local library, and fixed mobile profile and playlist export file saving on Android and iOS.
- **[UI Organization & Polish]** Reorganized Settings screen into clean category sub-screens with unified Material 3 styling and fixed lint rule compliance.

## v0.6.19 — 2026-07-28

- **[AutoEQ & Presets]** Added native AutoEQ profile parser service supporting `GraphicEQ.txt` lines and `ParametricEQ.txt` text blocks (`autoeq_parser.dart`).
- **[AutoEQ UI]** Added unified AutoEQ & Presets Importer UI in Sautiplay to import and apply `.txt`, `.irs`, `.wav`, and `.vdc` profiles.
- **[AutoEQ Headroom Scaling]** Integrated automatic preamp gain scaling to prevent digital clipping when applying AutoEQ boosts.
- **[UI Fixes]** Fixed `NestedScrollView` and `Scrollbar` `ScrollController` position conflicts in Sautiplay tab views.

## v0.6.18 — 2026-07-20

- Bug fixes and improvements in the audio engine.
- Updated version numbers across the package and Sautiplay app.

## v0.6.17 — 2026-07-12

- **[Android]** Added MethodChannel hardware audio inspection for Android `AudioServiceActivity` in Sautiplay.
- **[Android]** Fixed JNI reflection hidden API restrictions on Android 9+ and resolved `IsolateAudioPlayer` inspection compatibility.

## v0.6.16 — 2026-07-04

- Fixed minor bugs and improved performance and stability.
- Updated Sautiplay app to use the latest version of Sautiflow.

## v0.6.15 — 2026-06-25

- **[Core/FFI]** Added real-time native hardware output inspection API (`AEHardwareInfo` & `ae_get_hardware_info`). Exposes active audio backend (`WASAPI`, `AAudio`, `Core Audio`, `PulseAudio`, `ALSA`), negotiated hardware sample rate, bit depth, buffer frame size, latency in ms, active soundcard device name, and exclusive mode status.
- **[Apps/UI]** Added Hardware Audio Output & Device Inspector modal sheet to Sautiplay Now Playing Screen.
- **[Core]** Fixed crossfade handling and resolved stability bugs in the Sautiflow library.
- **[Apps/UI]** Added Sauti DSP Suite effects, UI refinements, and performance improvements to Sautiplay.

## v0.6.11 — 2026-06-18

- Fixed Linux build error: added missing `cstdint` include for `uint32_t` in `TubeSimulator`.

## v0.6.10 — 2026-06-15

- GitHub Actions CI workflow fix: removed branch triggers from publish workflow to resolve pub.dev tag `refType` error.

## v0.6.9 — 2026-06-10

- CI deployment fix: bumped version following successful publish.

## v0.6.8 — 2026-06-05

- Fixed Linux build error (`cmath` / `std::abs`).
- Fixed Windows build error (coroutine deprecation warning).

## v0.6.4 — 2026-05-20

- Version bump for release.

## v0.6.3 — 2026-05-12

- **[Build]** Added unsigned iOS `.ipa` generation to GitHub Actions workflow for sideloading.
- **[Docs]** Updated Sautiplay README with instructions on how to install the `.ipa` using unsigned methods like Sideloadly or AltStore.

## v0.6.2 — 2026-05-02

- Fixed missing C++ headers in published package.

## v0.6.1 — 2026-04-20

- **[Core]** Added `getPipelineState()` API to query the native C++ audio engine pipeline state, tracking the flow from input source -> internal DSP processing -> hardware output format.
- **[Apps/UI]** Implemented the pipeline state viewer inside the Sautiplay EQ Screen.

## v0.6.0 — 2026-04-10

- **[DSP Effects]** Added Stereo Widening feature using a hybrid Haas Effect + Mid/Side (M/S) Matrix algorithm. Exposes `setStereoWiden({required bool enabled, required double width, required double delayMs})` in `MiniAudioPlayer` and `IsolateAudioPlayer`.
- **[UI/Apps]** Integrated Stereo Stage configuration knobs into the Example app and Sautiplay EQ screens.
- **[Apps]** Added persistent state saving for Stereo Widening options in Sautiplay's SharedPreferences.

## v0.5.0 — 2026-03-25

- **[Pitch & Spatialization]** Added native miniaudio audio features:
  - Pitch Control with `setPitch(double)`.
  - 3D Spatial Audio: enable via `setSpatializationEnabled(bool)` and position sound sources via `setPosition(x,y,z)`, `setDirection()`, and `setVelocity()`.
  - 3D Audio parameters: Doppler effect, attenuation models, rolloff factor, min/max gain, and distance thresholds.
  - Fading: `setFade(startVol, endVol, durationMs)`.
  - Playback scheduling: `scheduleStartTimeInPcmFrames(time)` and `scheduleStopTimeInPcmFrames(time)`.
- **[Example App]** Updated demonstration app with sliders to configure pitch shifting and 3D spatial audio in real time.
- **[Resampling]** Integrated `libsamplerate` (Secret Rabbit Code) for sinc sample rate conversion with algorithms:
  - `srcSincBestQuality`
  - `srcSincMediumQuality`
  - `srcSincFastest`
  - `srcZeroOrderHold`
  - `srcLinear`
- Exposed algorithms in `MiniAudioPlayer.setEngineResampleAlgorithm(ResampleAlgorithm)`.
- Updated Windows and Android CMake build systems to compile `libsamplerate` alongside `miniaudio`.
- Enhanced example application with UI dropdown to dynamically change resampling algorithms.

## v0.4.0-dev — 2026-02-15

- Added standalone object-oriented filter API wrapping miniaudio natively (`MiniaudioLpf1`, `MiniaudioLpf2`, `MiniaudioLpf`, `MiniaudioHpf1`).
- Added standalone `MiniaudioBiquad` filter wrapper.
- Added standalone `MiniaudioResampler` with support for linear and sinc algorithms and dithering modes.
- Added support for `s24` and `s32` AudioFormats in native engine mappings.
- Re-architected C++ FFI to expose standalone filters independently of the main `AudioEngineHandle` player.
- **[Real-Time DSP]** Injected `ma_lpf1`, `ma_hpf1`, and `ma_biquad` as native nodes in the main AudioEngineHandle data callback.
- **[Real-Time DSP]** Exposed `setEngineResampleAlgorithm` and `setEngineDitherMode` to dynamically re-configure the global audio device.
- Updated documentation and the example app with controls for testing native backend integrations.

## v0.3.0-dev — 2026-01-20

- Added mixed multiband FX implementation.
- Added public Dart model types for user-defined band chains:
  - `EqBandType` (`peak`, `bandpass`, `notch`, `lowshelf`, `highshelf`)
  - `EqBandConfig` (per-band `frequencyHz`, `q`, `gainDb`, `slope`, `enabled`)
- Added `MiniAudioPlayer` APIs:
  - `initMultibandFx(bands, enabled: true)`
  - `setMultibandFxBands(bands)`
  - `setMultibandFxEnabled(enabled)`
  - `clearMultibandFx()`
- Wired mixed multiband FX path through Dart FFI and native C/C++ ABI (`ae_set_multiband_fx_*`).
- Added real-time analyzer frame API for visualization pipelines:
  - Native C ABI: `ae_set_analyzer_enabled`, `ae_configure_analyzer`, `ae_poll_analyzer_frame`
  - Dart FFI & `MiniAudioPlayer`: `configureAnalyzer`, `setAnalyzerEnabled`, `getLatestAnalyzerFrame`, `analyzerStream`
- Added transition crossfade controls:
  - `setCrossfadeEnabled(bool)`
  - `setCrossfadeDurationMs(int)`
- Updated output sample-rate handling so `setOutputSampleRate(0)` applies native device rate mode.

## v0.2.0 — 2025-12-10

- Added miniaudio-powered FX APIs:
  - `setBandpass(enabled, cutoffHz, q)`
  - `setPeakEq(enabled, gainDb, q, frequencyHz)`
  - `setNotch(enabled, q, frequencyHz)`
  - `setLowshelf(enabled, gainDb, slope, frequencyHz)`
  - `setHighshelf(enabled, gainDb, slope, frequencyHz)`
- Wired FX across native engine, Dart FFI, and public `MiniAudioPlayer` API.
- Expanded example EQ screen with controls for new filter and EQ types.
- Updated documentation and feature lists with the new filter/EQ set.

## v0.1.0 — 2025-11-01

- Initial release of `sautiflow`.
- Cross-platform audio playback engine via miniaudio and Dart FFI.
- Playlist controls: play, pause, stop, seek, next, previous, jump, shuffle, loop.
- Audio effects support: gain, pan, EQ, reverb, low/high-pass, delay.
- Platform support: Android, iOS, macOS, Linux, and Windows.
