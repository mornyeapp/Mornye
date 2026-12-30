import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/song_lyrics_offset_provider.dart';
import 'package:mornye/widgets/song_details/song_words.dart';

const _row = (id: 'library', path: '/device/new.flac');
const _line = Duration(seconds: 12);
final _old = MediaItem(
  id: _row.id,
  title: 'Old',
  extras: const {'source': '/device/old.flac'},
);
final _target = MediaItem(
  id: 'queue',
  title: 'New',
  extras: const {'source': 'EXISTS:/device/new.flac'},
);

class _Item extends CurrentMediaItemNotifier {
  @override
  Stream<MediaItem?> build() => const Stream.empty();

  void show(MediaItem item) => state = AsyncData(item);
}

class _Player implements MusicPlayerController {
  final seeks = <Duration>[];
  final toggles = <bool>[];
  Completer<void>? waiting;

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    await waiting?.future;
  }

  @override
  Future<void> togglePlayPause(bool playing) async => toggles.add(playing);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Player player;
  late _Item current;
  late WidgetRef ref;
  var playing = false;

  Future<void> show(WidgetTester tester, MediaItem item) async {
    current = _Item();
    player = _Player();
    playing = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          musicPlayerControllerProvider.overrideWithValue(player),
          currentMediaItemProvider.overrideWith(() => current),
          playbackPlayingProvider.overrideWith((_) => playing),
          playbackLoadingProvider.overrideWithValue(false),
          lyricsOffsetMsForSongProvider.overrideWith(
            (_, key) => key == songLyricsOffsetKeyOf(_target) ? -250 : 0,
          ),
        ],
        child: Consumer(
          builder: (context, widgetRef, _) {
            ref = widgetRef;
            ref.watch(mediaItemPlaybackUiProvider(_row));
            return const SizedBox();
          },
        ),
      ),
    );
    current.show(item);
    await tester.pump();
  }

  testWidgets('opening a missing file never seeks the previous song', (
    tester,
  ) async {
    await show(tester, _old);
    await playSongFrom(ref, _row, open: () async {}, at: _line);
    expect(player.seeks, isEmpty);
    expect(player.toggles, isEmpty);
  });

  testWidgets('a newly opened file uses its own offset and plays once', (
    tester,
  ) async {
    await show(tester, _old);
    await playSongFrom(
      ref,
      _row,
      open: () async => current.show(_target),
      at: _line,
    );
    expect(player.seeks, [const Duration(milliseconds: 11750)]);
    expect(player.toggles, isEmpty);
  });

  testWidgets('a paused song resumes after seeking and clamps early lines', (
    tester,
  ) async {
    await show(tester, _target);
    await playSongFrom(ref, _row, open: null, at: Duration.zero);
    expect(player.seeks, [Duration.zero]);
    expect(player.toggles, [false]);
  });

  for (final change in ['song', 'playing', 'unmounted']) {
    testWidgets('a late seek does not restart playback after $change', (
      tester,
    ) async {
      await show(tester, _target);
      final waiting = player.waiting = Completer<void>();
      final action = playSongFrom(ref, _row, open: null, at: _line);
      expect(player.seeks, [const Duration(milliseconds: 11750)]);
      switch (change) {
        case 'song':
          current.show(_old);
        case 'playing':
          playing = true;
          ref.invalidate(playbackPlayingProvider);
        case 'unmounted':
          await tester.pumpWidget(const SizedBox());
      }
      await tester.pump();
      waiting.complete();
      await action;
      expect(player.toggles, isEmpty);
    });
  }
}
