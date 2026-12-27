import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoColors;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/artist_screen.dart'
    show DiscographyFetchingDialog;
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/batch_progress_dialog.dart';
import 'package:mornye/widgets/desktop/desktop_alert_panel.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/picture_sheet/picture_sheet.dart';

import 'support/reduced_motion.dart';

late BuildContext _page;

Future<void> _pump(
  WidgetTester tester, {
  bool mornye = true,
  Widget body = const SizedBox.expand(),
}) async {
  tester.view.physicalSize = const Size(1200, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            _page = context;
            return Scaffold(body: body);
          },
        ),
      ),
    ),
  );
}

Future<String?> Function() _open(
  WidgetTester tester, {
  Widget? content,
  List<Widget> Function(BuildContext context)? actions,
  bool title = true,
}) {
  String? result;
  var closed = false;
  showAppDialog<String>(
    context: _page,
    builder: (context) => AppAlertDialog(
      title: title ? const Text('Remove example') : null,
      content: content ?? const Text('Remove this example item?'),
      actions:
          actions?.call(context) ??
          [
            AppDialogAction(
              onPressed: () => Navigator.pop(context, 'cancel'),
              child: const Text('Cancel'),
            ),
            AppDialogAction(
              filled: true,
              onPressed: () => Navigator.pop(context, 'confirm'),
              child: const Text('Confirm'),
            ),
          ],
    ),
  ).then((value) {
    result = value;
    closed = true;
  });
  return () async {
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    return result;
  };
}

Finder _push(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byType(DesktopPushButton),
);

