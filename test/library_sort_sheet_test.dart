import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/queue_tab.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

class _Settings extends SettingsNotifier {
  _Settings(this.sort);

  final String sort;

  // The Rewind banner animates for as long as it is shown; keep it off so
  // the page settles.
  @override
  AppSettings build() => AppSettings(
    defaultLibraryView: 'all',
    historyViewMode: 'list',
    historySortMode: sort,
    listeningStatisticsEnabled: false,
  );
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState(
    items: [
      DownloadHistoryItem(
        id: 'song-0',
        trackName: 'Song 0',
        artistName: 'Artist',
        albumName: 'Album 0',
        filePath: '/music/song-0.flac',
        service: 'example-provider',
        downloadedAt: DateTime(2026, 1, 10),
      ),
    ],
    totalCount: 1,
  );
}

class _Local extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState();
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}

class _Queue extends DownloadQueueNotifier {
  @override
  DownloadQueueState build() => DownloadQueueState();
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pump(
  WidgetTester tester, {
  String sort = 'latest',
  String? section,
  bool desktop = false,
}) async {
  debugDesktopPlatformOverride = desktop;
  tester.view.physicalSize = desktop
      ? const Size(1280, 900)
      : const Size(412, 915);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final queue = DownloadQueueLookup.fromItems([
    DownloadItem(
      id: 'completed',
      track: const Track(
        id: 'song',
        name: 'Song',
        artistName: 'Artist',
        albumName: 'Album',
        duration: 1000,
      ),
      service: 'example-provider',
      status: DownloadStatus.completed,
      createdAt: DateTime(2026),
    ),
  ]);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(() => _Settings(sort)),
        downloadHistoryProvider.overrideWith(_History.new),
        localLibraryProvider.overrideWith(_Local.new),
        libraryCollectionsProvider.overrideWith(_Collections.new),
        downloadQueueProvider.overrideWith(_Queue.new),
        downloadQueueLookupProvider.overrideWithValue(queue),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: QueueTab(librarySection: section)),
      ),
    ),
  );
  await _settle(tester);
}

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(QueueTab)));

String _sort(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(QueueTab)),
).read(settingsProvider).historySortMode;

Future<void> _openSort(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).hitTestable());
  await _settle(tester);
}

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.pump(const Duration(milliseconds: 200));
  await tester.tap(target);
  await tester.pump(const Duration(milliseconds: 200));
}

/// The number shown on the sheet row of [label].
Finder _mark(String label, String number) => find.descendant(
  of: find.widgetWithText(ListTile, label),
  matching: find.text(number),
);

