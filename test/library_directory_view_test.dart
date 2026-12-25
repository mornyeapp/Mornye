import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_directory_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/library_directory_screen.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/services/library_directory_index.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/desktop/hover_play_button.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/library_directory_view.dart';
import 'package:mornye/widgets/library_selection_playback_actions.dart';
import 'package:mornye/widgets/library_track_selection_bar.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/counting_list.dart';
import 'support/fixed_settings.dart';
import 'support/hero_search.dart';
import 'support/library_playback_recorder.dart';
import 'support/scroll_rebuilds.dart';
import 'support/tooltip_finder.dart';

const _root = '/storage/emulated/0/Music';

class _MeasuredSong extends UnifiedLibraryItem {
  _MeasuredSong(DownloadHistoryItem song, this.labels, this.titles)
    : super(
        id: LibraryItemSource.downloaded.qualifyId(song.id),
        trackName: song.trackName,
        artistName: song.artistName,
        albumName: song.albumName,
        filePath: song.filePath,
        addedAt: song.downloadedAt,
        source: LibraryItemSource.downloaded,
        historyItem: song,
      );

  final List<String> labels;
  final Set<String> titles;

  @override
  String get trackName {
    titles.add(id);
    return super.trackName;
  }

  @override
  String? qualityForMode(String mode) {
    labels.add(id);
    return super.qualityForMode(mode);
  }
}

/// Two album folders, a song beside them and a CUE sheet in one of them.
final _paths = {
  'a1': '$_root/Artist A/Album A/01 First.flac',
  'a2': '$_root/Artist A/Album A/02 Second.flac',
  'cue': '$_root/Artist A/Album A/sheet.cue#track1',
  'b1': '$_root/Artist B/Album B/01 Other.flac',
  'loose': '$_root/Loose.flac',
};

UnifiedLibraryItem _item(String id) => UnifiedLibraryItem.fromDownloadHistory(
  DownloadHistoryItem(
    id: id,
    trackName: 'Song $id',
    artistName: 'Artist',
    albumName: 'Album',
    filePath: _paths[id] ?? '$_root/$id.flac',
    service: 'example-provider',
    downloadedAt: DateTime(2026, 10, 24),
  ),
);

LibraryDirectoryIndex _index([Map<String, String>? paths]) =>
    LibraryDirectoryIndex.build([
      for (final MapEntry(key: id, value: path) in (paths ?? _paths).entries)
        LibraryDirectoryEntry(source: 'downloaded', id: id, path: path),
    ]);

Future<LibraryPlaybackRecorder> _pump(
  WidgetTester tester, {
  LibraryDirectoryIndex? index,
  List<UnifiedLibraryItem>? songs,
  UnifiedLibraryItem Function(String id) song = _item,
  Widget? home,
  bool mornye = false,
  bool desktop = false,
  bool openDetails = false,
}) async {
  debugDesktopPlatformOverride = desktop;
  addTearDown(() => debugDesktopPlatformOverride = null);
  tester.view.physicalSize = const Size(1000, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final playback = LibraryPlaybackRecorder();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(
            openDetails
                ? const AppSettings()
                : const AppSettings(
                    librarySongTap: AppSettings.librarySongTapPlay,
                  ),
          ),
        ),
        libraryDirectoryIndexProvider.overrideWith(
          (ref) async => index ?? _index(),
        ),
        libraryDirectoryItemsLoaderProvider.overrideWithValue(
          (tracks) async =>
              songs ?? [for (final track in tracks) song(track.id)],
        ),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(null),
        ),
        playbackProvider.overrideWith(() => playback),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home ?? const LibraryDirectoryScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return playback;
}

