import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/playlist_pocket/library_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_shelf.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/pocket_playlists.dart';
import 'support/pump_frames.dart';

void main() {
  late PocketPlaylists playlists;
  late ValueNotifier<Offset?> carried;
  late List<String> fresh;

  /// What the page has left to say after a drop.
  String? say;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    playlists = PocketPlaylists([
      for (var i = 0; i < 12; i++)
        pocketPlaylist('Mix $i', [pocketSong(i)], age: 12 - i),
    ]);
    carried = ValueNotifier(null);
    fresh = [];
    say = null;
  });
  tearDown(() => carried.dispose());

  final shelf = find.byKey(const ValueKey('library-playlist-shelf'));
  Finder place(String id) => find.byKey(ValueKey('shelf-$id'));

  Future<void> open(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(820, 1180)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
          home: Scaffold(
            body: Stack(
              children: [
                Align(
                  alignment: Alignment.topLeft,
                  child: Draggable<String>(
                    data: 'song',
                    onDragStarted: () => carried.value = const Offset(40, 40),
                    onDragUpdate: (details) =>
                        carried.value = details.globalPosition,
                    onDragEnd: (_) => carried.value = null,
                    feedback: const SizedBox.square(dimension: 20),
                    child: const SizedBox.square(
                      dimension: 80,
                      child: Text('Song'),
                    ),
                  ),
                ),
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: 24,
                  child: PlaylistShelf<String>(
                    carried: carried,
                    onDrop: (song, playlist) async {
                      await playlists.addTracksToPlaylist(playlist.id, [
                        pocketSong(40),
                      ]);
                      return say;
                    },
                    onNew: fresh.add,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('it rises for songs on their way and takes them', (tester) async {
    await open(tester);
    final finger = await tester.startGesture(const Offset(40, 40));
    await finger.moveBy(const Offset(20, 0));
    await pumpFrames(tester);
    // Picking a song is not carrying it yet.
    expect(shelf, findsNothing);
    await finger.moveBy(const Offset(60, 40));
    await pumpFrames(tester);
    expect(shelf, findsOneWidget);
    // The one used last is the nearest, behind New playlist.
    final starts = [
      for (final id in ['new', 'Mix 11', 'Mix 10'])
        tester.getTopLeft(place(id)).dx,
    ];
    expect(starts, [...starts]..sort());

    await finger.moveTo(tester.getCenter(place('Mix 10')));
    await tester.pump();
    bool over(String id) => tester
        .widget<LibraryPocket>(
          find.descendant(of: place(id), matching: find.byType(LibraryPocket)),
        )
        .over;
    expect(over('Mix 10'), isTrue);
    expect(over('Mix 11'), isFalse);
    await finger.up();
    await pumpFrames(tester, 4);
    expect(playlists.songsOf('Mix 10'), ['Song 10', 'Song 40']);
    // It stays a moment, with every pocket where it was, and shows them.
    expect(shelf, findsOneWidget);
    expect(find.text('2 tracks'), findsOneWidget);
    expect(tester.getTopLeft(place('Mix 10')).dx, starts.last);
    await pumpFrames(tester, 40);
    expect(shelf, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('it sinks when the songs are let go beside it', (tester) async {
    await open(tester);
    final finger = await tester.startGesture(const Offset(40, 40));
    await finger.moveBy(const Offset(20, 0));
    await finger.moveBy(const Offset(200, 200));
    await pumpFrames(tester);
    expect(shelf, findsOneWidget);
    await finger.up();
    await pumpFrames(tester);
    expect(shelf, findsNothing);
    expect(fresh, isEmpty);
  });

  testWidgets('it starts a playlist and passes on what is left to say', (
    tester,
  ) async {
    await open(tester);
    Future<void> carry(String id) async {
      final finger = await tester.startGesture(const Offset(40, 40));
      await finger.moveBy(const Offset(20, 0));
      await finger.moveBy(const Offset(60, 40));
      await pumpFrames(tester);
      await finger.moveTo(tester.getCenter(place(id)));
      await tester.pump();
      await finger.up();
      await pumpFrames(tester);
    }

    await carry('new');
    expect(fresh, ['song']);
    expect(shelf, findsNothing);

    say = 'Already there';
    await carry('Mix 11');
    expect(shelf, findsNothing);
    expect(find.text('Already there'), findsOneWidget);
    await pumpFrames(tester, 120);
  });

  testWidgets('a finger at its end brings the other playlists', (tester) async {
    await open(tester);
    expect(place('Mix 0'), findsNothing);
    final finger = await tester.startGesture(const Offset(40, 40));
    await finger.moveBy(const Offset(20, 0));
    await finger.moveBy(const Offset(60, 40));
    await pumpFrames(tester);
    await finger.moveTo(
      tester.getRect(shelf).centerRight - const Offset(30, 0),
    );
    await pumpFrames(tester, 80);
    expect(place('Mix 0'), findsOneWidget);
    await finger.up();
    await pumpFrames(tester, 40);
    expect(tester.takeException(), isNull);
  });
}
