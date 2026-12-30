import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/player_look_ready.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/player_look/look_art.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_timeline.dart';

const _song = MediaItem(
  id: 'one',
  title: 'Song one',
  duration: Duration(minutes: 3),
);
const _line = LookTimeline(line: LookLine.straight, size: Size(300, 40));

class _Remote extends Fake implements LookRemote {
  final seeks = <Duration>[];
  int toggles = 0;
  Future<void> Function()? onSeek;

  @override
  void toggle() => toggles++;

  @override
  Future<void> seek(Duration to) async {
    seeks.add(to);
    await onSeek?.call();
  }
}

class _Player {
  final remote = _Remote();
  final preview = PlaybackSeekPreview();
  final songs = StreamController<MediaItem>.broadcast(sync: true);
  final metadata = PlayerMetadataController();
  final view = ValueNotifier<Widget>(_line);
  late LookPlayback playback;

  Future<void> open(WidgetTester tester, {bool shared = true}) async {
    addTearDown(() async {
      await songs.close();
      view.dispose();
      preview.dispose();
      metadata.dispose();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => songs.stream,
          ),
          playbackStateProvider.overrideWith((ref) => const Stream.empty()),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: LookPlaybackScope(
                metadata: metadata,
                seekPreview: shared ? preview : null,
                remote: remote,
                next: const [],
                child: Builder(
                  builder: (context) {
                    playback = LookPlayback.of(context);
                    return ValueListenableBuilder(
                      valueListenable: view,
                      builder: (_, child, _) => child,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    songs.add(_song);
    await tester.pump();
    await tester.pump();
    expect(playback.item?.id, _song.id);
  }

  Future<TestGesture> hold(WidgetTester tester) async {
    final at = tester.getCenter(find.byType(LookTimeline));
    final finger = await tester.startGesture(at);
    await finger.moveBy(const Offset(60, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(
      playback.seekPreview.value,
      greaterThan(const Duration(seconds: 90)),
    );
    return finger;
  }

  void showDisc() {
    view.value = SizedBox.square(
      dimension: 240,
      child: LookArtView(
        look: readyPlayerLooks.first,
        art: LookArt.disc,
        cover: AppTheme.dark().colorScheme,
      ),
    );
  }
}

void main() {
  testWidgets('a screen reader can still move the line by five seconds', (
    tester,
  ) async {
    final player = _Player();
    await player.open(tester);
    final line = tester
        .widgetList<Semantics>(
          find.descendant(
            of: find.byType(LookTimeline),
            matching: find.byType(Semantics),
          ),
        )
        .singleWhere((widget) => widget.properties.onIncrease != null);
    line.properties.onIncrease!();
    await tester.pump();
    expect(player.remote.seeks, [const Duration(seconds: 5)]);
    expect(player.preview.value, isNull);
  });

  testWidgets('a cancelled drag clears the line without sending a seek', (
    tester,
  ) async {
    final player = _Player();
    await player.open(tester);
    final finger = await player.hold(tester);
    await finger.cancel();
    await tester.pump();
    expect(player.preview.value, isNull);
    expect(player.remote.seeks, isEmpty);
  });

  testWidgets('a second finger leaves the held line where it is', (
    tester,
  ) async {
    final player = _Player();
    await player.open(tester);
    final first = await player.hold(tester);
    final held = player.preview.value!;
    final middle = tester.getCenter(find.byType(LookTimeline));
    final second = await tester.startGesture(middle - const Offset(60, 0));
    await second.moveTo(middle);
    await second.cancel();
    await tester.pump();
    expect(player.preview.value, held);
    await first.up();
    await tester.pump();
    expect(player.remote.seeks, [held]);
    expect(player.preview.value, isNull);
  });

  testWidgets('a seek that ends late leaves a newer preview in place', (
    tester,
  ) async {
    final player = _Player();
    await player.open(tester);
    final ready = Completer<void>();
    player.remote.onSeek = () => ready.future;
    final first = await player.hold(tester);
    await first.up();
    await tester.pump();
    final next = await tester.startGesture(
      tester.getCenter(find.byType(LookTimeline)) - const Offset(50, 0),
    );
    final held = player.preview.value;
    expect(held, isNotNull);
    expect(held, isNot(player.remote.seeks.single));
    ready.complete();
    await tester.pump();
    expect(player.preview.value, held);
    await next.cancel();
    expect(player.preview.value, isNull);
  });

  testWidgets('a failed seek still releases the timeline', (tester) async {
    final player = _Player();
    await player.open(tester);
    player.remote.onSeek = () async => throw StateError('Seek failed');
    final seek = player.playback.beginSeek()!..move(.5);
    await expectLater(seek.finish(), throwsStateError);
    expect(player.preview.value, isNull);
    await tester.pump();
  });

  testWidgets('turning a held timeline upright releases the old finger', (
    tester,
  ) async {
    final player = _Player();
    await player.open(tester);
    final finger = await player.hold(tester);
    player.view.value = const LookTimeline(
      line: LookLine.straight,
      size: Size(40, 300),
    );
    await tester.pump();
    await tester.pump();
    expect(player.preview.value, isNull);
    await finger.up();
    expect(player.remote.seeks, isEmpty);
  });

  testWidgets('a line removed under the finger releases its preview', (
    tester,
  ) async {
    final player = _Player();
    await player.open(tester);
    final finger = await player.hold(tester);
    player.view.value = const SizedBox();
    await tester.pump();
    expect(player.preview.value, isNull);
    await finger.up();
    expect(player.remote.seeks, isEmpty);
  });

  testWidgets('an old release cannot commit a newer preview', (tester) async {
    final player = _Player();
    await player.open(tester);
    final finger = await player.hold(tester);
    const next = Duration(seconds: 27);
    final token = player.preview.begin(next);
    await finger.up();
    await tester.pump();
    expect(player.preview.value, next);
    expect(player.remote.seeks, isEmpty);
    player.preview.end(token);
  });

  testWidgets('the next lock screen song cannot inherit a held position', (
    tester,
  ) async {
    final player = _Player();
    await player.open(tester, shared: false);
    final finger = await player.hold(tester);
    player.songs.add(_song.copyWith(id: 'two', title: 'Song two'));
    await tester.pump();
    expect(player.playback.item?.id, 'two');
    expect(player.playback.seekPreview.value, isNull);
    await finger.up();
    expect(player.remote.seeks, isEmpty);
  });

  testWidgets('a disc includes the first turn while a tap still wins at rest', (
    tester,
  ) async {
    final player = _Player()..showDisc();
    await player.open(tester);
    final middle = tester.getCenter(find.byType(LookArtView));
    final finger = await tester.startGesture(middle + const Offset(75, 0));
    await finger.moveTo(middle + const Offset(0, 75));
    await tester.pump();
    // One turn takes 18 seconds. There was only one movement event.
    expect(player.preview.value?.inMilliseconds, closeTo(4500, 2));
    await finger.up();
    await tester.pump();
    expect(player.remote.seeks.single.inMilliseconds, closeTo(4500, 2));
    expect(player.preview.value, isNull);
    expect(player.remote.toggles, 0);
    await tester.tapAt(middle);
    await tester.pump();
    expect(player.remote.toggles, 1);
    expect(player.remote.seeks, hasLength(1));
  });

  testWidgets('cancelling a disc never sends the last turn to playback', (
    tester,
  ) async {
    final player = _Player()..showDisc();
    await player.open(tester);
    final middle = tester.getCenter(find.byType(LookArtView));
    final finger = await tester.startGesture(middle + const Offset(75, 0));
    await finger.moveTo(middle + const Offset(60, 45));
    await finger.moveTo(middle + const Offset(0, 75));
    await tester.pump();
    expect(player.preview.value, isNotNull);
    await finger.cancel();
    await tester.pump();
    expect(player.preview.value, isNull);
    expect(player.remote.seeks, isEmpty);
  });
}
