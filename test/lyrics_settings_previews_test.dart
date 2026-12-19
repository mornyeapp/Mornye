import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_lyrics.dart';

import 'support/preview_ink.dart';

/// Every Lyrics drawing in every state it settles in.
Map<String, Widget> _drawings() => {
  for (final scale in [0.8, 1.0, 1.4])
    'text size $scale': LyricsViewPreview(scale: scale),
  for (final (romanize, mainLine) in [
    (false, false),
    (true, false),
    (true, true),
  ])
    'romanize $romanize, main line $mainLine': RomanizationPreview(
      romanize: romanize,
      mainLine: mainLine,
    ),
  for (final offset in [-2000, 0, 2000])
    'timing $offset ms': LyricsTimingPreview(
      offsetMs: offset,
      maxOffsetMs: 2000,
    ),
  for (final (line, translation) in [
    (false, false),
    (true, false),
    (true, true),
  ])
    'player line $line, translation $translation': PlayerLyricLinePreview(
      line: line,
      translation: translation,
    ),
  for (final preference in LockScreenLyricsPreference.values)
    for (final (on, keepTitle) in [(false, false), (true, false), (true, true)])
      // Android has the notification row, iOS does not (null).
      for (final notification in [false, true, null])
        for (final widget in [false, true])
          'lock screen $on ${preference.name}, keep title $keepTitle, '
                  'notification $notification, widget $widget':
              LockScreenLyricsPreview(
                on: on,
                preference: preference,
                keepTitle: keepTitle,
                notification: notification,
                widget: widget,
              ),
  for (final (embedded, separate) in [
    (false, false),
    (true, false),
    (false, true),
    (true, true),
  ])
    'files embedded $embedded, separate $separate': LyricsFilesPreview(
      embedded: embedded,
      separate: separate,
    ),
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
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey('$name $width'),
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SettingsGroup(connected: true, children: [drawing]),
            ),
          ),
        );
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
    Future<double> height(Widget drawing) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SettingsGroup(connected: true, children: [drawing]),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 60));
      return tester
          .getSize(
            find.descendant(
              of: find.byType(SettingsPreviewRow),
              matching: find.byType(RepaintBoundary),
            ),
          )
          .height;
    }

    final one = await height(
      const LyricsFilesPreview(embedded: true, separate: false),
    );
    final moving = await height(
      const LyricsFilesPreview(embedded: true, separate: true),
    );
    await tester.pumpAndSettle();
    final two = tester
        .getSize(
          find.descendant(
            of: find.byType(SettingsPreviewRow),
            matching: find.byType(RepaintBoundary),
          ),
        )
        .height;
    // The second file grows in: the box is between one row and two on the
    // way, not two rows tall from the first frame.
    expect(moving, greaterThan(one));
    expect(moving, lessThan(two));
  });
}
