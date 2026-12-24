import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/screens/settings/playback_settings_page.dart';
import 'package:mornye/screens/settings/settings_tab.dart';
import 'package:mornye/services/app_remote_config_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/settings_category_row.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));

Future<void> _pump(
  WidgetTester tester, {
  bool mornye = false,
  Size size = const Size(390, 844),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SettingsTab(
            remoteConfigService: AppRemoteConfigService(
              client: MockClient((_) async => http.Response('{}', 200)),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) => tester
    .scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);

void main() {
  testWidgets('a Material phone names each group and says what a page is for', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.byType(SettingsCategoryRow), findsWidgets);
    expect(find.text(_l10n.settingsPlaybackHint), findsOneWidget);
    for (final heading in [
      _l10n.settingsGroupLookAndSound,
      _l10n.settingsGroupYourMusic,
      _l10n.settingsGroupDownloads,
      _l10n.settingsGroupAppAndData,
      _l10n.settingsGroupHelp,
    ]) {
      await _scrollTo(tester, find.text(heading));
      expect(find.text(heading), findsOneWidget, reason: heading);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Playback opens its landing on a Material phone', (tester) async {
    await _pump(tester);
    await tester.tap(find.text(_l10n.settingsPlaybackHint));
    await tester.pumpAndSettle();
    expect(find.byType(PlaybackSettingsPage), findsOneWidget);
    expect(find.text(_l10n.playbackSound), findsOneWidget);
  });

  testWidgets('a search for a moved row lands on its part of Playback', (
    tester,
  ) async {
    await _pump(tester);
    await tester.enterText(find.byType(TextField), 'gapless');
    await tester.pump();
    await tester.tap(find.text(_l10n.gaplessPlayback).first);
    await tester.pumpAndSettle();
    // The part's own title and group, not the landing's list of parts.
    expect(find.text(_l10n.nowPlayingUpNext), findsOneWidget);
    expect(find.text(_l10n.playbackSongChanges), findsOneWidget);
    expect(find.byType(SettingsCategoryRow), findsNothing);
    expect(find.text(_l10n.gaplessPlayback), findsOneWidget);
  });

  testWidgets('a Mornye phone keeps the plain category list', (tester) async {
    await _pump(tester, mornye: true);
    expect(find.byType(SettingsCategoryRow), findsNothing);
    expect(find.text(_l10n.settingsGroupLookAndSound), findsNothing);
    expect(find.text(_l10n.settingsPlaybackHint), findsNothing);
    expect(find.text(_l10n.libraryPlayback), findsWidgets);
  });

  testWidgets('a Material tablet names each group in its category list', (
    tester,
  ) async {
    await _pump(tester, size: const Size(1200, 1600));
    final list = find.byKey(const ValueKey('settings-category-list'));
    Finder inList(Finder finder) => find.descendant(of: list, matching: finder);
    expect(list, findsOneWidget);
    for (final heading in [
      _l10n.settingsGroupLookAndSound,
      _l10n.settingsGroupYourMusic,
      _l10n.settingsGroupDownloads,
    ]) {
      expect(inList(find.text(heading)), findsOneWidget, reason: heading);
    }
    // Its rows name the pages only; the open page sits beside them.
    expect(inList(find.text(_l10n.libraryPlayback)), findsOneWidget);
    expect(inList(find.text(_l10n.settingsPlaybackHint)), findsNothing);
    expect(inList(find.byType(SettingsCategoryRow)), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
