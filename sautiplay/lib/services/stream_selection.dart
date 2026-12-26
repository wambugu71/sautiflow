import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Supported audio streaming quality presets.
enum AudioQualityPreset {
  /// ~48-51 kbps (Opus Tag 249 / AAC Tag 139) - Maximum bandwidth conservation
  low,

  /// ~68-70 kbps (Opus Tag 250) - Balanced mobile streaming
  medium,

  /// ~128 kbps (AAC-LC Tag 140 / Opus) - High fidelity AAC
  high,

  /// ~135-160 kbps (Opus Tag 251) - Maximum YouTube audio bitrate
  audiophile,
}

/// Pure descriptor for stream selection so selection math can be unit-tested
/// without instantiating YouTube's manifest internals.
class StreamCandidate {
  final int index;
  final double bitrateKbps;
  final bool isMp4OrAac;

  const StreamCandidate({
    required this.index,
    required this.bitrateKbps,
    required this.isMp4OrAac,
  });
}

/// Selector utility for filtering and sorting audio streams by quality preset
/// and container. Shared by every on-device extraction engine.
class AudioStreamSelector {
  /// Selects the best candidate index (into the caller's unsorted list) for
  /// [quality] and [preferAac].
  static int selectCandidateIndex(
    List<StreamCandidate> candidates, {
    AudioQualityPreset quality = AudioQualityPreset.audiophile,
    bool preferAac = false,
  }) {
    if (candidates.isEmpty) {
      throw Exception('No audio-only streams found in manifest.');
    }

    final sorted = List<StreamCandidate>.from(candidates)
      ..sort((a, b) => a.bitrateKbps.compareTo(b.bitrateKbps));

    List<StreamCandidate> pool = sorted;
    if (preferAac) {
      final aac = sorted.where((c) => c.isMp4OrAac).toList();
      if (aac.isNotEmpty) {
        pool = aac;
      }
    }

    switch (quality) {
      case AudioQualityPreset.low:
        return pool.first.index;

      case AudioQualityPreset.medium:
        final mid = pool
            .where((s) => s.bitrateKbps >= 55 && s.bitrateKbps <= 110)
            .toList();
        return (mid.isNotEmpty ? mid.first : pool[pool.length ~/ 2]).index;

      case AudioQualityPreset.high:
        final highAac = pool
            .where((s) => s.isMp4OrAac && s.bitrateKbps >= 100)
            .toList();
        if (highAac.isNotEmpty) return highAac.last.index;
        final highStreams = pool.where((s) => s.bitrateKbps >= 110).toList();
        return (highStreams.isNotEmpty ? highStreams.first : pool.last).index;

      case AudioQualityPreset.audiophile:
        return pool.last.index;
    }
  }

  static AudioOnlyStreamInfo selectStream(
    StreamManifest manifest, {
    AudioQualityPreset quality = AudioQualityPreset.audiophile,
    bool preferAac = false,
  }) {
    final audioStreams = manifest.audioOnly.toList();
    if (audioStreams.isEmpty) {
      throw Exception('No audio-only streams found in manifest.');
    }

    final candidates = [
      for (int i = 0; i < audioStreams.length; i++)
        StreamCandidate(
          index: i,
          bitrateKbps: audioStreams[i].bitrate.kiloBitsPerSecond,
          isMp4OrAac: audioStreams[i].container == StreamContainer.mp4 ||
              audioStreams[i].audioCodec.toLowerCase().contains('mp4a'),
        ),
    ];
    final chosenIdx = selectCandidateIndex(
      candidates,
      quality: quality,
      preferAac: preferAac,
    );
    return audioStreams[chosenIdx];
  }
}
