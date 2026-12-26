import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/song_drag.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/library_playlist_drag_source.dart';
import 'package:mornye/widgets/playlist_pocket/library_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_pocket_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _names = ['First song', 'Second song', 'Third song'];

Track _song(String name) => Track(
  id: name,
  name: name,
  artistName: 'An artist',
  albumName: 'An album',
  duration: 180,
);

UserPlaylistCollection _playlist(String name) => UserPlaylistCollection(
  id: name,
  name: name,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  tracks: const [],
);

class _Collections extends LibraryCollectionsNotifier {
  final added = <(String, List<String>)>[];

  /// Songs every playlist already holds.
  final existing = <String>{};

  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    playlists: [_playlist('Road trip'), _playlist('Quiet evening')],
  );

  @override
  Future<PlaylistAddBatchResult> addTracksToPlaylist(
    String playlistId,
    Iterable<Track> tracks, {
    bool preserveOccurrences = false,
  }) async {
    final names = [for (final track in tracks) track.name];
    added.add((playlistId, names));
    final known = names.where(existing.contains).length;
    return PlaylistAddBatchResult(
      addedCount: names.length - known,
      alreadyInPlaylistCount: known,
    );
  }
}

enum _Layout { columns, album, striped }

void main() {
  late _Collections collections;
  late Set<String> selected;
  late List<String> selections;
  late List<String> activated;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = true;
    collections = _Collections();
    selected = {};
    selections = [];
    activated = [];
  });

  tearDown(() => debugDesktopPlatformOverride = null);

  Future<void> open(
    WidgetTester tester, {
    required bool mornye,
    _Layout layout = _Layout.columns,
  }) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final songs = {for (final name in _names) name: _song(name)};
    final Widget sidebar = mornye
        ? DesktopSidebar(
            destinations: const [],
            selected: null,
            onSelected: (_) {},
            onOpenLibraryLink: (_) {},
          )
        : DesktopNavigationRail(
            destinations: const [],
            selected: null,
            onSelected: (_) {},
            extended: true,
            onOpenLibraryLink: (_) {},
          );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryCollectionsProvider.overrideWith(() => collections),
          desktopSidebarProfileProvider.overrideWithValue(null),
        ],
        child: MaterialApp(
          theme: mornye
              ? MornyeTheme.build(Brightness.light)
              : AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Row(
              children: [
                SizedBox(width: 236, child: sidebar),
                // A page keeps a navigator and an overlay of its own.
                Expanded(
                  child: Navigator(
                    onGenerateRoute: (_) => PageRouteBuilder<void>(
                      pageBuilder: (_, _, _) => Material(
                        child: StatefulBuilder(
                          builder: (context, setState) => CustomScrollView(
                            slivers: [
                              SliverTrackTable(
                                rows: [
                                  for (final name in _names)
                                    TrackTableRow(
                                      id: name,
                                      title: name,
                                      artist: 'An artist',
                                    ),
                                ],
                                columns: const [
                                  TrackTableColumn.title,
                                  TrackTableColumn.artist,
                                ],
                                albumLayout: layout == _Layout.album,
                                libraryLayout: layout == _Layout.striped,
                                selectedIds: selected,
                                onSelect: (id, kind, _) {
                                  selections.add(id);
                                  setState(() {
                                    if (kind == DesktopClick.toggle) {
                                      selected.add(id);
                                    } else {
                                      selected = {id};
                                    }
                                  });
                                },
                                onActivate: activated.add,
                                songDrag: (id) => SongDrag.row<Track>(
                                  id,
                                  songs: songs,
                                  selectedIds: selected,
                                  title: (track) => track.name,
                                  track: (track) => track,
                                ),
                              ),
                            ],
                          ),
                        ),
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
    await tester.pumpAndSettle();
  }

  final chip = find.byType(LibraryPlaylistDragChip);

  Future<TestGesture> press(WidgetTester tester, String name) async {
    final mouse = await tester.startGesture(
      tester.getCenter(find.text(name)),
      kind: PointerDeviceKind.mouse,
    );
    addTearDown(mouse.removePointer);
    return mouse;
  }

  /// Whether the row of the playlist [name] is marked: a Material one opens
  /// its pocket.
  bool marked(WidgetTester tester, String name) {
    final row = find.ancestor(
      of: find.text(name),
      matching: find.byType(PlaylistDropTarget),
    );
    final pocket = find.descendant(
      of: row,
      matching: find.byType(LibraryPocket),
    );
    if (tester.any(pocket)) return tester.widget<LibraryPocket>(pocket).over;
    final mark = tester.widget<AnimatedContainer>(
      find
          .descendant(
            of: row,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is AnimatedContainer &&
                  widget.decoration is BoxDecoration &&
                  (widget.decoration! as BoxDecoration).border != null,
            ),
          )
          .last,
    );
    return (mark.decoration! as BoxDecoration).color!.a > 0;
  }

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';
    for (final layout in _Layout.values) {
      testWidgets('$style ${layout.name}: a row drags its song to a playlist', (
        tester,
      ) async {
        await open(tester, mornye: mornye, layout: layout);
        final mouse = await press(tester, 'Second song');
        await mouse.moveBy(const Offset(-20, 0));
        await tester.pump();
        expect(chip, findsOneWidget);
        expect(
          find.descendant(of: chip, matching: find.text('Second song')),
          findsOneWidget,
        );
        expect(marked(tester, 'Road trip'), isFalse);

        await mouse.moveTo(tester.getCenter(find.text('Road trip')));
        await tester.pump();
        expect(marked(tester, 'Road trip'), isTrue);
        expect(marked(tester, 'Quiet evening'), isFalse);
        await mouse.moveTo(tester.getCenter(find.text('Quiet evening')));
        await tester.pump();
        expect(marked(tester, 'Road trip'), isFalse);
        expect(marked(tester, 'Quiet evening'), isTrue);

        await mouse.up();
        await tester.pumpAndSettle();
        expect(chip, findsNothing);
        expect(marked(tester, 'Quiet evening'), isFalse);
        expect(collections.added.single.$1, 'Quiet evening');
        expect(collections.added.single.$2, ['Second song']);
        expect(find.text('Added to "Quiet evening"'), findsOneWidget);
        // A drag neither selects nor plays.
        expect(selections, isEmpty);
        expect(activated, isEmpty);
      });
    }

    testWidgets('$style: a selected row brings the whole selection', (
      tester,
    ) async {
      selected = {'Third song', 'First song'};
      collections.existing.add('First song');
      await open(tester, mornye: mornye);
      final mouse = await press(tester, 'Third song');
      await mouse.moveBy(const Offset(-20, 0));
      await tester.pump();
      expect(
        find.descendant(of: chip, matching: find.text('2 songs')),
        findsOneWidget,
      );
      await mouse.moveTo(tester.getCenter(find.text('Road trip')));
      await tester.pump();
      await mouse.up();
      await tester.pumpAndSettle();
      // In the list's order, not the order they were picked in.
      expect(collections.added.single.$2, ['First song', 'Third song']);
      expect(
        find.text('Added 1 song to Road trip (1 already in playlist)'),
        findsOneWidget,
      );
      expect(selected, {'First song', 'Third song'});
    });

    testWidgets('$style: another row leaves the selection behind', (
      tester,
    ) async {
      selected = {'First song'};
      await open(tester, mornye: mornye);
      final mouse = await press(tester, 'Second song');
      await mouse.moveBy(const Offset(-20, 0));
      await mouse.moveTo(tester.getCenter(find.text('Road trip')));
      await tester.pump();
      await mouse.up();
      await tester.pumpAndSettle();
      expect(collections.added.single.$2, ['Second song']);
      expect(selected, {'First song'});
    });

    testWidgets('$style: an unsteady click stays a click', (tester) async {
      await open(tester, mornye: mornye);
      final mouse = await press(tester, 'Second song');
      await mouse.moveBy(const Offset(6, 3));
      await tester.pump();
      expect(chip, findsNothing);
      await mouse.up();
      await tester.pumpAndSettle();
      expect([...selections, ...activated], isNotEmpty);
      expect(collections.added, isEmpty);
    });

    testWidgets('$style: a drop outside a playlist adds nothing', (
      tester,
    ) async {
      await open(tester, mornye: mornye);
      final mouse = await press(tester, 'Second song');
      await mouse.moveBy(const Offset(20, 200));
      await tester.pump();
      expect(chip, findsOneWidget);
      await mouse.up();
      await tester.pumpAndSettle();
      expect(chip, findsNothing);
      expect(collections.added, isEmpty);
      expect(selections, isEmpty);
    });
  }

  testWidgets('Material: songs on their way can start a playlist', (
    tester,
  ) async {
    await open(tester, mornye: false);
    final start = find.byKey(const ValueKey('desktop-rail-new-playlist'));
    expect(start, findsNothing);
    final mouse = await press(tester, 'Second song');
    await mouse.moveBy(const Offset(-20, 0));
    await tester.pumpAndSettle();
    expect(start, findsOneWidget);
    final rows = tester.getTopLeft(find.text('Road trip'));

    await mouse.moveTo(tester.getCenter(start));
    await tester.pump();
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 300));
    // The rows keep their places while the pointer is still over them.
    expect(tester.getTopLeft(find.text('Road trip')), rows);
    // The list closes over the row, which does not leave a hole first.
    var frames = 0;
    while (tester.getTopLeft(find.text('Road trip')) == rows) {
      expect(frames++, lessThan(80));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(start, findsOneWidget);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(start, findsNothing);
    final sheet = tester.widget<PlaylistPocketSheet>(
      find.byType(PlaylistPocketSheet),
    );
    expect(sheet.naming, isTrue);
    expect(sheet.tracks.single.name, 'Second song');
    expect(collections.added, isEmpty);
  });

  testWidgets('a finger does not drag', (tester) async {
    await open(tester, mornye: true);
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Second song')),
    );
    await finger.moveBy(const Offset(-40, 0));
    await tester.pump();
    expect(chip, findsNothing);
    await finger.up();
    await tester.pumpAndSettle();
  });
}
