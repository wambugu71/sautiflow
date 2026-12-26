## v1.3.0 — 2026-12-26
- Direct NewPipeExtractor v0.27.1 (Android): Replaced yt_extractor with a native Kotlin bridge and OkHttp downloader, complete with R8 keep rules and multi-site URL support (YouTube, SoundCloud, Bandcamp, PeerTube, media.ccc.de)
- Resilient Streaming Resolver: Moved stream extraction to a persistent worker isolate with cooperative cancellation, per-engine circuit breakers, hedged SaveTube fallback, retry handling, and negative caching
- FFmpeg & Offline Cache Improvements: Better static media reconnection and probing in FFmpeg, pooled download client, and smarter cached-stream fallback routing
- Vinyl Artwork & Cover Search: Added a theme-aware vinyl disc when artwork is missing in Now Playing plus online album art search and local cover caching
- Database & Build Fixes: Idempotent SQLite schema migrations, Windows native-assets install fix, tuned Android Gradle memory settings, and expanded streaming tests

## v1.2.0 — 2026-11-28
- Personal SOFA HRTF & 5.1/7.1 Bass Management: Added AES69 personal SOFA HRTF spatialization with 6 bundled headphone HRTF presets (MIT KEMAR, ARI, CIPIC, LISTEN) plus discrete 5.1/7.1 bass management and per-speaker trim/delay calibration
- Reorderable DSP Signal Chain: Reorder all 26 DSP modules in real time from the new drag-and-drop Signal Chain sheet with full Audio Profile persistence
- True-Stereo NUPOLS Convolver: Upgraded to a 4-path true-stereo partitioned FFT convolver with automatic r8brain IR resampling and hardened native impulse response decoding
- Engine Upgrades (Device Picker, Silence Skip & Offline Analysis): Added desktop output device selection, silence skipping & edge trimming, direct seconds/frame seeking, native push event queue, and stateless offline LUFS/true-peak/BPM/silence analysis
- Desktop Bit-Perfect, AutoMix & Streaming Hardening: Added WASAPI fallback ladder, macOS CoreAudio Hog Mode, Linux ALSA direct output, Bit-Perfect Auto-Match preset, dual-deck Next/Prev crossfade with constant-power LR4 bass-swap, and hardened 256-tap Kaiser FFmpeg streaming with persistent Stream Buffer Profiles
- Full DSP Suite Overhaul: Audited and overhauled EQ (Parametric, Dynamic, Graphic, Tone, AutoEQ), Dynamics & Limiters (lock-free Master Limiter, 4x true-peak Lookahead AGC, BS.1770 loudness, live GR/LUFS meters), Crossfeed (BS2B, Meier, Natural, RACE, OpenStage), Crystalizer, Clarity, De-Esser, Noise Gate, Downward Expander, Dialog Enhancer, and Dynamic Bass

## v1.1.1 — 2026-11-26
- Studio Reverb Overhaul: Overhauled all five native reverb engines (Hadamard FDN, Keith Barr Ring, Griesinger Tank, Lattice, Diffusion) with isolated state and responsive M3E dropdown controls
- 3-Band LR4 Stereo Enhancer & Hilbert Stereo Imager: Upgraded Stereo Enhancer to a 3-band Linkwitz-Riley adaptive M/S engine that preserves center vocals, and added phase-matched Hilbert quadrature & RMS compensation across all Stereo Imager modes
- Spatial Surround Suite: Overhauled Cinema Matrix 5.1, Binaural HRTF, and 3D Acoustic Stage processing with LR4 bass anchoring and clean bypass behavior
- Analog Warmth & Vintage Tape Drift Calibration: Enabled DC blocking across all Warmth profiles, added monotonic tanh saturation and TPT tape LPF, calibrated all 4 Tape Drift presets across native/UI with smooth HF damping, and wired PDC latency & Zone 1–3 real-time mutex safety

## v1.1.0 — 2026-11-26
- Android Background Playback & Media Notification Fix: Preserved notification/media control icons in release builds via R8 keep rules and hardened foreground service & AudioSession focus recovery
- 3-Band Lookahead AGC + Bass-Safe Limiter DSP: Added 3-band lookahead AGC and brickwall peak limiter with real-time telemetry and EQ controls
- Adaptive Perceptual Artwork Theme: Added perceptual color extraction, palette personality analysis, background isolate worker, and SQLite palette caching
- Startup & Build Reliability: Non-blocking isolate/AudioService initialization, playback-time notification permission recheck, and AGP 9.1.1 / Gradle 9.5.0 CI updates

