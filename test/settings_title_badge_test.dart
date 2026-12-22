import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/beta_badge.dart';
import 'package:mornye/widgets/settings_group.dart';

const _title = 'New playback engine';

Future<void> _pump(
  WidgetTester tester, {
  required bool mornye,
  required double width,
  required double scale,
}) async {
  tester.view.physicalSize = Size(width * 3, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        builder: (context, child) =>
            AdaptiveUiScaler(userScale: scale, child: child!),
        home: Scaffold(
          body: ListView(
            children: [
              SettingsGroup(
                children: [
                  SettingsSwitchItem(
                    icon: Icons.play_circle_outline,
                    title: _title,
                    subtitle: 'May fix crackle on some phones',
                    titleTrailing: const BetaBadge(),
                    value: false,
                    onChanged: (_) {},
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The words of the title that the paragraph splits over two lines.
List<String> _brokenWords(WidgetTester tester) {
  final paragraph = tester.renderObject<RenderParagraph>(find.text(_title));
  final broken = <String>[];
  for (final match in RegExp(r'\S+').allMatches(_title)) {
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: match.start, extentOffset: match.end),
    );
    if (boxes.map((box) => box.top.round()).toSet().length > 1) {
      broken.add(match[0]!);
    }
  }
  return broken;
}

void main() {
  // Real glyph widths: the test font draws every letter a full em wide.
  setUpAll(() async {
    for (final (family, asset) in [
      ('Google Sans Flex', 'assets/fonts/GoogleSansFlex.ttf'),
      ('Inter', 'assets/fonts/InterVariable.ttf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
  });

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    testWidgets('$style: a narrow row never breaks a word of its title', (
      tester,
    ) async {
      await _pump(tester, mornye: mornye, width: 360, scale: 1.3);
      expect(_brokenWords(tester), isEmpty);
      final title = tester.getRect(find.text(_title));
      final badge = tester.getRect(find.byType(BetaBadge));
      if (badge.top < title.bottom) {
        // Mornye's smaller icon leaves "playback" room beside the badge.
        expect(badge.left, greaterThan(title.right));
      } else {
        expect(badge.left, moreOrLessEquals(title.left));
      }
      // Material's row is too narrow for both, so the badge drops.
      if (!mornye) expect(badge.top, greaterThanOrEqualTo(title.bottom));
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: a switch has its note in the size of other rows', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(411 * 3, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.light)
                : AppTheme.light(),
            home: Scaffold(
              body: SettingsGroup(
                children: [
                  SettingsItem(
                    title: 'Equalizer',
                    subtitle: 'Row note',
                    onTap: () {},
                  ),
                  SettingsSwitchItem(
                    title: _title,
                    subtitle: 'Switch note',
                    value: false,
                    onChanged: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      double? size(String note) =>
          tester.widget<Text>(find.text(note)).style?.fontSize;
      expect(size('Switch note'), size('Row note'));
    });

    testWidgets('$style: a row with room keeps the badge after its title', (
      tester,
    ) async {
      await _pump(tester, mornye: mornye, width: 411, scale: 1);
      expect(_brokenWords(tester), isEmpty);
      final title = tester.getRect(find.text(_title));
      final badge = tester.getRect(find.byType(BetaBadge));
      expect(badge.left, moreOrLessEquals(title.right + 8));
      expect(badge.center.dy, moreOrLessEquals(title.center.dy));
    });
  }
}
