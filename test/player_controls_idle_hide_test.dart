// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/controllers/player_controls_idle_hide.dart';

void main() {
  const wait = Duration(seconds: 5);

  late bool available;
  late bool autoHides;
  late bool blocked;
  late int changes;

  PlayerControlsIdleHide controls() => PlayerControlsIdleHide(
    available: () => available,
    autoHides: () => autoHides,
    blocked: () => blocked,
  )..addListener(() => changes++);

  setUp(() {
    available = true;
    autoHides = true;
    blocked = false;
    changes = 0;
  });

  test('hides after a quiet spell', () {
    fakeAsync((async) {
      final hide = controls()..refresh();
      async.elapse(wait - const Duration(milliseconds: 1));
      expect(hide.hidden, isFalse);
      async.elapse(const Duration(milliseconds: 1));
      expect(hide.hidden, isTrue);
      expect(changes, 1);
    });
  });

  test('a touch on the controls starts the wait over', () {
    fakeAsync((async) {
      final hide = controls()..refresh();
      async.elapse(const Duration(seconds: 4));
      hide.touchDown(1);
      // Held for longer than the wait, as on a volume drag.
      async.elapse(const Duration(seconds: 8));
      expect(hide.hidden, isFalse);
      hide.touchUp(1);
      async.elapse(const Duration(seconds: 4));
      expect(hide.hidden, isFalse);
      async.elapse(const Duration(seconds: 1));
      expect(hide.hidden, isTrue);
    });
  });

  test('waits again while a menu is open over the player', () {
    fakeAsync((async) {
      final hide = controls()..refresh();
      blocked = true;
      async.elapse(const Duration(seconds: 12));
      expect(hide.hidden, isFalse);
      blocked = false;
      async.elapse(wait);
      expect(hide.hidden, isTrue);
    });
  });

  test('never hides by itself where it may not, but a tap still does', () {
    fakeAsync((async) {
      autoHides = false;
      final hide = controls()..refresh();
      async.elapse(const Duration(minutes: 1));
      expect(hide.hidden, isFalse);
      hide.toggle();
      expect(hide.hidden, isTrue);
    });
  });

  test('a song without a full screen cover does not hide them', () {
    fakeAsync((async) {
      available = false;
      final hide = controls()..refresh();
      async.elapse(const Duration(minutes: 1));
      hide.toggle();
      expect(hide.hidden, isFalse);
      expect(changes, 0);

      // The next song has one: its controls are shown for the whole wait.
      available = true;
      hide.refresh();
      async.elapse(wait - const Duration(milliseconds: 1));
      expect(hide.hidden, isFalse);
      async.elapse(const Duration(milliseconds: 1));
      expect(hide.hidden, isTrue);
    });
  });

  test('shows them again once the cover no longer fills the screen', () {
    fakeAsync((async) {
      final hide = controls()..toggle();
      expect(hide.hidden, isTrue);
      available = false;
      hide.refresh();
      expect(hide.hidden, isFalse);
    });
  });

  test('a change that is not a touch leaves a running wait alone', () {
    fakeAsync((async) {
      final hide = controls()..refresh();
      async.elapse(const Duration(seconds: 3));
      hide.refresh();
      async.elapse(const Duration(seconds: 2));
      expect(hide.hidden, isTrue);
    });
  });

  test('showing them, as on a pause, waits for playback to hide again', () {
    fakeAsync((async) {
      final hide = controls()..toggle();
      autoHides = false;
      hide.show();
      async.elapse(const Duration(minutes: 1));
      expect(hide.hidden, isFalse);
      autoHides = true;
      hide.refresh();
      async.elapse(wait);
      expect(hide.hidden, isTrue);
    });
  });

  test('a tap brings them back and the wait starts again', () {
    fakeAsync((async) {
      final hide = controls()..toggle();
      hide.touchDown(1);
      hide.touchUp(1);
      hide.toggle();
      expect(hide.hidden, isFalse);
      async.elapse(wait);
      expect(hide.hidden, isTrue);
    });
  });

  test('stops waiting once disposed', () {
    fakeAsync((async) {
      final hide = controls()..refresh();
      hide.dispose();
      async.elapse(wait);
      expect(changes, 0);
    });
  });
}
