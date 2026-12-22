import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/audiobooks/audiobook_listing.dart';
import 'package:mornye/services/audiobooks/audiobook_models.dart';
import 'package:mornye/services/audiobooks/audiobook_names.dart';
import 'package:mornye/services/audiobooks/audiobook_probe.dart';
import 'package:mornye/services/audiobooks/audiobook_scanner.dart';
import 'package:mornye/services/media_chapters.dart';

const _root = '/books';
const _big = 1024 * 1024;

/// A folder tree held in memory: file paths below [_root] with sizes.
class _FakeListing implements AudiobookListing {
  _FakeListing(this.files);

  final Map<String, ({int size, int modified})> files;
  final copied = <String>[];
  bool empty = false;

  @override
  Future<List<AudiobookEntry>> list(String location) async {
    if (empty) return const [];
    final prefix = location == _root
        ? ''
        : location.substring(_root.length + 1);
    final dirs = <String>{};
    final entries = <AudiobookEntry>[];
    for (final MapEntry(key: path, value: file) in files.entries) {
      if (prefix.isNotEmpty && !path.startsWith('$prefix/')) continue;
      final rest = prefix.isEmpty ? path : path.substring(prefix.length + 1);
      final slash = rest.indexOf('/');
      if (slash >= 0) {
        dirs.add(rest.substring(0, slash));
      } else {
        entries.add(
          AudiobookEntry(
            name: rest,
            location: '$_root/$path',
            size: file.size,
            modified: DateTime.fromMillisecondsSinceEpoch(file.modified),
          ),
        );
      }
    }
    for (final dir in dirs) {
      entries.add(
        AudiobookEntry(
          name: dir,
          location: prefix.isEmpty ? '$_root/$dir' : '$_root/$prefix/$dir',
          isDirectory: true,
        ),
      );
    }
    return entries;
  }

  @override
  Future<bool> copy(String location, File output) async {
    copied.add(location);
    await output.writeAsBytes([1, 2, 3]);
    return true;
  }
}

