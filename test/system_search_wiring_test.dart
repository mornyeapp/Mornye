import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/download_queue_provider.dart'
    show DownloadQueueNotifier, DownloadQueueState, downloadQueueProvider;
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/system_search_wiring.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_search.dart';
import 'package:mornye/services/media_library_browser.dart';
import 'package:mornye/services/system_search_index.dart';

import 'support/fixed_settings.dart';

class _Library implements LibraryDatabase {
  final asked = <String>[];

  @override
  Future<String> getSongsStamp({required bool includeLocal}) async => '1';

  @override
  Future<List<Map<String, Object?>>> getSystemSearchSongs({
    required String source,
    String? afterId,
    required int limit,
  }) async {
    asked.add('$source after $afterId');
    final all = [
      for (var i = 0; i < (source == 'local' ? 1 : limit + 1); i++)
        {
          'source': source,
          'id': '$source-${'$i'.padLeft(4, '0')}',
          'track_name': i == 1 ? '' : 'Song $i',
          'artist_name': 'Artist',
          'album_name': i == 2 ? '' : 'Album',
          'duration': 90,
          'cover': source == 'local'
              ? 'network://nas/cover.jpg'
              : 'https://covers.example/$i.jpg',
        },
    ];
    return all
        .where((row) => (row['id']! as String).compareTo(afterId ?? '') > 0)
        .take(limit)
        .toList();
  }

