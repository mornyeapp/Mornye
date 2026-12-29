import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/widgets/track_detail_actions.dart';

import 'support/fixed_settings.dart';

const _isrcTrack = Track(
  id: 'catalog-isrc',
  name: 'Catalog title',
  artistName: 'Artist',
  albumName: 'Album',
  duration: 180,
  isrc: 'USEXA2600001',
);
const _nameTrack = Track(
  id: 'catalog-name',
  name: 'Stored song',
  artistName: 'Artist',
  albumName: 'Album',
  duration: 180,
);
const _missingTrack = Track(
  id: 'catalog-missing',
  name: 'Missing song',
  artistName: 'Artist',
  albumName: 'Album',
  duration: 180,
);

class _Database extends Fake implements LibraryDatabase {
  final requests = <List<LocalLibraryBatchLookupRequest>>[];
  Completer<void>? ready;

  @override
  Future<List<Map<String, dynamic>?>> findExistingBatch(
    List<LocalLibraryBatchLookupRequest> tracks,
  ) async {
    requests.add(tracks);
    if (ready != null) await ready!.future;
    return [
      for (final track in tracks)
        if (track.isrc == _isrcTrack.isrc || track.trackName == _nameTrack.name)
          {
            'id': 'local-${track.trackName}',
            'trackName': 'Stored song',
            'artistName': 'Artist',
            'albumName': 'Album',
            'filePath': 'D:/Music Archive/song.flac',
            'scannedAt': '2026-11-01T00:00:00.000',
          }
        else
          null,
    ];
  }
}

class _Library extends LocalLibraryNotifier {
  _Library(LibraryDatabase database) : super(database: database);

  @override
  LocalLibraryState build() => LocalLibraryState(isLoading: true);
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => ExtensionState(
    extensions: [
      for (final id in ['example-other', 'example-provider'])
        Extension.fromJson({
          'id': id,
          'enabled': true,
          'has_download_provider': true,
        }),
    ],
    providerPriority: const ['example-provider', 'example-other'],
  );
}

class _Queue extends DownloadQueueNotifier {
  _Queue([this.items = const []]);

  final List<DownloadItem> items;
  final added = <Track>[];
  final services = <String>[];
  final playlists = <String?>[];

  @override
  DownloadQueueState build() =>
      const DownloadQueueState().copyWith(items: items);

