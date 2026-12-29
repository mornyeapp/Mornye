import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/library_playlist_drag_source.dart';
import 'package:mornye/widgets/playlist_pocket/library_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_shelf.dart';
import 'package:mornye/widgets/playlist_pocket/songs_in_hand.dart';
import 'package:mornye/widgets/tablet_navigation_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/pocket_playlists.dart';
import 'support/pump_frames.dart';

const _window = Size(1067, 720);

/// A playlist that takes songs is the last changed, as in the app.
class _Playlists extends PocketPlaylists {
  _Playlists(super.first);

  @override
  Future<PlaylistAddBatchResult> addTracksToPlaylist(
    String playlistId,
    Iterable<Track> tracks, {
    bool preserveOccurrences = false,
  }) async {
    final result = await super.addTracksToPlaylist(playlistId, tracks);
    if (result.addedCount > 0) {
      state = state.copyWith(
        playlists: [
          for (final playlist in state.playlists)
            playlist.id == playlistId
                ? playlist.copyWith(updatedAt: DateTime(2026, 7))
                : playlist,
        ],
      );
    }
    return result;
  }
}

void main() {
  late _Playlists playlists;
  late ValueNotifier<Offset?> carried;

  /// What the page has left to say after a drop.
  String? say;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    playlists = _Playlists([
      for (var i = 0; i < 5; i++)
        pocketPlaylist('Mix $i', [pocketSong(i)], age: i),
    ]);
    carried = ValueNotifier(null);
    say = null;
  });
  tearDown(() {
    expect(SongsInHand.drop.value, isNull);
    expect(SongsInHand.named.value, isFalse);
    carried.dispose();
  });

  final shelf = find.byKey(const ValueKey('library-playlist-shelf'));
  final tag = find.byKey(const ValueKey('tablet-bar-tag'));
  final chip = find.byType(LibraryPlaylistDragChip);
  Finder place(int mix) => find.byKey(ValueKey('tablet-bar-playlist:Mix $mix'));
  LibraryPocket pocket(WidgetTester tester, int mix) =>
      tester.widget<LibraryPocket>(
        find.descendant(of: place(mix), matching: find.byType(LibraryPocket)),
      );

  Future<void> open(WidgetTester tester, {bool rtl = false}) async {
    tester.view
      ..physicalSize = _window
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final song = pocketSong(40);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          ...pocketOverrides(playlists),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (_, child) => Directionality(
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            child: child!,
          ),
          home: Scaffold(
            body: Row(
              children: [
                TabletNavigationBar(
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.home),
                      label: 'Home',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.library_music),
                      label: 'Library',
                    ),
                  ],
                  selectedIndex: 1,
                  onDestinationSelected: (_) {},
                  openPlaylistId: null,
                  onOpenPlaylist: (_) {},
                ),
                // A page keeps a navigator and an overlay of its own.
                Expanded(
                  child: Navigator(
                    onGenerateRoute: (_) => PageRouteBuilder<void>(
                      pageBuilder: (_, _, _) => Stack(
                        children: [
                          Align(
                            alignment: AlignmentDirectional.topEnd,
                            child: LibraryPlaylistDragSource<Track>(
                              data: song,
                              onSelect: () {},
                              onDragStarted: () {},
                              onDragUpdate: (at) => carried.value = at,
                              onDragEnd: () => carried.value = null,
                              overFinger: true,
                              feedbackBuilder: (_) => ValueListenableBuilder(
                                valueListenable: SongsInHand.named,
                                builder: (_, named, _) =>
                                    LibraryPlaylistDragChip(
                                      trackName: song.name,
                                      song: song,
                                      folded: named,
                                    ),
                              ),
                              child: const SizedBox(
                                width: 300,
                                height: 80,
                                child: Text('A song'),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 24,
                            right: 24,
                            bottom: 24,
                            child: PlaylistShelf<Track>(
                              carried: carried,
                              onDrop: (song, playlist) async {
                                await playlists.addTracksToPlaylist(
                                  playlist.id,
                                  [song],
                                );
                                return say;
                              },
                              onNew: (_) {},
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await pumpFrames(tester);
  }

  /// Holds the song until it is picked up, with a finger that never rests.
  Future<TestGesture> hold(WidgetTester tester) async {
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(LibraryPlaylistDragSource<Track>)),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await finger.moveBy(const Offset(0, 4));
    await pumpFrames(tester);
    return finger;
  }

  double middle(WidgetTester tester, Finder finder) =>
      tester.getCenter(finder).dy;

  testWidgets('its pockets open under songs, name themselves and take them', (
    tester,
  ) async {
    final ticks = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') ticks.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await open(tester);
    final finger = await hold(tester);
    // Picking a song is not carrying it yet.
    expect(pocket(tester, 2).near, isFalse);
    await finger.moveBy(const Offset(-40, 40));
    await pumpFrames(tester);
    for (final mix in [0, 1, 2]) {
      expect(pocket(tester, mix).near, isTrue);
      expect(pocket(tester, mix).over, isFalse);
    }
    expect(tag, findsNothing);
    final wide = tester.getSize(chip).width;

    final places = [
      for (final mix in [0, 1, 2]) middle(tester, place(mix)),
    ];
    await finger.moveTo(tester.getCenter(place(2)));
    await pumpFrames(tester);
    expect(pocket(tester, 2).over, isTrue);
    expect(pocket(tester, 1).over, isFalse);
    expect(ticks, ['HapticFeedbackType.selectionClick']);
    expect(find.descendant(of: tag, matching: find.text('Mix 2')), findsOne);
    expect(find.descendant(of: tag, matching: find.text('1 song')), findsOne);
    // It stands on the page beside the pocket that the finger hides.
    expect(
      tester.getTopLeft(tag).dx,
      greaterThan(tester.getTopRight(place(2)).dx),
    );
    expect(middle(tester, tag), moreOrLessEquals(places[2], epsilon: .5));
    // The chip leaves the words to it.
    expect(tester.getSize(chip).width, lessThan(wide / 2));
    expect(tester.getSize(chip).width, 56);

    await finger.up();
    await pumpFrames(tester, 6);
    expect(playlists.songsOf('Mix 2'), ['Song 2', 'Song 40']);
    expect(chip, findsNothing);
    // It shows what it took before it moves up, as the last changed.
    expect(find.descendant(of: tag, matching: find.text('2 songs')), findsOne);
    expect(middle(tester, place(2)), places[2]);
    await pumpFrames(tester, 19);
    final moving = middle(tester, place(2));
    expect(moving, inExclusiveRange(places[0], places[2]));
    await pumpFrames(tester, 30);
    expect(middle(tester, place(2)), places[0]);
    expect(middle(tester, place(0)), places[1]);
    expect(tag, findsNothing);
    expect(shelf, findsNothing);
    expect(pocket(tester, 2).near, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('it passes on what is left to say', (tester) async {
    await open(tester);
    say = 'Already there';
    final finger = await hold(tester);
    await finger.moveBy(const Offset(-40, 40));
    await finger.moveTo(tester.getCenter(place(1)));
    await pumpFrames(tester);
    expect(tag, findsOneWidget);
    await finger.up();
    await pumpFrames(tester);
    expect(find.text('Already there'), findsOneWidget);
    expect(tag, findsNothing);
    await pumpFrames(tester, 120);
  });

  testWidgets('songs that pass it stay in hand', (tester) async {
    await open(tester);
    final finger = await hold(tester);
    await finger.moveBy(const Offset(-40, 40));
    await pumpFrames(tester);
    expect(shelf, findsOneWidget);
    await finger.moveTo(tester.getCenter(place(0)));
    await pumpFrames(tester);
    // The shelf leaves the page to the pocket under the finger.
    expect(shelf, findsNothing);
    final first = middle(tester, tag);
    await finger.moveTo(tester.getCenter(place(1)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // One tag glides on to the next pocket.
    expect(tag, findsOneWidget);
    expect(find.descendant(of: tag, matching: find.text('Mix 1')), findsOne);
    expect(
      middle(tester, tag),
      inExclusiveRange(first, middle(tester, place(1))),
    );
    await finger.moveTo(const Offset(600, 200));
    await pumpFrames(tester);
    expect(tag, findsNothing);
    expect(shelf, findsOneWidget);
    expect(pocket(tester, 1).over, isFalse);
    expect(tester.getSize(chip).width, greaterThan(56));
    await finger.up();
    await pumpFrames(tester);
    expect(pocket(tester, 1).near, isFalse);
    for (final mix in [0, 1, 2]) {
      expect(playlists.songsOf('Mix $mix'), hasLength(1));
    }
  });

  testWidgets('right to left the tag comes out of the other side', (
    tester,
  ) async {
    await open(tester, rtl: true);
    final finger = await hold(tester);
    await finger.moveBy(const Offset(40, 40));
    await pumpFrames(tester);
    await finger.moveTo(tester.getCenter(place(0)));
    await pumpFrames(tester);
    expect(
      tester.getTopRight(tag).dx,
      lessThan(tester.getTopLeft(place(0)).dx),
    );
    expect(tester.getRect(chip).right, lessThanOrEqualTo(_window.width - 8));
    await finger.moveTo(const Offset(500, 300));
    await finger.up();
    await pumpFrames(tester);
  });

  testWidgets('the chip stays inside the window', (tester) async {
    await open(tester);
    final finger = await hold(tester);
    Future<Rect> at(Offset place) async {
      await finger.moveTo(place);
      await tester.pump();
      return tester.getRect(chip);
    }

    final free = await at(const Offset(600, 300));
    expect(free.center.dx, moreOrLessEquals(600));
    expect(free.bottom, lessThan(300));
    expect((await at(const Offset(1060, 300))).right, _window.width - 8);
    expect((await at(const Offset(4, 300))).left, 8);
    expect((await at(const Offset(600, 10))).top, 8);
    await finger.up();
    await pumpFrames(tester);
  });
}