## v1.0.0 — 2026-11-22
- Android Oboe & DAP Hi-Res Driver: Native AAudio/OpenSLES Oboe sink and dedicated Hi-Res audio driver support for selected DAPs
- Direct USB DAC Driver: Direct libusb UAC 1.0/2.0 output with Hi-Res USB DAC controls bypassing OS resampling
- Multi-Channel DSD & DoP: Seamless multi-channel Native DSD and DoP channel switching
- Dynamic Sample-Rate Clamping & Bit-Depth: Hardware/DAC-aware sample-rate clamping and enforced output bit depth across engine and UI
- Uniform F32/F64 DSP & Signal Path UI: Zero F32 islands in the 64-bit DSP chain, interactive Signal Path diagnostics, 64-bit crossfeed, and Custom Dynamic System controls
- Chromecast 24-bit/192 kHz & Network Sources: Bit-Perfect/DSP Chromecast output, DLNA fixes, and SFTP, SMB, Subsonic, WebDAV, and FTP streaming relay
- libprojectM Visualizer: Integrated Milkdrop-compatible visualizer with optimized zero-alloc FFT/waveform pipeline
- Audiophile Auto DJ: Smart hybrid mixing, LR4 phase-aligned bass swap, Camelot wheel harmonic analysis, and seamless tempo glide
- CUE Sheets & Smart Playlists: External/embedded CUE virtual sub-tracks, Drift-backed playlists, smart playlist rules, and metadata intelligence
- UI & Streaming Polish: M3E mobile album art shapes, adaptive marquee, Cached Streams multi-select/playlist creation, and YouTube stream stability

## v0.6.32 — 2026-10-19
- Cytomic SVF 64-Bit Parametric EQ: Andy Simper trapezoidal SVF filters with Orfanidis Nyquist de-cramping and zero zipper noise
- Matrix-Compensated Graphic EQ: Matrix-inverted band interaction compensation, monotonic PCHIP spline graph, dual-channel L/R controls, and slider coupling
- Audiophile Tone & Psychoacoustic Clarity: Baxandall proportional-Q tone controls, Quad 650 Hz tilt seesaw, and harmonic clarity master
- 3 Studio Reverb Engines: 8-channel Hadamard FDN, Keith Barr recirculating ring, and David Griesinger Spin & Wander tank
- Per-Track Loudness & Seamless Crossfade: Persistent loudness caching, instant BS.1770 seeding on jumps, anti-blast protection, and loudness-aware crossfades
- High-Refresh Visualizers: 120 Hz fullscreen spectrum overlay with Hero return animation and dual-channel hardware-vsync oscilloscope (X-Y Lissajous, split trace)
- Material 3 Expressive Polish: M3E typography scale with 12 selectable fonts, compact chip selector, and m3e_seekbar with AOSP wavy mode
- Proximity Wave Gestures: Hands-free air wave track navigation with optical jitter rejection, pocket safety, and haptics
- Low-Latency Exclusive Mode: 256-frame hardware buffers for AAudio MMAP & WASAPI, dynamic ring-buffering, and active DSP in auto-rate mode
- Real-Time Safety & Resampling: 64-tap SWR sinc resampler with dynamic mid-stream recovery, true lookahead limiter, and 24-in-32 calibrated dither
- AutoEQ Engine Alignment: Clean PEQ/GEQ profile switching, automatic preamp headroom restoration, and extended filter types

## v0.6.31 — 2026-10-01
- 7-Zone Studio Mastering: Clean signal chain with zero intermodulation, post-saturation reverb, and true-peak limiter protection
- Drift SQLite Persistence: Fast ACID-compliant storage for liked songs, recently played, playlists, and settings state
- Multi-Storage & Batch Library: Native internal and SD card folder navigation, sticky selection action bar, and batch deletion
- Reactive Shimmer UI: Instant reactive state, skeleton shimmer loading, and enriched metadata across all library and search screens
- Format-Aware Waveforms: Fast background acoustic extraction with persistent binary caching
- 60–120 Hz Fluid Transitions: Dynamic cover art palette extraction, GPU scroll optimization, and decoupled now-playing controls
- Trilingual Localization: Complete app localization for English, Swahili, and Amharic with in-app language picker
- Advanced Audio Focus: Audio ducking, call resumption, auto-start, and multi-click headset button controls
- Bit-Perfect Hardware Delivery: Direct integer PCM streaming in exclusive mode with anti-clipping headroom limiter
- Dattorro Reverb & Crossfeed Fixes: Calibrated acoustic presets, accurate physical RT60 scaling, and click-free BS2B crossfeed

