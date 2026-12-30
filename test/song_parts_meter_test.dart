import 'dart:async';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/song_mixer_provider.dart';
import 'package:mornye/services/song_parts.dart';

void main() {
  tearDown(() {
    playbackSongPartsModel.value = null;
    playbackSongLevelsArmed.value = false;
  });

  for (final split in [false, true]) {
    test(
      'one meter frame follows the same clock in both directions, split $split',
      () {
        fakeAsync((time) {
          playbackSongPartsModel.value = split ? '/model' : null;
          var index = 0;
          final meter = SongPartsMeter(() async {
            final i = index++;
            return SongPartsReading(
              SongPartsState.ready,
              vocals: .026 * i,
              drums: .01 * i,
              other: .013 * i,
            );
          }, stopwatch: clock.stopwatch());
          expect(meter.frame().beat(), 0);
          meter.hold();
          time.elapse(const Duration(milliseconds: 250));
          final frame = meter.frame();
          // 60 ms of headroom puts the playhead 80% through sample 3.
          expect(frame.loudness(SongPart.vocals), closeTo(.38, 1e-9));
          expect(frame.loudness(SongPart.vocals, .19), 0);
          expect(frame.loudness(SongPart.vocals, 9), 0);
          expect(frame.loudness(SongPart.vocals, -.1), closeTo(.5, 1e-9));
          expect(frame.loudness(SongPart.drums, .04), closeTo(.15, 1e-9));
          expect(frame.beat(), closeTo(split ? .19 : .352, 1e-9));
          time.elapse(const Duration(milliseconds: 10));
          expect(frame.loudness(SongPart.vocals), closeTo(.38, 1e-9));
          expect(meter.frame().loudness(SongPart.vocals), closeTo(.4, 1e-9));
          meter.release();
          meter.dispose();
          expect(time.periodicTimerCount, 0);
        });
      },
    );
  }

  test(
    'a delayed reading cannot show the old song after the meter reopens',
    () {
      fakeAsync((time) {
        final previous = Completer<SongPartsReading>();
        var reads = 0;
        final meter = SongPartsMeter(
          () async => reads++ == 0
              ? previous.future
              : const SongPartsReading(SongPartsState.ready, vocals: .13),
          stopwatch: clock.stopwatch(),
        );
        meter
          ..hold()
          ..release()
          ..hold();
        previous.complete(const SongPartsReading(SongPartsState.slow));
        time.flushMicrotasks();
        expect(meter.state.value, SongPartsState.off);
        time.elapse(const Duration(milliseconds: 50));
        expect(meter.frame().loudness(SongPart.vocals), closeTo(.5, 1e-9));
        expect(meter.state.value, SongPartsState.ready);
        meter.dispose();
      });
    },
  );
}
