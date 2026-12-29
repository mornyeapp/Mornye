import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/screens/track_metadata_edit_sheet.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_row_mapper.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;

import 'support/song_menu.dart';

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(isInitialized: true);
}

class _History extends DownloadHistoryNotifier {
  _History(this.item, {this.holdAudio});

  final DownloadHistoryItem item;
  final genres = <String?>[];
  final labels = <String?>[];
  final numbers = <int?>[];
  final audioWrites = <String>[];
  final Completer<void>? holdAudio;

  @override
  DownloadHistoryState build() => DownloadHistoryState(items: [item]);

  @override
  Future<void> updateMetadataForItem({
    required String id,
    required String trackName,
    required String artistName,
    required String albumName,
    String? coverUrl,
    String? albumArtist,
    String? isrc,
    int? trackNumber,
    int? totalTracks,
    int? discNumber,
    int? totalDiscs,
    String? releaseDate,
    String? genre,
    String? composer,
    String? label,
    String? copyright,
    bool? explicit,
    bool? hasLyrics,
    int? lyricsMetadataScanVersion,
  }) async {
    genres.add(genre);
    labels.add(label);
    numbers.add(trackNumber);
  }

  @override
  Future<DownloadHistoryItem?> updateAudioMetadataForItem({
    required String id,
    DownloadHistoryItem? inspectedItem,
    String? quality,
    int? bitDepth,
    int? sampleRate,
    int? bitrate,
    String? format,
    int? trackNumber,
    int? totalTracks,
    int? discNumber,
    int? totalDiscs,
    int? duration,
    String? composer,
    bool? explicit,
    bool? hasLyrics,
    int? lyricsMetadataScanVersion,
    bool? hasReplayGain,
    int? replayGainMetadataScanVersion,
  }) async {
    audioWrites.add(id);
    await holdAudio?.future;
    return item.copyWith(
      quality: quality,
      bitDepth: bitDepth,
      sampleRate: sampleRate,
    );
  }
}

Future<void> _settleFileIo(WidgetTester tester) async {
  await tester.runAsync(() async {
    var idleFrames = 0;
    for (var i = 0; i < 200 && idleFrames < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await Future<void>.delayed(const Duration(milliseconds: 25));
      idleFrames = tester.binding.hasScheduledFrame ? 0 : idleFrames + 1;
    }
    expect(idleFrames, 6);
  });
  await tester.pumpAndSettle();
}

