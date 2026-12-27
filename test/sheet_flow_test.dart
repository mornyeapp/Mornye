import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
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

  Future<void> open(WidgetTester tester, {bool menu = true}) async {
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
                onPressed: () => menu
                    ? showContextMenu(
                        context,
                        position: Offset.zero,
                        subject: const MenuSubject(title: 'Tidewater'),
                        groups: [
                          [
                            ContextMenuAction(
                              icon: Icons.travel_explore,
                              label: 'Enrich',
                              kind: MenuKind.findDetails,
                              onSelected: () => enrich(context),
                            ),
                            ContextMenuAction(
                              icon: Icons.info_outline,
                              label: 'Details',
                              onSelected: () {},
                            ),
                          ],
                        ],
                      )
                    : enrich(context),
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