  @override
  Future<QueueLibraryDbPage> getQueueAlbumPageResult(
    QueueLibraryDbQuery request,
  ) async {
    asked.add('albums, local: ${request.includeLocal}');
    return const QueueLibraryDbPage(
      rows: [
        {
          'queue_source': 'local',
          'album_key': 'blue|artist',
          'album_name': 'Blue',
          'artist_name': 'Artist',
          'cover_path': '/covers/blue.jpg',
        },
      ],
      nextCursor: null,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> getQueueArtistPage(
    QueueLibraryDbQuery request,
  ) async => [
    {'artist_key': 'artist', 'artist_name': 'Artist'},
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Settings extends FixedSettingsNotifier {
  _Settings() : super(const AppSettings(localLibraryEnabled: true));

  @override
  Future<void> ensureLoaded() async {}
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();

  void load() =>
      state = state.copyWith(loadedIndexVersion: state.loadedIndexVersion + 1);
}

class _Scan extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState();

  void scanning(bool value) => state = state.copyWith(isScanning: value);
}

class _Queue extends DownloadQueueNotifier {
  @override
  DownloadQueueState build() => const DownloadQueueState();

  void run({required bool processing, bool paused = false}) =>
      state = state.copyWith(isProcessing: processing, isPaused: paused);
}

class _Index extends SystemSearchIndex {
  final did = <String>[];

  @override
  Future<bool> start({required void Function() onReindex}) async => true;

  @override
  Future<void> markChanged() async => did.add('changed');

  @override
  Future<bool> update({
    required String stamp,
    required Stream<List<SystemSearchEntry>> Function() read,
  }) async {
    did.add('update');
    return true;
  }
}

class _Host extends ConsumerStatefulWidget {
  const _Host(this.index);
  final SystemSearchIndex index;

  @override
  ConsumerState<_Host> createState() => _HostState();
}

class _HostState extends ConsumerState<_Host> {
  late final sync = SystemSearchSync(
    ref,
    strings: () => lookupAppLocalizations(const Locale('en')),
    index: widget.index,
    library: _Library(),
    covers: _Covers(),
    supportPath: () async => '/app',
    settle: const Duration(seconds: 5),
  );

  @override
  void initState() {
    super.initState();
    sync;
  }

  @override
  void dispose() {
    sync.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

class _Covers implements CoverStore {
  @override
  Future<void> warmUp() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('reads the Library once for a run of downloads', (tester) async {
    final index = _Index();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          downloadHistoryProvider.overrideWith(_History.new),
          downloadQueueProvider.overrideWith(_Queue.new),
          localLibraryProvider.overrideWith(_Scan.new),
          libraryCollectionsProvider.overrideWithBuild(
            (_, _) => LibraryCollectionsState(isLoaded: true),
          ),
        ],
        child: _Host(index),
      ),
    );
    final scope = ProviderScope.containerOf(tester.element(find.byType(_Host)));
    final history = scope.read(downloadHistoryProvider.notifier) as _History;
    final queue = scope.read(downloadQueueProvider.notifier) as _Queue;
    int reads() => index.did.where((step) => step == 'update').length;

    await tester.pump(const Duration(seconds: 15));
    history.load();
    await tester.pump(const Duration(seconds: 6));
    expect(reads(), 1);

    queue.run(processing: true);
    for (var song = 0; song < 5; song++) {
      history.load();
      await tester.pump(const Duration(seconds: 30));
    }
    expect(reads(), 1);
    // A paused run may stay so for hours.
    queue.run(processing: true, paused: true);
    await tester.pump(const Duration(seconds: 6));
    expect(reads(), 2);

    queue.run(processing: true);
    history.load();
    await tester.pump(const Duration(seconds: 30));
    queue.run(processing: false);
    await tester.pump(const Duration(seconds: 6));
    expect(reads(), 3);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('waits for the start and for a scan, and notes real changes', (
    tester,
  ) async {
    final index = _Index();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          downloadHistoryProvider.overrideWith(_History.new),
          downloadQueueProvider.overrideWith(_Queue.new),
          localLibraryProvider.overrideWith(_Scan.new),
          libraryCollectionsProvider.overrideWithBuild(
            (_, _) => LibraryCollectionsState(isLoaded: true),
          ),
        ],
        child: _Host(index),
      ),
    );
    final scope = ProviderScope.containerOf(tester.element(find.byType(_Host)));
    final history = scope.read(downloadHistoryProvider.notifier) as _History;
    final scan = scope.read(localLibraryProvider.notifier) as _Scan;

    await tester.pump(const Duration(seconds: 14));
    expect(index.did, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    // The first load at startup is not a change.
    history.load();
    await tester.pump(const Duration(seconds: 6));
    expect(index.did, ['update']);

    index.did.clear();
    history.load();
    scan.scanning(true);
    await tester.pump(const Duration(seconds: 20));
    expect(index.did, ['changed']);
    scan.scanning(false);
    await tester.pump(const Duration(seconds: 6));
    expect(index.did, ['changed', 'update']);

    history.load();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
    expect(index.did, ['changed', 'update', 'changed']);
  });

  Future<List<SystemSearchEntry>> read(_Library library, {bool local = true}) =>
      readSystemSearchEntries(
        library: library,
        playlists: const [(id: 'p1', name: 'Morning', cover: null)],
        includeLocal: local,
        strings: lookupAppLocalizations(const Locale('en')),
        coverFile: (cover) =>
            cover == 'network://nas/cover.jpg' ? '/stored.jpg' : cover,
      ).expand((page) => page).toList();

  test('every page of songs, then albums, artists and playlists', () async {
    final library = _Library();
    final entries = await read(library);
    expect(library.asked, [
      'downloaded after null',
      'downloaded after downloaded-0249',
      'local after null',
      'albums, local: true',
    ]);
    // Without the song that has no title.
    expect(entries.where((entry) => entry.song), hasLength(251));
    expect(entries.first.subtitle, 'Artist · Album');
    expect(entries.first.cover, 'https://covers.example/0.jpg');
    expect(entries[1].subtitle, 'Artist');

    final rest = entries.skip(250).toList();
    expect(rest.first.cover, '/stored.jpg');
    expect(
      [for (final entry in rest) (entry.title, entry.subtitle)],
      [
        ('Song 0', 'Artist · Album'),
        ('Blue', 'Album · Artist'),
        ('Artist', 'Artist'),
        ('Morning', 'Playlist'),
      ],
    );
    final album = MediaLibraryBrowser.parseSearchId(rest[1].id)!;
    expect(
      (album.kind, album.id, album.title, album.artist, album.source),
      (LibrarySearchKind.albums, 'blue|artist', 'Blue', 'Artist', 'local'),
    );
    expect(MediaLibraryBrowser.parseSearchId(rest[3].id)!.id, 'p1');
  });

  test('scanned songs stay out while the Library folders are off', () async {
    final library = _Library();
    await read(library, local: false);
    expect(library.asked.where((ask) => ask.startsWith('local')), isEmpty);
    expect(library.asked.last, 'albums, local: false');
  });
}
