import 'dart:async';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/rendering.dart' show RenderSliver;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/artist_picture_provider.dart';
import 'package:mornye/providers/collection_suggestions_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/library_tracks_folder_screen.dart';
import 'package:mornye/services/collection_suggestions.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/collection_hero/collection_collage.dart';
import 'package:mornye/widgets/collection_hero/hero_artist_portrait.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:mornye/widgets/collection_suggestions_section.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/late_part.dart';

import 'support/fixed_settings.dart';

Track _track(String id) => Track(
  id: id,
  name: 'Song $id',
  artistName: 'Artist',
  albumName: 'Album',
  duration: 200,
);

final _entries = [
  for (var i = 0; i < 3; i++)
    CollectionTrackEntry(
      key: '$i',
      track: _track('$i'),
      addedAt: DateTime(2026),
    ),
];

/// A playlist whose songs are read when [loaded] completes.
class _Collections extends LibraryCollectionsNotifier {
  _Collections(this.loaded);

  final Future<void> loaded;

  LibraryCollectionsState _state(List<CollectionTrackEntry>? entries) =>
      LibraryCollectionsState(
        isLoaded: true,
        playlists: [
          UserPlaylistCollection(
            id: 'p',
            name: 'Evening',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
            tracks: entries ?? const [],
            tracksLoaded: entries != null,
            trackKeys: {for (final entry in _entries) entry.key},
          ),
        ],
      );

  @override
  LibraryCollectionsState build() => _state(null);

  @override
  Future<void> ensurePlaylistLoaded(String playlistId) async {
    await loaded;
    state = _state(_entries);
  }

  void empty() => state = _state(const []);
}

