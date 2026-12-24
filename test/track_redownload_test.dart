import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/controllers/track_redownload.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/missing_song_files_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/local_track_redownload_service.dart';

const _provider = Extension(
  id: 'example.provider',
  name: 'example.provider',
  displayName: 'Example Provider',
  version: '1.0.0',
  description: 'Example provider',
  enabled: true,
  status: 'loaded',
  hasDownloadProvider: true,
  hasMetadataProvider: true,
);

const _extensions = ExtensionState(
  isInitialized: true,
  extensions: [_provider],
);

final _item = LocalLibraryItem(
  id: 'local-song',
  trackName: 'Song',
  artistName: 'Artist',
  albumName: 'Album',
  filePath: '/music/Artist/Album/01 Song.flac',
  scannedAt: DateTime(2026),
  isrc: 'USAAA2600001',
  duration: 240,
  format: 'flac',
);

Map<String, dynamic> _result(
  String id,
  String name,
  String artist, {
  String? isrc,
}) => {
  'id': id,
  'name': name,
  'artists': artist,
  'album_name': 'Album',
  'duration_ms': 240000,
  'isrc': ?isrc,
};

DownloadItem _queued(Track track, DownloadStatus status) => DownloadItem(
  id: 'queued-${track.id}',
  track: track,
  service: 'example.provider',
  status: status,
  createdAt: DateTime(2026),
);

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(askQualityBeforeDownload: false);
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => _extensions;
}

class _Queue extends DownloadQueueNotifier {
  final added = <(String, String, bool)>[];

  @override
  DownloadQueueState build() => const DownloadQueueState();

  @override
  String addToQueue(
    Track track,
    String service, {
    String? qualityOverride,
    String? playlistName,
    int? playlistPosition,
    bool keepBoth = false,
  }) {
    added.add((track.id, service, keepBoth));
    return 'item-${track.id}';
  }

  final replaced = <(String, String)>[];

  @override
  void addIndividualTracksToQueue(
    List<Track> tracks,
    String service, {
    String? qualityOverride,
    List<String> replacesMissingFiles = const [],
  }) {
    for (final (index, track) in tracks.indexed) {
      replaced.add((track.id, replacesMissingFiles[index]));
    }
  }
}

class _RemovedHistory extends DownloadHistoryNotifier {
  final removed = <String>[];

  @override
  DownloadHistoryState build() => DownloadHistoryState();

  @override
  Future<void> removePhysicalFiles(Iterable<String> filePaths) async =>
      removed.addAll(filePaths);
}

class _RemovedLibrary extends LocalLibraryNotifier {
  final removed = <String>[];

  @override
  LocalLibraryState build() => LocalLibraryState();

  @override
  Future<void> removePhysicalFiles(Iterable<String> filePaths) async =>
      removed.addAll(filePaths);
}

/// The real queue, paused so nothing downloads.
class _PausedQueue extends DownloadQueueNotifier {
  @override
  DownloadQueueState build() {
    super.build();
    return const DownloadQueueState(isPaused: true);
  }
}

class _VariantSettings extends SettingsNotifier {
  _VariantSettings(this.allowVariants);

  final bool allowVariants;

  @override
  AppSettings build() => AppSettings(
    downloadDirectory: '/fixture/output',
    allowQualityVariants: allowVariants,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  var results = <Map<String, dynamic>>[];
  var searches = 0;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    searches = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'searchTracksWithMetadataProviders') return null;
      searches++;
      expect((call.arguments as Map)['include_extensions'], isTrue);
      return results;
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  group('planRedownload', () {
    test('a confident match is planned with the default service', () async {
      results = [
        _result('catalog:2', 'Song (Live)', 'Artist'),
        _result('catalog:1', 'Song', 'Artist', isrc: 'USAAA2600001'),
      ];
      final plan = await LocalTrackRedownloadService.planRedownload(
        _item,
        settings: const AppSettings(),
        extensionState: _extensions,
      );
      expect(plan.status, TrackRedownloadStatus.matched);
      expect(plan.match?.id, 'catalog:1');
      expect(plan.service, 'example.provider');
    });

    test('no confident match plans nothing', () async {
      results = [_result('catalog:3', 'Other Tune', 'Someone Else')];
      final plan = await LocalTrackRedownloadService.planRedownload(
        _item,
        settings: const AppSettings(),
        extensionState: _extensions,
      );
      expect(plan.status, TrackRedownloadStatus.noMatch);
      expect(plan.match, isNull);
    });

    test('no download service skips the search', () async {
      final plan = await LocalTrackRedownloadService.planRedownload(
        _item,
        settings: const AppSettings(),
        extensionState: const ExtensionState(isInitialized: true),
      );
      expect(plan.status, TrackRedownloadStatus.noService);
      expect(searches, 0);
    });

    test('a match already waiting in the queue is not planned again', () async {
      results = [_result('catalog:1', 'Song', 'Artist', isrc: 'USAAA2600001')];
      final waiting = Track(
        id: 'catalog:1',
        name: 'Different title',
        artistName: 'Different artist',
        albumName: 'Album',
        duration: 240,
      );
      final plan = await LocalTrackRedownloadService.planRedownload(
        LocalLibraryItem(
          id: 'untagged',
          trackName: 'Song',
          artistName: 'Artist',
          albumName: 'Album',
          filePath: '/music/song.mp3',
          scannedAt: DateTime(2026),
          isrc: 'USAAA2600001',
        ),
        settings: const AppSettings(),
        extensionState: _extensions,
        queue: [_queued(waiting, DownloadStatus.downloading)],
      );
      expect(plan.status, TrackRedownloadStatus.alreadyQueued);
    });
  });

