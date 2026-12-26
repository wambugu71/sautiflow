import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sautiplay/database/preferences_store.dart';
import 'package:sautiplay/models/cached_stream_item.dart';
import 'package:sautiplay/services/cached_stream_service.dart';
import 'package:sautiplay/services/track_artwork_service.dart';
import 'package:sautiplay/widgets/album_art_search_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const id = 'Abc123_45-X';
  const low = 'https://lh3.googleusercontent.com/cover=w60-h60-l90-rj?x=1';
  const high = 'https://lh3.googleusercontent.com/cover=w768-h768-l90-rj?x=1';
  final image = img.encodePng(img.Image(width: 600, height: 600));
  final tiny = img.encodePng(img.Image(width: 120, height: 90));

  test('prefers square Music covers and upgrades video URLs and legacy IDs',
      () {
    expect(TrackArtworkService.candidates(id, low).first, high);
    for (final old in [null, id, 'https://i.ytimg.com/vi/$id/default.jpg']) {
      expect(TrackArtworkService.candidates(id, old), [
        'https://i.ytimg.com/vi/$id/maxresdefault.jpg',
        'https://i.ytimg.com/vi/$id/hqdefault.jpg',
      ]);
    }
    expect(
        TrackArtworkService.candidates('https://radio.example', null), isEmpty);
  });

  group('persistent artwork', () {
    late Directory dir;
    late CachedStreamItem cached;
    late TrackArtworkService offline;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('sauti_art_test');
      final audio = File(p.join(dir.path, 'stream_$id.webm'));
      await audio.writeAsBytes(List.filled(2048, 42));
      cached = CachedStreamItem(
        videoId: id,
        title: 'Song',
        artist: 'Artist',
        durationSeconds: 90,
        filePath: audio.path,
        fileSizeBytes: 2048,
        cachedAt: DateTime.now(),
        thumbnailUrl: low,
      );
      offline = TrackArtworkService(
        supportDirectory: () async => dir,
        createClient: () => fail('Unexpected network request'),
      );
    });
    tearDown(() async => dir.delete(recursive: true));

    test(
        'download metadata and artwork survive refresh and are removed together',
        () async {
      PreferencesStore.instance.setMockValues({});
      final cache = CachedStreamService.instance;
      final file =
          File(p.join(dir.path, 'sautiplay_downloads', 'stream_$id.webm'));
      await file.parent.create();
      await File(cached.filePath).copy(file.path);
      final download = cached.copyWith(filePath: file.path);
      await download.artworkFile.create(recursive: true);
      await download.artworkFile.writeAsBytes(image);
      await cache.registerCachedStream(
        videoId: id,
        title: 'Song',
        artist: 'Artist',
        filePath: file.path,
        album: 'Album',
        albumArtist: 'Performer',
        trackNumber: 2,
        thumbnailUrl: high,
      );
      await cache.registerCachedStream(
        videoId: id,
        title: 'Song',
        artist: 'Artist',
        filePath: file.path,
        thumbnailUrl: id,
      );
      final restored =
          (await cache.refreshCache()).singleWhere((e) => e.videoId == id);
      expect(restored.thumbnailUrl, high);
      expect(restored.album, 'Album');
      expect(restored.albumArtist, 'Performer');
      expect(restored.trackNumber, 2);
      expect(
          (await offline.loadStream(id, null, cached: restored))?.bytes, image);
      await cache.removeCachedStream(file.path);
      expect(restored.artworkFile.existsSync(), isFalse);
    });

    test('playback and download share one fetch, replay uses only disk',
        () async {
      var requests = 0;
      final service = TrackArtworkService(
        supportDirectory: () async => dir,
        createClient: () => MockClient((request) async {
          requests++;
          expect(request.url.toString(), high);
          return http.Response.bytes(image, 200);
        }),
      );
      final covers = await Future.wait([
        service.loadStream(id, low),
        service.loadStream(id, low, cached: cached),
      ]);
      expect(requests, 1);
      expect(covers.first?.url, high);
      expect(covers.last?.bytes, image);
      final restored = CachedStreamItem.fromJson(cached.toJson());
      expect(
          (await offline.loadStream(id, low, cached: restored))?.bytes, image);
      final permanent =
          cached.copyWith(filePath: p.join(dir.path, 'docs', 'song.webm'));
      await File(permanent.filePath).create(recursive: true);
      await offline.loadStream(id, null, cached: permanent, previous: cached);
      expect(await permanent.artworkFile.readAsBytes(), image);
    });

    test(
        'repairs corrupt disk art and rejects tiny placeholders and bad images',
        () async {
      await cached.artworkFile.create(recursive: true);
      await cached.artworkFile.writeAsBytes([1, 2, 3]);
      final service = TrackArtworkService(
        supportDirectory: () async => dir,
        createClient: () => MockClient((request) async {
          if (request.url.toString() == high) {
            return http.Response('missing', 404);
          }
          if (request.url.toString() == low) {
            return http.Response('not an image', 200);
          }
          return http.Response.bytes(
              request.url.path.endsWith('hqdefault.jpg') ? image : tiny, 200);
        }),
      );
      final cover = await service.loadStream(id, low, cached: cached);
      expect(cover?.url, endsWith('hqdefault.jpg'));
      expect(await cached.artworkFile.readAsBytes(), image);
    });

    test('network failure leaves cached audio intact without a bogus cover',
        () async {
      final service = TrackArtworkService(
        supportDirectory: () async => dir,
        createClient: () =>
            MockClient((_) async => throw http.ClientException('offline')),
      );
      expect(await service.loadStream(id, low, cached: cached), isNull);
      expect(cached.exists, isTrue);
      expect(cached.artworkFile.existsSync(), isFalse);
    });

    test('manual covers persist per song and separate cue tracks', () async {
      final writer = TrackArtworkService(supportDirectory: () async => dir);
      await writer.saveSelection('file:///music/song.flac#0-90', image);
      expect(await offline.selection('file:///music/song.flac#0-90'), image);
      expect(await offline.selection('file:///music/song.flac#90-180'), isNull);
      await writer.saveSelection(id, image);
      expect(
          (await offline.loadStream(id, null, cached: cached))?.bytes, image);
      expect(await cached.artworkFile.readAsBytes(), image);
    });
  });

  testWidgets('art search handles offline, retry, no results and selection',
      (tester) async {
    final queries = <String>[];
    Uint8List? selected;
    var current = true;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          selected = await AlbumArtSearchDialog(
            title: '01 - Sunshine.flac',
            artist: '/private/music/song.flac',
            search: (query) async {
              queries.add(query);
              if (queries.length == 1) throw const SocketException('offline');
              if (queries.length == 2) return [];
              return [(title: 'Sunshine', artist: 'The Band', bytes: image)];
            },
          ).show(context, isCurrent: () => current);
        },
        child: const Text('Open'),
      ),
    ))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(queries.single, 'Sunshine');
    expect(find.textContaining('Connect to the internet'), findsOneWidget);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No covers found'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Sunshine The Band');
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    expect(queries.last, 'Sunshine The Band');
    expect(selected, isNull);
    await tester.tap(find.text('The Band'));
    await tester.pumpAndSettle();
    expect(selected, same(image));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    current = false;
    await tester.tap(find.text('The Band'));
    await tester.pumpAndSettle();
    expect(selected, isNull);
    expect(find.text('Song changed. Cover not applied.'), findsOneWidget);
  });
}
