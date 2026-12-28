import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/screens/settings/link_computer_permissions_page.dart';
import 'package:mornye/screens/settings/link_desktop_settings_page.dart';
import 'package:mornye/screens/settings/link_pairing_dialogs.dart';
import 'package:mornye/screens/settings/link_phone_host_section.dart';
import 'package:mornye/screens/settings/link_settings_page.dart';
import 'package:mornye/services/code_scanner.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/client/link_client_pairing.dart';
import 'package:mornye/services/link/client/link_client_store.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/features/link_computer_permissions.dart';
import 'package:mornye/services/link/features/link_metadata_update.dart';
import 'package:mornye/services/link/features/link_phone_features.dart';
import 'package:mornye/services/link/features/link_phone_options.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_pairing_code.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/link_transfers.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/link/link_metadata_update_page.dart';
import 'package:mornye/widgets/link/link_row_action.dart';
import 'package:mornye/widgets/link/link_transfer_tile.dart';
import 'package:mornye/widgets/link/link_transfers_view.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_client_fakes.dart';
import 'support/link_desktop_fakes.dart';
import 'support/pump_frames.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));

Widget _app(Widget home, {bool mornye = false}) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: mornye ? MornyeTheme.build(Brightness.light) : null,
  home: home,
);

class _Scanner implements CodeScanner {
  /// What the next scans answer: a text, null, or an error to throw.
  final answers = <Object?>[];

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<String?> scan({required String hint, required String close}) async {
    final answer = answers.removeAt(0);
    if (answer is Exception) throw answer;
    return answer as String?;
  }
}

