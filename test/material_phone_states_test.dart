import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/settings_group.dart';

import 'support/tooltip_finder.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  bool mornye = false,
  Size size = const Size(400, 800),
  double? height,
}) async {
  debugDesktopPlatformOverride = false;
  addTearDown(() => debugDesktopPlatformOverride = null);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(height: height, child: child),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Widget _empty({Widget? action, bool inline = false}) => EmptyState(
  icon: Icons.folder_open,
  title: 'No folders yet',
  message: 'Add a music folder to see it here.',
  action: action,
  inline: inline,
);

void main() {
  testWidgets('a phone empty page sits a little above the middle', (
    tester,
  ) async {
    var added = 0;
    await _pump(
      tester,
      _empty(
        action: ExpressiveButton(
          onPressed: () => added++,
          child: const Text('Add folder'),
        ),
      ),
      height: 800,
    );
    final badge = tester.getRect(find.byType(StateBadge));
    expect(badge.size, const Size.square(StateBadge.pageSize));
    expect(badge.center.dx, 200);
    final title = tester.getRect(find.text('No folders yet'));
    final button = tester.getRect(find.text('Add folder'));
    final above = badge.top;
    final below = 800 - button.bottom;
    expect(above, lessThan(below));
    expect(above, greaterThan(below / 2));
    expect(title.top, greaterThan(badge.bottom));
    await tester.tap(find.text('Add folder'));
    expect(added, 1);
  });

  testWidgets('a phone empty state drops its badge where space is short', (
    tester,
  ) async {
    await _pump(tester, _empty(), height: 800);
    expect(find.byType(StateBadge).hitTestable(), findsOneWidget);
    await _pump(tester, _empty(), height: 110);
    // The badge stays built but takes no space, paint or taps.
    expect(find.byType(StateBadge).hitTestable(), findsNothing);
    expect(tester.getRect(find.text('No folders yet')).top, lessThan(40));
    expect(find.text('No folders yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an inline phone state is one boxed row like a list group', (
    tester,
  ) async {
    await _pump(tester, _empty(inline: true));
    final badge = tester.getRect(find.byType(StateBadge));
    expect(badge.size, const Size.square(StateBadge.inlineSize));
    expect(
      tester.getRect(find.text('No folders yet')).left,
      greaterThan(badge.right),
    );
    final box = tester
        .widgetList<DecoratedBox>(
          find.ancestor(
            of: find.byType(StateBadge),
            matching: find.byType(DecoratedBox),
          ),
        )
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .first;
    final context = tester.element(find.byType(StateBadge));
    expect(box.color, settingsGroupColor(context));
  });

  testWidgets('a technical failure says it plainly and keeps the detail', (
    tester,
  ) async {
    var retried = 0;
    const raw = 'fetch_failed: albumId=42 not found';
    final clipboard = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await _pump(
      tester,
      Builder(
        builder: (context) => ErrorCard(
          error: raw,
          colorScheme: Theme.of(context).colorScheme,
          title: 'Couldn\'t load this album',
          onRetry: () => retried++,
        ),
      ),
      height: 800,
    );
    expect(find.text('Couldn\'t load this album'), findsOneWidget);
    expect(find.text(raw), findsNothing);
    expect(find.byType(AppContentCard), findsNothing);

    await tester.tap(find.text('Retry'));
    expect(retried, 1);

    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    expect(find.text(raw), findsOneWidget);
    await tester.tap(findByTooltip('Copy details'));
    await tester.pump();
    expect(clipboard, [raw]);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('a failure with no title says a generic line first', (
    tester,
  ) async {
    await _pump(
      tester,
      Builder(
        builder: (context) => ErrorCard(
          error: 'stream_closed before headers',
          colorScheme: Theme.of(context).colorScheme,
        ),
      ),
    );
    expect(find.text('Something went wrong'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(find.text('Details'), findsOneWidget);
  });

  testWidgets('a plain failure splits into a title and a quiet line', (
    tester,
  ) async {
    await _pump(
      tester,
      Builder(
        builder: (context) => ErrorCard(
          error: 'SocketException: Failed host lookup',
          colorScheme: Theme.of(context).colorScheme,
          onRetry: () {},
        ),
      ),
    );
    expect(find.text('Unable to connect'), findsOneWidget);
    expect(find.text('Check your internet connection.'), findsOneWidget);
    expect(find.text('Details'), findsNothing);
  });

  testWidgets('a rate limit keeps its own words on a phone', (tester) async {
    await _pump(
      tester,
      Builder(
        builder: (context) => ErrorCard(
          error: 'HTTP 429 Too Many Requests',
          colorScheme: Theme.of(context).colorScheme,
          onRetry: () {},
        ),
      ),
    );
    expect(find.text('Rate Limited'), findsOneWidget);
    expect(
      find.text(
        'Too many requests. Please wait a moment before searching again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Details'), findsNothing);
  });

  Widget states({bool inline = true}) => Column(
    children: [
      _empty(inline: true),
      Builder(
        builder: (context) => ErrorCard(
          error: 'Plain failure.',
          colorScheme: Theme.of(context).colorScheme,
          inline: inline,
          onRetry: () {},
        ),
      ),
    ],
  );

  testWidgets('a Mornye phone keeps the earlier look', (tester) async {
    await _pump(tester, states(), mornye: true);
    expect(find.byType(StateBadge), findsNothing);
    expect(find.text('Plain failure.'), findsOneWidget);
    expect(find.byType(AppContentCard), findsOneWidget);
  });

  for (final inline in [true, false]) {
    testWidgets('a Material tablet says a failure in a tonal row '
        '(${inline ? 'inline' : 'page'})', (tester) async {
      await _pump(tester, states(inline: inline), size: const Size(800, 1280));
      // No solid error block; a failure badge, plain words and Retry.
      expect(find.byType(AppContentCard), findsNothing);
      final badge = tester.widget<StateBadge>(find.byType(StateBadge));
      expect(badge.failure, isTrue);
      expect(badge.size, StateBadge.inlineSize);
      expect(find.text('Plain failure'), findsOneWidget);
      expect(find.widgetWithText(ExpressiveButton, 'Retry'), findsOneWidget);
      final box = find.ancestor(
        of: find.byType(StateBadge),
        matching: find.byType(DecoratedBox),
      );
      final context = tester.element(find.byType(StateBadge));
      expect(
        (tester.widget<DecoratedBox>(box.first).decoration as BoxDecoration)
            .color
            ?.toARGB32(),
        settingsGroupColor(context).toARGB32(),
      );
      // The empty state keeps its earlier, centered look.
      expect(find.text('No folders yet'), findsOneWidget);
    });
  }
}