## v0.6.30 — 2026-09-24
- r8brain Resampling Standardization: Standardized on r8brain 24-bit Minimum Phase as default resampler; retired legacy libsoxr and migrated saved preferences seamlessly
- Artist Profiles & Discography Browsing: Interactive artist names in Now Playing, MiniPlayer, and albums leading to full artist profiles, top tracks, releases, and catalog explorer
- Smooth Loudness & Crossfades: Frame-0 loudness initialization and loudness-aware crossfade mixing eliminate volume surges and delays on track changes
- AutoEQ Reset & Headroom Alignment: Clearing AutoEQ resets digital headroom preamp to 0 dB, zeroes Graphic EQ, disables Parametric EQ, and restores the inline bypass button
- Offline Stream Caching: Added Save to Offline Cache button on Now Playing screen with accelerated downloads and Windows path sanitization
- AAudio Low-Latency Buffer Configuration: Configurable AAudio buffer capacity with accurate latency telemetry and buffer depth diagnostics
- Settings UX Overhaul: Responsive multi-line settings tiles, clear human-readable audio explanations, and streamlined category organization
- Stream Log Redaction: Redacted stream URLs and auth tokens from network and audio engine logs for complete privacy

## v0.6.29 — 2026-09-20
- SIMD DSP Acceleration: 14 high-compute DSP modules vectorized across NEON, SSE/AVX, and scalar fallbacks with a new 58-test verification suite
- Six New DSP Engines: Dynamic Loudness (ISO 226), AutoEQ profile importer, Broadcast Leveller (EBU R128), Studio Noise Gate, 6-Band Dynamic EQ, and Vintage Tape Drift
- OpenStage Crossfeed: Cleanroom spherical-head crossfeed with animated soundstage visualizer and Speaker Angle, Gain Comp, and Mix controls
- FFmpeg Decoder Unification: Local files fall back to FFmpeg when miniaudio fails; legacy MP4/AAC and minimp4 paths removed
- Convolver Stability: Pop-free IR hot-swapping, no more real-time thread starvation, HeSuVi 14-channel routing fix, and soft-saturation clipping guard
- AutoEQ Profile System: Headphone profile library, parametric profile import, and a pinned control bar on the effects screen
- Live Stereo Analyzer: Real interleaved L/R capture with phase correlation, balance, M/S RMS, and width driving a live goniometer
- Waveform Seek Bar: Isolate-based extraction and batched GPU rendering for smooth 60-120 Hz transitions
- Album Art Shapes: Configurable album art shapes plus safer queue rows with swipe-to-dismiss disabled
- GPL-3.0 Licensing: Engine and app relicensed under GPL-3.0 with expanded third-party notices

## v0.6.28 — 2026-09-16
- Parametric EQ Filter Expansion: Added allpass, asuperpass, bandreject, asuperstop, and asupercut filters with analytical biquad coefficient derivation and real-time acoustic curves
- Native FFmpeg Metadata Reader: Fast native extraction of audio tags, embedded album art, and ReplayGain packet side-data
- Audiophile DSP & Real-Time Safety: Lock-free audio callbacks, active oversampling for warmth & clarity DSPs, anti-aliasing fixes, and true bit-perfect bypass
- Resampler & Stream Correctness: Flushed resampler filter tails, thread-safe algorithm transitions, and deadlock-free network stream decoder
- In-App FAQ & User Manual: Interactive Material 3 Expressive FAQ viewer with search, category filters, and bit-perfect playback guidance
- Live ReplayGain Telemetry: Real-time track and album ReplayGain gain and peak readouts in Audio Engine Diagnostic panel
- Refined Waveform Seek Bar: Taller, finer bars with interpolated audio sampling for accurate seeking

