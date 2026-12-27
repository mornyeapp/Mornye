import 'package:audio_service/audio_service.dart';
import 'package:flutter/rendering.dart' show debugOnProfilePaint;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/album_gap_fill_provider.dart';
import 'package:mornye/providers/collection_suggestions_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/local_album_screen.dart';
import 'package:mornye/screens/now_playing_screen.dart';
import 'package:mornye/services/collection_suggestions.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/album_track_tile.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';
import 'package:mornye/widgets/floating_chrome_row.dart';
import 'package:mornye/widgets/mini_player.dart';
import 'package:mornye/widgets/page_ground.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/progress_wave.dart';
import 'package:mornye/widgets/row_player.dart';
import 'package:mornye/widgets/row_player_face.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

const _playPause = ValueKey('row-player-play-pause');

class _Player extends MusicPlayerController {
  final toggles = <bool>[];
  final seeks = <Duration>[];

  @override
  Future<void> togglePlayPause(bool isPlaying) async => toggles.add(isPlaying);

  @override
  Future<void> seek(Duration position) async => seeks.add(position);

  int nexts = 0;

  @override
  Future<void> next() async => nexts++;
}

/// The song that plays, by its number; null for none.
class _Now extends Notifier<int?> {
  _Now(this.first);

  final int? first;

  @override
  int? build() => first;

  void play(int? number) => state = number;
}

final _now = NotifierProvider<_Now, int?>(() => _Now(null));

List<LocalLibraryItem> _songs() => [
  for (var number = 1; number <= 30; number++)
    LocalLibraryItem(
      id: 'song-$number',
      trackName: 'S$number',
      artistName: 'Artist',
      albumName: 'Album',
      filePath: '/missing/$number.flac',
      scannedAt: DateTime(2026),
      trackNumber: number,
      duration: 180,
    ),
];

class _Phone {
  _Phone(this.tester, this.player);

  final WidgetTester tester;
  final _Player player;

  RowPlayer get rows => RowPlayer.instance;

  /// The song whose row holds the player.
  String? get held => rows.holder.value?.item?.title;

  ScrollPosition get position =>
      tester.state<ScrollableState>(find.byType(Scrollable).first).position;

  void play(int? number) => ProviderScope.containerOf(
    tester.element(find.byType(LocalAlbumScreen)),
  ).read(_now.notifier).play(number);

  /// Scrolls the row of song [number] to the middle of the screen.
  Future<void> bring(int number) async {
    final row = find.byWidgetPredicate(
      (widget) => widget is AlbumTrackTile && widget.trackName == 'S$number',
      skipOffstage: false,
    );
    while (row.evaluate().isEmpty || tester.getCenter(row).dy > 480) {
      position.jumpTo(position.pixels + 60);
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> rest() async {
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
  }

  /// Runs a change of hands, during which one player shows at a time.
  Future<void> watch() async {
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final inRow = rows.holder.value?.shown.value ?? false;
      expect(inRow && rows.dockShown.value > 0.98, isFalse);
    }
  }

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    expect(rows.holder.value, isNull);
    expect(rows.dockShown.value, 1);
    expect(tester.takeException(), isNull);
  }
}

