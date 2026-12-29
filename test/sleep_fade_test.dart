import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/sleep_fade.dart';

void main() {
  setUp(() => playbackSleepGain.value = 1);
  tearDown(() {
    playbackSleepGain.value = 1;
    playbackOutputVolume.value = 1;
  });

  test('the last minute falls to silence and leaves the time before alone', () {
    fakeAsync((async) {
      final fade = SleepFade()..follow(const Duration(minutes: 45));
      async.elapse(const Duration(minutes: 44));
      expect(playbackSleepGain.value, 1);

      var last = 1.0;
      for (var i = 0; i < 59; i++) {
        async.elapse(const Duration(seconds: 1));
        expect(playbackSleepGain.value, lessThan(last));
        last = playbackSleepGain.value;
      }
      expect(last, lessThan(0.001));
      async.elapse(const Duration(seconds: 5));
      expect(playbackSleepGain.value, 0);
      // Nothing is left running once it is silent.
      expect(async.pendingTimers, isEmpty);

      fade.reset();
      expect(playbackSleepGain.value, 1);
    });
  });

  test('halfway through, the music is well below half', () {
    fakeAsync((async) {
      final fade = SleepFade()..follow(SleepFade.length);
      async.elapse(const Duration(seconds: 30));
      expect(playbackSleepGain.value, closeTo(0.25, 1e-9));
      fade.reset();
    });
  });

  test('a timer moved or turned off glides back, then stops', () {
    fakeAsync((async) {
      final fade = SleepFade()..follow(SleepFade.length);
      async.elapse(const Duration(seconds: 50));
      final soft = playbackSleepGain.value;
      expect(soft, lessThan(0.05));

      // Ten more minutes: up over a moment, down again in the last minute.
      fade.follow(const Duration(minutes: 10, seconds: 10));
      async.elapse(const Duration(seconds: 1));
      expect(playbackSleepGain.value, closeTo(soft + (1 - soft) / 2, 1e-9));
      async.elapse(const Duration(seconds: 1));
      expect(playbackSleepGain.value, 1);
      async.elapse(const Duration(minutes: 9, seconds: 38));
      expect(playbackSleepGain.value, closeTo(0.25, 1e-9));

      fade.release();
      async.elapse(const Duration(seconds: 2));
      expect(playbackSleepGain.value, 1);
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('a time shorter than the fade fades over all of it', () {
    fakeAsync((async) {
      final fade = SleepFade()..follow(const Duration(seconds: 4));
      async.elapse(const Duration(seconds: 2));
      expect(playbackSleepGain.value, closeTo(0.25, 1e-9));
      async.elapse(const Duration(seconds: 2));
      expect(playbackSleepGain.value, 0);
      fade.reset();

      fade.follow(const Duration(milliseconds: 1));
      async.elapse(const Duration(seconds: 1));
      expect(playbackSleepGain.value, 0);
      fade.reset();
      expect(playbackSleepGain.value, 1);
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('the mix gain is the slider and the sleep timer together', () {
    var changes = 0;
    void changed() => changes++;
    playbackMixGainChanges.addListener(changed);
    playbackOutputVolume.value = 0.5;
    playbackSleepGain.value = 0.4;
    expect(playbackMixGain, closeTo(0.2, 1e-9));
    expect(playbackOutputVolume.value, 0.5);
    expect(changes, 2);
    playbackMixGainChanges.removeListener(changed);
    playbackSleepGain.value = 1;
    expect(changes, 2);
  });
}
