import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';

Future<void> _pump(
  WidgetTester tester, {
  required bool mornye,
  required bool desktop,
  required WidgetBuilder builder,
}) async {
  debugDesktopPlatformOverride = desktop;
  addTearDown(() => debugDesktopPlatformOverride = null);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: Builder(builder: builder)),
      ),
    ),
  );
  await tester.pump();
}

Widget _empty(VoidCallback onAdd) => EmptyState(
  icon: Icons.folder_open,
  title: 'No folders',
  message: 'Add a folder to list what is inside.',
  action: ExpressiveButton(
    icon: const Icon(Icons.add),
    onPressed: onAdd,
    child: const Text('Add Folder'),
  ),
);

double? _size(WidgetTester tester, String text) =>
    tester.renderObject<RenderParagraph>(find.text(text)).text.style!.fontSize;

void main() {
  testWidgets('a Mornye computer says an empty page in a gray line', (
    tester,
  ) async {
    var added = 0;
    await _pump(
      tester,
      mornye: true,
      desktop: true,
      builder: (_) => _empty(() => added++),
    );

    // No picture; a 13 pt title over a 12 pt note.
    expect(find.byIcon(Icons.folder_open), findsNothing);
    expect(
      find.descendant(of: find.byType(EmptyState), matching: find.byType(Icon)),
      findsNothing,
    );
    expect(_size(tester, 'No folders'), 13);
    expect(_size(tester, 'Add a folder to list what is inside.'), 12);
    // Its action is the capsule push button and still acts.
    final button = tester.widget<DesktopPushButton>(
      find.byType(DesktopPushButton),
    );
    expect(button.accent, isTrue);
    expect(
      tester.getSize(find.byType(DesktopPushButton)).height,
      DesktopPushButton.height,
    );
    await tester.tap(find.text('Add Folder'));
    expect(added, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Mornye computer says a failure without a card', (
    tester,
  ) async {
    var retried = 0;
    await _pump(
      tester,
      mornye: true,
      desktop: true,
      builder: (context) => ErrorCard(
        error: 'Could not reach the server',
        colorScheme: Theme.of(context).colorScheme,
        onRetry: () => retried++,
      ),
    );

    expect(find.byType(AppContentCard), findsNothing);
    expect(find.byType(ExpressiveButton), findsNothing);
    expect(_size(tester, 'Could not reach the server'), 13);
    await tester.tap(find.byType(DesktopTextAction));
    expect(retried, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failure that cannot be retried has no action', (tester) async {
    await _pump(
      tester,
      mornye: true,
      desktop: true,
      builder: (context) => ErrorCard(
        error: 'HTTP 429',
        colorScheme: Theme.of(context).colorScheme,
      ),
    );

    expect(find.byType(DesktopTextAction), findsNothing);
    expect(find.byType(AppContentCard), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final (mornye, desktop) in [(true, false), (false, true)]) {
    testWidgets('the picture and a boxed failure stay for mornye $mornye, '
        'computer $desktop', (tester) async {
      await _pump(
        tester,
        mornye: mornye,
        desktop: desktop,
        builder: (context) => Column(
          children: [
            Expanded(child: _empty(() {})),
            ErrorCard(
              error: 'Could not reach the server',
              colorScheme: Theme.of(context).colorScheme,
              onRetry: () {},
            ),
          ],
        ),
      );

      // Mornye keeps the solid card; Material says it in a tonal row.
      expect(
        find.byType(AppContentCard),
        mornye ? findsOneWidget : findsNothing,
      );
      expect(find.byType(StateBadge), mornye ? findsNothing : findsOneWidget);
      expect(find.byType(DesktopPushButton), findsNothing);
      expect(find.byType(DesktopTextAction), findsNothing);
      expect(find.byType(ExpressiveButton), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('outside a desktop block the shared button keeps its size', (
    tester,
  ) async {
    await _pump(
      tester,
      mornye: true,
      desktop: true,
      builder: (_) => Center(
        child: ExpressiveButton(onPressed: () {}, child: const Text('Go')),
      ),
    );

    expect(find.byType(DesktopPushButton), findsNothing);
    expect(
      tester.getSize(find.byType(ExpressiveButton)).height,
      greaterThan(DesktopPushButton.height),
    );
    expect(tester.takeException(), isNull);
  });
}
