import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';
import 'package:mornye/widgets/expressive_playback_transport.dart';
import 'package:mornye/widgets/mini_player.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _song = MediaItem(
  id: 'song',
  title: 'Song Title',
  artist: 'Artist Name',
  duration: Duration(minutes: 3),
);

final _card = find.byType(FloatingChromeSurface);
final _chrome = find.byType(FloatingChrome);

Widget _app(
  Stream<MediaItem?> songs, {
  bool reduceMotion = false,
  bool bar = true,
  bool docked = false,
}) => ProviderScope(
  overrides: [
    currentMediaItemProvider.overrideWithBuild((ref, notifier) => songs),
    playbackStateProvider.overrideWith((ref) => const Stream.empty()),
    playbackPlayingProvider.overrideWithValue(false),
    playbackLoadingProvider.overrideWithValue(false),
    playbackPositionProvider.overrideWithValue(Duration.zero),
    activeRemotePlaybackProvider.overrideWithValue(null),
    mornyeLiquidGlassProvider.overrideWithValue(false),
    backdropBlurEnabledProvider.overrideWithValue(false),
  ],
  child: MaterialApp(
    theme: AppTheme.dark(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: child!,
    ),
    home: Scaffold(
      body: Align(
        alignment: Alignment.bottomCenter,
        // Beside a rail the card floats alone, with no gap under it.
        child: docked
            ? const MiniPlayer(bottomPadding: 0)
            : FloatingChrome(
                child: bar
                    ? const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(height: FloatingChrome.gap),
                          MiniPlayer(
                            floating: true,
                            bottomPadding: FloatingChrome.gap,
                          ),
                        ],
                      )
                    : const MiniPlayer(floating: true, bottomPadding: 0),
              ),
      ),
    ),
  ),
);

/// The card's opacity as drawn.
double _opacity(WidgetTester tester) {
  var opacity = 1.0;
  for (
    RenderObject? node = tester.renderObject(_card);
    node != null;
    node = node.parent
  ) {
    if (node is RenderOpacity) opacity *= node.opacity;
  }
  return opacity;
}

/// Where a clip above the card cuts it first, or infinity where none does.
double _cutAt(WidgetTester tester) {
  var cut = double.infinity;
  for (
    var node = tester.renderObject(_card).parent;
    node != null;
    node = node.parent
  ) {
    if (node is RenderClipRect && node.clipBehavior != Clip.none) {
      final bottom = node.localToGlobal(node.size.bottomLeft(Offset.zero)).dy;
      cut = math.min(cut, bottom);
    }
  }
  return cut;
}

/// Delivers [song] and builds the frame it changes.
Future<void> _play(
  WidgetTester tester,
  StreamController<MediaItem?> songs,
  MediaItem? song,
) async {
  songs.add(song);
  await tester.pump();
  await tester.pump();
}

/// The card's top and opacity on each 16 ms frame while it is there.
Future<List<(double, double)>> _frames(WidgetTester tester) async {
  final frames = <(double, double)>[];
  for (var frame = 0; frame < 60; frame++) {
    if (_card.evaluate().isEmpty) break;
    frames.add((tester.getRect(_card).top, _opacity(tester)));
    await tester.pump(const Duration(milliseconds: 16));
  }
  return frames;
}