## v0.6.27 — 2026-09-08
- True 64-Bit Float DSP Pipeline: IEEE 754 double precision processing across the entire active DSP chain with zero-allocation buffer safety
- Remez Equiripple Oversampler: Flat passband response (<0.75 dB ripple), exact DC unity gain, and inverted tap chronology fix
- Dattorro Diffuse Tank Reverb: Studio-grade figure-8 diffuse tank with quadrature LFO modulation, Abbey Road pre-filter, and 14 decorrelated taps
- Bell & Tilt Parametric EQ: New filter types with pivot frequency, variable slope, and composite frequency response graph
- 4 Premier FFT Windows: Hann, Hamming, Blackman-Harris, and Flat-Top window functions with interactive settings selector
- Next-Gen Spectrum Visualizers: Physics Dot Matrix and Fluid Wave Area custom canvas analyzers running at 60/120 FPS
- Sample-Rate Aware Visualizers: Dynamic Nyquist limit calculations and Logarithmic vs Linear scaling modes
- Streamlined EQ & UI Decimation: Optimized DSP chain ordering and readable 16/32 band Graphic EQ labels on mobile
- Decoupled Stream Resampler: FFmpeg streams resampled via native SwrContext without external sinc dependencies
- Memory & Queue Optimization: Downscaled isolate album art parsing (>99% RAM savings) and fast draggable queue scrollbar

## v0.6.26 — 2026-09-08
- In-App Update Detection: Automated release discovery against GitHub Releases with architecture-aware asset matching
- Background Isolate Downloader: Smooth 120 FPS downloads via dedicated worker isolate with throttled updates
- Resumable Downloads: Automatic HTTP Range resumption on network drop or reconnect
- Material 3 Expressive Dialog: M3EDialog with animated M3E linear wavy progress indicator and tabular size counters
- Resilient Error Handling: 18s inactivity watchdog for silent connection drops and guaranteed file handle safety
- Native APK Installation: Direct package installer launch on Android with FileProvider support
- Settings Screen Badge: Real-time update checks and notification badge in Settings

## v0.6.25 — 2026-09-03
- Bugs fixes and performance  improvements
- Added ability to select  backend  for  android(only). 
- Decoupled homescreen UI

## v0.6.24 — 2026-09-02
- Android Online Streaming: Restored reliable playback with resilient FFmpeg resampler fallback (SoXR to SWR)
- Instant Track Switching: Eliminated decoder lock contention, reducing playlist jump delay from 20s to 1ms
- Dynamic Rate Probing: Guarded against unprobed sample rates to ensure stable network stream initialization
- Android Media Notification: Fixed buffered position calculation to prevent media controls stalling
- Push Stream Latency: Optimized 32KB buffer threshold for instant playback on live online feeds
- System Audio Telemetry: Connected real-time stream telemetry to lockscreen and notification controls

## v0.6.23 — 2026-09-01
- Universal Native Streaming: Full embedded FFmpeg streaming support across Windows, Linux, Android, iOS, and macOS
- Dynamic System Bass DSP: 4-pole multi-band ladder matrix with 19 acoustic transducer hardware presets
- Dynamic Drive Controls: Smooth sample-by-sample acoustic tuning directly from SautiPlay EQ screen
- Perceptual Volume Curve: Natural cubic volume response and accurate dB gain calibration
- Default Safety Limiter: Inter-sample clipping prevention enabled by default for distortion-free playback
- Equal-Loudness Spectrum Analyzer: ISO 226 human-hearing curve compensation for real-time visualizer
- Battery & CPU Optimization: Dynamic status polling and smooth exponential audio ducking

## v0.6.22 — 2026-08-30
- Real-time Synced Lyrics: Auto-scrolling lyrics with viewport line centering and interactive timestamp seeking
- Online & Offline Lyrics: YouTube Music API timed lyrics integration and companion .lrc / .txt local file import
- Studio Dynamic Range Compressor: Pro-grade dynamics control with interactive transfer curve and auto-makeup
- Downward Expander & Noise Reducer: Adaptive noise floor cleanup and silent background reduction
- Split-Band & Wide-Band De-Esser: Precise vocal sibilance suppression
- Subsonic 18Hz Filter: Driver protection against DC rumble and low-frequency distortion
- 2x Polyphase Oversampling: High-fidelity anti-aliasing for saturation stages
- 3D Metallic Audio Knobs: Premium tactile controls with glowing indicator needles

## v0.6.21 — 2026-08-26
- Embedded FFmpeg native streaming backend for HLS, DASH, ICY radio & online URLs
- Zero-latency 3D Spatial Surround Suite (Field Expander, Haas, ViPER, Matrix 5.1)
- Reverb wet/dry parametric gain staging & BS.1770 loudness normalizer telemetry
- Material 3 Expressive carousels on Home screen and reactive search with suggestions
- DLNA cast-out and integrated DLNA MediaRenderer receiver
- Automated CI/CD release builds and Telegram release notifications

