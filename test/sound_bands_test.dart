import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/sound_bands.dart';

const _rate = 16000;

/// [seconds] of what [wave] gives for a time, as 16-bit PCM.
Uint8List _sound(double seconds, double Function(double time) wave) {
  final samples = Int16List((seconds * _rate).round());
  for (var i = 0; i < samples.length; i++) {
    samples[i] = (wave(i / _rate) * 32767).round().clamp(-32768, 32767);
  }
  return samples.buffer.asUint8List();
}

double _tone(double time, double hertz) => math.sin(2 * math.pi * hertz * time);

/// A bass drum twice a second.
double _drum(double time) {
  final since = time % .5;
  return .5 * math.exp(-since * 18) * _tone(since, 60);
}

double _swing(Iterable<double> values) =>
    values.reduce(math.max) - values.reduce(math.min);

void main() {
  test('it gives one reading for every 32 ms', () {
    expect(SoundBands.hopSeconds, .032);
    final heard = SoundBands().add(_sound(1.6, (time) => _tone(time, 440)));
    expect(heard, hasLength(50));
  });

  test('silence and a quiet room are zero', () {
    final noise = math.Random(1);
    for (final loud in [0.0, .0004]) {
      final heard = SoundBands().add(
        _sound(2, (_) => loud * (noise.nextDouble() * 2 - 1)),
      );
      for (final band in heard) {
        expect(band, (low: 0.0, middle: 0.0, high: 0.0));
      }
    }
  });

  test('every reading stays between 0 and 1', () {
    final noise = math.Random(2);
    final heard = SoundBands().add(
      _sound(4, (time) => _drum(time) + .3 * (noise.nextDouble() * 2 - 1)),
    );
    for (final (:low, :middle, :high) in heard) {
      for (final part in [low, middle, high]) {
        expect(part, inInclusiveRange(0, 1));
      }
    }
  });

  test('a drum moves the low part and leaves a steady high one', () {
    final heard = SoundBands().add(
      _sound(6, (time) => _drum(time) + .1 * _tone(time, 6000)),
    );
    // The first seconds only learn how loud it is there.
    final later = heard.skip(heard.length ~/ 2);
    expect(_swing(later.map((band) => band.low)), greaterThan(.6));
    expect(_swing(later.map((band) => band.high)), lessThan(.15));
  });

  test('music from across the room moves it as much as music beside it', () {
    double swing(double loud) {
      final heard = SoundBands().add(
        _sound(6, (time) => loud * (_drum(time) + .1 * _tone(time, 900))),
      );
      return _swing(heard.skip(heard.length ~/ 2).map((band) => band.low));
    }

    expect(swing(.1), closeTo(swing(1), .05));
  });

  test('chunks of any size are read as one sound', () {
    final pcm = _sound(1, (time) => _drum(time) + .1 * _tone(time, 3000));
    final whole = SoundBands().add(pcm);
    final bands = SoundBands();
    final parts = <SoundBand>[];
    // An odd size cuts a sample in two.
    for (var at = 0; at < pcm.length; at += 777) {
      parts.addAll(
        bands.add(
          Uint8List.sublistView(pcm, at, math.min(at + 777, pcm.length)),
        ),
      );
    }
    expect(parts, whole);
    expect(bands.add(Uint8List(0)), isEmpty);
  });
}
