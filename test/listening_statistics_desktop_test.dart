import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_rewind/rewind_card.dart';
import 'package:mornye/screens/listening_rewind_screen.dart';
import 'package:mornye/screens/listening_statistics_screen.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/animation_utils.dart' show SkeletonBox;
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/settings_group.dart';

import 'support/fixed_settings.dart';

ListeningSummary _summary() => ListeningSummary.fromRows([
  for (var index = 0; index < 3; index++)
    {
      'day': '2026-10-0${index + 1}',
      'track_key': 'song$index',
      'title': 'Song $index',
      'artist': 'Artist $index',
      'album': 'Album',
      'milliseconds': (index + 1) * 120000,
      'plays': 1,
      'artwork': null,
    },
]);

Future<void> _pump(
  WidgetTester tester, {
  required bool mornye,
  required bool desktop,
  ListeningSummary? summary,
  Duration? wait,
  bool settle = true,
}) async {
  debugDesktopPlatformOverride = desktop;
  addTearDown(() => debugDesktopPlatformOverride = null);
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        listeningRewindPeriodsProvider.overrideWith((ref) async {
          if (wait != null) await Future<void>.delayed(wait);
          return ListeningRewindPeriod.values;
        }),
        listeningRewindCoversProvider.overrideWith((ref, period) async => []),
        listeningSummaryProvider.overrideWith((ref, period) async {
          if (wait != null) await Future<void>.delayed(wait);
          return summary ?? _summary();
        }),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const ListeningStatisticsScreen(),
      ),
    ),
  );
  await (settle ? tester.pumpAndSettle() : tester.pump());
}

void main() {
  testWidgets('Mornye on a computer lists ranked rows without cards', (
    tester,
  ) async {
    await _pump(tester, mornye: true, desktop: true);
    expect(find.byType(AppContentCard), findsNothing);
    expect(find.byType(ListTile), findsNothing);
    expect(find.byType(SettingsGroup), findsNothing);
    // Three artists and three songs.
    expect(find.byType(DesktopRankRow), findsNWidgets(6));
    expect(
      tester.getSize(find.byType(DesktopRankRow).first).height,
      DesktopRankRow.height,
    );
    final heading = tester.widget<Text>(find.text('Top artists'));
    expect(heading.style?.fontSize, 15);
    expect(heading.style?.fontWeight, FontWeight.w600);
    final total = tester.widget<Text>(find.text('12 min'));
    expect(total.style?.fontSize, 26);
    expect(find.text('Rewind'), findsOneWidget);
    expect(find.byType(RewindCard), findsNWidgets(4));
    expect(find.text('Clear listening statistics'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (mornye, desktop) in [
    (true, true),
    (true, false),
    (false, true),
  ]) {
    final form = '(Mornye: $mornye, computer: $desktop)';
    testWidgets('the last period stays until the next is read $form', (
      tester,
    ) async {
      await _pump(
        tester,
        mornye: mornye,
        desktop: desktop,
        wait: const Duration(milliseconds: 100),
      );
      expect(find.byType(SkeletonBox), findsNothing);
      await tester.tap(find.text('30 days'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('12 min'), findsOneWidget);
      expect(find.byType(SkeletonBox), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('12 min'), findsOneWidget);
    });

    testWidgets('the Rewind strip grows into its place $form', (tester) async {
      await _pump(
        tester,
        mornye: mornye,
        desktop: desktop,
        wait: const Duration(milliseconds: 100),
        settle: false,
      );
      final strip = find.byType(ListeningRewindStrip, skipOffstage: false);
      expect(tester.getSize(strip).height, 0);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final growing = tester.getSize(strip).height;
      await tester.pumpAndSettle();
      expect(growing, greaterThan(0));
      expect(growing, lessThan(tester.getSize(strip).height * .9));
    });
  }

  testWidgets('Mornye on a computer toggles recording with a checkbox', (
    tester,
  ) async {
    await _pump(tester, mornye: true, desktop: true);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ListeningStatisticsScreen)),
    );
    expect(container.read(settingsProvider).listeningStatisticsEnabled, true);
    await tester.tap(find.text('Record listening'));
    await tester.pump();
    expect(container.read(settingsProvider).listeningStatisticsEnabled, false);
  });

  testWidgets('Mornye on a computer switches to a year and back a year', (
    tester,
  ) async {
    final year = DateTime.now().year;
    await _pump(tester, mornye: true, desktop: true);
    expect(find.bySemanticsLabel('Previous year'), findsNothing);
    await tester.tap(find.text('$year'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Previous year'));
    await tester.pumpAndSettle();
    expect(find.text('${year - 1}'), findsOneWidget);
    // The arrows fade away with the year, not in one frame.
    await tester.tap(find.text('30 days'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.bySemanticsLabel('Previous year'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Previous year'), findsNothing);
  });

  testWidgets('Mornye on a computer says so when nothing was played', (
    tester,
  ) async {
    await _pump(
      tester,
      mornye: true,
      desktop: true,
      summary: const ListeningSummary(),
    );
    expect(
      find.textContaining('Play music with the built-in player'),
      findsOneWidget,
    );
    expect(find.text('Top artists'), findsNothing);
    expect(find.byType(DesktopRankRow), findsNothing);
  });

  for (final desktop in [true, false]) {
    testWidgets('listening under a minute shows seconds, not 0 min '
        '(computer: $desktop)', (tester) async {
      await _pump(
        tester,
        mornye: true,
        desktop: desktop,
        summary: ListeningSummary.fromRows([
          {
            'day': '2026-10-01',
            'track_key': 'song',
            'title': 'Song',
            'artist': 'Artist',
            'album': 'Album',
            'milliseconds': 20000,
            'plays': 1,
            'artwork': null,
          },
        ]),
      );
      // The total and the day come first; a phone scrolls to the rest.
      expect(find.text('20 seconds'), findsWidgets);
      expect(find.text('<1'), findsOneWidget);
      expect(find.text('0 min'), findsNothing);
      expect(find.text('0'), findsNothing);
    });
  }

  for (final (mornye, desktop) in [(true, false), (false, true)]) {
    testWidgets('mornye $mornye on desktop $desktop keeps the list tiles', (
      tester,
    ) async {
      await _pump(tester, mornye: mornye, desktop: desktop);
      // Material sets the totals on the quiet group fill instead of a card.
      expect(
        find.byType(AppContentCard),
        mornye ? findsOneWidget : findsNothing,
      );
      expect(find.byType(SettingsSwitchItem), findsOneWidget);
      expect(find.byType(DesktopRankRow), findsNothing);
      expect(find.byType(DesktopCheckRow), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
