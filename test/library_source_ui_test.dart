import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/library_source.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_search_provider.dart';
import 'package:mornye/providers/library_source_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/mornye_library_screen.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/library_source_options.dart';
import 'package:mornye/widgets/library_source_note.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/empty_library_lyrics.dart';
import 'support/tooltip_finder.dart';

class _Settings extends SettingsNotifier {
  _Settings({this.scanning = true});

  final bool scanning;

  @override
  AppSettings build() => AppSettings(localLibraryEnabled: scanning);
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Library extends LocalLibraryNotifier {
  _Library(this.folders);

  final List<LocalLibrarySource> folders;

  /// How often the folder list was loaded.
  static int builds = 0;

  @override
  LocalLibraryState build() {
    builds++;
    return LocalLibraryState(sources: folders);
  }

  void setFolders(List<LocalLibrarySource> next) =>
      state = state.copyWith(sources: next);
}

const _home = LocalLibrarySource(
  id: 'home',
  path: '/music/home',
  displayName: 'Home',
);
const _studio = LocalLibrarySource(
  id: 'studio',
  path: '/music/studio',
  displayName: 'Studio',
);
const _shelf = LocalLibrarySource(
  id: 'shelf',
  path: 'network://shelf/music',
  displayName: 'Shelf',
  available: false,
);
const _off = LocalLibrarySource(
  id: 'off',
  path: '/music/off',
  displayName: 'Switched off',
  enabled: false,
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _Library.builds = 0;
  });
  tearDown(() => debugDesktopPlatformOverride = null);

  ProviderContainer scope(
    List<LocalLibrarySource> folders, {
    bool scanning = true,
    void Function(LibraryBrowseRequest request)? onBrowse,
    void Function(LibrarySearchRequest request)? onSearch,
  }) {
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(() => _Settings(scanning: scanning)),
        downloadHistoryProvider.overrideWith(_History.new),
        localLibraryProvider.overrideWith(() => _Library(folders)),
        libraryBrowsePageLoaderProvider.overrideWithValue((page) async {
          onBrowse?.call(page.browse);
          return const LibraryBrowsePage([
            LibraryBrowseEntry(
              source: 'local',
              key: 'entry',
              name: 'Entry',
              artist: 'Entry',
              samplePath: '',
              trackCount: 2,
            ),
          ]);
        }),
        ...emptyLibraryLyrics,
        librarySearchProvider.overrideWith((ref, request) async {
          onSearch?.call(request);
          return [];
        }),
        libraryTypoSearchProvider.overrideWith((ref, request) async => []),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Widget app(ProviderContainer container, Widget home) =>
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: home),
        ),
      );

  Future<List<LibrarySourceOption>> options(
    WidgetTester tester,
    ProviderContainer container,
  ) async {
    late List<LibrarySourceOption> listed;
    await tester.pumpWidget(
      app(
        container,
        Consumer(
          builder: (context, ref, _) {
            listed = watchLibrarySourceOptions(context, ref);
            return const SizedBox();
          },
        ),
      ),
    );
    return listed;
  }

  testWidgets('folders are offered once there is more than one', (
    tester,
  ) async {
    final container = scope(const [_home, _off]);
    var listed = await options(tester, container);
    final l10n = AppLocalizations.of(tester.element(find.byType(SizedBox)));
    // One folder is what Local already shows.
    expect(
      [for (final option in listed) option.value],
      [
        null,
        LibrarySource.onDevice,
        LibrarySource.downloaded,
        LibrarySource.local,
      ],
    );
    expect(listed.first.label, l10n.librarySourceAll);

    (container.read(localLibraryProvider.notifier) as _Library).setFolders(
      const [_home, _studio, _shelf, _off],
    );
    await tester.pump();
    listed = await options(tester, container);
    final folders = [
      for (final option in listed)
        if (option.folder) option,
    ];
    expect(
      [for (final option in folders) option.value],
      ['folder:home', 'folder:studio', 'folder:shelf'],
    );
    expect(
      [for (final option in folders) option.available],
      [true, true, false],
    );
    expect(librarySourceOptionText(l10n, folders[1]), 'Studio');
    expect(librarySourceOptionText(l10n, folders[2]), 'Shelf (not available)');
    expect(librarySourceLabel(listed, 'folder:studio'), 'Studio');
    expect(librarySourceLabel(listed, 'folder:gone'), isNull);
  });

  testWidgets('no folder is offered while scanning is off', (tester) async {
    final container = scope(const [_home, _studio], scanning: false);
    final listed = await options(tester, container);
    expect(listed.any((option) => option.folder), isFalse);
  });

  testWidgets('the folder list stays unloaded while scanning is off', (
    tester,
  ) async {
    final container = scope(const [_home, _studio], scanning: false);
    final source = container.read(librarySourceProvider.notifier);
    late List<LibrarySourceOption> once;
    await tester.pumpWidget(
      app(
        container,
        Consumer(
          builder: (context, ref, _) {
            ref.watch(librarySourceProvider);
            watchLibrarySourceOptions(context, ref);
            once = readLibrarySourceOptions(context, ref);
            return const LibrarySourceNote();
          },
        ),
      ),
    );
    source.choose(LibrarySource.local);
    await tester.pump();
    expect(find.byKey(const ValueKey('library-source-note')), findsOneWidget);
    expect(once.any((option) => option.folder), isFalse);
    expect(_Library.builds, 0);

    // A folder cannot be shown without scanning, so it is not kept.
    source.choose('folder:studio');
    await tester.pump();
    expect(container.read(librarySourceProvider), isNull);
    expect(_Library.builds, 0);
  });

  test('the choice lasts until its folder goes', () {
    final container = scope(const [_home, _studio]);
    final library = container.read(localLibraryProvider.notifier) as _Library;
    final source = container.read(librarySourceProvider.notifier);
    final seen = <String?>[];
    container.listen(librarySourceProvider, (_, next) => seen.add(next));

    expect(container.read(librarySourceProvider), isNull);
    source.choose(LibrarySource.onDevice);
    expect(container.read(librarySourceProvider), LibrarySource.onDevice);
    source.choose('folder:studio');
    expect(container.read(librarySourceProvider), 'folder:studio');

    // A folder that is away keeps the choice for when it returns.
    library.setFolders([
      _home,
      const LocalLibrarySource(
        id: 'studio',
        path: '/music/studio',
        displayName: 'Studio',
        available: false,
      ),
    ]);
    expect(container.read(librarySourceProvider), 'folder:studio');

    library.setFolders(const [_home]);
    expect(container.read(librarySourceProvider), isNull);
    // Added again, the folder is shown again.
    library.setFolders(const [_home, _studio]);
    expect(container.read(librarySourceProvider), 'folder:studio');
    source.choose(null);
    expect(container.read(librarySourceProvider), isNull);
    expect(seen, [
      LibrarySource.onDevice,
      'folder:studio',
      null,
      'folder:studio',
      null,
    ]);
  });

  testWidgets('the note names the source and gives the Library back', (
    tester,
  ) async {
    final container = scope(const [_home, _studio]);
    await tester.pumpWidget(app(container, const LibrarySourceNote()));
    expect(find.byKey(const ValueKey('library-source-note')), findsNothing);

    container.read(librarySourceProvider.notifier).choose('folder:studio');
    await tester.pumpAndSettle();
    expect(find.text('Showing: Studio'), findsOneWidget);
    container
        .read(librarySourceProvider.notifier)
        .choose(LibrarySource.downloaded);
    await tester.pumpAndSettle();
    expect(find.text('Showing: Downloaded'), findsOneWidget);

    final note = find.byType(LibrarySourceNote);
    final open = tester.getSize(note).height;
    await tester.tap(find.text('Show all'));
    await tester.pump();
    expect(container.read(librarySourceProvider), isNull);
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getSize(note).height, inExclusiveRange(0, open));
    await tester.pumpAndSettle();
    expect(tester.getSize(note).height, 0);
    expect(find.byKey(const ValueKey('library-source-note')), findsNothing);
  });

  for (final desktop in [false, true]) {
    testWidgets('Albums choose the source and Artists follow '
        '(desktop: $desktop)', (tester) async {
      debugDesktopPlatformOverride = desktop;
      tester.view.physicalSize = desktop
          ? const Size(1200, 900)
          : const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final browses = <LibraryBrowseRequest>[];
      final container = scope(const [
        _home,
        _studio,
        _shelf,
      ], onBrowse: browses.add);
      Widget page(MornyeLibraryPage page, {String? artist}) => app(
        container,
        MornyeLibraryScreen(
          key: ValueKey((page, artist)),
          page: page,
          artist: artist,
          onOpenSection: (_) {},
        ),
      );

      await tester.pumpWidget(page(MornyeLibraryPage.albums));
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(MornyeLibraryScreen)),
      );
      expect(browses.last.source, isNull);
      Badge badge() => tester.widget<Badge>(
        find.descendant(
          of: findByTooltip(l10n.libraryFilterTitle),
          matching: find.byType(Badge),
        ),
      );
      expect(badge().isLabelVisible, isFalse);

      Future<void> choose(String label) async {
        await tester.tap(findByTooltip(l10n.libraryFilterTitle));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      // The folder that is away is listed and cannot be chosen.
      await tester.tap(findByTooltip(l10n.libraryFilterTitle));
      await tester.pumpAndSettle();
      expect(find.text(l10n.librarySourceAll), findsOneWidget);
      expect(
        find.text(l10n.libraryFilterSource),
        desktop ? findsNothing : findsOneWidget,
      );
      if (desktop) {
        await tester.tap(find.text(l10n.librarySourceUnavailable('Shelf')));
      } else {
        expect(find.text(l10n.librarySourceNotAvailable), findsOneWidget);
        await tester.tap(find.text('Shelf'));
      }
      await tester.pumpAndSettle();
      expect(container.read(librarySourceProvider), isNull);
      if (find.text('Studio').evaluate().isEmpty) {
        await tester.tap(findByTooltip(l10n.libraryFilterTitle));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Studio').last);
      await tester.pumpAndSettle();
      expect(container.read(librarySourceProvider), 'folder:studio');
      expect(browses.last.artists, isFalse);
      expect(browses.last.source, 'folder:studio');
      expect(badge().isLabelVisible, isTrue);

      // The albums to show are still chosen from the same button.
      await choose(l10n.libraryFilterIncompleteAlbums);
      expect(browses.last.completeness, isNotNull);
      expect(browses.last.source, 'folder:studio');

      await tester.pumpWidget(page(MornyeLibraryPage.artists));
      await tester.pumpAndSettle();
      expect(browses.last.artists, isTrue);
      expect(browses.last.source, 'folder:studio');
      expect(find.text(l10n.librarySourceShowing('Studio')), findsOneWidget);

      // An artist's own albums are listed whole.
      await tester.pumpWidget(page(MornyeLibraryPage.albums, artist: 'Entry'));
      await tester.pumpAndSettle();
      expect(browses.last.artist, 'Entry');
      expect(browses.last.source, isNull);

      await tester.pumpWidget(page(MornyeLibraryPage.artists));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.librarySourceShowAll));
      await tester.pumpAndSettle();
      expect(browses.last.artists, isTrue);
      expect(browses.last.source, isNull);
      expect(find.byKey(const ValueKey('library-source-note')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the Library search follows the source', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final searches = <LibrarySearchRequest>[];
    final browses = <LibraryBrowseRequest>[];
    final container = scope(
      const [_home, _studio],
      onBrowse: browses.add,
      onSearch: searches.add,
    );
    container
        .read(librarySourceProvider.notifier)
        .choose(LibrarySource.onDevice);
    await tester.pumpWidget(
      app(container, MornyeLibraryScreen(onOpenSection: (_) {})),
    );
    await tester.pumpAndSettle();
    // Recently Added on the overview is not narrowed.
    expect(browses.last.source, isNull);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(MornyeLibraryScreen)),
    );

    await tester.tap(findByTooltip(l10n.librarySearchHint));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'green lilac');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(searches, isNotEmpty);
    expect(
      searches.every((request) => request.source == LibrarySource.onDevice),
      isTrue,
    );
    expect(find.byKey(const ValueKey('library-source-note')), findsOneWidget);

    searches.clear();
    await tester.tap(find.text(l10n.librarySourceShowAll));
    await tester.pumpAndSettle();
    expect(searches, isNotEmpty);
    expect(searches.every((request) => request.source == null), isTrue);
    expect(tester.takeException(), isNull);
  });
}
