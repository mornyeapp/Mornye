import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/app_settings_page.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/settings_part_page.dart';

class _History extends DownloadHistoryNotifier {
  _History(this.seeded);

  final bool seeded;

  @override
  DownloadHistoryState build() => DownloadHistoryState(
    totalCount: seeded ? 1 : 0,
    items: [
      if (seeded)
        DownloadHistoryItem(
          id: 'sample',
          trackName: 'Song',
          artistName: 'Artist',
          albumName: 'Album',
          filePath: '/music/sample.flac',
          service: 'example',
          downloadedAt: DateTime(2026),
        ),
    ],
  );

  @override
  Future<void> clearHistory() async {
    state = DownloadHistoryState();
  }
}

Future<ProviderContainer> _open(
  WidgetTester tester, {
  AppSettings settings = const AppSettings(),
  bool mornye = false,
  bool history = false,
  String? search,
  Size size = const Size(400, 1000),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(() => FixedSettingsNotifier(settings)),
        downloadHistoryProvider.overrideWith(() => _History(history)),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: mornye
            ? const AppSettingsPage()
            : SettingsPartPage(SettingsPart.general, target: search),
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

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(AppSettingsPage)));

/// A row anywhere on the page, on screen or not.
Finder _row(String title) => find.text(title, skipOffstage: false);

void main() {
  for (final mornye in [false, true]) {
    testWidgets(
      'clearing history only turns saving off when asked (Mornye=$mornye)',
      (tester) async {
        for (final disable in [false, true]) {
          await tester.pumpWidget(const SizedBox.shrink());
          final container = await _open(
            tester,
            mornye: mornye,
            history: true,
            size: const Size(400, 2000),
          );
          final l10n = _l10n(tester);
          final row = find.text(
            disable
                ? l10n.settingsSaveDownloadHistory
                : l10n.optionsClearHistory,
          );
          await _tap(tester, row);
          final dialog = tester.widget<AppAlertDialog>(
            find.byType(AppAlertDialog),
          );
          expect((dialog.actions.first as AppDialogAction).isDefault, isTrue);
          expect(
            (dialog.actions.last as AppDialogAction).isDestructive,
            isTrue,
          );
          await tester.tap(find.text(l10n.dialogCancel));
          await tester.pumpAndSettle();
          expect(container.read(downloadHistoryProvider).totalCount, 1);
          expect(container.read(settingsProvider).saveDownloadHistory, isTrue);

          await _tap(tester, row);
          await tester.tap(
            find.text(disable ? l10n.dialogDisableAndClear : l10n.dialogClear),
          );
          await tester.pumpAndSettle();
          expect(container.read(downloadHistoryProvider).totalCount, 0);
          expect(
            container.read(settingsProvider).saveDownloadHistory,
            !disable,
          );
          expect(find.byType(AppAlertDialog), findsNothing);
        }
      },
    );
  }

  testWidgets('Startup tab and Extension Repo are kept', (tester) async {
    final container = await _open(tester);
    expect(container.read(settingsProvider).startupTab, StartupTab.home);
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

    expect(container.read(settingsProvider).showExtensionStore, isTrue);
    await _tap(tester, find.text('Extension Repo'));
    expect(container.read(settingsProvider).showExtensionStore, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Settings and Radio take turns in the bar', (tester) async {
    final container = await _open(
      tester,
      settings: const AppSettings(startupTab: StartupTab.radio),
    );
    AppSettings settings() => container.read(settingsProvider);
    bool on() => tester
        .widget<SettingsSwitchItem>(find.byKey(const ValueKey('settings-tab')))
        .value;
    expect(on(), isFalse);

    await _tap(tester, find.text('Settings tab'));
    expect(on(), isTrue);
    expect(settings().showsRadioTab, isFalse);
    // The app cannot open on a tab that is gone.
    expect(settings().effectiveStartupTab, StartupTab.home);

    await _tap(tester, find.text('Settings tab'));
    expect(on(), isFalse);
    expect(settings().showsRadioTab, isTrue);
    expect(settings().effectiveStartupTab, StartupTab.radio);
    expect(tester.takeException(), isNull);
  });

  for (final (where, mornye, player, desktop) in [
    ('Mornye', true, 'internal', false),
    // Another app plays, so Radio cannot take the place back.
    ('another player', false, 'external', false),
    ('a computer', false, 'internal', true),
  ]) {
    testWidgets('no Settings tab switch with $where', (tester) async {
      debugDesktopPlatformOverride = desktop;
      addTearDown(() => debugDesktopPlatformOverride = null);
      await _open(
        tester,
        mornye: mornye,
        settings: AppSettings(playerMode: player),
        size: desktop ? const Size(1280, 900) : const Size(400, 1000),
      );
      expect(_row('Extension Repo'), findsOneWidget);
      expect(_row('Settings tab'), findsNothing);
    });
  }

  testWidgets('Update Channel shows only while the app checks', (tester) async {
    await _open(tester);
    expect(_row('Update Channel'), findsOneWidget);
    await _tap(tester, find.text('Check for Updates'));
    expect(_row('Update Channel'), findsNothing);
    await _tap(tester, find.text('Check for Updates'));
    expect(_row('Update Channel'), findsOneWidget);
  });

  // Tall enough to lay out every row.
  for (final size in [const Size(400, 2000), const Size(800, 2000)]) {
    testWidgets('every row shows in a group named for it (${size.width})', (
      tester,
    ) async {
      await _open(tester, size: size);
      final l10n = _l10n(tester);
      Rect group(String title) => tester.getRect(
        find.ancestor(
          of: _row(title),
          matching: find.byType(SettingsGroup, skipOffstage: false),
        ),
      );
      Rect header(String title) =>
          tester.getRect(find.text(title, skipOffstage: false));
      for (final (heading, rows) in [
        (
          l10n.appSettingsUpdates,
          [
            l10n.optionsCheckUpdates,
            l10n.optionsUpdateChannel,
            l10n.optionsAutoUpdateExtensions,
          ],
        ),
        (
          l10n.appSettingsDownloadHistory,
          [
            l10n.settingsSaveDownloadHistory,
            l10n.optionsClearHistory,
            l10n.cleanupOrphanedDownloads,
          ],
        ),
        (
          l10n.settingsTroubleshooting,
          [l10n.extensionVerificationBrowserTitle, l10n.optionsDetailedLogging],
        ),
      ]) {
        for (final row in rows) {
          expect(_row(row), findsOneWidget, reason: row);
          // Each row sits in the group right under its heading.
          final box = group(row);
          expect(box.top, greaterThan(header(heading).bottom), reason: row);
          expect(box.top - header(heading).bottom, lessThan(24), reason: row);
        }
      }
      // The rare ones come last.
      expect(
        header(l10n.settingsTroubleshooting).top,
        greaterThan(group(l10n.cleanupOrphanedDownloads).bottom),
      );
    });
  }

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

  testWidgets('Mornye keeps its page without a drawing', (tester) async {
    await _open(tester, mornye: true);
    expect(find.byType(SettingsPreviewRow, skipOffstage: false), findsNothing);
    expect(_row('Cleanup Orphaned Downloads'), findsOneWidget);
  });
}
