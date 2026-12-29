import 'dart:async';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_mixes_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/weekly_releases_provider.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/weekly_releases.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';
import 'package:mornye/widgets/home_stage/home_stage.dart';
import 'package:mornye/widgets/mini_player.dart';
import 'package:mornye/widgets/mini_player_handoff.dart';
import 'package:mornye/widgets/player_artwork.dart';

import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

const _song = MediaItem(
  id: 'network://nas/Album/song.flac',
  title: 'Saved song',
  artist: 'Artist',
  duration: Duration(minutes: 3),
);

/// Starts the saved session by loading [_song], or answers [started] once
/// [gate] completes.
class _Player extends MusicPlayerController {
  _Player({this.started = true, this.gate});

  final bool started;
  final Completer<void>? gate;
  final items = StreamController<MediaItem?>.broadcast();
  int resumes = 0;

  @override
  Future<bool> resumeSavedSession() async {
    resumes++;
    await gate?.future;
    if (started) items.add(_song);
    return started;
  }

  @override
  Future<void> togglePlayPause(bool isPlaying) async {}

  @override
  Future<void> next() async {}
}

/// Home with the shell's floating mini player over it, nothing loaded yet
/// and a saved session to resume. [shown] stands in for Home's tab.
Widget _shell(
  _Player player, {
  ThemeData? theme,
  bool reduceMotion = false,
  ValueListenable<bool>? shown,
}) => ProviderScope(
  overrides: [
    musicPlayerControllerProvider.overrideWithValue(player),
    currentMediaItemProvider.overrideWithBuild(
      (ref, notifier) => player.items.stream,
    ),
    playbackStateProvider.overrideWith((ref) => const Stream.empty()),
    playbackPlayingProvider.overrideWithValue(false),
    playbackLoadingProvider.overrideWithValue(false),
    playbackPositionProvider.overrideWithValue(Duration.zero),
    activeRemotePlaybackProvider.overrideWithValue(null),
    mornyeLiquidGlassProvider.overrideWithValue(false),
    backdropBlurEnabledProvider.overrideWithValue(false),
    homeNewReleasesProvider.overrideWith(
      (ref) => Stream.value(const <WeeklyRelease>[]),
    ),
    weeklyReleasesProvider.overrideWith(
      (ref, refresh) async => const WeeklyReleaseFeed([]),
    ),
    settingsProvider.overrideWith(
      () => FixedSettingsNotifier(
        AppSettings(
          searchProvider: 'example',
          homeFeedProvider: AppSettings.homeFeedProviderOff,
          hasSearchedBefore: true,
        ),
      ),
    ),
    extensionProvider.overrideWith(_Extensions.new),
    exploreProvider.overrideWith(_Explore.new),
    downloadHistoryProvider.overrideWith(_History.new),
    downloadQueueProvider.overrideWith(_Queue.new),
    recentAccessProvider.overrideWith(_Recent.new),
    libraryMixesProvider.overrideWith((ref) async => const []),
    playerUiEnabledProvider.overrideWithValue(true),
    playbackResumeProvider.overrideWith(
      (ref) async => (
        media: const PlayableMedia(
          id: 'network://nas/Album/song.flac',
          source: 'network://nas/Album/song.flac',
          title: 'Saved song',
          artist: 'Artist',
        ),
        position: const Duration(seconds: 23),
      ),
    ),
  ],
  child: MaterialApp(
    theme: theme ?? AppTheme.dark(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: reduceMotion
        ? (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          )
        : null,
    home: Scaffold(
      body: Stack(
        children: [
          ValueListenableBuilder(
            valueListenable: shown ?? ValueNotifier(true),
            builder: (context, shown, home) =>
                TickerMode(enabled: shown, child: home!),
            child: const HomeTab(),
          ),
          const Align(
            alignment: Alignment.bottomCenter,
            child: FloatingChrome(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(height: FloatingChrome.gap),
                  MiniPlayer(floating: true, bottomPadding: 0),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  ),
);

Future<void> _open(
  WidgetTester tester,
  _Player player, {
  Size size = const Size(412, 892),
  ThemeData? theme,
  bool reduceMotion = false,
  ValueListenable<bool>? shown,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(player.items.close);
  await tester.pumpWidget(
    _shell(player, theme: theme, reduceMotion: reduceMotion, shown: shown),
  );
  // Home keeps an animation running, so it never settles.
  for (var frame = 0; frame < 10; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

final _play = find.descendant(
  of: find.byType(HomeTab),
  matching: findByTooltip('Play'),
);

final _stage = find.byType(HomeStage);

final _miniCover = find.byWidgetPredicate(
  (widget) => widget is Hero && widget.tag == kNowPlayingArtworkHeroTag,
  skipOffstage: false,
);

/// The cover a hand-off draws: scaled into its rect, it is the only one
/// filling a box that way.
final _carried = find.byWidgetPredicate(
  (widget) => widget is FittedBox && widget.fit == BoxFit.fill,
);

double _miniCoverOpacity(WidgetTester tester) => tester
    .widget<Opacity>(
      find
          .descendant(
            of: _miniCover,
            matching: find.byType(Opacity),
            skipOffstage: false,
          )
          .first,
    )
    .opacity;

void main() {
  testWidgets('Play on the stage carries its cover into the mini player', (
    tester,
  ) async {
    final player = _Player();
    await _open(tester, player);
    expect(tester.takeException(), isNull);
    final source = tester.getRect(
      find.descendant(of: _stage, matching: find.byType(PlayerArtwork)).first,
    );
    expect(source.width, greaterThan(200));
    final carriedBefore = _carried.evaluate().length;

    await tester.tap(_play);
    // Playback starts in the tap itself; the cover waits on its picture.
    expect(player.resumes, 1);
    final handoff = MiniPlayerHandoff.active;
    expect(handoff, isNotNull);
    expect(handoff!.flying, isFalse);

    final rects = <Rect>[];
    var opacityWhileFlying = 1.0;
    var stageGoneWhileFlying = false;
    var stageFoldingWhileFlying = false;
    for (
      var frame = 0;
      frame < 60 && MiniPlayerHandoff.active != null;
      frame++
    ) {
      await tester.pump(const Duration(milliseconds: 16));
      if (MiniPlayerHandoff.active?.flying ?? false) {
        rects.add(MiniPlayerHandoff.active!.rect);
        opacityWhileFlying = _miniCoverOpacity(tester);
        final stage = _stage.evaluate().isNotEmpty;
        if (rects.length == 1) stageFoldingWhileFlying = stage;
        stageGoneWhileFlying = !stage;
      }
    }
    expect(MiniPlayerHandoff.active, isNull);
    expect(rects.length, greaterThan(10));
    // It leaves from the stage's cover, while the stage folds away.
    expect((rects.first.center - source.center).distance, lessThan(1));
    expect(rects.first.width, inInclusiveRange(200, source.width));
    expect(stageFoldingWhileFlying, isTrue);
    expect(stageGoneWhileFlying, isTrue);
    // The mini player's own cover stays out until this one lands on it.
    expect(opacityWhileFlying, 0);
    final slot = tester.getRect(_miniCover);
    expect(slot.size, const Size(44, 44));
    expect((rects.last.center - slot.center).distance, lessThan(2));
    expect((rects.last.width - slot.width).abs(), lessThan(1));
    expect(_miniCoverOpacity(tester), 1);
    expect(_carried.evaluate().length, carriedBefore);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the flight keeps the app animation pace', (tester) async {
    Future<int> flightFrames() async {
      final player = _Player();
      await _open(tester, player);
      await tester.tap(_play);
      var frames = 0;
      for (var frame = 0; frame < 120; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (MiniPlayerHandoff.active == null) break;
        if (MiniPlayerHandoff.active!.flying) frames++;
      }
      await tester.pumpWidget(const SizedBox());
      return frames;
    }

    final designed = await flightFrames();
    MotionPace.speed = 0.5;
    addTearDown(() => MotionPace.speed = 1);
    final slowed = await flightFrames();
    expect(designed, inInclusiveRange(20, 28));
    expect(slowed, closeTo(designed * 2, 2));
  });

  testWidgets('the picture opens the player without a hand-off', (
    tester,
  ) async {
    final player = _Player(gate: Completer<void>());
    await _open(tester, player);
    await tester.tap(find.text('Saved song'));
    expect(player.resumes, 1);
    expect(MiniPlayerHandoff.active, isNull);
  });

  testWidgets('a start that fails leaves the stage as it was', (tester) async {
    final gate = Completer<void>();
    final player = _Player(started: false, gate: gate);
    await _open(tester, player);
    final carriedBefore = _carried.evaluate().length;
    await tester.tap(_play);
    await tester.pump(const Duration(milliseconds: 16));
    expect(MiniPlayerHandoff.active, isNotNull);
    gate.complete();
    await tester.pump(const Duration(milliseconds: 16));
    expect(MiniPlayerHandoff.active, isNull);
    expect(_stage, findsOneWidget);
    expect(find.text('Saved song'), findsOneWidget);
    expect(_carried.evaluate().length, carriedBefore);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a page opened while the song loads takes the cover away', (
    tester,
  ) async {
    final gate = Completer<void>();
    final player = _Player(gate: gate);
    await _open(tester, player);
    final carriedBefore = _carried.evaluate().length;
    await tester.tap(_play);
    expect(MiniPlayerHandoff.active, isNotNull);
    final navigator = Navigator.of(tester.element(find.byType(HomeTab)));
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pump();
    expect(MiniPlayerHandoff.active, isNull);
    gate.complete();
    await tester.pump(const Duration(milliseconds: 100));
    navigator.pop();
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // Back on Home the song is in the mini player, its own cover shown.
    expect(_miniCoverOpacity(tester), 1);
    expect(_carried.evaluate().length, carriedBefore);
  });

  testWidgets('leaving Home mid-flight takes the cover away', (tester) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    final player = _Player();
    await _open(tester, player, shown: shown);
    await tester.tap(_play);
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(MiniPlayerHandoff.active?.flying, isTrue);
    shown.value = false;
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(MiniPlayerHandoff.active, isNull);
    expect(_miniCoverOpacity(tester), 1);
  });

  testWidgets('opening the player mid-flight takes the cover away', (
    tester,
  ) async {
    final player = _Player();
    await _open(tester, player);
    await tester.tap(_play);
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(MiniPlayerHandoff.active?.flying, isTrue);
    NowPlayingRoute.moving.value = true;
    addTearDown(() => NowPlayingRoute.moving.value = false);
    await tester.pump(const Duration(milliseconds: 16));
    expect(MiniPlayerHandoff.active, isNull);
    expect(_miniCoverOpacity(tester), 1);
  });

  testWidgets('reduced motion shows the song at once', (tester) async {
    final player = _Player();
    await _open(tester, player, reduceMotion: true);
    await tester.tap(_play);
    expect(player.resumes, 1);
    expect(MiniPlayerHandoff.active, isNull);
    await tester.pump();
    await tester.pump();
    expect(_miniCover, findsOneWidget);
    expect(_miniCoverOpacity(tester), 1);
  });

  testWidgets('nothing is carried on Mornye or a tablet', (tester) async {
    final source = GlobalKey();
    // A new tree each time: a theme change would animate.
    Widget page(ThemeData theme) => ProviderScope(
      key: UniqueKey(),
      overrides: [
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => const Stream.empty(),
        ),
        mornyeLiquidGlassProvider.overrideWithValue(false),
        backdropBlurEnabledProvider.overrideWithValue(false),
        playerUiEnabledProvider.overrideWithValue(true),
      ],
      child: MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Column(
            children: [
              SizedBox.square(key: source, dimension: 64),
              const MiniPlayer(floating: true),
            ],
          ),
        ),
      ),
    );
    MiniPlayerHandoff? begin() => MiniPlayerHandoff.begin(
      tester.element(find.byKey(source)),
      source: source,
      radius: 14,
      cover: const SizedBox(),
    );
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    tester.view.physicalSize = const Size(412, 892);
    await tester.pumpWidget(page(MornyeTheme.build(Brightness.dark)));
    expect(begin(), isNull);

    tester.view.physicalSize = const Size(1024, 1366);
    await tester.pumpWidget(page(AppTheme.dark()));
    expect(begin(), isNull);

    // The same card on a Material phone is carried.
    tester.view.physicalSize = const Size(412, 892);
    await tester.pumpWidget(page(AppTheme.dark()));
    final handoff = begin();
    expect(handoff, isNotNull);
    handoff!.cancel();
    expect(MiniPlayerHandoff.active, isNull);
    expect(MiniPlayerHandoff.coverAway.value, isFalse);
  });

  testWidgets('a player bar takes only covers sent to it, once they play', (
    tester,
  ) async {
    const bar = Rect.fromLTWH(500, 540, 44, 44);
    final owner = Object();
    MiniPlayerHandoff.attachSlot(owner, (
      bounds: () => bar,
      radius: 12,
    ), stays: true);
    addTearDown(() => MiniPlayerHandoff.detachSlot(owner));
    final source = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox.square(key: source, dimension: 34),
        ),
      ),
    );
    MiniPlayerHandoff? begin({required bool toBar}) => MiniPlayerHandoff.begin(
      source.currentContext!,
      source: source,
      radius: 8,
      cover: const ColoredBox(color: Colors.red),
      toBar: toBar,
    );
    // The phone's cards ask for a card that floats in, not for a bar.
    expect(MiniPlayerHandoff.slotOnScreen(), isNull);
    expect(begin(toBar: false), isNull);

    final handoff = begin(toBar: true)!;
    await tester.pump(const Duration(milliseconds: 50));
    // The bar keeps the cover it has until the song has started.
    expect(handoff.flying, isFalse);
    expect(MiniPlayerHandoff.coverAway.value, isFalse);
    handoff.settle(started: true);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 80));
    expect(handoff.flying, isTrue);
    expect(MiniPlayerHandoff.coverAway.value, isTrue);
    expect(handoff.rect.left, inExclusiveRange(0, bar.left + 60));
    await tester.pumpAndSettle();
    expect(MiniPlayerHandoff.active, isNull);
    expect(MiniPlayerHandoff.coverAway.value, isFalse);

    begin(toBar: true)!.settle(started: false);
    expect(MiniPlayerHandoff.active, isNull);
  });
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState();
}

class _Explore extends ExploreNotifier {
  @override
  ExploreState build() => const ExploreState();

  @override
  Future<void> fetchHomeFeed({bool forceRefresh = false}) async {}
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Queue extends DownloadQueueNotifier {
  @override
  DownloadQueueState build() => const DownloadQueueState();
}

class _Recent extends RecentAccessNotifier {
  @override
  RecentAccessState build() => const RecentAccessState(isLoaded: true);
}
