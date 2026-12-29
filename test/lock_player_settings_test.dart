import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/look_kind.dart';
import 'package:mornye/models/outside_style.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/player_look/player_looks_page.dart';
import 'package:mornye/screens/settings/lock_player_settings_page.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/settings_part_page.dart';

/// Android's answers, and what it was asked.
class _Phone {
  _Phone({this.allowed = false, this.maker = false});

  bool allowed;
  bool maker;
  final asked = <String>[];

  Object? answer(MethodCall call) {
    if (call.method == 'permission') {
      return {'allowed': allowed, 'maker': maker};
    }
    asked.add(call.method);
    return null;
  }
}

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  bool mornye = false,
  bool computer = false,
  LockPlayerLook look = const LockPlayerLook(),
  _Phone? phone,
}) async {
  debugDesktopPlatformOverride = computer;
  addTearDown(() => debugDesktopPlatformOverride = null);
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = Size(computer ? 760 : 420, 1500);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  const channel = MethodChannel('com.zarz.mornye/lock_player');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    channel,
    (call) async => phone?.answer(call),
  );
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(AppSettings(lockPlayer: look)),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: mornye
            ? const MornyeSettingsTheme(child: LockPlayerSettingsPage())
            : const SettingsPartPage(SettingsPart.lock),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _tap(WidgetTester tester, String text) async {
  // The connected buttons draw a label twice, only the first takes the tap.
  final label = find.text(text).first;
  await tester.ensureVisible(label);
  await tester.pumpAndSettle();
  await tester.tap(label);
  await tester.pumpAndSettle();
}

final _android = TargetPlatformVariant.only(TargetPlatform.android);

void main() {
  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    testWidgets('every choice is kept ($style)', (tester) async {
      final container = await _pump(
        tester,
        mornye: mornye,
        phone: _Phone(allowed: true),
      );
      LockPlayerLook look() => container.read(settingsProvider).lockPlayer;
      expect(look(), const LockPlayerLook());

      await _tap(tester, 'Show on the lock screen');
      await _tap(tester, 'Moving covers');
      await _tap(tester, 'Show while paused');
      await _tap(tester, 'Skip by swiping');
      await _tap(tester, 'Material');
      expect(look().design, OutsideStyle.material);
      await _tap(tester, 'Cupertino');
      // That page has only the app's own three.
      expect(find.byKey(const ValueKey('lock-player-looks')), findsNothing);
      await _tap(tester, 'Lyrics');
      expect(look().style, LockPlayerStyle.lyrics);
      await _tap(tester, 'Cover');
      expect(
        look(),
        const LockPlayerLook(
          enabled: true,
          style: LockPlayerStyle.cover,
          movingCovers: false,
          whilePaused: true,
          swipeSkips: false,
          design: OutsideStyle.mornye,
        ),
      );
      expect(find.text('Permission needed'), findsNothing);
      expect(find.text('Show after'), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: _android);

    testWidgets('a computer sets its idle screen ($style)', (tester) async {
      final container = await _pump(tester, mornye: mornye, computer: true);
      LockPlayerLook look() => container.read(settingsProvider).lockPlayer;

      await _tap(tester, 'Show when the computer is idle');
      expect(look().enabled, isTrue);
      await _tap(tester, '10 min');
      expect(look().idleMinutes, 10);
      expect(find.text('Skip by swiping'), findsNothing);
      expect(find.text('Show while paused'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('its look opens the ones to choose from', (tester) async {
    final container = await _pump(tester, phone: _Phone(allowed: true));
    final row = find.byKey(const ValueKey('lock-player-looks'));
    Finder named(String name) =>
        find.descendant(of: row, matching: find.text(name));
    expect(named('Clock'), findsOneWidget);

    container.read(lockLooksProvider.notifier).choose('dial');
    await tester.pumpAndSettle();
    expect(named('Dial'), findsOneWidget);

    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final page = tester.widget<PlayerLooksPage>(find.byType(PlayerLooksPage));
    expect(page.kind, LookKind.lock);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }, variant: _android);

  testWidgets('without the permission it is asked for first', (tester) async {
    final phone = _Phone();
    final container = await _pump(tester, phone: phone);
    LockPlayerLook look() => container.read(settingsProvider).lockPlayer;

    await _tap(tester, 'Show on the lock screen');
    expect(find.text('Let Mornye show on the lock screen?'), findsOneWidget);
    await _tap(tester, 'Cancel');
    expect(look().enabled, isFalse);
    expect(phone.asked, isEmpty);

    await _tap(tester, 'Show on the lock screen');
    await _tap(tester, 'Open Settings');
    expect(look().enabled, isTrue);
    expect(phone.asked, contains('askPermission'));
    expect(find.text('Permission needed'), findsOneWidget);

    // Back from Android's page with the permission.
    phone.allowed = true;
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Permission needed'), findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: _android);

  testWidgets('a maker with its own permission gets a row for it', (
    tester,
  ) async {
    final phone = _Phone(allowed: true, maker: true);
    await _pump(
      tester,
      phone: phone,
      look: const LockPlayerLook(enabled: true),
    );
    await _tap(tester, 'Allow “Show on lock screen”');
    expect(phone.asked, contains('appInfo'));
  }, variant: _android);

  testWidgets('the search knows the page only where it is', (tester) async {
    final l10n = lookupAppLocalizations(const Locale('en'));
    List<String> titles({bool player = true}) => [
      for (final entry in SettingsSearchCatalog(
        l10n,
        builtInPlayer: player,
      ).lockPlayer)
        entry.title,
    ];
    addTearDown(() => debugDesktopPlatformOverride = null);
    debugDesktopPlatformOverride = false;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final phone = titles();
    final external = titles(player: false);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final iphone = titles();
    debugDesktopPlatformOverride = true;
    final computer = titles();
    debugDefaultTargetPlatformOverride = null;
    expect(phone, contains('Skip by swiping'));
    expect(external, isEmpty);
    expect(iphone, isEmpty);
    expect(computer, contains('Show after'));
    expect(computer, isNot(contains('Skip by swiping')));
  });
}