Object? _onSave(WidgetTester tester) => tester
    .widget<AppDialogAction>(
      find.widgetWithText(AppDialogAction, _l10n(tester).dialogSave),
    )
    .onPressed;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final previousFactory = databaseFactoryOrNull;
    databaseFactory = databaseFactorySqflitePlugin;
    addTearDown(() => databaseFactory = previousFactory);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(paths, (_) async => '/test/documents');
    addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
    // An empty database: every page query returns no rows.
    const sqlite = MethodChannel('com.tekartik.sqflite');
    final versions = <int, int>{};
    messenger.setMockMethodCallHandler(sqlite, (call) async {
      final args = (call.arguments as Map?) ?? {};
      if (call.method == 'openDatabase') {
        final id = versions.length + 1;
        versions[id] = (args['path'] as String).endsWith('history.db')
            ? HistoryDatabase.schemaVersion
            : LibraryDatabase.schemaVersion;
        return {'id': id};
      }
      final sql = args['sql'] as String? ?? '';
      if (call.method == 'execute' && sql.contains('CREATE VIRTUAL TABLE')) {
        throw PlatformException(code: 'sqlite_error', message: 'no fts5');
      }
      if (call.method != 'query') return null;
      if (sql.toLowerCase().contains('pragma user_version')) {
        return {
          'columns': ['user_version'],
          'rows': [
            [versions[args['id']]],
          ],
        };
      }
      return {'columns': <String>[], 'rows': <List<Object?>>[]};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(sqlite, null));
  });
  tearDown(() => debugDesktopPlatformOverride = null);

  testWidgets('picks are numbered in the order they were made', (tester) async {
    await _pump(tester);
    await _openSort(tester, 'Latest');
    await _tap(tester, 'Artist (A-Z)');
    await _tap(tester, 'Album (A-Z)');
    await _tap(tester, 'Track Number');
    expect(_mark('Artist (A-Z)', '1'), findsOneWidget);
    expect(_mark('Album (A-Z)', '2'), findsOneWidget);
    expect(_mark('Track Number', '3'), findsOneWidget);

    // A second tap takes a pick back and the rest close ranks.
    await _tap(tester, 'Album (A-Z)');
    expect(_mark('Album (A-Z)', '2'), findsNothing);
    expect(_mark('Track Number', '2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Save stays off until the picks differ from the saved ones', (
    tester,
  ) async {
    await _pump(tester);
    await _openSort(tester, 'Latest');
    expect(_onSave(tester), isNull);
    await _tap(tester, 'Artist (A-Z)');
    expect(_onSave(tester), isNotNull);
    // No pick means Latest, so taking the pick back returns to it.
    await _tap(tester, 'Artist (A-Z)');
    expect(_onSave(tester), isNull);
  });

  for (final desktop in [false, true]) {
    testWidgets('Save keeps the picks in order as one value '
        '(desktop: $desktop)', (tester) async {
      await _pump(tester, desktop: desktop);
      await _openSort(tester, 'Latest');
      await _tap(tester, 'Artist (A-Z)');
      await _tap(tester, 'Album (A-Z)');
      await _tap(tester, 'Track Number');
      // Nothing changes before Save.
      expect(_sort(tester), 'latest');
      await _tap(tester, _l10n(tester).dialogSave);
      await _settle(tester);
      const saved = 'artist-asc,album-asc,track-number';
      expect(_sort(tester), saved);
      final preferences = await SharedPreferences.getInstance();
      expect(loadBootstrapSettings(preferences).historySortMode, saved);
      // The button names the first pick and how many follow it.
      expect(find.text('Artist (A-Z) +2').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a saved combination opens numbered, and a tap on the other '
      'direction replaces its pick in place', (tester) async {
    await _pump(tester, sort: 'artist-asc,album-asc');
    expect(find.text('Artist (A-Z) +1').hitTestable(), findsOneWidget);
    await _openSort(tester, 'Artist (A-Z) +1');
    expect(_mark('Artist (A-Z)', '1'), findsOneWidget);
    expect(_mark('Album (A-Z)', '2'), findsOneWidget);

    final descending = _l10n(tester).libraryFilterSortAlbumDesc;
    await _tap(tester, descending);
    expect(_mark(descending, '2'), findsOneWidget);
    expect(_mark('Album (A-Z)', '2'), findsNothing);
  });

  testWidgets('a single saved mode opens as one pick and combines on top', (
    tester,
  ) async {
    await _pump(tester, sort: 'artist-asc');
    await _openSort(tester, 'Artist (A-Z)');
    expect(_onSave(tester), isNull);
    expect(_mark('Artist (A-Z)', '1'), findsNothing);
    await _tap(tester, 'Album (A-Z)');
    expect(_mark('Artist (A-Z)', '1'), findsOneWidget);
    expect(_mark('Album (A-Z)', '2'), findsOneWidget);
  });

  testWidgets('Track Number is offered on Songs and not on Playlists', (
    tester,
  ) async {
    await _pump(tester);
    await _openSort(tester, 'Latest');
    expect(find.text('Track Number'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await _pump(tester, section: 'playlists');
    await _openSort(tester, 'Latest');
    // The sheet is open: its other sorts are there, Track Number is not.
    expect(find.text(_l10n(tester).libraryFilterSortOldest), findsOneWidget);
    expect(find.text('Track Number'), findsNothing);
  });

  testWidgets('the filter sheet numbers its sort chips and Reset returns to '
      'Latest', (tester) async {
    await _pump(tester);
    final l10n = _l10n(tester);
    Future<void> openFilters() async {
      await tester.tap(find.text(l10n.libraryFilterTitle).hitTestable());
      await _settle(tester);
    }

    await openFilters();
    await _tap(tester, 'Artist (A-Z)');
    await _tap(tester, 'Album (A-Z)');
    expect(find.text('1. Artist (A-Z)'), findsOneWidget);
    expect(find.text('2. Album (A-Z)'), findsOneWidget);
    // Nothing is saved before Apply.
    expect(_sort(tester), 'latest');
    await _tap(tester, l10n.libraryFilterApply);
    await _settle(tester);
    expect(_sort(tester), 'artist-asc,album-asc');

    await openFilters();
    expect(find.text('1. Artist (A-Z)'), findsOneWidget);
    await _tap(tester, l10n.libraryFilterReset);
    expect(find.text('1. Artist (A-Z)'), findsNothing);
    await _tap(tester, l10n.libraryFilterApply);
    await _settle(tester);
    expect(_sort(tester), 'latest');
    expect(tester.takeException(), isNull);
  });
}