  @override
  void addMultipleToQueue(
    List<Track> tracks,
    String service, {
    String? qualityOverride,
    String? playlistName,
    List<int?>? playlistPositions,
  }) {
    added.addAll(tracks);
    services.add(service);
    playlists.add(playlistName);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'flat folder collisions keep both editions on disk and in an Android document tree',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'album-edition-filenames-',
      );
      addTearDown(() => root.delete(recursive: true));
      await File('${root.path}/Song.flac').writeAsBytes([1]);
      const channel = MethodChannel('com.zarz.mornye/backend');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => switch (call.method) {
          'buildFilename' || 'sanitizeFilename' => 'Song',
          'inspectSafFiles' => {
            'results': [
              {
                'status': 'found',
                'relative_dir': '',
                'file_name': 'Song.flac',
                'uri': 'content://example/document/song',
              },
            ],
          },
          'readAudioMetadata' => {'albumName': 'Album'},
          _ => null,
        },
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final container = ProviderContainer(
        overrides: [downloadQueueProvider.overrideWith(() => _Queue())],
      );
      addTearDown(container.dispose);
      final notifier = container.read(downloadQueueProvider.notifier);
      for (final saf in [false, true]) {
        for (final album in ['Album', 'Album (Deluxe)']) {
          final track = _isrcTrack.copyWith(albumName: album);
          final item = DownloadItem(
            id: 'test',
            track: track,
            service: 'example-provider',
            createdAt: DateTime(2026),
          );
          expect(
            await notifier.filenameFormatForItem(
              item,
              '{title}',
              track: track,
              settings: const AppSettings(),
              quality: 'LOSSLESS',
              outputDir: saf ? '' : root.path,
              outputExt: '.flac',
              saf: saf,
            ),
            album == 'Album' ? '{title}' : '{album} - {title}',
          );
        }
      }
    },
  );
  testWidgets('bulk download replaces a missing default using priority', (
    tester,
  ) async {
    final queue = _Queue();
    await _pump(
      tester,
      database: _Database(),
      queue: queue,
      settings: const AppSettings(
        defaultService: 'example-gone',
        askQualityBeforeDownload: false,
      ),
    );
    await tester.tap(find.text('Download All'));
    await tester.pumpAndSettle();
    expect(queue.services, ['example-provider']);
  });

  for (final showIndicator in [false, true]) {
    testWidgets(
      'bulk download checks persisted local files with indicator=$showIndicator',
      (tester) async {
        final database = _Database()..ready = Completer<void>();
        final queue = _Queue();
        await _pump(
          tester,
          database: database,
          queue: queue,
          settings: AppSettings(
            defaultService: 'example-provider',
            askQualityBeforeDownload: false,
            localLibraryEnabled: true,
            localLibraryShowDuplicates: showIndicator,
          ),
        );
        await tester.tap(find.text('Download All'));
        await tester.pump();
        expect(database.requests, hasLength(1));
        expect(queue.added, isEmpty, reason: 'Wait for the persisted lookup');
        database.ready!.complete();
        await tester.pumpAndSettle();
        expect(queue.added, [_missingTrack]);
        expect(queue.playlists, ['Example playlist']);
        expect(
          database.requests.single.map((r) => r.isrc).first,
          _isrcTrack.isrc,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('all-local batch skips queueing with empty download history', (
    tester,
  ) async {
    final queue = _Queue();
    await _pump(
      tester,
      database: _Database(),
      queue: queue,
      tracks: const [_isrcTrack, _nameTrack],
    );
    await tester.tap(find.text('Download All'));
    await tester.pumpAndSettle();
    expect(queue.added, isEmpty);
    expect(
      find.text('All 2 songs are already downloaded or queued'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'local library and download history both exclude existing tracks',
    (tester) async {
      final queue = _Queue();
      await _pump(
        tester,
        database: _Database(),
        queue: queue,
        historyHasMissing: true,
      );
      await tester.tap(find.text('Download All'));
      await tester.pumpAndSettle();
      expect(queue.added, isEmpty);
      expect(
        find.text('All 3 songs are already downloaded or queued'),
        findsOneWidget,
      );
    },
  );

  group('songs in the download queue', () {
    DownloadItem entry(Track track, DownloadStatus status) => DownloadItem(
      id: '${track.id}-entry',
      track: track,
      service: 'example-provider',
      status: status,
      createdAt: DateTime(2026, 11, 5),
    );
    const settings = AppSettings(
      defaultService: 'example-provider',
      askQualityBeforeDownload: false,
    );

    testWidgets(
      'an album can queue a second edition while the first is downloading',
      (tester) async {
        final other = _missingTrack.copyWith(albumName: 'Album (Deluxe)');
        final queue = _Queue([
          entry(_missingTrack, DownloadStatus.downloading),
        ]);
        await _pump(
          tester,
          database: _Database(),
          queue: queue,
          settings: settings,
          tracks: [other],
          matchAlbum: true,
        );
        await tester.tap(find.text('Download All'));
        await tester.pumpAndSettle();
        expect(queue.added, [other]);
      },
    );

    test(
      'parallel editions reserve distinct names before either file exists',
      () async {
        final first = entry(_missingTrack, DownloadStatus.downloading);
        final other = _missingTrack.copyWith(albumName: 'Album (Deluxe)');
        final next = entry(other, DownloadStatus.queued).copyWith(id: 'new');
        final container = ProviderContainer(
          overrides: [
            downloadQueueProvider.overrideWith(() => _Queue([first, next])),
          ],
        );
        addTearDown(container.dispose);
        final queue = container.read(downloadQueueProvider.notifier);
        expect(
          await queue.filenameFormatForItem(
            next,
            '{title}',
            track: other,
            settings: settings,
            quality: 'LOSSLESS',
            outputDir: '/music',
            outputExt: '.flac',
            saf: false,
          ),
          '{album} - {title}',
        );
      },
    );

    for (final status in [
      DownloadStatus.queued,
      DownloadStatus.downloading,
      DownloadStatus.finalizing,
    ]) {
      testWidgets('are not added twice while ${status.name}', (tester) async {
        final queue = _Queue([entry(_missingTrack, status)]);
        await _pump(
          tester,
          database: _Database(),
          queue: queue,
          settings: settings,
          tracks: const [_missingTrack],
        );
        await tester.tap(find.text('Download All'));
        await tester.pumpAndSettle();
        expect(queue.added, isEmpty);
        expect(
          find.text('This song is already downloaded or queued'),
          findsOneWidget,
        );
      });
    }

    testWidgets('match by ISRC across catalogs', (tester) async {
      final queue = _Queue([
        entry(
          const Track(
            id: 'other-catalog',
            name: 'Catalog title',
            artistName: 'Artist',
            albumName: 'Album',
            duration: 180,
            isrc: 'usexa2600001',
          ),
          DownloadStatus.queued,
        ),
      ]);
      await _pump(
        tester,
        database: _Database(),
        queue: queue,
        settings: settings,
        tracks: const [_isrcTrack, _missingTrack],
      );
      await tester.tap(find.text('Download All'));
      await tester.pumpAndSettle();
      expect(queue.added, [_missingTrack]);
    });

    testWidgets('can be added again once they failed', (tester) async {
      final queue = _Queue([entry(_missingTrack, DownloadStatus.failed)]);
      await _pump(
        tester,
        database: _Database(),
        queue: queue,
        settings: settings,
        tracks: const [_missingTrack],
      );
      await tester.tap(find.text('Download All'));
      await tester.pumpAndSettle();
      expect(queue.added, [_missingTrack]);
    });
  });

  testWidgets('local exclusion still works if the history lookup fails', (
    tester,
  ) async {
    final queue = _Queue();
    await _pump(tester, database: _Database(), queue: queue, failHistory: true);
    await tester.tap(find.text('Download All'));
    await tester.pumpAndSettle();
    expect(queue.added, [_missingTrack]);
  });

  for (final (deduplicate, libraryEnabled) in [
    (false, true),
    (false, false),
    (true, false),
  ]) {
    testWidgets(
      'respects deduplication=$deduplicate and local library=$libraryEnabled',
      (tester) async {
        final database = _Database();
        final queue = _Queue();
        await _pump(
          tester,
          database: database,
          queue: queue,
          settings: AppSettings(
            defaultService: 'example-provider',
            askQualityBeforeDownload: false,
            localLibraryEnabled: libraryEnabled,
            deduplicateDownloads: deduplicate,
          ),
        );
        await tester.tap(find.text('Download All'));
        await tester.pumpAndSettle();
        expect(queue.added, [_isrcTrack, _nameTrack, _missingTrack]);
        expect(database.requests, isEmpty);
      },
    );
  }

  group('localLibraryMatchIndices', () {
    Future<Set<int>> matches(
      WidgetTester tester,
      LibraryDatabase database, {
      bool libraryEnabled = true,
    }) async {
      late WidgetRef widgetRef;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(
              () => FixedSettingsNotifier(
                AppSettings(localLibraryEnabled: libraryEnabled),
              ),
            ),
            localLibraryProvider.overrideWith(() => _Library(database)),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              widgetRef = ref;
              return const SizedBox();
            },
          ),
        ),
      );
      return localLibraryMatchIndices(widgetRef, const [
        _isrcTrack,
        _nameTrack,
        _missingTrack,
      ]);
    }

    testWidgets('finds songs by ISRC and by title and artist', (tester) async {
      expect(await matches(tester, _Database()), {0, 1});
    });

    testWidgets('looks nothing up while the Local Library is off', (
      tester,
    ) async {
      final database = _Database();
      expect(await matches(tester, database, libraryEnabled: false), isEmpty);
      expect(database.requests, isEmpty);
    });

    testWidgets('finds nothing when the lookup fails', (tester) async {
      expect(await matches(tester, _FailingDatabase()), isEmpty);
    });
  });

  group('a whole list', () {
    Future<List<Completer<void>>> tapped(
      WidgetTester tester,
      AppSettings settings,
    ) async {
      final started = <Completer<void>>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(
              () => FixedSettingsNotifier(settings),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () => confirmDownloadAll(context, ref, 20, () {
                    started.add(Completer<void>());
                    return started.last.future;
                  }),
                  child: const Text('Take all'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Take all'));
      await tester.pumpAndSettle();
      return started;
    }

    for (final settings in const [
      AppSettings(askQualityBeforeDownload: true),
      AppSettings(askQualityBeforeDownload: false, allowQualityVariants: true),
    ]) {
      testWidgets('needs no question where the picker follows: '
          '${settings.allowQualityVariants}', (tester) async {
        final started = await tapped(tester, settings);
        expect(find.text('Download 20 songs?'), findsNothing);
        expect(started, hasLength(1));

        // The picker is still on its way.
        await tester.tap(find.text('Take all'));
        await tester.pumpAndSettle();
        expect(started, hasLength(1));

        started.single.complete();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Take all'));
        await tester.pumpAndSettle();
        expect(started, hasLength(2));
        started.last.complete();
        await tester.pumpAndSettle();
      });
    }

    testWidgets('is asked for where it downloads at once', (tester) async {
      final started = await tapped(
        tester,
        const AppSettings(askQualityBeforeDownload: false),
      );
      expect(find.text('Download 20 songs?'), findsOneWidget);
      expect(started, isEmpty);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(started, isEmpty);

      await tester.tap(find.text('Take all'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      expect(started, hasLength(1));
      started.single.complete();
      await tester.pumpAndSettle();
    });
  });
}

class _FailingDatabase extends Fake implements LibraryDatabase {
  @override
  Future<List<Map<String, dynamic>?>> findExistingBatch(
    List<LocalLibraryBatchLookupRequest> tracks,
  ) async => throw StateError('Library lookup failed');
}

Future<void> _pump(
  WidgetTester tester, {
  required _Database database,
  required _Queue queue,
  AppSettings settings = const AppSettings(
    defaultService: 'example-provider',
    askQualityBeforeDownload: false,
    localLibraryEnabled: true,
    localLibraryShowDuplicates: false,
  ),
  List<Track> tracks = const [_isrcTrack, _nameTrack, _missingTrack],
  bool historyHasMissing = false,
  bool failHistory = false,
  bool matchAlbum = false,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(() => FixedSettingsNotifier(settings)),
        extensionProvider.overrideWith(_Extensions.new),
        localLibraryProvider.overrideWith(() => _Library(database)),
        downloadQueueProvider.overrideWith(() => queue),
        downloadHistoryBatchExistsProvider.overrideWith((ref, request) async {
          if (failHistory) throw StateError('History lookup failed');
          return {
            if (historyHasMissing)
              historyLookupForTrack(_missingTrack).lookupKey,
          };
        }),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => queueTracksSkippingDownloaded(
                context,
                ref,
                tracks,
                artistNameForPicker: 'Example playlist',
                matchAlbum: matchAlbum,
                playlistName: 'Example playlist',
              ),
              child: const Text('Download All'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
