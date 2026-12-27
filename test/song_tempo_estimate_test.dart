import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/song_tempo_estimate.dart';

const _samples = songTempoSampleRate * songTempoWindowSeconds;

/// A window whose sample [i] is [level], from -1 to 1.
Uint8List _pcm(double Function(int i, math.Random random) level) {
  final random = math.Random(1);
  final data = ByteData(_samples * 2);
  for (var i = 0; i < _samples; i++) {
    final value = level(i, random).clamp(-1.0, 1.0);
    data.setInt16(i * 2, (value * 30000).round(), Endian.little);
  }
  return data.buffer.asUint8List();
}

/// Short bursts of noise [bpm] times a minute.
Uint8List _beats(double bpm) {
  final period = songTempoSampleRate * 60 / bpm;
  return _pcm(
    (i, random) => math.exp(-(i % period) / 150) * (random.nextDouble() - 0.5),
  );
}

void main() {
  for (final bpm in [72.0, 90.0, 100.0, 124.0, 140.0, 160.0]) {
    test('finds $bpm beats a minute', () {
      final tempo = estimateSongTempo([_beats(bpm)])!;
      expect(tempo.bpm, closeTo(bpm, 0.5));
      expect(tempo.strength, greaterThan(0.5));
    });
  }

  test('parts of a song vote together, and a silent one has no vote', () {
    final silence = _pcm((_, _) => 0);
    final tempo = estimateSongTempo([silence, _beats(124), _beats(124)])!;
    expect(tempo.bpm, closeTo(124, 0.5));
  });

  test('noise has next to no strength, silence and a short part no tempo', () {
    final noise = estimateSongTempo([
      _pcm((_, random) => random.nextDouble() - 0.5),
    ]);
    expect(noise!.strength, lessThan(0.05));
    expect(estimateSongTempo([_pcm((_, _) => 0)]), isNull);
    expect(
      estimateSongTempo([Uint8List.sublistView(_beats(124), 0, 20000)]),
      isNull,
    );
    expect(estimateSongTempo(const []), isNull);
  });
}
