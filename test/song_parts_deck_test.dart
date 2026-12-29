import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/song_parts.dart';

/// The audioplayers deck sends the levels of the mixer to the Darwin fork
/// (`setVocals`) and reads back how far it is (`getVocals`).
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
          case 'setVocals':
            sent.add(args);
            if (refuses) throw PlatformException(code: 'DarwinAudioError');
            await answering?.future;
          case 'getVocals':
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
  });

  test('a song nobody mixes is left alone', () async {
    deckOf('parts-default');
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
    playbackSongLevelsArmed.value = false;
    await settle();
    expect(sent, [
      {'playerId': 'parts-levels', 'voice': 1.0, 'music': 1.0, 'armed': true},
      {'playerId': 'parts-levels', 'voice': 0.0, 'music': 1.0, 'armed': true},
      {'playerId': 'parts-levels', 'voice': 0.0, 'music': 1.0, 'armed': false},
    ]);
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
    expect([for (final call in sent) call['voice']], [0.99, 0.4]);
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
    reading = {'state': 'ready', 'voice': 0.2, 'music': 0.3};
    final ready = await deck.readSongParts();
    expect(ready.state, SongPartsState.ready);
    expect((ready.vocals, ready.music), (0.2, 0.3));

    reading = {'state': 'something new'};
    expect((await deck.readSongParts()).state, SongPartsState.off);

    refuses = true;
    playbackSongLevels.value = SongLevels.musicOnly;
    await settle();
    expect(sent, hasLength(1));
    expect((await deck.readSongParts()).state, SongPartsState.unavailable);
  });
}
