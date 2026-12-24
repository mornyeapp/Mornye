import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/settings_tab.dart';
import 'package:mornye/services/app_remote_config_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/settings_category_row.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _landscape = Size(1280, 800);
const _portrait = Size(800, 1280);
const _categories = ValueKey('settings-category-list');

final _l10n = lookupAppLocalizations(const Locale('en'));

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  required Size size,
  bool mornye = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        settingsLinkInUseProvider.overrideWithValue(false),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        locale: const Locale('en'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: child,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Widget _settings({bool shown = true}) => TickerMode(
  enabled: shown,
  child: Scaffold(
    body: SettingsTab(
      remoteConfigService: AppRemoteConfigService(
        client: MockClient((_) async => http.Response('{}', 200)),
      ),
    ),
  ),
);

Future<void> _openUpNext(WidgetTester tester) async {
  await tester.tap(
    find.byKey(ValueKey('settings-category:${_l10n.libraryPlayback}')),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(_l10n.nowPlayingUpNext));
  await tester.pumpAndSettle();
  expect(find.text(_l10n.playbackSongChanges), findsOneWidget);
}

void main() {
  testWidgets('a landscape tablet sets the categories beside the open page', (
    tester,
  ) async {
    await _pump(tester, _settings(), size: _landscape);
    expect(find.byKey(_categories), findsOneWidget);
    // The list names its groups in the accent, as the phone list does.
    final heading = tester.widget<Text>(
      find.descendant(
        of: find.byKey(_categories),
        matching: find.text(_l10n.settingsGroupYourMusic),
      ),
    );
    expect(
      heading.style?.color,
      Theme.of(tester.element(find.byKey(_categories))).colorScheme.primary,
    );
    // The open page beside it is the refreshed one.
    expect(
      find.descendant(
        of: find.byKey(_categories),
        matching: find.text(_l10n.settingsAppearanceSubtitle),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a wide window keeps the page beside the categories', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await _pump(tester, _settings(), size: const Size(1920, 1080));
    final list = tester.getRect(find.byKey(_categories));
    final page = tester.getRect(
      find.byKey(const ValueKey('settings-detail-fade')),
    );
    // The page starts at the list and fills up to its width; the spare
    // room is at the far end, not on both sides.
    expect(page.left, list.right);
    expect(page.width, desktopMaterialContentMaxWidth);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the categories lie on the same colour as the page', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await _pump(tester, _settings(), size: const Size(1280, 800));
    final list = tester.widget<Material>(
      find
          .descendant(
            of: find.byKey(_categories),
            matching: find.byType(Material),
          )
          .first,
    );
    final theme = Theme.of(tester.element(find.byKey(_categories)));
    expect(list.color, theme.colorScheme.surface);
    expect(list.color, theme.scaffoldBackgroundColor);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a portrait tablet keeps one list in the phone look', (
    tester,
  ) async {
    await _pump(tester, _settings(), size: _portrait);
    expect(find.byKey(_categories), findsNothing);
    expect(find.byType(SettingsSectionHeader), findsWidgets);
    expect(find.byType(SettingsCategoryRow), findsWidgets);
    expect(find.text(_l10n.settingsAppearanceSubtitle), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mornye on a tablet keeps its one list', (tester) async {
    await _pump(tester, _settings(), size: _landscape, mornye: true);
    expect(find.byKey(_categories), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('back closes a part opened beside the categories first', (
    tester,
  ) async {
    await _pump(tester, _settings(), size: _landscape);
    await _openUpNext(tester);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    // Playback's own list is back, beside the same categories.
    expect(find.text(_l10n.playbackSongChanges), findsNothing);
    expect(find.text(_l10n.playbackUpNextHint), findsOneWidget);
    expect(find.byKey(_categories), findsOneWidget);
  });

  testWidgets('a hidden Settings tab leaves back to the app', (tester) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await _pump(
      tester,
      ValueListenableBuilder<bool>(
        valueListenable: shown,
        builder: (context, value, _) => _settings(shown: value),
      ),
      size: _landscape,
    );
    await _openUpNext(tester);
    shown.value = false;
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(_l10n.playbackSongChanges), findsOneWidget);
  });
}
