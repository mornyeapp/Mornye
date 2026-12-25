import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/models/song_shape.dart';
import 'package:mornye/services/song_beats.dart';

/// 16-bit mono sound at 16 kHz whose loudness at a time is [loudness], 0 to 1.
Uint8List sound(double seconds, double Function(double time) loudness) {
  final random = math.Random(7);
  final samples = Int16List((seconds * 16000).round());
  for (var i = 0; i < samples.length; i++) {
    samples[i] = ((random.nextDouble() * 2 - 1) * 32000 * loudness(i / 16000))
        .round();
  }
  return samples.buffer.asUint8List();
}

/// A hit every [every] seconds from [first] on, over soft music.
double Function(double) hits(double every, {double first = .5}) => (time) {
  final since = (time - first) % every;
  return time < first ? .02 : .02 + .5 * math.exp(-since * 18);
};

void main() {
  group('shape', () {
    test('a key always gives the same shape, another key another one', () {
      final one = SongShape.fromKey('song-1');
      expect(one.toJson(), SongShape.fromKey('song-1').toJson());
      expect(one.toJson(), isNot(SongShape.fromKey('song-2').toJson()));
      for (var i = 0; i < 200; i++) {
        final petals = SongShape.fromKey('$i').petals;
        expect(petals.length, inInclusiveRange(2, 4));
        for (final petal in petals) {
          expect(petal.at, inExclusiveRange(0, 1));
          expect(petal.height, inInclusiveRange(.3, 1));
        }
      }
    });

    test('three equal sides stay between the base and the edge', () {
      final radii = SongShape.fromKey('song').radii;
      expect(radii, hasLength(SongShape.points));
      for (var i = 0; i < radii.length; i++) {
        expect(radii[i], inInclusiveRange(SongShape.base, 1));
        expect(radii[i], radii[i % SongShape.sidePoints]);
      }
      expect(radii.reduce(math.max), greaterThan(.85));
      expect(const SongShape([]).radii.toSet(), {SongShape.base});
    });

    test('survives a round trip and refuses what is no shape', () {
      final shape = SongShape.fromKey('song');
      expect(SongShape.fromJson(shape.toJson())!.toJson(), shape.toJson());
      for (final broken in [
        null,
        'x',
        <int>[],
        [10, 20],
        [1, 2, 3],
        [1, 2, 'a', 4],
      ]) {
        expect(SongShape.fromJson(broken), isNull, reason: '$broken');
      }
    });

    test('the history keeps it; an older song gets one of its own', () {
      final song = RecognizedSong(
        key: '1',
        title: 'Song',
        artist: 'Artist',
        recognizedAt: DateTime.utc(2026),
      );
      expect(song.toJson(), isNot(contains('shape')));
      expect(song.shape, isNull);
      expect(
        song.outline.toJson(),
        RecognizedSong.fromJson(song.toJson())!.outline.toJson(),
      );

      final shape = SongShape.fromKey('heard');
      final copy = RecognizedSong.fromJson(song.withShape(shape).toJson())!;
      expect(copy.shape!.toJson(), shape.toJson());
      expect(copy.outline.toJson(), shape.toJson());
    });
  });

  group('beats', () {
    test('a petal stands where the music hits', () {
      final beats = SongBeats()..add(sound(4, hits(1)));
      // What plays before the first hit may leave a small one.
      final at = [
        for (final petal in beats.shape.petals)
          if (petal.height > .5) petal.at,
      ];
      expect(at, hasLength(inInclusiveRange(3, 4)));
      for (final place in at) {
        // Hits come at .5, 1.5, 2.5 and 3.5 of the four seconds.
        expect((place * 4 - .5) % 1, anyOf(lessThan(.08), greaterThan(.92)));
      }
    });

    test('the next round draws over the last one', () {
      final beats = SongBeats()..add(sound(12, hits(1)));
      expect(beats.seconds, closeTo(12, .05));
      expect(beats.shape.petals, hasLength(inInclusiveRange(3, 4)));
      final at = [for (final petal in beats.shape.petals) petal.at];
      expect(at, [...at]..sort());
    });

    test('pieces of any size give the same shape', () {
      final pcm = sound(5, hits(1.1));
      final whole = SongBeats()..add(pcm);
      final pieces = SongBeats();
      final random = math.Random(3);
      for (var from = 0; from < pcm.length;) {
        final to = math.min(pcm.length, from + 1 + random.nextInt(4001));
        pieces.add(Uint8List.sublistView(pcm, from, to));
        from = to;
      }
      expect(pieces.shape.toJson(), whole.shape.toJson());
      expect(pieces.shape.petals, isNotEmpty);
    });

    test('music without hits still draws', () {
      final beats = SongBeats()..add(sound(4, (_) => .2));
      expect(beats.shape.petals.length, inInclusiveRange(2, 4));
      expect(beats.isFaint, isFalse);
    });

    test('far music is faint until it comes near', () {
      final beats = SongBeats()..add(sound(2, (_) => .0008));
      // It gets a moment first.
      expect(beats.isFaint, isFalse);
      beats.add(sound(2, (_) => .0008));
      expect(beats.isFaint, isTrue);
      beats.add(sound(3, (_) => .1));
      expect(beats.isFaint, isFalse);
    });
  });
}
