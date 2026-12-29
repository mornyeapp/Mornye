import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/link_desktop_settings_page.dart';
import 'package:mornye/screens/settings/link_device_permissions_page.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/user_facing_error.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_desktop_fakes.dart';
import 'support/page_back.dart';

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

final _l10n = lookupAppLocalizations(const Locale('en'));

/// What this host's page shows: other phones reaching a phone is that
/// phone's own choice.
final _rows = LinkPermission.all.difference({LinkPermission.relay});

void main() {
  late FakeLinkBackend backend;

  setUp(() {
    debugDesktopPlatformOverride = true;
    backend = FakeLinkBackend()
      ..deviceList = [
        LinkPairedDevice(
          deviceId: 'p1',
          name: 'Pixel',
          platform: 'android',
          connected: true,
          permissions: LinkPermission.all,
        ),
        LinkPairedDevice(
          deviceId: 'p2',
          name: 'Tablet',
          platform: 'android',
          permissions: LinkPermission.all,
        ),
        LinkPairedDevice(
          deviceId: 'app1',
          name: 'Desk player',
          platform: 'subsonic',
          permissions: LinkPermission.all,
          subsonicOnly: true,
        ),
      ];
  });

  tearDown(() => debugDesktopPlatformOverride = null);

  /// Lets the host answer and a page slide finish.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump();
    }
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  Future<void> pumpApp(
    WidgetTester tester, {
    bool mornye = false,
    Widget home = const LinkDesktopSettingsPage(),
  }) async {
    SharedPreferences.setMockInitialValues({
      linkDesktopEnabledKey: true,
      linkDesktopNameKey: 'Studio',
    });
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          ...linkHostOverrides(backend: backend, player: FakeLinkPlayer()),
        ],
        child: MaterialApp(
          theme: mornye
              ? MornyeTheme.build(Brightness.light)
              : AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
        ),
      ),
    );
    await settle(tester);
  }

  Finder switchOf(LinkPermission permission) =>
      find.byKey(LinkDevicePermissionsPage.switchKey(permission));

  /// The permissions whose switches show on.
  Set<LinkPermission> shown(WidgetTester tester) => {
    for (final permission in LinkPermission.values)
      if (switchOf(permission).evaluate().isNotEmpty &&
          tester.widget<SettingsSwitchItem>(switchOf(permission)).value)
        permission,
  };

  /// The permissions whose switches can be used.
  Set<LinkPermission> usable(WidgetTester tester) => {
    for (final permission in LinkPermission.values)
      if (switchOf(permission).evaluate().isNotEmpty &&
          tester.widget<SettingsSwitchItem>(switchOf(permission)).enabled)
        permission,
  };

  /// What the server was told last. The page also asks for its addresses.
  String lastChoice() =>
      backend.calls.lastWhere((call) => call.startsWith('setPermissions'));

  Future<void> openDevice(WidgetTester tester, String deviceId) async {
    await tester.tap(find.byKey(ValueKey('link-device-$deviceId')));
    await settle(tester);
  }

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    testWidgets('$style: a phone row opens its permissions by group', (
      tester,
    ) async {
      await pumpApp(tester, mornye: mornye);
      await openDevice(tester, 'p1');
      expect(find.text(_l10n.linkPermissionsIntro('Pixel')), findsOneWidget);
      for (final heading in [
        _l10n.linkPermissionsSectionPlayback,
        _l10n.linkPermissionsSectionLibrary,
        _l10n.linkPermissionsSectionSync,
        _l10n.linkPermissionsSectionFiles,
      ]) {
        expect(find.text(heading), findsOneWidget, reason: heading);
      }
      for (final permission in _rows) {
        expect(switchOf(permission), findsOneWidget, reason: permission.wire);
      }
      expect(switchOf(LinkPermission.relay), findsNothing);
      expect(find.text(_l10n.linkPermissionPlayerTitle), findsOneWidget);
      expect(find.text(_l10n.linkPermissionPlayerSubtitle), findsOneWidget);
      expect(find.text(_l10n.linkPermissionFilesSubtitle), findsOneWidget);
      // Copying its songs needs both, so each says its songs leave too.
      for (final text in [
        _l10n.linkPermissionCatalogDeviceSubtitle,
        _l10n.linkPermissionStreamDeviceSubtitle,
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.byKey(LinkDevicePermissionsPage.removeKey), findsOneWidget);
      // Remove is red in its icon as in its label.
      final remove = tester.widget<SettingsItem>(
        find.byKey(LinkDevicePermissionsPage.removeKey),
      );
      expect(remove.iconColor, remove.titleColor);
    });

    testWidgets('$style: what needs a switch that is off shows off', (
      tester,
    ) async {
      await pumpApp(tester, mornye: mornye);
      await openDevice(tester, 'p1');
      await tester.tap(switchOf(LinkPermission.catalog));
      await settle(tester);
      // The other choices are kept; only the Library is turned off.
      expect(
        lastChoice(),
        'setPermissions:p1:[player, stream, transfers, collections, '
        'settings, files, relay]',
      );
      expect(shown(tester), {LinkPermission.player, LinkPermission.settings});
      expect(usable(tester), {
        LinkPermission.player,
        LinkPermission.catalog,
        LinkPermission.settings,
      });
      final needs = _l10n.linkPermissionNeeds(_l10n.linkPermissionCatalogTitle);
      // Play songs, Playlists and Change files wait for the Library; Copy
      // songs names the nearer switch.
      expect(find.textContaining(needs), findsNWidgets(3));
      expect(
        find.textContaining(
          _l10n.linkPermissionNeeds(_l10n.linkPermissionStreamTitle),
        ),
        findsOneWidget,
      );

      // A dimmed switch does nothing.
      await tester.tap(switchOf(LinkPermission.stream));
      await settle(tester);
      expect(
        backend.calls.where((c) => c.startsWith('setPermissions')),
        hasLength(1),
      );

      // The Library back on brings back what was chosen with it.
      await tester.tap(switchOf(LinkPermission.catalog));
      await settle(tester);
      expect(
        lastChoice(),
        'setPermissions:p1:${linkPermissionsToJson(LinkPermission.all)}',
      );
      expect(shown(tester), _rows);
      expect(usable(tester), _rows);

      // One step down the chain: Copy songs waits for Play songs.
      await tester.tap(switchOf(LinkPermission.stream));
      await settle(tester);
      expect(shown(tester), isNot(contains(LinkPermission.transfers)));
      await tester.tap(switchOf(LinkPermission.stream));
      await settle(tester);
      expect(shown(tester), _rows);
    });
  }

  testWidgets('quick changes go one after another and show what the host '
      'kept', (tester) async {
    await pumpApp(tester);
    await openDevice(tester, 'p1');
    final gate = backend.permissionsGate = Completer<void>();
    // The host keeps no file changes for this phone, whatever it is sent.
    backend.keptPermissions = (chosen) =>
        {...chosen}..remove(LinkPermission.files);
    await tester.tap(switchOf(LinkPermission.player));
    await tester.pump();
    await tester.tap(switchOf(LinkPermission.settings));
    await tester.pump();
    // Nothing shows changed before the host answers.
    expect(shown(tester), _rows);

    backend.permissionsGate = null;
    gate.complete();
    await settle(tester);
    expect(backend.calls.where((c) => c.startsWith('setPermissions')), [
      'setPermissions:p1:[catalog, stream, transfers, collections, settings, '
          'files, relay]',
      // From what the host kept of the first, not from the page as built.
      'setPermissions:p1:[catalog, stream, transfers, collections, relay]',
    ]);
    expect(shown(tester), {
      LinkPermission.catalog,
      LinkPermission.stream,
      LinkPermission.transfers,
      LinkPermission.collections,
    });
  });

  testWidgets('a device list read before a change does not undo it', (
    tester,
  ) async {
    await pumpApp(tester);
    await openDevice(tester, 'p1');
    final gate = backend.devicesGate = Completer<void>();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(LinkDevicePermissionsPage)),
    );
    final host = container.read(linkDesktopHostProvider.notifier);
    int reads() => backend.calls.where((call) => call == 'devices').length;
    final before = reads();
    unawaited(host.refreshDevices());
    await tester.pump();
    await tester.tap(switchOf(LinkPermission.player));
    await settle(tester);
    expect(shown(tester), isNot(contains(LinkPermission.player)));

    gate.complete();
    await settle(tester);
    expect(shown(tester), isNot(contains(LinkPermission.player)));
    // The held list, the change's own read, and one more after the change.
    expect(reads(), before + 3);
  });

  testWidgets('a failed change keeps the switch and says why', (tester) async {
    await pumpApp(tester);
    await openDevice(tester, 'p1');
    const failure = LinkException('unavailable', 'The server is not running');
    backend.keptPermissions = (_) => throw failure;
    await tester.tap(switchOf(LinkPermission.player));
    await settle(tester);
    expect(shown(tester), _rows);
    expect(
      find.text(_l10n.snackbarError(userFacingErrorMessage(failure))),
      findsOneWidget,
    );

    // The next change still goes.
    backend.keptPermissions = null;
    await tester.tap(switchOf(LinkPermission.player));
    await settle(tester);
    expect(shown(tester), _rows.difference({LinkPermission.player}));
  });

  testWidgets('a choice waiting for its requirement shows off', (tester) async {
    // Saved by the host: Play songs chosen, the Library off.
    backend.deviceList = [
      backend.deviceList.first.withPermissions(const {
        LinkPermission.player,
        LinkPermission.stream,
      }),
      ...backend.deviceList.skip(1),
    ];
    await pumpApp(tester);
    await openDevice(tester, 'p1');
    expect(shown(tester), {LinkPermission.player});
    expect(usable(tester), {
      LinkPermission.player,
      LinkPermission.catalog,
      LinkPermission.settings,
    });
    await tester.tap(switchOf(LinkPermission.catalog));
    await settle(tester);
    expect(shown(tester), {
      LinkPermission.player,
      LinkPermission.catalog,
      LinkPermission.stream,
    });
  });

  testWidgets('a narrowed device says so in its row, the others do not', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.textContaining(_l10n.linkPermissionsLimited), findsNothing);
    await openDevice(tester, 'p1');
    await tester.tap(switchOf(LinkPermission.files));
    await settle(tester);
    await pageBack(tester);
    await settle(tester);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('link-device-p1')),
        matching: find.textContaining(_l10n.linkPermissionsLimited),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('link-device-p2')),
        matching: find.textContaining(_l10n.linkPermissionsLimited),
      ),
      findsNothing,
    );
  });

  testWidgets('Remove on the page asks, removes and goes back', (tester) async {
    await pumpApp(tester);
    await openDevice(tester, 'p1');
    await tester.tap(find.byKey(LinkDevicePermissionsPage.removeKey));
    await settle(tester);
    expect(find.text('Remove Pixel?'), findsOneWidget);
    await tester.tap(find.text('Remove').last);
    await settle(tester);
    expect(backend.calls, contains('revoke:p1'));
    expect(find.byType(LinkDevicePermissionsPage), findsNothing);
    expect(find.byKey(const ValueKey('link-device-p1')), findsNothing);
    expect(find.byKey(const ValueKey('link-device-p2')), findsOneWidget);
  });

  testWidgets('a Subsonic app shows only what the Subsonic API can do', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('link-device-app1')),
      300,
    );
    await openDevice(tester, 'app1');
    expect(
      find.textContaining(_l10n.linkPermissionsSubsonicOnly),
      findsOneWidget,
    );
    for (final permission in [
      LinkPermission.catalog,
      LinkPermission.stream,
      LinkPermission.collections,
      LinkPermission.player,
    ]) {
      expect(switchOf(permission), findsOneWidget, reason: permission.wire);
    }
    for (final permission in [
      LinkPermission.transfers,
      LinkPermission.settings,
      LinkPermission.files,
    ]) {
      expect(switchOf(permission), findsNothing, reason: permission.wire);
    }
    expect(find.text(_l10n.linkPermissionPlayQueueTitle), findsOneWidget);
    expect(
      find.text(_l10n.linkPermissionCollectionsAppSubtitle),
      findsOneWidget,
    );
  });

  testWidgets('a phone shared with other phones has no files to give', (
    tester,
  ) async {
    await pumpApp(
      tester,
      mornye: true,
      home: const LinkDevicePermissionsPage(deviceId: 'p1', phone: true),
    );
    expect(switchOf(LinkPermission.player), findsOneWidget);
    expect(switchOf(LinkPermission.files), findsNothing);
    expect(find.text(_l10n.linkPermissionsSectionFiles), findsNothing);
    expect(
      find.text(_l10n.linkPermissionTransfersPhoneSubtitle),
      findsOneWidget,
    );
  });
}