Future<_Phone> _open(
  WidgetTester tester, {
  int? playing = 2,
  bool reduceMotion = false,
  MaterialMotionTier tier = MaterialMotionTier.flagship,
  double textScale = 1,
  TextDirection direction = TextDirection.ltr,
  Size size = const Size(412, 892),
  Color? page,
  bool besideBar = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1
    ..padding = const FakeViewPadding(top: 40, bottom: 16);
  addTearDown(tester.view.reset);
  final player = _Player();
  final bar = FloatingNavigationBar(
    selectedIndex: 0,
    blur: false,
    onDestinationSelected: (_) {},
    destinations: const [
      NavigationDestination(icon: Icon(Icons.home), label: 'A'),
      NavigationDestination(icon: Icon(Icons.radio), label: 'B'),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        _now.overrideWith(() => _Now(playing)),
        currentMediaItemProvider.overrideWithBuild((ref, _) {
          final number = ref.watch(_now);
          return Stream.value(
            number == null
                ? null
                : MediaItem(
                    id: '/missing/$number.flac',
                    title: 'S$number',
                    artist: 'Artist',
                    duration: const Duration(minutes: 3),
                    extras: {'path': '/missing/$number.flac'},
                  ),
          );
        }),
        playbackStateProvider.overrideWith((ref) => const Stream.empty()),
        playbackPlayingProvider.overrideWithValue(true),
        playbackLoadingProvider.overrideWithValue(false),
        playbackPositionProvider.overrideWithValue(const Duration(minutes: 1)),
        activeRemotePlaybackProvider.overrideWithValue(null),
        musicPlayerControllerProvider.overrideWithValue(player),
        backdropBlurEnabledProvider.overrideWithValue(false),
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        libraryAlbumGapProvider.overrideWith((_, _) async => null),
        libraryBrowsePageLoaderProvider.overrideWithValue(
          (_) async => const LibraryBrowsePage([]),
        ),
        collectionSuggestionsProvider.overrideWith(
          (_, _) async => CollectionSuggestions.empty,
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reduceMotion,
            textScaler: TextScaler.linear(textScale),
          ),
          child: MaterialMotionScope(
            tier: tier,
            child: Directionality(
              textDirection: direction,
              child: AppScaffoldMessenger(child: child!),
            ),
          ),
        ),
        home: Scaffold(
          extendBody: true,
          bottomNavigationBar: FloatingChrome(
            clearance: RowPlayer.instance.clearance,
            clearedHeight: () => RowPlayer.instance.clearedHeight,
            child: besideBar
                ? FloatingChromeRow(
                    barWidth: 300,
                    away: RowPlayer.instance.clearance,
                    docked: RowPlayer.instance.dockShown,
                    bar: bar,
                    player: (beside) => MiniPlayer(
                      floating: true,
                      bottomPadding: 0,
                      beside: beside,
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: FloatingChrome.gap),
                      const MiniPlayer(
                        floating: true,
                        bottomPadding: FloatingChrome.gap,
                      ),
                      bar,
                    ],
                  ),
          ),
          body: Navigator(
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (context) => Theme(
                data: Theme.of(context).copyWith(
                  colorScheme: Theme.of(
                    context,
                  ).colorScheme.copyWith(primaryContainer: page),
                ),
                child: LocalAlbumScreen(
                  albumName: 'Album',
                  artistName: 'Artist',
                  tracks: _songs(),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  final phone = _Phone(tester, player);
  await phone.rest();
  return phone;
}

void main() {
  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('com.zarz.mornye/backend');
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  });

  for (final tier in MaterialMotionTier.values) {
    testWidgets('the player row runs only visible phases on ${tier.name}', (
      tester,
    ) async {
      final phone = await _open(tester, tier: tier);
      expect(
        PlayingPhase.turn.isRunning,
        tier.atLeast(MaterialMotionTier.high),
      );
      expect(PlayingPhase.wave.isRunning, tier.atLeast(MaterialMotionTier.mid));
      final dockLine = find.byKey(const ValueKey('mini-player-progress-line'));
      expect(
        TickerMode.getValuesNotifier(tester.element(dockLine)).value.enabled,
        isFalse,
      );
      await phone.close();
      expect(PlayingPhase.turn.isRunning, isFalse);
      expect(PlayingPhase.wave.isRunning, isFalse);
    });
  }

  testWidgets('a turning cover and wave leave the player row at rest', (
    tester,
  ) async {
    final phone = await _open(tester);
    final face = find.byType(RowPlayerFace);
    final row = tester.renderObject(face);
    final cover = tester.renderObject(
      find.descendant(of: face, matching: find.byType(ClipPath)).first,
    );
    var rowPaints = 0;
    var coverPaints = 0;
    final previous = debugOnProfilePaint;
    debugOnProfilePaint = (object) {
      if (identical(object, row)) rowPaints++;
      if (identical(object, cover)) coverPaints++;
    };
    try {
      for (var tick = 0; tick < 10; tick++) {
        await tester.pump(const Duration(milliseconds: 34));
      }
      expect(coverPaints, 10);
      expect(rowPaints, 0);
    } finally {
      debugOnProfilePaint = previous;
      await phone.close();
    }
  });

  testWidgets('a row and its player dissolve into each other', (tester) async {
    final phone = await _open(tester, playing: null);
    await phone.bring(5);
    await phone.rest();
    double opacity(Finder part) => tester
        .widgetList<Opacity>(
          find.ancestor(of: part, matching: find.byType(Opacity)),
        )
        .fold(1, (all, each) => all * each.opacity);
    final row = find.byWidgetPredicate(
      (widget) => widget is AlbumTrackTile && widget.trackName == 'S5',
    );
    final player = find.byType(RowPlayerFace);
    final number = find.descendant(of: row, matching: find.text('5'));
    expect(number, findsOneWidget);

    phone.play(5);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(number, findsOneWidget);
    expect(opacity(number), greaterThan(.7));
    await phone.rest();
    expect(number, findsNothing);
    expect(player, findsOneWidget);

    phone.play(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(player, findsOneWidget);
    expect(opacity(player), greaterThan(.7));
    await phone.rest();
    expect(player, findsNothing);
    expect(number, findsOneWidget);
    await phone.close();
  });

  testWidgets('the row of the song that plays is its player, and the floating '
      'card and its room are away', (tester) async {
    final phone = await _open(tester);
    expect(phone.held, 'S2');
    expect(find.byType(RowPlayerRow), findsOneWidget);
    expect(phone.rows.dockShown.value, 0);
    expect(phone.rows.clearance.value, 1);
    expect(phone.rows.clearedHeight, greaterThan(64));
    expect(
      tester.getSize(find.byType(RowPlayerRow)).height,
      rowPlayerHeight(tester.element(find.byType(RowPlayerRow))),
    );

    // The page has the card's room to itself: a tap there meets a row.
    final bar = tester.getRect(find.byType(FloatingNavigationBar));
    final hit = tester.hitTestOnBinding(Offset(200, bar.top - 20));
    final rowBoxes = {
      for (final element in find.byType(TrackCard).evaluate())
        element.renderObject,
    };
    expect(hit.path.any((entry) => rowBoxes.contains(entry.target)), isTrue);

    await tester.tap(find.byKey(_playPause));
    expect(phone.player.toggles, [true]);
    await phone.close();
  });

  testWidgets('a message stands in the place the floating card left', (
    tester,
  ) async {
    final phone = await _open(tester);
    final room = phone.rows.clearedHeight;
    // Short of the message's own time.
    Future<void> settle() async {
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    var undone = 0;
    showAppSnackBar(
      tester.element(find.byType(LocalAlbumScreen)),
      content: const Text('Saved'),
      action: SnackBarAction(label: 'Undo', onPressed: () => undone++),
    );
    await settle();
    final board = find.byType(AppMessageRow);
    final bar = tester.getRect(find.byType(FloatingNavigationBar));
    final low = tester.getRect(board);
    expect(low.bottom, lessThan(bar.top));
    expect(bar.top - low.bottom, lessThan(40));

    // The card comes back, and the message makes room for it.
    phone.position.jumpTo(900);
    await settle();
    expect(tester.getRect(board).bottom, closeTo(low.bottom - room, 1));
    phone.position.jumpTo(0);
    await settle();
    expect(tester.getRect(board).bottom, closeTo(low.bottom, 0.1));
    await tester.tap(find.text('Undo'));
    expect(undone, 1);
    await phone.close();
  });

  for (final rebuilt in [false, true]) {
    testWidgets('a held wave cannot seek the next song (rebuilt: $rebuilt)', (
      tester,
    ) async {
      final phone = await _open(tester);
      final face = tester.getRect(find.byType(RowPlayerFace));
      final drag = await tester.startGesture(
        Offset(face.left + 110, face.bottom - 24),
      );
      await drag.moveBy(const Offset(90, 0));
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(LocalAlbumScreen)),
      );
      phone.play(3);
      container.read(currentMediaItemProvider);
      await tester.idle();
      expect(container.read(currentMediaItemProvider).value?.title, 'S3');
      if (rebuilt) {
        await tester.pump();
        await drag.moveBy(const Offset(20, 0));
      }
      await drag.up();
      expect(phone.player.seeks, isEmpty);
      await phone.close();
    });
  }

  testWidgets('a sideways drag on the wave seeks', (tester) async {
    final phone = await _open(tester);
    final face = tester.getRect(find.byType(RowPlayerFace));
    final button = tester.getRect(find.byKey(_playPause));
    // Under the title, before the time.
    final wave = Offset(face.left + 110, face.bottom - 24);
    await tester.dragFrom(wave, Offset(button.left - wave.dx - 80, 0));
    await tester.pump();
    expect(phone.player.seeks, hasLength(1));
    expect(phone.player.seeks.single, greaterThan(const Duration(minutes: 1)));
    expect(find.byType(NowPlayingScreen), findsNothing);
    await phone.close();
  });

  testWidgets('scrolled down to the floating card, the row gives it the '
      'player, and takes it back', (tester) async {
    final phone = await _open(tester, playing: 9);
    // Its row is below the screen's edge.
    expect(phone.held, isNull);
    expect(phone.rows.dockShown.value, 1);
    expect(phone.rows.clearance.value, 0);

    await phone.bring(9);
    await phone.watch();
    expect(phone.held, 'S9');
    expect(phone.rows.dockShown.value, 0);

    phone.position.jumpTo(0);
    await phone.watch();
    expect(phone.held, isNull);
    expect(phone.rows.dockShown.value, 1);
    await phone.close();
  });

  testWidgets('the card flies in the colours it lands in, for a song without '
      'a cover too', (tester) async {
    const page = Color(0xff884422);
    final phone = await _open(tester, playing: 9, page: page);
    await phone.bring(9);
    var seen = 0;
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      for (final face in find.byType(RowPlayerFace).evaluate()) {
        seen++;
        expect(Theme.of(face).colorScheme.primaryContainer, page);
      }
    }
    expect(seen, greaterThan(40));
    expect(phone.held, 'S9');
    await phone.close();
  });

  testWidgets('scrolled under the bar, the floating card rises instead', (
    tester,
  ) async {
    final phone = await _open(tester);
    phone.position.jumpTo(900);
    var last = 0.0;
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(phone.rows.dockShown.value, greaterThanOrEqualTo(last - 0.001));
      last = phone.rows.dockShown.value;
    }
    expect(last, 1);
    expect(phone.held, isNull);
    await phone.close();
  });

  testWidgets('the next song\'s row takes the player from the last one\'s', (
    tester,
  ) async {
    final phone = await _open(tester);
    await phone.bring(4);
    await phone.rest();
    final plain = tester.getSize(find.byType(TrackCard).at(2)).height;
    phone.play(4);
    await phone.watch();
    await phone.rest();
    expect(phone.held, 'S4');
    expect(find.byType(RowPlayerRow), findsOneWidget);
    // The last row is a plain one again.
    expect(tester.getSize(find.byType(TrackCard).at(1)).height, plain);

    // Playback ends where it was: no card comes up for nothing.
    phone.play(null);
    await phone.rest();
    expect(phone.held, isNull);
    expect(find.byType(RowPlayerRow), findsNothing);
    // And the next song starts in its own row.
    phone.play(3);
    await phone.rest();
    expect(phone.held, 'S3');
    expect(phone.rows.dockShown.value, 0);
    await phone.close();
  });

  testWidgets('reduced motion changes hands in place', (tester) async {
    final phone = await _open(tester, playing: 9, reduceMotion: true);
    await phone.bring(9);
    await tester.pump();
    expect(phone.held, 'S9');
    expect(phone.rows.holder.value!.shown.value, isTrue);
    expect(phone.rows.dockShown.value, 0);
    phone.play(8);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(phone.held, 'S8');
    expect(phone.rows.holder.value!.shown.value, isTrue);
    await phone.close();
  });

  testWidgets('picking songs gives the player back to its card', (
    tester,
  ) async {
    final phone = await _open(tester);
    await tester.longPressAt(tester.getCenter(find.byType(RowPlayerRow)));
    await phone.rest();
    expect(phone.held, isNull);
    expect(find.byType(RowPlayerRow), findsNothing);
    expect(phone.rows.dockShown.value, 1);

    await Navigator.of(
      tester.element(find.byType(LocalAlbumScreen)),
    ).maybePop();
    await phone.rest();
    expect(phone.held, 'S2');
    await phone.close();
  });

  testWidgets('a tap opens the full player out of the row, and it closes back '
      'into it', (tester) async {
    final phone = await _open(tester);
    final row = tester.getRect(find.byType(RowPlayerRow));
    await tester.tapAt(row.topLeft + const Offset(150, 26));
    await tester.pump();
    final surface = find.byKey(const ValueKey('player-surface'));
    await tester.pump(const Duration(milliseconds: 16));
    final start = tester.getRect(surface);
    expect(start.left, closeTo(row.left, 16));
    expect(start.width, lessThan(412));
    await phone.rest();
    expect(find.byType(NowPlayingScreen), findsOneWidget);

    final route =
        ModalRoute.of(tester.element(find.byType(NowPlayingScreen)))!
            as NowPlayingRoute;
    expect(route.miniPlayerCard!().radius, rowPlayerRadius);
    final landing = route.miniPlayerGeometry!()!.surface;
    expect(landing.top, closeTo(row.top, 1));
    expect(landing.height, closeTo(row.height, 1));

    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await phone.rest();
    expect(find.byType(NowPlayingScreen), findsNothing);
    expect(phone.held, 'S2');
    expect(phone.rows.holder.value!.shown.value, isTrue);
    await phone.close();
  });

  for (final (name, scale, direction) in [
    ('large text', 2.0, TextDirection.ltr),
    ('right to left', 1.0, TextDirection.rtl),
  ]) {
    testWidgets('the row and its flight fit with $name', (tester) async {
      final phone = await _open(
        tester,
        playing: 9,
        textScale: scale,
        direction: direction,
      );
      await phone.bring(9);
      await phone.watch();
      await phone.rest();
      expect(phone.held, 'S9');
      expect(tester.takeException(), isNull);
      final box = tester.getRect(find.byType(RowPlayerRow));
      expect(box.contains(tester.getCenter(find.byKey(_playPause))), isTrue);
      await phone.close();
    });
  }

  for (final (name, size, playing) in [
    ('upright', const Size(800, 1280), 2),
    ('lying', const Size(1280, 800), 2),
  ]) {
    testWidgets('a tablet held $name plays in the song\'s row, with next '
        'beside pause', (tester) async {
      final tablet = await _open(tester, size: size, playing: playing);
      expect(tablet.held, 'S2');
      expect(tablet.rows.dockShown.value, 0);
      final row = tester.getRect(find.byType(RowPlayerRow));
      final pause = tester.getRect(find.byKey(_playPause));
      final next = tester.getRect(
        find.byKey(const ValueKey('row-player-next')),
      );
      expect(next.left, greaterThan(pause.right));
      expect(next.right, lessThan(row.right));
      await tester.tap(find.byKey(const ValueKey('row-player-next')));
      expect(tablet.player.nexts, 1);

      // Its cover, not the card's, flies to the full player and back.
      final cover = find.descendant(
        of: find.byType(RowPlayerRow),
        matching: find.byType(Hero),
      );
      expect(cover, findsOneWidget);
      await tester.tapAt(row.topLeft + const Offset(150, 26));
      await tablet.rest();
      expect(find.byType(NowPlayingScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tablet.rest();
      expect(find.byType(NowPlayingScreen), findsNothing);
      expect(tablet.held, 'S2');
      expect(tablet.rows.holder.value!.shown.value, isTrue);
      await tablet.close();
    });
  }

  testWidgets('a tablet\'s row gives the player to its card, even when a jump '
      'takes the row off the list', (tester) async {
    final tablet = await _open(tester, size: const Size(800, 1280));
    tablet.position.jumpTo(1400);
    await tablet.rest();
    expect(tablet.held, isNull);
    expect(tablet.rows.dockShown.value, 1);
    tablet.position.jumpTo(0);
    await tablet.rest();
    expect(tablet.held, 'S2');
    expect(tablet.rows.dockShown.value, 0);
    await tablet.close();
  });

  testWidgets('a bar beside the player steps aside for it and back, and never '
      'jumps', (tester) async {
    final tablet = await _open(
      tester,
      size: const Size(800, 1280),
      besideBar: true,
    );
    final bar = find.byType(FloatingNavigationBar);
    double left() => tester.getRect(bar).left;
    const aside = FloatingChromeRow.margin;
    const middle = 250.0;

    /// Runs the bar to [end], in small steps and one direction.
    Future<void> runsTo(double end) async {
      final from = left();
      var last = from;
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final now = left();
        expect((now - last).abs(), lessThan((end - from).abs() / 4 + 1));
        expect((end - now).abs(), lessThanOrEqualTo((end - last).abs() + .01));
        last = now;
      }
      expect(last, moreOrLessEquals(end, epsilon: .5));
    }

    expect(tablet.held, 'S2');
    expect(left(), middle);

    // Its row leaves the list, and comes back.
    tablet.position.jumpTo(1400);
    await runsTo(aside);
    expect(tablet.held, isNull);
    tablet.position.jumpTo(0);
    await runsTo(middle);
    expect(tablet.held, 'S2');

    // Playback ends in the row: the bar has nothing to step aside for.
    tablet.play(null);
    await runsTo(middle);
    tablet.play(3);
    await runsTo(middle);
    expect(tablet.held, 'S3');

    // The page leaves under the row.
    tester
        .state<NavigatorState>(find.byType(Navigator).last)
        .pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const SizedBox()),
        );
    await runsTo(aside);
    expect(tablet.held, isNull);
    expect(tablet.rows.dockShown.value, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the chrome fades into the colour of the page in view', (
    tester,
  ) async {
    const page = Color(0xff334455);
    final navigator = GlobalKey<NavigatorState>();
    Color? painted;
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            Expanded(
              child: Navigator(
                key: navigator,
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) => const Text('Plain', style: TextStyle()),
                ),
              ),
            ),
            PageGroundBuilder(
              surface: Colors.black,
              builder: (context, color, child) {
                painted = color;
                return child!;
              },
              child: const SizedBox(height: 40),
            ),
          ],
        ),
      ),
    );
    expect(painted, Colors.black);
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const PageGround(
          color: page,
          container: Color(0xff445566),
          child: SizedBox(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(painted, page);
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Text('Next')),
    );
    await tester.pumpAndSettle();
    expect(painted, Colors.black);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(painted, page);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(painted, Colors.black);
  });

  testWidgets('a hand over only moves what it built', (tester) async {
    final phone = await _open(tester, playing: 9);
    await phone.bring(9);
    await phone.rest();
    phone.position.jumpTo(0);
    final covers = Set<Widget>.identity();
    final buttons = Set<Widget>.identity();
    final places = <double>{};
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final card = find.byWidgetPredicate(
        (widget) => '${widget.runtimeType}' == '_FlightCard',
      );
      if (card.evaluate().isEmpty) continue;
      Iterable<Widget> under(String type) => tester.widgetList(
        find.descendant(
          of: card,
          matching: find.byWidgetPredicate(
            (widget) => '${widget.runtimeType}' == type,
          ),
        ),
      );
      covers.addAll(under('PlayerArtwork'));
      buttons.addAll(under('_PauseButton'));
      places.add(
        tester
            .getTopLeft(
              find
                  .descendant(of: card, matching: find.byType(PlayerArtwork))
                  .first,
            )
            .dy,
      );
    }
    expect(places.length, greaterThan(8));
    expect(covers.length, lessThanOrEqualTo(3));
    expect(buttons.length, lessThanOrEqualTo(3));
    await phone.close();
  });
}
