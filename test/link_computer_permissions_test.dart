import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/link_computer_permissions_page.dart';
import 'package:mornye/services/app_navigation_service.dart';
import 'package:mornye/services/link/client/link_client_store.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/features/link_computer_permissions.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/link/link_refusal_notices.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'support/counting_list.dart';
import 'support/link_desktop_fakes.dart';
import 'support/link_fakes.dart';

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

/// Preferences that keep nothing written.
class _Refusing extends InMemorySharedPreferencesStore {
  _Refusing() : super.empty();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}

final _l10n = lookupAppLocalizations(const Locale('en'));

void main() {
  group('the saved choices', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    ProviderContainer phone() {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      return container;
    }

    test('single permission checks agree with all saved combinations', () {
      final permissions = LinkPermission.values;
      for (var mask = 0; mask < 1 << permissions.length; mask++) {
        final choices = LinkComputerPermissions(
          loaded: true,
          stored: {
            'host': [
              for (final p in permissions)
                if (mask & (1 << p.index) != 0) p.wire,
              'future',
            ],
          },
        );
        final granted = choices.grantedTo('host');
        expect(
          permissions.where((p) => choices.allows('host', p)).toSet(),
          granted,
        );
      }
      const choices = LinkComputerPermissions(
        loaded: true,
        unreadable: {'broken'},
      );
      for (final host in ['unknown', 'broken']) {
        for (final phone in [true, false]) {
          expect(
            permissions
                .where((p) => choices.allows(host, p, phoneHost: phone))
                .toSet(),
            choices.grantedTo(host, phoneHost: phone),
          );
        }
      }
    });

    test('checking a sync page only reads the choice it needs', () {
      final names = CountingList([
        'collections',
        'settings',
        'future',
        'catalog',
        'stream',
      ]);
      final choices = LinkComputerPermissions(
        loaded: true,
        stored: {'host': names},
      );
      for (var i = 0; i < 100; i++) {
        expect(choices.allows('host', LinkPermission.collections), isTrue);
      }
      expect(names.reads, 100);
    });

    test('a computer without a choice may do everything once read', () async {
      final container = phone();
      final computers = container.read(linkComputerPermissionsProvider);
      // Nothing passes before the choices are read.
      expect(computers.allows('server-1', LinkPermission.player), isFalse);
      await container
          .read(linkComputerPermissionsProvider.notifier)
          .ensureLoaded();
      final loaded = container.read(linkComputerPermissionsProvider);
      expect(loaded.grantedTo('server-1'), LinkPermission.all);
      expect(loaded.limited('server-1'), isFalse);
    });

    test('one computer\'s choice leaves the others alone and lasts', () async {
      SharedPreferences.setMockInitialValues({
        LinkComputerPermissionsNotifier.prefsKey: jsonEncode({
          'server-1': ['player', 'later'],
        }),
      });
      final container = phone();
      final notifier = container.read(linkComputerPermissionsProvider.notifier);
      await notifier.set('server-1', {
        LinkPermission.player,
        LinkPermission.stream,
      });
      final computers = container.read(linkComputerPermissionsProvider);
      // Playing this phone's songs waits for showing them.
      expect(computers.grantedTo('server-1'), {LinkPermission.player});
      expect(computers.chosenFor('server-1'), {
        LinkPermission.player,
        LinkPermission.stream,
      });
      expect(computers.limited('server-1'), isTrue);
      expect(computers.grantedTo('server-2'), LinkPermission.all);

      final prefs = await SharedPreferences.getInstance();
      expect(
        jsonDecode(prefs.getString(LinkComputerPermissionsNotifier.prefsKey)!),
        {
          'server-1': ['player', 'stream', 'later'],
        },
      );
      final again = phone();
      await again.read(linkComputerPermissionsProvider.notifier).ensureLoaded();
      expect(
        again.read(linkComputerPermissionsProvider).chosenFor('server-1'),
        {LinkPermission.player, LinkPermission.stream},
      );
    });

    test('a damaged entry narrows only its own computer to nothing, and a '
        'save keeps it', () async {
      SharedPreferences.setMockInitialValues({
        LinkComputerPermissionsNotifier.prefsKey: jsonEncode({
          'server-1': ['player', 7],
          'server-2': 'player',
          'server-3': ['catalog'],
        }),
      });
      final container = phone();
      final notifier = container.read(linkComputerPermissionsProvider.notifier);
      await notifier.ensureLoaded();
      final computers = container.read(linkComputerPermissionsProvider);
      for (final serverId in ['server-1', 'server-2']) {
        expect(computers.grantedTo(serverId), isEmpty, reason: serverId);
        expect(computers.unreadableFor(serverId), isTrue, reason: serverId);
        expect(computers.limited(serverId), isTrue, reason: serverId);
      }
      expect(computers.grantedTo('server-3'), {LinkPermission.catalog});
      expect(computers.unreadableFor('server-3'), isFalse);
      expect(computers.grantedTo('server-4'), LinkPermission.all);

      await notifier.setOne('server-3', LinkPermission.player, allowed: true);
      final prefs = await SharedPreferences.getInstance();
      expect(
        jsonDecode(prefs.getString(LinkComputerPermissionsNotifier.prefsKey)!),
        {
          'server-1': ['player', 7],
          'server-2': 'player',
          'server-3': ['player', 'catalog'],
        },
      );

      // Set again, it reads like any other.
      await notifier.setOne('server-2', LinkPermission.player, allowed: true);
      final fixed = container.read(linkComputerPermissionsProvider);
      expect(fixed.unreadableFor('server-2'), isFalse);
      expect(fixed.grantedTo('server-2'), {LinkPermission.player});
      expect(fixed.unreadableFor('server-1'), isTrue);
    });

    test('choices that cannot be read at all narrow the computers paired then '
        'until each is set; one paired later may do everything', () async {
      SharedPreferences.setMockInitialValues({
        LinkComputerPermissionsNotifier.prefsKey: '{"server-1": ["pla',
        LinkClientStore.serversKey: jsonEncode([
          linkTestServer.toJson(),
          const LinkServerRecord(
            serverId: 'server-2',
            name: 'Office PC',
            connectionId: 'conn-2',
            address: 'https://192.0.2.20:8443',
            fingerprint: 'ef:01',
          ).toJson(),
        ]),
      });
      final container = phone();
      final notifier = container.read(linkComputerPermissionsProvider.notifier);
      await notifier.ensureLoaded();
      final computers = container.read(linkComputerPermissionsProvider);
      for (final serverId in [linkTestServer.serverId, 'server-2']) {
        expect(computers.grantedTo(serverId), isEmpty, reason: serverId);
        expect(computers.unreadableFor(serverId), isTrue, reason: serverId);
      }
      expect(computers.grantedTo('server-3'), LinkPermission.all);
      expect(computers.unreadableFor('server-3'), isFalse);
      // In place of what could not be read, one entry for each.
      final prefs = await SharedPreferences.getInstance();
      expect(
        jsonDecode(prefs.getString(LinkComputerPermissionsNotifier.prefsKey)!),
        {
          linkTestServer.serverId: {'setAgain': true},
          'server-2': {'setAgain': true},
        },
      );

      await notifier.set(linkTestServer.serverId, LinkPermission.all);
      final again = phone();
      await again.read(linkComputerPermissionsProvider.notifier).ensureLoaded();
      final read = again.read(linkComputerPermissionsProvider);
      expect(read.grantedTo(linkTestServer.serverId), LinkPermission.all);
      expect(read.unreadableFor(linkTestServer.serverId), isFalse);
      expect(read.grantedTo('server-2'), isEmpty);
      expect(read.unreadableFor('server-2'), isTrue);
      // Paired after the loss, it starts like any new computer.
      expect(read.grantedTo('server-3'), LinkPermission.all);
    });

    test('changes go one after another, each from the one before', () async {
      final container = phone();
      final notifier = container.read(linkComputerPermissionsProvider.notifier);
      await Future.wait([
        notifier.setOne('server-1', LinkPermission.player, allowed: false),
        notifier.setOne('server-1', LinkPermission.settings, allowed: false),
      ]);
      expect(
        container.read(linkComputerPermissionsProvider).chosenFor('server-1'),
        LinkPermission.all.difference({
          LinkPermission.player,
          LinkPermission.settings,
        }),
      );
    });
  });

  group('the page', () {
    late ProviderContainer container;

    Future<void> pumpPage(
      WidgetTester tester, {
      required bool mornye,
      LinkComputerPermissions initial = const LinkComputerPermissions(
        loaded: true,
      ),
      LinkServerRecord server = linkTestServer,
    }) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(600, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            linkComputerPermissionsProvider.overrideWith(
              () => LinkComputerPermissionsNotifier(initial: initial),
            ),
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.light)
                : AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: MornyeSettingsTheme(
              child: LinkComputerPermissionsPage(server: server),
            ),
          ),
        ),
      );
      await tester.pump();
      container = ProviderScope.containerOf(
        tester.element(find.byType(LinkComputerPermissionsPage)),
      );
    }

    Finder switchOf(LinkPermission permission) =>
        find.byKey(LinkComputerPermissionsPage.switchKey(permission));

    SettingsSwitchItem item(WidgetTester tester, LinkPermission permission) =>
        tester.widget<SettingsSwitchItem>(switchOf(permission));

    /// The rows of a host that lists no devices: other phones reach none.
    final rows = LinkPermission.all.difference({LinkPermission.relay});

    Set<LinkPermission> shown(WidgetTester tester) => {
      for (final permission in LinkPermission.values)
        if (switchOf(permission).evaluate().isNotEmpty &&
            item(tester, permission).value)
          permission,
    };

    Set<LinkPermission> usable(WidgetTester tester) => {
      for (final permission in LinkPermission.values)
        if (switchOf(permission).evaluate().isNotEmpty &&
            item(tester, permission).enabled)
          permission,
    };

    for (final mornye in [false, true]) {
      final style = mornye ? 'Mornye' : 'Material';

      testWidgets('$style: groups what the computer may do here', (
        tester,
      ) async {
        await pumpPage(tester, mornye: mornye);
        for (final heading in [
          _l10n.linkPermissionsSectionPlayback,
          _l10n.linkComputerPermissionsSectionSongs,
          _l10n.linkPermissionsSectionSync,
        ]) {
          expect(find.text(heading), findsOneWidget, reason: heading);
        }
        expect(
          find.text(_l10n.linkComputerPermissionsIntro('Studio PC')),
          findsOneWidget,
        );
        expect(shown(tester), rows);
        expect(switchOf(LinkPermission.relay), findsNothing);
        expect(
          item(tester, LinkPermission.player).subtitle,
          _l10n.linkComputerPermissionPlayerSubtitle('Studio PC'),
        );
      });

      testWidgets('$style: a host that lists its devices asks whether other '
          'phones may reach this one: yes on a computer, no on a phone', (
        tester,
      ) async {
        for (final (platform, on) in [('macos', true), ('android', false)]) {
          await pumpPage(
            tester,
            mornye: mornye,
            server: linkTestServer.copyWith(
              platform: platform,
              features: const [LinkHostFeatures.connectDevices],
            ),
          );
          expect(
            item(tester, LinkPermission.player).subtitle,
            _l10n.linkComputerPermissionPlayerSubtitle('Studio PC'),
          );
          expect(
            item(tester, LinkPermission.relay).title,
            _l10n.linkComputerPermissionRelayTitle,
          );
          expect(
            item(tester, LinkPermission.relay).subtitle,
            _l10n.linkComputerPermissionRelaySubtitle('Studio PC'),
          );
          expect(
            item(tester, LinkPermission.relay).value,
            on,
            reason: platform,
          );
          final allows = container
              .read(linkComputerPermissionsProvider)
              .allows(
                linkTestServer.serverId,
                LinkPermission.relay,
                phoneHost: platform == 'android',
              );
          expect(allows, on, reason: platform);

          // It needs the player switch.
          await tester.tap(switchOf(LinkPermission.player));
          await tester.pump();
          expect(item(tester, LinkPermission.relay).enabled, isFalse);
          await tester.tap(switchOf(LinkPermission.player));
          await tester.pump();
          await tester.pumpWidget(const SizedBox());
        }
      });

      testWidgets('$style: what needs a switch that is off shows off', (
        tester,
      ) async {
        await pumpPage(tester, mornye: mornye);
        await tester.tap(switchOf(LinkPermission.catalog));
        await tester.pump();
        final computers = container.read(linkComputerPermissionsProvider);
        expect(
          computers.chosenFor(linkTestServer.serverId),
          LinkPermission.all.difference({LinkPermission.catalog}),
        );
        expect(
          shown(tester),
          rows.difference({
            LinkPermission.catalog,
            LinkPermission.stream,
            LinkPermission.files,
          }),
        );
        expect(
          usable(tester),
          rows.difference({LinkPermission.stream, LinkPermission.files}),
        );
        final needs = _l10n.linkPermissionNeeds(
          _l10n.linkComputerPermissionCatalogTitle,
        );
        expect(find.textContaining(needs), findsNWidgets(2));

        // Back on, the choices made with it come back.
        await tester.tap(switchOf(LinkPermission.catalog));
        await tester.pump();
        expect(shown(tester), rows);
        expect(
          container
              .read(linkComputerPermissionsProvider)
              .grantedTo('another-computer'),
          LinkPermission.all,
        );
      });

      testWidgets('$style: choices that could not be read say so', (
        tester,
      ) async {
        await pumpPage(
          tester,
          mornye: mornye,
          initial: LinkComputerPermissions(
            loaded: true,
            unreadable: {linkTestServer.serverId},
          ),
        );
        expect(
          find.textContaining(
            _l10n.linkComputerPermissionsUnreadable('Studio PC'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(LinkComputerPermissionsPage.unreadableKey),
          findsOneWidget,
        );
        expect(shown(tester), isEmpty);

        await tester.tap(switchOf(LinkPermission.player));
        await tester.pump();
        expect(shown(tester), {LinkPermission.player});
        expect(
          find.byKey(LinkComputerPermissionsPage.unreadableKey),
          findsNothing,
        );
      });
    }

    testWidgets('a change that was not saved goes back and says so', (
      tester,
    ) async {
      await pumpPage(tester, mornye: false);
      SharedPreferencesStorePlatform.instance = _Refusing();
      addTearDown(() => SharedPreferences.setMockInitialValues({}));
      await tester.tap(switchOf(LinkPermission.player));
      await tester.pump();
      await tester.pump();
      expect(shown(tester), rows);
      expect(
        container
            .read(linkComputerPermissionsProvider)
            .grantedTo(linkTestServer.serverId),
        LinkPermission.all,
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.text(_l10n.linkComputerPermissionsNotSaved('Studio PC')),
        findsOneWidget,
      );
    });
  });

  group('on the computer', () {
    late FakeLinkBackend backend;

    setUp(() {
      debugDesktopPlatformOverride = true;
      backend = FakeLinkBackend()
        ..deviceList = [
          LinkPairedDevice(
            deviceId: 'p1',
            name: 'Pixel',
            platform: 'android',
            permissions: LinkPermission.all,
          ),
        ];
    });

    tearDown(() => debugDesktopPlatformOverride = null);

    Future<void> pumpComputer(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        linkDesktopEnabledKey: true,
        linkDesktopNameKey: 'Studio',
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: linkHostOverrides(
            backend: backend,
            player: FakeLinkPlayer(),
          ),
          child: Consumer(
            builder: (context, ref, _) {
              ref.listen(linkDesktopHostProvider, (_, _) {});
              ref.listen(linkRefusalNoticesProvider, (_, _) {});
              return MaterialApp(
                navigatorKey: AppNavigationService.rootNavigatorKey,
                theme: AppTheme.light(),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: const Scaffold(body: SizedBox()),
              );
            },
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump();
      }
    }

    void hideNotice(WidgetTester tester) => ScaffoldMessenger.of(
      tester.element(find.byType(Scaffold)),
    ).hideCurrentSnackBar();

    testWidgets('names it does not know share one quiet time, and its own '
        'refusal names this device', (tester) async {
      await pumpComputer(tester);
      Map<String, dynamic> refused(String permission) => {
        'type': LinkPermissionMessages.refused,
        'about': LinkMessageTypes.command,
        'permission': permission,
      };
      backend
        ..message('p1', refused('made_up'))
        ..message('p1', refused('another_made_up'))
        ..message('p1', {
          'type': LinkMessageTypes.filesFailed,
          'name': 'a.flac',
          'reason': linkHostForbiddenCode,
          'permission': 'transfers',
        });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(_l10n.linkRefusedOther('Pixel')), findsOneWidget);

      hideNotice(tester);
      await tester.pump(const Duration(seconds: 1));
      // Not the phone's choice: this computer's own.
      expect(
        find.text(_l10n.linkRefusedHereTransfers('Pixel')),
        findsOneWidget,
      );
      expect(find.text(_l10n.linkRefusedTransfers('Pixel')), findsNothing);

      hideNotice(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(_l10n.linkRefusedOther('Pixel')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('a phone\'s refusal is said once, in plain words', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        linkDesktopEnabledKey: true,
        linkDesktopNameKey: 'Studio',
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: linkHostOverrides(
            backend: backend,
            player: FakeLinkPlayer(),
          ),
          child: Consumer(
            builder: (context, ref, _) {
              ref.listen(linkDesktopHostProvider, (_, _) {});
              ref.listen(linkRefusalNoticesProvider, (_, _) {});
              return MaterialApp(
                navigatorKey: AppNavigationService.rootNavigatorKey,
                theme: AppTheme.light(),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: const Scaffold(body: SizedBox()),
              );
            },
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump();
      }
      final refused = {
        'type': LinkPermissionMessages.refused,
        'about': LinkMessageTypes.command,
        'permission': 'player',
      };
      backend
        ..message('p1', refused)
        ..message('p1', refused);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final words = _l10n.linkRefusedPlayer('Pixel');
      expect(find.text(words), findsOneWidget);

      // The repeat waits behind it in no queue.
      ScaffoldMessenger.of(
        tester.element(find.byType(Scaffold)),
      ).hideCurrentSnackBar();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(words), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });
}
