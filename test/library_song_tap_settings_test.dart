import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/album_track_time.dart';
import 'package:mornye/models/library_artist_grouping.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/library_settings_page.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/song_row_tap.dart';

const _title = 'Tapping a song';
const _playDescription =
    'A tap plays the song. The button beside it opens its details.';
const _detailsDescription =
    "A tap opens the song's details. The play button plays it.";

class _Library extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState();
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState();
}

Future<ProviderContainer> _pumpPage(
  WidgetTester tester, {
  bool mornye = false,
  AppSettings settings = const AppSettings(),
  String target = _title,
}) async {
  SharedPreferences.setMockInitialValues({});
  // A phone width, so both choices must share one row.
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(settings),
      localLibraryProvider.overrideWith(_Library.new),
      extensionProvider.overrideWith(_Extensions.new),
    ],
  );
  addTearDown(container.dispose);
  // A Material phone keeps the row in one part of the page; other layouts
  // ignore the part and show every row.
  final l10n = await AppLocalizations.delegate.load(const Locale('en'));
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: LibrarySettingsPage(section: librarySectionFor(l10n, target)),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.text(target),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  return container;
}

/// The connected button group lays a label out more than once; any copy
/// sits on the same segment.
Finder _option(String label) => find.text(label).first;

void main() {
  tearDown(() => debugDesktopPlatformOverride = null);

  for (final mornye in [false, true]) {
    testWidgets('album duration choices apply in place and persist ($mornye)', (
      tester,
    ) async {
      const title = 'Track duration in albums';
      final container = await _pumpPage(tester, mornye: mornye, target: title);
      final row = find.byWidgetPredicate(
        (w) => w is SettingsSegmentedRow && w.title == title,
      );
      expect(
        find.descendant(
          of: row,
          matching: mornye
              ? find.byType(MornyeSegmentedControl)
              : find.byType(SettingsSegmentedChoice<String>),
        ),
        findsOneWidget,
      );
      final l10n = tester.element(row).l10n;
      expect(
        SettingsSearchCatalog(l10n).library
            .singleWhere((e) => e.title == title)
            .matches(SettingsSearchQuery('duration')),
        isTrue,
      );
      for (final mode in [
        AlbumTrackTime.padded,
        AlbumTrackTime.hidden,
        AlbumTrackTime.compact,
      ]) {
        final label = mode.label(226) ?? l10n.audioInfoOff;
        final option = find
            .descendant(of: row, matching: find.text(label))
            .first;
        await tester.ensureVisible(option);
        await tester.tap(option);
        await tester.pumpAndSettle();
        expect(container.read(settingsProvider).albumTrackTime, mode);
        expect(tester.widget<SettingsSegmentedRow>(row).selected, mode.name);
        final prefs = await SharedPreferences.getInstance();
        expect(
          jsonDecode(prefs.getString('app_settings')!),
          containsPair('albumTrackTime', mode.name),
        );
      }
    });

    testWidgets('the album file format switch saves its value ($mornye)', (
      tester,
    ) async {
      const title = 'Show file format in albums';
      final container = await _pumpPage(tester, mornye: mornye, target: title);
      final row = find.byWidgetPredicate(
        (w) => w is SettingsSwitchItem && w.title == title,
      );
      expect(tester.widget<SettingsSwitchItem>(row).value, isFalse);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(tester.widget<SettingsSwitchItem>(row).value, isTrue);
      expect(container.read(settingsProvider).showAlbumTrackFormat, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(
        jsonDecode(prefs.getString('app_settings')!),
        containsPair('showAlbumTrackFormat', true),
      );
    });

    testWidgets('artist grouping is searchable and persists ($mornye)', (
      tester,
    ) async {
      const title = 'Artist grouping';
      final container = await _pumpPage(tester, mornye: mornye, target: title);
      final l10n = tester.element(find.text(title)).l10n;
      expect(
        SettingsSearchCatalog(l10n).library
            .singleWhere((entry) => entry.title == title)
            .matches(SettingsSearchQuery('various artists')),
        isTrue,
      );
      expect(find.text(l10n.trackAlbumArtist), findsOneWidget);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.libraryTrackArtist));
      await tester.pumpAndSettle();
      expect(
        container.read(settingsProvider).libraryArtistGrouping,
        LibraryArtistGrouping.track,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(
        jsonDecode(prefs.getString('app_settings')!),
        containsPair('libraryArtistGrouping', 'track'),
      );
    });

    testWidgets('the artist pictures switch is off, saves on and is found '
        'by search ($mornye)', (tester) async {
      const title = 'Find artist pictures';
      final container = await _pumpPage(tester, mornye: mornye, target: title);
      final row = find.byWidgetPredicate(
        (w) => w is SettingsSwitchItem && w.title == title,
      );
      expect(tester.widget<SettingsSwitchItem>(row).value, isFalse);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(tester.widget<SettingsSwitchItem>(row).value, isTrue);
      expect(container.read(settingsProvider).libraryArtistPictures, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(
        jsonDecode(prefs.getString('app_settings')!),
        containsPair('libraryArtistPictures', true),
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(LibrarySettingsPage)),
      );
      expect(
        SettingsSearchCatalog(l10n).library
            .where(
              (entry) => entry.matches(SettingsSearchQuery('artist photo')),
            )
            .map((entry) => entry.title),
        [title],
      );
    });

    testWidgets('a two-way choice that opens details by default ($mornye)', (
      tester,
    ) async {
      final container = await _pumpPage(tester, mornye: mornye);
      final row = find.byWidgetPredicate(
        (w) => w is SettingsSearchTarget && w.label == _title,
      );
      expect(
        find.descendant(
          of: row,
          matching: mornye
              ? find.byType(MornyeSegmentedControl)
              : find.byType(SettingsSegmentedChoice<String>),
        ),
        findsOneWidget,
      );
      expect(find.text(_detailsDescription), findsOneWidget);
      // The default comes first.
      expect(
        tester.getTopLeft(_option('Open details')).dx,
        lessThan(tester.getTopLeft(_option('Play song')).dx),
      );

      await tester.tap(_option('Play song'));
      await tester.pumpAndSettle();
      expect(
        container.read(settingsProvider).librarySongTap,
        AppSettings.librarySongTapPlay,
      );
      expect(find.text(_playDescription), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      final saved = jsonDecode(prefs.getString('app_settings')!) as Map;
      expect(saved['librarySongTap'], AppSettings.librarySongTapPlay);

      await tester.tap(_option('Open details'));
      await tester.pumpAndSettle();
      expect(
        container.read(settingsProvider).librarySongTap,
        AppSettings.librarySongTapDetails,
      );
      expect(find.text(_detailsDescription), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('desktop shows the choice too', (tester) async {
    debugDesktopPlatformOverride = true;
    await _pumpPage(tester);
    expect(find.text(_title), findsOneWidget);
  });

  for (final (name, backup, expected) in [
    (
      'a new backup',
      const AppSettings(
        librarySongTap: AppSettings.librarySongTapPlay,
      ).toJson(),
      AppSettings.librarySongTapPlay,
    ),
    (
      'a backup from before the choice',
      <String, dynamic>{'swipeToQueue': false},
      AppSettings.librarySongTapDetails,
    ),
  ]) {
    testWidgets('restoring $name keeps the choice', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(
        overrides: [
          initialSettingsProvider.overrideWithValue(const AppSettings()),
        ],
      );
      addTearDown(container.dispose);
      // A backup archive stores the settings as JSON text.
      final json = jsonDecode(jsonEncode(backup)) as Map<String, dynamic>;
      await tester.runAsync(
        () => container.read(settingsProvider.notifier).restoreFromBackup(json),
      );
      expect(container.read(settingsProvider).librarySongTap, expected);
    });
  }

  testWidgets('an unknown value opens details on a tap', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          AppSettings.fromJson(const {'librarySongTap': 'other'}),
        ),
      ],
    );
    addTearDown(container.dispose);
    expect(container.read(librarySongTapPlaysProvider), isFalse);
    container
        .read(settingsProvider.notifier)
        .setLibrarySongTap(AppSettings.librarySongTapPlay);
    expect(container.read(librarySongTapPlaysProvider), isTrue);
    container.read(settingsProvider.notifier).setLibrarySongTap('other');
    expect(
      container.read(settingsProvider).librarySongTap,
      AppSettings.librarySongTapDetails,
    );
  });

  for (final desktop in [false, true]) {
    testWidgets('settings search finds it (desktop: $desktop)', (tester) async {
      debugDesktopPlatformOverride = desktop;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(),
        ),
      );
      final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)));
      expect([
        for (final entry in SettingsSearchCatalog(l10n).library) entry.title,
      ], contains(_title));
    });
  }

  testWidgets('a song row plays on a tap and its button opens the details', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final log = <String>[];
    Widget row(String name) => Consumer(
      builder: (context, ref, _) => Row(
        children: [
          TextButton(
            onPressed: songRowTap(
              ref,
              openDetails: () => log.add('details $name'),
              play: () => log.add('play $name'),
            ),
            child: Text('row $name'),
          ),
          SongRowButton(
            playButton: Text('play button $name'),
            onOpenDetails: () {},
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialSettingsProvider.overrideWithValue(
            const AppSettings(librarySongTap: AppSettings.librarySongTapPlay),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Column(children: [row('song'), row('album track')]),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('row song'));
    await tester.tap(find.text('row album track'));
    expect(log, ['play song', 'play album track']);
    // Both buttons open the details while a tap plays.
    expect(find.text('play button song'), findsNothing);
    expect(find.text('play button album track'), findsNothing);
  });
}
