import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/motion/arriving_row.dart';
import 'package:mornye/widgets/player_queue_sheet.dart';

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

/// Gives every cover [scheme] without decoding an image.
class _CoverPalette extends PlayerArtworkPalette {
  _CoverPalette(this.scheme);

  final ColorScheme scheme;

  @override
  ColorScheme? peek(String source, Brightness brightness) => scheme;

  @override
  Future<ColorScheme?> resolve(String source, Brightness brightness) async =>
      scheme;
}

final _defaultQueue = [
  for (var i = 0; i < 40; i++)
    MediaItem(id: 'song$i', title: 'Song $i', artist: 'Artist'),
];

/// A queue entry that counts the rows built for it: only a real row reads
/// the title.
class _CountedItem extends MediaItem {
  const _CountedItem(this.index, this.builds)
    : super(id: 'song$index', title: 'Song $index', artist: 'Artist');

  final int index;
  final Set<int> builds;

  @override
  String get title {
    builds.add(index);
    return super.title;
  }
}

/// Shows the Material queue for a player on [playing]; [sheet] opens it the
/// way Now Playing does, otherwise it fills the page like the desktop panel.
Future<(ScrollController, StreamController<MediaItem?>)> _pump(
  WidgetTester tester, {
  required int playing,
  bool sheet = false,
  bool phone = false,
  bool mornye = false,
  bool embedded = false,
  List<MediaItem>? queue,
  StreamController<List<MediaItem>>? queueUpdates,
}) async {
  if (phone) {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }
  final songs = queue ?? _defaultQueue;
  final current = StreamController<MediaItem?>();
  addTearDown(current.close);
  final scroll = ScrollController();
  addTearDown(scroll.dispose);
  final container = ProviderContainer(
    overrides: [
      settingsProvider.overrideWith(_Settings.new),
      initialSettingsProvider.overrideWithValue(const AppSettings()),
      musicPlayerControllerProvider.overrideWithValue(MusicPlayerController()),
      currentMediaItemProvider.overrideWithBuild(
        (ref, notifier) => current.stream,
      ),
      playQueueProvider.overrideWith(
        (ref) => queueUpdates?.stream ?? Stream.value(songs),
      ),
      playbackStateProvider.overrideWith(
        (ref) => Stream.value(PlaybackState(queueIndex: playing)),
      ),
    ],
  );
  addTearDown(container.dispose);
  queueUpdates?.add(songs);
  current.add(songs[playing]);
  final theme = mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: theme,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: sheet
              ? Builder(
                  builder: (context) => TextButton(
                    onPressed: () =>
                        showPlayerQueueSheet(context, theme.colorScheme),
                    child: const Text('Open queue'),
                  ),
                )
              : PlayerQueueSheet(
                  colorScheme: theme.colorScheme,
                  scrollController: scroll,
                  embedded: embedded,
                ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (sheet) {
    await tester.tap(find.text('Open queue'));
    await tester.pumpAndSettle();
  }
  return (scroll, current);
}

Finder _row(int index) => find.widgetWithText(ListTile, 'Song $index');

/// The gap between two rows of the connected group.
const _rowGap = 2.0;

double _listTop(WidgetTester tester) =>
    tester.getTopLeft(find.byType(ReorderableListView)).dy;

void main() {
  testWidgets('the queue opens at the playing song, one song above it', (
    tester,
  ) async {
    final (scroll, _) = await _pump(tester, playing: 20);

    expect(_row(0), findsNothing);
    expect(_row(20), findsOneWidget);
    final rowHeight = tester.getSize(_row(20)).height + _rowGap;
    expect(scroll.offset, moreOrLessEquals(19 * rowHeight));
    expect(tester.getTopLeft(_row(19)).dy, moreOrLessEquals(_listTop(tester)));
  });

  testWidgets('a song put in the queue while it is open makes room as it '
      'comes in; a queue replaced shows at once', (tester) async {
    final updates = StreamController<List<MediaItem>>();
    addTearDown(updates.close);
    final songs = _defaultQueue.take(4).toList();
    await _pump(tester, playing: 0, queue: songs, queueUpdates: updates);
    final rowHeight = tester.getSize(_row(1)).height + _rowGap;
    final before = tester.getTopLeft(_row(1)).dy;
    final growing = find.descendant(
      of: find.byType(ArrivingRow),
      matching: find.byType(SizeTransition),
    );

    const added = MediaItem(id: 'added', title: 'Added', artist: 'Artist');
    updates.add([songs.first, added, ...songs.skip(1)]);
    // The queue arrives, then the sheet builds the row with it.
    await tester.pump();
    await tester.pump();
    expect(growing, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 48));
    expect(
      tester.getTopLeft(_row(1)).dy,
      inExclusiveRange(before + 1, before + rowHeight - 1),
    );
    await tester.pumpAndSettle();
    expect(growing, findsNothing);
    expect(tester.getTopLeft(_row(1)).dy, moreOrLessEquals(before + rowHeight));

    updates.add(_defaultQueue.skip(10).take(4).toList());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(growing, findsNothing);
  });

  testWidgets('a song change while open never moves the list', (tester) async {
    final (scroll, current) = await _pump(tester, playing: 20);
    final opened = scroll.offset;

    current.add(_defaultQueue[30]);
    await tester.pumpAndSettle();
    expect(scroll.offset, opened);

    // The user can still scroll back to the songs already played.
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(_row(0), findsOneWidget);
  });

  for (final playing in [0, 1]) {
    testWidgets('song ${playing + 1} opens at the top', (tester) async {
      final (scroll, _) = await _pump(tester, playing: playing);
      expect(scroll.offset, 0);
      expect(_row(0), findsOneWidget);
    });
  }

  testWidgets('the last song opens at the end without overscroll', (
    tester,
  ) async {
    final (scroll, _) = await _pump(tester, playing: 39);
    expect(scroll.offset, scroll.position.maxScrollExtent);
    expect(_row(39), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long queue opens far down without building the songs '
      'before the playing one', (tester) async {
    final builds = <int>{};
    final queue = [for (var i = 0; i < 3000; i++) _CountedItem(i, builds)];
    final (scroll, _) = await _pump(tester, playing: 2500, queue: queue);

    final rowHeight = tester.getSize(_row(2500)).height + _rowGap;
    expect(scroll.offset, moreOrLessEquals(2499 * rowHeight));
    expect(
      tester.getTopLeft(_row(2499)).dy,
      moreOrLessEquals(_listTop(tester)),
    );
    // Only the first screen, measured before the jump, and the screen the
    // jump lands on.
    expect(builds.length, lessThan(80));
    expect(builds.where((index) => index > 40 && index < 2400), isEmpty);

    // No empty box stays behind: the rows kept above the viewport are real,
    // and so are the songs before them once the user scrolls back.
    expect(
      find.byWidgetPredicate(
        (widget) => widget is SizedBox && widget.key is ObjectKey,
        skipOffstage: false,
      ),
      findsNothing,
    );
    scroll.jumpTo(scroll.offset - 6 * rowHeight);
    await tester.pumpAndSettle();
    expect(_row(2494), findsOneWidget);
    expect(_row(2496), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a short queue gets a sheet that ends at its last song', (
    tester,
  ) async {
    await _pump(
      tester,
      playing: 0,
      sheet: true,
      queue: _defaultQueue.sublist(0, 2),
    );
    final list = find.byType(ReorderableListView);
    // The list's own padding is all that follows the last song.
    expect(
      tester.getBottomLeft(list).dy - tester.getBottomLeft(_row(1)).dy,
      moreOrLessEquals(24),
    );
    expect(
      tester.getSize(list).height,
      moreOrLessEquals(2 * tester.getSize(_row(0)).height + _rowGap + 24),
    );
  });

  testWidgets('the songs are one connected group of rows', (tester) async {
    // The playing row is a pill, so it sits away from the rows measured.
    await _pump(tester, playing: 3, queue: _defaultQueue.sublist(0, 5));
    Finder surface(int index) =>
        find.ancestor(of: _row(index), matching: find.byType(Material)).first;
    BorderRadius corners(int index) =>
        ((tester.widget<Material>(surface(index)).shape!
                    as RoundedRectangleBorder)
                .borderRadius
            as BorderRadius);

    // Each row is its own surface, a small gap from the next.
    expect(
      tester.getTopLeft(surface(1)).dy - tester.getBottomLeft(surface(0)).dy,
      moreOrLessEquals(_rowGap),
    );
    // Large corners close the group, small ones join the rows inside it.
    expect(corners(0).topLeft.x, greaterThan(corners(0).bottomLeft.x));
    expect(corners(1).topLeft, corners(1).bottomLeft);
    expect(corners(4).bottomLeft.x, greaterThan(corners(4).topLeft.x));
    expect(tester.takeException(), isNull);
  });

  for (final phone in [true, false]) {
    testWidgets('on a ${phone ? 'phone' : 'larger screen'} the song that '
        'starts playing eases into a pill', (tester) async {
      final (_, current) = await _pump(
        tester,
        playing: 2,
        phone: phone,
        queue: _defaultQueue.sublist(0, 8),
      );
      Material surface(int index) => tester.widget<Material>(
        find.ancestor(of: _row(index), matching: find.byType(Material)).first,
      );
      final rest = surface(5).color;
      final playing = surface(2).color;
      expect(surface(2).shape, isA<StadiumBorder>());
      expect(surface(5).shape, isA<RoundedRectangleBorder>());
      // Each row gives under the finger.
      expect(
        find.ancestor(of: _row(5), matching: find.byType(ExpressivePressable)),
        findsOneWidget,
      );

      current.add(_defaultQueue[5]);
      await tester.pump();
      // The move starts with the next frame.
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 50));
      // Midway the fill is between the two and the corners still moving.
      for (final index in [2, 5]) {
        expect(surface(index).color, isNot(anyOf(rest, playing)));
        expect(surface(index).shape, isNot(isA<StadiumBorder>()));
        expect(surface(index).shape, isNot(isA<RoundedRectangleBorder>()));
      }

      await tester.pumpAndSettle();
      expect(surface(5).shape, isA<StadiumBorder>());
      expect(surface(5).color, playing);
      expect(surface(2).shape, isA<RoundedRectangleBorder>());
      expect(surface(2).color, rest);
      expect(tester.takeException(), isNull);
    });
  }

  for (final embedded in [true, false]) {
    testWidgets(
      embedded
          ? "a computer's panel fills the playing row from its cover"
          : 'a sheet fills the playing row from the scheme it is given',
      (tester) async {
        final cover = ColorScheme.fromSeed(seedColor: const Color(0xFFE0A030));
        PlayerArtworkTheme.debugPalette = _CoverPalette(cover);
        addTearDown(() => PlayerArtworkTheme.debugPalette = null);
        final songs = [
          for (var i = 0; i < 6; i++)
            MediaItem(
              id: 'song$i',
              title: 'Song $i',
              artist: 'Artist',
              artUri: Uri.parse('https://example.com/cover$i.jpg'),
            ),
        ];
        final (_, current) = await _pump(
          tester,
          playing: 2,
          embedded: embedded,
          queue: songs,
        );
        Material surface(int index) => tester.widget<Material>(
          find.ancestor(of: _row(index), matching: find.byType(Material)).first,
        );
        final app = AppTheme.light().colorScheme;
        final playing = embedded ? cover : app;
        expect(surface(2).color, playing.primaryContainer);
        // The other rows and the page keep the app's colours.
        expect(surface(4).color, isNot(cover.primaryContainer));
        expect(
          tester.widget<Text>(find.text('Song 2')).style?.color,
          playing.onPrimaryContainer,
        );

        current.add(songs[4]);
        await tester.pumpAndSettle();
        expect(surface(4).color, playing.primaryContainer);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Mornye keeps its queue rows as they were', (tester) async {
    await _pump(
      tester,
      playing: 2,
      mornye: true,
      queue: _defaultQueue.sublist(0, 8),
    );
    expect(find.byType(ExpressivePressable), findsNothing);
    final surface = tester.widget<Material>(
      find.ancestor(of: _row(2), matching: find.byType(Material)).first,
    );
    expect(surface.shape, isA<RoundedRectangleBorder>());
  });

  testWidgets('the Now Playing sheet opens at the playing song and scrolls '
      'back before it closes', (tester) async {
    await _pump(tester, playing: 20, sheet: true);
    expect(_row(20), findsOneWidget);
    expect(_row(0), findsNothing);
    final sheetTop = tester.getTopLeft(find.byType(PlayerQueueSheet)).dy;

    // Dragging down first shows the songs before it, in the same sheet size.
    await tester.drag(_row(20), const Offset(0, 200));
    await tester.pumpAndSettle();
    expect(find.byType(PlayerQueueSheet), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(PlayerQueueSheet)).dy,
      moreOrLessEquals(sheetTop),
    );
    expect(_row(17), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