void main() {
  setUp(() => debugDesktopPlatformOverride = true);
  tearDown(() => debugDesktopPlatformOverride = null);

  testWidgets('a Mornye computer draws the alert as a 440 pt panel', (
    tester,
  ) async {
    await _pump(tester);
    final closed = _open(tester);
    await tester.pumpAndSettle();

    expect(find.byType(DesktopAlertPanel), findsOneWidget);
    expect(
      tester.getSize(find.byType(MornyeGlassPanel)).width,
      desktopAlertPanelWidth,
    );
    // The app's mark stands in for a missing icon beside a title.
    expect(find.byType(DesktopAlertAppMark), findsOneWidget);
    final title = DefaultTextStyle.of(
      tester.element(find.text('Remove example')),
    ).style;
    expect(title.fontSize, 13);
    expect(title.fontWeight, FontWeight.w700);
    final message = DefaultTextStyle.of(
      tester.element(find.text('Remove this example item?')),
    ).style;
    expect(message.fontSize, 11);
    expect(
      message.color,
      Theme.of(
        tester.element(find.text('Remove example')),
      ).colorScheme.onSurfaceVariant,
    );

    final cancel = _push('Cancel');
    final confirm = _push('Confirm');
    expect(tester.widget<DesktopPushButton>(cancel).accent, isFalse);
    expect(tester.widget<DesktopPushButton>(confirm).accent, isTrue);
    // The order stays as passed, along the bottom right.
    expect(
      tester.getRect(cancel).right,
      lessThan(tester.getRect(confirm).left),
    );
    expect(
      tester.getRect(confirm).right,
      lessThan(tester.getRect(find.byType(MornyeGlassPanel)).right),
    );
    expect(
      tester
          .getSize(
            find.descendant(
              of: confirm,
              matching: find.byType(CupertinoButton),
            ),
          )
          .height,
      DesktopPushButton.height,
    );

    await tester.tap(find.text('Confirm'));
    expect(await closed(), 'confirm');
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('actions keep their results and the barrier still dismisses', (
    tester,
  ) async {
    await _pump(tester);
    var closed = _open(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    expect(await closed(), 'cancel');

    closed = _open(tester);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    expect(await closed(), isNull);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a destructive action is red text and never the accent', (
    tester,
  ) async {
    await _pump(tester);
    _open(
      tester,
      actions: (context) => [
        AppDialogAction(
          isDefault: true,
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        AppDialogAction(
          filled: true,
          isDestructive: true,
          onPressed: () => Navigator.pop(context),
          child: const Text('Delete'),
        ),
      ],
    );
    await tester.pumpAndSettle();
    final delete = tester.widget<DesktopPushButton>(_push('Delete'));
    expect(delete.accent, isFalse);
    expect(delete.destructive, isTrue);
    expect(
      DefaultTextStyle.of(tester.element(find.text('Delete'))).style.color,
      CupertinoColors.systemRed.darkColor,
    );
    // A default Cancel stays a plain push button.
    expect(tester.widget<DesktopPushButton>(_push('Cancel')).accent, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('other button widgets become push buttons too', (tester) async {
    await _pump(tester);
    var opened = 0;
    _open(
      tester,
      actions: (context) => [
        ExpressiveButton(
          text: true,
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        ExpressiveButton(
          icon: const Icon(Icons.open_in_browser),
          onPressed: () => opened++,
          child: const Text('Open page'),
        ),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.byType(ExpressiveButton), findsNothing);
    expect(tester.widget<DesktopPushButton>(_push('Close')).accent, isFalse);
    expect(tester.widget<DesktopPushButton>(_push('Open page')).accent, isTrue);
    await tester.tap(find.text('Open page'));
    expect(opened, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a text field in the content still takes input', (tester) async {
    await _pump(tester);
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    _open(tester, content: TextField(controller: controller));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Example');
    expect(controller.text, 'Example');
    // The field reads at the panel's 13 pt instead of the phone body size.
    expect(
      Theme.of(
        tester.element(find.byType(TextField)),
      ).textTheme.bodyLarge?.fontSize,
      13,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('content with no title has no icon and reads at 13 pt', (
    tester,
  ) async {
    await _pump(tester);
    _open(
      tester,
      title: false,
      content: const Text('Working'),
      actions: (_) => const [],
    );
    await tester.pumpAndSettle();
    expect(find.byType(DesktopAlertAppMark), findsNothing);
    expect(
      DefaultTextStyle.of(tester.element(find.text('Working'))).style.fontSize,
      13,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('Escape closes the panel as it closes the phone dialog', (
    tester,
  ) async {
    final outcomes = <bool>[];
    for (final desktop in [false, true]) {
      debugDesktopPlatformOverride = desktop;
      await _pump(tester);
      _open(tester);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      outcomes.add(find.byType(AppAlertDialog).evaluate().isEmpty);
      if (!outcomes.last) {
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      }
    }
    expect(outcomes.first, outcomes.last);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  for (final mornye in [false, true]) {
    testWidgets('batch progress can be minimized and reopened ($mornye)', (
      tester,
    ) async {
      reduceMotion(tester);
      await _pump(tester, mornye: mornye, body: const MinimizedBatchList());
      final shown = find.byType(mornye ? BatchProgressDialog : PictureSheet);
      final advance = Completer<void>();
      final release = Completer<void>();
      final done = BatchProgressDialog.run(
        context: _page,
        title: 'Converting',
        total: 2,
        canMinimize: true,
        action: (work) async {
          work.update(current: 1, detail: 'First');
          await advance.future;
          work.update(current: 2, detail: 'Second');
          await release.future;
          return work.cancelled;
        },
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.tap(find.text('Run in Background'));
      advance.complete();
      await tester.pumpAndSettle();
      expect(shown, findsNothing);
      // The Library row: its count and current item share one line.
      expect(find.text('2 / 2 · Second'), findsOneWidget);
      await tester.tap(find.text('Converting'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(shown, findsOneWidget);
      expect(find.text(mornye ? '2 / 2' : '1 of 2'), findsOneWidget);
      await tester.tap(find.text(mornye ? 'Cancel' : 'Stop'));
      release.complete();
      expect(await done, isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Converting'), findsNothing);
    });
  }

  testWidgets(
    'batch progress finishes under another dialog without popping it',
    (tester) async {
      await _pump(tester);
      final release = Completer<void>();
      final done = BatchProgressDialog.run(
        context: _page,
        title: 'Converting',
        total: 2,
        action: (_) => release.future,
      );
      await tester.pump();
      final other = _open(tester);
      await tester.pump();
      release.complete();
      await done;
      await tester.pumpAndSettle();
      expect(find.byType(BatchProgressDialog), findsNothing);
      expect(find.text('Remove example'), findsOneWidget);
      Navigator.of(_page).pop();
      await tester.pumpAndSettle();
      await other();
    },
  );

  testWidgets('batch progress is a panel with a bar and a Cancel button', (
    tester,
  ) async {
    await _pump(tester);
    var cancelled = 0;
    final release = Completer<void>();
    final finished = BatchProgressDialog.run(
      context: _page,
      title: 'Converting',
      total: 4,
      onCancel: () => cancelled++,
      action: (work) {
        work.update(current: 1, detail: 'Example.flac');
        return release.future;
      },
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(DesktopAlertPanel), findsOneWidget);
    expect(find.text('1 / 4'), findsOneWidget);
    expect(find.text('Example.flac'), findsOneWidget);
    await tester.tap(_push('Cancel'));
    expect(cancelled, 1);
    release.complete();
    await finished;
    await tester.pumpAndSettle();
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  for (final desktop in [true, false]) {
    testWidgets('fetching a discography reads as batch progress '
        '(computer: $desktop)', (tester) async {
      debugDesktopPlatformOverride = desktop;
      await _pump(tester);
      var cancelled = 0;
      final key = GlobalKey();
      showAppDialog<void>(
        context: _page,
        builder: (_) => DiscographyFetchingDialog(
          key: key,
          totalAlbums: 12,
          onCancel: () => cancelled++,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      (key.currentState! as dynamic).updateProgress(4, 12);
      await tester.pump();
      expect(find.text('Fetching 4 of 12...'), findsOneWidget);
      final ring = find.byWidgetPredicate(
        (w) => w is Icon && w.icon == Icons.library_music,
      );
      if (desktop) {
        // The title, a thin bar and the count; no ring or glyph.
        expect(find.byType(DesktopAlertPanel), findsOneWidget);
        expect(ring, findsNothing);
        expect(find.text('Fetching songs...'), findsOneWidget);
        await tester.tap(_push('Cancel'));
      } else {
        expect(find.byType(DesktopAlertPanel), findsNothing);
        expect(ring, findsOneWidget);
        await tester.tap(find.text('Cancel'));
      }
      expect(cancelled, 1);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }

  for (final desktop in [true, false]) {
    testWidgets('Material shows a discography fetch as the app\'s progress '
        'prompt, with one bar (computer: $desktop)', (tester) async {
      debugDesktopPlatformOverride = desktop;
      addTearDown(() => debugDesktopPlatformOverride = null);
      await _pump(tester, mornye: false);
      var cancelled = 0;
      final key = GlobalKey();
      showAppDialog<void>(
        context: _page,
        builder: (_) => DiscographyFetchingDialog(
          key: key,
          totalAlbums: 12,
          onCancel: () => cancelled++,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      (key.currentState! as dynamic).updateProgress(4, 12);
      await tester.pump();
      expect(find.text('Fetching songs...'), findsOneWidget);
      expect(find.byType(PromptProgress), findsOneWidget);
      expect(find.text('Fetching 4 of 12...'), findsOneWidget);
      expect(find.text('33%'), findsOneWidget);
      // One bar for the progress, not a ring beside it as well.
      expect(find.byType(AppProgressIndicator), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      expect(cancelled, 1);
    });
  }

  for (final mornye in [false, true]) {
    testWidgets('other layouts keep their dialogs (Mornye: $mornye)', (
      tester,
    ) async {
      // Material on a computer, or Mornye on a phone.
      if (mornye) debugDesktopPlatformOverride = false;
      await _pump(tester, mornye: mornye);
      _open(tester);
      await tester.pumpAndSettle();
      expect(find.byType(DesktopAlertPanel), findsNothing);
      expect(find.byType(DesktopPushButton), findsNothing);
      expect(find.byType(AlertDialog), mornye ? findsNothing : findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }
}
