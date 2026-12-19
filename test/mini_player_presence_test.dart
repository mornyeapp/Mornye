import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';
import 'package:mornye/widgets/mini_player.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _song = MediaItem(
  id: 'song',
  title: 'Song Title',
  artist: 'Artist Name',
  duration: Duration(minutes: 3),
);

final _card = find.byType(FloatingChromeSurface);

Widget _app(Stream<MediaItem?> songs, {bool reduceMotion = false}) =>
    ProviderScope(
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
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: FloatingChrome(
              child: const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(height: FloatingChrome.gap),
                  MiniPlayer(floating: true, bottomPadding: FloatingChrome.gap),
                ],
              ),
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

    await _play(tester, songs, _song);
    final frames = await _frames(tester);
    final rest = tester.getRect(_card).top;
    expect(frames.first.$1, greaterThan(rest + 8));
    expect(frames.first.$2, lessThan(0.5));
    // It only ever comes up, and is solid within about 200 ms.
    for (var i = 1; i < frames.length; i++) {
      expect(frames[i].$2, greaterThanOrEqualTo(frames[i - 1].$2));
    }
    expect(frames[12].$2, 1);
    expect(frames.last.$1, closeTo(rest, 0.5));
    expect(_opacity(tester), 1);
  });

  testWidgets('a cleared card sinks away with its last song, then goes', (
    tester,
  ) async {
    final songs = await _phone(tester, song: _song);
    final rest = tester.getRect(_card);

    await _play(tester, songs, null);
    await tester.pump(const Duration(milliseconds: 48));
    expect(find.text(_song.title), findsOneWidget);
    expect(tester.getRect(_card).top, greaterThan(rest.top + 2));
    expect(_opacity(tester), lessThan(0.9));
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
    // Gone within about 300 ms.
    expect(frames.length, lessThan(19));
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
}
