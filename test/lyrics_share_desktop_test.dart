import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/screens/lyrics_share_screen.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart'
    show DesktopSegmentedControl;
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(
  WidgetTester tester, {
  required bool mornye,
  Set<int> selection = const {},
  bool canShare = true,
  int lines = 30,
  Size size = const Size(1200, 800),
}) async {
  SharedPreferences.setMockInitialValues({});
  debugDesktopPlatformOverride = true;
  debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    debugDesktopPlatformOverride = null;
    tester.view.reset();
  });
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: LyricsShareScreen(
          mediaItem: const MediaItem(id: 'track', title: 'Track'),
          lines: [
            for (var i = 0; i < lines; i++)
              (text: 'Line $i', background: false),
          ],
          initialSelection: selection,
          canShare: canShare,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

DesktopPushButton _button(WidgetTester tester, String label) =>
    tester.widget<DesktopPushButton>(
      find.ancestor(
        of: find.text(label),
        matching: find.byType(DesktopPushButton),
      ),
    );

void main() {
  testWidgets('a Mornye computer sets the card beside the lines and style', (
    tester,
  ) async {
    await _pump(tester, mornye: true, selection: const {1});
    debugDefaultTargetPlatformOverride = null;

    // No phone chrome: no app bar, no pane switch, no large buttons.
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(ExpressiveButton), findsNothing);
    expect(find.byType(SettingsSegmentedChoice<bool>), findsNothing);

    // Lines and style show together, to the right of the card.
    final card = tester.getRect(find.byType(LyricsShareCard));
    final list = tester.getRect(find.byType(ListView));
    expect(list.left, greaterThan(card.right));
    expect(list.width, 340);
    expect(find.text('Style'), findsOneWidget);
    expect(find.byType(DesktopSegmentedControl<LyricsCardShape>), findsOne);
    expect(find.byType(DesktopSegmentedControl<LyricsCardTextSize>), findsOne);
    expect(find.byType(DesktopSegmentedControl<LyricsCardAlign>), findsOne);
    expect(find.text('1/$lyricsShareMaxLines'), findsOneWidget);

    // Rows are short checkbox rows; the panel ends in two capsules.
    expect(find.byType(DesktopCheckRow), findsWidgets);
    final first = tester.getRect(find.byType(DesktopCheckRow).at(0));
    final second = tester.getRect(find.byType(DesktopCheckRow).at(1));
    expect(second.top - first.top, 31);
    expect(_button(tester, 'Save').accent, isFalse);
    expect(_button(tester, 'Share').accent, isTrue);
    expect(_button(tester, 'Share').onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lines toggle, the limit holds and the style applies', (
    tester,
  ) async {
    await _pump(tester, mornye: true, lines: 8);
    debugDefaultTargetPlatformOverride = null;

    expect(_button(tester, 'Share').onPressed, isNull);
    expect(_button(tester, 'Save').onPressed, isNull);
    Finder choice(int index) => find.descendant(
      of: find.byType(ListView),
      matching: find.text('Line $index'),
    );
    for (var i = 0; i < lyricsShareMaxLines; i++) {
      await tester.tap(choice(i));
    }
    await tester.pumpAndSettle();
    expect(_button(tester, 'Share').onPressed, isNotNull);
    expect(
      find.text('$lyricsShareMaxLines/$lyricsShareMaxLines'),
      findsOneWidget,
    );
    await tester.tap(choice(lyricsShareMaxLines));
    await tester.pump();
    expect(find.text('You can share up to 5 lines'), findsOneWidget);

    await tester.tap(find.text('Square'));
    await tester.pumpAndSettle();
    final card = tester.widget<LyricsShareCard>(find.byType(LyricsShareCard));
    expect(card.shape, LyricsCardShape.square);
    await tester.tap(find.bySemanticsLabel('Light'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<LyricsShareCard>(find.byType(LyricsShareCard)).background,
      LyricsCardBackground.light,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Save is the main action where an image cannot be shared', (
    tester,
  ) async {
    await _pump(tester, mornye: true, selection: const {0}, canShare: false);
    debugDefaultTargetPlatformOverride = null;

    expect(find.text('Share'), findsNothing);
    expect(_button(tester, 'Save').accent, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a narrow window keeps the card and the column apart', (
    tester,
  ) async {
    await _pump(
      tester,
      mornye: true,
      selection: const {0},
      size: const Size(820, 620),
    );
    debugDefaultTargetPlatformOverride = null;

    final card = tester.getRect(find.byType(LyricsShareCard));
    expect(card.width, greaterThan(0));
    expect(tester.getRect(find.byType(ListView)).height, greaterThan(100));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Material on a computer keeps the stacked page', (tester) async {
    await _pump(tester, mornye: false, selection: const {0});
    debugDefaultTargetPlatformOverride = null;

    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byType(ExpressiveButton), findsNWidgets(2));
    expect(find.byType(DesktopPushButton), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
