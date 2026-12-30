import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/song_parts.dart';

/// The audioplayers deck sends the levels of the mixer to the Darwin fork
/// (`setSongParts`) and reads back how far it is (`getSongParts`).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final sent = <Map<Object?, Object?>>[];
  Completer<void>? answering;
  Object? reading;
  var refuses = false;

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 20));

  AudioplayersPlaybackDeck deckOf(String id, {bool? available = true}) {
    final deck = AudioplayersPlaybackDeck(
      playerId: id,
      songPartsAvailable: available,
    );
    addTearDown(deck.dispose);
    return deck;
  }

  setUp(() {
    sent.clear();
    answering = null;
    reading = null;
    refuses = false;
    for (final name in [
      'xyz.luan/audioplayers.global',
      'xyz.luan/audioplayers.global/events',
    ]) {
      messenger.setMockMethodCallHandler(
        MethodChannel(name),
        (_) async => null,
      );
    }
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers'),
      (call) async {
        final args = call.arguments as Map<Object?, Object?>;
        switch (call.method) {
          case 'create':
            messenger.setMockMethodCallHandler(
              MethodChannel('xyz.luan/audioplayers/events/${args['playerId']}'),
              (_) async => null,
            );
          case 'getDuration':
            return 60000;
          case 'setSongParts':
            sent.add(args);
            if (refuses) throw PlatformException(code: 'DarwinAudioError');
            await answering?.future;
          case 'getSongParts':
            if (refuses) throw PlatformException(code: 'DarwinAudioError');
            return reading;
        }
        return null;
      },
    );
  });

  tearDown(() {
    playbackSongLevels.value = SongLevels.whole;
    playbackSongLevelsArmed.value = false;
    playbackSongPartsModel.value = null;
  });

  test('a song nobody mixes is left alone', () async {
    deckOf('parts-default');
    playbackSongPartsModel.value = '/model';
    await settle();
    expect(sent, isEmpty);
  });

  test('levels and an open mixer reach the player', () async {
    final deck = deckOf('parts-levels');
    expect(deck.takesSongsApart, isTrue);
    playbackSongLevelsArmed.value = true;
    await settle();
    playbackSongLevels.value = SongLevels.musicOnly;
    await settle();
    playbackSongPartsModel.value = '/model';
    await settle();
    playbackSongLevels.value = const SongLevels(drums: 0.5, bass: 0);
    await settle();
    playbackSongLevelsArmed.value = false;
    await settle();
    expect(
      [
        for (final call in sent)
          [
            for (final name in ['vocals', 'drums', 'bass', 'other']) call[name],
            call['armed'],
            call['model'],
          ],
      ],
      [
        [1.0, 1.0, 1.0, 1.0, true, null],
        [0.0, 1.0, 1.0, 1.0, true, null],
        [0.0, 1.0, 1.0, 1.0, true, '/model'],
        [1.0, 0.5, 0.0, 1.0, true, '/model'],
        [1.0, 0.5, 0.0, 1.0, false, '/model'],
      ],
    );
    expect(sent.first['playerId'], 'parts-levels');
  });

  test('a slider sends only its latest level once one is answered', () async {
    deckOf('parts-drag');
    answering = Completer();
    for (var level = 99; level >= 40; level--) {
      playbackSongLevels.value = SongLevels(vocals: level / 100);
      if (level == 90) await settle();
    }
    answering!.complete();
    await settle();
    expect([for (final call in sent) call['vocals']], [0.99, 0.4]);
  });

  test('a player of its own for the next song gets the levels too', () async {
    playbackSongLevels.value = SongLevels.musicOnly;
    final deck = deckOf('parts-next');
    unawaited(deck.setFileSource('/music/next.flac').catchError((_) {}));
    await settle();
    expect([for (final call in sent) call['vocals']], [0.0]);
  });

  test('a player that cannot take songs apart is not asked', () async {
    final deck = deckOf('parts-none', available: false);
    playbackSongLevels.value = SongLevels.vocalsOnly;
    await settle();
    expect(deck.takesSongsApart, isFalse);
    expect(sent, isEmpty);
    expect((await deck.readSongParts()).state, SongPartsState.off);
  });

  test('what the player reports, and what it refuses', () async {
    final deck = deckOf('parts-reading');
    reading = {'state': 'ready', 'vocals': 0.2, 'drums': 0.3, 'other': 0.1};
    final ready = await deck.readSongParts();
    expect(ready.state, SongPartsState.ready);
    expect(
      [for (final part in SongPart.values) ready.of(part)],
      [0.2, 0.3, 0, 0.1],
    );

    reading = {'state': 'something new'};
    expect((await deck.readSongParts()).state, SongPartsState.off);

    refuses = true;
    playbackSongLevels.value = SongLevels.musicOnly;
    await settle();
    expect(sent, hasLength(1));
    expect((await deck.readSongParts()).state, SongPartsState.unavailable);
  });
}
