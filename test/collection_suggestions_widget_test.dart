import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/collection_suggestions_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/collection_suggestions.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/collection_suggestions_section.dart';
import 'package:mornye/widgets/desktop/track_list_table.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/preview_button.dart';
import 'package:mornye/widgets/track_card.dart';

import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

const _fresh = Track(
  id: 'fresh',
  name: 'Fresh song',
  artistName: 'Fresh artist',
  albumName: 'Album',
  duration: 180,
);

class _CountingTrack extends Track {
  _CountingTrack(int index)
    : super(
        id: '$index',
        name: 'Song $index',
        artistName: 'Artist $index',
        albumName: 'Album',
        duration: 180,
      );

  static int reads = 0;

  @override
  String get name {
    reads++;
    return super.name;
  }

  @override
  String get artistName {
    reads++;
    return super.artistName;
  }

  @override
  String? get isrc {
    reads++;
    return super.isrc;
  }
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);

  void publish(List<Track> tracks) {
    final date = DateTime.utc(2026);
    state = state.copyWith(
      playlists: [
        UserPlaylistCollection(
          id: 'example-playlist',
          name: 'Example playlist',
          createdAt: date,
          updatedAt: date,
          tracks: [
            for (final track in tracks)
              CollectionTrackEntry(key: track.id, track: track, addedAt: date),
          ],
        ),
      ],
    );
  }
}

Widget _app(
  ProviderContainer container,
  Widget child, {
  required bool mornye,
}) => UncontrolledProviderScope(
  container: container,
  child: MaterialApp(
    theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  ),
);