void main() {
  const channel = MethodChannel('com.zarz.mornye/backend');
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const path = 'content://library/document/song.flac';
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late Directory root;
  late Map<String, Object> tags;
  var musicFolderChecks = 0;

  /// The tags of files that differ from [tags].
  final tagsOf = <String, Map<String, Object>>{};

  setUp(() async {
    tagsOf.clear();
    musicFolderChecks = 0;
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = false;
    root = await Directory.systemTemp.createTemp('metadata-edit-');
    DownloadedEmbeddedCoverResolver.setPersistentCacheDirectoryForTesting(root);
    sqfliteFfiInit();
    final previousFactory = databaseFactoryOrNull;
    databaseFactory = databaseFactoryFfi;
    messenger.setMockMethodCallHandler(paths, (_) async => root.path);
    tags = {
      'title': 'Old title',
      'artist': 'Artist',
      'album': 'Old album',
      'genre': 'Rock',
      'label': '',
      'track_number': 3,
      'explicit': false,
      'lyrics': '',
    };
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => switch (call.method) {
        'safStat' => jsonEncode({'exists': true, 'size': 100}),
        'readFileMetadata' || 'readAudioMetadata' => jsonEncode(
          tagsOf[(call.arguments as Map)['file_path']] ?? tags,
        ),
        'extractCoverToFile' => jsonEncode({'error': 'No cover'}),
        'getLyricsLRCWithSource' => jsonEncode({'lyrics': ''}),
        'getSafFileModTimes' => '{}',
        _ => null,
      },
    );
    addTearDown(() async {
      debugDesktopPlatformOverride = null;
      DownloadedEmbeddedCoverResolver.setPersistentCacheDirectoryForTesting(
        null,
      );
      await LibraryDatabase.instance.close();
      await HistoryDatabase.instance.close();
      messenger.setMockMethodCallHandler(paths, null);
      messenger.setMockMethodCallHandler(channel, null);
      databaseFactory = previousFactory;
      await root.delete(recursive: true);
    });
  });

  Future<void> showSong(
    WidgetTester tester,
    Widget page, {
    _History? history,
  }) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          extensionProvider.overrideWith(_Extensions.new),
          localLibraryProvider.overrideWith(
            () => LocalLibraryNotifier(
              availabilityProbe: (path, {bookmark}) async {
                if (path != 'content://library/tree/music') return false;
                musicFolderChecks++;
                return true;
              },
            ),
          ),
          if (history != null)
            downloadHistoryProvider.overrideWith(() => history),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: page,
        ),
      ),
    );
    await _settleFileIo(tester);
  }

  Future<void> edit(
    WidgetTester tester,
    Widget page,
    Map<String, Object> edited, {
    _History? history,
  }) async {
    await showSong(tester, page, history: history);
    await openSongTools(tester);
    await tester.ensureVisible(find.text('Edit Metadata'));
    await tester.tap(find.text('Edit Metadata'));
    await _settleFileIo(tester);
    tags.addAll(edited);
    Navigator.of(tester.element(find.byType(EditMetadataSheet))).pop(true);
    await _settleFileIo(tester);
  }

  testWidgets('a delayed audio save stays on the download before a swipe', (
    tester,
  ) async {
    final songs = [
      for (final name in ['First', 'Second'])
        DownloadHistoryItem(
          id: name,
          trackName: name,
          artistName: 'Artist',
          albumName: 'Album',
          filePath: 'content://library/document/$name.flac',
          service: 'example',
          downloadedAt: DateTime(2026),
          format: 'flac',
          bitDepth: 16,
          sampleRate: 44100,
          quality: 'Original',
        ),
    ];
    final save = Completer<void>();
    final history = _History(songs.first, holdAudio: save);
    tags = {'bit_depth': 24, 'sample_rate': 96000};
    // With no audio measurements the second song keeps its saved label.
    tagsOf[songs.last.filePath] = {'title': 'Second'};
    await showSong(
      tester,
      TrackMetadataScreen(
        item: songs.first,
        historyNavigationItems: songs,
        navigationIndex: 0,
      ),
      history: history,
    );
    expect(history.audioWrites, ['First']);
    expect(find.text('24-bit, 96 kHz'), findsOneWidget);

    await tester.fling(
      find.byType(TrackMetadataScreen),
      const Offset(-400, 0),
      1500,
    );
    await _settleFileIo(tester);
    expect(find.text('Second'), findsWidgets);
    expect(history.audioWrites, ['First']);
    expect(find.text('16-bit, 44.1 kHz'), findsOneWidget);
    save.complete();
    await _settleFileIo(tester);
    expect(find.text('24-bit, 96 kHz'), findsNothing);
    expect(find.text('16-bit, 44.1 kHz'), findsOneWidget);
    expect(history.audioWrites, ['First']);
  });

  testWidgets('an edited song has its new tags in the Library', (tester) async {
    final item = LocalLibraryItem(
      id: 'song',
      sourceId: 'music',
      trackName: 'Old title',
      artistName: 'Artist',
      albumName: 'Old album',
      genre: 'Rock',
      trackNumber: 3,
      filePath: path,
      fileModTime: 1234,
      addedAt: 1700000000000,
      duration: 125,
      scannedAt: DateTime.utc(2026, 10),
      format: 'flac',
    );
    final library = LibraryDatabase.instance;
    const folder = QueueLibraryDbQuery(source: 'local', sourceId: 'music');
    final listed = await tester.runAsync(() async {
      final db = await library.database;
      await db.insert('library_sources', {
        'id': 'music',
        'path': 'content://library/tree/music',
        'display_name': 'music',
        'available': 1,
        'enabled': 1,
      });
      await db.insert('library', LibraryRowMapper.encode(item.toJson()));
      final rows = await library.getQueueTrackPage(folder);
      return UnifiedLibraryItem.fromQueueRow(rows.single)!.localItem!;
    });

    tags.addAll({
      'duration': 120,
      'duration_estimated': true,
      'sample_rate': 44100,
    });
    await edit(tester, TrackMetadataScreen(localItem: listed!), {
      'title': 'New title',
      'album': 'New album',
      'genre': '',
      'track_number': 0,
    });

    final rows = await tester.runAsync(
      () async => (await LibraryDatabase.instance.database).query('library'),
    );
    final row = LocalLibraryItem.fromJson(
      LibraryRowMapper.decode(rows!.single),
    );
    expect(row.sourceId, 'music');
    expect(row.addedAt, item.addedAt);
    expect(listed.sourceId, 'music');
    final state = ProviderScope.containerOf(
      tester.element(find.byType(TrackMetadataScreen)),
      listen: false,
    ).read(localLibraryProvider);
    expect(state.hasTrack('New title', 'Artist'), isTrue);
    expect(state.hasTrack('Old title', 'Artist'), isFalse);
    expect(musicFolderChecks, 1, reason: 'Only probe the folder at startup');
    final visible = await tester.runAsync(
      () => library.getQueueTrackPage(folder),
    );
    expect(
      UnifiedLibraryItem.fromQueueRow(visible!.single)!.trackName,
      'New title',
    );
    expect(row.trackName, 'New title');
    expect(row.albumName, 'New album');
    expect(row.genre, isNull);
    expect(row.trackNumber, isNull);
    // The next scan still reads the file again, for its cover.
    expect(row.fileModTime, 1234);
    expect(row.format, 'flac');
    expect(row.duration, 125);
    expect(row.sampleRate, 44100);
  });

  testWidgets('a tag removed from a download is removed from its history', (
    tester,
  ) async {
    final item = DownloadHistoryItem(
      id: 'song',
      trackName: 'Old title',
      artistName: 'Artist',
      albumName: 'Old album',
      genre: 'Rock',
      label: 'Label the file never had',
      trackNumber: 3,
      // The cover cache outlives a test, so each uses its own file.
      filePath: 'content://library/document/download.flac',
      service: 'example-provider',
      downloadedAt: DateTime(2026),
      format: 'flac',
    );
    final history = _History(item);
    await edit(tester, TrackMetadataScreen(item: item), {
      'genre': '',
      'track_number': 0,
    }, history: history);

    expect(history.genres, ['']);
    expect(history.numbers, [0]);
    // Null leaves the stored label alone: it was never in the file.
    expect(history.labels, [null]);
    expect(find.text('Rock'), findsNothing);
  });
}
