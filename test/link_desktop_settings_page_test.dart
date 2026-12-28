import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/link_desktop_settings_page.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/desktop/link_firewall_settings.dart';
import 'package:mornye/services/link/link_pairing_code.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/beta_badge.dart';
import 'package:mornye/widgets/link/link_pairing_qr.dart';
import 'package:mornye/widgets/link/link_transfers_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_desktop_fakes.dart';
import 'support/tooltip_finder.dart';

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

void main() {
  late FakeLinkBackend backend;

  setUp(() {
    debugDesktopPlatformOverride = true;
    backend = FakeLinkBackend();
  });

  tearDown(() => debugDesktopPlatformOverride = null);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> pumpPage(
    WidgetTester tester, {
    bool mornye = false,
    bool enabled = true,
    bool pushed = false,
    Locale? locale,
    bool? trustNetwork,
    List<String>? trustedSubnets,
    Future<bool> Function()? openFirewall,
  }) async {
    SharedPreferences.setMockInitialValues({
      linkDesktopEnabledKey: enabled,
      linkDesktopNameKey: 'Studio',
      linkDesktopTrustNetworkKey: ?trustNetwork,
      linkDesktopTrustedSubnetsKey: ?trustedSubnets,
    });
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          linkFirewallSettingsProvider.overrideWithValue(openFirewall),
          ...linkHostOverrides(backend: backend, player: FakeLinkPlayer()),
        ],
        child: MaterialApp(
          theme: mornye
              ? MornyeTheme.build(Brightness.light)
              : AppTheme.light(),
          locale: locale,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          // Pushed over a root page, as in the app, so a stray pop shows.
          initialRoute: pushed ? '/link' : '/',
          routes: {
            '/': (_) =>
                pushed ? const SizedBox() : const LinkDesktopSettingsPage(),
            '/link': (_) => const LinkDesktopSettingsPage(),
          },
        ),
      ),
    );
    await settle(tester);
  }

  Finder pin() => find.byKey(const ValueKey('link-pairing-pin'));

  testWidgets(
    'Ukrainian desktop sharing uses the localized heading and switch',
    (tester) async {
      const locale = Locale('uk');
      await pumpPage(tester, locale: locale, enabled: false);
      final uk = lookupAppLocalizations(locale);
      expect(find.text(uk.linkDesktopSettingsTitle), findsWidgets);
      expect(find.text(uk.linkDesktopEnableTitle), findsOneWidget);
      expect(find.text(uk.linkDesktopEnableSubtitle), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    testWidgets('$style: Windows explains sharing once and keeps inline help', (
      tester,
    ) async {
      var opens = 0;
      final en = lookupAppLocalizations(const Locale('en'));
      await pumpPage(
        tester,
        mornye: mornye,
        enabled: false,
        openFirewall: () async {
          opens++;
          return false;
        },
      );
      final review = find.text(en.linkOpenFirewall);
      expect(review, findsNothing);
      await tester.tap(find.byKey(const ValueKey('link-enable')));
      await settle(tester);
      expect(find.text(en.linkWindowsFirewallHint), findsOneWidget);
      expect(find.text(en.linkWindowsFirewallTitle), findsOneWidget);
      expect(opens, 0);
      await tester.tap(find.text(en.dialogClose));
      await settle(tester);
      expect(opens, 0);
      expect(backend.running, isTrue);
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      expect(prefs.getBool(linkFirewallPromptShownKey), isTrue);
      for (final enabled in [false, true]) {
        await tester.tap(find.byKey(const ValueKey('link-enable')));
        await settle(tester);
        expect(backend.running, enabled);
        expect(find.text(en.linkWindowsFirewallTitle), findsNothing);
      }
      expect(opens, 0);
      await tester.tap(review);
      await settle(tester);
      expect(opens, 1);
      expect(find.text(en.linkFirewallOpenFailed), findsOneWidget);
    });

    testWidgets(
      '$style: a failed start defers the firewall dialog until retry',
      (tester) async {
        final en = lookupAppLocalizations(const Locale('en'));
        var opens = 0;
        backend.startError = StateError('Server could not start');
        await pumpPage(
          tester,
          mornye: mornye,
          enabled: false,
          openFirewall: () async {
            opens++;
            return true;
          },
        );
        await tester.tap(find.byKey(const ValueKey('link-enable')));
        await settle(tester);
        expect(find.text(en.linkWindowsFirewallTitle), findsNothing);
        backend.startError = null;
        await tester.tap(find.text(en.dialogRetry));
        await settle(tester);
        expect(find.text(en.linkWindowsFirewallTitle), findsOneWidget);
        expect(opens, 0);
        await tester.tap(
          find.descendant(
            of: find.byType(AppAlertDialog),
            matching: find.text(en.linkOpenFirewall),
          ),
        );
        await settle(tester);
        expect(opens, 1);
        expect(find.text(en.linkWindowsFirewallTitle), findsNothing);
        expect(find.text(en.linkOpenFirewall), findsOneWidget);
        expect(find.text(en.linkFirewallOpenFailed), findsNothing);
      },
    );

    testWidgets('$style: the switch starts the server and shows its status', (
      tester,
    ) async {
      await pumpPage(tester, mornye: mornye, enabled: false);
      expect(find.text('Share with Mornye on your phone'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('link-enable')),
          matching: find.byType(BetaBadge),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('link-firewall-hint')), findsNothing);
      expect(find.byKey(const ValueKey('link-pair')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('link-enable')));
      await settle(tester);

      expect(backend.calls, contains('start:Studio'));
      expect(find.byType(AppAlertDialog), findsNothing);
      expect(find.text('On, no phone connected'), findsOneWidget);
      expect(find.byKey(const ValueKey('link-firewall-hint')), findsOneWidget);
      expect(find.text('https://192.168.1.5:47710'), findsOneWidget);
      expect(find.text('ab12 cd34'), findsOneWidget);
      expect(find.text('0 songs shared'), findsOneWidget);
      expect(find.byKey(const ValueKey('link-pair')), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(linkDesktopEnabledKey), isTrue);

      await tester.tap(find.byKey(const ValueKey('link-enable')));
      await settle(tester);
      expect(backend.calls.last, 'devices');
      expect(backend.calls, contains('stop'));
      expect(find.byKey(const ValueKey('link-pair')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: the pairing dialog closes when a phone pairs', (
      tester,
    ) async {
      await pumpPage(tester, mornye: mornye, openFirewall: () async => true);
      expect(find.byKey(const ValueKey('link-firewall-hint')), findsOneWidget);
      expect(find.byType(AppAlertDialog), findsNothing);
      await tester.tap(find.byKey(const ValueKey('link-pair')));
      await settle(tester);

      expect(backend.calls, contains('beginPairing'));
      expect(pin(), findsOneWidget);
      expect(
        find.descendant(of: pin(), matching: find.text('123 456')),
        findsOneWidget,
      );
      final code = tester.widget<LinkPairingQr>(find.byType(LinkPairingQr));
      expect(LinkPairingCode.parse(code.text)!.secret, '0f' * 16);
      expect(find.bySemanticsLabel('Pairing code to scan'), findsOneWidget);
      // A low window scrolls it instead of cutting it off.
      tester.view.physicalSize = const Size(1200, 400);
      await settle(tester);
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(1200, 2400);
      await settle(tester);
      expect(
        find.text('Check that your phone shows security code ab12 cd34.'),
        findsOneWidget,
      );
      expect(
        find.textContaining(RegExp(r'The code expires in [45]:\d\d')),
        findsOneWidget,
      );

      backend.deviceList = [
        const LinkPairedDevice(
          deviceId: 'p1',
          name: 'Pixel',
          platform: 'android',
          connected: true,
        ),
      ];
      backend.pairingEvent(
        const LinkPairedEvent(
          deviceId: 'p1',
          name: 'Pixel',
          platform: 'android',
        ),
      );
      await settle(tester);

      expect(pin(), findsNothing);
      expect(find.text('Paired with Pixel'), findsOneWidget);
      expect(find.byKey(const ValueKey('link-firewall-hint')), findsNothing);
      expect(find.byKey(const ValueKey('link-device-p1')), findsOneWidget);
      expect(backend.calls, isNot(contains('endPairing')));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('cancelling the pairing dialog ends the window', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.byKey(const ValueKey('link-pair')));
    await settle(tester);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(pin(), findsNothing);
    expect(backend.calls, contains('endPairing'));
  });

  testWidgets('the end event after cancelling does not pop the page', (
    tester,
  ) async {
    await pumpPage(tester, pushed: true);
    await tester.tap(find.byKey(const ValueKey('link-pair')));
    await settle(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    // The server reports the cancelled window while the dialog animates out.
    backend.pairingEvent(
      const LinkPairingEndedEvent(LinkPairingEndReason.cancelled),
    );
    await settle(tester);
    expect(pin(), findsNothing);
    expect(find.byType(LinkDesktopSettingsPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an expired or exhausted window is reported', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.byKey(const ValueKey('link-pair')));
    await settle(tester);
    backend.pairingEvent(
      const LinkPairingEndedEvent(LinkPairingEndReason.expired),
    );
    await settle(tester);
    expect(pin(), findsNothing);
    expect(
      find.text('The code expired. Pair again to get a new one.'),
      findsOneWidget,
    );
    // Let the first message time out; the test app queues snackbars.
    await tester.pump(const Duration(seconds: 4));
    await settle(tester);

    await tester.tap(find.byKey(const ValueKey('link-pair')));
    await settle(tester);
    backend.pairingEvent(
      const LinkPairingEndedEvent(LinkPairingEndReason.attempts),
    );
    await settle(tester);
    expect(
      find.text('Too many wrong codes. Pair again to get a new one.'),
      findsOneWidget,
    );
  });

  testWidgets('the countdown closes the dialog when the code expires', (
    tester,
  ) async {
    backend.pairingWindow = LinkPairingWindow(
      pin: '654321',
      expiresMs: DateTime.now().millisecondsSinceEpoch + 2500,
      fingerprint: fakeFingerprint,
    );
    await pumpPage(tester);
    await tester.tap(find.byKey(const ValueKey('link-pair')));
    await settle(tester);
    expect(pin(), findsOneWidget);
    // Without an address on the network only the PIN is left.
    expect(find.byType(LinkPairingQr), findsNothing);
    // The countdown reads the wall clock; let it pass the expiry.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2600)),
    );
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(pin(), findsNothing);
    expect(
      find.text('The code expired. Pair again to get a new one.'),
      findsOneWidget,
    );
  });

  testWidgets('removing a device asks first', (tester) async {
    backend.deviceList = [
      const LinkPairedDevice(
        deviceId: 'p1',
        name: 'Pixel',
        platform: 'android',
        connected: true,
      ),
      const LinkPairedDevice(
        deviceId: 'app1',
        name: 'Desk player',
        platform: 'subsonic',
        lastSeenMs: 1700000000000,
      ),
    ];
    await pumpPage(tester);
    expect(find.text('Connected'), findsOneWidget);
    expect(find.textContaining('Subsonic app · Last seen'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('link-revoke-p1')));
    await settle(tester);
    expect(find.text('Remove Pixel?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(backend.calls, isNot(contains('revoke:p1')));

    await tester.tap(find.byKey(const ValueKey('link-revoke-p1')));
    await settle(tester);
    await tester.tap(find.text('Remove').last);
    await settle(tester);
    expect(backend.calls, contains('revoke:p1'));
    expect(find.byKey(const ValueKey('link-device-p1')), findsNothing);
    expect(find.text('Pixel removed'), findsOneWidget);
    expect(find.text('No phones paired yet'), findsOneWidget);
  });

  testWidgets('paired devices stay listed while the server is off', (
    tester,
  ) async {
    backend.deviceList = [
      const LinkPairedDevice(deviceId: 'p1', name: 'Pixel', platform: 'ios'),
    ];
    await pumpPage(tester, enabled: false);
    expect(find.byKey(const ValueKey('link-device-p1')), findsOneWidget);
    expect(find.byKey(const ValueKey('link-pair')), findsNothing);
    expect(find.byKey(const ValueKey('link-add-app')), findsNothing);
  });

  testWidgets('paired phones offer keeping their songs while disconnected', (
    tester,
  ) async {
    backend.deviceList = [
      const LinkPairedDevice(deviceId: 'p1', name: 'Pixel', platform: 'ios'),
    ];
    await pumpPage(tester);
    final toggle = find.byKey(const ValueKey('link-hide-disconnected'));
    expect(toggle, findsOneWidget);
    final container = ProviderScope.containerOf(tester.element(toggle));
    expect(container.read(settingsProvider).linkHideDisconnectedSongs, isTrue);

    await tester.tap(toggle);
    await tester.pump();
    expect(container.read(settingsProvider).linkHideDisconnectedSongs, isFalse);
  });

  testWidgets('Trust this network is saved and sent to the server', (
    tester,
  ) async {
    await pumpPage(tester);
    final toggle = find.byKey(const ValueKey('link-trust-network'));
    expect(toggle, findsOneWidget);
    expect(find.text('Trust this network'), findsOneWidget);
    // Off by default, and the server is told so when it starts.
    expect(backend.trustNetwork, isFalse);
    final container = ProviderScope.containerOf(tester.element(toggle));
    expect(container.read(linkDesktopHostProvider).trustNetwork, isFalse);

    // Turning it on remembers the network the computer is on now.
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await settle(tester);
    expect(container.read(linkDesktopHostProvider).trustNetwork, isTrue);
    expect(backend.trustNetwork, isTrue);
    expect(backend.trustedSubnets, ['192.168.1.0/24']);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(linkDesktopTrustNetworkKey), isTrue);
    expect(prefs.getStringList(linkDesktopTrustedSubnetsKey), [
      '192.168.1.0/24',
    ]);

    await tester.tap(toggle);
    await settle(tester);
    expect(backend.trustNetwork, isFalse);
    expect(backend.trustedSubnets, isEmpty);
    expect(prefs.getBool(linkDesktopTrustNetworkKey), isFalse);
    expect(prefs.getStringList(linkDesktopTrustedSubnetsKey), isNull);

    // On again on another network, the new one replaces the old.
    backend.hostSubnets = const ['10.0.0.0/24'];
    await tester.tap(toggle);
    await settle(tester);
    expect(prefs.getStringList(linkDesktopTrustedSubnetsKey), ['10.0.0.0/24']);
  });

  testWidgets('a saved Trust this network applies when the server starts', (
    tester,
  ) async {
    backend.hostSubnets = const ['10.0.0.0/24'];
    await pumpPage(
      tester,
      trustNetwork: true,
      trustedSubnets: const ['192.168.1.0/24'],
    );
    expect(backend.trustNetwork, isTrue);
    // The remembered network, not the one the computer is on now.
    expect(backend.trustedSubnets, ['192.168.1.0/24']);
    final toggle = find.byKey(const ValueKey('link-trust-network'));
    final container = ProviderScope.containerOf(tester.element(toggle));
    expect(container.read(linkDesktopHostProvider).trustNetwork, isTrue);
  });

  testWidgets('Trust this network without a remembered network stays off', (
    tester,
  ) async {
    await pumpPage(tester, trustNetwork: true);
    expect(backend.trustNetwork, isFalse);
    final toggle = find.byKey(const ValueKey('link-trust-network'));
    final container = ProviderScope.containerOf(tester.element(toggle));
    expect(container.read(linkDesktopHostProvider).trustNetwork, isFalse);
  });

  for (final mornye in [false, true]) {
    testWidgets(
      '${mornye ? 'Mornye' : 'Material'}: a Transfers row follows paired phones',
      (tester) async {
        final row = find.byKey(const ValueKey('link-transfers-row'));
        await pumpPage(tester, mornye: mornye);
        expect(row, findsNothing);
        // A fresh scope loads the paired phones again.
        await tester.pumpWidget(const SizedBox());

        backend.deviceList = [
          const LinkPairedDevice(
            deviceId: 'p1',
            name: 'Pixel',
            platform: 'ios',
          ),
        ];
        await pumpPage(tester, mornye: mornye);
        expect(row, findsOneWidget);
        expect(
          find.descendant(of: row, matching: find.text('No transfers yet')),
          findsOneWidget,
        );
        // Below the phones, in their group.
        expect(
          tester.getTopLeft(row).dy,
          greaterThan(
            tester.getTopLeft(find.byKey(const ValueKey('link-device-p1'))).dy,
          ),
        );

        await tester.tap(row);
        await settle(tester);
        expect(find.byType(LinkTransfersDialog), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('adds a Subsonic app and shows its key to copy', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpPage(tester);
    await tester.tap(find.byKey(const ValueKey('link-add-app')));
    await settle(tester);
    await tester.enterText(find.byType(EditableText), 'Desk player');
    await tester.pump();
    await tester.tap(find.text('Create key'));
    await settle(tester);

    expect(backend.calls, contains('createKey:Desk player'));
    expect(find.text('Connect Desk player'), findsOneWidget);
    expect(find.text('secret-key-1'), findsOneWidget);
    expect(find.text('mornye'), findsOneWidget);

    await tester.tap(findByTooltip('Copy Password or API key'));
    await settle(tester);
    expect(copied, ['secret-key-1']);
    expect(find.text('Copied to clipboard'), findsOneWidget);
  });
}