Future<StreamController<MediaItem?>> _phone(
  WidgetTester tester, {
  MediaItem? song,
  bool reduceMotion = false,
}) async {
  tester.view.physicalSize = const Size(1080, 2424);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final songs = StreamController<MediaItem?>();
  addTearDown(songs.close);
  await tester.pumpWidget(_app(songs.stream, reduceMotion: reduceMotion));
  await _play(tester, songs, song);
  await tester.pumpAndSettle();
  return songs;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a floating card rises in with the first song, solid early', (
    tester,
  ) async {
    final songs = await _phone(tester);
    expect(_card, findsNothing);
    final bare = tester.getRect(_chrome).top;

    await _play(tester, songs, _song);
    final first = tester.getRect(_card).top;
    final frames = await _frames(tester);
    final rest = tester.getRect(_card).top;
    // It comes from behind the edge under it, where its room opens.
    expect(first, greaterThan(rest + 60));
    expect(frames.first.$2, lessThan(0.5));
    // It only ever comes up, and is solid within about 100 ms.
    for (var i = 1; i < frames.length; i++) {
      expect(frames[i].$1, lessThanOrEqualTo(frames[i - 1].$1 + 0.05));
      expect(frames[i].$2, greaterThanOrEqualTo(frames[i - 1].$2));
    }
    expect(frames[6].$2, 1);
    expect(frames.last.$1, closeTo(rest, 0.5));
    expect(_opacity(tester), 1);
    // The chrome made room for the card and the gap under it.
    expect(
      bare - tester.getRect(_chrome).top,
      closeTo(64 + FloatingChrome.gap, 0.01),
    );
  });

  testWidgets('the chrome opens and closes the card\'s room with it', (
    tester,
  ) async {
    final songs = await _phone(tester);
    final bare = tester.getRect(_chrome).top;

    Future<void> inStep() async {
      for (var frame = 0; frame < 30; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (_card.evaluate().isEmpty) break;
        // The card's top is the room's: the chrome's top a gap above it.
        expect(
          tester.getRect(_card).top - tester.getRect(_chrome).top,
          closeTo(FloatingChrome.gap, 0.01),
        );
      }
    }

    await _play(tester, songs, _song);
    await inStep();
    await tester.pumpAndSettle();
    await _play(tester, songs, null);
    await inStep();
    await tester.pumpAndSettle();
    expect(_card, findsNothing);
    expect(tester.getRect(_chrome).top, bare);
  });

  testWidgets('with no bar under it the card comes and goes past the '
      'window\'s edge', (tester) async {
    // A landscape tablet: the card floats beside the rail, over a taskbar.
    tester.view.physicalSize = const Size(2388, 1668);
    tester.view.devicePixelRatio = 2;
    tester.view.padding = const FakeViewPadding(bottom: 48);
    addTearDown(tester.view.reset);
    final songs = StreamController<MediaItem?>();
    addTearDown(songs.close);
    await tester.pumpWidget(_app(songs.stream, bar: false));
    await _play(tester, songs, null);
    await tester.pumpAndSettle();
    final edge = tester.getRect(_chrome).bottom;
    final floor = edge - 24 - FloatingChrome.bottomMargin;

    Future<int> uncut() async {
      var below = 0;
      for (var frame = 0; frame < 30; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (_card.evaluate().isEmpty) break;
        final card = tester.getRect(_card);
        if (card.bottom > floor + 0.5) below++;
        // Only the window cuts it, never a line above the taskbar.
        expect(
          _cutAt(tester),
          greaterThanOrEqualTo(math.min(card.bottom, edge)),
        );
      }
      return below;
    }

    await _play(tester, songs, _song);
    expect(await uncut(), greaterThan(3));
    await tester.pumpAndSettle();
    expect(tester.getRect(_card).bottom, closeTo(floor, 0.01));
    await _play(tester, songs, null);
    expect(await uncut(), greaterThan(3));
    await tester.pumpAndSettle();
    expect(_card, findsNothing);
  });

  testWidgets('over a bar the card is cut at the bar\'s edge as it goes', (
    tester,
  ) async {
    final songs = await _phone(tester, song: _song);
    final floor = tester.getRect(_chrome).bottom - FloatingChrome.bottomMargin;

    await _play(tester, songs, null);
    for (var frame = 0; frame < 8; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final card = tester.getRect(_card);
      if (card.bottom + FloatingChrome.gap > floor + 0.5) {
        expect(_cutAt(tester), closeTo(floor, 0.01));
      }
    }
  });

  testWidgets('a cleared card sinks away with its last song, then goes', (
    tester,
  ) async {
    final songs = await _phone(tester, song: _song);
    final rest = tester.getRect(_card);

    await _play(tester, songs, null);
    await tester.pump(const Duration(milliseconds: 48));
    // Still titled: beside the boxed pair the test font's wide title loops,
    // so its second copy counts too.
    expect(find.text(_song.title), findsWidgets);
    expect(tester.getRect(_card).top, greaterThan(rest.top + 2));
    // A leaving card takes no touches.
    expect(
      tester
          .hitTestOnBinding(rest.center)
          .path
          .any((entry) => entry.target == tester.renderObject(_card)),
      isFalse,
    );

    final frames = await _frames(tester);
    for (var i = 1; i < frames.length; i++) {
      expect(frames[i].$1, greaterThanOrEqualTo(frames[i - 1].$1));
      expect(frames[i].$2, lessThanOrEqualTo(frames[i - 1].$2));
    }
    // It fades as it goes behind the edge, and is gone in about a third of
    // a second, as the player shrinks.
    expect(frames.last.$2, lessThan(0.1));
    expect(frames.length, lessThan(20));
    expect(_card, findsNothing);
    expect(find.text(_song.title), findsNothing);
  });

  testWidgets('a song back while the card leaves turns it around', (
    tester,
  ) async {
    final songs = await _phone(tester, song: _song);
    final rest = tester.getRect(_card);

    await _play(tester, songs, null);
    await tester.pump(const Duration(milliseconds: 48));
    final leaving = tester.getRect(_card).top;
    expect(leaving, greaterThan(rest.top + 2));
    songs.add(_song);
    await tester.pump();
    await tester.pump();
    // It goes on from where it stands.
    expect(tester.getRect(_card).top, closeTo(leaving, 1));
    await tester.pumpAndSettle();
    expect(tester.getRect(_card), rest);
    expect(_opacity(tester), 1);
  });

  testWidgets('reduced motion shows and takes the card away at once', (
    tester,
  ) async {
    final songs = await _phone(tester, reduceMotion: true);

    await _play(tester, songs, _song);
    final first = tester.getRect(_card);
    expect(_opacity(tester), 1);
    await tester.pumpAndSettle();
    expect(tester.getRect(_card), first);

    await _play(tester, songs, null);
    expect(_card, findsNothing);
  });

  testWidgets('a floating card holds the player\'s boxed play and next, inset '
      'like its cover, in a card rounder than a tile', (tester) async {
    await _phone(tester, song: _song);

    final pair = find.descendant(
      of: _card,
      matching: find.byType(ExpressivePlaybackTransport),
    );
    expect(pair, findsOneWidget);
    expect(tester.widget<ExpressivePlaybackTransport>(pair).mini, isTrue);
    // Both glyphs sit in filled shapes of the pair's own height.
    final boxes = find.descendant(of: pair, matching: find.byType(Tooltip));
    expect(boxes, findsNWidgets(2));
    for (final box in boxes.evaluate()) {
      expect(tester.getRect(find.byWidget(box.widget)).height, 44);
    }
    expect(
      find.descendant(of: _card, matching: find.byType(AppIconButton)),
      findsNothing,
    );

    final card = tester.getRect(_card);
    final cover = tester.getRect(
      find.descendant(of: _card, matching: find.byType(Hero)),
    );
    expect(
      card.right - tester.getRect(pair).right,
      moreOrLessEquals(cover.left - card.left),
    );
    expect(
      tester.widget<FloatingChromeSurface>(_card).borderRadius,
      BorderRadius.circular(20),
    );
  });

  testWidgets('reduced motion keeps the floating card\'s plain glyphs', (
    tester,
  ) async {
    await _phone(tester, song: _song, reduceMotion: true);

    expect(
      find.descendant(
        of: _card,
        matching: find.byType(ExpressivePlaybackTransport),
      ),
      findsNothing,
    );
    expect(
      find.descendant(of: _card, matching: find.byType(AppIconButton)),
      findsNWidgets(2),
    );
  });

  for (final docked in [false, true]) {
    for (final tablet in [false, true]) {
      final where =
          '${tablet ? 'tablet' : 'phone'} ${docked ? 'docked' : 'floating'}';
      testWidgets('a $where mini player lifts its whole cover when songs '
          'are queued by hand, and nothing cuts it', (tester) async {
        tester.view.physicalSize = tablet
            ? const Size(2560, 1600)
            : const Size(1080, 2424);
        tester.view.devicePixelRatio = tablet ? 2 : 3;
        addTearDown(tester.view.reset);
        final songs = StreamController<MediaItem?>();
        addTearDown(songs.close);
        await tester.pumpWidget(_app(songs.stream, docked: docked));
        await _play(tester, songs, _song);
        await tester.pumpAndSettle();

        final rest = _paintedCover(tester);
        final hero = tester.getRect(find.byType(Hero));
        queueAddedByHand.value++;
        var peak = rest;
        var frames = 0;
        await tester.pump();
        while (tester.binding.transientCallbackCount > 0 && frames < 60) {
          await tester.pump(const Duration(milliseconds: 16));
          frames++;
          final painted = _paintedCover(tester);
          if (painted.height > peak.height) peak = painted;
        }
        // The clip itself grows, corners and all, about 12 to 15 percent.
        expect(peak.height / rest.height, inInclusiveRange(1.12, 1.15));
        expect(peak.center.dx, moreOrLessEquals(rest.center.dx));
        expect(peak.center.dy, moreOrLessEquals(rest.center.dy));
        // Long enough to see: 350 to 450 ms at Animation speed 1.
        expect(frames * 16, inInclusiveRange(350, 470));
        // At rest the cover and the Hero's rect are where they were.
        expect(_paintedCover(tester), rest);
        expect(tester.getRect(find.byType(Hero)), hero);
      });
    }
  }
}

/// The cover's clip as painted on screen: through every transform above it,
/// cut by every clip above it.
Rect _paintedCover(WidgetTester tester) {
  final clip = tester.renderObject<RenderBox>(
    find
        .descendant(of: find.byType(Hero), matching: find.byType(ClipRRect))
        .first,
  );
  var painted = MatrixUtils.transformRect(
    clip.getTransformTo(null),
    Offset.zero & clip.size,
  );
  for (var node = clip.parent; node != null; node = node.parent) {
    final clips = switch (node) {
      RenderClipRect(:final clipBehavior) ||
      RenderClipRRect(:final clipBehavior) ||
      RenderClipPath(:final clipBehavior) => clipBehavior != Clip.none,
      _ => false,
    };
    if (clips && node is RenderBox) {
      painted = painted.intersect(
        MatrixUtils.transformRect(
          node.getTransformTo(null),
          Offset.zero & node.size,
        ),
      );
    }
  }
  return painted;
}
