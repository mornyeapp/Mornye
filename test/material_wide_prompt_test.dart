import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/update_checker.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart' show AppDialogSize;
import 'package:mornye/widgets/error_card.dart' show StateBadge;
import 'package:mornye/widgets/desktop/desktop_alert_panel.dart';
import 'package:mornye/widgets/desktop/link_text_input_dialog.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/update_dialog.dart';

/// A page whose Open button runs [open].
Widget _opener(void Function(BuildContext) open, {ThemeData? theme}) =>
    ProviderScope(
      child: MaterialApp(
        theme: theme ?? AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              child: const Text('Open'),
              onPressed: () => open(context),
            ),
          ),
        ),
      ),
    );

/// A window of [size] on a computer, or a touch screen when [desktop] is
/// false.
void _window(WidgetTester tester, Size size, {bool desktop = true}) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  debugDesktopPlatformOverride = desktop;
  addTearDown(() {
    tester.view.reset();
    debugDesktopPlatformOverride = null;
  });
}

ExpressiveButton _button(WidgetTester tester, String label) =>
    tester.widget<ExpressiveButton>(
      find.ancestor(
        of: find.text(label),
        matching: find.byType(ExpressiveButton),
      ),
    );

/// Opens a confirm prompt and returns what it answered, once it closes.
Future<List<bool>> _confirm(
  WidgetTester tester, {
  bool destructive = false,
  bool errorConfirm = false,
  ButtonStyle? confirmStyle,
  bool filled = true,
  ThemeData? theme,
}) async {
  final answers = <bool>[];
  await tester.pumpWidget(
    _opener(
      theme: theme,
      (context) async => answers.add(
        await showAppConfirmDialog(
          context,
          title: 'Delete Playlist',
          message: 'Songs on this device are not deleted.',
          confirmLabel: 'Delete',
          destructive: destructive,
          errorConfirm: errorConfirm,
          confirmStyle: confirmStyle,
          filled: filled,
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  return answers;
}

void main() {
  group('a computer prompt', () {
    testWidgets('takes the prompt title, a quiet Cancel and one filled '
        'confirm at the end', (tester) async {
      _window(tester, const Size(1280, 800));
      await _confirm(tester);

      final title = DefaultTextStyle.of(
        tester.element(find.text('Delete Playlist')),
      ).style;
      final prompt = promptTitleStyle(
        tester.element(find.text('Delete Playlist')),
      )!;
      expect(title.fontWeight, prompt.fontWeight);
      expect(title.fontSize, prompt.fontSize);

      final cancel = _button(tester, 'Cancel');
      final delete = _button(tester, 'Delete');
      expect(cancel.text, isTrue);
      expect(delete.text || delete.tonal || delete.outlined, isFalse);
      // Side by side at the end, the confirm last.
      final cancelRect = tester.getRect(find.text('Cancel'));
      final deleteRect = tester.getRect(find.text('Delete'));
      expect(deleteRect.left, greaterThan(cancelRect.right));
      expect(deleteRect.center.dy, closeTo(cancelRect.center.dy, 1));
      expect(
        tester.getSize(find.byType(AlertDialog)).width,
        greaterThanOrEqualTo(AppDialogSize.compact.width),
      );
      expect(tester.takeException(), isNull);
    });

    for (final (name, errorConfirm, red) in [
      ('a destructive confirm', true, false),
      ('a red confirm style', false, true),
    ]) {
      testWidgets('draws $name as an error label on the danger tint', (
        tester,
      ) async {
        _window(tester, const Size(1280, 800));
        final theme = AppTheme.dark();
        await _confirm(
          tester,
          theme: theme,
          errorConfirm: errorConfirm,
          confirmStyle: red
              ? FilledButton.styleFrom(backgroundColor: theme.colorScheme.error)
              : null,
        );

        final style = _button(tester, 'Delete').style!;
        expect(
          style.backgroundColor!.resolve(const {}),
          promptDangerFill(theme.colorScheme),
        );
        expect(
          style.foregroundColor!.resolve(const {}),
          theme.colorScheme.error,
        );
        expect(_button(tester, 'Cancel').text, isTrue);
      });
    }

    testWidgets('fills the confirming one of two bare labels', (tester) async {
      _window(tester, const Size(1280, 800));
      await _confirm(tester, filled: false);

      expect(_button(tester, 'Delete').tonal, isTrue);
      expect(_button(tester, 'Cancel').text, isTrue);
    });

    testWidgets('Enter confirms a prompt that destroys nothing', (
      tester,
    ) async {
      _window(tester, const Size(1280, 800));
      final answers = await _confirm(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(answers, [true]);
    });

    testWidgets('Enter leaves a destructive prompt until its confirm has '
        'focus', (tester) async {
      _window(tester, const Size(1280, 800));
      final answers = await _confirm(tester, destructive: true);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(answers, isEmpty);
      expect(find.text('Delete Playlist'), findsOneWidget);

      // Tab reaches Cancel, then Delete; Enter on Delete confirms.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(answers, [true]);
    });

    testWidgets('Escape cancels', (tester) async {
      _window(tester, const Size(1280, 800));
      final answers = await _confirm(tester, destructive: true);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(answers, [false]);
    });

    testWidgets('a text prompt saves on Enter and cancels on Escape', (
      tester,
    ) async {
      _window(tester, const Size(1280, 800));
      final answers = <String?>[];
      Future<void> open() async {
        await tester.pumpWidget(
          _opener(
            (context) async => answers.add(
              await showLinkTextInputDialog(
                context,
                title: 'Rename Playlist',
                label: 'Name',
                confirmLabel: 'Save',
                initialValue: 'Evening Mix',
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
      }

      await open();
      expect(_button(tester, 'Save').text, isFalse);
      expect(_button(tester, 'Cancel').text, isTrue);
      // The field keeps its focus and its own Enter, which submits it.
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorStateOfType<EditableTextState>(),
        isNotNull,
      );
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.enter), isFalse);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(answers, ['Evening Mix']);

      // A tap beside it keeps the typed text; Escape still cancels, once
      // the field has let go of it.
      await open();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(answers, ['Evening Mix', null]);
    });
  });

  for (final desktop in [true, false]) {
    testWidgets('a ${desktop ? 'computer' : 'tablet'} prompt opens on the '
        '${desktop ? 'fast' : 'default'} spatial spring', (tester) async {
      _window(tester, const Size(1280, 800), desktop: desktop);
      await _confirm(tester);

      final context = tester.element(find.text('Delete Playlist'));
      const still = AppMotionSpec(Duration.zero, Curves.linear);
      final spring = desktop
          ? AppMotion.spatialFast(context, still)
          : AppMotion.spatial(context, still);
      expect(ModalRoute.of(context)!.transitionDuration, spring.duration);
    });
  }

  testWidgets('a tablet prompt starts at the compact width', (tester) async {
    _window(tester, const Size(1280, 800), desktop: false);
    await _confirm(tester, destructive: true);

    expect(
      tester.getSize(find.byType(AlertDialog)).width,
      greaterThanOrEqualTo(AppDialogSize.compact.width),
    );
    expect(_button(tester, 'Cancel').text, isTrue);
    expect(find.byType(AppDialogActionStack), findsNothing);
  });

  testWidgets('a phone keeps its stacked prompt', (tester) async {
    _window(tester, const Size(393, 851), desktop: false);
    await _confirm(tester, destructive: true);

    expect(find.byType(AppDialogActionStack), findsOneWidget);
    expect(
      tester.getSize(find.byType(ExpressiveButton).first).width,
      tester.getSize(find.byType(ExpressiveButton).last).width,
    );
  });

  testWidgets('TV keeps its plain dialog', (tester) async {
    _window(tester, const Size(960, 540), desktop: false);
    debugAndroidTvOverride = true;
    addTearDown(() => debugAndroidTvOverride = null);
    final theme = AppTheme.dark();
    await _confirm(tester, theme: theme, destructive: true);

    // The destructive confirm keeps its red fill there.
    expect(
      _button(tester, 'Delete').style!.backgroundColor!.resolve(const {}),
      theme.colorScheme.error,
    );
    expect(find.byType(AppDialogActionStack), findsNothing);
  });

  testWidgets('Mornye on a computer keeps its alert panel', (tester) async {
    _window(tester, const Size(1280, 800));
    await _confirm(tester, theme: MornyeTheme.build(Brightness.dark));

    expect(find.byType(DesktopAlertPanel), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(isDesktopPlatform, isTrue);
  });

  group('a wide update prompt', () {
    // The test font is much wider, and puts the actions on three lines.
    setUpAll(
      () => (FontLoader(
        AppTheme.bundledFontFamily,
      )..addFont(rootBundle.load('assets/fonts/GoogleSansFlex.ttf'))).load(),
    );

    Future<void> update(
      WidgetTester tester, {
      String changelog = '## Improved\n- Better playback',
      bool forced = false,
      ThemeData? theme,
    }) async {
      await tester.pumpWidget(
        _opener(
          theme: theme,
          (context) => showUpdateDialog(
            context,
            updateInfo: UpdateInfo(
              version: '9.0.0',
              changelog: changelog,
              downloadUrl: 'https://example.com/release',
            ),
            onDisableUpdates: () {},
            forced: forced,
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    for (final desktop in [true, false]) {
      testWidgets('on a ${desktop ? 'computer' : 'tablet'} takes the phone '
          'prompt\'s badge, version step and headed notes', (tester) async {
        _window(tester, const Size(1280, 800), desktop: desktop);
        await update(tester);

        expect(find.byType(StateBadge), findsOneWidget);
        final title = DefaultTextStyle.of(
          tester.element(find.text('Update Available')),
        ).style;
        expect(
          title.fontWeight,
          promptTitleStyle(
            tester.element(find.text('Update Available')),
          )!.fontWeight,
        );
        // One pill from the current version to the new, no labelled chips.
        expect(find.text('v9.0.0'), findsOneWidget);
        expect(find.text('Current'), findsNothing);
        // The notes keep their heading and list instead of one text block.
        expect(find.text('Improved'), findsOneWidget);
        expect(find.text('Better playback'), findsOneWidget);
      });
    }

    testWidgets('puts its actions at the end with the install filled', (
      tester,
    ) async {
      _window(tester, const Size(1280, 800));
      await update(tester);

      final dontRemind = _button(tester, "Don't remind");
      final later = _button(tester, 'Later');
      final view = _button(tester, 'View Release');
      expect(dontRemind.text && later.text, isTrue);
      expect(view.text || view.tonal || view.outlined, isFalse);
      final row = [
        "Don't remind",
        'Later',
        'View Release',
      ].map((label) => tester.getCenter(find.text(label))).toList();
      expect(row.map((point) => point.dy).toSet(), hasLength(1));
      expect(row[0].dx < row[1].dx && row[1].dx < row[2].dx, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Update Available'), findsNothing);
    });

    testWidgets('a required one offers the install alone and stays on '
        'Escape', (tester) async {
      _window(tester, const Size(1280, 800));
      await update(tester, forced: true);

      expect(find.text('Later'), findsNothing);
      expect(find.text("Don't remind"), findsNothing);
      expect(
        tester.widget<StateBadge>(find.byType(StateBadge)).failure,
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Update required'), findsOneWidget);
    });

    testWidgets('long notes scroll inside a window shrunk by Interface size', (
      tester,
    ) async {
      // 1000 x 700 at an Interface size of 1.3.
      _window(tester, const Size(770, 540));
      await update(
        tester,
        changelog: [
          '## Added',
          for (var i = 0; i < 40; i++) '- Change number $i',
        ].join('\n'),
      );

      expect(tester.takeException(), isNull);
      final card = tester.getRect(
        find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(card.top, greaterThanOrEqualTo(0));
      expect(card.bottom, lessThanOrEqualTo(540));
      expect(
        card.contains(tester.getCenter(find.text('View Release'))),
        isTrue,
      );
    });

    testWidgets('TV keeps its version chips', (tester) async {
      _window(tester, const Size(960, 540), desktop: false);
      debugAndroidTvOverride = true;
      addTearDown(() => debugAndroidTvOverride = null);
      await update(tester);

      expect(find.text('Current'), findsOneWidget);
      expect(find.byType(StateBadge), findsNothing);
    });
  });
}