## v0.6.20 — 2026-08-18
- Reesigned the app with material 3 expressive components for a fresh look. 
- Add developer info (name, copyright year) to Misc & System About section
- Add inline changelog viewer to Misc & System screen
- File extension sorting (A-Z / Z-A) in tracks sort dialog
- Fix NULL-deref crash when enabling LPF, HPF, biquad, or shelf filters
- Add cached online streams view with playlist playback
- Convolver, DDC, and crossfeed expanders now auto-expand and persist state
- Cache network streams to disk for reliable online playback; cap Up Next to 20 tracks
- Remove genre tab and grouping from Library screen
- Set Shapes.slanted as default album art shape, applied to mini player
- Optimize queue scroll performance and tune dismissible gestures
- Fix intermittent crash and assertion abort on track skip / jump
- Fix RenderFlex overflow in EQ and Sauti DSP tabs using sliver layout
- Switch bottom navigation to M3ENavigationBar components

## v0.6.10 — 2026-08

- Add active hardware output device and route info to audio engine diagnostic panel
- Sync wavy/linear slider style with mini-player progress bar
- Adapt Material 3 Expressive card lists to Look & Feel themes
- Upgrade SautiPlay UI to Material 3 Expressive (M3E) component system
- Add M3E slider style selector; refine seekbar touch sensitivity; remove bubble
- Optimize queue and library list rendering; throttle album art extraction workers
- Redesign Visualizer subscreen with M3E components and live spectrum preview
- Fix missing Material ancestor for dialogs and profile controls

## v0.6.0 — 2026-08

- Implement reactive Material 3 Expressive theme adaptation across SautiPlay
- Refactor Settings and Sauti DSP sub-screens to M3E components
- Redesign Equalizer and DSP screen with M3E vertical sliders
- Redesign Home, Search, and Online Playlist screens with M3E
- Integrate M3E components across Library, Song Info dialogs, and card lists

## v0.5.5 — 2026-07

- Fix native crash during rapid track skipping
- Add True-Peak limiter and BS.1770-4 LUFS loudness normalizer (Release 1 Quality Foundation)
- Add Polarity Inversion, L/R Swap, and Per-Channel Gain in DSP engine and settings
- Add Loudness-Aware Crossfade
- Fix live audio settings update without playback interruption
- Add Plugin Delay Compensation and per-node latency telemetry
- Add developer audio engine diagnostic panel

## v0.5.0 — 2026-07

- Fix push-stream startup, drain garbage queue, and align S24 buffer layout
- Fix libsamplerate and libsoxr pitch, tempo, and artifact issues
- Fix crash when disabling Auto Sample-Rate Match during active playback
- Final cleanup of 3-rate architecture and allocation-free audio callback
- Implement modular sample-rate-aware Crossfeed DSP node
- Fix A-B repeat loop timing, buffer flushing, and position tracking
- Implement separated sample-rate architecture and Auto Sample-Rate Match
- Integrate libsoxr resampler engine with selectable quality options
- Reset frame position counters on crossfade track transition
- Resolve resampler VTable latency frame dropouts; add quality tier UI

## v0.4.0 — 2026-06

- Add 7 GLSL 3D fragment shader visualizers and 2 canvas visualizers
- Fix Auto Bit-Perfect DAC rate switching crash and audio freeze
- Deduplicate music tracks by fast file-content hash and folder subsumption
- Add swipe left/right gesture controls to mini player
- Hybrid engine architecture: fast seeking, sample-rate pitch fix, WASAPI exclusive stability
- Worker-driven SPSC ring buffer, garbage collector queue, and lock-free parameters
- Enhance Auto Bit-Perfect with exclusive MMAP and low-latency profile
- Add toast notifications for Bit-Perfect mode accept / reject

## v0.3.0 — 2026-05

- Add Auto Bit-Perfect hardware rate matching and 64-bit float DSP math
- Fix resampler bugs, real-time audio allocation, and LibSampleRate vtable gaps
- Expose miniaudio filters via FFI and integrate real-time filter graphs
- Expand output channel UI to 1-8 channels (surround support)
- Add 3D audio spatialization: sound cones, attenuation, and listener controls
- Add MulticastLock, Wi-Fi permissions, and iOS local network entitlements for DLNA discovery
- Fix dithering processor: correct F32 bypass bug and full-scale TPDF dither
- Expose Ambiophonics R.A.C.E. parameters with soundstage visualizer UI
