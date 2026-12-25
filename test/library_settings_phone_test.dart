import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/album_track_time.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/library_settings_page.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/settings_category_row.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_library.dart';

import 'support/page_back.dart';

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

  void setCount(int count) => state = state.copyWith(totalCount: count);

  void addFolder(int trackCount) => state = state.copyWith(
    totalCount: state.totalCount + trackCount,
    sources: [
      ...state.sources,
      LocalLibrarySource(
        id: 'card',
        path: '/card',
        displayName: 'Card',
        trackCount: trackCount,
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

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget page, {
  bool mornye = false,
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
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

T _preview<T extends Widget>(WidgetTester tester) =>
    tester.widget<T>(find.byType(T, skipOffstage: false));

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
  String partTitle(LibrarySettingsSection section) => switch (section) {
    LibrarySettingsSection.display => l10n.librarySectionDisplayGestures,
    LibrarySettingsSection.tools => l10n.librarySectionTools,
  };

  for (final label in labels) {
    for (final on in [false, true]) {
      testWidgets('a search for "$label" lands on it (library on: $on)', (
        tester,
      ) async {
        // Search shows a row even while the library is off.
        await _pump(
          tester,
          SettingsSearchHighlightScope(
            targetLabel: label,
            child: const LibrarySettingsPage(),
          ),
          settings: AppSettings(localLibraryEnabled: on),
        );
        // With the library off, Review duplicates stands on the page itself.
        final section = !on && label == l10n.libraryReviewDuplicates
            ? null
            : librarySectionFor(l10n, label);
        expect(
          find.text(section == null ? l10n.libraryTitle : partTitle(section)),
          findsWidgets,
        );
        final found = find.text(label);
        expect(found, findsWidgets);
        final rect = tester.getRect(found.first);
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.bottom, lessThanOrEqualTo(_phone.height));
      });
    }
  }

  testWidgets('the page shows its folders only while the library is on', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      const LibrarySettingsPage(),
      settings: const AppSettings(),
    );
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
    // Tools would hold Review duplicates alone, so that row stands here.
    expect(find.byType(SettingsCategoryRow), findsOneWidget);
    expect(find.text(l10n.librarySectionTools), findsNothing);
    await _reveal(tester, find.text(l10n.libraryReviewDuplicates));
    // No caption block: the about text is a plain note, not a card.
    expect(find.byType(SettingsInfoCard), findsNothing);

    await tester.scrollUntilVisible(
      find.text(l10n.libraryEnableLocalLibrary),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text(l10n.libraryEnableLocalLibrary));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).localLibraryEnabled, isTrue);
    for (final title in folderRows) {
      await tester.scrollUntilVisible(
        find.text(title),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(title), findsOneWidget, reason: title);
    }
    await _reveal(tester, find.text(l10n.librarySectionTools));
    expect(find.byType(SettingsCategoryRow), findsNWidgets(2));
    expect(find.text(l10n.libraryReviewDuplicates), findsNothing);
    // Auto Scan is a plain row with the folders: the landing draws nothing.
    expect(find.byType(SettingsPreviewRow), findsNothing);
  });

  testWidgets('every part opens its page and comes back', (tester) async {
    await _pump(tester, const LibrarySettingsPage());
    for (final section in LibrarySettingsSection.values) {
      final row = find.widgetWithText(SettingsCategoryRow, partTitle(section));
      final page = find.byWidgetPredicate(
        (widget) => widget is LibrarySettingsPage && widget.section == section,
        skipOffstage: false,
      );
      await _reveal(tester, row);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(page, findsOneWidget, reason: partTitle(section));
      await pageBack(tester);
      await tester.pumpAndSettle();
      expect(page, findsNothing, reason: partTitle(section));
    }
  });

  testWidgets('the Display drawings follow their settings', (tester) async {
    final container = await _pump(
      tester,
      const LibrarySettingsPage(section: LibrarySettingsSection.display),
      settings: const AppSettings(
        localLibraryEnabled: true,
        historyFilterMode: 'genres',
      ),
    );
    final settings = container.read(settingsProvider.notifier);
    // Last used draws the view the Library left off on.
    expect(_preview<LibraryOpenViewPreview>(tester).view, 'genres');
    settings.setDefaultLibraryView('singles');
    await tester.pumpAndSettle();
    expect(_preview<LibraryOpenViewPreview>(tester).view, 'singles');

    // The song labels come from the Library's own formatting.
    settings.setLibraryQualityLabelMode(
      AppSettings.libraryQualityLabelBitDepth,
    );
    await tester.pumpAndSettle();
    expect(find.text('24-bit/96 kHz'), findsOneWidget);
    expect(find.text('MP3 320 kbps'), findsOneWidget);

    await tester.tap(find.text(l10n.albumTrackFormatSetting));
    await tester.pumpAndSettle();
    expect(_preview<AlbumRowPreview>(tester).showFormat, isTrue);
    final time = find.descendant(
      of: find.byType(SettingsSegmentedRow),
      matching: find.text('03:46'),
    );
    await _reveal(tester, time.first);
    await tester.tap(time.first);
    await tester.pumpAndSettle();
    expect(_preview<AlbumRowPreview>(tester).time, AlbumTrackTime.padded);
    expect(
      find.descendant(
        of: find.byType(AlbumRowPreview),
        matching: find.text('03:46'),
      ),
      findsWidgets,
    );

    await _reveal(tester, find.text(l10n.libraryArtistPictures));
    await tester.tap(find.text(l10n.libraryArtistPictures));
    await tester.pumpAndSettle();
    expect(_preview<ArtistPicturesPreview>(tester).on, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the tap and swipe drawings follow their settings', (
    tester,
  ) async {
    await _pump(
      tester,
      const LibrarySettingsPage(section: LibrarySettingsSection.display),
    );
    // One page: the display rows, then a labelled group for tap and swipe.
    expect(find.text(l10n.librarySectionDisplay), findsOneWidget);
    await _reveal(tester, find.text(l10n.librarySectionGestures));
    expect(
      tester.getTopLeft(find.text(l10n.libraryArtistPictures)).dy,
      lessThan(tester.getTopLeft(find.text(l10n.librarySectionGestures)).dy),
    );
    expect(_preview<SongTapPreview>(tester).plays, isFalse);
    await _reveal(tester, find.text('Play song').first);
    await tester.tap(find.text('Play song').first);
    await tester.pumpAndSettle();
    expect(_preview<SongTapPreview>(tester).plays, isTrue);

    expect(_preview<QueueSwipePreview>(tester).on, isTrue);
    await _reveal(tester, find.text(l10n.swipeToQueue));
    await tester.tap(find.text(l10n.swipeToQueue));
    await tester.pumpAndSettle();
    expect(_preview<QueueSwipePreview>(tester).on, isFalse);
  });

  testWidgets('Tools keeps duplicates first and Clear Library apart', (
    tester,
  ) async {
    await _pump(
      tester,
      const LibrarySettingsPage(section: LibrarySettingsSection.tools),
    );
    expect(_preview<InLibraryMarkPreview>(tester).on, isTrue);
    await tester.tap(find.text(l10n.libraryShowDuplicateIndicator));
    await tester.pumpAndSettle();
    expect(_preview<InLibraryMarkPreview>(tester).on, isFalse);

    final clear = find.byWidgetPredicate(
      (widget) => widget is SettingsItem && widget.title == l10n.libraryClear,
    );
    await _reveal(tester, clear);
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

  testWidgets('Tools hides the library tools while the library is off', (
    tester,
  ) async {
    await _pump(
      tester,
      const LibrarySettingsPage(section: LibrarySettingsSection.tools),
      settings: const AppSettings(),
    );
    expect(find.text(l10n.libraryReviewDuplicates), findsOneWidget);
    for (final title in [
      l10n.libraryShowDuplicateIndicator,
      l10n.libraryForceFullScan,
      l10n.libraryCleanupMissingFiles,
      l10n.libraryClear,
    ]) {
      expect(find.text(title), findsNothing, reason: title);
    }
    expect(find.byType(InLibraryMarkPreview), findsNothing);
  });

  testWidgets('the summary count rolls to a new size on a phone', (
    tester,
  ) async {
    final container = await _pump(tester, const LibrarySettingsPage());
    expect(find.text('120'), findsOneWidget);
    (container.read(localLibraryProvider.notifier) as _Library).setCount(240);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('240'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('240'), findsOneWidget);
  });

  testWidgets('a phone states the library in a group box, without a bar of '
      'unnamed folder shares', (tester) async {
    final container = await _pump(tester, const LibrarySettingsPage());
    final box = find.ancestor(
      of: find.text('120'),
      matching: find.byType(SettingsGroup),
    );
    expect(box, findsOneWidget);
    expect(find.byType(StorageShareBar), findsNothing);

    // The folders are listed on another page, so a bar here names nothing.
    (container.read(localLibraryProvider.notifier) as _Library).addFolder(40);
    await tester.pumpAndSettle();
    expect(find.byType(StorageShareBar), findsNothing);
  });

  testWidgets('Mornye keeps the single Local Library page on a phone', (
    tester,
  ) async {
    await _pump(tester, const LibrarySettingsPage(), mornye: true);
    // Its summary stays the decorated card, outside any group.
    expect(
      find.ancestor(of: find.text('120'), matching: find.byType(SettingsGroup)),
      findsNothing,
    );
    expect(find.byType(SettingsCategoryRow), findsNothing);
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

  testWidgets('a Material tablet lists the parts, drawings above their rows', (
    tester,
  ) async {
    const tablet = Size(1200, 1600);
    await _pump(tester, const LibrarySettingsPage(), size: tablet);
    expect(find.byType(SettingsCategoryRow), findsNWidgets(2));
    expect(
      find.ancestor(of: find.text('120'), matching: find.byType(SettingsGroup)),
      findsOneWidget,
    );
    expect(find.byType(StorageShareBar), findsNothing);

    // Each drawing heads its group, centred and no wider than the cap.
    void expectLeads(Type drawing, Finder row) {
      final rect = tester.getRect(find.byType(drawing));
      final group = find
          .ancestor(
            of: find.byType(drawing),
            matching: find.byType(SettingsGroup),
          )
          .first;
      expect(find.descendant(of: group, matching: row), findsOneWidget);
      expect(rect.bottom, lessThan(tester.getRect(row).top));
      expect(rect.width, lessThanOrEqualTo(settingsDrawingMaxWidth));
      expect(
        rect.center.dx,
        moreOrLessEquals(tester.getRect(group).center.dx, epsilon: 1),
      );
    }

    await _pump(
      tester,
      const LibrarySettingsPage(section: LibrarySettingsSection.display),
      size: tablet,
    );
    expectLeads(LibraryOpenViewPreview, find.text(l10n.libraryDefaultView));

    // A drawing in a reveal heads its rows while it shows.
    await _pump(
      tester,
      const LibrarySettingsPage(section: LibrarySettingsSection.tools),
      size: tablet,
    );
    expect(find.byType(InLibraryMarkPreview), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Material computer lists the parts without the queue swipe', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await _pump(
      tester,
      const LibrarySettingsPage(section: LibrarySettingsSection.display),
      size: const Size(1280, 1600),
    );
    expect(find.byType(LibraryOpenViewPreview), findsOneWidget);
    expect(find.text(l10n.swipeToQueue), findsNothing);
    expect(find.byType(QueueSwipePreview), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
