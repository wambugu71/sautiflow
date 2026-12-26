import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sautiplay/services/track_artwork_service.dart';

// Opt in with flutter test --dart-define=LIVE_YOUTUBE=true test/youtube_direct_live_test.dart
void main() {
  test('YouTube Music cover search returns decodable medium or larger art',
      () async {
    final matches = await TrackArtworkService.instance.search('Sauti Sol Suzanna');
    expect(matches, isNotEmpty);
    final buffer = await ui.ImmutableBuffer.fromUint8List(matches.first.bytes);
    addTearDown(buffer.dispose);
    final image = await ui.ImageDescriptor.encoded(buffer);
    addTearDown(image.dispose);
    debugPrint('Cover: ${image.width}x${image.height}');
    expect(image.width, greaterThanOrEqualTo(320));
    expect(image.height, greaterThanOrEqualTo(240));
  }, skip: !const bool.fromEnvironment('LIVE_YOUTUBE'));
}