void main() {
  testWidgets('opens where the music starts and walks into a folder', (
    tester,
  ) async {
    final playback = await _pump(tester);

    expect(find.text('Folders'), findsWidgets);
    expect(find.text('Music'), findsOneWidget);
    expect(find.text('2 folders · 5 songs'), findsOneWidget);
    expect(find.widgetWithText(TrackCard, 'Artist A'), findsOneWidget);
    expect(find.widgetWithText(TrackCard, 'Artist B'), findsOneWidget);
    expect(find.widgetWithText(TrackCard, 'Song loose'), findsOneWidget);

    await tester.tap(find.widgetWithText(TrackCard, 'Artist A'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TrackCard, 'Album A'));
    await tester.pumpAndSettle();
    expect(find.text('Music › Artist A › Album A'), findsOneWidget);
    expect(find.text('3 songs'), findsOneWidget);

    // A tap on a song queues the folder's songs from it, the CUE track
    // among them, and its button opens the details instead.
    final song = find.widgetWithText(TrackCard, 'Song a2');
    expect(
      find.descendant(of: song, matching: findByTooltip('Show details')),
      findsOneWidget,
    );
    await tester.tap(song);
    await tester.pumpAndSettle();
    expect(playback.queues.single, [_paths['a1'], _paths['a2'], _paths['cue']]);
    expect(playback.starts.single, 1);
  });

  testWidgets('Play queues every song under the folder in order', (
    tester,
  ) async {
    final playback = await _pump(tester);

    await tester.tap(find.text('Play').first);
    await tester.pumpAndSettle();
    expect(playback.queues.single, [
      _paths['loose'],
      _paths['a1'],
      _paths['a2'],
      _paths['cue'],
      _paths['b1'],
    ]);
    expect(playback.starts.single, 0);
  });

  testWidgets('Play on a folder of CUE tracks alone plays them', (
    tester,
  ) async {
    final playback = await _pump(
      tester,
      index: _index({'cue': _paths['cue']!}),
    );

    await tester.tap(find.text('Play').first);
    await tester.pumpAndSettle();
    expect(playback.queues.single, [_paths['cue']]);
    expect(
      find.text(
        'This track is part of a CUE sheet. Use Split into Tracks first.',
      ),
      findsNothing,
    );
  });

  testWidgets('a long press selects songs for the Library actions', (
    tester,
  ) async {
    await _pump(tester);

    await tester.longPress(find.widgetWithText(TrackCard, 'Song loose'));
    await tester.pumpAndSettle();
    expect(find.byType(LibraryTrackSelectionBar), findsOneWidget);
    expect(
      tester
          .widget<TrackCard>(find.widgetWithText(TrackCard, 'Song loose'))
          .isSelected,
      isTrue,
    );

    // Back ends the selection before it leaves the page.
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    await navigator.maybePop();
    await tester.pumpAndSettle();
    expect(find.byType(LibraryTrackSelectionBar), findsNothing);
    expect(find.byType(LibraryDirectoryView), findsOneWidget);
  });

  testWidgets('scroll and selection leave distant folder songs alone', (
    tester,
  ) async {
    const count = 3000;
    final songs = CountingList([for (var i = 0; i < count; i++) _item('$i')]);
    await _pump(
      tester,
      songs: songs,
      index: _index({for (var i = 0; i < count; i++) '$i': '$_root/$i.flac'}),
    );
    final openingReads = songs.reads;
    await expectStableTitlesWhileScrolling(tester, {'Song 3', 'Song 4'});
    await tester.longPress(find.widgetWithText(TrackCard, 'Song 4'));
    await tester.pumpAndSettle();
    songs.reads = 0;
    await tester.tap(find.widgetWithText(TrackCard, 'Song 3'));
    await tester.pumpAndSettle();
    final bar = tester.widget<LibraryTrackSelectionBar>(
      find.byType(LibraryTrackSelectionBar),
    );
    final actions = bar.playbackActions! as LibrarySelectionPlaybackActions;
    expect(actions.items.map((item) => item.trackName), ['Song 3', 'Song 4']);
    expect([openingReads, songs.reads], everyElement(lessThan(200)));
    expectHeroSearchSkipsList(tester, find.byType(LibraryDirectoryView));
  });

  testWidgets('folder details reuse their swipe list on the next tap', (
    tester,
  ) async {
    const count = 3000;
    final songs = CountingList([for (var i = 0; i < count; i++) _item('$i')]);
    await _pump(
      tester,
      openDetails: true,
      songs: songs,
      index: _index({for (var i = 0; i < count; i++) '$i': '$_root/$i.flac'}),
    );
    Future<int> visit(int index) async {
      songs.reads = 0;
      await tester.tap(find.text('Song $index'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 96));
      await tester.pumpAndSettle();
      final details = find.byType(TrackMetadataScreen);
      final page = tester.widget<TrackMetadataScreen>(details);
      expect(page.navigationIndex, index);
      expect(page.historyNavigationItems, hasLength(count));
      expect(page.historyNavigationItems![index].id, '$index');
      Navigator.of(tester.element(details)).pop();
      await tester.pumpAndSettle();
      expect(details, findsNothing);
      return songs.reads;
    }

    final first = await visit(2);
    final second = await visit(4);
    expect(first, lessThanOrEqualTo(count));
    expect(second, 0);
  });

  testWidgets('two fast taps in a mixed folder open only the last song', (
    tester,
  ) async {
    final local = UnifiedLibraryItem.fromLocalLibrary(
      LocalLibraryItem(
        id: 'local',
        trackName: 'Local song',
        artistName: 'Artist',
        albumName: 'Album',
        filePath: '$_root/local.flac',
        scannedAt: DateTime(2026),
      ),
    );
    await _pump(
      tester,
      openDetails: true,
      songs: [_item('loose'), local],
      index: _index({'loose': _paths['loose']!, 'local': local.filePath}),
    );
    await tester.tap(find.text('Song loose'));
    await tester.tap(find.text('Local song'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 96));
    await tester.pumpAndSettle();
    final details = find.byType(TrackMetadataScreen, skipOffstage: false);
    expect(details, findsOneWidget);
    final page = tester.widget<TrackMetadataScreen>(details);
    expect(page.localItem?.id, 'local');
    expect(page.localNavigationItems, isNull);
    expect(page.historyNavigationItems, isNull);
    expect(page.navigationIndex, isNull);
    Navigator.of(tester.element(details)).pop();
    await tester.pumpAndSettle();
    expect(details, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a held finger slides over songs to select them', (tester) async {
    await _pump(tester);
    await tester.tap(find.widgetWithText(TrackCard, 'Artist A'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TrackCard, 'Album A'));
    await tester.pumpAndSettle();
    bool selected(String title) => tester
        .widget<TrackCard>(find.widgetWithText(TrackCard, title))
        .isSelected;

    final rows = find.byType(TrackCard);
    final gesture = await tester.startGesture(tester.getCenter(rows.at(0)));
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      [for (var i = 0; i < 3; i++) i].where((i) {
        return tester.widget<TrackCard>(rows.at(i)).isSelected;
      }),
      [0],
    );

    await gesture.moveTo(tester.getCenter(rows.at(2)));
    await tester.pump();
    expect(selected('Song a1'), isTrue);
    expect(selected('Song a2'), isTrue);
    expect(selected('Song cue'), isTrue);

    // Sliding back releases the songs it had passed.
    await gesture.moveTo(tester.getCenter(rows.at(1)));
    await tester.pump();
    expect(
      [
        for (var i = 0; i < 3; i++) tester.widget<TrackCard>(rows.at(i)),
      ].where((row) => row.isSelected).length,
      2,
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(LibraryTrackSelectionBar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lists each volume by its path', (tester) async {
    await _pump(
      tester,
      index: _index({
        'a1': '$_root/Album/1.flac',
        'b1': 'SD Card/Music/Album/1.flac',
      }),
    );

    expect(find.widgetWithText(TrackCard, 'Music › Album'), findsOneWidget);
    expect(
      find.widgetWithText(TrackCard, 'SD Card › Music › Album'),
      findsOneWidget,
    );
  });

  testWidgets('an empty Library names the next step', (tester) async {
    await _pump(tester, index: _index(const {}));

    expect(find.text('No folders yet'), findsOneWidget);
    expect(find.textContaining('Local Library settings'), findsOneWidget);
    expect(find.text('Play'), findsNothing);
  });

  testWidgets('a folder that is gone says so', (tester) async {
    await _pump(tester, home: const LibraryDirectoryScreen(folderKey: 'gone'));

    expect(find.text('This folder is no longer in your Library'), findsOne);
  });

  for (final mornye in [false, true]) {
    testWidgets('songs that fail to load say so (Mornye: $mornye)', (
      tester,
    ) async {
      var fail = true;
      await _pump(
        tester,
        mornye: mornye,
        song: (id) => fail ? throw StateError('unreadable') : _item(id),
      );

      expect(find.text("Couldn't read the songs in this folder"), findsOne);
      expect(find.widgetWithText(TrackCard, 'Song loose'), findsNothing);
      fail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't read the songs in this folder"), findsNothing);
      expect(find.widgetWithText(TrackCard, 'Song loose'), findsOneWidget);
    });
  }

  testWidgets('Mornye lists folders and songs as flat rows', (tester) async {
    await _pump(tester, mornye: true);

    final rows = tester.widgetList<TrackCard>(find.byType(TrackCard));
    expect(rows, isNotEmpty);
    expect(rows.every((row) => row.style == TrackCardStyle.flat), isTrue);
    await tester.tap(find.widgetWithText(TrackCard, 'Artist B'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TrackCard, 'Album B'), findsOneWidget);
  });

  testWidgets('desktop lists the songs in the song table', (tester) async {
    final playback = await _pump(
      tester,
      desktop: true,
      index: _index({'a1': _paths['a1']!, 'a2': _paths['a2']!}),
    );

    expect(find.byType(SliverTrackTable), findsOneWidget);
    await tester.tap(find.text('Song a2'));
    await tester.pumpAndSettle();
    expect(playback.queues.single, [_paths['a1'], _paths['a2']]);
    expect(playback.starts.single, 1);

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Song a1')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Play next'), findsOneWidget);
  });

  testWidgets('a click keeps every song table row; the quality label setting '
      'or a reload rebuilds them', (tester) async {
    SharedPreferences.setMockInitialValues({});
    const count = 3000;
    final labels = <String>[];
    final titles = <String>{};
    UnifiedLibraryItem song(String id) => _MeasuredSong(
      DownloadHistoryItem(
        id: id,
        trackName: 'Song $id',
        artistName: 'Artist',
        albumName: 'Album',
        filePath: '$_root/Flat/$id.flac',
        service: 'example-provider',
        downloadedAt: DateTime(2026, 10, 24),
        bitDepth: 24,
        sampleRate: 96000,
        format: 'flac',
      ),
      labels,
      titles,
    );
    await _pump(
      tester,
      desktop: true,
      song: song,
      index: _index({
        for (var i = 0; i < count; i++) '$i': '$_root/Flat/$i.flac',
      }),
    );
    List<TrackTableRow> rows() =>
        tester.widget<SliverTrackTable>(find.byType(SliverTrackTable)).rows;
    int rebuilt(List<TrackTableRow> before) {
      final kept = Set<TrackTableRow>.identity()..addAll(before);
      return rows().where((row) => !kept.contains(row)).length;
    }

    final loaded = rows();
    expect(loaded, hasLength(count));
    expect(loaded.first.quality, '24-bit');
    final initial = labels.length;
    expect(initial, inInclusiveRange(1, 80));
    expect(titles.length, inInclusiveRange(1, 80));
    expect(labels, isNot(contains('dl_2999')));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(find.text('Song 0'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    final table = tester.widget<SliverTrackTable>(
      find.byType(SliverTrackTable),
    );
    expect(table.selectedIds, {'dl_0'});
    expect(table.rows, same(loaded));
    expect(labels, hasLength(initial));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(LibraryDirectoryView)),
    );
    container
        .read(settingsProvider.notifier)
        .setLibraryQualityLabelMode(AppSettings.libraryQualityLabelBitDepth);
    await tester.pumpAndSettle();
    final relabeled = rows();
    expect(rebuilt(loaded), count);
    expect(relabeled.first.quality, '24-bit/96 kHz');
    expect(find.text('24-bit/96 kHz'), findsWidgets);

    labels.clear();
    container.invalidate(libraryDirectoryTracksProvider);
    await tester.pumpAndSettle();
    expect(rebuilt(relabeled), count);
    final reloaded = rows();
    final target = reloaded.indexWhere((row) => row.id == 'dl_2999');
    expect(find.text('Song 0'), findsOneWidget);
    expect(find.byType(LibraryTrackSelectionBar), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'Song 2999');
    await tester.pumpAndSettle();
    expect(rows().single.title, 'Song 2999');
    expect(rows().single, same(reloaded[target]));
    expect(rows().single.number, target + 1);
    expect(labels.where((id) => id == 'dl_2999'), hasLength(1));
    expect(find.byType(LibraryTrackSelectionBar), findsNothing);

    await tester.enterText(find.byType(EditableText), '');
    await tester.pumpAndSettle();
    expect(rows(), same(reloaded));
    await tester.tap(find.text('Quality'));
    await tester.pumpAndSettle();
    expect(labels, hasLength(count));
    await tester.tap(find.text('Quality'));
    await tester.pumpAndSettle();
    expect(labels, hasLength(count));
  });

  testWidgets('desktop browses a cover grid into album-style folder pages', (
    tester,
  ) async {
    final playback = await _pump(tester, desktop: true);

    // The folders are a grid of covers above the song table, each part
    // under its own title.
    expect(find.byType(TrackCard), findsNothing);
    expect(find.byType(DesktopHoverPlayButton), findsNWidgets(2));
    expect(find.text('Folders'), findsNWidgets(2));
    expect(find.text('Songs'), findsOneWidget);
    expect(find.text('Song loose'), findsOneWidget);

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Artist B')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Shuffle'), findsOneWidget);
    // Tests run as the generic desktop, which names the file manager.
    expect(find.text('Show in File Manager'), findsOneWidget);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Artist A'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Album A'));
    await tester.pumpAndSettle();

    // An opened folder takes the album pages' header.
    expect(find.text('$_root/Artist A/Album A'), findsOneWidget);
    // The path is the way to the folder in the file manager.
    expect(find.byKey(const ValueKey('folder-path-reveal')), findsOneWidget);
    expect(findByTooltip('Show in File Manager'), findsOneWidget);
    expect(find.text('3 songs'), findsOneWidget);
    expect(findByTooltip('Add to playlist'), findsOneWidget);
    expect(find.text('Songs'), findsNothing);
    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();
    expect(playback.queues.single, [_paths['a1'], _paths['a2'], _paths['cue']]);
    expect(playback.starts.single, 0);
  });

  testWidgets('a computer folder cover gives under a press, its ink ending '
      'at the caption', (tester) async {
    await _pump(tester, desktop: true);

    final name = find.text('Artist B');
    final ink = find.ancestor(of: name, matching: find.byType(InkWell));
    expect(ink, findsOneWidget);
    expect(tester.widget<InkWell>(ink).onHighlightChanged, isNotNull);
    final caption = find.text('1 folder · 1 song').first;
    expect(tester.getRect(ink).bottom, tester.getRect(caption).bottom);

    final gesture = await tester.startGesture(tester.getCenter(name));
    await tester.pump(kPressTimeout);
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      tester.getRect(name).width,
      lessThan(tester.renderObject<RenderBox>(name).size.width),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('$_root/Artist B'), findsOneWidget);
  });

  testWidgets('Mornye on a computer lists folders as a compact file list', (
    tester,
  ) async {
    final playback = await _pump(tester, mornye: true, desktop: true);

    // No cover grid, no phone cards and no artwork over the page.
    expect(find.byType(DesktopHoverPlayButton), findsNothing);
    expect(find.byType(TrackCard), findsNothing);
    // The page title at 26 pt and the Folders heading at 15 pt.
    expect(
      tester
          .widgetList<Text>(find.text('Folders'))
          .map((t) => t.style?.fontSize),
      containsAll([26.0, 15.0]),
    );
    expect(find.text(_root), findsOneWidget);
    expect(find.text('2 folders'), findsOneWidget);
    expect(find.text('5 songs'), findsOneWidget);

    // Rows: 44 pt, a 32 pt bare folder glyph, a 13 pt name and the counts.
    final row = find.ancestor(
      of: find.text('Artist A'),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget.key is ValueKey<String> &&
            (widget.key! as ValueKey<String>).value.startsWith('folder:'),
      ),
    );
    expect(tester.getSize(row).height, 44);
    expect(tester.widget<Text>(find.text('Artist A')).style?.fontSize, 13);
    expect(
      find.descendant(of: row, matching: find.text('1 folder · 3 songs')),
      findsOneWidget,
    );
    final glyph = find.descendant(
      of: row,
      matching: find.byIcon(CupertinoIcons.folder_fill),
    );
    expect(tester.getSize(glyph).width, closeTo(21.76, 0.01));
    // Nothing fills the row or the glyph.
    expect(
      find.descendant(
        of: row,
        matching: find.byWidgetPredicate(
          (widget) => widget is ColoredBox && widget.color.a == 1,
        ),
      ),
      findsNothing,
    );

    // The songs keep the numbered song table under their own heading.
    expect(tester.widget<Text>(find.text('Songs')).style?.fontSize, 15);
    expect(find.text('#'), findsOneWidget);

    // More opens the folder menu; a click opens the folder.
    await tester.tap(
      find.descendant(of: row, matching: findByTooltip('Show menu')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Show in File Manager'), findsOneWidget);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Artist A'));
    await tester.pumpAndSettle();
    expect(find.text('$_root/Artist A'), findsOneWidget);
    await tester.tap(find.text('Album A'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('folder-path-reveal')), findsOneWidget);
    expect(find.text('3 songs'), findsOneWidget);
    expect(findByTooltip('Add to playlist'), findsOneWidget);
    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();
    expect(playback.queues.single, [_paths['a1'], _paths['a2'], _paths['cue']]);
  });

  testWidgets('Mornye on a computer shows no back button on a sidebar root', (
    tester,
  ) async {
    await _pump(tester, mornye: true, desktop: true, home: const SizedBox());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) =>
              const SidebarRootPage(child: LibraryDirectoryScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(findByTooltip('Back'), findsNothing);

    unawaited(
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const LibraryDirectoryScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(findByTooltip('Back'), findsOneWidget);
  });

  testWidgets('Mornye on a computer says an empty Library in a gray line', (
    tester,
  ) async {
    await _pump(tester, mornye: true, desktop: true, index: _index(const {}));

    expect(find.text('No folders yet'), findsOneWidget);
    expect(find.textContaining('Local Library settings'), findsOneWidget);
    expect(find.byType(EmptyState), findsNothing);
    expect(
      tester.widget<Text>(find.text('No folders yet')).style?.fontSize,
      13,
    );
  });

  test('Folders is a default Library view', () {
    final container = ProviderContainer(
      overrides: [
        // These tests play songs with a tap on the row.
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(
            const AppSettings(librarySongTap: AppSettings.librarySongTapPlay),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(settingsProvider.notifier).setDefaultLibraryView('folders');
    expect(container.read(settingsProvider).defaultLibraryView, 'folders');
  });
}
