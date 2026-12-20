import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/app_settings_page.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/settings_group.dart';

import 'support/app_icon_finder.dart';

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

class _History extends DownloadHistoryNotifier {
  _History({this.count = 0});

  final int count;
  final cleanup = Completer<int>();

  @override
  DownloadHistoryState build() => DownloadHistoryState(totalCount: count);

  @override
  Future<int> cleanupOrphanedDownloads() => cleanup.future;
}

void main() {
  testWidgets('orphan cleanup closes its dialog inside a nested navigator', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final history = _History();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          downloadHistoryProvider.overrideWith(() => history),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          // The shell hosts settings pages in a tab navigator.
          home: Navigator(
            onGenerateRoute: (_) =>
                MaterialPageRoute(builder: (_) => const AppSettingsPage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The cleanup sits with the download history, in view.
    await tester.scrollUntilVisible(
      find.text('Cleanup Orphaned Downloads'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    // It acts at once, so it shows no page arrow.
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('Cleanup Orphaned Downloads'),
          matching: find.byType(SettingsItem),
        ),
        matching: findAppIcon(Icons.chevron_right),
      ),
      findsNothing,
    );

    await tester.tap(find.text('Cleanup Orphaned Downloads'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(AppAlertDialog), findsOneWidget);

    history.cleanup.complete(0);
    await tester.pumpAndSettle();

    expect(find.byType(AppAlertDialog), findsNothing);
    expect(find.byType(AppSettingsPage), findsOneWidget);
    expect(find.text('No orphaned entries found'), findsOneWidget);
  });

  for (final count in [0, 3]) {
    testWidgets('Clear Download History with $count downloads', (tester) async {
      tester.view.physicalSize = const Size(400, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            downloadHistoryProvider.overrideWith(() => _History(count: count)),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const AppSettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // With nothing to clear the row says so and asks nothing.
      expect(
        find.text('No download history'),
        count == 0 ? findsOneWidget : findsNothing,
      );
      await tester.tap(find.text('Clear Download History'));
      await tester.pumpAndSettle();
      expect(
        find.byType(AppAlertDialog),
        count == 0 ? findsNothing : findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
