import 'dart:async';
import 'dart:ui' show GestureSettings;

import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassBackdropGroup;
import 'package:material_3_expressive/material_3_expressive.dart'
    show M3EButton, M3EButtonGroup, M3EButtonGroupType;
import 'package:mornye/controllers/clickable_metadata.dart'
    show ClickableArtistName;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/album_gap_fill_provider.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/services/album_gap_fill.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/folder_playlists_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_counts_provider.dart';
import 'package:mornye/providers/library_genres_provider.dart';
import 'package:mornye/providers/library_search_provider.dart';
import 'package:mornye/providers/library_source_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/library_mix_screen.dart';
import 'package:mornye/screens/library_tracks_folder_screen.dart';
import 'package:mornye/screens/playlist_order_page.dart';
import 'package:mornye/screens/queue_tab.dart';
import 'package:mornye/services/folder_playlists.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_search.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/routes/material_card_route.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/library_sort_order.dart';
import 'package:mornye/widgets/album_detail_header.dart'
    show MornyeActionCapsule;
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/mornye_song_list.dart';
import 'package:mornye/widgets/animated_library_sliver_grid.dart';
import 'package:mornye/widgets/cover_restack.dart';
import 'package:mornye/widgets/error_card.dart' show StateBadge;
import 'package:mornye/widgets/desktop/desktop_album_grid.dart';
import 'package:mornye/widgets/genre_card.dart';
import 'package:mornye/widgets/library_directory_view.dart';
import 'package:mornye/widgets/library_fast_scroller.dart';
import 'package:mornye/widgets/library_track_selection_bar.dart';
import 'package:mornye/widgets/library_view_toggle.dart';
import 'package:mornye/widgets/motion/fold_away.dart';
import 'package:mornye/widgets/search_tools_row.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:mornye/widgets/settings_form_choice.dart'
    show SettingsFormPopUp;
import 'package:mornye/widgets/settings_group.dart' show settingsGroupColor;
import 'package:mornye/widgets/song_row_tap.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/empty_library_lyrics.dart';
import 'support/library_playback_recorder.dart';
import 'support/library_widget.dart';
import 'support/page_back.dart';
import 'support/pump_frames.dart';
import 'support/scroll_rebuilds.dart';
import 'support/tooltip_finder.dart';

class _Settings extends SettingsNotifier {
  _Settings(this.initial);

  final AppSettings? initial;

  // The Rewind banner animates for as long as it is shown; keep it off so
  // the page settles.
  @override
  AppSettings build() =>
      initial ??
      const AppSettings(
        defaultLibraryView: 'all',
        historyViewMode: 'list',
        listeningStatisticsEnabled: false,
      );
}

/// Downloaded songs added on [dates]. With a queue item present and the
/// database page empty, the Library renders this in-memory snapshot.
class _History extends DownloadHistoryNotifier {
  _History(this.dates, this.artists);

  final List<DateTime> dates;
  final List<String> artists;

  @override
  DownloadHistoryState build() => DownloadHistoryState(
    items: [
      for (final (index, date) in dates.indexed)
        DownloadHistoryItem(
          id: 'song-$index',
          trackName: 'Song $index',
          artistName: artists[index % artists.length],
          albumName: 'Album $index',
          filePath: '/music/song-$index.flac',
          service: 'example-provider',
          downloadedAt: date,
        ),
    ],
    totalCount: dates.length,
  );
}

class _Collections extends LibraryCollectionsNotifier {
  _Collections(this.playlists, [this.loved = const []]);

  final List<UserPlaylistCollection> playlists;
  final List<CollectionTrackEntry> loved;

  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    playlists: playlists,
    loved: loved,
  );
}

/// The Library's page switch: pills on Material, tabs on Mornye. A wide
/// pill's label carries its count, so look labels up as text it contains.
final _libraryPages = find.byWidgetPredicate(
  (widget) =>
      widget is TabBar || widget.key == const ValueKey('library-page-pills'),
);

/// A song or album of the Material Library's covers, with its name.
bool _isCoverCell(Widget widget) =>
    widget.runtimeType.toString() == '_CoverCell';

/// The fill Library page pill [index] paints under its label, as ARGB. The
/// pills are a choice group, so each pill paints its own fill first.
int? _pagePillFill(WidgetTester tester, int index) {
  int? fill;
  expect(
    tester.renderObject(find.byKey(ValueKey('library-page-pill-$index'))),
    paints..everything((method, arguments) {
      if (method == #drawPath) {
        fill ??= (arguments[1] as Paint).color.toARGB32();
      }
      return true;
    }),
  );
  return fill;
}

