import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/motion/place_glide.dart';

class _Line extends StatefulWidget {
  const _Line(this.media, this.seconds);

  final String media;
  final int seconds;

  @override
  State<_Line> createState() => _LineState();
}

class _LineState extends State<_Line> with SingleTickerProviderStateMixin {
  late final place = PlaceGlide(this);

  @override
  void dispose() {
    place.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    place.follow(
      context,
      media: widget.media,
      position: Duration(seconds: widget.seconds),
      duration: const Duration(seconds: 200),
    );
    return const SizedBox();
  }
}

void main() {
  // One theme, as a new one would animate on every pump.
  final theme = AppTheme.dark();

  Future<PlaceGlide> pump(
    WidgetTester tester,
    String media,
    int seconds, {
    bool disableAnimations = false,
    bool reduceMotion = false,
    bool shown = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: disableAnimations,
              reduceMotion: reduceMotion,
            ),
            child: TickerMode(enabled: shown, child: _Line(media, seconds)),
          ),
        ),
      ),
    );
    return tester.state<_LineState>(find.byType(_Line)).place;
  }

  Future<void> play(WidgetTester tester, String media, int from) async {
    for (var second = from; second < from + 3; second++) {
      await pump(tester, media, second);
      await tester.pump(const Duration(seconds: 1));
    }
  }

  testWidgets('playback is followed without a glide', (tester) async {
    await play(tester, 'a', 100);
    final place = await pump(tester, 'a', 103);
    expect(place.value, 103 / 200);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a restart glides back to the start', (tester) async {
    await play(tester, 'a', 100);
    final place = await pump(tester, 'a', 0);
    expect(place.value, closeTo(102 / 200, 0.02));
    var last = place.value;
    await tester.pump(const Duration(milliseconds: 80));
    expect(place.value, inExclusiveRange(0, last));
    last = place.value;
    await tester.pumpAndSettle();
    expect(place.value, 0);
  });

  testWidgets('the next song glides from where the last one was', (
    tester,
  ) async {
    await play(tester, 'a', 100);
    final place = await pump(tester, 'b', 0);
    expect(place.value, greaterThan(0.4));
    await tester.pumpAndSettle();
    expect(place.value, 0);
  });

  testWidgets('a seek by the finger is already there', (tester) async {
    await play(tester, 'a', 100);
    final place = await pump(tester, 'a', 103);
    place.held = true;
    await tester.pump(const Duration(milliseconds: 300));
    place.held = false;
    await pump(tester, 'a', 20);
    expect(place.value, 0.1);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  for (final (reason, shown, disabled, reduced) in [
    ('hidden', false, false, false),
    ('animations disabled', true, true, false),
    ('motion reduced', true, false, true),
  ]) {
    testWidgets('an active glide settles immediately when $reason', (
      tester,
    ) async {
      await pump(tester, 'a', 100);
      final place = await pump(tester, 'a', 0);
      await tester.pump(const Duration(milliseconds: 32));
      expect(place.value, inExclusiveRange(0, .5));
      // The audio position has not changed since the restart.
      final line = await pump(
        tester,
        'a',
        0,
        shown: shown,
        disableAnimations: disabled,
        reduceMotion: reduced,
      );
      expect(line, same(place));
      expect(place.value, 0);
      await pump(tester, 'a', 0);
      expect(place.value, 0);
      expect(tester.binding.transientCallbackCount, 0);
    });
  }

  testWidgets('reduced motion and a hidden player go there at once', (
    tester,
  ) async {
    await play(tester, 'a', 100);
    var place = await pump(tester, 'a', 0, disableAnimations: true);
    expect(place.value, 0);
    await play(tester, 'a', 100);
    place = await pump(tester, 'a', 0, shown: false);
    expect(place.value, 0);
  });
}