void main() {
  testWidgets('a collection end uses the latest data and stays mounted', (
    tester,
  ) async {
    final controller = ScrollController(initialScrollOffset: 2100);
    addTearDown(controller.dispose);
    final builds = <String>[];
    Widget page(String collection, String value) => Directionality(
      textDirection: TextDirection.ltr,
      child: CustomScrollView(
        controller: controller,
        slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: 2000)),
          CollectionEndSliver(
            key: ValueKey(collection),
            builder: (_) {
              builds.add(value);
              return const [SliverToBoxAdapter(child: SizedBox(height: 900))];
            },
          ),
        ],
      ),
    );
    // A restored offset can already be inside this section.
    await tester.pumpWidget(page('first', 'restored'));
    expect(controller.offset, 2100);
    controller.jumpTo(0);
    await tester.pump();
    controller.jumpTo(1900);
    await tester.pump();
    expect(builds, ['restored']);
    controller.jumpTo(0);
    await tester.pump();
    await tester.pumpWidget(page('second', 'old'));
    await tester.pumpWidget(page('second', 'updated'));
    expect(builds, ['restored']);
    controller.jumpTo(1900);
    await tester.pump();
    expect(builds, ['restored', 'updated']);
  });

  for (final desktop in [false, true]) {
    for (final mornye in [false, true]) {
      testWidgets(
        'reuses filtering on parent builds, desktop=$desktop Mornye=$mornye',
        (tester) async {
          debugDesktopPlatformOverride = desktop;
          addTearDown(() => debugDesktopPlatformOverride = null);
          final collection = [for (var i = 0; i < 200; i++) _CountingTrack(i)];
          var suggestions = const CollectionSuggestions(
            tracks: [_fresh],
            related: true,
          );
          final snapshot = Provider<CollectionSuggestions>(
            (ref) => suggestions,
          );
          final container = ProviderContainer(
            overrides: [
              settingsProvider.overrideWith(FixedSettingsNotifier.new),
              currentMediaItemProvider.overrideWithBuild(
                (ref, notifier) => Stream.value(null),
              ),
              collectionSuggestionsProvider.overrideWith(
                (ref, request) async => ref.watch(snapshot),
              ),
            ],
          );
          addTearDown(container.dispose);
          final parent = ValueNotifier(0);
          addTearDown(parent.dispose);
          final tracks = <Track>[...collection];
          await tester.pumpWidget(
            _app(
              container,
              ValueListenableBuilder<int>(
                valueListenable: parent,
                builder: (context, value, child) => CustomScrollView(
                  slivers: [
                    CollectionSuggestionsSliver(
                      collectionKey: 'album:example',
                      tracks: [...tracks],
                    ),
                  ],
                ),
              ),
              mornye: mornye,
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Fresh song'), findsOneWidget);
          final first = desktop
              ? tester
                    .widget<TrackListTable>(find.byType(TrackListTable))
                    .tracks
              : null;
          _CountingTrack.reads = 0;
          for (var build = 1; build <= 5; build++) {
            parent.value = build;
            await tester.pump();
            if (desktop) {
              expect(
                identical(
                  tester
                      .widget<TrackListTable>(find.byType(TrackListTable))
                      .tracks,
                  first,
                ),
                isTrue,
              );
            }
          }
          expect(_CountingTrack.reads, 0);
          tracks[100] = _fresh;
          parent.value++;
          await tester.pumpAndSettle();
          expect(find.text('Fresh song'), findsNothing);
          tracks[100] = collection[100];
          parent.value++;
          await tester.pumpAndSettle();
          expect(find.text('Fresh song'), findsOneWidget);
          suggestions = CollectionSuggestions(
            tracks: [_fresh.copyWith(name: 'Refreshed song')],
            related: false,
          );
          container.invalidate(snapshot);
          await tester.pumpAndSettle();
          expect(find.text('Fresh song'), findsNothing);
          expect(find.text('Refreshed song'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }

  for (final mornye in [false, true]) {
    testWidgets('suggestions on a computer, Mornye=$mornye', (tester) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = const Size(1000, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(null),
          ),
          collectionSuggestionsProvider.overrideWith(
            (ref, request) async =>
                const CollectionSuggestions(tracks: [_fresh], related: true),
          ),
        ],
      );
      addTearDown(container.dispose);
      const own = Track(
        id: 'own',
        name: 'Own song',
        artistName: 'Own artist',
        albumName: 'Album',
        duration: 200,
      );
      await tester.pumpWidget(
        _app(
          container,
          CustomScrollView(
            slivers: [
              TrackListTable(
                tracks: const [own],
                ids: const ['own'],
                isInHistory: const [false],
                selectedIds: const {},
                onSelect: (_, _, _) {},
                onActivate: (_) {},
                showArtwork: true,
                showAlbum: true,
              ),
              const CollectionSuggestionsSliver(
                collectionKey: 'playlist:example',
                tracks: [own],
              ),
            ],
          ),
          mornye: mornye,
        ),
      );
      await tester.pumpAndSettle();

      // Mornye continues the table above: one column header, no number.
      expect(find.text('Artist'), mornye ? findsOneWidget : findsNWidgets(2));
      expect(find.text('1'), mornye ? findsOneWidget : findsNWidgets(2));
      final title = tester.widget<Text>(find.text('Suggested songs'));
      expect(title.style?.fontSize, mornye ? 15 : isNot(15));
      // The columns stay under those of the table above.
      expect(
        tester.getTopLeft(find.text('Fresh artist')).dx,
        mornye
            ? tester.getTopLeft(find.text('Own artist')).dx
            : lessThan(tester.getTopLeft(find.text('Own artist')).dx),
      );
      if (mornye) {
        expect(
          tester.getTopLeft(find.text('Suggested songs')).dx,
          tester.getTopLeft(find.text('Title')).dx,
        );
      }

      // Mornye shows the add button on every row, at the row's end under
      // the refresh button; Material shows it with the pointer on the row.
      final add = findByTooltip('Add to playlist');
      final fade = find.ancestor(
        of: add,
        matching: find.byType(AnimatedOpacity),
      );
      if (mornye) {
        expect(fade, findsNothing);
        expect(
          tester.getCenter(add).dx,
          tester.getCenter(findByTooltip('Suggest other songs')).dx,
        );
      } else {
        expect(tester.widget<AnimatedOpacity>(fade.first).opacity, 0);
      }
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.text('Fresh song')));
      await tester.pumpAndSettle();
      // The add button and More fit the row's end.
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final ownQuality in [null, 'FLAC']) {
    testWidgets('on a Mornye computer suggestions keep the columns of the '
        'table above (its quality: $ownQuality)', (tester) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = const Size(1000, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // The suggestion names a quality when the table above names none,
      // and the other way round.
      final fresh = Track(
        id: 'fresh',
        name: 'Fresh song',
        artistName: 'Fresh artist',
        albumName: 'Fresh album',
        duration: 180,
        audioQuality: ownQuality == null ? 'MP3' : null,
      );
      final own = Track(
        id: 'own',
        name: 'Own song',
        artistName: 'Own artist',
        albumName: 'Own album',
        duration: 200,
        audioQuality: ownQuality,
      );
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(null),
          ),
          collectionSuggestionsProvider.overrideWith(
            (ref, request) async =>
                CollectionSuggestions(tracks: [fresh], related: true),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        _app(
          container,
          CustomScrollView(
            slivers: [
              TrackListTable(
                tracks: [own],
                ids: const ['own'],
                isInHistory: const [false],
                selectedIds: const {},
                onSelect: (_, _, _) {},
                onActivate: (_) {},
                showArtwork: true,
                showAlbum: true,
              ),
              CollectionSuggestionsSliver(
                collectionKey: 'playlist:example',
                tracks: [own],
              ),
            ],
          ),
          mornye: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('MP3'), findsNothing);
      for (final (above, below) in [
        ('Own artist', 'Fresh artist'),
        ('Own album', 'Fresh album'),
      ]) {
        expect(
          tester.getTopLeft(find.text(below)).dx,
          tester.getTopLeft(find.text(above)).dx,
        );
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('the add button follows a change of theme on a Mornye computer', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(null),
        ),
        collectionSuggestionsProvider.overrideWith(
          (ref, request) async =>
              const CollectionSuggestions(tracks: [_fresh], related: true),
        ),
      ],
    );
    addTearDown(container.dispose);
    Future<void> pump(Brightness brightness) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: MornyeTheme.build(brightness),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(
              body: CustomScrollView(
                slivers: [
                  CollectionSuggestionsSliver(
                    collectionKey: 'example',
                    tracks: [],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Color? ink() => tester
        .widget<AppIcon>(
          find.byWidgetPredicate(
            (widget) =>
                widget is AppIcon && widget.icon == Icons.add_circle_outline,
          ),
        )
        .color;
    await pump(Brightness.light);
    expect(
      ink(),
      MornyeTheme.build(Brightness.light).colorScheme.onSurfaceVariant,
    );
    await pump(Brightness.dark);
    expect(
      ink(),
      MornyeTheme.build(Brightness.dark).colorScheme.onSurfaceVariant,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('under an album list a Mornye computer follows its insets', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(null),
        ),
        collectionSuggestionsProvider.overrideWith(
          (ref, request) async =>
              const CollectionSuggestions(tracks: [_fresh], related: true),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      _app(
        container,
        const CustomScrollView(
          slivers: [
            CollectionSuggestionsSliver(
              collectionKey: 'album:example',
              tracks: [],
              albumLayout: true,
            ),
          ],
        ),
        mornye: true,
      ),
    );
    await tester.pumpAndSettle();
    // The heading and covers start with the album's disc headings and
    // footer, the text takes the album rows' size, and the add button sits
    // under the album rows' More buttons.
    expect(
      tester.getTopLeft(find.text('Suggested songs')).dx,
      TrackTableLayout.albumNoteStart,
    );
    expect(
      tester.getTopLeft(find.byType(TrackCoverPlaceholder)).dx,
      TrackTableLayout.albumNoteStart,
    );
    expect(tester.widget<Text>(find.text('Fresh song')).style?.fontSize, 13);
    final moreCenter =
        1000 -
        TrackTableLayout.albumListInset -
        TrackTableLayout.albumMoreEnd -
        TrackTableLayout.albumMore / 2;
    expect(tester.getCenter(findByTooltip('Add to playlist')).dx, moreCenter);
    // The time ends where the album rows' times end, before their More.
    expect(
      tester.getTopRight(find.text('3:00')).dx,
      moreCenter -
          TrackTableLayout.albumMore / 2 -
          TrackTableLayout.albumDurationGap,
    );
    expect(findByTooltip('Show menu'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('preview buttons line up whatever the title length', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(null),
        ),
        collectionSuggestionsProvider.overrideWith(
          (ref, request) async => const CollectionSuggestions(
            tracks: [
              Track(
                id: 'short',
                name: 'Hi',
                artistName: 'Artist',
                albumName: 'Album',
                duration: 180,
                previewUrl: 'https://example.com/short.m4a',
              ),
              Track(
                id: 'long',
                name: 'A much longer song title',
                artistName: 'Artist',
                albumName: 'Album',
                duration: 180,
                previewUrl: 'https://example.com/long.m4a',
              ),
            ],
            related: true,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      _app(
        container,
        const CustomScrollView(
          slivers: [
            CollectionSuggestionsSliver(
              collectionKey: 'album:example',
              tracks: [],
              albumLayout: true,
            ),
          ],
        ),
        mornye: true,
      ),
    );
    await tester.pumpAndSettle();
    final previews = find.byType(PreviewButton);
    expect(previews, findsNWidgets(2));
    expect(
      tester.getTopLeft(previews.first).dx,
      tester.getTopLeft(previews.last).dx,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('playlist membership updates filter already loaded suggestions', (
    tester,
  ) async {
    final collections = _Collections();
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        libraryCollectionsProvider.overrideWith(() => collections),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(null),
        ),
        collectionSuggestionsProvider.overrideWith(
          (ref, request) async =>
              const CollectionSuggestions(tracks: [_fresh], related: true),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      _app(
        container,
        const CustomScrollView(
          slivers: [
            CollectionSuggestionsSliver(
              collectionKey: 'playlist:example-playlist',
              tracks: [],
              playlistId: 'example-playlist',
            ),
          ],
        ),
        mornye: false,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Fresh song'), findsOneWidget);
    collections.publish([_fresh]);
    await tester.pumpAndSettle();
    expect(find.text('Fresh song'), findsNothing);
    collections.publish([]);
    await tester.pumpAndSettle();
    expect(find.text('Fresh song'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('adding a suggestion answers in the Mornye message style', (
    tester,
  ) async {
    final collections = _KeptCollections();
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        libraryCollectionsProvider.overrideWith(() => collections),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(null),
        ),
        collectionSuggestionsProvider.overrideWith(
          (ref, request) async =>
              const CollectionSuggestions(tracks: [_fresh], related: true),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      _app(
        container,
        const CustomScrollView(
          slivers: [
            CollectionSuggestionsSliver(
              collectionKey: 'playlist:example-playlist',
              tracks: [],
              playlistId: 'example-playlist',
            ),
          ],
        ),
        mornye: true,
      ),
    );
    collections.publish([]);
    await tester.pumpAndSettle();
    await tester.tap(findByTooltip('Add to this playlist'));
    await tester.pumpAndSettle();
    expect(find.text('Already in "Example playlist"'), findsOneWidget);
    expect(find.byType(MornyeGlassPanel), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}

/// A playlist that already holds every song offered to it.
class _KeptCollections extends _Collections {
  @override
  Future<bool> addTrackToPlaylist(String playlistId, Track track) async =>
      false;
}