Widget _app(Widget home, {List<Object> overrides = const []}) => ProviderScope(
  overrides: [
    settingsProvider.overrideWith(FixedSettingsNotifier.new),
    currentMediaItemProvider.overrideWithBuild(
      (_, _) => Stream<MediaItem?>.value(null),
    ),
    ...overrides.cast(),
  ],
  child: MaterialApp(
    theme: AppTheme.light(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  ),
);

void main() {
  for (final sliver in [false, true]) {
    testWidgets('a closed late part drops its child (sliver: $sliver)', (
      tester,
    ) async {
      const key = ValueKey('late');
      const part = SizedBox(key: key, width: 110, height: 100);
      Future<void> show(bool visible, {bool reduced = false}) =>
          tester.pumpWidget(
            _app(
              MediaQuery(
                data: MediaQueryData(reduceMotion: reduced),
                child: sliver
                    ? CustomScrollView(
                        slivers: [
                          LateSliver(
                            sliver: visible
                                ? const SliverToBoxAdapter(child: part)
                                : null,
                          ),
                        ],
                      )
                    : Center(child: LatePart(child: visible ? part : null)),
              ),
            ),
          );
      final content = find.byKey(key, skipOffstage: false);
      await show(true);
      final first = tester.element(content);
      await show(false);
      await tester.pump(const Duration(milliseconds: 30));
      expect(tester.element(content), same(first));
      // The fade can be interrupted without throwing away the live child.
      await show(true);
      await tester.pumpAndSettle();
      expect(tester.element(content), same(first));
      await show(false);
      await tester.pumpAndSettle();
      expect(content, findsNothing);
      await show(true);
      await tester.pumpAndSettle();
      await show(false);
      await tester.pump(const Duration(milliseconds: 30));
      await show(false, reduced: true);
      expect(content, findsNothing);
      await show(true, reduced: true);
      expect(content, findsOneWidget);
      await show(false, reduced: true);
      expect(content, findsNothing);
    });
  }

  testWidgets('a closing sliver leaves room to build the rows in view', (
    tester,
  ) async {
    final scroll = ScrollController(initialScrollOffset: 320);
    addTearDown(scroll.dispose);
    Future<void> show(bool visible) => tester.pumpWidget(
      _app(
        CustomScrollView(
          controller: scroll,
          scrollCacheExtent: const ScrollCacheExtent.pixels(0),
          slivers: [
            LateSliver(
              sliver: visible
                  ? const SliverToBoxAdapter(child: SizedBox(height: 800))
                  : null,
            ),
            SliverFixedExtentList.builder(
              itemExtent: 40,
              itemCount: 50,
              itemBuilder: (_, index) => Text('Row $index'),
            ),
          ],
        ),
      ),
    );
    await show(true);
    await show(false);
    await tester.pump(const Duration(milliseconds: 40));
    final part = tester.renderObject<RenderSliver>(find.byType(LateSliver));
    final geometry = part.geometry!;
    expect(geometry.scrollExtent, inExclusiveRange(0, 800));
    expect(geometry.cacheExtent, closeTo(geometry.paintExtent, 0.001));
    final lastFullRow =
        ((scroll.position.viewportDimension - geometry.paintExtent) / 40)
            .floor() -
        1;
    expect(find.text('Row $lastFullRow'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('a part that comes late opens in its own place', (tester) async {
    Future<void> show(Widget? part) => tester.pumpWidget(
      _app(
        CustomScrollView(
          slivers: [
            LateSliver(
              sliver: part == null ? null : SliverToBoxAdapter(child: part),
            ),
            const SliverToBoxAdapter(
              child: SizedBox(key: ValueKey('after'), height: 40),
            ),
          ],
        ),
      ),
    );
    double after() => tester.getTopLeft(find.byKey(const ValueKey('after'))).dy;

    await show(null);
    expect(after(), 0);
    await show(const SizedBox(height: 100));
    expect(after(), 0);
    await tester.pump(const Duration(milliseconds: 40));
    expect(after(), inExclusiveRange(0, 100));
    await tester.pumpAndSettle();
    expect(after(), 100);
    // It closes the same way.
    await show(null);
    await tester.pump(const Duration(milliseconds: 40));
    expect(after(), inExclusiveRange(0, 100));
    await tester.pumpAndSettle();
    expect(after(), 0);

    // One that was there from the start never opens.
    await tester.pumpWidget(const SizedBox());
    await show(const SizedBox(height: 100));
    expect(after(), 100);
  });

  testWidgets('an artist found late does not push the name in one frame', (
    tester,
  ) async {
    final found = Completer<ArtistPortrait?>();
    await tester.pumpWidget(
      _app(
        const Row(
          children: [
            HeroArtistPortrait(artist: 'Artist'),
            Text('Artist', key: ValueKey('name')),
          ],
        ),
        overrides: [
          libraryArtistPictureProvider.overrideWith((_, _) => found.future),
        ],
      ),
    );
    double name() => tester.getTopLeft(find.byKey(const ValueKey('name'))).dx;
    expect(name(), 0);
    found.complete((uri: '/missing/artist.jpg', custom: false));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(name(), inExclusiveRange(0, 56));
    await tester.pumpAndSettle();
    expect(name(), 56);
  });

  testWidgets('a playlist opens with its count and buttons before its songs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final loaded = Completer<void>();
    await tester.pumpWidget(
      _app(
        const LibraryTracksFolderScreen(
          mode: LibraryTracksFolderMode.playlist,
          playlistId: 'p',
        ),
        overrides: [
          libraryCollectionsProvider.overrideWith(
            () => _Collections(loaded.future),
          ),
          collectionSuggestionsProvider.overrideWith(
            (_, _) async => CollectionSuggestions.empty,
          ),
        ],
      ),
    );
    await tester.pump();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(LibraryTracksFolderScreen)),
    );
    expect(find.text(l10n.tracksCount(3)), findsOneWidget);
    expect(
      tester.widget<HeaderShareMore>(find.byType(HeaderShareMore)).onShare,
      isNotNull,
    );
    final shuffle = find.byKey(const ValueKey('collection-shuffle'));
    expect(shuffle, findsOneWidget);
    final place = tester.getRect(shuffle);
    // Nothing to play yet: a tap does nothing.
    await tester.tap(shuffle);
    await tester.pump();
    expect(tester.takeException(), isNull);

    loaded.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Song 0'), findsOneWidget);
    expect(tester.getRect(shuffle), place);
  });

  testWidgets('another round of suggestions keeps the last until it is there', (
    tester,
  ) async {
    final second = Completer<CollectionSuggestions>();
    await tester.pumpWidget(
      _app(
        const Scaffold(
          body: CustomScrollView(
            slivers: [
              CollectionSuggestionsSliver(collectionKey: 'example', tracks: []),
            ],
          ),
        ),
        overrides: [
          collectionSuggestionsProvider.overrideWith(
            (_, request) => request.round == 0
                ? CollectionSuggestions(tracks: [_track('one')], related: true)
                : second.future,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Song one'), findsOneWidget);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(CollectionSuggestionsSliver)),
    );
    await tester.tap(find.byTooltip(l10n.collectionSuggestionsRefresh));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Song one'), findsOneWidget);
    second.complete(
      CollectionSuggestions(tracks: [_track('two')], related: true),
    );
    await tester.pumpAndSettle();
    expect(find.text('Song one'), findsNothing);
    expect(find.text('Song two'), findsOneWidget);
  });

  testWidgets('the main button fades to the colours of its cover', (
    tester,
  ) async {
    Future<void> show(Color seed) => tester.pumpWidget(
      _app(
        Theme(
          data: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: seed,
              brightness: Brightness.dark,
            ),
          ),
          child: Center(
            child: SizedBox.square(
              dimension: 80,
              child: HeroMainButton(
                icon: Icons.play_arrow,
                label: 'Play',
                onPressed: () {},
              ),
            ),
          ),
        ),
      ),
    );
    Color? icon() => tester.widget<AppIcon>(find.byType(AppIcon)).color;

    await show(Colors.green);
    final before = icon();
    await show(Colors.purple);
    await tester.pump();
    expect(icon(), before);
    await tester.pump(const Duration(milliseconds: 40));
    final between = icon();
    await tester.pumpAndSettle();
    expect(between, isNot(before));
    expect(icon(), isNot(between));
  });

  testWidgets('a round button of the row fades to them too', (tester) async {
    Future<void> show(Color seed) => tester.pumpWidget(
      _app(
        Theme(
          data: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: seed)),
          child: Center(
            child: HeroRowButton(
              icon: Icons.shuffle,
              label: 'Shuffle',
              onPressed: () {},
            ),
          ),
        ),
      ),
    );
    Color? fill() => tester
        .widget<ExpressiveIconButton>(find.byType(ExpressiveIconButton))
        .backgroundColor;

    await show(Colors.green);
    final before = fill();
    await show(Colors.purple);
    expect(fill(), before);
    await tester.pump(const Duration(milliseconds: 40));
    final between = fill();
    await tester.pumpAndSettle();
    expect(between, isNot(before));
    expect(fill(), isNot(between));
  });

  testWidgets('a collage cover stays while its next song is looked up', (
    tester,
  ) async {
    final second = Completer<String?>();
    Future<void> show(Track track) => tester.pumpWidget(
      _app(
        CollageTrackCover(
          track: track,
          size: 80,
          placeholder: (_) => const Text('glyph'),
        ),
        overrides: [
          localLibraryCoverProvider.overrideWith(
            (_, request) => request.trackName == 'Song a'
                ? '/missing/first.jpg'
                : second.future,
          ),
        ],
      ),
    );
    String? url() => tester
        .widget<LocalOrNetworkCoverImage>(find.byType(LocalOrNetworkCoverImage))
        .url;
    await show(_track('a'));
    await tester.pump();
    expect(url(), '/missing/first.jpg');
    // A sort lets another song of the album stand for it.
    await show(_track('b'));
    await tester.pump();
    expect(url(), '/missing/first.jpg');
    second.complete('/missing/second.jpg');
    await tester.pump();
    await tester.pump();
    expect(url(), '/missing/second.jpg');
  });

  testWidgets('a playlist keeps its cover behind Find and lets it fade out', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var lookups = 0;
    final collections = _Collections(Future<void>.value());
    await tester.pumpWidget(
      _app(
        const LibraryTracksFolderScreen(
          mode: LibraryTracksFolderMode.playlist,
          playlistId: 'p',
        ),
        overrides: [
          libraryCollectionsProvider.overrideWith(() => collections),
          collectionSuggestionsProvider.overrideWith(
            (_, _) async => CollectionSuggestions.empty,
          ),
          localLibraryCoverProvider.overrideWith((_, _) async => null),
          localLibraryFirstCoverProvider.overrideWith((_, _) async {
            lookups++;
            return '/missing/cover.jpg';
          }),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final header = find.byWidgetPredicate(
      (widget) =>
          widget is LocalOrNetworkCoverImage &&
          widget.url == '/missing/cover.jpg',
    );
    expect(header, findsWidgets);
    expect(lookups, 1);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(LibraryTracksFolderScreen)),
    );
    await tester.tap(find.byTooltip('Show menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.collectionFindInList));
    await tester.pumpAndSettle();
    expect(header, findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(header, findsWidgets);
    expect(lookups, 1);
    await tester.pumpAndSettle();

    collections.empty();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(header, findsWidgets);
    await tester.pumpAndSettle();
    expect(header, findsNothing);
  });

  testWidgets('a collage that comes late fades in over the single cover', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        CollageArrival(
          before: (_) => const Text('cover'),
          child: const Text('collage'),
        ),
      ),
    );
    expect(find.text('cover'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('cover'), findsNothing);
    expect(find.text('collage'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app(const CollageArrival(child: Text('collage'))));
    expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 1);
  });
}
