import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/mornye_chrome.dart';

Widget _app({required bool mornye, required Widget child}) => ProviderScope(
  child: MaterialApp(
    theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
    home: Scaffold(body: Center(child: child)),
  ),
);

void main() {
  tearDown(() => debugDesktopPlatformOverride = null);

  testWidgets('a Mornye computer draws choice chips as scope capsules', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    var picked = <String>[];
    await tester.pumpWidget(
      _app(
        mornye: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            AppChoiceChip(
              label: const Text('Songs'),
              selected: true,
              singleChoice: true,
              onSelected: (_) => picked = [...picked, 'songs'],
            ),
            AppChoiceChip(
              label: const Text('Albums'),
              selected: false,
              singleChoice: true,
              count: 12,
              onSelected: (_) => picked = [...picked, 'albums'],
            ),
            MornyeFilterChip(
              label: 'Lyrics',
              selected: false,
              onTap: () => picked = [...picked, 'lyrics'],
            ),
          ],
        ),
      ),
    );

    final capsules = find.byType(DesktopScopeCapsule);
    expect(capsules, findsNWidgets(3));
    for (final capsule in capsules.evaluate()) {
      expect(capsule.size!.height, DesktopScopeCapsule.height);
    }
    // Small text, the chosen one bolder, and no check mark.
    TextStyle style(String text) =>
        DefaultTextStyle.of(tester.element(find.text(text))).style;
    expect(style('Songs').fontSize, 12);
    expect(style('Songs').fontWeight, FontWeight.w600);
    expect(style('Albums').fontWeight, FontWeight.w400);
    expect(find.byIcon(CupertinoIcons.check_mark), findsNothing);
    expect(find.text('12'), findsOneWidget);

    await tester.tap(find.text('Albums'));
    await tester.tap(find.text('Lyrics'));
    expect(picked, ['albums', 'lyrics']);
  });

  testWidgets('phones and Material keep their chips', (tester) async {
    // A Mornye phone keeps the tall tinted pill with its check.
    debugDesktopPlatformOverride = false;
    await tester.pumpWidget(
      _app(
        mornye: true,
        child: AppChoiceChip(
          label: const Text('Songs'),
          selected: true,
          singleChoice: true,
          onSelected: (_) {},
        ),
      ),
    );
    expect(find.byType(DesktopScopeCapsule), findsNothing);
    expect(find.byIcon(CupertinoIcons.check_mark), findsOneWidget);
    expect(
      tester.getSize(find.byType(AppChoiceChip)).height,
      greaterThan(DesktopScopeCapsule.height),
    );

    // Material on a computer keeps its own chip.
    debugDesktopPlatformOverride = true;
    await tester.pumpWidget(
      _app(
        mornye: false,
        child: AppChoiceChip(
          label: const Text('Songs'),
          selected: true,
          singleChoice: true,
          onSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DesktopScopeCapsule), findsNothing);
  });
}
