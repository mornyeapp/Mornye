import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/artist_picture_finder.dart';
import 'package:mornye/services/artist_picture_store.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late File source;

  ArtistPictureStore store({bool readable = true}) => ArtistPictureStore(
    directory: () async => root,
    resize: (input, output) async {
      if (!readable) return false;
      await File(input).copy(output);
      return true;
    },
  );

  setUp(() async {
    root = await Directory.systemTemp.createTemp('artist_pictures_test_');
    source = File(p.join(root.path, 'picked.png'));
    await source.writeAsBytes([1, 2, 3]);
  });

  tearDown(() => root.delete(recursive: true));

  test('twelve artist rows share one cold index read', () async {
    const url = 'https://img.example.test/five.jpg';
    await store().saveLookup('Artist 5', url);
    final directory = Completer<Directory>();
    var directoryReads = 0;
    final pictures = ArtistPictureStore(
      directory: () {
        directoryReads++;
        return directory.future;
      },
    );
    final rows = Future.wait([
      for (var i = 0; i < 12; i++) pictures.read('Artist $i'),
    ]);
    directory.complete(root);
    final records = await rows;
    expect(records.nonNulls.single.found, url);
    expect(records[5]?.found, url);
    expect(directoryReads, 1);
    expect((await pictures.read('ARTIST 5'))?.found, url);
    expect(directoryReads, 1);
  });

  test('an unreadable index can be replaced by the next update', () async {
    final folder = await Directory(
      p.join(root.path, 'artist_pictures'),
    ).create();
    await File(p.join(folder.path, 'index.json')).writeAsString('{');
    final pictures = store();
    expect(await pictures.read('Artist'), isNull);
    const url = 'https://img.example.test/artist.jpg';
    await pictures.saveLookup('Artist', url);
    expect((await store().read('Artist'))?.found, url);
  });

  test('a chosen picture is kept under the name the Artists page groups '
      'by, survives a restart and is replaced by a new file', () async {
    final pictures = store();
    final first = await pictures.setCustom('Nova  Lane', source.path);
    expect(File(first).readAsBytesSync(), [1, 2, 3]);
    expect(await pictures.customPath('nova lane'), first);
    expect(await pictures.customPath('Nova Lanes'), isNull);

    // Another start reads the same index.
    expect(await store().customPath('NOVA LANE'), first);

    await source.writeAsBytes([4, 5]);
    final second = await pictures.setCustom('Nova Lane', source.path);
    expect(second, isNot(first), reason: 'a new name, so no cache serves it');
    expect(File(first).existsSync(), isFalse);
    expect(File(second).readAsBytesSync(), [4, 5]);
    expect(await pictures.customPath('Nova Lane'), second);
  });

  test('removing a chosen picture deletes its file and keeps what was '
      'found by name', () async {
    final pictures = store();
    await pictures.saveLookup('Nova Lane', 'https://img.example.test/n.jpg');
    final path = await pictures.setCustom('Nova Lane', source.path);
    await pictures.removeCustom('Nova Lane');
    expect(File(path).existsSync(), isFalse);
    expect(await pictures.customPath('Nova Lane'), isNull);
    expect(
      (await pictures.read('Nova Lane'))?.found,
      'https://img.example.test/n.jpg',
    );
    // Removing again, or for an artist never seen, changes nothing.
    await pictures.removeCustom('Nova Lane');
    await pictures.removeCustom('Someone Else');
    expect(await pictures.read('Someone Else'), isNull);
  });

  test('an image that cannot be read leaves the artist as it was', () async {
    final pictures = store(readable: false);
    await expectLater(
      pictures.setCustom('Nova Lane', source.path),
      throwsStateError,
    );
    expect(await pictures.customPath('Nova Lane'), isNull);
    expect(await pictures.read('Nova Lane'), isNull);
  });

  test('a name without a result is asked again only after the interval, '
      'and a found picture never', () async {
    final pictures = store();
    final asked = DateTime(2026, 1, 1);
    expect(const ArtistPictureRecord().lookupDue(asked), isTrue);

    await pictures.saveLookup('Nova Lane', null, now: asked);
    final missed = (await pictures.read('Nova Lane'))!;
    expect(missed.found, isNull);
    expect(missed.lookupDue(asked.add(const Duration(days: 29))), isFalse);
    expect(missed.lookupDue(asked.add(artistPictureLookupInterval)), isTrue);

    await pictures.saveLookup(
      'Nova Lane',
      'https://img.example.test/n.jpg',
      now: asked,
    );
    final found = (await store().read('Nova Lane'))!;
    expect(found.found, 'https://img.example.test/n.jpg');
    expect(found.lookupDue(asked.add(const Duration(days: 400))), isFalse);
    // A later miss keeps the picture already found.
    await pictures.saveLookup('Nova Lane', null, now: asked);
    expect(
      (await pictures.read('Nova Lane'))?.found,
      'https://img.example.test/n.jpg',
    );
  });

  test(
    'a link behind a redirect to the hash of nothing is a stand-in',
    () async {
      const nothing = 'd41d8cd98f00b204e9800998ecf8427e';
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final methods = <String>{};
      server.listen((request) {
        methods.add(request.method);
        final response = request.response;
        switch (request.uri.path) {
          case '/artist/5f3a/large.jpg':
            response
              ..statusCode = HttpStatus.found
              ..headers.set('location', '/artist/$nothing/large.jpg');
          case '/artist/77aa/large.jpg':
            response
              ..statusCode = HttpStatus.found
              ..headers.set('location', '/artist/77aa/other.jpg');
          case '/artist/gone.jpg':
            response.statusCode = HttpStatus.notFound;
        }
        response.close();
      });
      final base = 'http://127.0.0.1:${server.port}/artist';
      expect(await isStandInPicture('$base/5f3a/large.jpg'), isTrue);
      expect(await isStandInPicture('$base/77aa/large.jpg'), isFalse);
      expect(await isStandInPicture('$base/gone.jpg'), isNull);
      expect(methods, {'HEAD'}, reason: 'the image itself is not loaded');
      expect(
        await isStandInPicture('https://x.test/$nothing/1.jpg'),
        isTrue,
        reason: 'known without asking',
      );
    },
  );

  group('finding a picture by name', () {
    const one = (id: 'provider-a', filter: 'artist');
    const two = (id: 'provider-b', filter: null);
    const three = (id: 'provider-c', filter: null);

    test('only a result with exactly the same name counts', () async {
      final finder = ArtistPictureFinder(
        sources: const [one],
        search: (source, query) async => [
          {'name': 'Nova Lane Tribute', 'images': 'https://x.test/t.jpg'},
          {
            'name': 'Nova Lane',
            'item_type': 'album',
            'images': 'https://x.test/album.jpg',
          },
          {'name': 'NOVA  lane', 'item_type': 'artist', 'images': ''},
          {'name': 'nova lane', 'cover_url': 'https://x.test/right.jpg'},
        ],
      );
      expect(await finder.find('Nova Lane'), 'https://x.test/right.jpg');
      expect(await finder.find('Nova'), isNull);
      expect(await finder.find('  '), isNull);
    });

    test('a source with only a stand-in has no picture', () async {
      final finder = ArtistPictureFinder(
        sources: const [one, two],
        search: (source, query) async => [
          {'name': query, 'images': 'https://x.test/${source.id}.jpg'},
        ],
        isStandIn: (url) async => url.contains('provider-a'),
      );
      expect(await finder.find('Nova Lane'), 'https://x.test/provider-b.jpg');
    });

    test(
      'the next source is asked when one has no picture, two at most',
      () async {
        final asked = <String>[];
        final finder = ArtistPictureFinder(
          sources: const [one, two, three],
          search: (source, query) async {
            asked.add('${source.id}:${source.filter}:$query');
            return [
              if (source.id == 'provider-b')
                {'name': 'Nova Lane', 'images': 'https://x.test/b.jpg'},
            ];
          },
        );
        expect(await finder.find('Nova Lane'), 'https://x.test/b.jpg');
        expect(asked, [
          'provider-a:artist:Nova Lane',
          'provider-b:null:Nova Lane',
        ]);
        asked.clear();
        expect(await finder.find('Unknown Act'), isNull);
        expect(asked, hasLength(2), reason: 'the third source is never asked');
      },
    );

    test(
      'a failure of every asked source is thrown, one failure is not',
      () async {
        Future<List<Map<String, dynamic>>> failing(
          ArtistPictureSource source,
          String query,
        ) async {
          if (source.id != 'provider-b') throw const SocketException('down');
          return const [];
        }

        await expectLater(
          ArtistPictureFinder(
            sources: const [one, three],
            search: failing,
          ).find('Nova Lane'),
          throwsA(isA<SocketException>()),
        );
        expect(
          await ArtistPictureFinder(
            sources: const [one, two],
            search: failing,
          ).find('Nova Lane'),
          isNull,
        );
      },
    );
  });
}