  test('isQueued counts only unfinished downloads of the same song', () {
    final same = Track(
      id: 'catalog:9',
      name: 'Song',
      artistName: 'Artist',
      albumName: 'Album',
      duration: 240,
    );
    final other = Track(
      id: 'catalog:8',
      name: 'Another Song',
      artistName: 'Artist',
      albumName: 'Album',
      duration: 200,
    );
    bool queued(List<DownloadItem> queue, {String? sourceTrackId}) =>
        LocalTrackRedownloadService.isQueued(
          _item,
          queue,
          sourceTrackId: sourceTrackId,
        );
    expect(queued([_queued(same, DownloadStatus.queued)]), isTrue);
    expect(queued([_queued(same, DownloadStatus.finalizing)]), isTrue);
    expect(queued([_queued(same, DownloadStatus.completed)]), isFalse);
    expect(queued([_queued(same, DownloadStatus.failed)]), isFalse);
    expect(queued([_queued(other, DownloadStatus.queued)]), isFalse);
    expect(
      queued([
        _queued(other, DownloadStatus.queued),
      ], sourceTrackId: 'catalog:8'),
      isTrue,
    );
  });

  group('redownloadTrack', () {
    Future<_Queue> run(WidgetTester tester) async {
      final queue = _Queue();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            extensionProvider.overrideWith(_Extensions.new),
            downloadQueueProvider.overrideWith(() => queue),
            missingSongFileCheckProvider.overrideWithValue(
              (paths) async => const {},
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () => redownloadTrack(context, ref, _item),
                  child: const Text('Start'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(find.textContaining('The current file is kept.'), findsOneWidget);
      await tester.tap(find.text('Re-download').last);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      return queue;
    }

    testWidgets('queues a confident match with the default service', (
      tester,
    ) async {
      results = [_result('catalog:1', 'Song', 'Artist', isrc: 'USAAA2600001')];
      final queue = await run(tester);
      // Keeps both files, whatever the quality variants setting says.
      expect(queue.added, [('catalog:1', 'example.provider', true)]);
      expect(find.text('Added "Song" to queue'), findsOneWidget);
    });

    testWidgets('queues nothing without a confident match', (tester) async {
      results = [_result('catalog:3', 'Other Tune', 'Someone Else')];
      final queue = await run(tester);
      expect(queue.added, isEmpty);
      expect(
        find.text('No reliable online match found for this song'),
        findsOneWidget,
      );
    });
  });

  group('songs whose file is gone', () {
    LocalLibraryItem song(String name, {String? isrc}) => LocalLibraryItem(
      id: name,
      trackName: name,
      artistName: 'Artist',
      albumName: 'Album',
      filePath: '/gone/$name.flac',
      scannedAt: DateTime(2026),
      isrc: isrc,
      duration: 240,
    );

    Future<_Queue> run(
      WidgetTester tester,
      void Function(BuildContext context, WidgetRef ref) start, {
      required String asks,
    }) async {
      final queue = _Queue();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            extensionProvider.overrideWith(_Extensions.new),
            downloadQueueProvider.overrideWith(() => queue),
            missingSongFileCheckProvider.overrideWithValue(
              (paths) async => paths.toSet(),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () => start(context, ref),
                  child: const Text('Start'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(find.textContaining(asks), findsOneWidget);
      await tester.tap(find.text('Download again').last);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      return queue;
    }

    testWidgets('queue the reliable matches and count the others', (
      tester,
    ) async {
      results = [_result('catalog:1', 'Song', 'Artist', isrc: 'USAAA2600001')];
      var queued = 0;
      final queue = await run(
        tester,
        (context, ref) => redownloadMissingSongs(context, [
          song('Unknown'),
          song('Song', isrc: 'USAAA2600001'),
        ], onQueued: () => queued++),
        asks: 'The files of 2 songs are gone.',
      );
      expect(queue.added, isEmpty);
      expect(queue.replaced, [('catalog:1', '/gone/Song.flac')]);
      expect(queued, 1);
      expect(
        find.text(
          'Added 1 track to queue. '
          '1 song without a reliable match stays as it is',
        ),
        findsOneWidget,
      );
    });

    testWidgets('stay when nothing matches', (tester) async {
      results = [_result('catalog:3', 'Other Tune', 'Someone Else')];
      final queue = await run(
        tester,
        (context, ref) => redownloadMissingSongs(context, [song('Song')]),
        asks: 'The file of this song is gone.',
      );
      expect(queue.replaced, isEmpty);
      expect(find.textContaining('The song stays'), findsOneWidget);
    });

    testWidgets('are replaced by Re-download of one song too', (tester) async {
      results = [_result('catalog:1', 'Song', 'Artist', isrc: 'USAAA2600001')];
      final queue = await run(
        tester,
        (context, ref) => redownloadTrack(context, ref, _item),
        asks: 'The file of this song is gone.',
      );
      expect(queue.added, isEmpty);
      expect(queue.replaced, [('catalog:1', _item.filePath)]);
    });

    test('lose their dead entry once the download is done', () async {
      final folder = await Directory.systemTemp.createTemp('redownload_');
      addTearDown(() => folder.delete(recursive: true));
      final gone = '${folder.path}/gone.flac';
      final back = File('${folder.path}/back.flac')..writeAsStringSync('song');
      final history = _RemovedHistory();
      final library = _RemovedLibrary();
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(() => _VariantSettings(true)),
          extensionProvider.overrideWith(_Extensions.new),
          downloadQueueProvider.overrideWith(_PausedQueue.new),
          downloadHistoryProvider.overrideWith(() => history),
          localLibraryProvider.overrideWith(() => library),
        ],
      );
      addTearDown(container.dispose);
      const track = Track(
        id: 'catalog:1',
        name: 'Song',
        artistName: 'Artist',
        albumName: 'Album',
        duration: 240,
      );
      final queue = container.read(downloadQueueProvider.notifier);
      queue.addIndividualTracksToQueue(
        [track, track],
        'example.provider',
        replacesMissingFiles: [gone, back.path],
      );
      final items = container.read(downloadQueueProvider).items;
      expect(items.map((item) => item.preserveQualityVariant), [false, false]);
      expect(
        DownloadItem.fromJson(
          jsonDecode(jsonEncode(items.first)) as Map<String, dynamic>,
        ).replacesMissingFile,
        gone,
      );
      queue.updateItemStatus(items.first.id, DownloadStatus.failed);
      queue.updateItemStatus(items.last.id, DownloadStatus.completed);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      // A failed download, and a file that is back, keep their entry.
      expect(history.removed, isEmpty);
      queue.updateItemStatus(items.first.id, DownloadStatus.completed);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(history.removed, [gone]);
      expect(library.removed, [gone]);
    });
  });

  for (final allowVariants in [false, true]) {
    test(
      'only Re-download forces a kept variant (setting: $allowVariants)',
      () {
        const track = Track(
          id: 'catalog:1',
          name: 'Song',
          artistName: 'Artist',
          albumName: 'Album',
          duration: 240,
        );
        final container = ProviderContainer(
          overrides: [
            settingsProvider.overrideWith(
              () => _VariantSettings(allowVariants),
            ),
            extensionProvider.overrideWith(_Extensions.new),
            downloadQueueProvider.overrideWith(_PausedQueue.new),
          ],
        );
        try {
          final queue = container.read(downloadQueueProvider.notifier);
          queue.addToQueue(track, 'example.provider');
          queue.addToQueue(track, 'example.provider', keepBoth: true);
          final items = container.read(downloadQueueProvider).items;
          expect(items.first.preserveQualityVariant, allowVariants);
          expect(items.last.preserveQualityVariant, isTrue);
        } finally {
          container.dispose();
        }
      },
    );
  }

  group('non-Latin tags', () {
    final song = LocalLibraryItem(
      id: 'non-latin',
      trackName: '星の歌',
      artistName: '山田',
      albumName: '夜の記録',
      filePath: '/music/song.flac',
      scannedAt: DateTime(2026),
      duration: 240,
    );
    Map<String, dynamic> found(String name, String artist) => {
      'id': 'catalog:jp',
      'name': name,
      'artists': artist,
      'album_name': '夜の記録',
      'duration_ms': 240000,
    };

    test('a different song with non-Latin tags does not match', () async {
      results = [found('海の詩', '佐藤')];
      final resolution = await LocalTrackRedownloadService.resolveBestMatch(
        song,
        includeExtensions: true,
      );
      expect(resolution.match, isNull);
    });

    test('the same non-Latin song still matches itself', () async {
      results = [found('星の歌', '山田')];
      final resolution = await LocalTrackRedownloadService.resolveBestMatch(
        song,
        includeExtensions: true,
      );
      expect(resolution.match?.id, 'catalog:jp');
    });
  });
}
