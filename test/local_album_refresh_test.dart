import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/local_album_screen.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_row_mapper.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/library_album_rows.dart';

import 'support/fixed_settings.dart';
import 'support/pump_frames.dart';

class _Library extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState();
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

/// Announces a changed Library, as an edit, conversion or deletion does.
class _Revision extends LocalLibraryIndexRevision {
  void change() => state++;
}

void main() {
  testWidgets('an open local album shows a song deleted or renamed elsewhere', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    LocalLibraryItem song(int number, [String? name]) => LocalLibraryItem(
      id: '$number',
      trackName: name ?? 'Song $number',
      artistName: 'Artist',
      albumName: 'Album',
      filePath: '/music/Album/song-$number.flac',
      trackNumber: number,
      scannedAt: DateTime(2026),
    );
    final previousFactory = databaseFactoryOrNull;
    databaseFactory = databaseFactorySqflitePlugin;
    addTearDown(() => databaseFactory = previousFactory);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(paths, (_) async => '/test/documents');
    addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
    const sqlite = MethodChannel('com.tekartik.sqflite');
    // The Library after the change: Song 2 is gone and Song 3 has a new name.
    final rows = [
      for (final item in [song(1), song(3, 'New name')])
        LibraryRowMapper.encode(item.toJson()),
    ];
    final columns = rows.first.keys.toList();
    messenger.setMockMethodCallHandler(sqlite, (call) async {
      if (call.method == 'openDatabase') return {'id': 1};
      if (call.method != 'query') return null;
      final sql = (call.arguments as Map)['sql'] as String;
      if (sql.toLowerCase().contains('pragma user_version')) {
        return {
          'columns': ['user_version'],
          'rows': [
            [LibraryDatabase.schemaVersion],
          ],
        };
      }
      final album = sql.contains('album_key = ?');
      return {
        'columns': album ? columns : <String>[],
        'rows': [
          if (album)
            for (final row in rows) row.values.toList(),
        ],
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(sqlite, null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          localLibraryProvider.overrideWith(_Library.new),
          localLibraryIndexRevisionProvider.overrideWith(_Revision.new),
          downloadHistoryProvider.overrideWith(_History.new),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: LocalAlbumScreen(
            albumName: 'Album',
            artistName: 'Artist',
            tracks: [song(1), song(2), song(3)],
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    expect(find.text('3 tracks'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(LocalAlbumScreen)),
    );
    final revision =
        container.read(localLibraryIndexRevisionProvider.notifier) as _Revision;
    revision.change();
    await pumpFrames(tester);
    expect(find.text('Song 1'), findsOneWidget);
    expect(find.text('Song 2'), findsNothing);
    expect(find.text('Song 3'), findsNothing);
    expect(find.text('New name'), findsOneWidget);
    expect(find.text('2 tracks'), findsOneWidget);
    final page = tester
        .state<LibraryAlbumRows<LocalAlbumScreen, LocalLibraryItem>>(
          find.byType(LocalAlbumScreen),
        );
    expect(page.albumActions.tracks, hasLength(2));
    rows.clear();
    revision.change();
    await pumpFrames(tester);
    expect(find.text('New name'), findsNothing);
    expect(page.albumActions.tracks, isEmpty);
    expect(page.slideSelectIds, isEmpty);
  });
}