/// Opens [dialog] from a button and keeps what it popped in [results]. The
/// Mornye dialog chrome reads providers, hence the scope.
Widget _dialogHost(
  Widget dialog,
  List<Object?> results, {
  bool mornye = false,
}) => ProviderScope(
  child: _app(
    mornye: mornye,
    Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () async => results.add(
              await showAppDialog<Object?>(
                context: context,
                builder: (_) => dialog,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ),
);

Future<void> _settle(WidgetTester tester) async {
  // Spinners never settle; pump past the dialog and snack bar transitions.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  group('PIN dialog', () {
    for (final mornye in [false, true]) {
      final style = mornye ? 'Mornye' : 'Material';

      testWidgets('$style: enables Pair at six digits and shows errors', (
        tester,
      ) async {
        final pins = <String>[];
        final answers = [LinkPairingError.badPin, null];
        final results = <Object?>[];
        await tester.pumpWidget(
          _dialogHost(
            LinkPinDialog(
              serverName: 'Studio PC',
              shortFingerprint: 'ab12cd34',
              pairingOpen: true,
              onSubmit: (pin) async {
                pins.add(pin);
                return answers.removeAt(0);
              },
            ),
            results,
            mornye: mornye,
          ),
        );
        await tester.tap(find.text('open'));
        await _settle(tester);
        expect(find.text(_l10n.linkPinTitle('Studio PC')), findsOneWidget);
        expect(find.text(_l10n.linkPinCode('ab12cd34')), findsOneWidget);
        expect(find.text(_l10n.linkPinNotOpen), findsNothing);

        final field = find.byKey(LinkPinDialog.fieldKey);
        await tester.enterText(field, 'ab12');
        await tester.pump();
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .controller
              .text,
          '12',
        );
        await tester.tap(find.text(_l10n.linkPair));
        await tester.pump();
        expect(pins, isEmpty);

        await tester.enterText(field, '1234567');
        await tester.pump();
        await tester.tap(find.text(_l10n.linkPair));
        await _settle(tester);
        expect(pins, ['123456']);
        expect(find.text(_l10n.linkErrorBadPin), findsOneWidget);
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .controller
              .text,
          isEmpty,
        );

        await tester.enterText(field, '654321');
        await tester.pump();
        await tester.tap(find.text(_l10n.linkPair));
        await _settle(tester);
        expect(pins, ['123456', '654321']);
        expect(results, [true]);
        expect(find.byType(LinkPinDialog), findsNothing);
      });
    }

    testWidgets('says when the computer is not ready to pair', (tester) async {
      final results = <Object?>[];
      await tester.pumpWidget(
        _dialogHost(
          LinkPinDialog(
            serverName: 'Studio PC',
            shortFingerprint: 'ab12cd34',
            pairingOpen: false,
            onSubmit: (_) async => LinkPairingError.pairingClosed,
          ),
          results,
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester);
      expect(find.text(_l10n.linkPinNotOpen), findsOneWidget);
      await tester.enterText(find.byKey(LinkPinDialog.fieldKey), '123456');
      await tester.pump();
      await tester.tap(find.text(_l10n.linkPair));
      await _settle(tester);
      expect(find.text(_l10n.linkErrorPairingClosed), findsOneWidget);
      await tester.tap(find.text(_l10n.dialogCancel));
      await _settle(tester);
      expect(results, [false]);
    });

    test('every pairing error has its own message', () {
      final messages = {
        for (final error in LinkPairingError.values)
          error: linkPairingErrorMessage(_l10n, error),
      };
      expect(messages.values.every((m) => m.isNotEmpty), isTrue);
      expect(
        messages.values.toSet(),
        hasLength(LinkPairingError.values.length),
      );
      expect(
        messages[LinkPairingError.tooManyAttempts],
        _l10n.linkErrorTooManyAttempts,
      );
      expect(
        messages[LinkPairingError.certificateMismatch],
        _l10n.linkErrorCertificate,
      );
    });
  });

  group('manual address', () {
    test('accepts hosts, host:port, URLs and IPv6', () {
      expect(linkParseManualAddress(' 192.168.1.20 ', '47710'), (
        host: '192.168.1.20',
        port: 47710,
      ));
      expect(linkParseManualAddress('studio.local:5000', '47710'), (
        host: 'studio.local',
        port: 5000,
      ));
      expect(linkParseManualAddress('https://10.0.0.2:47711/mornye', '1'), (
        host: '10.0.0.2',
        port: 47711,
      ));
      expect(linkParseManualAddress('[fe80::2]:47712', '1'), (
        host: 'fe80::2',
        port: 47712,
      ));
      expect(linkParseManualAddress('fe80::2', '47710'), (
        host: 'fe80::2',
        port: 47710,
      ));
    });

    test('refuses what is not an address', () {
      for (final (host, port) in [
        ('', '47710'),
        ('10.0.0.2', ''),
        ('10.0.0.2', '0'),
        ('10.0.0.2', '70000'),
        ('my computer', '47710'),
        ('user@10.0.0.2', '47710'),
        ('not:an:address', '47710'),
      ]) {
        expect(linkParseManualAddress(host, port), isNull, reason: host);
      }
    });

    for (final mornye in [false, true]) {
      testWidgets('${mornye ? 'Mornye' : 'Material'}: dialog checks input', (
        tester,
      ) async {
        final results = <Object?>[];
        await tester.pumpWidget(
          _dialogHost(const LinkManualAddDialog(), results, mornye: mornye),
        );
        await tester.tap(find.text('open'));
        await _settle(tester);
        await tester.enterText(
          find.byKey(LinkManualAddDialog.hostKey),
          'my computer',
        );
        await tester.tap(find.text(_l10n.linkContinue));
        await tester.pump();
        expect(find.text(_l10n.linkErrorInvalidAddress), findsOneWidget);

        await tester.enterText(
          find.byKey(LinkManualAddDialog.hostKey),
          '10.0.0.5:5000',
        );
        await tester.tap(find.text(_l10n.linkContinue));
        await _settle(tester);
        expect(results, [(host: '10.0.0.5', port: 5000)]);
      });
    }
  });

  group('public address dialog', () {
    String fieldText(WidgetTester tester) =>
        tester.widget<EditableText>(find.byType(EditableText)).controller.text;

    for (final mornye in [false, true]) {
      final style = mornye ? 'Mornye' : 'Material';

      testWidgets('$style: pre-fills the suggestion once, checks on Save', (
        tester,
      ) async {
        final results = <Object?>[];
        await tester.pumpWidget(
          _dialogHost(
            const LinkPublicUrlDialog(
              currentAddress: null,
              suggestedAddress: 'https://music.example.net',
            ),
            results,
            mornye: mornye,
          ),
        );
        await tester.tap(find.text('open'));
        await _settle(tester);

        expect(fieldText(tester), 'https://music.example.net');
        // The suggestion is in the field, so not repeated under it.
        expect(
          find.text(_l10n.linkPublicUrlSuggested('https://music.example.net')),
          findsNothing,
        );
        // Nothing saved yet, so nothing to remove.
        expect(find.text(_l10n.dialogRemove), findsNothing);

        await tester.enterText(
          find.byKey(LinkPublicUrlDialog.fieldKey),
          'http://music.example.net/link',
        );
        await tester.pump();
        expect(find.text(_l10n.linkPublicUrlError), findsNothing);
        await tester.tap(find.text(_l10n.dialogSave));
        await tester.pump();
        expect(find.text(_l10n.linkPublicUrlError), findsOneWidget);
        expect(results, isEmpty);

        await tester.enterText(
          find.byKey(LinkPublicUrlDialog.fieldKey),
          'https://music.example.net/',
        );
        await tester.tap(find.text(_l10n.dialogSave));
        await _settle(tester);
        expect(results, ['https://music.example.net']);
      });

      testWidgets('$style: removes a saved address', (tester) async {
        final results = <Object?>[];
        await tester.pumpWidget(
          _dialogHost(
            const LinkPublicUrlDialog(
              currentAddress: 'https://old.example.net',
              suggestedAddress: 'https://music.example.net',
            ),
            results,
            mornye: mornye,
          ),
        );
        await tester.tap(find.text('open'));
        await _settle(tester);

        expect(fieldText(tester), 'https://old.example.net');
        expect(
          find.text(_l10n.linkPublicUrlSuggested('https://music.example.net')),
          findsOneWidget,
        );
        await tester.tap(find.text(_l10n.dialogRemove));
        await _settle(tester);
        expect(results, ['']);
      });
    }
  });

  group('page', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Future<LinkClientHarness> pumpPage(
      WidgetTester tester, {
      bool mornye = false,
      bool localNetworkAllowed = true,
      bool onWifi = true,
      String platform = 'android',
      CodeScanner? scanner,
    }) async {
      final harness = LinkClientHarness(platform: platform)
        ..localNetworkAllowed = localNetworkAllowed
        ..onWifi = onWifi;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...harness.overrides,
            if (scanner != null) codeScannerProvider.overrideWithValue(scanner),
          ],
          child: _app(const LinkSettingsPage(), mornye: mornye),
        ),
      );
      await _settle(tester);
      return harness;
    }

    for (final mornye in [false, true]) {
      testWidgets(
        '${mornye ? 'Mornye' : 'Material'}: rediscovery remembers individual switches',
        (tester) async {
          await pumpPage(tester, mornye: mornye);
          final controller = ProviderScope.containerOf(
            tester.element(find.byType(LinkSettingsPage)),
          ).read(linkClientControllerProvider.notifier);
          await controller.pair(linkTestTarget('a'), '123456');
          await controller.pair(linkTestTarget('b'), '123456', typed: true);
          await _settle(tester);
          final row = find.text(_l10n.linkAutoRediscovery);
          await tester.scrollUntilVisible(row, 200);
          await tester.ensureVisible(row);
          await tester.pump();
          await tester.tap(row);
          await pumpFrames(tester, 40);
          final master = find.byKey(const ValueKey('link-rediscovery'));
          final a = find.byKey(const ValueKey('link-rediscovery-a'));
          final b = find.byKey(const ValueKey('link-rediscovery-b'));
          SettingsSwitchItem item(Finder finder) =>
              tester.widget<SettingsSwitchItem>(finder);
          expect(item(master).value, isTrue);
          expect(item(a).value, isTrue);
          expect(item(b).value, isFalse);
          await tester.tap(a);
          await _settle(tester);
          await tester.tap(b);
          await _settle(tester);
          await tester.tap(master);
          await _settle(tester);
          expect(item(master).value, isFalse);
          expect(item(a).enabled, isFalse);
          expect(item(b).enabled, isFalse);
          await tester.tap(master);
          await _settle(tester);
          expect(item(a).value, isFalse);
          expect(item(b).value, isTrue);
          expect(item(b).enabled, isTrue);
          await tester.pumpWidget(const SizedBox());
        },
      );

      testWidgets(
        '${mornye ? 'Mornye' : 'Material'}: a known new IP skips the PIN dialog',
        (tester) async {
          final harness = await pumpPage(tester, mornye: mornye);
          final controller = ProviderScope.containerOf(
            tester.element(find.byType(LinkSettingsPage)),
          ).read(linkClientControllerProvider.notifier);
          final record = await controller.pair(linkTestTarget('a'), '123456');
          await _settle(tester);
          final session = harness.sessions.single;
          harness.pairing.targets['192.168.18.5'] = linkTestTarget(
            'a',
            host: '192.168.18.5',
            pairing: false,
          );

          final add = find.text(_l10n.linkAddManually);
          await tester.scrollUntilVisible(add, 300);
          // A 300 px step can stop with the button just past the edge.
          await tester.ensureVisible(add);
          await tester.pump();
          await tester.tap(add);
          await _settle(tester);
          await tester.enterText(
            find.byKey(LinkManualAddDialog.hostKey),
            '192.168.18.5',
          );
          await tester.tap(find.text(_l10n.linkContinue));
          await _settle(tester);

          expect(find.byType(LinkPinDialog), findsNothing);
          expect(harness.pairing.pins, ['123456']);
          expect(harness.sessions, [session]);
          expect(session.server.address, 'https://192.168.18.5:47710');
          expect(session.server.connectionId, record.connectionId);
          // Typed, so the computer seen elsewhere does not take it back.
          expect(record.typedAddress, isFalse);
          expect(session.server.typedAddress, isTrue);
          harness.browser.resolve('a', '10.0.0.2');
          await _settle(tester);
          expect(session.server.address, 'https://192.168.18.5:47710');
          // Opt back in to automatic addresses without exchanging a new key.
          final automatic = find.text(_l10n.linkFindAutomatically);
          await tester.scrollUntilVisible(automatic, -300);
          await tester.ensureVisible(automatic);
          await _settle(tester);
          harness.pairing.targets['10.0.0.2'] = linkTestTarget(
            'a',
            pairing: false,
          );
          await tester.tap(automatic);
          await _settle(tester);
          expect(
            harness.pairing.probes.last.expectedFingerprint,
            record.fingerprint,
          );
          expect(session.server.typedAddress, isFalse);
          expect(session.server.connectionId, record.connectionId);
          expect(automatic, findsNothing);
          harness.browser.resolve('a', '192.168.42.7');
          await _settle(tester);
          expect(session.server.address, 'https://192.168.42.7:47710');
          expect(harness.pairing.pins, ['123456']);
          expect(harness.sessions, [session]);
          await tester.pumpWidget(const SizedBox());
          await tester.pump();
        },
      );

      testWidgets(
        '${mornye ? 'Mornye' : 'Material'}: a computer row opens what it may do',
        (tester) async {
          await pumpPage(tester, mornye: mornye);
          final container = ProviderScope.containerOf(
            tester.element(find.byType(LinkSettingsPage)),
          );
          final record = await container
              .read(linkClientControllerProvider.notifier)
              .pair(linkTestTarget('a'), '123456');
          await _settle(tester);
          final row = find.byKey(
            LinkComputerPermissionsItem.rowKey(record.serverId),
          );
          await tester.scrollUntilVisible(row, 300);
          await tester.ensureVisible(row);
          await tester.pump();
          expect(
            find.descendant(
              of: row,
              matching: find.text(_l10n.linkComputerPermissionsSubtitle),
            ),
            findsOneWidget,
          );
          await tester.tap(row);
          // The page slides in.
          for (var i = 0; i < 4; i++) {
            await _settle(tester);
          }
          final page = find.byType(LinkComputerPermissionsPage);
          expect(page, findsOneWidget);
          expect(
            find.descendant(
              of: page,
              matching: find.text(
                _l10n.linkComputerPermissionsIntro('Desktop a'),
              ),
            ),
            findsOneWidget,
          );
          final player = find.byKey(
            LinkComputerPermissionsPage.switchKey(LinkPermission.player),
          );
          await tester.ensureVisible(player);
          await tester.pump();
          await tester.tap(player);
          await _settle(tester);
          final computers = container.read(linkComputerPermissionsProvider);
          expect(
            computers.allows(record.serverId, LinkPermission.player),
            isFalse,
          );
          expect(computers.allows('other', LinkPermission.player), isTrue);
          await tester.pumpWidget(const SizedBox());
          await tester.pump();
        },
      );

      testWidgets(
        '${mornye ? 'Mornye' : 'Material'}: pairs a nearby computer',
        (tester) async {
          final harness = await pumpPage(tester, mornye: mornye);
          expect(find.text(_l10n.linkSearching), findsOneWidget);
          expect(harness.browser.started, 1);
          harness.pairing.targets['10.0.0.3'] = linkTestTarget(
            'b',
            host: '10.0.0.3',
          );
          harness.browser.resolve('b', '10.0.0.3');
          await _settle(tester);
          expect(find.text('Desktop b'), findsOneWidget);

          await tester.tap(find.text('Desktop b'));
          await _settle(tester);
          expect(
            harness.pairing.probes.single.expectedFingerprint,
            linkTestFingerprint('b'),
          );
          await tester.enterText(find.byKey(LinkPinDialog.fieldKey), '123456');
          await tester.pump();
          await tester.tap(find.text(_l10n.linkPair));
          await _settle(tester);
          expect(harness.pairing.pins, ['123456']);
          expect(find.byType(LinkPinDialog), findsNothing);
          expect(find.text(_l10n.linkPaired('Desktop b')), findsOneWidget);
          // The message wears the style's own chrome, as on the other pages.
          expect(
            find.ancestor(
              of: find.text(_l10n.linkPaired('Desktop b')),
              matching: find.byType(MornyeGlassPanel),
            ),
            mornye ? findsOneWidget : findsNothing,
          );
          expect(find.text(_l10n.linkPairedSection), findsOneWidget);
          expect(harness.sessions.single.server.serverId, 'b');
          expect(harness.sessions.single.server.typedAddress, isFalse);

          // What this phone does with the computer shows once paired; in
          // Material it sits on the Sharing and sync part.
          if (mornye) {
            expect(find.text(_l10n.linkPhoneSection), findsOneWidget);
          } else {
            // The row can sit below the fold, where the list has not built it.
            final part = find.text(_l10n.linkPartSharing);
            await tester.scrollUntilVisible(
              part,
              200,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.pump();
            await tester.tap(part);
            for (var i = 0; i < 15; i++) {
              await tester.pump(const Duration(milliseconds: 100));
            }
            expect(find.text(_l10n.linkPartTheirSongs), findsOneWidget);
          }
          final share = find.text(_l10n.linkShareSongsTitle);
          await tester.scrollUntilVisible(
            share,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          expect(share, findsOneWidget);
          final computerSongs = find.text(_l10n.linkShowComputerSongsTitle);
          await tester.ensureVisible(computerSongs);
          await tester.pump();
          await tester.tap(computerSongs);
          await _settle(tester);
          final prefs = await SharedPreferences.getInstance();
          expect(
            prefs.getBool(LinkPhoneOptionsNotifier.showComputerSongsKey),
            isFalse,
          );
          expect(harness.bridge.librarySources.values, everyElement(isFalse));
          expect(harness.sessions.single.disposed, isFalse);
          // Mornye greys the switch below and says why; Material hides it.
          expect(
            find.text(_l10n.linkHideDisconnectedNeedsSongs),
            mornye ? findsOneWidget : findsNothing,
          );
          expect(
            find.text(_l10n.linkHideDisconnectedTitle),
            mornye ? findsOneWidget : findsNothing,
          );
          await tester.tap(computerSongs);
          await _settle(tester);
          expect(harness.bridge.librarySources.values, everyElement(isTrue));
          expect(find.text(_l10n.linkHideDisconnectedNeedsSongs), findsNothing);
          expect(find.text(_l10n.linkHideDisconnectedSubtitle), findsOneWidget);

          // Lossless unless the listener asks for smaller copies.
          final compress = find.text(_l10n.linkCompressUploadsTitle);
          await tester.scrollUntilVisible(
            compress,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pump();
          expect(
            prefs.getBool(LinkPhoneOptionsNotifier.compressUploadsKey),
            isNull,
          );
          await tester.tap(compress);
          await _settle(tester);
          expect(
            prefs.getBool(LinkPhoneOptionsNotifier.compressUploadsKey),
            isTrue,
          );

          final follow = find.text(_l10n.linkFollowDesktopTitle);
          await tester.scrollUntilVisible(
            follow,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pump();
          await tester.tap(follow);
          await _settle(tester);
          expect(
            prefs.getBool(LinkPhoneOptionsNotifier.followDesktopKey),
            isFalse,
          );

          // Leaving the page stops discovery.
          await tester.pumpWidget(const SizedBox());
          await tester.pump();
        },
      );

      testWidgets(
        '${mornye ? 'Mornye' : 'Material'}: pairs once both people say the codes match',
        (tester) async {
          final harness = await pumpPage(tester, mornye: mornye);
          final hold = harness.pairing.requestHold = Completer<void>();
          harness.pairing.targets['10.0.0.3'] = linkTestTarget(
            'b',
            host: '10.0.0.3',
            features: const [LinkHostFeatures.pairCompare],
          );
          harness.browser.resolve('b', '10.0.0.3');
          await _settle(tester);

          await tester.tap(find.text('Desktop b'));
          await _settle(tester);
          // No method chooser: the dialog opens with the code.
          expect(find.byType(LinkPairRequestDialog), findsOneWidget);
          expect(
            find.text(_l10n.linkPairCompareMessage('Desktop b')),
            findsOneWidget,
          );
          expect(find.text('483 920'), findsOneWidget);
          expect(find.text(_l10n.linkPairUsePin), findsOneWidget);
          expect(find.text(_l10n.dialogCancel), findsOneWidget);

          // The computer says it approved: this phone still asks here.
          hold.complete();
          await _settle(tester);
          expect(find.byType(LinkPairRequestDialog), findsOneWidget);
          expect(harness.sessions, isEmpty);

          await tester.tap(find.text(_l10n.linkPairCompareMatch));
          await _settle(tester);
          expect(find.byType(LinkPairRequestDialog), findsNothing);
          expect(harness.pairing.pins, isEmpty);
          expect(find.text(_l10n.linkPaired('Desktop b')), findsOneWidget);
          expect(harness.sessions.single.server.serverId, 'b');
        },
      );

      testWidgets(
        '${mornye ? 'Mornye' : 'Material'}: waits for the computer once the codes match here',
        (tester) async {
          final harness = await pumpPage(tester, mornye: mornye);
          final hold = harness.pairing.requestHold = Completer<void>();
          harness.pairing.targets['10.0.0.3'] = linkTestTarget(
            'b',
            host: '10.0.0.3',
            features: const [LinkHostFeatures.pairCompare],
          );
          harness.browser.resolve('b', '10.0.0.3');
          await _settle(tester);

          await tester.tap(find.text('Desktop b'));
          await _settle(tester);
          await tester.tap(find.text(_l10n.linkPairCompareMatch));
          await _settle(tester);
          expect(
            find.text(_l10n.linkPairCompareWaiting('Desktop b')),
            findsOneWidget,
          );
          expect(find.text('483 920'), findsOneWidget);
          expect(find.text(_l10n.linkPairCompareMatch), findsNothing);
          expect(harness.sessions, isEmpty);

          hold.complete();
          await _settle(tester);
          expect(find.byType(LinkPairRequestDialog), findsNothing);
          expect(harness.sessions.single.server.serverId, 'b');
        },
      );

      testWidgets(
        '${mornye ? 'Mornye' : 'Material'}: the code fits a phone on its side',
        (tester) async {
          tester.view.physicalSize = const Size(740, 360);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final hold = Completer<void>();
          await tester.pumpWidget(
            _dialogHost(
              LinkPairRequestDialog(
                serverName: 'Studio PC',
                onPair:
                    ({
                      required cancellation,
                      required onCode,
                      required confirm,
                    }) {
                      onCode('483920');
                      return hold.future;
                    },
              ),
              [],
              mornye: mornye,
            ),
          );
          await tester.tap(find.text('open'));
          await _settle(tester);
          // In sight without scrolling, or someone agrees to a code unseen.
          // The title takes two lines here, as a long name would.
          expect(find.text('483 920').hitTestable(), findsOneWidget);
          expect(find.byKey(const ValueKey('link-pair-agree')), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        '${mornye ? 'Mornye' : 'Material'}: a computer that let this phone in unasked needs a yes here',
        (tester) async {
          final harness = await pumpPage(tester, mornye: mornye);
          harness.pairing
            ..requestCompared = false
            ..targets['10.0.0.3'] = linkTestTarget(
              'b',
              host: '10.0.0.3',
              features: const [LinkHostFeatures.pairCompare],
            );
          harness.browser.resolve('b', '10.0.0.3');
          await _settle(tester);

          await tester.tap(find.text('Desktop b'));
          await _settle(tester);
          expect(
            find.text(_l10n.linkPairUncompared('Desktop b')),
            findsOneWidget,
          );
          expect(harness.sessions, isEmpty);
          await tester.tap(find.text(_l10n.dialogCancel));
          await _settle(tester);
          expect(harness.sessions, isEmpty);

          await tester.tap(find.text('Desktop b'));
          await _settle(tester);
          await tester.tap(find.byKey(const ValueKey('link-pair-agree')));
          await _settle(tester);
          expect(find.text(_l10n.linkPaired('Desktop b')), findsOneWidget);
          expect(harness.sessions.single.server.serverId, 'b');
        },
      );

      testWidgets(
        '${mornye ? 'Mornye' : 'Material'}: a declined request offers Retry, not the code',
        (tester) async {
          final harness = await pumpPage(tester, mornye: mornye);
          harness.pairing
            ..requestError = LinkPairingError.requestDenied
            ..targets['10.0.0.3'] = linkTestTarget(
              'b',
              host: '10.0.0.3',
              features: const [LinkHostFeatures.pairCompare],
            );
          harness.browser.resolve('b', '10.0.0.3');
          await _settle(tester);

          await tester.tap(find.text('Desktop b'));
          await _settle(tester);
          expect(find.text(_l10n.linkPairRequestDenied), findsOneWidget);
          expect(find.text('483 920'), findsNothing);
          expect(find.text(_l10n.dialogCancel), findsNothing);
          expect(find.text(_l10n.dialogClose), findsOneWidget);

          // Retry sends a new request; this time the host approves.
          harness.pairing.requestError = null;
          await tester.tap(find.text(_l10n.dialogRetry));
          await _settle(tester);
          expect(harness.pairing.requestCancellations, hasLength(2));
          await tester.tap(find.text(_l10n.linkPairCompareMatch));
          await _settle(tester);
          expect(find.byType(LinkPairRequestDialog), findsNothing);
          expect(find.text(_l10n.linkPaired('Desktop b')), findsOneWidget);
        },
      );

      testWidgets(
        '${mornye ? 'Mornye' : 'Material'}: Use PIN instead stops the request and asks for the PIN',
        (tester) async {
          final harness = await pumpPage(tester, mornye: mornye);
          final hold = harness.pairing.requestHold = Completer<void>();
          harness.pairing.targets['10.0.0.3'] = linkTestTarget(
            'b',
            host: '10.0.0.3',
            features: const [LinkHostFeatures.pairCompare],
          );
          harness.browser.resolve('b', '10.0.0.3');
          await _settle(tester);

          await tester.tap(find.text('Desktop b'));
          await _settle(tester);
          await tester.tap(find.text(_l10n.linkPairUsePin));
          await _settle(tester);
          expect(find.byType(LinkPairRequestDialog), findsNothing);
          expect(find.byType(LinkPinDialog), findsOneWidget);
          expect(
            harness.pairing.requestCancellations.single.isCancelled,
            isTrue,
          );
          hold.complete();
          await tester.tap(find.text(_l10n.dialogCancel));
          await _settle(tester);
          expect(harness.sessions, isEmpty);
        },
      );

      testWidgets(
        '${mornye ? 'Mornye' : 'Material'}: Back while waiting cancels the pairing request',
        (tester) async {
          final harness = await pumpPage(tester, mornye: mornye);
          final hold = harness.pairing.requestHold = Completer<void>();
          harness.pairing.targets['10.0.0.3'] = linkTestTarget(
            'b',
            host: '10.0.0.3',
            features: const [LinkHostFeatures.pairCompare],
          );
          harness.browser.resolve('b', '10.0.0.3');
          await _settle(tester);

          await tester.tap(find.text('Desktop b'));
          await _settle(tester);
          await tester.tap(find.text(_l10n.linkPairCompareMatch));
          await _settle(tester);
          final cancellation = harness.pairing.requestCancellations.single;
          expect(cancellation.isCancelled, isFalse);

          await tester.binding.handlePopRoute();
          await _settle(tester);
          expect(find.byType(LinkPairRequestDialog), findsNothing);
          expect(cancellation.isCancelled, isTrue);

          // The host approves after the dialog is gone: nothing is paired.
          hold.complete();
          await _settle(tester);
          expect(harness.sessions, isEmpty);
          expect(find.text(_l10n.linkPaired('Desktop b')), findsNothing);
        },
      );
    }

    testWidgets('a host that pairs in the old way needs an update', (
      tester,
    ) async {
      final harness = await pumpPage(tester);
      harness.pairing.targets['10.0.0.3'] = linkTestTarget(
        'b',
        host: '10.0.0.3',
        features: const ['pair.request'],
        canPair: false,
      );
      harness.browser.resolve('b', '10.0.0.3');
      await _settle(tester);
      await tester.tap(find.text('Desktop b'));
      await _settle(tester);
      expect(find.text(_l10n.linkErrorHostOutdated), findsOneWidget);
      expect(find.byType(LinkPairRequestDialog), findsNothing);
      expect(find.byType(LinkPinDialog), findsNothing);
      expect(harness.pairing.devices, isEmpty);
    });

    testWidgets('a pairing that cannot be saved says so and can go on', (
      tester,
    ) async {
      final harness = await pumpPage(tester);
      harness.pairing
        ..targets['10.0.0.3'] = linkTestTarget('b', host: '10.0.0.3')
        ..pairFailure = StateError('storage is locked');
      harness.browser.resolve('b', '10.0.0.3');
      await _settle(tester);
      await tester.tap(find.text('Desktop b'));
      await _settle(tester);
      await tester.enterText(find.byKey(LinkPinDialog.fieldKey), '123456');
      await tester.pump();
      await tester.tap(find.text(_l10n.linkPair));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text(_l10n.linkErrorFailed), findsOneWidget);
      await tester.tap(find.text(_l10n.dialogCancel));
      await _settle(tester);
      await _settle(tester);
      expect(find.byType(LinkPinDialog), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('warns when the certificate does not match', (tester) async {
      final harness = await pumpPage(tester);
      harness.pairing.probeError = LinkPairingError.certificateMismatch;
      harness.browser.resolve('b', '10.0.0.3');
      await _settle(tester);
      await tester.tap(find.text('Desktop b'));
      await _settle(tester);
      expect(find.text(_l10n.linkErrorCertificateTitle), findsOneWidget);
      expect(find.text(_l10n.linkErrorCertificate), findsOneWidget);
      expect(find.byType(LinkPinDialog), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('asks for local network access', (tester) async {
      final harness = await pumpPage(tester, localNetworkAllowed: false);
      expect(find.text(_l10n.linkLocalNetworkTitle), findsOneWidget);
      expect(harness.browser.started, 0);

      await tester.tap(find.text(_l10n.linkLocalNetworkAllow));
      await _settle(tester);
      expect(find.text(_l10n.networkErrorLocalPermission), findsOneWidget);

      harness.localNetworkAllowed = true;
      await tester.tap(find.text(_l10n.linkLocalNetworkAllow));
      await _settle(tester);
      expect(harness.browser.started, 1);
      expect(find.text(_l10n.linkLocalNetworkTitle), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('accepting one new address leaves rediscovery off', (
      tester,
    ) async {
      final harness = await pumpPage(tester, onWifi: false);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(LinkSettingsPage)),
      );
      final controller = container.read(linkClientControllerProvider.notifier);
      final record = await controller.pair(
        linkTestTarget('a'),
        '123456',
        typed: true,
      );
      await controller.setAutoRediscovery(false);
      await _settle(tester);
      harness.browser.resolve('a', '192.168.42.7');
      harness.pairing.targets['192.168.42.7'] = linkTestTarget(
        'a',
        host: '192.168.42.7',
        pairing: false,
      );
      await _settle(tester);
      expect(find.text(_l10n.linkFindAutomatically), findsNothing);
      expect(harness.sessions.single.server.address, record.address);
      await tester.tap(find.text(_l10n.linkUseNewAddress));
      await _settle(tester);
      final saved = harness.sessions.single.server;
      expect(saved.address, 'https://192.168.42.7:47710');
      expect(saved.connectionId, record.connectionId);
      expect(saved.autoRediscover, isFalse);
      expect(
        container.read(linkClientControllerProvider).autoRediscovery,
        isFalse,
      );
      harness.browser.resolve('a', '192.168.42.8');
      await _settle(tester);
      expect(harness.sessions.single.server.address, saved.address);
      expect(harness.pairing.pins, ['123456']);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a different server cannot take over a typed address', (
      tester,
    ) async {
      final harness = await pumpPage(tester, onWifi: false);
      final controller = ProviderScope.containerOf(
        tester.element(find.byType(LinkSettingsPage)),
      ).read(linkClientControllerProvider.notifier);
      final record = await controller.pair(
        linkTestTarget('a'),
        '123456',
        typed: true,
      );
      await _settle(tester);
      harness.browser.resolve('a', '192.168.42.7');
      await _settle(tester);
      // The endpoint reports a different id despite the same fingerprint.
      final other = linkTestTarget('another', host: '192.168.42.7');
      expect(other.fingerprint, record.fingerprint);
      harness.pairing.targets['192.168.42.7'] = other;
      await tester.tap(find.text(_l10n.linkFindAutomatically));
      await _settle(tester);
      expect(find.text(_l10n.linkErrorCertificateTitle), findsOneWidget);
      expect(harness.sessions.single.server.address, record.address);
      expect(harness.sessions.single.server.typedAddress, isTrue);
      expect(harness.pairing.pins, ['123456']);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('iOS still asks for Wi-Fi when offline', (tester) async {
      await pumpPage(tester, platform: 'ios', onWifi: false);
      expect(find.text(_l10n.linkWifiOffTitle), findsOneWidget);
      expect(find.text(_l10n.linkAndroidNetworkHint), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('the Android network hint goes away when a device is found', (
      tester,
    ) async {
      final harness = await pumpPage(tester, onWifi: false);
      expect(find.text(_l10n.linkAndroidNetworkHint), findsOneWidget);
      expect(find.text(_l10n.linkWifiOffTitle), findsNothing);
      harness.browser.resolve('a', '192.168.42.7');
      await _settle(tester);
      expect(find.text(_l10n.linkAndroidNetworkHint), findsNothing);
      expect(find.text('Desktop a'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    for (final mornye in [false, true]) {
      testWidgets(
        '${mornye ? 'Mornye' : 'Material'}: shares this phone with other phones',
        (tester) async {
          tester.view.physicalSize = const Size(800, 2400);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final backend = FakeLinkBackend()
            ..deviceList = [
              const LinkPairedDevice(
                deviceId: 'p2',
                name: 'Other phone',
                platform: 'ios',
                connected: true,
              ),
            ];
          final harness = LinkClientHarness();
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                ...harness.overrides,
                ...linkHostOverrides(
                  backend: backend,
                  player: FakeLinkPlayer(),
                ),
                playbackPlayingProvider.overrideWithValue(false),
              ],
              child: _app(const LinkSettingsPage(), mornye: mornye),
            ),
          );
          await _settle(tester);
          // This phone's own announcement, found before it shares.
          harness.browser.resolve('server-1', '10.0.0.9');
          await _settle(tester);
          expect(find.text('Desktop server-1'), findsOneWidget);

          final toggle = find.byKey(LinkPhoneHostSection.switchKey);
          await tester.scrollUntilVisible(toggle, 300);
          expect(find.text(_l10n.linkPhoneHostTitle), findsOneWidget);
          expect(find.text(_l10n.linkPhoneHostSubtitle), findsOneWidget);
          expect(find.byKey(LinkPhoneHostSection.contentKey), findsNothing);
          expect(backend.calls, isEmpty);

          await tester.tap(toggle);
          await _settle(tester);
          await _settle(tester);
          expect(backend.calls, contains('start:Test phone'));
          expect(backend.startFeatures, [
            LinkQueueControl.hostRemoveMany,
            ...LinkTransferFeatures.all,
            LinkHostFeatures.connectDevices,
          ]);
          expect(find.byKey(LinkPhoneHostSection.contentKey), findsOneWidget);
          expect(find.text(_l10n.linkDesktopStatusRunning(0)), findsOneWidget);
          expect(find.text('Test phone'), findsOneWidget);
          expect(
            find.text(_l10n.linkPhoneHostSecurityCodeHint),
            findsOneWidget,
          );
          expect(find.text('ab12 cd34'), findsOneWidget);
          expect(find.text('Desktop server-1'), findsNothing);
          // A phone seeing only its own announcement still needs the hint.
          harness.onWifi = false;
          final controller = ProviderScope.containerOf(
            tester.element(find.byType(LinkSettingsPage)),
          ).read(linkClientControllerProvider.notifier);
          await controller.refreshLocalNetwork();
          await _settle(tester);
          expect(find.text(_l10n.linkAndroidNetworkHint), findsOneWidget);
          // Computer-only rows stay on the computer.
          expect(find.text(_l10n.linkDesktopFirewallHint), findsNothing);
          expect(find.text(_l10n.linkDesktopAddSubsonicApp), findsNothing);

          final pair = find.byKey(const ValueKey('link-pair'));
          await tester.scrollUntilVisible(pair, 300);
          await tester.tap(pair);
          await _settle(tester);
          expect(find.byType(LinkDesktopPairingDialog), findsOneWidget);
          expect(
            find.text(_l10n.linkPhoneHostPairInstructions),
            findsOneWidget,
          );
          expect(find.text('123 456'), findsOneWidget);
          await tester.tap(find.text(_l10n.dialogCancel));
          await _settle(tester);
          expect(backend.calls, contains('endPairing'));

          final remove = find.byKey(const ValueKey('link-revoke-p2'));
          await tester.scrollUntilVisible(remove, 300);
          await tester.tap(remove);
          await _settle(tester);
          expect(find.text(_l10n.linkPhoneHostRevokeMessage), findsOneWidget);
          await tester.tap(find.text(_l10n.linkDesktopRevoke).last);
          await _settle(tester);
          expect(backend.calls, contains('revoke:p2'));
          expect(find.text(_l10n.linkDesktopNoDevices), findsOneWidget);

          await tester.scrollUntilVisible(toggle, -300);
          await tester.tap(toggle);
          await _settle(tester);
          await _settle(tester);
          expect(backend.calls.last, isNot(startsWith('start')));
          expect(backend.calls, contains('stop'));
          expect(find.byKey(LinkPhoneHostSection.contentKey), findsNothing);
          await tester.pumpWidget(const SizedBox());
          await tester.pump();
        },
      );
    }

    testWidgets('with reduced motion the shared phone rows open at once', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final backend = FakeLinkBackend();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...LinkClientHarness().overrides,
            ...linkHostOverrides(backend: backend, player: FakeLinkPlayer()),
            playbackPlayingProvider.overrideWithValue(false),
          ],
          child: _app(
            Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: const LinkSettingsPage(),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      final toggle = find.byKey(LinkPhoneHostSection.switchKey);
      await tester.scrollUntilVisible(toggle, 300);
      await tester.tap(toggle);
      await _settle(tester);
      await _settle(tester);
      expect(find.byKey(LinkPhoneHostSection.contentKey), findsOneWidget);
      await tester.scrollUntilVisible(toggle, -300);
      await tester.tap(toggle);
      await _settle(tester);
      await _settle(tester);
      expect(find.byKey(LinkPhoneHostSection.contentKey), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    for (final mornye in [false, true]) {
      testWidgets(
        '${mornye ? 'Mornye' : 'Material'}: a tap beside Add by address keeps it',
        (tester) async {
          // A phone, so the Material row layout applies.
          tester.view.physicalSize = const Size(412, 915);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await pumpPage(tester, mornye: mornye);
          final add = find.text(_l10n.linkAddManually);
          await tester.scrollUntilVisible(add, 300);
          await tester.ensureVisible(add);
          await tester.pump();
          // A Material phone ends the nearby group with it as a row.
          expect(
            find.byKey(const ValueKey('link-add-manually')),
            mornye ? findsNothing : findsOneWidget,
          );
          await tester.tap(add);
          await _settle(tester);
          await tester.enterText(
            find.byKey(LinkManualAddDialog.hostKey),
            '10.0.0.7',
          );
          await tester.tapAt(const Offset(4, 4));
          await _settle(tester);
          expect(find.byType(LinkManualAddDialog), findsOneWidget);
          expect(find.text('10.0.0.7'), findsOneWidget);
          await tester.tap(find.text(_l10n.dialogCancel));
          await _settle(tester);
          expect(find.byType(LinkManualAddDialog), findsNothing);
          await tester.pumpWidget(const SizedBox());
          await tester.pump();
        },
      );
    }

    for (final mornye in [false, true]) {
      final style = mornye ? 'Mornye' : 'Material';
      final scan = find.byKey(const ValueKey('link-scan-code'));

      Future<void> tapScan(WidgetTester tester) async {
        await tester.scrollUntilVisible(scan, 300);
        await tester.ensureVisible(scan);
        await tester.pump();
        await tester.tap(scan);
        await _settle(tester);
      }

      testWidgets('$style: a scanned code pairs without the PIN dialog', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final scanner = _Scanner();
        final harness = await pumpPage(
          tester,
          mornye: mornye,
          scanner: scanner,
        );
        harness.pairing.targets['192.168.18.5'] = linkTestTarget(
          'a',
          host: '192.168.18.5',
        );
        scanner.answers.add(
          LinkPairingCode(
            fingerprint: linkTestFingerprint('a'),
            secret: '0f' * 16,
            serverId: 'a',
            port: 47710,
            hosts: const ['192.168.18.5'],
          ).encode(),
        );
        await tapScan(tester);
        expect(find.byType(LinkPinDialog), findsNothing);
        expect(harness.pairing.methods, [LinkPairingMethod.qr]);
        expect(harness.sessions.single.server.serverId, 'a');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
      });

      testWidgets('$style: a scan that gives no code pairs nothing', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final scanner = _Scanner();
        final harness = await pumpPage(
          tester,
          mornye: mornye,
          scanner: scanner,
        );
        for (final (answer, message) in [
          (null, null),
          ('https://example.com', _l10n.linkScanUnknown),
          (
            const CodeScannerException(CodeScannerError.permission),
            _l10n.linkScanPermission,
          ),
          (
            const CodeScannerException(CodeScannerError.failed),
            _l10n.linkScanFailed,
          ),
        ]) {
          scanner.answers.add(answer);
          await tapScan(tester);
          if (message != null) expect(find.text(message), findsOneWidget);
          // Let the message time out before the next one.
          await tester.pump(const Duration(seconds: 6));
          await _settle(tester);
        }
        expect(harness.pairing.probes, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
      });
    }

    testWidgets('offers no scan where the device cannot', (tester) async {
      await pumpPage(tester);
      await tester.scrollUntilVisible(find.text(_l10n.linkAddManually), 300);
      expect(find.byKey(const ValueKey('link-scan-code')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('says when a paired computer was forgotten', (tester) async {
      await pumpPage(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(LinkSettingsPage)),
      );
      final record = await container
          .read(linkClientControllerProvider.notifier)
          .pair(linkTestTarget('a'), '123456');
      await _settle(tester);
      final name = record.name;

      await tester.tap(find.byType(LinkRowAction));
      await _settle(tester);
      expect(find.text(_l10n.linkForgetTitle(name)), findsOneWidget);
      await tester.tap(find.text(_l10n.linkForget).last);
      await _settle(tester);
      // Forgetting ends the session, which finishes outside the fake clock.
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await _settle(tester);
      expect(container.read(linkClientControllerProvider).servers, isEmpty);
      expect(find.text(_l10n.linkForgotten(name)), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('each computer row separates connection and destination', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final harness = await pumpPage(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(LinkSettingsPage)),
      );
      final controller = container.read(linkClientControllerProvider.notifier);
      await controller.pair(linkTestTarget('a'), '123456');
      await controller.pair(linkTestTarget('b', host: '10.0.0.3'), '654321');
      await controller.pair(linkTestTarget('c', host: '10.0.0.4'), '987654');
      await _settle(tester);
      final a = harness.sessions.firstWhere(
        (session) => session.server.serverId == 'a',
      );
      final b = harness.sessions.firstWhere(
        (session) => session.server.serverId == 'b',
      );
      a.emit(LinkConnectionState.connected);
      b.emit(LinkConnectionState.connected);
      await controller.setActive('b');
      await _settle(tester);

      final rowA = find.ancestor(
        of: find.text('Desktop a'),
        matching: find.byType(SettingsItem),
      );
      final rowB = find.ancestor(
        of: find.text('Desktop b'),
        matching: find.byType(SettingsItem),
      );
      final rowC = find.ancestor(
        of: find.text('Desktop c'),
        matching: find.byType(SettingsItem),
      );
      expect(
        find.descendant(
          of: rowA,
          matching: find.text('${_l10n.linkStateConnected} · 10.0.0.2'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: rowB,
          matching: find.text('${_l10n.linkStateConnected} · 10.0.0.3'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: rowC,
          matching: find.text('${_l10n.linkStateDisconnected} · 10.0.0.4'),
        ),
        findsOneWidget,
      );
      expect(tester.widget<SettingsItem>(rowA).onTap, isNull);
      expect(tester.widget<SettingsItem>(rowC).onTap, isNotNull);
      await tester.tap(find.text('Desktop c'));
      await _settle(tester);
      expect(
        harness.sessions
            .singleWhere((session) => session.server.serverId == 'c')
            .calls,
        contains('reconnect'),
      );
      expect(container.read(linkClientControllerProvider).activeServerId, 'b');
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('a paired computer needs no activation in Link settings', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final harness = await pumpPage(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(LinkSettingsPage)),
      );
      final record = await container
          .read(linkClientControllerProvider.notifier)
          .pair(linkTestTarget('a'), '123456');
      await _settle(tester);
      harness.sessions.single.emit(LinkConnectionState.connected);
      await _settle(tester);

      // Connecting made it current on its own; the row has nothing to pick.
      expect(container.read(linkClientControllerProvider).activeServerId, 'a');
      expect(
        find.text('${_l10n.linkStateConnected} · 10.0.0.2'),
        findsOneWidget,
      );
      final row = find.ancestor(
        of: find.text(record.name),
        matching: find.byType(SettingsItem),
      );
      expect(tester.widget<SettingsItem>(row).onTap, isNull);
      await tester.tap(find.text(record.name));
      await _settle(tester);
      // Connecting made it current on its own; the row has nothing to pick.
      expect(container.read(linkClientControllerProvider).activeServerId, 'a');
      expect(
        find.text('${_l10n.linkStateConnected} · 10.0.0.2'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    for (final mornye in [false, true]) {
      testWidgets(
        '${mornye ? 'Mornye' : 'Material'}: a host row shows its public address',
        (tester) async {
          SharedPreferences.setMockInitialValues({
            LinkClientStore.serversKey: jsonEncode([
              const LinkServerRecord(
                serverId: 'a',
                name: 'Studio',
                connectionId: 'connection-a',
                address: 'https://10.0.0.2:47710',
                fingerprint: 'ab',
              ).toJson(),
              const LinkServerRecord(
                serverId: 'b',
                name: 'Den',
                connectionId: 'connection-b',
                address: 'https://10.0.0.3:47710',
                fingerprint: 'cd',
                publicAddress: 'https://music.example.net',
                publicAddressInvalid: true,
              ).toJson(),
              const LinkServerRecord(
                serverId: 'c',
                name: 'Pocket',
                connectionId: 'connection-c',
                address: 'https://10.0.0.4:47710',
                fingerprint: 'ef',
                platform: 'android',
              ).toJson(),
            ]),
            LinkClientStore.activeServerKey: 'b',
          });
          tester.view.physicalSize = const Size(800, 2400);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            ProviderScope(
              overrides: LinkClientHarness().overrides,
              child: _app(const LinkSettingsPage(), mornye: mornye),
            ),
          );
          await _settle(tester);

          SettingsItem publicRow(String id) => tester.widget<SettingsItem>(
            find.byKey(ValueKey('link-public-address-$id')),
          );
          expect(publicRow('a').subtitle, _l10n.linkPublicUrlNotSet);
          expect(publicRow('b').subtitle, 'https://music.example.net');
          // A phone host has no public address to set.
          expect(
            find.byKey(const ValueKey('link-public-address-c')),
            findsNothing,
          );
          // Only Forget stays a button on the host rows.
          expect(find.byType(LinkRowAction), findsNWidgets(3));

          // The home network still works, so a warning rather than an error.
          // Every paired host keeps its own notice; Den's is the public one.
          final card = tester.widget<SettingsInfoCard>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is SettingsInfoCard &&
                  widget.message == _l10n.linkPublicIdentityMessage('Den'),
            ),
          );
          expect(card.tone, SettingsInfoTone.warning);
          expect(card.title, _l10n.linkPublicIdentityTitle);
          expect(card.message, _l10n.linkPublicIdentityMessage('Den'));

          await tester.tap(find.byKey(const ValueKey('link-public-address-a')));
          await _settle(tester);
          expect(find.byType(LinkPublicUrlDialog), findsOneWidget);
          // A tap beside the dialog keeps what was typed.
          await tester.tapAt(const Offset(5, 5));
          await _settle(tester);
          expect(find.byType(LinkPublicUrlDialog), findsOneWidget);
          await tester.tap(find.text(_l10n.dialogCancel));
          await _settle(tester);
          await tester.pumpWidget(const SizedBox());
          await tester.pump();
        },
      );
    }

    testWidgets('says when the host is reached over the internet', (
      tester,
    ) async {
      final harness = await pumpPage(tester);
      await ProviderScope.containerOf(
            tester.element(find.byType(LinkSettingsPage)),
          )
          .read(linkClientControllerProvider.notifier)
          .pair(linkTestTarget('a'), '123456');
      await _settle(tester);
      final session = harness.sessions.single
        ..publicOrigin = Uri.parse('https://music.example.net')
        ..usingSystemTrust = true;
      session.emit(LinkConnectionState.connecting);
      session.emit(LinkConnectionState.connected);
      await _settle(tester);
      expect(
        find.text('${_l10n.linkStateConnectedInternet} · music.example.net'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('a public address on the pairing certificate is the internet', (
      tester,
    ) async {
      final harness = await pumpPage(tester);
      await ProviderScope.containerOf(
            tester.element(find.byType(LinkSettingsPage)),
          )
          .read(linkClientControllerProvider.notifier)
          .pair(linkTestTarget('a'), '123456');
      await _settle(tester);
      // A port forward hands TLS to the computer: no CA trust involved.
      final session = harness.sessions.single
        ..publicOrigin = Uri.parse('https://music.example.net')
        ..usingSystemTrust = false;
      session.emit(LinkConnectionState.connecting);
      session.emit(LinkConnectionState.connected);
      await _settle(tester);
      expect(
        find.text('${_l10n.linkStateConnectedInternet} · music.example.net'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('has no Transfers row before a computer is paired', (
      tester,
    ) async {
      await pumpPage(tester);
      expect(find.byKey(const ValueKey('link-transfers-row')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    for (final mornye in [false, true]) {
      testWidgets(
        '${mornye ? 'Mornye' : 'Material'}: the Transfers row follows transfers',
        (tester) async {
          SharedPreferences.setMockInitialValues({
            LinkClientStore.serversKey: jsonEncode([
              const LinkServerRecord(
                serverId: 'a',
                name: 'Studio',
                connectionId: 'connection-a',
                address: 'https://10.0.0.2:47710',
                fingerprint: 'ab',
              ).toJson(),
            ]),
            LinkClientStore.activeServerKey: 'a',
          });
          tester.view.physicalSize = const Size(800, 2400);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            ProviderScope(
              overrides: LinkClientHarness().overrides,
              child: _app(const LinkSettingsPage(), mornye: mornye),
            ),
          );
          await _settle(tester);
          final row = find.byKey(const ValueKey('link-transfers-row'));
          expect(row, findsOneWidget);
          expect(
            find.descendant(
              of: row,
              matching: find.text(_l10n.linkTransfersEmptyTitle),
            ),
            findsOneWidget,
          );

          final store = ProviderScope.containerOf(
            tester.element(row),
          ).read(linkTransfersProvider.notifier);
          LinkTransfer transfer(String c, int total) => LinkTransfer(
            direction: LinkTransferDirection.outgoing,
            peerId: 'a',
            peerName: 'Studio',
            entries: [
              for (var i = 0; i < total; i++)
                LinkTransferEntry(title: 'Song $i', artist: 'Artist'),
            ],
            status: LinkTransferStatus(
              transferId: List.filled(32, c).join(),
              state: LinkTransferState.running,
              total: total,
              index: total ~/ 2,
            ),
            startedAt: DateTime(2026),
          );
          store.add(transfer('a', 12));
          await _settle(tester);
          expect(find.text('Sending 12 songs to Studio · 50%'), findsOneWidget);
          expect(
            find.descendant(
              of: row,
              matching: find.byType(LinkTransferProgressBar),
            ),
            findsOneWidget,
          );

          store.add(transfer('b', 4));
          await _settle(tester);
          expect(find.text('2 transfers · 50%'), findsOneWidget);

          for (final c in ['a', 'b']) {
            store.update(
              LinkTransferStatus(
                transferId: List.filled(32, c).join(),
                state: LinkTransferState.done,
                total: 1,
                index: 1,
              ),
            );
          }
          await _settle(tester);
          expect(find.text('2 transfers finished'), findsOneWidget);
          expect(
            find.descendant(
              of: row,
              matching: find.byType(LinkTransferProgressBar),
            ),
            findsNothing,
          );

          await tester.ensureVisible(row);
          await tester.tap(row);
          await _settle(tester);
          expect(find.byType(LinkTransfersPage), findsOneWidget);
          expect(find.text('Song 0 to Studio'), findsNWidgets(2));

          await tester.pumpWidget(const SizedBox());
          await tester.pump();
        },
      );

      testWidgets(
        '${mornye ? 'Mornye' : 'Material'}: Update metadata shows while the host is connected',
        (tester) async {
          const server = LinkServerRecord(
            serverId: 'a',
            name: 'Desktop a',
            connectionId: 'connection-a',
            address: 'https://10.0.0.2:47710',
            fingerprint: 'ab',
          );
          tester.view.physicalSize = const Size(800, 2400);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final harness = LinkClientHarness();
          final updater = LinkMetadataUpdater(
            name: 'Desktop a',
            collector: LinkMetadataCollector(
              server: server,
              copies: () async => const [],
              computerSongs: () => const Stream.empty(),
            ),
            applier: LinkMetadataApplier(
              artistTagMode: () => 'joined',
              record: (_) async {},
            ),
          );
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                ...harness.overrides,
                linkMetadataUpdaterProvider.overrideWithValue(updater),
              ],
              child: _app(const LinkSettingsPage(), mornye: mornye),
            ),
          );
          await _settle(tester);
          final controller = ProviderScope.containerOf(
            tester.element(find.byType(LinkSettingsPage)),
          ).read(linkClientControllerProvider.notifier);
          await controller.pair(linkTestTarget('a'), '123456');
          await controller.setActive('a');
          await _settle(tester);
          final row = find.byKey(const ValueKey('link-metadata-update-row'));
          expect(find.text('Desktop a'), findsOneWidget);
          expect(row, findsNothing);

          harness.sessions.single.emit(LinkConnectionState.connected);
          await _settle(tester);
          expect(row, findsOneWidget);
          expect(
            find.descendant(
              of: row,
              matching: find.text(
                _l10n.linkMetadataUpdateSubtitle('Desktop a'),
              ),
            ),
            findsOneWidget,
          );
          await tester.tap(row);
          await _settle(tester);
          expect(find.byType(LinkMetadataUpdatePage), findsOneWidget);
          expect(find.text(_l10n.linkMetadataUpdateNoneTitle), findsOneWidget);
          // The page under it has a back button too.
          tester.state<NavigatorState>(find.byType(Navigator).first).pop();
          await _settle(tester);

          harness.sessions.single.emit(LinkConnectionState.disconnected);
          await _settle(tester);
          expect(row, findsNothing);
          await tester.pumpWidget(const SizedBox());
          await tester.pump();
        },
      );
    }
  });
}
