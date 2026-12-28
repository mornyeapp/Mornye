import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_rewind_screen.dart';
import 'package:mornye/screens/listening_statistics/mornye/mornye_listening_page.dart';
import 'package:mornye/screens/listening_statistics_screen.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/animation_utils.dart' show SkeletonBox;
import 'package:mornye/widgets/settings_group.dart';

import 'support/fixed_settings.dart';

ListeningSummary _summary({int milliseconds = 720000}) =>
    ListeningSummary.fromRows([
      {
        'day': '2026-10-01',
        'track_key': 'song',
        'title': 'Song',
        'artist': 'Artist',
        'album': 'Album',
        'milliseconds': milliseconds,
        'plays': 1,
        'artwork': null,
      },
    ]);

/// The page in the Mornye style on a television.
Future<void> _pump(
  WidgetTester tester, {
  ListeningSummary? summary,
  Duration? wait,
  bool settle = true,
}) async {
  debugAndroidTvOverride = true;
  addTearDown(() => debugAndroidTvOverride = null);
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
        theme: MornyeTheme.build(Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const ListeningStatisticsScreen(),
      ),
    ),
  );
  await (settle ? tester.pumpAndSettle() : tester.pump());
}

void main() {
  const wait = Duration(milliseconds: 100);

  testWidgets('a television keeps the plain rows', (tester) async {
    await _pump(tester);
    expect(find.byType(MornyeListeningPage), findsNothing);
    expect(find.byType(SettingsSwitchItem), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the last period stays until the next is read', (tester) async {
    await _pump(tester, wait: wait);
    expect(find.byType(SkeletonBox), findsNothing);
    await tester.tap(find.text('30 days'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('12 min'), findsWidgets);
    expect(find.byType(SkeletonBox), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('12 min'), findsWidgets);
  });

  testWidgets('the Rewind strip grows into its place', (tester) async {
    await _pump(tester, wait: wait, settle: false);
    final strip = find.byType(ListeningRewindStrip, skipOffstage: false);
    expect(tester.getSize(strip).height, 0);
    await tester.pump(wait);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    final growing = tester.getSize(strip).height;
    await tester.pumpAndSettle();
    expect(growing, greaterThan(0));
    expect(growing, lessThan(tester.getSize(strip).height * .9));
  });

  testWidgets('listening under a minute shows seconds, not 0 min', (
    tester,
  ) async {
    await _pump(tester, summary: _summary(milliseconds: 20000));
    expect(find.text('20 seconds'), findsWidgets);
    expect(find.text('<1'), findsOneWidget);
    expect(find.text('0 min'), findsNothing);
    expect(find.text('0'), findsNothing);
  });
}
