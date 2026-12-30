import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/player_track_crossfade.dart';

double _opacity(WidgetTester tester, Finder finder) {
  var opacity = 1.0;
  tester.element(finder).visitAncestorElements((element) {
    final widget = element.widget;
    if (widget is FadeTransition) opacity *= widget.opacity.value;
    return true;
  });
  return opacity;
}

void main() {
  for (final (style, mornye) in [('Material', false), ('Mornye', true)]) {
    Widget player(
      String title, {
      bool reduce = false,
      bool hidden = false,
      VoidCallback? onTap,
    }) => MaterialApp(
      theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(reduceMotion: reduce),
        child: TickerMode(
          enabled: !hidden,
          child: Center(
            child: SizedBox(
              width: 200,
              child: PlayerTrackCrossfade(
                trackKey: title,
                child: GestureDetector(onTap: onTap, child: Text(title)),
              ),
            ),
          ),
        ),
      ),
    );

    testWidgets('$style going straight back restores the visible title', (
      tester,
    ) async {
      await tester.pumpWidget(player('One'));
      final element = tester.element(find.text('One'));
      await tester.pumpWidget(player('Two'));
      const frame = Duration(microseconds: 8333);
      await tester.pump(frame);
      await tester.pump(frame);
      final seen = _opacity(tester, find.text('One'));
      expect(seen, inExclusiveRange(0, 1));
      expect(_opacity(tester, find.text('Two')), 0);
      await tester.pumpWidget(player('One'));
      expect(find.text('One'), findsOneWidget);
      expect(tester.element(find.text('One')), same(element));
      expect(_opacity(tester, find.text('One')), closeTo(seen, .001));
      await tester.pump(frame);
      expect(_opacity(tester, find.text('One')), greaterThan(seen));
      await tester.pumpAndSettle();
      expect(_opacity(tester, find.text('One')), 1);
      expect(find.text('Two'), findsNothing);
    });

    testWidgets('$style a burst of skips replaces only the waiting title', (
      tester,
    ) async {
      await tester.pumpWidget(player('One'));
      for (var i = 2; i < 8; i++) {
        await tester.pumpWidget(player('Song $i'));
        await tester.pump(const Duration(microseconds: 8333));
        final titles = find.descendant(
          of: find.byType(PlayerTrackCrossfade),
          matching: find.byType(Text),
        );
        expect(titles.evaluate().length, lessThanOrEqualTo(2));
      }
      await tester.pumpAndSettle();
      expect(_opacity(tester, find.text('Song 7')), 1);
    });

    testWidgets('$style skipping mid-arrival keeps the ordinary fade gap', (
      tester,
    ) async {
      const frame = Duration(microseconds: 8333);
      Future<int> dimFrames(int changes) async {
        await tester.pumpWidget(player('One'));
        await tester.pumpAndSettle();
        var dim = 0;
        var longest = 0;
        final titles = find.descendant(
          of: find.byType(PlayerTrackCrossfade),
          matching: find.byType(Text),
        );
        for (var i = 0; i < 90; i++) {
          if (i % 4 == 0 && i ~/ 4 < changes) {
            await tester.pumpWidget(player('Track $i'));
          }
          await tester.pump(frame);
          final lit = titles.evaluate().indexed.any(
            (entry) => _opacity(tester, titles.at(entry.$1)) >= .05,
          );
          dim = lit ? 0 : dim + 1;
          if (dim > longest) longest = dim;
        }
        await tester.pumpAndSettle();
        return longest;
      }

      final ordinary = await dimFrames(1);
      expect(await dimFrames(8), lessThanOrEqualTo(ordinary + 1));
    });

    testWidgets('$style a hidden track action cannot take a title tap', (
      tester,
    ) async {
      final pressed = <int>[];
      await tester.pumpWidget(player('One', onTap: () => pressed.add(1)));
      final at = tester.getCenter(find.text('One'));
      final down = await tester.startGesture(at);
      await tester.pumpWidget(player('Two', onTap: () => pressed.add(2)));
      await tester.pump(const Duration(microseconds: 8333));
      await down.up();
      await tester.tapAt(at);
      expect(pressed, isEmpty);
      await tester.pumpAndSettle();
      await tester.tapAt(at);
      expect(pressed, [2]);
    });

    for (final stop in ['Reduce Motion', 'a hidden player']) {
      testWidgets('$style $stop retires a fading title in the same frame', (
        tester,
      ) async {
        await tester.pumpWidget(player('One'));
        await tester.pumpWidget(player('Two'));
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.text('One'), findsOneWidget);
        await tester.pumpWidget(
          player(
            'Two',
            reduce: stop == 'Reduce Motion',
            hidden: stop == 'a hidden player',
          ),
        );
        expect(find.text('One'), findsNothing);
        expect(_opacity(tester, find.text('Two')), 1);
        await tester.pumpWidget(player('Two'));
        expect(_opacity(tester, find.text('Two')), 1);
      });
    }

    for (final reducedMotion in [false, true]) {
      testWidgets('$style titles fade through without overlapping '
          '(reduced motion: $reducedMotion)', (tester) async {
        Widget app(String title) => MaterialApp(
          theme: mornye
              ? MornyeTheme.build(Brightness.light)
              : AppTheme.light(),
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reducedMotion),
            child: Center(
              child: SizedBox(
                width: 200,
                child: PlayerTrackCrossfade(
                  trackKey: title,
                  child: Text(title),
                ),
              ),
            ),
          ),
        );
        await tester.pumpWidget(app('First'));
        final size = tester.getSize(find.text('First'));
        await tester.pumpWidget(app('Second'));
        if (reducedMotion) {
          expect(find.text('First'), findsNothing);
          expect(find.text('Second'), findsOneWidget);
          return;
        }
        var sawBoth = false;
        for (var frame = 0; frame < 20; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          final first = find.text('First');
          if (first.evaluate().isEmpty) break;
          sawBoth = true;
          // The lines keep their place and size while they change.
          expect(tester.getSize(first), size);
          final visible = [
            _opacity(tester, first),
            _opacity(tester, find.text('Second')),
          ].where((opacity) => opacity > 0.01);
          expect(visible.length, lessThanOrEqualTo(1), reason: '$frame');
        }
        expect(sawBoth, isTrue);
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('First'), findsNothing);
        expect(_opacity(tester, find.text('Second')), 1);
        expect(
          tester.getTopLeft(find.text('Second')).dx,
          tester.getTopLeft(find.byType(PlayerTrackCrossfade)).dx,
        );
      });
    }
  }

  testWidgets('titles that change while hidden swap as they show', (
    tester,
  ) async {
    Widget app(String title, {bool hidden = false}) => MaterialApp(
      theme: AppTheme.light(),
      home: TickerMode(
        enabled: !hidden,
        child: Center(
          child: SizedBox(
            width: 200,
            child: PlayerTrackCrossfade(trackKey: title, child: Text(title)),
          ),
        ),
      ),
    );
    await tester.pumpWidget(app('First'));
    await tester.pumpWidget(app('First', hidden: true));
    // Shown again with the next title in the same frame, as a bar under a
    // closing player is.
    await tester.pumpWidget(app('Second'));
    expect(find.text('First'), findsNothing);
    expect(_opacity(tester, find.text('Second')), 1);

    // A change on screen still fades through.
    await tester.pumpWidget(app('Third'));
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.text('Second'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Second'), findsNothing);
    expect(_opacity(tester, find.text('Third')), 1);
  });
}
