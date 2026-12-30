import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/lyric_gap_indicator.dart';

const _vsync = Duration(microseconds: 8333);

/// Steps one second of 120 Hz display refreshes and counts those a frame was
/// requested for.
Future<int> _framesInOneSecond(WidgetTester tester) async {
  var frames = 0;
  for (var vsync = 0; vsync < 120; vsync++) {
    await tester.binding.delayed(_vsync);
    if (tester.binding.hasScheduledFrame) frames++;
    await tester.pump();
  }
  return frames;
}

Widget _host({
  required bool playing,
  bool visible = true,
  bool reduced = false,
  bool mornye = false,
  bool lyricsOff = false,
  MaterialMotionTier tier = MaterialMotionTier.flagship,
  Duration position = const Duration(seconds: 3),
}) => ProviderScope(
  overrides: [
    playbackPositionProvider.overrideWithValue(position),
    playbackPlayingProvider.overrideWith((ref) => playing),
    playbackLoadingProvider.overrideWith((ref) => false),
    if (lyricsOff)
      calmAnimationsProvider(MotionArea.lyrics).overrideWithValue(true),
  ],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(reduceMotion: reduced),
      child: MaterialMotionScope(tier: tier, child: child!),
    ),
    home: TickerMode(
      enabled: visible,
      child: const Scaffold(
        body: Center(
          child: LyricGapIndicator(
            start: Duration(seconds: 2),
            end: Duration(seconds: 12),
            color: Colors.white,
          ),
        ),
      ),
    ),
  ),
);

double _dotScale(WidgetTester tester) {
  final dot = find.byKey(const ValueKey('lyric-gap-dot-0'));
  return (tester.getBottomRight(dot) - tester.getTopLeft(dot)).dx /
      tester.getSize(dot).width;
}

void main() {
  tearDown(DecorativePhase.debugResetClock);

  testWidgets('an instrumental gap pulses at no more than 30 Hz', (
    tester,
  ) async {
    await tester.pumpWidget(_host(playing: true));
    await tester.pump();
    expect(DecorativePhase.debugClockRunning, isTrue);

    final start = _dotScale(tester);
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.findAncestorWidgetOfExactType<LyricGapIndicator>() != null) {
        builds++;
      }
    };
    try {
      expect(await _framesInOneSecond(tester), lessThanOrEqualTo(31));
    } finally {
      debugOnRebuildDirtyWidget = previous;
    }
    expect(_dotScale(tester), isNot(start), reason: 'The dots still breathe');
    expect(builds, 0);
  });

  for (final mornye in [false, true]) {
    final style = mornye ? 'Cupertino' : 'Material';
    testWidgets('$style holds the pulse on reduce motion', (tester) async {
      await tester.pumpWidget(
        _host(playing: true, mornye: mornye, reduced: true),
      );
      await tester.pump();
      expect(DecorativePhase.debugClockRunning, isFalse);
      expect(_dotScale(tester), 1);
      final gap = tester.getSemantics(find.byType(LyricGapIndicator));
      expect(gap.getSemanticsData().value, '10%');
    });
  }

  testWidgets('Cupertino holds the pulse when Lyrics is off', (tester) async {
    await tester.pumpWidget(
      _host(playing: true, mornye: true, lyricsOff: true),
    );
    await tester.pump();
    expect(DecorativePhase.debugClockRunning, isFalse);
    expect(_dotScale(tester), 1);
  });

  testWidgets('a low tier advances the gap without pulsing', (tester) async {
    await tester.pumpWidget(_host(playing: true, tier: MaterialMotionTier.low));
    await tester.pump();
    expect(await _framesInOneSecond(tester), 0);
    expect(_dotScale(tester), 1);
    await tester.pumpWidget(
      _host(
        playing: true,
        tier: MaterialMotionTier.low,
        position: const Duration(seconds: 7),
      ),
    );
    await tester.pumpAndSettle();
    final gap = tester.getSemantics(find.byType(LyricGapIndicator));
    expect(gap.getSemanticsData().value, '50%');
    expect(_dotScale(tester), 1);
  });

  testWidgets('a paused or hidden gap holds its pulse', (tester) async {
    await tester.pumpWidget(_host(playing: false));
    await tester.pump();
    expect(DecorativePhase.debugClockRunning, isFalse);
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pumpWidget(_host(playing: true, visible: false));
    await tester.pump();
    expect(DecorativePhase.debugClockRunning, isFalse);
  });
}
