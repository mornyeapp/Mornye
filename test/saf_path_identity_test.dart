import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/utils/path_match_keys.dart';

String _document(String authority, String id, {String? tree}) => Uri(
  scheme: 'content',
  host: authority,
  pathSegments: [
    if (tree != null) ...['tree', tree],
    'document',
    id,
  ],
).toString();

void main() {
  const provider = 'org.example.documents';
  const documentId = 'account:Music/Album/01 Song.flac';
  final parent = _document(provider, documentId, tree: 'account:Music');
  final album = _document(provider, documentId, tree: 'account:Music/Album');
  final direct = _document(provider, documentId);

  test('one provider document matches through different selected trees', () {
    expect(
      buildPhysicalPathMatchKeys(parent),
      contains('saf-document:b3JnLmV4YW1wbGUuZG9jdW1lbnRz:$documentId'),
    );
    expect(physicalFilePathsMatch(parent, album), isTrue);
    expect(physicalFilePathsMatch(parent, direct), isTrue);
    expect(physicalFilePathsMatch(album, direct), isTrue);
    expect(
      androidFileKey(album),
      'android-file:saf-document:b3JnLmV4YW1wbGUuZG9jdW1lbnRz:$documentId',
    );
  });

  test(
    'the exact file key spans primary and card aliases without mixing them',
    () {
      const external = 'com.android.externalstorage.documents';
      const name = 'Music/Album/777.mp3';
      const primary = 'android-file:/storage/emulated/0/$name';
      const card = 'android-file:/storage/ABCD-1234/$name';
      for (final (path, expected) in [
        (_document(external, 'primary:$name', tree: 'primary:Music'), primary),
        ('file:///storage/self/primary/Music/Album/%3777.mp3', primary),
        ('/storage/emulated/0/$name', primary),
        ('/mnt/sdcard/$name', primary),
        ('EXISTS: /sdcard/$name', primary),
        (_document(external, 'ABCD-1234:$name'), card),
        ('/storage/abcd-1234/$name', card),
      ]) {
        expect(androidFileKey(path), expected);
        expect(
          buildPathMatchKeys(
            path,
          ).where((key) => key.startsWith('android-file:')),
          [expected],
        );
      }
    },
  );

  test('physical matching keeps names literal in the same tree', () {
    const external = 'com.android.externalstorage.documents';
    for (final (a, b) in [
      ('Music/A%20B.mp3', 'Music/A B.mp3'),
      ('Music/777.mp3', 'Music/777.MP3'),
      ('Music/a%2Fb.mp3', 'Music/a/b.mp3'),
    ]) {
      final document = _document(external, 'primary:$a', tree: 'primary:Music');
      expect(physicalFilePathsMatch(document, '/sdcard/$a'), isTrue);
      expect(physicalFilePathsMatch(document, '/sdcard/$b'), isFalse);
      expect(
        physicalFilePathsMatch(
          document,
          _document(external, 'primary:$b', tree: 'primary:Music'),
        ),
        isFalse,
      );
    }
    expect(physicalFilePathsMatch('$album#track1', '$album#track2'), isFalse);
    expect(physicalFilePathsMatch(album, '$album#track1'), isFalse);
  });

  test('a broken or unrelated URI cannot stop index repair', () {
    for (final path in [
      'content://$provider/document/%FF',
      'content://$provider/tree/only',
      'file:///sdcard/%FF.mp3',
      'file:///storage/emulated/0/Music%2F777.mp3',
      'file://localhost/sdcard/777.mp3',
      'network://server/Music/777.mp3',
      '/storage/emulated/01/Music/777.mp3',
    ]) {
      expect(androidFileKey(path), isNull, reason: path);
    }
  });

  test('document identities preserve literal percent signs and Unicode', () {
    const id = 'account:Music/夜/100%20 Real.flac';
    expect(
      physicalFilePathsMatch(
        _document(provider, id, tree: 'account:Music'),
        _document(provider, id, tree: 'account:Music/夜'),
      ),
      isTrue,
    );
    expect(
      physicalFilePathsMatch(
        _document(provider, id, tree: 'account:Music'),
        _document(provider, 'account:Music/夜/100 Real.flac'),
      ),
      isFalse,
    );
  });

  test('different providers, accounts and documents remain distinct', () {
    for (final other in [
      _document('org.other.documents', documentId, tree: 'account:Music'),
      _document(
        provider,
        'other:Music/Album/01 Song.flac',
        tree: 'other:Music',
      ),
      _document(
        provider,
        'account:Music/Other/01 Song.flac',
        tree: 'account:Music',
      ),
      _document(
        provider,
        'account:Music/Album/01 Song.opus',
        tree: 'account:Music',
      ),
    ]) {
      expect(physicalFilePathsMatch(parent, other), isFalse);
    }
  });

  test('opaque document IDs keep their case across tree aliases', () {
    expect(
      physicalFilePathsMatch(
        _document(provider, 'Opaque-A', tree: 'parent'),
        _document(provider, 'opaque-a', tree: 'child'),
      ),
      isFalse,
    );
  });

  test('arbitrary content paths do not gain a document identity', () {
    expect(
      physicalFilePathsMatch(
        'content://$provider/album/one/document/42',
        'content://$provider/album/two/document/42',
      ),
      isFalse,
    );
  });

  test('download history recognizes a redownload through another tree', () {
    DownloadHistoryItem item(String id, String path, String albumName) =>
        DownloadHistoryItem(
          id: id,
          trackName: 'Song',
          artistName: 'Artist',
          albumName: albumName,
          filePath: path,
          service: 'test-provider',
          downloadedAt: DateTime.utc(2026, 10, 3),
        );

    final previous = item('old-id', parent, 'Album');
    final incoming = item('new-id', album, 'Unknown Album');
    final history = DownloadHistoryState(items: [previous]);
    expect(history.getById(incoming.id), isNull);
    expect(history.getByFilePath(incoming.filePath), same(previous));
  });
}