void main() {
  final queries = <String>[];
  final albumRows = <List<Object?>>[];

  setUp(() {
    queries.clear();
    albumRows.clear();
  });
  setUpLibraryWidget(
    query: (sql, _) {
      queries.add(sql);
      if (sql.trimLeft().startsWith('SELECT *') &&
          sql.contains('sample_file_path') &&
          sql.contains('AS queue_source')) {
        return {
          'columns': [
            'queue_source',
            'album_key',
            'album_name',
            'artist_name',
            'track_count',
            'sort_added',
            'sample_file_path',
            'sort_release',
          ],
          'rows': albumRows,
        };
      }
      return null;
    },
  );

  Future<void> pumpLibrary(
    WidgetTester tester, {
    bool desktop = false,
    bool mornye = false,
    bool reduceMotion = false,
    List<DateTime>? dates,
    List<String> artists = const ['Artist'],
    List<UserPlaylistCollection> playlists = const [],
    List<CollectionTrackEntry> loved = const [],
    bool withQueueItem = true,
    List<DownloadItem> pendingDownloads = const [],
    String? librarySection,
    List<Override> overrides = const [],
    Size size = const Size(1280, 900),
    AppSettings? settings,
    LocalLibraryState? local,
    ValueNotifier<bool>? style,
  }) async {
    // Whether the Mornye style is on; a test may change it while it runs.
    final mornyeStyle = style ?? ValueNotifier(mornye);
    if (style == null) addTearDown(mornyeStyle.dispose);
    final preferences = await SharedPreferences.getInstance();
    debugDesktopPlatformOverride = desktop;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final queue = [if (withQueueItem) completedLibraryDownload()];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // These tests play songs with a tap on the row.
          librarySongTapPlaysProvider.overrideWithValue(true),
          settingsProvider.overrideWith(
            () => _Settings(
              settings ??
                  (hasPersistedAppSettings(preferences)
                      ? loadBootstrapSettings(preferences)
                      : null),
            ),
          ),
          downloadHistoryProvider.overrideWith(
            () => _History(dates ?? [DateTime(2026, 1, 10)], artists),
          ),
          ...librarySources(
            local: local,
            collections: () => _Collections(playlists, loved),
          ),
          downloadQueueLookupProvider.overrideWith(
            (ref) =>
                DownloadQueueLookup.fromItems([...queue, ...pendingDownloads]),
          ),
          ...overrides,
        ],
        child: ValueListenableBuilder<bool>(
          valueListenable: mornyeStyle,
          builder: (context, styleMornye, _) => MaterialApp(
            theme: styleMornye
                ? MornyeTheme.build(Brightness.light)
                : AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: reduceMotion),
              child: child!,
            ),
            // Mornye opens Songs as a section page from its Library root.
            home: Scaffold(
              body: QueueTab(
                librarySection: librarySection ?? (mornye ? 'all' : null),
              ),
            ),
          ),
        ),
      ),
    );
    // A loading indicator spins while the database page is pending, so the
    // page never settles; pump for a bounded time instead.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  AppLocalizations l10nOf(WidgetTester tester) =>
      AppLocalizations.of(tester.element(find.byType(QueueTab)));

  /// Opens the Songs menu of a Mornye phone and the sheet behind it.
  Future<void> openMoreFilters(WidgetTester tester) async {
    final l10n = l10nOf(tester);
    await tester.tap(findByTooltip(l10n.libraryFilterTitle).hitTestable());
    await pumpFrames(tester);
    await tester.tap(find.text(l10n.mornyeMoreFilters));
    await pumpFrames(tester);
  }

  /// What opens the sort choices: Material's Sort tool, or the Filters disc
  /// of Mornye's toolbar on a computer. Sort has the name of the [current]
  /// order, Date Added when it is left out.
  Finder sortMenuButton(
    WidgetTester tester, {
    required bool desktop,
    required bool mornye,
    String? current,
  }) {
    final l10n = l10nOf(tester);
    if (desktop && mornye) {
      return findByTooltip(l10n.libraryFilterTitle).hitTestable();
    }
    return find.text(current ?? l10n.librarySortAddedNewest).hitTestable();
  }

  /// Opens the sort choices, which a Mornye phone keeps with its filters.
  Future<void> openSorts(
    WidgetTester tester, {
    required bool desktop,
    required bool mornye,
    String? current,
  }) async {
    if (mornye && !desktop) return openMoreFilters(tester);
    await tester.tap(
      sortMenuButton(
        tester,
        desktop: desktop,
        mornye: mornye,
        current: current,
      ),
    );
    await pumpFrames(tester, 10);
  }

  /// The name an order has on its row: "Title" of "Title (A-Z)".
  String sortName(String label) => splitLibrarySortLabel(label).name;

  /// Picks a sort choice in the open sheet, whose way Mornye's filters ask
  /// for apart: on a computer both are pop-ups of the filter form.
  Future<void> chooseSort(
    WidgetTester tester,
    String label, {
    required bool desktop,
    required bool mornye,
  }) async {
    final (:name, :way) = splitLibrarySortLabel(label);
    if (desktop && mornye) {
      final popUps = find.byWidgetPredicate(
        (widget) =>
            widget is SettingsFormPopUp &&
            widget.semanticLabel == l10nOf(tester).libraryFilterSort,
      );
      for (final (index, text) in [name, way!].indexed) {
        await tester.tap(popUps.at(index));
        await pumpFrames(tester, 10);
        await tester.tap(find.text(text).last);
        await pumpFrames(tester, 10);
      }
      return;
    }
    for (final text in [name, if (mornye) way!]) {
      final choice = find.text(text).last;
      await tester.ensureVisible(choice);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(choice);
      await tester.pump();
    }
  }

  Finder toolButton(String? tooltip, {String? label}) => find
      .byWidgetPredicate(
        (widget) =>
            widget is M3EButton &&
            (tooltip == null || widget.tooltip == tooltip) &&
            (label == null ||
                (widget.label is Text &&
                    (widget.label! as Text).data == label)),
      )
      .hitTestable();

  testWidgets('Mornye Songs keeps its rows as downloads join the queue', (
    tester,
  ) async {
    final pending = <DownloadItem>[];
    await pumpLibrary(
      tester,
      mornye: true,
      size: const Size(412, 915),
      dates: List.filled(90, DateTime(2026, 1, 12)),
      pendingDownloads: pending,
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(QueueTab)),
    );
    final completed = container
        .read(downloadQueueLookupProvider)
        .byItemId
        .values
        .single;
    final rows = find.byType(MornyeSongRow).evaluate().toSet();
    expect(rows, isNotEmpty);
    var rebuilds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (rows.contains(element)) rebuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    for (var i = 0; i < 3; i++) {
      pending.add(
        completed.copyWith(id: 'pending-$i', status: DownloadStatus.queued),
      );
      container.invalidate(downloadQueueLookupProvider);
      await tester.pump();
    }
    expect(
      container.read(downloadQueueLookupProvider).notCompletedItemIds,
      hasLength(3),
    );
    expect(rebuilds, 0);
  });

  for (final (view, mornye) in [
    ('grid', false),
    ('list', false),
    ('list', true),
  ]) {
    testWidgets('the Library $view keeps its songs when the bottom bar moves '
        '(Mornye: $mornye)', (tester) async {
      await pumpLibrary(
        tester,
        mornye: mornye,
        size: const Size(412, 915),
        dates: List.filled(90, DateTime(2026, 1, 12)),
        settings: AppSettings(
          defaultLibraryView: 'all',
          historyViewMode: view,
          listeningStatisticsEnabled: false,
        ),
      );
      bool isCard(Widget widget) => view == 'grid'
          ? _isCoverCell(widget)
          : mornye
          ? widget is MornyeSongRow
          : widget is TrackCard;
      expect(find.byWidgetPredicate(isCard), findsWidgets);
      var builds = 0;
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        if (isCard(element.widget)) builds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      for (final height in [80.0, 112.0, 144.0, 96.0, 0.0]) {
        tester.view.padding = FakeViewPadding(bottom: height);
        await tester.pump(const Duration(milliseconds: 16));
        final thumb = tester.widget<LibraryFastScroller>(
          find.byType(LibraryFastScroller),
        );
        expect(thumb.bottomPadding, height);
      }
      expect(builds, 0);

      await tester.longPress(find.text('Song 0').hitTestable());
      await pumpFrames(tester, 12);
      if (mornye) {
        await tester.tap(find.text(l10nOf(tester).mornyeSelectSong));
        await pumpFrames(tester);
      }
      final bar = find.byType(LibraryTrackSelectionBar);
      expect(bar, findsOneWidget);
      builds = 0;
      tester.view.padding = const FakeViewPadding(bottom: 88);
      await tester.pump();
      await tester.pump();
      expect(tester.widget<LibraryTrackSelectionBar>(bar).bottomPadding, 88);
      final selectedBuilds = builds;

      await tester.binding.handlePopRoute();
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(bar, findsNothing);
      builds = 0;
      tester.view.padding = const FakeViewPadding(bottom: 128);
      await tester.pump();
      expect((selectedBuilds, builds), (0, 0));
    });
  }

  testWidgets('Library keeps its tools and pills across the top of the grid', (
    tester,
  ) async {
    await pumpLibrary(
      tester,
      size: const Size(393, 807),
      dates: List.filled(120, DateTime(2026, 1, 12)),
      settings: const AppSettings(
        defaultLibraryView: 'all',
        historyViewMode: 'grid',
        listeningStatisticsEnabled: false,
      ),
    );
    final inner = tester
        .state<NestedScrollViewState>(find.byType(NestedScrollView))
        .innerController;
    final tools = find.byType(SearchToolsRow, skipOffstage: false);
    final pill = find.byKey(
      const ValueKey('library-page-pill-0'),
      skipOffstage: false,
    );
    final row = tester.widget(tools);
    final songs = tester.widget(pill);
    for (final offset in [1200.0, 0.0, 600.0, 0.0]) {
      inner.jumpTo(offset);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(inner.offset, offset);
      expect(tester.widget(tools), same(row));
      expect(tester.widget(pill), same(songs));
    }
  });

  testWidgets('fast grid scrubbing builds only the cards in view', (
    tester,
  ) async {
    await pumpLibrary(
      tester,
      size: const Size(412, 915),
      dates: List.filled(300, DateTime(2026, 1, 12)),
      settings: const AppSettings(
        defaultLibraryView: 'all',
        historyViewMode: 'grid',
        listeningStatisticsEnabled: false,
      ),
    );
    final scroll = tester.state<NestedScrollViewState>(
      find.byType(NestedScrollView),
    );
    scroll.innerController.jumpTo(1200);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final thumb = find
        .descendant(
          of: find.byType(LibraryFastScroller),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is GestureDetector &&
                widget.onVerticalDragUpdate != null,
          ),
        )
        .hitTestable();
    final drag = await tester.startGesture(tester.getCenter(thumb));
    await drag.moveBy(const Offset(0, 24));
    await tester.pump();
    final cards = find.byWidgetPredicate(_isCoverCell);
    final cached = find.byWidgetPredicate(_isCoverCell, skipOffstage: false);
    final start = scroll.innerController.offset;
    for (var i = 0; i < 5; i++) {
      await drag.moveBy(const Offset(0, 64));
      await tester.pump(const Duration(milliseconds: 16));
      expect(cards, findsWidgets);
      expect(cached.evaluate().length, cards.evaluate().length);
    }
    final end = scroll.innerController.offset;
    expect(end - start, greaterThan(4000));
    final first = tester.element(cards.first);
    await drag.up();
    await tester.pump();
    expect(cached.evaluate().length, greaterThan(cards.evaluate().length));
    expect(tester.element(cards.first), same(first));
    expect(scroll.innerController.offset, end);
  });

  for (final mornye in [false, true]) {
    testWidgets(
      'a long jump with larger text reaches the same song as scrolling '
      '(Mornye: $mornye)',
      (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpLibrary(
          tester,
          mornye: mornye,
          size: const Size(540, 915),
          artists: const ['Artist', 'First artist, Second artist', '作曲家'],
          dates: List.generate(
            150,
            (index) => DateTime(2026, 12 - index ~/ 18),
          ),
        );
        final scroll = tester
            .state<NestedScrollViewState>(find.byType(NestedScrollView))
            .innerController;
        String titleOf(Widget row) =>
            row is MornyeSongRow ? row.title : (row as TrackCard).title;
        final first = find.byType(mornye ? MornyeSongRow : TrackCard).first;
        const target = 8130.25;
        scroll.jumpTo(target);
        await tester.pump();
        final title = titleOf(tester.widget(first));
        final position = tester.getTopLeft(first);
        // Overlapping steps lay out each intervening song with all controls.
        for (var y = 0.0; y < target; y += 650) {
          scroll.jumpTo(y);
          await tester.pump();
        }
        scroll.jumpTo(target);
        await tester.pump();
        expect(titleOf(tester.widget(first)), title);
        expect(tester.getTopLeft(first), position);
      },
    );

    testWidgets('the Library search button skips distant songs '
        '(Mornye: $mornye)', (tester) async {
      await pumpLibrary(
        tester,
        mornye: mornye,
        size: const Size(412, 915),
        dates: List.filled(300, DateTime(2026, 1, 12)),
      );
      final scroll = tester.state<NestedScrollViewState>(
        find.byType(NestedScrollView),
      );
      String titleOf(Widget row) =>
          row is MornyeSongRow ? row.title : (row as TrackCard).title;
      final type = mornye ? MornyeSongRow : TrackCard;
      final first = titleOf(tester.widget(find.byType(type).first));
      final covers = <String>{};
      final builtCards = <String>{};
      var artistRows = 0;
      final saved = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        saved?.call(element, builtOnce);
        final widget = element.widget;
        if (widget.runtimeType == type) builtCards.add(titleOf(widget));
        if (widget is ClickableArtistName && !builtOnce) artistRows++;
        if (widget is Hero && widget.tag.toString().startsWith('cover_lib_')) {
          covers.add(widget.tag.toString());
        }
      };
      addTearDown(() => debugOnRebuildDirtyWidget = saved);
      final cards = find.byType(type, skipOffstage: false);
      // Follow a long jump with a smaller one just beyond the cache.
      for (final offset in [12000.25, 13900.25]) {
        covers.clear();
        builtCards.clear();
        artistRows = 0;
        scroll.innerController.jumpTo(offset);
        await tester.pump();
        final retained = tester.widgetList(cards).toList();
        expect(retained.length, inInclusiveRange(1, 30));
        expect(covers.length, inInclusiveRange(1, retained.length + 1));
        expect(builtCards.length, inInclusiveRange(1, retained.length + 1));
        // All skipped songs credit the same artist. One layout is enough.
        // A Mornye row has no artist link.
        expect(
          artistRows,
          inInclusiveRange(mornye ? 0 : 1, retained.length + 2),
        );
        for (final card in retained.whereType<TrackCard>()) {
          expect(card.leading, isA<RestackCover>());
          expect(card.onTap, isNotNull);
        }
      }
      debugOnRebuildDirtyWidget = saved;
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(first), findsNothing);
      // Mornye's Songs has its field at the top and no button for it.
      if (mornye) return;

      final built = <String>{};
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        if (element.widget case TrackCard(:final title)) built.add(title);
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      await tester.tap(find.byKey(const ValueKey('library-search-action')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(seconds: 1));
      expect(scroll.outerController.offset, 0);
      expect(scroll.innerController.offset, 0);
      expect(find.text(first), findsOneWidget);
      expect(built, contains(first));
      expect(built.length, lessThan(25));

      // A second drag can resume inside the range measured before search.
      built.clear();
      scroll.innerController.jumpTo(8000.25);
      await tester.pump();
      expect(find.text(first), findsNothing);
      expect(built.length, inInclusiveRange(1, 24));
    });
  }

  testWidgets('Mornye shares toolbar glass without grouping scrolling songs', (
    tester,
  ) async {
    await pumpLibrary(tester, mornye: true);
    final buttons = find.descendant(
      of: find.byType(SliverAppBar),
      matching: find.byType(MornyeActionCapsule),
    );
    // Back stands alone, Filters and More share a capsule.
    expect(buttons, findsNWidgets(2));
    final back = tester.element(buttons.first);
    final liquid = GlassBackdropGroup.keyOf(back);
    final frosted = BackdropGroup.of(back);
    expect(liquid, isNotNull);
    expect(frosted, isNotNull);
    final song = tester.element(find.text('Song 0'));
    expect(GlassBackdropGroup.keyOf(song), isNull);
    expect(BackdropGroup.of(song), isNull);

    await tester.drag(find.text('Song 0'), const Offset(0, -300));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final actions = tester.element(buttons.last);
    expect(GlassBackdropGroup.keyOf(actions), same(liquid));
    expect(BackdropGroup.of(actions), same(frosted));
  });

  testWidgets('a Material phone playlist page grows out of its cell', (
    tester,
  ) async {
    final now = DateTime(2026);
    await pumpLibrary(
      tester,
      size: const Size(390, 844),
      dates: const [],
      withQueueItem: false,
      librarySection: 'playlists',
      playlists: [
        UserPlaylistCollection(
          id: 'remote-playlist',
          name: 'Example saved playlist',
          createdAt: now,
          updatedAt: now,
          tracks: const [],
        ),
      ],
    );
    await tester.tap(find.text('Example saved playlist'));
    await tester.pumpAndSettle();
    expect(
      ModalRoute.of(tester.element(find.byType(LibraryTracksFolderScreen))),
      isA<MaterialCardPageRoute<void>>(),
    );
  });

  for (final desktop in [false, true]) {
    for (final trackCount in <int?>[null, 0, 143]) {
      testWidgets(
        'Material opens Playlists without downloaded or local songs '
        '(desktop: $desktop, playlist tracks: $trackCount)',
        (tester) async {
          final now = DateTime(2026);
          await pumpLibrary(
            tester,
            desktop: desktop,
            dates: const [],
            withQueueItem: false,
            playlists: [
              if (trackCount != null)
                UserPlaylistCollection(
                  id: 'remote-playlist',
                  name: 'Example saved playlist',
                  createdAt: now,
                  updatedAt: now,
                  tracks: [
                    for (var i = 0; i < trackCount; i++)
                      CollectionTrackEntry(
                        key: 'example:$i',
                        addedAt: now,
                        track: Track(
                          id: 'example:$i',
                          name: 'Remote song $i',
                          artistName: 'Example Artist',
                          albumName: 'Example Album',
                          duration: 180,
                          source: 'example',
                        ),
                      ),
                  ],
                ),
            ],
          );
          final l10n = l10nOf(tester);
          final playlistsTab = find.descendant(
            of: _libraryPages,
            matching: find.textContaining(l10n.searchPlaylists),
          );
          expect(playlistsTab.hitTestable(), findsOneWidget);
          await tester.tap(playlistsTab);
          // Let the spatial spring finish before clicking inside the page.
          for (var i = 0; i < 40; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          // Without anything to list, the empty page offers it in words.
          expect(
            trackCount == null
                ? find.text(l10n.collectionCreatePlaylist)
                : toolButton(l10n.collectionCreatePlaylist),
            findsOneWidget,
          );
          if (trackCount != null) {
            expect(
              desktop
                  ? find.byType(AppSearchField)
                  : toolButton(l10n.mornyeSearch),
              findsOneWidget,
            );
            expect(find.text('Example saved playlist'), findsOneWidget);
            // Songs by name, as the list row of the same playlist says.
            expect(
              find.text(l10n.collectionPlaylistTracks(trackCount)),
              findsOneWidget,
            );
            await tester.tap(find.text('Example saved playlist'));
            for (var i = 0; i < 10; i++) {
              await tester.pump(const Duration(milliseconds: 50));
            }
            expect(
              tester
                  .widget<LibraryTracksFolderScreen>(
                    find.byType(LibraryTracksFolderScreen),
                  )
                  .playlistId,
              'remote-playlist',
            );
            if (trackCount > 0) {
              expect(find.text('Remote song 0'), findsOneWidget);
            }
          }
          expect(tester.takeException(), isNull);
        },
        variant: TargetPlatformVariant({
          desktop ? TargetPlatform.windows : TargetPlatform.android,
        }),
      );
    }

    testWidgets('a wide Material page joins its tools beside the named order, '
        'in one row with the pages (desktop: $desktop)', (tester) async {
      // A 10 inch tablet on its side leaves the page about 900.
      await pumpLibrary(
        tester,
        desktop: desktop,
        size: desktop ? const Size(1280, 900) : const Size(900, 660),
      );
      final l10n = l10nOf(tester);

      final groups = find.byType(M3EButtonGroup);
      expect(groups, findsOneWidget);
      final group = tester.widget<M3EButtonGroup>(groups);
      expect(group.type, M3EButtonGroupType.connected);
      // A computer has its search field in the bar.
      expect(group.actions.map((action) => action.tooltip), [
        if (!desktop) l10n.mornyeSearch,
        l10n.actionShuffle,
        l10n.libraryFilterTitle,
        l10n.appearanceHistoryViewGrid,
      ]);
      expect(group.actions.every((action) => action.label == null), isTrue);
      expect(group.selectedIndex, isNull);

      // A compact visual that keeps the 48dp touch target.
      expect(tester.getSize(groups).height, desktop ? 40 : 44);
      final filter = toolButton(l10n.libraryFilterTitle);
      final above = tester.getRect(filter).topCenter - const Offset(0, 1);
      expect(
        tester.hitTestOnBinding(above).path.map((entry) => entry.target),
        contains(tester.renderObject(filter)),
      );

      // The current order stays named, between the pages and the tools.
      final order = tester.getRect(
        find
            .text(
              desktop
                  ? l10n.librarySortAddedNewest
                  : l10n.libraryFilterSortLatest,
            )
            .hitTestable(),
      );
      final pages = tester.getRect(
        find.byKey(const ValueKey('library-page-pills')),
      );
      final tools = tester.getRect(groups);
      expect(order.left, greaterThan(pages.right));
      expect(order.right, lessThan(tools.left));
      expect(pages.center.dy, moreOrLessEquals(tools.center.dy, epsilon: 1));
      expect(order.center.dy, moreOrLessEquals(tools.center.dy, epsilon: 1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a narrow phone names the order by date in short', (
    tester,
  ) async {
    await pumpLibrary(tester, size: const Size(360, 760));
    final l10n = l10nOf(tester);
    expect(find.text(l10n.librarySortAddedNewest), findsNothing);
    await tester.tap(find.text(l10n.libraryFilterSortLatest).hitTestable());
    await pumpFrames(tester);
    // The choices have the room to say which date.
    expect(find.text(sortName(l10n.librarySortAddedNewest)), findsOneWidget);
    await tester.tap(find.text(sortName(l10n.librarySortModifiedNewest)));
    await pumpFrames(tester, 20);
    expect(find.text(l10n.libraryDateModified).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the desktop sort menu opens below its button when it fits', (
    tester,
  ) async {
    await pumpLibrary(tester, desktop: true);
    tester.view.physicalSize = const Size(1280, 1200);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final l10n = l10nOf(tester);
    final sort = find.text(l10n.librarySortAddedNewest).hitTestable();
    final sortRect = tester.getRect(sort);

    await tester.tap(sort);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final row = find.text(sortName(l10n.librarySortModifiedNewest));
    expect(row, findsOneWidget);
    // The menu shifts left to stay inside the window, so only its top is
    // tied to the button.
    expect(tester.getRect(row).top, greaterThanOrEqualTo(sortRect.bottom));
  });

  for (final desktop in [false, true]) {
    testWidgets('the sort choices name an order once and say how it runs '
        '(desktop: $desktop)', (tester) async {
      await pumpLibrary(tester, desktop: desktop);
      final l10n = l10nOf(tester);
      final added = sortName(l10n.librarySortAddedNewest);
      String mode() => ProviderScope.containerOf(
        tester.element(find.byType(QueueTab)),
      ).read(settingsProvider).historySortMode;

      for (final (label, arrow, next) in [
        (l10n.librarySortAddedNewest, Icons.arrow_downward, 'oldest'),
        (l10n.librarySortAddedOldest, Icons.arrow_upward, 'latest'),
      ]) {
        await openSorts(
          tester,
          desktop: desktop,
          mornye: false,
          current: label,
        );
        expect(find.text(added), findsOneWidget);
        expect(find.text(splitLibrarySortLabel(label).way!), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (widget) => widget is AppIcon && widget.icon == arrow,
          ),
          findsOneWidget,
        );
        await tester.tap(find.text(added));
        await pumpFrames(tester);
        expect(mode(), next);
      }
      expect(tester.takeException(), isNull);
    });

    for (final mornye in [false, true]) {
      testWidgets('title sort survives a fresh Library and settings scope '
          '(desktop: $desktop, Mornye: $mornye)', (tester) async {
        await pumpLibrary(tester, desktop: desktop, mornye: mornye);
        final l10n = l10nOf(tester);
        await openSorts(tester, desktop: desktop, mornye: mornye);
        await chooseSort(
          tester,
          l10n.searchSortTitleAZ,
          desktop: desktop,
          mornye: mornye,
        );
        if (mornye) {
          await tester.ensureVisible(find.text(l10n.libraryFilterApply));
          await tester.pump(const Duration(milliseconds: 300));
          await tester.tap(find.text(l10n.libraryFilterApply));
        }
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        final preferences = await SharedPreferences.getInstance();
        expect(loadBootstrapSettings(preferences).historySortMode, 'a-z');
        await tester.pumpWidget(const SizedBox.shrink());
        queries.clear();
        await pumpLibrary(tester, desktop: desktop, mornye: mornye);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(QueueTab)),
        );
        expect(container.read(settingsProvider).historySortMode, 'a-z');
        expect(
          queries.any((sql) => sql.contains('ORDER BY sort_track ASC')),
          isTrue,
        );
        if (!mornye) {
          expect(
            find.text(l10n.searchSortTitleAZ).hitTestable(),
            findsOneWidget,
          );
          expect(find.text(l10n.librarySortAddedNewest), findsNothing);
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('size sort applies from the Library menu '
          '(desktop: $desktop, Mornye: $mornye)', (tester) async {
        await pumpLibrary(tester, desktop: desktop, mornye: mornye);
        final l10n = l10nOf(tester);
        // The search field scrolls with the page over its plain background.
        expect(
          find.descendant(
            of: find.byType(AppSearchField),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );
        await openSorts(tester, desktop: desktop, mornye: mornye);
        if (!(mornye && desktop)) {
          expect(
            find.text(sortName(l10n.libraryFilterSortSizeLargest)),
            findsOneWidget,
          );
        }
        await chooseSort(
          tester,
          l10n.libraryFilterSortSizeLargest,
          desktop: desktop,
          mornye: mornye,
        );
        if (mornye) {
          await tester.ensureVisible(find.text(l10n.libraryFilterApply));
          await tester.tap(find.text(l10n.libraryFilterApply));
        }
        await pumpFrames(tester);
        expect(queries.any((sql) => sql.contains('sort_size DESC')), isTrue);
        expect(find.text(l10n.libraryFilterSortSizeSmallest), findsNothing);
        if (!mornye) {
          await tester.tap(
            find.descendant(
              of: _libraryPages,
              matching: find.textContaining(l10n.searchPlaylists),
            ),
          );
          for (var i = 0; i < 40; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          final preferences = await SharedPreferences.getInstance();
          expect(
            loadBootstrapSettings(preferences).historySortMode,
            'size-desc',
          );
          // The first page: Songs.
          await tester.tap(
            find
                .descendant(
                  of: _libraryPages,
                  matching: find.textContaining(l10n.searchSongs),
                )
                .first,
          );
          for (var i = 0; i < 40; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          expect(
            find.text(l10n.libraryFilterSortSizeLargest).hitTestable(),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('the date a file changed sorts songs, not playlists '
          '(desktop: $desktop, Mornye: $mornye)', (tester) async {
        await pumpLibrary(tester, desktop: desktop, mornye: mornye);
        final l10n = l10nOf(tester);
        await openSorts(tester, desktop: desktop, mornye: mornye);
        await chooseSort(
          tester,
          l10n.librarySortModifiedNewest,
          desktop: desktop,
          mornye: mornye,
        );
        if (mornye) {
          await tester.ensureVisible(find.text(l10n.libraryFilterApply));
          await tester.tap(find.text(l10n.libraryFilterApply));
        }
        await pumpFrames(tester);
        expect(
          queries.any((sql) => sql.contains('sort_modified DESC')),
          isTrue,
        );
        final preferences = await SharedPreferences.getInstance();
        expect(
          loadBootstrapSettings(preferences).historySortMode,
          'modified-newest',
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('album grid preserves year order across local and downloads '
          '(desktop: $desktop, Mornye: $mornye)', (tester) async {
        albumRows.addAll([
          ['local', 'new|artist', 'New', 'Artist', 2, 1, '/new.flac', 2026],
          [
            'downloaded',
            'old|artist',
            'Old',
            'Artist',
            2,
            1,
            '/old.flac',
            2001,
          ],
          [
            'local',
            'unknown|artist',
            'Unknown',
            'Artist',
            2,
            1,
            '/unknown.flac',
            0,
          ],
        ]);
        await pumpLibrary(
          tester,
          desktop: desktop,
          mornye: mornye,
          librarySection: 'albums',
        );
        final container = ProviderScope.containerOf(
          tester.element(find.byType(QueueTab)),
        );
        container
            .read(settingsProvider.notifier)
            .setHistorySortMode('year-desc');
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        final grid = find.byType(AnimatedLibrarySliverGrid);
        final delegate =
            tester.widget<AnimatedLibrarySliverGrid>(grid).delegate
                as SliverChildBuilderDelegate;
        expect(delegate.childCount, 3);
        expect(
          [
            for (var i = 0; i < delegate.childCount!; i++)
              delegate.builder(tester.element(grid), i)!.key,
          ],
          [
            const ValueKey('local_new|artist'),
            const ValueKey('Old|Artist'),
            const ValueKey('local_unknown|artist'),
          ],
        );
        expect(tester.takeException(), isNull);
      });

      for (final newest in [false, true]) {
        testWidgets('year sort applies and restores from the Library menu '
            '(desktop: $desktop, Mornye: $mornye, newest: $newest)', (
          tester,
        ) async {
          await pumpLibrary(tester, desktop: desktop, mornye: mornye);
          final l10n = l10nOf(tester);
          final label = newest
              ? l10n.libraryFilterSortYearDesc
              : l10n.libraryFilterSortYearAsc;
          final mode = newest ? 'year-desc' : 'year-asc';
          await openSorts(tester, desktop: desktop, mornye: mornye);
          await chooseSort(tester, label, desktop: desktop, mornye: mornye);
          if (!mornye && !newest) {
            // Years start with the newest; the row turns the order round.
            await pumpFrames(tester);
            await openSorts(
              tester,
              desktop: desktop,
              mornye: mornye,
              current: l10n.libraryFilterSortYearDesc,
            );
            await chooseSort(tester, label, desktop: desktop, mornye: mornye);
          }
          if (mornye) {
            await tester.ensureVisible(find.text(l10n.libraryFilterApply));
            await tester.pump(const Duration(milliseconds: 300));
            await tester.tap(find.text(l10n.libraryFilterApply));
          }
          for (var i = 0; i < 10; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          final preferences = await SharedPreferences.getInstance();
          expect(loadBootstrapSettings(preferences).historySortMode, mode);
          expect(
            queries.any(
              (sql) =>
                  sql.contains('THEN CAST(') &&
                  sql.contains('sort_release ${newest ? 'DESC' : 'ASC'}'),
            ),
            isTrue,
          );
          await tester.pumpWidget(const SizedBox.shrink());
          await pumpLibrary(tester, desktop: desktop, mornye: mornye);
          final container = ProviderScope.containerOf(
            tester.element(find.byType(QueueTab)),
          );
          expect(container.read(settingsProvider).historySortMode, mode);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('the view tool switches the Library to the grid', (tester) async {
    await pumpLibrary(tester);
    final l10n = l10nOf(tester);

    await tester.tap(toolButton(l10n.appearanceHistoryViewGrid));
    await pumpFrames(tester);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(QueueTab)),
    );
    expect(container.read(settingsProvider).historyViewMode, 'grid');
  });

  testWidgets('switching Library layout keeps dismissed search out of focus', (
    tester,
  ) async {
    await pumpLibrary(tester, size: const Size(412, 915));
    final l10n = l10nOf(tester);
    final field = find.byType(AppSearchField);
    final editor = find.descendant(
      of: field,
      matching: find.byType(EditableText),
    );
    Future<void> frames() => pumpFrames(tester, 20);

    // The field opens out of the search tool with the keyboard up.
    expect(field, findsNothing);
    await tester.tap(toolButton(l10n.mornyeSearch));
    await frames();
    final focus = tester.widget<EditableText>(editor).focusNode;
    final page = focus.enclosingScope!;
    expect(focus.hasPrimaryFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);

    // Closed, it gives the tools back.
    await tester.enterText(editor, 'song');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('library-search-close')));
    await frames();
    expect(field, findsNothing);
    expect(focus.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.tap(toolButton(l10n.appearanceHistoryViewGrid));
    await frames();
    expect(
      ProviderScope.containerOf(
        tester.element(find.byType(QueueTab)),
      ).read(settingsProvider).historyViewMode,
      'grid',
    );
    // The tab's navigator may give focus back to the page on rebuild.
    page.requestFocus();
    await frames();
    expect(field, findsNothing);
    expect(focus.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('an empty search that loses the keyboard gives the tools back', (
    tester,
  ) async {
    await pumpLibrary(tester, size: const Size(412, 915));
    final l10n = l10nOf(tester);
    await tester.tap(toolButton(l10n.mornyeSearch));
    await pumpFrames(tester, 20);
    expect(find.byType(AppSearchField), findsOneWidget);
    // Its pages wait while it is open: a tap cannot leave it by accident.
    expect(
      find.byKey(const ValueKey('library-page-pill-1')).hitTestable(),
      findsNothing,
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await pumpFrames(tester, 20);
    expect(find.byType(AppSearchField), findsNothing);
    expect(toolButton(l10n.mornyeSearch), findsOneWidget);
    expect(
      find.byKey(const ValueKey('library-page-pill-1')).hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('reduced motion keeps the separate Material buttons', (
    tester,
  ) async {
    await pumpLibrary(tester, reduceMotion: true);
    final l10n = l10nOf(tester);

    expect(find.byType(M3EButtonGroup), findsNothing);
    expect(find.text(l10n.librarySortAddedNewest), findsOneWidget);
    expect(findByTooltip(l10n.libraryFilterTitle), findsOneWidget);
    // The order beside the tools still opens.
    await tester.tap(find.text(l10n.librarySortAddedNewest));
    await pumpFrames(tester);
    expect(find.text(sortName(l10n.librarySortModifiedNewest)), findsOneWidget);
  });

  testWidgets('the Folders tab browses the Library by folder', (tester) async {
    await pumpLibrary(tester, size: const Size(1230, 900));
    final l10n = l10nOf(tester);

    await tester.tap(
      find.descendant(
        of: _libraryPages,
        matching: find.text(l10n.libraryFolders),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.byType(LibraryDirectoryView), findsOneWidget);
    // The mocked database has no songs.
    expect(find.text(l10n.libraryFoldersEmptyTitle), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(QueueTab)),
    );
    expect(container.read(settingsProvider).historyFilterMode, 'folders');
  });

  testWidgets('a cleared search returns to the tab it was started on', (
    tester,
  ) async {
    // The Library opens on Playlists, the page it was left on.
    await pumpLibrary(
      tester,
      settings: const AppSettings(
        defaultLibraryView: 'last',
        historyFilterMode: 'playlists',
        historyViewMode: 'list',
        listeningStatisticsEnabled: false,
      ),
      overrides: [
        ...emptyLibraryLyrics,
        librarySearchProvider.overrideWith((ref, request) async => []),
        libraryTypoSearchProvider.overrideWith((ref, request) async => []),
      ],
    );
    final l10n = l10nOf(tester);
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    double? page() =>
        tester.widget<PageView>(find.byType(PageView)).controller!.page;
    expect(page(), 4);

    await tester.tap(
      find.descendant(
        of: _libraryPages,
        matching: find.textContaining(l10n.searchSongs),
      ),
    );
    await settle();
    expect(page(), 0);

    await tester.tap(toolButton(l10n.mornyeSearch));
    await settle();
    final field = find.descendant(
      of: find.byType(AppSearchField),
      matching: find.byType(EditableText),
    );
    await tester.enterText(field, 'Track');
    await settle();
    expect(find.byKey(const ValueKey('library-search-results')), findsOne);
    await tester.enterText(field, '');
    await settle();

    // The pager is back on Songs, the tab that is still marked.
    expect(page(), 0);
    expect(find.text(l10n.collectionNoPlaylistsYet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a style change and back keeps the page of the marked tab', (
    tester,
  ) async {
    final style = ValueNotifier(false);
    addTearDown(style.dispose);
    await pumpLibrary(tester, style: style);
    final l10n = l10nOf(tester);
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    final pager = find.descendant(
      of: find.byType(QueueTab),
      matching: find.byType(PageView),
    );
    double? page() => tester.widget<PageView>(pager).controller!.page;
    expect(page(), 0);
    await tester.tap(
      find.descendant(
        of: _libraryPages,
        matching: find.textContaining(l10n.historyFilterAlbums),
      ),
    );
    await settle();
    expect(page(), 1);

    // Mornye shows its own Library root; Material builds its pager anew.
    style.value = true;
    await settle();
    style.value = false;
    await settle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(QueueTab)),
    );
    expect(container.read(settingsProvider).historyFilterMode, 'albums');
    expect(page(), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('another Library page leaves playlist selection', (tester) async {
    final now = DateTime(2026);
    await pumpLibrary(
      tester,
      settings: const AppSettings(
        defaultLibraryView: 'last',
        historyFilterMode: 'playlists',
        historyViewMode: 'list',
        listeningStatisticsEnabled: false,
      ),
      playlists: [
        UserPlaylistCollection(
          id: 'example-playlist',
          name: 'Example saved playlist',
          createdAt: now,
          updatedAt: now,
          tracks: const [],
        ),
      ],
    );
    final l10n = l10nOf(tester);
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await tester.longPress(find.text('Example saved playlist').hitTestable());
    await settle();
    expect(find.text(l10n.selectionSelected(1)), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: _libraryPages,
        matching: find.textContaining(l10n.searchSongs),
      ),
    );
    await settle();
    expect(find.text(l10n.selectionSelected(1)), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final view in ['list', 'grid']) {
    testWidgets('the $view stays still under the hold that starts a '
        'selection; the tools fade in place after it lifts', (tester) async {
      await pumpLibrary(
        tester,
        size: const Size(412, 915),
        settings: AppSettings(
          defaultLibraryView: 'all',
          historyViewMode: view,
          listeningStatisticsEnabled: false,
        ),
        dates: [
          DateTime(2026, 1, 10),
          DateTime(2026, 1, 9),
          DateTime(2026, 1, 8),
        ],
      );
      bool toolsShown() => tester
          .widget<FoldAway>(
            find
                .ancestor(
                  of: find.byType(M3EButtonGroup, skipOffstage: false),
                  matching: find.byType(FoldAway),
                )
                .first,
          )
          .shown;
      double firstTop() => tester.getTopLeft(find.text('Song 0')).dy;
      final rest = firstTop();
      Future<void> frames(int count) async {
        for (var i = 0; i < count; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      expect(toolsShown(), isTrue);
      // The hold selects and starts a drag: nothing above the songs
      // changes, so the first one stays where it was.
      var gesture = await tester.startGesture(
        tester.getCenter(find.text('Song 1').hitTestable()),
      );
      for (var i = 0; i < 16; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(firstTop(), rest, reason: 'frame $i under the finger');
      }
      expect(find.text(l10nOf(tester).selectionSelected(1)), findsNothing);
      expect(toolsShown(), isTrue);
      await gesture.up();
      await frames(2);
      expect(toolsShown(), isFalse);
      await frames(10);
      expect(find.text(l10nOf(tester).selectionSelected(1)), findsOneWidget);
      // Their room stays, so no cover moves away from the next tap.
      expect(firstTop(), rest);

      // Once selecting, a drag of the batch leaves them away.
      gesture = await tester.startGesture(
        tester.getCenter(find.text('Song 1').hitTestable()),
      );
      await frames(12);
      expect(toolsShown(), isFalse);
      expect(firstTop(), rest);
      await gesture.up();
      await frames(10);
      expect(toolsShown(), isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  for (final mornye in [false, true]) {
    testWidgets('a playlist card names its playlist in the main text colour '
        '(mornye=$mornye)', (tester) async {
      final now = DateTime(2026);
      await pumpLibrary(
        tester,
        mornye: mornye,
        librarySection: mornye ? 'playlists' : null,
        size: const Size(390, 844),
        settings: const AppSettings(
          defaultLibraryView: 'last',
          historyFilterMode: 'playlists',
          historyViewMode: 'grid',
          listeningStatisticsEnabled: false,
        ),
        playlists: [
          UserPlaylistCollection(
            id: 'example-playlist',
            name: 'Example saved playlist',
            createdAt: now,
            updatedAt: now,
            tracks: const [],
          ),
        ],
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      // The card, not a list row.
      expect(
        find.text(l10nOf(tester).collectionPlaylistTracks(0)),
        findsOneWidget,
      );
      // A screen reader hears the same count once, not "0 items" and not
      // the texts under the cover a second time.
      expect(
        find.bySemanticsLabel('Open Example saved playlist, 0 songs'),
        findsOneWidget,
      );
      final name = find.text('Example saved playlist');
      final text = tester.widget<Text>(name.first);
      final scheme = Theme.of(tester.element(name.first)).colorScheme;
      expect(text.style?.color, scheme.onSurface);
      expect(tester.takeException(), isNull);

      // Selecting hides Create playlist; the cards must not jump up.
      final before = tester.getTopLeft(name.first).dy;
      await tester.longPress(name.first);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text(l10nOf(tester).selectionSelected(1)), findsOneWidget);
      expect(tester.getTopLeft(name.first).dy, before);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the Genres tab lists genres and opens one; six tabs scroll at '
      'phone width', (tester) async {
    const genre = LibraryBrowseEntry(
      source: '',
      key: 'rock',
      name: 'Rock',
      artist: '',
      samplePath: '',
      trackCount: 2,
    );
    await pumpLibrary(
      tester,
      size: const Size(390, 844),
      overrides: [
        libraryGenresProvider.overrideWith((ref) async => const [genre]),
        libraryGenreSongsProvider.overrideWith(
          (ref, key) async => [
            for (final id in ['a', 'b'])
              UnifiedLibraryItem.fromLocalLibrary(
                LocalLibraryItem(
                  id: id,
                  trackName: 'Rock song $id',
                  artistName: 'Artist',
                  albumName: 'Album',
                  filePath: '/music/$id.flac',
                  scannedAt: DateTime(2026, 11, 16),
                ),
              ),
          ],
        ),
      ],
    );
    final l10n = l10nOf(tester);
    // A Material phone lists the pages as pills in a sideways scroll.
    final tabs = find.byKey(const ValueKey('library-page-pills'));
    expect(
      tester.widget<SingleChildScrollView>(tabs).scrollDirection,
      Axis.horizontal,
    );
    expect(find.byType(TabBar), findsNothing);
    for (var index = 0; index < 6; index++) {
      expect(find.byKey(ValueKey('library-page-pill-$index')), findsOneWidget);
    }
    final genresTab = find.descendant(
      of: tabs,
      matching: find.text(l10n.libraryGenres),
    );
    await tester.ensureVisible(genresTab);
    await tester.pump();
    await tester.tap(genresTab);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final container = ProviderScope.containerOf(
      tester.element(find.byType(QueueTab)),
    );
    expect(container.read(settingsProvider).historyFilterMode, 'genres');
    expect(find.text('Rock'), findsOneWidget);
    expect(find.text(l10n.tracksCount(2)), findsOneWidget);

    await tester.tap(find.text('Rock'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(LibraryMixScreen), findsOneWidget);
    expect(find.text('Rock song a'), findsOneWidget);
    expect(find.text('Rock song b'), findsOneWidget);
    await pageBack(tester);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    // The last tab is still reachable at phone width.
    final foldersTab = find.descendant(
      of: tabs,
      matching: find.text(l10n.libraryFolders),
    );
    await tester.ensureVisible(foldersTab);
    await tester.pump();
    await tester.tap(foldersTab);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(LibraryDirectoryView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final reduceMotion in [false, true]) {
    testWidgets('Material phone pages are tonal pills that follow the pager, '
        'the count of the page beside the title '
        '(reduce motion: $reduceMotion)', (tester) async {
      await pumpLibrary(
        tester,
        size: const Size(390, 844),
        reduceMotion: reduceMotion,
        dates: List.filled(3, DateTime(2026, 1, 10)),
        loved: [
          CollectionTrackEntry(
            key: 'example:1',
            addedAt: DateTime(2026),
            track: const Track(
              id: 'example:1',
              name: 'Loved song',
              artistName: 'Example Artist',
              albumName: 'Example Album',
              duration: 180,
              source: 'example',
            ),
          ),
        ],
      );
      final l10n = l10nOf(tester);
      final pills = find.byKey(const ValueKey('library-page-pills'));
      final labels = tester
          .widgetList<Text>(
            find.descendant(of: pills, matching: find.byType(Text)),
          )
          .map((text) => text.data ?? text.textSpan!.toPlainText())
          .toList();
      expect(labels, [
        l10n.searchSongs,
        l10n.historyFilterAlbums,
        l10n.searchArtists,
        l10n.libraryGenres,
        l10n.searchPlaylists,
        l10n.libraryFolders,
      ]);
      expect(find.text(l10n.queueTrackCount(3)), findsOneWidget);

      final colors = Theme.of(tester.element(pills)).colorScheme;
      int? fill(int index) => _pagePillFill(tester, index);
      Color? label(int index) => tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(ValueKey('library-page-pill-$index')),
              matching: find.byType(Text),
            ),
          )
          .style
          ?.color;
      expect(fill(0), colors.secondaryContainer.toARGB32());
      expect(label(0), colors.onSecondaryContainer);
      expect(fill(1), colors.surfaceContainerLow.toARGB32());
      expect(label(1), colors.onSurfaceVariant);
      // A 36dp pill inside a 48dp target.
      final pill = find.byKey(const ValueKey('library-page-pill-0'));
      expect(tester.getSize(pill).height, 48);
      expect(
        tester
            .getSize(
              find.descendant(of: pill, matching: find.byType(Material)).first,
            )
            .height,
        36,
      );

      // Halfway through a swipe both pills are on their way.
      final pager = tester
          .widget<PageView>(
            find.descendant(
              of: find.byType(QueueTab),
              matching: find.byType(PageView),
            ),
          )
          .controller!;
      final width = pager.position.viewportDimension;
      pager.jumpTo(width / 2);
      await tester.pump();
      for (final index in [0, 1]) {
        expect(fill(index), isNot(colors.secondaryContainer.toARGB32()));
        expect(fill(index), isNot(colors.surfaceContainerLow.toARGB32()));
      }

      pager.jumpTo(width);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final container = ProviderScope.containerOf(
        tester.element(find.byType(QueueTab)),
      );
      expect(container.read(settingsProvider).historyFilterMode, 'albums');
      expect(fill(1), colors.secondaryContainer.toARGB32());
      expect(fill(0), colors.surfaceContainerLow.toARGB32());
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a narrow computer window wraps the Library pages onto view', (
    tester,
  ) async {
    await pumpLibrary(tester, desktop: true, size: const Size(520, 900));
    final strip = find.byKey(const ValueKey('library-page-pills'));
    // A mouse cannot swipe a clipped row, so nothing scrolls sideways.
    expect(
      find.descendant(of: strip, matching: find.byType(Scrollable)),
      findsNothing,
    );
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    for (var index = 0; index < 6; index++) {
      final pill = find.byKey(ValueKey('library-page-pill-$index'));
      expect(tester.getRect(pill).right, lessThanOrEqualTo(width));
    }
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('library-page-pill-5'))).dy,
      greaterThan(
        tester.getTopLeft(find.byKey(const ValueKey('library-page-pill-0'))).dy,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('library-page-pill-5')));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final container = ProviderScope.containerOf(
      tester.element(find.byType(QueueTab)),
    );
    expect(container.read(settingsProvider).historyFilterMode, 'folders');
    expect(tester.takeException(), isNull);
  });

  for (final desktop in [true, false]) {
    testWidgets('album covers are square on a wide Material page, with more '
        'columns as the pane grows (desktop: $desktop)', (tester) async {
      albumRows.addAll([
        for (var i = 0; i < 12; i++)
          ['downloaded', 'a$i', 'Album $i', 'Artist', 2, i, '/a$i.flac', 0],
      ]);
      // A computer's first database open makes a real folder, which never
      // finishes here; a phone's open is mocked and the databases stay open.
      const albumsPage = AppSettings(
        defaultLibraryView: 'last',
        historyFilterMode: 'albums',
        listeningStatisticsEnabled: false,
      );
      await pumpLibrary(tester, settings: albumsPage);
      await tester.pumpWidget(const SizedBox());
      final columns = <int>[];
      for (final size in const [Size(840, 800), Size(1280, 800)]) {
        await pumpLibrary(
          tester,
          desktop: desktop,
          settings: albumsPage,
          size: size,
        );
        ProviderScope.containerOf(
          tester.element(find.byType(QueueTab)),
        ).read(settingsProvider.notifier).setHistorySortMode('year-desc');
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        final cell = find.byKey(const ValueKey('Album 0|Artist'));
        final cover = tester.getRect(
          find.descendant(of: cell, matching: find.byType(RestackCover)),
        );
        expect(cover.width, moreOrLessEquals(cover.height, epsilon: 0.5));
        // The caption sits under the cover with no spare band below it.
        final title = tester.getRect(
          find.descendant(of: cell, matching: find.text('Album 0')),
        );
        expect(title.top, greaterThan(cover.bottom));
        expect(tester.getRect(cell).bottom - title.bottom, lessThan(32));
        final tops = <double, int>{};
        for (var i = 0; i < 12; i++) {
          final found = find.byKey(ValueKey('Album $i|Artist'));
          if (found.evaluate().isEmpty) continue;
          final top = tester.getTopLeft(found).dy;
          tops[top] = (tops[top] ?? 0) + 1;
        }
        columns.add(tops.values.first);
      }
      expect(columns.last, greaterThan(columns.first));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('holding an incomplete album offers its missing songs', (
    tester,
  ) async {
    albumRows.addAll([
      for (final name in ['Short', 'Whole'])
        [
          'downloaded',
          '${name.toLowerCase()}|artist',
          name,
          'Artist',
          2,
          1,
          '/$name.flac',
          0,
        ],
    ]);
    await pumpLibrary(
      tester,
      librarySection: 'albums',
      size: const Size(412, 915),
      overrides: [
        libraryAlbumGapProvider.overrideWith(
          (ref, album) async => album.key == 'short|artist'
              ? AlbumGap(
                  name: album.name,
                  artist: album.artist,
                  expected: 3,
                  slots: const {(1, 1), (1, 2)},
                )
              : null,
        ),
      ],
    );
    for (final name in ['Short', 'Whole']) {
      await tester.longPress(find.text(name));
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
      expect(
        find.text('Download missing songs'),
        name == 'Short' ? findsOneWidget : findsNothing,
      );
      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsNothing);
    }
  });

  for (final desktop in [true, false]) {
    for (final (section, name, note) in [
      ('albums', 'Tidewater', '2 songs'),
      ('artists', 'Mara Lindqvist', '4 songs'),
      ('genres', 'Ambient', '4 songs'),
    ]) {
      testWidgets('the menu of one of the $section says what it is about '
          '(desktop: $desktop)', (tester) async {
        final entry = LibraryBrowseEntry(
          source: '',
          key: name.toLowerCase(),
          name: name,
          artist: section == 'artists' ? name : '',
          samplePath: '',
          trackCount: 4,
        );
        albumRows.add([
          'downloaded',
          'tidewater|artist',
          'Tidewater',
          'Artist',
          2,
          1,
          '/tidewater.flac',
          0,
        ]);
        await pumpLibrary(
          tester,
          desktop: desktop,
          size: desktop ? const Size(1280, 900) : const Size(390, 844),
          settings: AppSettings(
            defaultLibraryView: 'last',
            historyFilterMode: section,
            listeningStatisticsEnabled: false,
          ),
          overrides: [
            libraryAlbumGapProvider.overrideWith((ref, album) async => null),
            libraryGenresProvider.overrideWith((ref) async => [entry]),
            libraryBrowsePageLoaderProvider.overrideWithValue(
              (page) async =>
                  LibraryBrowsePage([if (page.browse.artists) entry]),
            ),
          ],
        );
        if (desktop) {
          await tester.tap(find.text(name), buttons: kSecondaryButton);
        } else {
          await tester.longPress(find.text(name));
        }
        await tester.pumpAndSettle();
        final menu = desktop
            ? find.byKey(const ValueKey('song-menu'))
            : find.byType(BottomSheet);
        Finder inMenu(Finder finder) =>
            find.descendant(of: menu, matching: finder);
        expect(inMenu(find.text(name)), findsOneWidget);
        expect(inMenu(find.text(note)), findsOneWidget);
        expect(
          inMenu(find.text(l10nOf(tester).desktopMenuOpen)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final section in ['artists', 'genres']) {
    testWidgets('scrolling the $section list keeps mounted titles', (
      tester,
    ) async {
      final desktop = section == 'genres';
      final artistOffsets = <int>[];
      final entries = [
        for (var i = 0; i < 100; i++)
          LibraryBrowseEntry(
            source: '',
            key: '$i',
            name: 'Entry $i',
            artist: section == 'artists' ? 'Entry $i' : '',
            samplePath: '',
            trackCount: 2,
          ),
      ];
      await pumpLibrary(
        tester,
        desktop: desktop,
        size: desktop ? const Size(1280, 900) : const Size(390, 844),
        settings: AppSettings(
          historyFilterMode: section,
          listeningStatisticsEnabled: false,
        ),
        overrides: [
          libraryGenresProvider.overrideWith((ref) async => entries),
          libraryBrowsePageLoaderProvider.overrideWithValue((page) async {
            if (page.browse.artists) artistOffsets.add(page.offset);
            return LibraryBrowsePage(
              entries.skip(page.offset).take(page.browse.limit).toList(),
            );
          }),
        ],
      );
      await expectStableTitlesWhileScrolling(tester, {
        for (var i = 2; i <= 6; i++) 'Entry $i',
      });
      if (section == 'artists') {
        expect(artistOffsets, [0]);
        final scroll = Scrollable.of(
          tester.element(find.text('Entry 4')),
        ).position;
        scroll.jumpTo(scroll.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(artistOffsets, [0, 80]);
        scroll.jumpTo(scroll.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(find.text('Entry 99'), findsOneWidget);
      }
      if (desktop) {
        double top(int index) =>
            tester.getTopLeft(find.text('Entry $index')).dy;
        expect(top(2), top(3));
        tester.view.physicalSize = const Size(800, 900);
        await tester.pump();
        expect(top(3), greaterThan(top(2)));
      }
    });
  }

  for (final desktop in [true, false]) {
    testWidgets('Genres are cards of one size, as many side by side as the '
        'page has room for (desktop: $desktop)', (tester) async {
      const names = ['Ambient', 'Blues', 'Bossa', 'Country', 'Dance', 'Folk'];
      await pumpLibrary(
        tester,
        desktop: desktop,
        settings: const AppSettings(
          defaultLibraryView: 'last',
          historyFilterMode: 'genres',
          listeningStatisticsEnabled: false,
        ),
        overrides: [
          libraryGenresProvider.overrideWith(
            (ref) async => [
              for (final name in names)
                LibraryBrowseEntry(
                  source: '',
                  key: name.toLowerCase(),
                  name: name,
                  artist: '',
                  samplePath: '',
                  trackCount: 2,
                ),
            ],
          ),
        ],
      );
      final cards = find.byType(GenreCard);
      expect(cards, findsNWidgets(6));
      final first = tester.getRect(cards.at(0));
      final fifth = tester.getRect(cards.at(4));
      final last = tester.getRect(cards.at(5));
      // Five across from edge to edge, the sixth under the first.
      expect(first.left, 16);
      expect(fifth.top, first.top);
      expect(fifth.right, moreOrLessEquals(1280 - 16, epsilon: 0.5));
      expect(last.left, first.left);
      expect(last.top, first.bottom + 12);
      expect(last.size, first.size);
      expect(find.text(l10nOf(tester).libraryGenreCount(6)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final phone in [true, false]) {
    testWidgets('Library song rows on a Material phone are joined boxes with '
        'one trailing control (phone: $phone)', (tester) async {
      await pumpLibrary(
        tester,
        size: phone ? const Size(390, 844) : const Size(1280, 900),
        dates: List.filled(3, DateTime(2026, 1, 10)),
      );
      final row = find.byType(TrackCard).last;
      final card = tester.widget<TrackCard>(row);
      final tokens = tester.element(row).tokens;
      final badgePills = find.descendant(
        of: row,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Container &&
              widget.decoration is BoxDecoration &&
              (widget.decoration! as BoxDecoration).borderRadius ==
                  tokens.borderRadiusBadge,
        ),
      );
      if (!phone) {
        // A landscape tablet takes the dense boxed row, with the album,
        // quality and length set in columns before its one Play.
        expect(card.style, TrackCardStyle.filled);
        expect(card.dense, isTrue);
        expect(badgePills, findsNothing);
        expect(card.columns, isNotNull);
        // Each row's album starts at one x, after the text and before Play.
        final lefts = {
          for (var i = 0; i < 3; i++)
            tester.getRect(find.text('Album $i')).left,
        };
        expect(lefts, hasLength(1));
        final play = find.descendant(
          of: row,
          matching: find.byType(AppIconButton),
        );
        expect(play, findsOneWidget);
        final album = find.descendant(
          of: row,
          matching: find.textContaining('Album'),
        );
        expect(
          tester.getRect(play).left,
          greaterThan(tester.getRect(album).right),
        );
        expect(
          tester.getRect(album).left,
          greaterThan(
            tester
                .getRect(
                  find.descendant(of: row, matching: find.text(card.title)),
                )
                .right,
          ),
        );
        return;
      }
      expect(card.columns, isNull);
      expect(card.style, TrackCardStyle.filled);
      expect(card.dense, isTrue);
      expect(badgePills, findsNothing);
      expect(
        find.descendant(of: row, matching: find.byType(AppIconButton)),
        findsOneWidget,
      );
      final colors = Theme.of(tester.element(row)).colorScheme;
      // The box takes the 16dp page margin; the 52dp cover sits 12dp inside
      // it and the title 12dp after the cover.
      expect(
        tester
            .getRect(find.descendant(of: row, matching: find.text(card.title)))
            .left,
        16 + 12 + 52 + 12,
      );
      // The rows share one run: the quiet group fill, large corners at its
      // ends, small ones between rows, 2dp apart.
      final boxes = find.descendant(
        of: find.byType(TrackCardSegment),
        matching: find.byType(AppContentCard),
      );
      expect(boxes, findsNWidgets(3));
      final fill = settingsGroupColor(tester.element(row));
      expect(fill, isNot(colors.surface));
      for (var i = 0; i < 3; i++) {
        final box = tester.widget<AppContentCard>(boxes.at(i));
        expect(box.color, fill);
        final corners =
            (box.shape! as RoundedRectangleBorder).borderRadius as BorderRadius;
        expect(corners.topLeft.x, i == 0 ? tokens.radiusCard : 4);
        expect(corners.bottomLeft.x, i == 2 ? tokens.radiusCard : 4);
      }
      Rect painted(int i) =>
          (tester.widget<AppContentCard>(boxes.at(i)).margin! as EdgeInsets)
              .deflateRect(tester.getRect(boxes.at(i)));
      expect(painted(1).top - painted(0).bottom, 2);
      expect(painted(2).top - painted(1).bottom, 2);
      expect(painted(0).left, 16);
      // The tools above are one connected set ending on the run's edge,
      // each a full touch target on the neutral fill.
      final group = find.byWidgetPredicate(
        (widget) =>
            widget is M3EButtonGroup &&
            widget.type == M3EButtonGroupType.connected,
      );
      expect(group, findsOneWidget);
      expect(tester.getRect(group).right, painted(0).right);
      final l10n = l10nOf(tester);
      // Search, Shuffle, Filter and the list or grid switch.
      expect(tester.widget<M3EButtonGroup>(group).actions, hasLength(4));
      for (final tooltip in [
        l10n.mornyeSearch,
        l10n.actionShuffle,
        l10n.libraryFilterTitle,
        l10n.appearanceHistoryViewGrid,
      ]) {
        final tool = toolButton(tooltip);
        expect(tool, findsOneWidget);
        expect(tester.getSize(tool).width, greaterThanOrEqualTo(48));
      }
      expect(tester.getSize(group).height, greaterThanOrEqualTo(44));
      expect(tester.takeException(), isNull);
    });
  }

  for (final desktop in [false, true]) {
    final device = desktop ? 'computer' : 'tablet';

    testWidgets('a Material $device counts the page beside the Library title, '
        'not in its pill', (tester) async {
      await pumpLibrary(
        tester,
        desktop: desktop,
        dates: List.filled(3, DateTime(2026, 1, 10)),
      );
      final l10n = l10nOf(tester);
      expect(find.byType(TabBar), findsNothing);
      final pill = find.byKey(const ValueKey('library-page-pill-0'));
      final label = tester.widget<Text>(
        find.descendant(of: pill, matching: find.byType(Text)),
      );
      expect(label.data, l10n.searchSongs);
      final note = tester.getRect(find.text(l10n.queueTrackCount(3)));
      final title = tester.getRect(find.text(l10n.navLibrary).hitTestable());
      expect(note.left, greaterThan(title.right));
      expect(note.bottom, inInclusiveRange(title.top, title.bottom));
      expect(tester.takeException(), isNull);
    });
  }

  for (final (device, desktop, size) in [
    ('phone', false, const Size(390, 844)),
    ('tablet', false, const Size(1280, 900)),
    ('computer', true, const Size(1280, 900)),
  ]) {
    testWidgets('a Material $device chooses albums or singles with the '
        'filters of the Albums page', (tester) async {
      await pumpLibrary(
        tester,
        desktop: desktop,
        size: size,
        dates: List.filled(3, DateTime(2026, 1, 10)),
        settings: const AppSettings(
          defaultLibraryView: 'last',
          historyFilterMode: 'albums',
          listeningStatisticsEnabled: false,
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      final l10n = l10nOf(tester);
      final toggle = find.byWidgetPredicate(
        (widget) =>
            widget is LibraryViewToggle &&
            widget.labels.contains(l10n.historyFilterSingles),
      );
      expect(toggle, findsNothing);
      await tester.tap(toolButton(l10n.libraryFilterTitle));
      await settle();
      expect(toggle, findsOneWidget);
      // A segment may draw its label twice, for its two states.
      await tester.tap(
        find
            .descendant(
              of: toggle,
              matching: find.text(l10n.historyFilterSingles),
            )
            .first,
      );
      await settle();
      await tester.ensureVisible(find.text(l10n.libraryFilterApply));
      await tester.tap(find.text(l10n.libraryFilterApply));
      await settle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(QueueTab)),
      );
      expect(container.read(settingsProvider).historyFilterMode, 'singles');
      expect(tester.takeException(), isNull);
    });
  }

  for (final desktop in [true, false]) {
    testWidgets('Ctrl with the wheel sizes the covers of a computer, and its '
        'slider shows it (desktop: $desktop)', (tester) async {
      await pumpLibrary(
        tester,
        desktop: desktop,
        dates: List.filled(40, DateTime(2026, 1, 10)),
        settings: const AppSettings(
          defaultLibraryView: 'all',
          historyViewMode: 'grid',
          listeningStatisticsEnabled: false,
        ),
      );
      final covers = find.byType(RestackCover);
      final slider = find.byType(AppSlider);
      expect(slider, desktop ? findsOneWidget : findsNothing);
      if (!desktop) return;
      double side() => tester.getSize(covers.first).width;
      final rest = side();
      final value = tester.widget<AppSlider>(slider).value;

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      final mouse = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        mouse.hover(tester.getCenter(covers.first)),
      );
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, -80)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(side(), greaterThan(rest));
      expect(tester.widget<AppSlider>(slider).value, value + 1);

      tester.widget<AppSlider>(slider).onChanged!(0);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(side(), lessThan(rest));
      // The slider stays under the pointer that moves it.
      expect(slider.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a Mornye phone keeps its Library pages and rows', (
    tester,
  ) async {
    await pumpLibrary(tester, mornye: true, size: const Size(390, 844));
    expect(find.byKey(const ValueKey('library-page-pills')), findsNothing);
    for (final card in tester.widgetList<TrackCard>(find.byType(TrackCard))) {
      expect(card.style, TrackCardStyle.filled);
      expect(card.dense, isFalse);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Genres tab explains an empty Library', (tester) async {
    await pumpLibrary(tester);
    final l10n = l10nOf(tester);

    await tester.tap(
      find.descendant(
        of: _libraryPages,
        matching: find.text(l10n.libraryGenres),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    // The mocked database has no songs.
    expect(find.text(l10n.libraryGenresEmpty), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('listed songs swipe to the queue and turn the page', (
    tester,
  ) async {
    // Android's own slop, at which the pager takes a drag.
    tester.view.gestureSettings = const GestureSettings(physicalTouchSlop: 8);
    await pumpLibrary(
      tester,
      size: const Size(390, 844),
      dates: List.filled(3, DateTime(2026, 1, 10)),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(QueueTab)),
    );
    expect(container.read(settingsProvider).swipeToQueue, isTrue);
    final pager = find.descendant(
      of: find.byType(QueueTab),
      matching: find.byType(PageView),
    );
    double page() => tester.widget<PageView>(pager).controller!.page!;
    Finder row() => find.byType(TrackCard).hitTestable().first;
    Future<void> pull(Finder from, double by) async {
      await tester.timedDrag(
        from,
        Offset(by, 0),
        const Duration(milliseconds: 600),
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    // Short of the queue's distance the row takes the drag and gives it back.
    final drag = await tester.startGesture(tester.getCenter(row()));
    await drag.moveBy(const Offset(-30, 0));
    await drag.moveBy(const Offset(-60, 0));
    await tester.pump();
    expect(find.text(l10nOf(tester).trackAddToQueue), findsOneWidget);
    expect(page(), 0);
    await drag.moveBy(const Offset(60, 0));
    await drag.up();
    await tester.pump(const Duration(seconds: 1));

    await pull(row(), -260);
    expect(page(), 1);
    // Back on the songs, their rows swipe as before.
    await pull(pager, 260);
    expect(page(), 0);
    await pull(row(), -260);
    expect(page(), 1);
    expect(tester.takeException(), isNull);
  });

  group('a picked Library page', () {
    Finder pagerOf() => find.descendant(
      of: find.byType(QueueTab),
      matching: find.byType(PageView),
    );
    double page(WidgetTester tester) =>
        tester.widget<PageView>(pagerOf()).controller!.page!;

    testWidgets('a repeated Library pick keeps the page interactive', (
      tester,
    ) async {
      await pumpLibrary(tester);
      await tester.tap(find.byKey(const ValueKey('library-page-pill-0')));
      await tester.pump(const Duration(milliseconds: 16));
      expect(page(tester), 0);
      final pile = tester.state<CoverRestackState>(find.byType(CoverRestack));
      expect(pile.isRunning, isFalse);
    });

    testWidgets('Folders accepts taps without waiting for covers', (
      tester,
    ) async {
      await pumpLibrary(tester);
      final folders = find.byKey(const ValueKey('library-page-pill-5'));
      await tester.ensureVisible(folders);
      await tester.pump();
      await tester.tap(folders);
      // Past the short exit and the first layout of the directory.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(page(tester), 5);
      final pile = find.byType(CoverRestack);
      final fade = find
          .descendant(of: pile, matching: find.byType(FadeTransition))
          .first;
      expect(tester.widget<FadeTransition>(fade).opacity.value, greaterThan(0));
      expect(find.byType(LibraryDirectoryView).hitTestable(), findsOneWidget);
    });

    testWidgets('settling a swipe between grids keeps the Library in place', (
      tester,
    ) async {
      await pumpLibrary(
        tester,
        size: const Size(390, 844),
        settings: const AppSettings(
          defaultLibraryView: 'all',
          historyViewMode: 'grid',
          listeningStatisticsEnabled: false,
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(QueueTab)),
      );
      final drag = await tester.startGesture(tester.getCenter(pagerOf()));
      await drag.moveBy(const Offset(-30, 0));
      await drag.moveBy(const Offset(-300, 0));
      // Let Albums load before the finger lifts.
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(page(tester), inExclusiveRange(0.5, 1));
      expect(container.read(settingsProvider).historyFilterMode, 'albums');
      var builds = 0;
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        if (element.widget is QueueTab) builds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      await drag.up();
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(page(tester), 1);
      expect(builds, 0);
    });

    /// The pages shown each frame for 640 ms after [pick].
    Future<List<double>> pagesAfter(
      WidgetTester tester,
      Future<void> Function() pick,
    ) async {
      await pick();
      final pages = <double>[];
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        pages.add(page(tester));
      }
      return pages;
    }

    testWidgets('a Material phone fades to it past no other page, while '
        'swipes drag', (tester) async {
      await pumpLibrary(tester, size: const Size(390, 844));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(QueueTab)),
      );
      bool restacks() =>
          tester.state<CoverRestackState>(find.byType(CoverRestack)).isRunning;
      Future<List<double>> pick(int index) => pagesAfter(tester, () async {
        // The pill row keeps the selected pill in view, not every pill.
        final pill = find.byKey(ValueKey('library-page-pill-$index'));
        await tester.ensureVisible(pill);
        await tester.pump();
        await tester.tap(pill);
      });
      bool onlyOn(List<double> pages, int from, int to) => pages.every(
        (page) => (page - from).abs() < 1e-6 || (page - to).abs() < 1e-6,
      );

      // Songs to Artists restacks the covers, never showing Albums between.
      await tester.tap(find.byKey(const ValueKey('library-page-pill-2')));
      var restacked = false;
      final toArtists = <double>[];
      final colors = Theme.of(tester.element(pagerOf())).colorScheme;
      int? fill(int index) => _pagePillFill(tester, index);
      Color? label(int index) => tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(ValueKey('library-page-pill-$index')),
              matching: find.byType(Text),
            ),
          )
          .style
          ?.color;
      final artistsLabels = <Color?>[];
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        toArtists.add(page(tester));
        restacked |= restacks();
        artistsLabels.add(label(2));
        // The chosen fill travels over the pill between, which itself
        // stays unchosen.
        expect(fill(1), colors.surfaceContainerLow.toARGB32());
      }
      // The picked label takes the chosen colour as the fill covers it.
      expect(
        artistsLabels.where(
          (color) =>
              color != colors.onSurfaceVariant &&
              color != colors.onSecondaryContainer,
        ),
        isNotEmpty,
      );
      expect(artistsLabels.last, colors.onSecondaryContainer);
      expect(fill(2), colors.secondaryContainer.toARGB32());
      expect(onlyOn(toArtists, 0, 2), isTrue, reason: '$toArtists');
      expect(toArtists.last, 2);
      expect(restacked, isTrue);
      expect(restacks(), isFalse);
      expect(container.read(settingsProvider).historyFilterMode, 'artists');

      // A swipe still drags the pages under the finger.
      final drag = await tester.startGesture(tester.getCenter(pagerOf()));
      await drag.moveBy(const Offset(-30, 0));
      await drag.moveBy(const Offset(-60, 0));
      await tester.pump();
      expect(page(tester), inExclusiveRange(2, 3));
      // Only Artists and its neighbour follow this part of the swipe.
      LibraryPill pill(int index) => tester.widget<LibraryPill>(
        find.byKey(ValueKey('library-page-pill-$index')),
      );
      var idleBuilds = 0;
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        final widget = element.widget;
        if (widget is LibraryPill && widget.selection == 0) idleBuilds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      for (var i = 0; i < 6; i++) {
        await drag.moveBy(const Offset(-8, 0));
        await tester.pump(const Duration(milliseconds: 16));
        final at = page(tester);
        expect(at, inExclusiveRange(2, 2.5));
        expect(pill(2).selection, closeTo(3 - at, 0.001));
        expect(pill(3).selection, closeTo(at - 2, 0.001));
      }
      expect(idleBuilds, 0);
      await drag.moveBy(const Offset(48, 0));
      await drag.moveBy(const Offset(90, 0));
      await drag.up();
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(page(tester), 2);

      // Back to Songs, again past nothing.
      final toSongs = await pick(0);
      expect(onlyOn(toSongs, 2, 0), isTrue, reason: '$toSongs');
      expect(toSongs.last, 0);
      expect(container.read(settingsProvider).historyFilterMode, 'all');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tablet switches to it without the page between', (
      tester,
    ) async {
      await pumpLibrary(tester);
      final l10n = l10nOf(tester);
      final pages = await pagesAfter(
        tester,
        () => tester.tap(
          find.descendant(
            of: _libraryPages,
            matching: find.text(l10n.searchArtists),
          ),
        ),
      );
      expect(pages.any((page) => page > 0.5 && page < 1.5), isFalse);
      expect(pages.last, 2);
      expect(tester.takeException(), isNull);
    });
  });

  for (final mornye in [false, true]) {
    testWidgets('a searched song plays on into the Songs list in its sort '
        'and filters (Mornye: $mornye)', (tester) async {
      UnifiedLibraryItem song(String id) => UnifiedLibraryItem.fromLocalLibrary(
        LocalLibraryItem(
          id: id,
          trackName: 'Track $id',
          artistName: 'Artist',
          albumName: 'Album',
          filePath: '/music/$id.flac',
          scannedAt: DateTime(2026),
        ),
      );
      final lists = <LibrarySongListRequest>[];
      final player = LibraryPlaybackRecorder();
      await pumpLibrary(
        tester,
        mornye: mornye,
        overrides: [
          playbackProvider.overrideWith(() => player),
          ...emptyLibraryLyrics,
          librarySearchProvider.overrideWith(
            (ref, request) async => request.kind == LibrarySearchKind.songs
                ? [
                    const LibrarySearchHit(
                      kind: LibrarySearchKind.songs,
                      id: 'b',
                      title: 'Track b',
                      source: 'local',
                    ),
                  ]
                : [],
          ),
          librarySearchTrackProvider.overrideWith(
            (ref, key) async => song(key.id),
          ),
          librarySongListProvider.overrideWith((ref, request) async {
            lists.add(request);
            return [
              for (final id in ['a', 'b', 'c']) libraryPlaybackSong(song(id)),
            ];
          }),
        ],
      );
      final l10n = l10nOf(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(QueueTab)),
      );
      container.read(settingsProvider.notifier).setHistorySortMode('oldest');
      if (mornye) {
        await openMoreFilters(tester);
      } else {
        await tester.tap(toolButton(l10n.libraryFilterTitle));
        await pumpFrames(tester);
      }
      await tester.tap(find.text(l10n.libraryFilterQualityHiRes));
      await tester.ensureVisible(find.text(l10n.libraryFilterApply));
      await tester.pump();
      await tester.tap(find.text(l10n.libraryFilterApply));
      await pumpFrames(tester);
      if (!mornye) {
        await tester.tap(toolButton(l10n.mornyeSearch));
        await pumpFrames(tester);
      }

      await tester.enterText(
        find.descendant(
          of: find.byType(AppSearchField),
          matching: find.byType(EditableText),
        ),
        'Track',
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Track b'), findsOneWidget);
      expect(lists, isEmpty);
      // A tap on the song plays it, as its Play button did.
      await tester.tap(find.text('Track b').hitTestable());
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(lists, [
        (
          filterMode: 'all',
          sortMode: 'oldest',
          source: null,
          quality: 'hires',
          format: null,
          metadata: null,
          includeLocal: container.read(settingsProvider).localLibraryEnabled,
        ),
      ]);
      expect(player.queues, [
        ['/music/a.flac', '/music/b.flac', '/music/c.flac'],
      ]);
      expect(player.starts, [1]);
      expect(tester.takeException(), isNull);
    });
  }

  for (final mornye in [false, true]) {
    testWidgets('an unsearched song plays on into the loaded Songs list '
        '(Mornye: $mornye)', (tester) async {
      final lists = <LibrarySongListRequest>[];
      final player = LibraryPlaybackRecorder();
      await pumpLibrary(
        tester,
        mornye: mornye,
        dates: [DateTime(2026, 1, 12), DateTime(2026, 1, 11), DateTime(2026)],
        overrides: [
          playbackProvider.overrideWith(() => player),
          librarySongListProvider.overrideWith((ref, request) async {
            lists.add(request);
            return const [];
          }),
        ],
      );
      // A tap on the song plays it, as its Play button did.
      await tester.tap(find.text('Song 1').hitTestable());
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(lists, isEmpty);
      expect(player.queues, [
        ['/music/song-0.flac', '/music/song-1.flac', '/music/song-2.flac'],
      ]);
      expect(player.starts, [1]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Mornye keeps its filter button', (tester) async {
    await pumpLibrary(tester, mornye: true);
    final l10n = l10nOf(tester);

    expect(find.byType(M3EButtonGroup), findsNothing);
    expect(findByTooltip(l10n.libraryFilterTitle), findsOneWidget);
  });

  for (final mornye in [false, true]) {
    testWidgets('an empty Playlists page offers Create playlist '
        '(Mornye: $mornye)', (tester) async {
      await pumpLibrary(tester, mornye: mornye, librarySection: 'playlists');
      final l10n = l10nOf(tester);

      expect(find.text(l10n.collectionNoPlaylistsYet), findsOneWidget);
      expect(
        find.text(l10n.collectionCreatePlaylist).hitTestable(),
        findsOneWidget,
      );
      expect(find.text(l10n.mornyeSearch), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Cancel on the menu\'s Delete leaves no playlist selected', (
    tester,
  ) async {
    final now = DateTime(2026);
    await pumpLibrary(
      tester,
      desktop: true,
      mornye: true,
      librarySection: 'playlists',
      playlists: [
        UserPlaylistCollection(
          id: 'example-playlist',
          name: 'Example saved playlist',
          createdAt: now,
          updatedAt: now,
          tracks: const [],
        ),
      ],
    );
    final l10n = l10nOf(tester);
    await tester.tap(
      find.text('Example saved playlist').hitTestable(),
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await pumpFrames(tester);
    await tester.tap(find.text(l10n.collectionDeletePlaylist).hitTestable());
    await pumpFrames(tester);
    expect(find.text(l10n.collectionDeletePlaylistsMessage(1)), findsOneWidget);
    await tester.tap(find.text(l10n.dialogCancel).hitTestable());
    await pumpFrames(tester);
    expect(find.text(l10n.selectionSelected(1)), findsNothing);
    expect(find.byType(SelectionBottomBar), findsNothing);
  });

  testWidgets('a Mornye computer searches Playlists from the toolbar', (
    tester,
  ) async {
    await pumpLibrary(
      tester,
      desktop: true,
      mornye: true,
      librarySection: 'playlists',
    );
    final l10n = l10nOf(tester);
    // One short field named after the page, and no bar across it.
    final field = find.byType(AppSearchField);
    expect(field, findsOneWidget);
    expect(
      find.byKey(const ValueKey('library-toolbar-search')),
      findsOneWidget,
    );
    expect(tester.getSize(field).width, 220);
    expect(tester.getSize(field).height, AppSearchField.compactHeight);
    expect(find.text(l10n.libraryFindIn(l10n.searchPlaylists)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (look, desktop) in [
    ('Material computer', true),
    ('Material tablet', false),
  ]) {
    testWidgets('the Library root searches from the toolbar on a computer '
        'only ($look)', (tester) async {
      await pumpLibrary(tester, desktop: desktop);
      final l10n = l10nOf(tester);
      final toolbar = find.byKey(const ValueKey('library-root-toolbar-search'));
      final field = find.byType(AppSearchField);
      if (!desktop) {
        // The phone's: a tool that opens into a field across the row.
        expect(field, findsNothing);
        await tester.tap(toolButton(l10n.mornyeSearch));
        await pumpFrames(tester);
        expect(toolbar, findsNothing);
        expect(find.text(l10n.librarySearchHint), findsOneWidget);
        expect(tester.getSize(field).height, greaterThan(48));
        return;
      }
      expect(field, findsOneWidget);
      expect(toolbar, findsOneWidget);
      expect(toolButton(l10n.mornyeSearch), findsNothing);
      expect(find.text(l10n.librarySearchHint), findsNothing);
      expect(find.text(l10n.libraryFindIn(l10n.navLibrary)), findsOneWidget);
      final rest = tester.getRect(field);
      expect(rest.width, 220);
      expect(rest.height, AppSearchField.compactHeight);
      // On the toolbar's line, above the large title.
      expect(
        rest.bottom,
        lessThan(tester.getRect(find.text(l10n.navLibrary).last).top),
      );

      final editable = find.descendant(
        of: field,
        matching: find.byType(EditableText),
      );
      await tester.tap(editable, kind: PointerDeviceKind.mouse);
      await tester.enterText(editable, 'nothing like it');
      await tester.pump(const Duration(milliseconds: 400));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      String text() => tester.widget<EditableText>(editable).controller.text;
      expect(text(), 'nothing like it');
      expect(tester.getRect(field), rest);

      await tester.tap(findByTooltip(l10n.dialogClear));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(text(), isEmpty);
      expect(tester.getRect(field), rest);
      expect(tester.takeException(), isNull);
    });
  }

  for (final desktop in [false, true]) {
    for (final mornye in [false, true]) {
      testWidgets('playlists take an order of their own '
          '(desktop: $desktop, Mornye: $mornye)', (tester) async {
        await pumpLibrary(
          tester,
          desktop: desktop,
          mornye: mornye,
          size: desktop ? const Size(1280, 900) : const Size(393, 851),
          librarySection: 'playlists',
          playlists: [
            for (final (index, name) in ['Third', 'Second', 'First'].indexed)
              UserPlaylistCollection(
                id: name,
                name: name,
                createdAt: DateTime(2026, 1, index + 1),
                updatedAt: DateTime(2026, 1, index + 1),
                tracks: const [],
              ),
          ],
        );
        final l10n = l10nOf(tester);
        Finder tool(IconData icon) => find.byWidgetPredicate(
          (widget) => widget is AppIcon && widget.icon == icon,
        );
        final sort = tool(Icons.sort);
        final edit = tool(Icons.swap_vert);
        List<String> shown() {
          final tiles = [
            for (final name in ['First', 'Second', 'Third'])
              (name, tester.getTopLeft(find.byKey(ValueKey('plgrid_$name')))),
          ];
          tiles.sort((a, b) {
            final row = a.$2.dy.compareTo(b.$2.dy);
            return row != 0 ? row : a.$2.dx.compareTo(b.$2.dx);
          });
          return [for (final (name, _) in tiles) name];
        }

        expect(shown(), ['First', 'Second', 'Third']);
        expect(edit, findsNothing);

        await tester.tap(sort);
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.albumSortCustom));
        await tester.pumpAndSettle();
        // The first time, the page that sets the order opens by itself.
        expect(find.byType(PlaylistOrderPage), findsOneWidget);
        final handles = tool(Icons.drag_handle);
        final step =
            tester.getCenter(handles.at(1)).dy -
            tester.getCenter(handles.at(0)).dy;
        final gesture = await tester.startGesture(
          tester.getCenter(handles.at(2)),
        );
        await tester.pump();
        for (var i = 0; i < 10; i++) {
          await gesture.moveBy(Offset(0, -step * 0.25));
          await tester.pump();
        }
        await gesture.up();
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.dialogSave));
        await tester.pumpAndSettle();
        expect(find.byType(PlaylistOrderPage), findsNothing);
        expect(shown(), ['Third', 'First', 'Second']);

        // Another sort hides Edit order and keeps the order for later.
        await tester.tap(sort);
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.searchSortTitleAZ));
        await tester.pumpAndSettle();
        expect(shown(), ['First', 'Second', 'Third']);
        expect(edit, findsNothing);
        await tester.tap(sort);
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.albumSortCustom));
        await tester.pumpAndSettle();
        expect(find.byType(PlaylistOrderPage), findsNothing);
        expect(shown(), ['Third', 'First', 'Second']);
        expect(edit, findsOneWidget);
        expect(tester.takeException(), isNull);
        debugDesktopPlatformOverride = null;
      });
    }
  }

  testWidgets('a Mornye computer sets playlists in the album grid', (
    tester,
  ) async {
    final now = DateTime(2026);
    await pumpLibrary(
      tester,
      desktop: true,
      mornye: true,
      librarySection: 'playlists',
      playlists: [
        for (final name in ['First list', 'Second list'])
          UserPlaylistCollection(
            id: name,
            name: name,
            createdAt: now,
            updatedAt: now,
            tracks: const [],
          ),
      ],
    );
    final l10n = l10nOf(tester);
    // No count row or text button: Create playlist is a toolbar button.
    expect(find.text(l10n.queuePlaylistCount(2)), findsNothing);
    expect(find.text(l10n.collectionCreatePlaylist), findsNothing);
    expect(
      find.byKey(const ValueKey('playlists-toolbar-create')),
      findsOneWidget,
    );
    // Tiles keep the album grid's margin, gap and 13 pt captions.
    final first = tester.getTopLeft(
      find.byKey(const ValueKey('plgrid_First list')),
    );
    final second = tester.getTopLeft(
      find.byKey(const ValueKey('plgrid_Second list')),
    );
    final width = tester
        .getSize(find.byKey(const ValueKey('plgrid_First list')))
        .width;
    expect(first.dx, DesktopAlbumGrid.edge);
    expect(
      second.dx - first.dx - width,
      moreOrLessEquals(DesktopAlbumGrid.spacing),
    );
    expect(tester.widget<Text>(find.text('First list')).style?.fontSize, 13);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a Mornye computer keeps Loved with the playlists, not on Songs',
    (tester) async {
      final now = DateTime(2026);
      final loved = [
        CollectionTrackEntry(
          key: 'example:1',
          addedAt: now,
          track: Track(
            id: 'example:1',
            name: 'Loved song',
            artistName: 'Example Artist',
            albumName: 'Example Album',
            duration: 180,
            source: 'example',
          ),
        ),
      ];
      await pumpLibrary(
        tester,
        desktop: true,
        mornye: true,
        librarySection: 'playlists',
        loved: loved,
      );
      final l10n = l10nOf(tester);
      expect(
        find.byKey(const ValueKey('plgrid_special_loved')),
        findsOneWidget,
      );
      expect(find.text(l10n.collectionLoved), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await pumpLibrary(
        tester,
        desktop: true,
        mornye: true,
        librarySection: 'songs',
        loved: loved,
      );
      // The Songs table lists songs alone.
      expect(find.text(l10n.collectionLoved), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Material counts Loved with the playlists it leads', (
    tester,
  ) async {
    final now = DateTime(2026);
    await pumpLibrary(
      tester,
      loved: [
        for (var i = 0; i < 2; i++)
          CollectionTrackEntry(
            key: 'example:$i',
            addedAt: now,
            track: Track(
              id: 'example:$i',
              name: 'Loved song $i',
              artistName: 'Example Artist',
              albumName: 'Example Album',
              duration: 180,
              source: 'example',
            ),
          ),
      ],
    );
    final l10n = l10nOf(tester);
    await tester.tap(
      find.descendant(
        of: _libraryPages,
        matching: find.textContaining(l10n.searchPlaylists),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    // One tile, Loved with its two songs; no "0 playlists" above it.
    expect(find.text(l10n.itemCount(1)), findsOneWidget);
    expect(find.text(l10n.collectionPlaylistTracks(2)), findsOneWidget);
    expect(find.text(l10n.queuePlaylistCount(0)), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Singles with no singles shows no empty track row', (
    tester,
  ) async {
    await pumpLibrary(
      tester,
      dates: const [],
      withQueueItem: false,
      settings: const AppSettings(
        defaultLibraryView: 'last',
        historyFilterMode: 'singles',
        listeningStatisticsEnabled: false,
      ),
      overrides: [
        libraryCountsProvider.overrideWith(
          (ref, request) async => const QueueLibraryCounts(
            allTrackCount: 12,
            albumCount: 1,
            singleTrackCount: 0,
          ),
        ),
      ],
    );
    await pumpFrames(tester, 40);
    final l10n = l10nOf(tester);
    expect(find.text(l10n.queueEmptySingles), findsOneWidget);
    expect(find.text(l10n.queueTrackCount(0)), findsNothing);
    // Filter is the way back to Albums.
    expect(toolButton(l10n.libraryFilterTitle), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Genres tab offers Retry when it cannot load', (
    tester,
  ) async {
    var attempts = 0;
    await pumpLibrary(
      tester,
      overrides: [
        libraryGenresProvider.overrideWith((ref) async {
          attempts++;
          if (attempts == 1) throw StateError('unreadable index');
          return const <LibraryBrowseEntry>[];
        }),
      ],
    );
    final l10n = l10nOf(tester);
    await tester.tap(
      find.descendant(
        of: _libraryPages,
        matching: find.text(l10n.libraryGenres),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text(l10n.libraryGenresLoadFailed), findsOneWidget);
    expect(find.text(l10n.libraryGenresEmpty), findsNothing);

    await tester.tap(find.text(l10n.dialogRetry).hitTestable());
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(attempts, 2);
    expect(find.text(l10n.libraryGenresEmpty), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  const localLibrarySettings = AppSettings(
    defaultLibraryView: 'all',
    historyViewMode: 'list',
    listeningStatisticsEnabled: false,
    localLibraryEnabled: true,
  );
  const morning = FolderPlaylist(
    LocalLibrarySource(id: 'music', path: '/music', displayName: 'Music'),
    'Morning.m3u',
    '/music/Morning.m3u',
    {},
  );

  testWidgets('folder discovery adds playlists without rebuilding Songs', (
    tester,
  ) async {
    final folders = Completer<List<FolderPlaylist>>();
    await pumpLibrary(
      tester,
      settings: localLibrarySettings,
      size: const Size(412, 915),
      dates: List.filled(90, DateTime(2026, 1, 12)),
      overrides: [
        folderPlaylistsProvider.overrideWith((ref) => folders.future),
      ],
    );
    final rows = find.byType(TrackCard).evaluate().toSet();
    expect(rows, isNotEmpty);
    var rebuilds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (rows.contains(element)) rebuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);

    final playlists = find.byKey(const ValueKey('library-page-pill-4'));
    folders.complete(const [morning]);
    await tester.pump();
    await tester.pump();
    expect(rebuilds, 0);
    await tester.ensureVisible(playlists);
    await tester.tap(playlists);
    await tester.pumpAndSettle();
    expect(find.text('Morning'), findsOneWidget);
    expect(find.text(l10nOf(tester).queuePlaylistCount(1)), findsOneWidget);
  });

  testWidgets('Playlists receives late files without rebuilding the pager', (
    tester,
  ) async {
    final folders = Completer<List<FolderPlaylist>>();
    await pumpLibrary(
      tester,
      settings: localLibrarySettings.copyWith(
        defaultLibraryView: 'last',
        historyFilterMode: 'playlists',
      ),
      dates: [DateTime(2026, 1, 12)],
      withQueueItem: false,
      size: const Size(412, 915),
      overrides: [
        folderPlaylistsProvider.overrideWith((ref) => folders.future),
      ],
    );
    expect(find.text('Morning'), findsNothing);
    final pager = tester.widget<PageView>(find.byType(PageView).first);
    folders.complete(const [morning]);
    await tester.pumpAndSettle();
    expect(find.text('Morning'), findsOneWidget);
    expect(tester.widget<PageView>(find.byType(PageView).first), same(pager));
  });

  testWidgets('the first folder playlist reveals search and its card', (
    tester,
  ) async {
    final folders = Completer<List<FolderPlaylist>>();
    await pumpLibrary(
      tester,
      settings: localLibrarySettings.copyWith(
        defaultLibraryView: 'last',
        historyFilterMode: 'playlists',
      ),
      dates: const [],
      withQueueItem: false,
      size: const Size(412, 915),
      overrides: [
        folderPlaylistsProvider.overrideWith((ref) => folders.future),
      ],
    );
    final search = toolButton(l10nOf(tester).mornyeSearch);
    expect(search, findsNothing);
    folders.complete(const [morning]);
    await tester.pumpAndSettle();
    expect(search, findsOneWidget);
    expect(find.text('Morning'), findsOneWidget);
  });

  testWidgets('the phone search field survives the first Library counts', (
    tester,
  ) async {
    final counts = Completer<QueueLibraryCounts>();
    await pumpLibrary(
      tester,
      size: const Size(412, 915),
      overrides: [
        libraryCountsProvider.overrideWith((ref, request) => counts.future),
      ],
    );
    final l10n = l10nOf(tester);
    await tester.tap(toolButton(l10n.mornyeSearch));
    await pumpFrames(tester, 20);
    final editor = find.descendant(
      of: find.byType(AppSearchField),
      matching: find.byType(EditableText),
    );
    final focus = tester.widget<EditableText>(editor).focusNode;
    expect(focus.hasPrimaryFocus, isTrue);
    counts.complete(
      const QueueLibraryCounts(
        allTrackCount: 80,
        albumCount: 12,
        singleTrackCount: 1,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text(l10n.queueTrackCount(80)), findsOneWidget);
    expect(tester.widget<EditableText>(editor).focusNode, same(focus));
    expect(focus.hasPrimaryFocus, isTrue);
  });

  for (final mornye in [false, true]) {
    testWidgets('an empty Library shows a running first scan '
        '(Mornye: $mornye)', (tester) async {
      await pumpLibrary(
        tester,
        mornye: mornye,
        dates: const [],
        withQueueItem: false,
        settings: localLibrarySettings,
        local: LocalLibraryState(
          isScanning: true,
          scanTotalFiles: 200,
          scanProgress: 40,
        ),
      );
      final l10n = l10nOf(tester);

      expect(find.text(l10n.libraryScanning), findsOneWidget);
      expect(find.text(l10n.libraryScanProgress('40', 200)), findsOneWidget);
      expect(find.text(l10n.queueEmptyHistory), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an empty Library after a failed scan points to the Library '
        'settings (Mornye: $mornye)', (tester) async {
      await pumpLibrary(
        tester,
        mornye: mornye,
        dates: const [],
        withQueueItem: false,
        settings: localLibrarySettings,
        local: LocalLibraryState(
          sources: const [
            LocalLibrarySource(
              id: 'music',
              path: '/music',
              displayName: 'Music',
              lastScanError: 'Folder is not readable',
            ),
          ],
        ),
      );
      final l10n = l10nOf(tester);

      expect(find.text(l10n.libraryScanFailedEmpty), findsOneWidget);
      expect(find.text(l10n.libraryOpenSettings).hitTestable(), findsOneWidget);
      expect(find.text(l10n.queueEmptyHistory), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final local in [true, false]) {
    testWidgets('an empty Library on a Material phone offers one way to fill '
        'it (local Library: $local)', (tester) async {
      await pumpLibrary(
        tester,
        size: const Size(390, 844),
        dates: const [],
        withQueueItem: false,
        settings: local
            ? localLibrarySettings
            : localLibrarySettings.copyWith(localLibraryEnabled: false),
      );
      final l10n = l10nOf(tester);

      expect(find.text(l10n.libraryEmptySongsTitle), findsOneWidget);
      expect(find.text(l10n.libraryEmptySongsMessage), findsOneWidget);
      expect(find.byType(StateBadge).hitTestable(), findsOneWidget);
      final action = local ? l10n.libraryOpenSettings : l10n.mornyeSearch;
      expect(find.text(action).hitTestable(), findsOneWidget);
      expect(find.text(l10n.queueEmptyHistory), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('date headers are start-aligned text headers', (tester) async {
    await pumpLibrary(tester, dates: [DateTime(2020, 1, 10), DateTime.now()]);
    final handle = tester.ensureSemantics();
    final colors = Theme.of(tester.element(find.byType(QueueTab))).colorScheme;

    for (final label in ['Today', 'January 2020']) {
      final header = find.text(label);
      expect(tester.widget<Text>(header).style?.color, colors.primary);
      final band = find
          .ancestor(of: header, matching: find.byType(ColoredBox))
          .first;
      // A tablet's months line up with the covers inside the boxed rows.
      expect(
        tester.getRect(header).left,
        moreOrLessEquals(tester.getRect(band).left + 28),
      );
      expect(tester.getSemantics(header), isSemantics(isHeader: true));
    }
    handle.dispose();
  });

  testWidgets('a rebuild with unchanged rows reuses the month sections', (
    tester,
  ) async {
    await pumpLibrary(
      tester,
      dates: [
        for (var day = 1; day <= 6; day++) DateTime(2026, 3, day),
        DateTime(2025, 12, 24),
      ],
    );
    final sectionList = find.byWidgetPredicate(
      (widget) => widget.runtimeType.toString() == '_LibrarySectionList',
    );
    // Read the private list's sections without adding a test hook.
    List<Object?> sections() =>
        // ignore: avoid_dynamic_calls
        (tester.widget(sectionList) as dynamic).sections as List<Object?>;
    final widgetBefore = tester.widget(sectionList);
    final before = sections();
    expect(before, hasLength(2));

    // Badge text is display-only: the Library rebuilds with the same rows.
    ProviderScope.containerOf(tester.element(find.byType(QueueTab)))
        .read(settingsProvider.notifier)
        .setLibraryQualityLabelMode(AppSettings.libraryQualityLabelFileFormat);
    await tester.pump();

    expect(tester.widget(sectionList), isNot(same(widgetBefore)));
    expect(sections(), same(before));
  });

  for (final (mornye, desktop) in [
    (false, false),
    (true, false),
    (true, true),
  ]) {
    testWidgets('Filters offer each Library folder and the search follows '
        'the one chosen (Mornye: $mornye, desktop: $desktop)', (tester) async {
      final searches = <LibrarySearchRequest>[];
      final browses = <LibraryBrowseRequest>[];
      await pumpLibrary(
        tester,
        mornye: mornye,
        desktop: desktop,
        settings: const AppSettings(
          defaultLibraryView: 'all',
          historyViewMode: 'list',
          listeningStatisticsEnabled: false,
          localLibraryEnabled: true,
        ),
        local: LocalLibraryState(
          sources: const [
            LocalLibrarySource(
              id: 'studio',
              path: '/music/studio',
              displayName: 'Studio',
            ),
            LocalLibrarySource(
              id: 'shelf',
              path: 'network://shelf/music',
              displayName: 'Shelf',
              available: false,
            ),
          ],
        ),
        overrides: [
          ...emptyLibraryLyrics,
          librarySearchProvider.overrideWith((ref, request) async {
            searches.add(request);
            return [];
          }),
          libraryTypoSearchProvider.overrideWith((ref, request) async => []),
          libraryBrowsePageLoaderProvider.overrideWithValue((page) async {
            browses.add(page.browse);
            return const LibraryBrowsePage([
              LibraryBrowseEntry(
                source: 'local',
                key: 'studio artist',
                name: 'Studio Artist',
                artist: 'Studio Artist',
                samplePath: '',
                trackCount: 2,
              ),
            ]);
          }),
        ],
      );
      final l10n = l10nOf(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(QueueTab)),
      );
      Future<void> settle() async {
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      if (mornye && !desktop) {
        await openMoreFilters(tester);
      } else {
        await tester.tap(
          mornye
              ? findByTooltip(l10n.libraryFilterTitle).hitTestable()
              : toolButton(l10n.libraryFilterTitle),
        );
        await settle();
      }
      final away = l10n.librarySourceUnavailable('Shelf');
      if (desktop) {
        await tester.tap(
          find.byWidgetPredicate(
            (widget) =>
                widget is SettingsFormPopUp &&
                widget.semanticLabel == l10n.libraryFilterSource,
          ),
        );
        await settle();
        expect(find.text(l10n.librarySourceAll), findsWidgets);
        expect(find.text(away), findsOneWidget);
        await tester.tap(find.text('Studio').last);
      } else {
        Finder chip(String label) => find.widgetWithText(AppChoiceChip, label);
        expect(chip(l10n.librarySourceAll), findsOneWidget);
        expect(chip(l10n.libraryFilterDownloaded), findsOneWidget);
        expect(chip(l10n.libraryFilterLocal), findsOneWidget);
        // The folder that is away is listed and cannot be chosen.
        await tester.tap(chip(away));
        await tester.pump();
        await tester.tap(chip('Studio'));
      }
      await settle();
      await tester.ensureVisible(find.text(l10n.libraryFilterApply));
      await tester.tap(find.text(l10n.libraryFilterApply));
      await settle();
      expect(container.read(librarySourceProvider), 'folder:studio');

      if (!mornye) {
        // Artists has no Filter tool: it follows and says so.
        await tester.tap(find.text(l10n.searchArtists).hitTestable());
        await settle();
        expect(browses.last.artists, isTrue);
        expect(browses.last.source, 'folder:studio');
        expect(find.text(l10n.librarySourceShowing('Studio')), findsOneWidget);
        await tester.tap(toolButton(l10n.mornyeSearch));
        await settle();
      }

      await tester.enterText(
        find.descendant(
          of: find.byType(AppSearchField),
          matching: find.byType(EditableText),
        ),
        'Track',
      );
      await settle();
      expect(searches, isNotEmpty);
      expect(
        searches.every((request) => request.source == 'folder:studio'),
        isTrue,
      );
      expect(find.text(l10n.librarySourceShowing('Studio')), findsOneWidget);

      // The note gives the whole Library back, to the search as well.
      searches.clear();
      await tester.tap(find.text(l10n.librarySourceShowAll));
      await settle();
      expect(container.read(librarySourceProvider), isNull);
      expect(searches, isNotEmpty);
      expect(searches.every((request) => request.source == null), isTrue);
      expect(find.byKey(const ValueKey('library-source-note')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
