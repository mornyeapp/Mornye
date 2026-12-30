import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/lock_player_state.dart';
import 'package:mornye/widgets/lock_player/lock_player_view.dart';

import 'performance_probe.dart';

const _length = 480;
const _song = LockPlayerSong(
  id: 'sample',
  title: 'Motion sample',
  artist: 'Test',
  length: Duration(seconds: _length * 2),
);

/// The actual lock screen painter running inside the test engine. No
/// platform lock, service, audio output or system settings are involved.
void main() {
  final binding = PerformanceTestBinding.ensureInitialized();
  for (final mornye in [false, true]) {
    final style = mornye ? 'cupertino' : 'material';
    testWidgets('receive and follow long lyrics on $style', (tester) async {
      final probe = PerformanceProbe(binding, tester, suite: 'lock_$style');
      final lyrics = LockPlayerLyrics(_song.id, [
        for (var i = 0; i < _length; i++)
          LockPlayerLine(
            i * 2.0,
            'Sample row $i${i.isEven ? ' with longer text on more than one line' : ''}',
            [(i * 2.0, 0), (i * 2.0 + .7, 7)],
          ),
      ]);
      final time = DateTime(2026, 12, 30, 16, 20);
      LockPlayerState at(int i) => LockPlayerState(
        song: _song,
        playing: true,
        position: Duration(seconds: i * 2),
        at: time.millisecondsSinceEpoch,
        speed: 1,
      );
      const cover = LockPlayerStyle.cover;
      const words = LockPlayerStyle.lyrics;
      final start = at(232);
      final page = ValueNotifier((cover, start, LockPlayerLyrics.none));
      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder(
            valueListenable: page,
            builder: (context, view, _) => LockPlayerView(
              mornye: mornye,
              style: view.$1,
              state: view.$2,
              lyrics: view.$3,
              clock: () => time,
            ),
          ),
        ),
      );
      Future<void> frames(int count) async {
        for (var i = 0; i < count; i++) {
          await binding.endOfFrame;
        }
      }

      await probe.wait(const Duration(milliseconds: 1300));
      await probe.measure(
        'arrive_under_cover',
        () async {
          await frames(1);
          page.value = (cover, start, lyrics);
          await frames(3);
        },
        beforeRun: () async {
          page.value = (cover, start, LockPlayerLyrics.none);
          await probe.wait(const Duration(milliseconds: 120));
        },
        continuous: true,
      );
      await probe.measure('show_seek_and_return', () async {
        await frames(1);
        page.value = (words, start, lyrics);
        await frames(32);
        page.value = (words, at(467), lyrics);
        await frames(18);
        page.value = (words, at(24), lyrics);
        await frames(24);
        page.value = (cover, start, lyrics);
        await frames(32);
      }, continuous: true);
      await tester.pumpWidget(const SizedBox.shrink());
      page.dispose();
      await probe.finish(metadata: {'lines': _length});
    });
  }
}
