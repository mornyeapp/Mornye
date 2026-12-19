import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/app_settings_page.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews_appearance.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

Future<ProviderContainer> _open(
  WidgetTester tester, {
  AppSettings settings = const AppSettings(),
  bool mornye = false,
  String? search,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  Widget page = const AppSettingsPage();
  if (search != null) {
    page = SettingsSearchHighlightScope(targetLabel: search, child: page);
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(() => FixedSettingsNotifier(settings)),
        downloadHistoryProvider.overrideWith(_History.new),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(AppSettingsPage)),
  );
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

StartupTabPreview _bar(WidgetTester tester) =>
    tester.widget<StartupTabPreview>(find.byType(StartupTabPreview));

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(AppSettingsPage)));

final _advanced = find.byKey(const ValueKey('settings-advanced'));

/// A row anywhere on the page, on screen or not.
Finder _row(String title) => find.text(title, skipOffstage: false);

void main() {
  testWidgets('the bar drawing follows Startup tab and Extension Repo', (
    tester,
  ) async {
    final container = await _open(tester);
    expect((_bar(tester).tab, _bar(tester).repo), (StartupTab.home, true));
    expect(_bar(tester).radio, isFalse);

    await _tap(
      tester,
      find
          .descendant(
            of: find.byType(SettingsSegmentedRow),
            matching: find.text('Library'),
          )
          .first,
    );
    expect(container.read(settingsProvider).startupTab, StartupTab.library);
    expect(_bar(tester).tab, StartupTab.library);

    await _tap(tester, find.text('Extension Repo'));
    expect(_bar(tester).repo, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Update Channel shows only while the app checks', (tester) async {
    await _open(tester);
    expect(_row('Update Channel'), findsOneWidget);
    await _tap(tester, find.text('Check for Updates'));
    expect(_row('Update Channel'), findsNothing);
    await _tap(tester, find.text('Check for Updates'));
    expect(_row('Update Channel'), findsOneWidget);
  });

  testWidgets('rare rows wait behind Advanced', (tester) async {
    await _open(tester);
    final l10n = _l10n(tester);
    final rare = [
      l10n.cleanupOrphanedDownloads,
      l10n.extensionVerificationBrowserTitle,
      l10n.optionsDetailedLogging,
    ];
    for (final title in rare) {
      expect(_row(title), findsNothing);
    }
    // History stays in view: it is what people come here to clear.
    expect(_row(l10n.settingsSaveDownloadHistory), findsOneWidget);
    expect(_row(l10n.settingsAdvancedCount(3)), findsOneWidget);
    await _tap(tester, _advanced);
    for (final title in rare) {
      expect(_row(title), findsOneWidget);
    }
  });

  for (final checks in [true, false]) {
    testWidgets('search lands on every row (checks for updates $checks)', (
      tester,
    ) async {
      await _open(tester);
      final l10n = _l10n(tester);
      final labels = [
        l10n.optionsStartupTab,
        l10n.optionsExtensionStore,
        l10n.optionsAutoUpdateExtensions,
        l10n.extensionVerificationBrowserTitle,
        l10n.optionsCheckUpdates,
        l10n.optionsUpdateChannel,
        l10n.cleanupOrphanedDownloads,
        l10n.optionsClearHistory,
        l10n.settingsSaveDownloadHistory,
        l10n.optionsDetailedLogging,
      ];
      for (final label in labels) {
        await tester.pumpWidget(const SizedBox());
        await _open(
          tester,
          settings: AppSettings(checkForUpdates: checks),
          search: label,
        );
        expect(
          find.byKey(ValueKey('settings-highlight:$label')),
          findsOneWidget,
          reason: label,
        );
      }
    });
  }

  testWidgets('Mornye keeps its page without the drawing or Advanced', (
    tester,
  ) async {
    await _open(tester, mornye: true);
    expect(find.byType(StartupTabPreview, skipOffstage: false), findsNothing);
    expect(
      find.byKey(const ValueKey('settings-advanced'), skipOffstage: false),
      findsNothing,
    );
    expect(_row('Cleanup Orphaned Downloads'), findsOneWidget);
  });
}
