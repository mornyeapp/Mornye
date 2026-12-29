import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/album_track_time.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_album_artwork_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/library_settings_page.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/services/library_album_artwork.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';

import 'support/settings_part_page.dart';

const _phone = Size(390, 844);

class _Library extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState(
    totalCount: 120,
    sources: [
      LocalLibrarySource(
        id: 'music',
        path: '/music',
        displayName: 'Saved music',
        trackCount: 120,
      ),
    ],
  );
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState(totalCount: 3);
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState();
}

class _Artwork extends LibraryAlbumArtworkNotifier {
  final requests = <({bool covers, bool motion})>[];

  @override
  bool canLookUp() => true;

  @override
  Future<AlbumArtworkSummary?> findMissing({
    required bool covers,
    required bool motion,
  }) async {
    requests.add((covers: covers, motion: motion));
    return const AlbumArtworkSummary();
  }
}

/// The folders part of Settings, or the Mornye page.
Future<ProviderContainer> _pump(
  WidgetTester tester, {
  _Artwork? artwork,
  bool mornye = false,
  String? target,
  AppSettings settings = const AppSettings(localLibraryEnabled: true),
  Size size = _phone,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(settings),
      localLibraryProvider.overrideWith(_Library.new),
      downloadHistoryProvider.overrideWith(_History.new),
      extensionProvider.overrideWith(_Extensions.new),
      if (artwork != null)
        libraryAlbumArtworkProvider.overrideWith(() => artwork),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: mornye
            ? const LibrarySettingsPage()
            : SettingsPartPage(SettingsPart.folders, target: target),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

/// Scrolls [finder] fully onto the screen, ready for a tap.
Future<void> _reveal(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  final labels = {
    for (final entry in SettingsSearchCatalog(l10n).library) entry.targetLabel,
  };
  final displayRows = [
    l10n.libraryDefaultView,
    l10n.trackAudioQuality,
    l10n.albumTrackFormatSetting,
    l10n.albumTrackDurationSetting,
    l10n.libraryArtistPictures,
  ];
  final toolRows = [
    l10n.libraryShowDuplicateIndicator,
    l10n.libraryReviewDuplicates,
    l10n.libraryForceFullScan,
    l10n.libraryReEnrichAll,
    l10n.libraryFindArtwork,
    l10n.libraryFindMovedDownloads,
    l10n.libraryCleanupMissingFiles,
    l10n.libraryClear,
  ];

  for (final mornye in [false, true]) {
    testWidgets('Find Missing Artwork offers animated covers before searching '
        '(Mornye: $mornye)', (tester) async {
      final artwork = _Artwork();
      await _pump(tester, mornye: mornye, artwork: artwork);
      final row = find.text(l10n.libraryFindArtwork);
      await _reveal(tester, row);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(artwork.requests, isEmpty);
      expect(find.text(l10n.libraryFindArtworkCovers), findsOneWidget);
      await tester.tap(find.text(l10n.libraryFindArtworkMotion));
      await tester.pumpAndSettle();
      expect(artwork.requests, [(covers: true, motion: true)]);
    });
  }

  testWidgets('Find Missing Artwork keeps the static-only option and '
      'does nothing when dismissed', (tester) async {
    final artwork = _Artwork();
    await _pump(tester, artwork: artwork);
    final row = find.text(l10n.libraryFindArtwork);
    await _reveal(tester, row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(artwork.requests, isEmpty);

    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.libraryFindArtworkCovers));
    await tester.pumpAndSettle();
    expect(artwork.requests, [(covers: true, motion: false)]);
    expect(find.text(l10n.libraryFindArtworkNothing), findsOneWidget);
  });

  testWidgets('Find Missing Artwork respects disabled motion covers', (
    tester,
  ) async {
    final artwork = _Artwork();
    await _pump(
      tester,
      artwork: artwork,
      settings: const AppSettings(
        localLibraryEnabled: true,
        motionArtworkEnabled: false,
      ),
    );
    final row = find.text(l10n.libraryFindArtwork);
    await _reveal(tester, row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text(l10n.libraryFindArtworkMotion), findsNothing);
    expect(artwork.requests, [(covers: true, motion: false)]);
  });

  for (final label in labels) {
    for (final on in [false, true]) {
      testWidgets('a search for "$label" lands on it (library on: $on)', (
        tester,
      ) async {
        // Search shows a row even while the library is off.
        await _pump(
          tester,
          target: label,
          settings: AppSettings(localLibraryEnabled: on),
        );
        final found = find.text(label);
        expect(found, findsWidgets);
        final rect = tester.getRect(found.first);
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.bottom, lessThanOrEqualTo(_phone.height));
        // One row answers, not a copy of it in two groups.
        tester.view.physicalSize = const Size(390, 4000);
        await tester.pumpAndSettle();
        final rows = find.byWidgetPredicate(
          (widget) =>
              widget is SettingsItem && widget.title == label ||
              widget is SettingsSwitchItem && widget.title == label,
        );
        expect(rows.evaluate().length, lessThanOrEqualTo(1));
      });
    }
  }

  testWidgets('the part shows its folders only while the library is on', (
    tester,
  ) async {
    final container = await _pump(tester, settings: const AppSettings());
    final folderRows = [
      l10n.libraryAddFolder,
      l10n.libraryScan,
      l10n.libraryAutoScan,
      'Saved music',
    ];
    expect(find.text(l10n.libraryEnableLocalLibrary), findsOneWidget);
    for (final title in folderRows) {
      expect(find.text(title), findsNothing, reason: title);
    }
    // The about text is a plain note, not a card.
    expect(find.byType(SettingsInfoCard), findsNothing);
    // Review duplicates keeps its place in Tools.
    await _reveal(tester, find.text(l10n.librarySectionTools));
    await _reveal(tester, find.text(l10n.libraryReviewDuplicates));
    expect(find.text(l10n.libraryReviewDuplicates), findsOneWidget);
    final master = find.text(l10n.libraryEnableLocalLibrary);
    await tester.scrollUntilVisible(
      master,
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    await tester.tap(master);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).localLibraryEnabled, isTrue);
    for (final title in folderRows) {
      await _reveal(tester, find.text(title));
      expect(find.text(title), findsOneWidget, reason: title);
    }
    await _reveal(tester, find.text(l10n.librarySectionTools));
    await _reveal(tester, find.text(l10n.libraryReviewDuplicates));
    expect(find.text(l10n.libraryReviewDuplicates), findsOneWidget);
  });

  for (final (name, size) in [
    ('phone', _phone),
    ('tablet', const Size(1200, 1600)),
  ]) {
    testWidgets('a $name has the look, the gestures and then the tools', (
      tester,
    ) async {
      await _pump(tester, size: size);
      for (final title in [
        l10n.librarySectionDisplay,
        ...displayRows,
        l10n.librarySectionGestures,
        l10n.swipeToQueue,
        l10n.librarySectionTools,
        ...toolRows,
      ]) {
        await _reveal(tester, find.text(title).first);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the display rows are kept', (tester) async {
    final container = await _pump(tester);
    AppSettings settings() => container.read(settingsProvider);
    await _reveal(tester, find.text(l10n.albumTrackFormatSetting));
    await tester.tap(find.text(l10n.albumTrackFormatSetting));
    await tester.pumpAndSettle();
    expect(settings().showAlbumTrackFormat, isTrue);
    final time = find.descendant(
      of: find.byType(SettingsSegmentedRow),
      matching: find.text('03:46'),
    );
    await _reveal(tester, time.first);
    await tester.tap(time.first);
    await tester.pumpAndSettle();
    expect(settings().albumTrackTime, AlbumTrackTime.padded);

    await _reveal(tester, find.text(l10n.libraryArtistPictures));
    await tester.tap(find.text(l10n.libraryArtistPictures));
    await tester.pumpAndSettle();
    expect(settings().libraryArtistPictures, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('what a tap and a swipe do is kept', (tester) async {
    final container = await _pump(tester);
    AppSettings settings() => container.read(settingsProvider);
    await _reveal(tester, find.text(l10n.librarySectionGestures));
    await _reveal(tester, find.text('Play song').first);
    await tester.tap(find.text('Play song').first);
    await tester.pumpAndSettle();
    expect(settings().librarySongTap, AppSettings.librarySongTapPlay);

    expect(settings().swipeToQueue, isTrue);
    await _reveal(tester, find.text(l10n.swipeToQueue));
    await tester.tap(find.text(l10n.swipeToQueue));
    await tester.pumpAndSettle();
    expect(settings().swipeToQueue, isFalse);
  });

  testWidgets('the tools keep duplicates first and Clear Library apart', (
    tester,
  ) async {
    final container = await _pump(tester);
    final marks = container.read(settingsProvider).localLibraryShowDuplicates;
    await _reveal(tester, find.text(l10n.libraryShowDuplicateIndicator));
    await tester.tap(find.text(l10n.libraryShowDuplicateIndicator));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).localLibraryShowDuplicates, !marks);

    final clear = find.byWidgetPredicate(
      (widget) => widget is SettingsItem && widget.title == l10n.libraryClear,
    );
    await _reveal(tester, clear);
    expect(
      find.descendant(
        of: find
            .ancestor(of: clear, matching: find.byType(SettingsGroup))
            .first,
        matching: find.byType(SettingsItem),
      ),
      findsOneWidget,
    );
    final error = Theme.of(tester.element(clear)).colorScheme.error;
    final row = tester.widget<SettingsItem>(clear);
    expect((row.titleColor, row.iconColor), (error, error));
    // It still asks first, with a confirm unlike Cancel.
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(find.text(l10n.dialogCancel), findsOneWidget);
    await tester.tap(find.text(l10n.dialogCancel));
    await tester.pumpAndSettle();
  });

  testWidgets('the library tools hide while the library is off', (
    tester,
  ) async {
    await _pump(
      tester,
      settings: const AppSettings(),
      size: const Size(390, 4000),
    );
    final duplicates = find.text(l10n.libraryReviewDuplicates);
    expect(duplicates, findsOneWidget);
    expect(
      tester.getTopLeft(duplicates).dy,
      greaterThan(tester.getTopLeft(find.text(l10n.librarySectionTools)).dy),
    );
    for (final title in toolRows) {
      if (title == l10n.libraryReviewDuplicates) continue;
      expect(find.text(title), findsNothing, reason: title);
    }
  });

  testWidgets('Mornye keeps the single Local Library page on a phone', (
    tester,
  ) async {
    await _pump(tester, mornye: true);
    // Its summary stays the decorated card, outside any group.
    expect(
      find.ancestor(of: find.text('120'), matching: find.byType(SettingsGroup)),
      findsNothing,
    );
    expect(find.byType(SettingsPreviewRow), findsNothing);
    for (final title in [
      l10n.libraryDefaultView,
      l10n.libraryAutoScan,
      l10n.libraryForceFullScan,
      l10n.libraryClear,
    ]) {
      await tester.scrollUntilVisible(
        find.text(title),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(title), findsOneWidget, reason: title);
    }
    expect(find.byType(SettingsInfoCard, skipOffstage: false), findsOneWidget);
  });

  testWidgets('a Material computer has no queue swipe', (tester) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await _pump(tester, size: const Size(1280, 4000));
    expect(find.text(l10n.libraryDefaultView), findsOneWidget);
    expect(find.text(l10n.swipeToQueue), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
