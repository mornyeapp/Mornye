import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/song_bpm.dart';
import 'package:mornye/utils/beat_taps.dart';

void main() {
  test('a tapped tempo is stored, and nonsense in the store is not', () async {
    String? written;
    final store = SongBpmStore(
      read: () async => '{"a":124,"b":7,"c":"fast","d":120.5,"e":900}',
      write: (value) async => written = value,
    );
    await store.load();
    expect(store.valueFor('a'), 124);
    expect(store.length, 1);
    await store.save('f', 88);
    expect(written, '{"a":124,"f":88}');
  });

  test('only a file of its own is measured', () {
    expect(measurableSongPath('/music/a.flac'), '/music/a.flac');
    expect(
      measurableSongPath('content://example/a', opened: '/proc/self/fd/9'),
      'content://example/a',
    );
    expect(
      measurableSongPath('server://example/a', opened: '/cache/a.flac'),
      '/cache/a.flac',
    );
    expect(measurableSongPath('https://example.com/a.mp3'), isNull);
    expect(
      measurableSongPath('/music/a.flac', opened: 'http://127.0.0.1:1/a'),
      isNull,
    );
    expect(measurableSongPath('/music/album.cue#track01'), isNull);
  });

  group('meter', () {
    test('a tag comes before the sound', () async {
      final meter = SongBpmMeter(
        readTag: (path) async => path == 'tagged' ? 128 : null,
        measure: (_, _) async => 90,
      );
      expect(await meter.bpmOf('tagged'), 128);
      expect(await meter.bpmOf('plain'), 90);
    });

    test('a found tempo is kept, a missing one is looked for again', () async {
      var asked = 0;
      final meter = SongBpmMeter(
        readTag: (_) async => null,
        measure: (_, _) async => ++asked == 1 ? null : 90,
      );
      expect(await meter.bpmOf('song'), isNull);
      expect(await meter.bpmOf('song'), 90);
      expect(await meter.bpmOf('song'), 90);
      expect(asked, 2);
    });

    test('two questions about one song measure it once', () async {
      var asked = 0;
      final result = Completer<int?>();
      final meter = SongBpmMeter(
        readTag: (_) async => null,
        measure: (_, _) {
          asked++;
          return result.future;
        },
      );
      final both = Future.wait([meter.bpmOf('song'), meter.bpmOf('song')]);
      result.complete(90);
      expect(await both, [90, 90]);
      expect(asked, 1);
    });

    test('a song left while it was measured is measured again later', () async {
      final results = {'first': Completer<int?>(), 'second': Completer<int?>()};
      final meter = SongBpmMeter(
        readTag: (_) async => null,
        measure: (path, _) => results[path]!.future,
      );
      final left = meter.bpmOf('first');
      await pumpEventQueue();
      final second = meter.bpmOf('second');
      results['first']!.complete(null);
      results['second']!.complete(140);
      expect(await left, isNull);
      expect(await second, 140);
      results['first'] = Completer()..complete(100);
      expect(await meter.bpmOf('first'), 100);
    });
  });

  group('taps', () {
    BeatTaps tapped(List<int> milliseconds, List<double?> results) {
      final taps = BeatTaps();
      for (final time in milliseconds) {
        results.add(taps.add(Duration(milliseconds: time)));
      }
      return taps;
    }

    test('the fourth tap gives the tempo', () {
      final results = <double?>[];
      tapped([0, 500, 1000, 1500, 2000], results);
      expect(results.take(3), everyElement(isNull));
      expect(results[3], closeTo(120, 0.01));
      expect(results[4], closeTo(120, 0.01));
    });

    test('a pause starts over', () {
      final results = <double?>[];
      final taps = tapped([0, 500, 1000, 1500, 9000], results);
      expect(results.last, isNull);
      expect(taps.count, 1);
    });

    test('taps near the measured tempo, its double or half take it', () {
      expect(settledBpm(122.1, measured: 124), 124);
      expect(settledBpm(251, measured: 124), 248);
      expect(settledBpm(61, measured: 124), 62);
      expect(settledBpm(100.4, measured: 124), 100);
      expect(settledBpm(100.6), 101);
    });
  });
}
