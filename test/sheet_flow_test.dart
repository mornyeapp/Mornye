import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/sheet_pages.dart';

import 'support/fixed_settings.dart';

/// Answers with [value], or asks a choice of its own first.
Widget _page(String title, String value, {String? choice}) => AppBottomSheet(
  title: title,
  child: Builder(
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextButton(
          onPressed: () => SheetFlow.answer(context, value),
          child: Text(value),
        ),
        if (choice != null)
          TextButton(
            onPressed: () => SheetFlow.choose<String>(
              context,
              (_) => _page('Choice', choice),
            ),
            child: const Text('Choose'),
          ),
      ],
    ),
  ),
);

/// Holds changes, so it asks before it is left.
class _Edited extends StatelessWidget {
  const _Edited();

  @override
  Widget build(BuildContext context) {
    SheetPageScope.of(context)!.leaves = () => showAppConfirmDialog(
      context,
      title: 'Discard?',
      confirmLabel: 'Discard',
    );
    return _page('Edited', 'Save', choice: 'Other');
  }
}

void main() {
  late Completer<List<String>> search;
  late Completer<void> write;
  late List<String> said;

  Future<void> enrich(BuildContext context) =>
      SheetFlow.run(context, (flow) async {
        final found = await flow.wait(
          search.future,
          title: 'Find',
          label: 'Searching',
        );
        said.add('found $found');
        if (found == null) return;
        final pick = flow.step<String>((_) => _page('Results', found.first));
        while (true) {
          final song = await pick.ask();
          said.add('picked $song');
          if (song == null) return;
          final review = await flow
              .step<String>((_) => _page('Review', 'Apply', choice: 'Other'))
              .ask();
          said.add('review $review');
          if (review == null) continue;
          await flow.work(write.future, title: 'Find', label: 'Saving');
          said.add('written ${flow.isOpen}');
          return;
        }
      });

  /// Opens a menu with the steps of [enrich], or [steps] without one.
  Future<void> open(
    WidgetTester tester, {
    bool? menu,
    Future<void> Function(SheetFlow flow)? steps,
  }) async {
    menu ??= steps == null;
    Future<void> run(BuildContext context) =>
        steps == null ? enrich(context) : SheetFlow.run(context, steps);
    search = Completer();
    write = Completer();
    said = [];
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
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => menu!
                    ? showContextMenu(
                        context,
                        position: Offset.zero,
                        subject: const MenuSubject(title: 'Tidewater'),
                        groups: [
                          [
                            ContextMenuAction(
                              icon: Icons.travel_explore,
                              label: 'Enrich',
                              kind: steps == null
                                  ? MenuKind.findDetails
                                  : MenuKind.asks,
                              onSelected: () => run(context),
                            ),
                            ContextMenuAction(
                              icon: Icons.info_outline,
                              label: 'Details',
                              onSelected: () {},
                            ),
                          ],
                        ],
                      )
                    : run(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    if (menu) {
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enrich'));
    }
    await tester.pump();
  }

  // The loading mark never settles.
  Future<void> turn(WidgetTester tester) async {
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Finder back() => find.byTooltip('Back');
  final sheets = find.byType(BottomSheet, skipOffstage: false);

  testWidgets('the steps of a menu row are pages of its one sheet', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Searching'), findsNothing);
    await turn(tester);
    expect(find.text('Searching'), findsOneWidget);
    expect(sheets, findsOneWidget);

    search.complete(['Song A']);
    await tester.pumpAndSettle();
    expect(find.text('Results'), findsOneWidget);
    expect(find.text('Searching'), findsNothing);

    await tester.tap(find.text('Song A'));
    await tester.pumpAndSettle();
    expect(find.text('Review'), findsOneWidget);
    expect(sheets, findsOneWidget);

    // Back shows the list again, and once more the menu, not the wait.
    await tester.tap(back());
    await tester.pumpAndSettle();
    expect(find.text('Results'), findsOneWidget);
    await tester.tap(back());
    await tester.pumpAndSettle();
    expect(find.text('Enrich'), findsOneWidget);
    expect(sheets, findsOneWidget);
    expect(said, [
      'found [Song A]',
      'picked Song A',
      'review null',
      'picked null',
    ]);
  });

  testWidgets('a choice returns to the page that asked for it', (tester) async {
    await open(tester);
    search.complete(['Song A']);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Song A'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    expect(find.text('Choice'), findsOneWidget);
    await tester.tap(find.text('Other'));
    await tester.pumpAndSettle();
    expect(find.text('Review'), findsOneWidget);
    expect(sheets, findsOneWidget);
  });

  testWidgets('back gives a search up, and its result opens nothing', (
    tester,
  ) async {
    await open(tester);
    await turn(tester);
    await tester.tap(back());
    await tester.pumpAndSettle();
    expect(find.text('Enrich'), findsOneWidget);
    expect(said, ['found null']);
    search.complete(['Song A']);
    await tester.pumpAndSettle();
    expect(find.text('Results'), findsNothing);
    expect(find.text('Enrich'), findsOneWidget);
  });

  testWidgets('writing has no way back, and the sheet closes after it', (
    tester,
  ) async {
    await open(tester);
    search.complete(['Song A']);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Song A'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await turn(tester);
    expect(find.text('Saving'), findsOneWidget);
    expect(back(), findsNothing);
    write.complete();
    await tester.pumpAndSettle();
    expect(sheets, findsNothing);
    expect(said.last, 'written true');
  });

  testWidgets('writing goes on once the sheet is closed', (tester) async {
    await open(tester);
    search.complete(['Song A']);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Song A'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await turn(tester);
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(sheets, findsNothing);
    write.complete();
    await tester.pumpAndSettle();
    expect(said.last, 'written false');
  });

  testWidgets('a pull down closes the sheet from any page', (tester) async {
    await open(tester);
    search.complete(['Song A']);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Song A'));
    await tester.pumpAndSettle();
    final sheet = tester.getRect(sheets);
    // Slow, so only the way it went counts.
    await tester.timedDragFrom(
      sheet.topCenter + const Offset(0, 24),
      Offset(0, sheet.height * 0.7),
      const Duration(seconds: 2),
    );
    await tester.pumpAndSettle();
    expect(sheets, findsNothing);
  });

  Future<void> own(
    WidgetTester tester,
    Future<void> Function(SheetFlow flow) steps,
  ) async {
    await open(tester, steps: steps);
    await tester.pumpAndSettle();
  }

  for (final replace in [false, true]) {
    testWidgets('releasing a choice after Back cannot submit '
        '${replace ? 'its replacement' : 'its parent'}', (tester) async {
      await own(tester, (flow) async {
        said.add('${await flow.step<String>((_) => const _Edited()).ask()}');
      });
      await tester.tap(find.text('Choose'));
      await tester.pumpAndSettle();
      final held = await tester.startGesture(
        tester.getCenter(find.text('Other')),
      );
      await tester.binding.handlePopRoute();
      if (replace) {
        // Another choice can take the same depth before the next frame.
        final parent = tester.element(find.text('Edited', skipOffstage: false));
        unawaited(
          SheetFlow.choose<String>(parent, (_) => _page('New', 'Pick')),
        );
      } else {
        await tester.pump();
      }
      await held.up();
      await tester.pumpAndSettle();
      expect(said, isEmpty);
      if (replace) {
        expect(find.text('New'), findsOneWidget);
        await tester.tap(find.text('Pick'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Edited'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(said, ['Save']);
    });
  }

  testWidgets('a standalone answer closes only its own route', (tester) async {
    await own(tester, (flow) async {
      said.add('${await flow.step<String>((_) => _page('First', 'Go')).ask()}');
    });
    final choice = showAppModalBottomSheet<String>(
      context: tester.element(find.text('Go')),
      builder: (_) => _page('Separate', 'Other'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other'));
    await tester.pumpAndSettle();
    expect(await choice, 'Other');
    expect(said, isEmpty);
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    expect(said, ['Go']);
  });

  testWidgets('changes are asked about under a page over them too', (
    tester,
  ) async {
    await own(tester, (flow) async {
      said.add('${await flow.step<String>((_) => const _Edited()).ask()}');
    });
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    expect(find.text('Choice'), findsOneWidget);

    // Beside the sheet, twice: the second time is no to the question.
    for (var i = 0; i < 2; i++) {
      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      expect(find.text('Discard?'), i == 0 ? findsOneWidget : findsNothing);
    }
    expect(find.text('Choice'), findsOneWidget);
    await tester.tap(back());
    await tester.pumpAndSettle();
    expect(find.text('Edited'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard?'), findsOneWidget);
    expect(sheets, findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(sheets, findsNothing);
    expect(said, ['null']);
  });

  testWidgets('back from the last page closes the sheet', (tester) async {
    await own(tester, (flow) async {
      await flow.step<String>((_) => _page('First', 'Go')).ask();
      final last = flow.step<String>((_) => _page('Done', 'Undo'), last: true);
      said.add('${await last.ask()}');
    });
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsOneWidget);
    expect(back(), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(sheets, findsNothing);
    expect(said, ['null']);
  });

  testWidgets('a question is the card of an open sheet, else a dialog', (
    tester,
  ) async {
    Future<void> steps(SheetFlow flow) async {
      final question = flow.question(title: 'Sure?', confirmLabel: 'Yes');
      while (await question.ask() ?? false) {
        final next = await flow.step<String>((_) => _page('Next', 'Go')).ask();
        said.add('$next');
        if (next != null) return;
      }
    }

    await own(tester, steps);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(sheets, findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await own(tester, (flow) async {
      await flow.step<String>((_) => _page('First', 'Go')).ask();
      await steps(flow);
    });
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Sure?').hitTestable(), findsOneWidget);
    expect(find.text('Go').hitTestable(), findsNothing);
    expect(sheets, findsOneWidget);
    await tester.tap(find.text('Yes'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(back());
    await tester.pumpAndSettle();
    expect(find.text('Sure?'), findsOneWidget);
    expect(said, ['null']);
  });

  testWidgets('a question after a page turns beside the menu of a computer', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await open(
      tester,
      menu: true,
      steps: (flow) async {
        final first = flow.step<String>((_) => _page('First', 'Go'));
        final question = flow.question(title: 'Sure?', confirmLabel: 'Yes');
        while (await first.ask() != null) {
          if (await question.ask() ?? false) return;
        }
      },
    );
    await tester.pumpAndSettle();
    double menuHeight() => tester
        .getSize(
          find
              .ancestor(
                of: find.text('Details'),
                matching: find.byType(Material),
              )
              .first,
        )
        .height;
    final height = menuHeight();
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    expect(find.text('Sure?').hitTestable(), findsOneWidget);
    expect(find.text('Go').hitTestable(), findsNothing);
    expect(menuHeight(), height);
    await tester.tap(back().hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Go').hitTestable(), findsOneWidget);
    expect(find.text('Sure?').hitTestable(), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('on a computer the steps share one dialog with Back and Close', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await open(tester, menu: false);
    search.complete(['Song A']);
    await tester.pumpAndSettle();
    expect(find.byType(AppSheetDialog), findsOneWidget);
    expect(back(), findsNothing);
    await tester.tap(find.text('Song A'));
    await tester.pumpAndSettle();
    expect(tester.getSize(back()).height, 40);
    expect(find.byTooltip('Close'), findsOneWidget);
    await tester.tap(back());
    await tester.pumpAndSettle();
    expect(find.text('Results'), findsOneWidget);
    await tester.tap(find.text('Song A'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(AppSheetDialog), findsNothing);
    expect(said.last, 'picked null');
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('without a menu the steps open one sheet of their own', (
    tester,
  ) async {
    await open(tester, menu: false);
    await turn(tester);
    expect(find.text('Searching'), findsOneWidget);
    search.complete(['Song A']);
    await tester.pumpAndSettle();
    expect(find.text('Results'), findsOneWidget);
    expect(back(), findsNothing);
    await tester.tap(find.text('Song A'));
    await tester.pumpAndSettle();
    expect(find.text('Review'), findsOneWidget);
    expect(sheets, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Results'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(sheets, findsNothing);
    expect(said.last, 'picked null');
  });
}
