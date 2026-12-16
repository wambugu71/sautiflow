import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sautiplay/models/track_metadata.dart';
import 'package:sautiplay/widgets/vinyl_artwork.dart';

void main() {
  test('folder covers stay out of Now Playing when tags have no art', () {
    final folder = Uint8List.fromList([1, 2]);
    final embedded = Uint8List.fromList([3, 4]);
    final noCover = TrackMetadata('Artist', null, folderArtwork: folder);
    expect(noCover.trackArtwork, isNull);
    expect(noCover.albumArt, same(folder));
    final withCover = TrackMetadata('Artist', embedded, folderArtwork: folder);
    expect(withCover.trackArtwork, same(embedded));
    expect(withCover.albumArt, same(embedded));
  });

  testWidgets('vinyl follows playback, theme, size and reduced motion',
      (tester) async {
    Future<void> show(
            {bool playing = true,
            bool reduced = false,
            double side = 180,
            Color primary = Colors.blue}) =>
        tester.pumpWidget(MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
                child: SizedBox.square(
              dimension: side,
              child: VinylArtwork(
                  playing: playing,
                  primary: primary,
                  secondary: Colors.amber,
                  surface: Colors.black),
            )),
          ),
        ));
    double turns() => tester
        .widget<RotationTransition>(find.byType(RotationTransition))
        .turns
        .value;
    CustomPainter label() => tester
        .widget<CustomPaint>(find.descendant(
          of: find.byType(RotationTransition),
          matching: find.byType(CustomPaint),
        ))
        .painter!;
    await show();
    final originalLabel = label();
    await tester.pump(const Duration(milliseconds: 450));
    expect(turns(), closeTo(.25, .001));
    for (final hz in [60, 120]) {
      final before = turns();
      for (var frame = 0; frame < hz ~/ 4; frame++) {
        await tester.pump(Duration(microseconds: (1000000 / hz).round()));
      }
      expect(turns() - before, closeTo(250 / 1800, .0001));
      expect(label(), same(originalLabel));
    }
    await show(playing: false);
    final paused = turns();
    await tester.pumpAndSettle();
    expect(turns(), paused);
    await show(side: 520, primary: Colors.pink);
    expect(tester.getSize(find.byType(RotationTransition)).width,
        closeTo(197.6, .01));
    expect(label().shouldRepaint(originalLabel), isTrue);
    await tester.pump(const Duration(milliseconds: 450));
    expect(turns(), greaterThan(paused));
    await show(reduced: true);
    final stopped = turns();
    await tester.pump(const Duration(seconds: 1));
    expect(turns(), stopped);
    await show();
    await tester.pump(const Duration(milliseconds: 100));
    expect(turns(), isNot(stopped));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });
}
