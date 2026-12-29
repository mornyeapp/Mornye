import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/sheet_lift.dart';
import 'package:mornye/widgets/sheet_pages.dart';

import 'support/fixed_settings.dart';

void main() {
  late List<Object?> said;

  final card = find.byType(AlertDialog);
  final yes = find.text('Remove');
  final row = find.text('Delete song');

  /// Opens a menu whose first row runs [ask] and taps that row.
  Future<void> open(
    WidgetTester tester, {
    Future<Object?> Function(BuildContext context)? ask,
    Size size = const Size(411, 890),
    bool? still,
    bool? less,
    MaterialMotionTier tier = MaterialMotionTier.flagship,
  }) async {
    said = [];
    ask ??= (context) => showAppConfirmDialog(
      context,
      title: 'Delete this song?',
      message: 'The file goes too.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsProvider.overrideWith(FixedSettingsNotifier.new)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: still, reduceMotion: less),
            child: MaterialMotionScope(tier: tier, child: child!),
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showContextMenu(
                  context,
                  position: Offset.zero,
                  subject: const MenuSubject(
                    title: 'Tidewater',
                    icon: Icons.music_note,
                  ),
                  groups: [
                    [
                      ContextMenuAction(
                        icon: Icons.delete_outline,
                        label: 'Delete song',
                        kind: MenuKind.asks,
                        onSelected: () async => said.add(await ask!(context)),
                      ),
                      ContextMenuAction(
                        icon: Icons.info_outline,
                        label: 'Details',
                        onSelected: () {},
                      ),
                    ],
                  ],
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pump();
  }

  testWidgets('an early close cannot keep the sheet over a resumed app', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(411, 890)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsProvider.overrideWith(FixedSettingsNotifier.new)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(body: Center(child: Text('Home'))),
        ),
      ),
    );
    final home = find.text('Home');
    unawaited(
      showAppModalBottomSheet<void>(
        context: tester.element(home),
        builder: (_) => const SizedBox(height: 220, child: Text('Options')),
      ),
    );
    await tester.pumpAndSettle();
    final options = find.text('Options');
    Navigator.pop(tester.element(options));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(options, findsOneWidget);
    final lifecycle = tester.binding.handleAppLifecycleStateChanged;
    lifecycle(AppLifecycleState.inactive);
    lifecycle(AppLifecycleState.hidden);
    lifecycle(AppLifecycleState.paused);
    lifecycle(AppLifecycleState.hidden);
    lifecycle(AppLifecycleState.inactive);
    lifecycle(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(options, findsNothing);
    expect(home.hitTestable(), findsOneWidget);
  });

  testWidgets('a replacement flow cannot inherit an unanswered card', (
    tester,
  ) async {
    final first = SheetPagesController((_) => const Text('First'));
    final second = SheetPagesController((_) => const Text('Second'));
    final flow = ValueNotifier(first);
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    addTearDown(flow.dispose);
    tester.view
      ..physicalSize = const Size(411, 890)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsProvider.overrideWith(FixedSettingsNotifier.new)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.dark(),
          home: const Scaffold(body: Text('Start')),
        ),
      ),
    );
    final context = tester.element(find.text('Start'));
    unawaited(
      showAppModalBottomSheet<void>(
        context: context,
        builder: (_) => ValueListenableBuilder(
          valueListenable: flow,
          builder: (_, controller, _) => SheetPages(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> ask(String name) async {
      await flow.value.host(() {
        SheetPagesController.takeQuestion(
          SheetQuestionPage(
            title: name,
            content: null,
            confirmLabel: 'OK',
            cancelLabel: 'Cancel',
            removes: false,
          ),
        );
      });
      await tester.pump();
    }

    await ask('A?');
    expect(card, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 36));
    flow.value = second;
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(find.text('Second'), findsOneWidget);
    expect(first.route, isNull);
    first.back();
    await ask('B?');
    expect(card, findsOneWidget);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Second'), findsOneWidget);
    expect(card, findsNothing);

    // A press already in progress belongs to this question, even if the
    // replacement flow brings its own question with the same buttons.
    await ask('C?');
    await tester.pumpAndSettle();
    final held = await tester.startGesture(tester.getCenter(find.text('OK')));
    flow.value = first;
    await ask('D?');
    await tester.pump();
    expect(find.text('D?'), findsOneWidget);
    await held.up();
    await tester.pumpAndSettle();
    expect(find.text('D?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('First'), findsOneWidget);
    first.dismiss();
    await tester.pumpAndSettle();
  });

  testWidgets('a sheet becomes the card of a question and comes back', (
    tester,
  ) async {
    await open(tester);
    final sheet = tester.getRect(find.byType(SheetPages));
    await tester.pumpAndSettle();
    expect(card, findsOneWidget);
    expect(find.byType(BottomSheet), findsOneWidget);
    // In the middle, off the foot of the screen, and on its own.
    final place = tester.getRect(
      find.descendant(of: card, matching: find.byType(Material)).first,
    );
    expect(place.center.dy, closeTo(445, 1));
    expect(place.center.dx, closeTo(205.5, 1));
    expect(row.hitTestable(), findsNothing);
    // The sheet's cover has its place in it.
    expect(
      find.descendant(
        of: card,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is SizedBox &&
              widget.width == SheetLift.slotExtent &&
              widget.height == SheetLift.slotExtent,
        ),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(row.hitTestable(), findsOneWidget);
    expect(tester.getRect(find.byType(SheetPages)), sheet);
    expect(said, [false]);
  });

  testWidgets('back and a tap beside the card lead to the menu', (
    tester,
  ) async {
    await open(tester);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(card, findsOneWidget);
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(row.hitTestable(), findsOneWidget);
    expect(said, [false, false]);
    // The menu itself closes as before.
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('yes closes the sheet with the card', (tester) async {
    await open(tester);
    await tester.pumpAndSettle();
    await tester.tap(yes);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    // It fades where it is.
    final place = tester.getCenter(card);
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getCenter(card), place);
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
    expect(said, [true]);
  });

  testWidgets('the rising card spreads a missed frame over the next ticks', (
    tester,
  ) async {
    tester.view.display.refreshRate = 120;
    addTearDown(tester.view.display.resetRefreshRate);
    await open(tester);
    const frame = Duration(microseconds: 8333);
    double top() => tester.getTopLeft(yes).dy;
    for (var i = 0; i < 7; i++) {
      await tester.pump(frame);
    }
    final before = top();
    await tester.pump(frame);
    final previousStep = before - top();
    expect(previousStep, greaterThan(0));
    final start = top();
    await tester.pump(frame * 4);
    expect(start - top(), inExclusiveRange(0, previousStep * 2));
    await tester.pumpAndSettle();
    expect(yes.hitTestable(), findsOneWidget);
    await tester.tap(yes);
    await tester.pumpAndSettle();
    expect(said, [true]);
  });

  testWidgets('a second tap while it rises answers nothing', (tester) async {
    await open(tester);
    await tester.pump(const Duration(milliseconds: 100));
    for (final place in [tester.getCenter(yes), const Offset(200, 20)]) {
      await tester.tapAt(place);
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pumpAndSettle();
    expect(card, findsOneWidget);
    expect(said, isEmpty);
    await tester.tap(yes);
    await tester.pumpAndSettle();
    expect(said, [true]);
  });

  testWidgets('without motion the card is there at once', (tester) async {
    await open(tester, still: true);
    await tester.pump();
    await tester.pump();
    expect(yes.hitTestable(), findsOneWidget);
    final place = tester.getCenter(yes);
    await tester.pumpAndSettle();
    expect(tester.getCenter(yes), place);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump();
    expect(card, findsNothing);
    expect(row.hitTestable(), findsOneWidget);
  });

  for (final disable in [true, false]) {
    testWidgets('a motion change settles a moving card (disable: $disable)', (
      tester,
    ) async {
      final dispatcher = tester.platformDispatcher;
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      final reduced = FakeAccessibilityFeatures(
        disableAnimations: disable,
        reduceMotion: !disable,
      );
      await open(tester);
      await tester.pump(const Duration(milliseconds: 36));
      expect(yes.hitTestable(), findsNothing);
      dispatcher.accessibilityFeaturesTestValue = reduced;
      await tester.pump();
      await tester.pump();
      expect(yes.hitTestable(), findsOneWidget);
      final place = tester.getCenter(yes);
      await tester.pumpAndSettle();
      expect(tester.getCenter(yes), place);

      dispatcher.clearAccessibilityFeaturesTestValue();
      await tester.pump();
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 36));
      expect(card, findsOneWidget);
      dispatcher.accessibilityFeaturesTestValue = reduced;
      await tester.pump();
      await tester.pump();
      expect(card, findsNothing);
      expect(row.hitTestable(), findsOneWidget);
      expect(said, [false]);
    });
  }

  testWidgets('a weak phone lifts the sheet too', (tester) async {
    await open(tester, tier: MaterialMotionTier.low);
    await tester.pump();
    final place = tester.getCenter(card).dy;
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getCenter(card).dy, isNot(closeTo(place, 1)));
    await tester.pumpAndSettle();
    await tester.tap(yes);
    await tester.pumpAndSettle();
    expect(said, [true]);
  });

  testWidgets('less motion fades the card in its place', (tester) async {
    await open(tester, less: true);
    await tester.pump();
    final place = tester.getCenter(card);
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getCenter(card), place);
    await tester.pumpAndSettle();
    expect(tester.getCenter(card), place);
    await tester.tap(yes);
    await tester.pumpAndSettle();
    expect(said, [true]);
  });

  testWidgets('a screen reader has the card alone', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    await tester.pumpAndSettle();
    expect(find.semantics.byLabel('Remove'), findsOne);
    expect(find.semantics.byLabel('Details'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.semantics.byLabel('Details'), findsOne);
    handle.dispose();
  });

  testWidgets('the wait before a question stays until the card hides it', (
    tester,
  ) async {
    final search = Completer<int>();
    await open(
      tester,
      ask: (context) => SheetFlow.run(context, (flow) async {
        final found = await flow.wait(
          search.future,
          title: 'Look',
          label: 'Looking',
        );
        if (found == null) return null;
        final sure = await flow
            .question(title: 'Take $found?', confirmLabel: 'Take')
            .ask();
        if (sure != true) return 'no';
        await flow
            .step<void>(
              (_) => const AppBottomSheet(title: 'Done', child: Text('Good')),
            )
            .ask();
        return 'yes';
      }),
    );
    // The mark of a wait never settles.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Looking'), findsOneWidget);
    expect(row, findsNothing);
    search.complete(3);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    // The menu does not come back for the moment of the lift.
    expect(find.text('Looking'), findsOneWidget);
    expect(row, findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Looking'), findsNothing);
    // The next step is the sheet again.
    await tester.tap(find.text('Take'));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(find.text('Done').hitTestable(), findsOneWidget);
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets('back from the step after a question raises that step', (
    tester,
  ) async {
    await open(
      tester,
      ask: (context) => SheetFlow.run(context, (flow) async {
        final question = flow.question(title: 'Take it?', confirmLabel: 'Take');
        while (await question.ask() ?? false) {
          final next = await flow
              .step<bool>(
                (_) => const AppBottomSheet(title: 'Done', child: Text('Good')),
              )
              .ask();
          if (next != null) return next;
        }
        return null;
      }),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    expect(find.text('Good'), findsOneWidget);
    expect(row, findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Take it?').hitTestable(), findsOneWidget);
    expect(find.text('Good'), findsNothing);
    // Under the card lies the page that Cancel leads to.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(row.hitTestable(), findsOneWidget);
  });

  testWidgets('a tablet asks in the card beside the row', (tester) async {
    await open(tester, size: const Size(1100, 800));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(find.text('Delete this song?').hitTestable(), findsOneWidget);
    await tester.tap(yes);
    await tester.pumpAndSettle();
    expect(said, [true]);
  });
}
