import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/player_lyrics_controls.dart';
import 'package:mornye/widgets/player_panel_transition.dart';
import 'package:mornye/widgets/song_mixer/mixer_scope.dart';

void main() {
  const frame = Duration(microseconds: 8333);
  testWidgets('a cold panel smooths one miss but catches up after a stall', (
    tester,
  ) async {
    tester.view.display.refreshRate = 120;
    addTearDown(tester.view.display.resetRefreshRate);
    late Animation<double> turn;
    Widget panel(bool open) => PlayerPanelTransition(
      open: open,
      motion: const AppMotionSpec(Duration(milliseconds: 350), Curves.linear),
      builder: (context, progress) {
        turn = progress;
        return const SizedBox();
      },
    );

    await tester.pumpWidget(panel(false));
    await tester.pumpWidget(panel(true));
    await tester.pump(frame);
    final first = turn.value;
    expect(first, closeTo(1 / 42, .001));
    await tester.pump(frame * 6);
    expect(turn.value - first, closeTo(first, .001));
    await tester.pump(const Duration(milliseconds: 300));
    expect(turn.value, 1);
    await tester.pumpWidget(panel(false));
    await tester.pump(frame);
    expect(turn.value, closeTo(1 - first, .001));
    await tester.pump(const Duration(milliseconds: 350));
    expect(turn.value, 0);
  });

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';
    for (final hide in [false, true]) {
      final stop = hide ? 'hidden' : 'motion reduced';
      testWidgets('$style stops its moving mixer and controls when $stop', (
        tester,
      ) async {
        tester.view.display.refreshRate = 120;
        addTearDown(tester.view.display.resetRefreshRate);
        final mixer = SongMixerController();
        addTearDown(mixer.dispose);
        final stopped = ValueNotifier(false);
        addTearDown(stopped.dispose);
        double? turn;
        const row = ValueKey('volume');
        const buttons = ValueKey('buttons');
        await tester.pumpWidget(
          Theme(
            data: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
            child: ValueListenableBuilder(
              valueListenable: stopped,
              builder: (context, off, child) => MediaQuery(
                data: MediaQueryData(reduceMotion: off && !hide),
                child: TickerMode(enabled: !off || !hide, child: child!),
              ),
              child: SongMixerScope(
                controller: mixer,
                child: Column(
                  children: [
                    SongMixerMotion(
                      builder: (_, open) {
                        turn = open;
                        return const SizedBox.shrink();
                      },
                    ),
                    ListenableBuilder(
                      listenable: mixer,
                      builder: (_, _) => PlayerLyricsControlsCollapse(
                        key: row,
                        hidden: mixer.open,
                        child: const SizedBox(height: 48),
                      ),
                    ),
                    ListenableBuilder(
                      listenable: mixer,
                      builder: (_, _) => PlayerLyricsControlsVisibility(
                        key: buttons,
                        hidden: mixer.open,
                        child: const SizedBox(height: 32),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final volume = find.byKey(row);
        final element = tester.element(volume);
        final fade = find.descendant(
          of: find.byKey(buttons),
          matching: find.byType(FadeTransition),
        );
        double opacity() => tester.widget<FadeTransition>(fade).opacity.value;
        for (final opening in [true, false]) {
          mixer.toggle();
          await tester.pump();
          for (var i = 0; i < 6; i++) {
            await tester.pump(frame);
          }
          expect(turn, inExclusiveRange(0, 1));
          expect(tester.getSize(volume).height, inExclusiveRange(0, 48));
          expect(opacity(), inExclusiveRange(0, 1));
          final at = turn;
          mixer.toggle();
          await tester.pump();
          expect(turn, at);
          await tester.pump(frame);
          expect(turn, opening ? lessThan(at!) : greaterThan(at!));
          mixer.toggle();
          await tester.pump();
          stopped.value = true;
          await tester.pump();
          expect(turn, opening ? 1 : 0);
          expect(tester.getSize(volume).height, opening ? 0 : 48);
          expect(opacity(), opening ? 0 : 1);
          stopped.value = false;
          await tester.pump();
          await tester.pump(frame);
          expect(turn, opening ? 1 : 0);
          expect(tester.element(volume), same(element));
          expect(tester.binding.transientCallbackCount, 0);
        }
      });
    }
  }
}
