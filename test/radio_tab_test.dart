import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/radio_tab.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/mornye_chrome.dart';

/// A stand-in page that scrolls like the real ones.
Widget _page(String name) => CustomScrollView(
  slivers: [
    SliverList.builder(
      itemCount: 30,
      itemBuilder: (_, index) => ListTile(title: Text('$name $index')),
    ),
  ],
);

Future<AppLocalizations> _pump(
  WidgetTester tester, {
  required bool mornye,
}) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(() => radioTabPage.value = RadioTabPage.stations);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: RadioTab(pages: [_page('station'), _page('show'), _page('book')]),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return AppLocalizations.of(tester.element(find.byType(RadioTab)));
}

void main() {
  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    testWidgets('Radio switches between its three pages ($style)', (
      tester,
    ) async {
      final l10n = await _pump(tester, mornye: mornye);
      final switcher = mornye
          ? find.byType(MornyeSegmentedControl)
          : find.byType(TabBar);
      expect(switcher, findsOneWidget);
      expect(
        find.byType(mornye ? TabBar : MornyeSegmentedControl),
        findsNothing,
      );
      expect(find.text(l10n.navRadio), findsWidgets);
      expect(find.text('station 0'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: switcher,
          matching: find.text(l10n.libraryPodcasts),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('show 0'), findsOneWidget);
      expect(find.text('station 0'), findsNothing);
      expect(radioTabPage.value, RadioTabPage.podcasts);

      // A link that opens a book picks the page first.
      radioTabPage.value = RadioTabPage.audiobooks;
      await tester.pumpAndSettle();
      expect(find.text('book 0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Mornye pages change only by the segmented control', (
    tester,
  ) async {
    await _pump(tester, mornye: true);
    await tester.fling(find.text('station 2'), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('station 2'), findsOneWidget);
    expect(radioTabPage.value, RadioTabPage.stations);
  });

  testWidgets('Material pages also follow a swipe', (tester) async {
    await _pump(tester, mornye: false);
    await tester.fling(find.text('station 2'), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('show 2'), findsOneWidget);
    expect(radioTabPage.value, RadioTabPage.podcasts);
  });
}
