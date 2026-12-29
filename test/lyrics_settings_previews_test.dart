import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_lyrics.dart';

import 'support/preview_ink.dart';

/// The translation drawing in every state it settles in.
Map<String, Widget> _drawings() => {
  for (final translated in [false, true])
    for (final romanized in [false, true])
      for (final synced in [false, true])
        'translation $translated, romanized $romanized, synced $synced':
            LyricsTranslationPreview(
              translated: translated,
              romanized: romanized,
              synced: synced,
            ),
};

Widget _page(Widget drawing, {Key? key}) => MaterialApp(
  key: key,
  theme: AppTheme.light(),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: SettingsGroup(connected: true, children: [drawing])),
);

void main() {
  setUpAll(() async {
    for (final (family, asset) in [
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      ('Google Sans Flex', 'assets/fonts/GoogleSansFlex.ttf'),
      ('Inter', 'assets/fonts/InterVariable.ttf'),
      (
        'packages/mornye_symbols/MornyeSymbolsRounded',
        'packages/mornye_symbols/fonts/MornyeSymbolsRounded.ttf',
      ),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
  });

  testWidgets('every drawing sits in the middle of its box and fills it', (
    tester,
  ) async {
    for (final width in [360.0, 412.0]) {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final MapEntry(key: name, value: drawing) in _drawings().entries) {
        await tester.pumpWidget(_page(drawing, key: ValueKey('$name $width')));
        await tester.pumpAndSettle();
        final ink = await previewInk(tester, find.byType(SettingsPreviewRow));
        expectPreviewFits(ink, reason: '$name at ${width.round()} dp');
      }
    }
  });

  testWidgets('a box follows its drawing as a line arrives', (tester) async {
    tester.view.physicalSize = const Size(412, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    double height() => tester
        .getSize(
          find.descendant(
            of: find.byType(SettingsPreviewRow),
            matching: find.byType(RepaintBoundary),
          ),
        )
        .height;
    Future<void> show({required bool romanized}) => tester.pumpWidget(
      _page(
        LyricsTranslationPreview(
          translated: true,
          romanized: romanized,
          synced: false,
        ),
      ),
    );

    await show(romanized: false);
    await tester.pumpAndSettle();
    final without = height();
    await show(romanized: true);
    await tester.pump(const Duration(milliseconds: 60));
    final moving = height();
    await tester.pumpAndSettle();
    // The romanization grows in: on the way the box is between the two
    // heights, not full from the first frame.
    expect(moving, greaterThan(without));
    expect(moving, lessThan(height()));
  });
}