void main() {
  late Directory covers;
  late List<String> probed;
  late Map<String, AudiobookFileInfo> infos;
  late List<String> extracted;
  late Map<String, List<MediaChapter>> chapterWrites;

  final folder = AudiobookFolder(
    id: 'bookfolder:test',
    kind: AudiobookFolderKind.localPath,
    location: _root,
    name: 'Books',
    addedAt: DateTime(2026),
  );

  setUp(() async {
    covers = await Directory.systemTemp.createTemp('audiobook_covers');
    probed = [];
    infos = {};
    extracted = [];
    chapterWrites = {};
  });

  tearDown(() => covers.delete(recursive: true));

  AudiobookScanner scanner(_FakeListing listing) => AudiobookScanner(
    listingFor: (_) => listing,
    probe: (source) async {
      probed.add(source);
      return infos[source] ??
          const AudiobookFileInfo(duration: Duration(minutes: 10));
    },
    extractCover: (source, output) async {
      extracted.add(source);
      await output.writeAsBytes([9]);
      return true;
    },
    coverDirectory: () async => covers,
    onChapters: (source, signature, chapters) async {
      chapterWrites[source] = chapters;
    },
    now: () => DateTime(2026, 11, 25),
  );

  ({int size, int modified}) file([int size = _big, int modified = 1]) =>
      (size: size, modified: modified);

  test('finds one book per folder in natural order', () async {
    final listing = _FakeListing({
      'Author A/The Book/Chapter 10.mp3': file(),
      'Author A/The Book/Chapter 2.mp3': file(),
      'Author A/The Book/Chapter 1.mp3': file(),
      'Author A/The Book/.hidden.mp3': file(),
      'Author A/The Book/sample.mp3': file(1000),
      'Lone Book.m4b': file(),
      'Other/notes.txt': file(),
    });
    final result = await scanner(listing).scan(folder);

    expect(result.books, hasLength(2));
    final book = result.books.firstWhere((b) => b.title == 'The Book');
    expect(book.parts.map((p) => p.fileName), [
      'Chapter 1.mp3',
      'Chapter 2.mp3',
      'Chapter 10.mp3',
    ]);
    expect(book.parts.map((p) => p.index), [0, 1, 2]);
    expect(book.author, 'Author A');
    expect(book.id, audiobookIdFor('$_root/Author A/The Book'));
    expect(book.duration, const Duration(minutes: 30));

    final lone = result.books.firstWhere((b) => b.title == 'Lone Book');
    expect(lone.parts.single.source, '$_root/Lone Book.m4b');
    expect(lone.author, isEmpty);
  });

  test('a leading track number wins over the rest of the name', () {
    final names = ['10 Intro.mp3', '2 Zebra.mp3', 'Appendix.mp3', '1 End.mp3']
      ..sort(AudiobookNames.compare);
    expect(names, ['1 End.mp3', '2 Zebra.mp3', '10 Intro.mp3', 'Appendix.mp3']);
    expect(AudiobookNames.partTitle('03 - The Storm.mp3'), 'The Storm');
    expect(AudiobookNames.partTitle('07.mp3'), '07');
  });

  test('disc folders merge into the book around them', () async {
    final listing = _FakeListing({
      'Saga/CD 2/01.mp3': file(),
      'Saga/CD 1/02.mp3': file(),
      'Saga/CD 1/01.mp3': file(),
      'Saga/Disc10/01.mp3': file(),
      'Saga/Extras/Bonus/01.mp3': file(),
    });
    final result = await scanner(listing).scan(folder);

    final saga = result.books.firstWhere((b) => b.title == 'Saga');
    expect(saga.parts.map((p) => p.source), [
      '$_root/Saga/CD 1/01.mp3',
      '$_root/Saga/CD 1/02.mp3',
      '$_root/Saga/CD 2/01.mp3',
      '$_root/Saga/Disc10/01.mp3',
    ]);
    // A folder that is not a disc stays a book of its own.
    final bonus = result.books.firstWhere((b) => b.title == 'Bonus');
    expect(bonus.author, 'Extras');
  });

  test('mp4 counts only beside no other audio', () async {
    final listing = _FakeListing({
      'Video Book/part.mp4': file(),
      'Mixed/one.mp3': file(),
      'Mixed/trailer.mp4': file(),
    });
    final result = await scanner(listing).scan(folder);
    expect(
      result.books.firstWhere((b) => b.title == 'Video Book').parts,
      hasLength(1),
    );
    expect(
      result.books.firstWhere((b) => b.title == 'Mixed').parts.single.fileName,
      'one.mp3',
    );
  });

  test('tags of the first file name the book', () async {
    infos['$_root/Folder Name/01.m4b'] = const AudiobookFileInfo(
      tags: {
        'album': 'Tagged Title',
        'album_artist': 'Tagged Author',
        'composer': 'A Narrator',
        'date': '2004-05-01',
        'title': 'Opening',
        'description': 'About the book',
      },
      duration: Duration(hours: 2),
      chapters: [
        MediaChapter(title: 'One', start: Duration.zero),
        MediaChapter(title: 'Two', start: Duration(minutes: 30)),
      ],
      hasEmbeddedCover: true,
    );
    infos['$_root/Folder Name/02.m4b'] = const AudiobookFileInfo(
      tags: {'album': 'Ignored', 'title': 'Second'},
      duration: Duration(hours: 1),
    );
    final listing = _FakeListing({
      'Folder Name/01.m4b': file(),
      'Folder Name/02.m4b': file(),
    });
    final books = <List<Audiobook>>[];
    final result = await scanner(listing).scan(folder, onBooks: books.add);

    final book = result.books.single;
    expect(book.title, 'Tagged Title');
    expect(book.author, 'Tagged Author');
    expect(book.narrator, 'A Narrator');
    expect(book.year, 2004);
    expect(book.description, 'About the book');
    expect(book.parts.map((p) => p.title), ['Opening', 'Second']);
    expect(book.duration, const Duration(hours: 3));
    expect(book.coverPath, '${covers.path}/${book.hash}.jpg');
    expect(extracted, ['$_root/Folder Name/01.m4b']);
    expect(chapterWrites['$_root/Folder Name/01.m4b'], hasLength(2));
    expect(chapterWrites['$_root/Folder Name/02.m4b'], isEmpty);
    // The walk publishes the books before any file is read.
    expect(books.first.single.title, 'Folder Name');
    expect(books.first.single.parts.first.duration, isNull);
  });

  test('a folder image wins over embedded art', () async {
    final listing = _FakeListing({
      'Book/01.mp3': file(),
      'Book/front.png': file(2000),
      'Book/cover.jpg': file(2000),
    });
    final result = await scanner(listing).scan(folder);
    expect(listing.copied, ['$_root/Book/cover.jpg']);
    expect(extracted, isEmpty);
    expect(await File(result.books.single.coverPath!).exists(), isTrue);
  });

  test(
    'a rescan keeps ids, drops gone books and skips unchanged files',
    () async {
      final listing = _FakeListing({
        'Keep/01.mp3': file(),
        'Keep/02.mp3': file(),
        'Gone/01.mp3': file(),
      });
      final scan = scanner(listing);
      final first = await scan.scan(folder);
      expect(probed, hasLength(3));

      listing.files
        ..remove('Gone/01.mp3')
        ..['Keep/02.mp3'] = file(_big, 2)
        ..['Keep/03.mp3'] = file();
      probed.clear();
      final second = await scan.scan(folder, previous: first.books);

      final keepBefore = first.books.firstWhere((b) => b.title == 'Keep');
      final keepAfter = second.books.single;
      expect(keepAfter.id, keepBefore.id);
      expect(keepAfter.addedAt, keepBefore.addedAt);
      expect(keepAfter.parts, hasLength(3));
      expect(second.removed.single.title, 'Gone');
      // 01 is unchanged; 02 changed its modified time; 03 is new.
      expect(probed, ['$_root/Keep/02.mp3', '$_root/Keep/03.mp3']);
    },
  );

  test('an empty listing never drops the books it had', () async {
    final listing = _FakeListing({'Book/01.mp3': file()});
    final scan = scanner(listing);
    final first = await scan.scan(folder);
    listing.empty = true;
    await expectLater(
      scan.scan(folder, previous: first.books),
      throwsA(isA<AudiobookFolderUnavailable>()),
    );
  });

  test('progress reports found, read and total', () async {
    final listing = _FakeListing({
      'A/01.mp3': file(),
      'A/02.mp3': file(),
      'B/01.mp3': file(),
    });
    final scan = scanner(listing);
    final seen = <AudiobookScanProgress>[];
    void record() => seen.add(scan.progress.value);
    scan.progress.addListener(record);
    await scan.scan(folder);
    scan.progress.removeListener(record);

    expect(seen.first.running, isTrue);
    expect(
      seen.any((p) => p.found == 2 && p.total == 3 && p.read == 3),
      isTrue,
    );
    expect(scan.progress.value, AudiobookScanProgress.idle);
  });

  test('a cancelled scan stops', () async {
    final listing = _FakeListing({'A/01.mp3': file()});
    await expectLater(
      scanner(listing).scan(folder, isCancelled: () => true),
      throwsA(isA<AudiobookScanCancelled>()),
    );
  });

  test('a picture added beside a known book becomes its cover', () async {
    final listing = _FakeListing({'Bare/01.mp3': file(), 'Has/01.mp3': file()});
    infos['$_root/Has/01.mp3'] = const AudiobookFileInfo(
      hasEmbeddedCover: true,
    );
    final scan = scanner(listing);
    final first = await scan.scan(folder);
    Audiobook bare(List<Audiobook> books) =>
        books.firstWhere((book) => book.title == 'Bare');
    expect(bare(first.books).coverPath, isNull);

    listing.files
      ..['Bare/cover.jpg'] = file(2000)
      ..['Has/cover.jpg'] = file(2000);
    probed.clear();
    final second = await scan.scan(folder, previous: first.books);
    expect(bare(second.books).coverPath, isNotNull);
    expect(listing.copied, ['$_root/Bare/cover.jpg']);
    expect(probed, isEmpty);
  });

  test('a lone file keeps the dots of its name', () async {
    final listing = _FakeListing({'Dr. Gray and Mr. White.mp3': file()});
    final result = await scanner(listing).scan(folder);
    expect(result.books.single.title, 'Dr. Gray and Mr. White');
  });

  test('a real folder through the dart:io listing', () async {
    final root = await Directory.systemTemp.createTemp('audiobook_root');
    addTearDown(() => root.delete(recursive: true));
    final book = Directory('${root.path}/Writer/Novel');
    await Directory('${book.path}/Disc 1').create(recursive: true);
    await File(
      '${book.path}/Disc 1/02 Two.mp3',
    ).writeAsBytes(List.filled(20000, 1));
    await File(
      '${book.path}/Disc 1/01 One.mp3',
    ).writeAsBytes(List.filled(20000, 1));
    await File('${book.path}/tiny.mp3').writeAsBytes([1, 2]);
    await File('${root.path}/Single.m4b').writeAsBytes(List.filled(20000, 1));
    final local = AudiobookFolder.create(
      kind: AudiobookFolderKind.localPath,
      location: root.path,
    );
    final result = await AudiobookScanner(
      probe: (_) async =>
          const AudiobookFileInfo(duration: Duration(minutes: 1)),
      extractCover: (_, _) async => false,
      coverDirectory: () async => covers,
    ).scan(local);

    expect(result.books.map((b) => b.title).toSet(), {'Novel', 'Single'});
    final novel = result.books.firstWhere((b) => b.title == 'Novel');
    expect(novel.author, 'Writer');
    expect(novel.parts.map((p) => p.title), ['One', 'Two']);
    expect(novel.parts.first.sizeBytes, 20000);
    expect(novel.parts.first.modified, isNotNull);
  });

  test('a folder is named after the end of its path or address', () {
    // Paths may hold a literal percent sign; addresses are encoded.
    AudiobookFolder named(AudiobookFolderKind kind, String location) =>
        AudiobookFolder.create(kind: kind, location: location);
    expect(
      named(AudiobookFolderKind.localPath, '/music/100% Books/').name,
      '100% Books',
    );
    expect(
      named(AudiobookFolderKind.network, 'network://nas/My%20Books').name,
      'My Books',
    );
  });

  test('files and folders keep the percent sign of their name', () async {
    final root = await Directory.systemTemp.createTemp('audiobook_percent');
    addTearDown(() => root.delete(recursive: true));
    final book = await Directory('${root.path}/50% Off').create();
    await File('${book.path}/01 A%20B.mp3').writeAsBytes([1]);
    await File('${root.path}/100% Wool.m4b').writeAsBytes([1]);
    const listing = LocalAudiobookListing();
    final names = [
      for (final entry in await listing.list(root.path)) entry.name,
    ];
    expect(names.toSet(), {'50% Off', '100% Wool.m4b'});
    expect((await listing.list(book.path)).single.name, '01 A%20B.mp3');
  });

  test('a picked tree uri lists through its folder document', () {
    expect(
      DocumentTreeAudiobookListing.folderDocumentUri(
        'content://com.example.storage/tree/primary%3ABooks',
      ),
      'content://com.example.storage/tree/primary%3ABooks/document/primary%3ABooks',
    );
    const child =
        'content://com.example.storage/tree/primary%3ABooks/document/primary%3ABooks%2FNovel';
    expect(DocumentTreeAudiobookListing.folderDocumentUri(child), child);
  });
}
