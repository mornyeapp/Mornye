import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/link_pairing/link_pairing_flow.dart';
import 'package:mornye/screens/link_pairing/link_pairing_session.dart';
import 'package:mornye/screens/link_pairing/link_pairing_step.dart';
import 'package:mornye/screens/settings/link_pairing_dialogs.dart';
import 'package:mornye/services/code_scanner.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/client/link_client_pairing.dart';
import 'package:mornye/services/link/features/link_paired_songs.dart';
import 'package:mornye/services/link/features/link_phone_options.dart';
import 'package:mornye/services/link/link_pairing_code.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_client_fakes.dart';
import 'support/pump_frames.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));
const _agree = ValueKey('link-pair-agree');
const _device = ValueKey('link-pair-device-b');
const _done = ValueKey('link-pair-done');
const _code = '4 8 3 9 2 0';

class _Scanner implements CodeScanner {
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

/// The words of the current page, which are painted and read as one label.
Finder _says(String text) =>
    find.bySemanticsLabel(RegExp(RegExp.escape(text.replaceAll('\n', ' '))));

/// Any page with these words, also one that is leaving.
Finder _worded(String text) => find.byWidgetPredicate(
  (widget) =>
      widget is Semantics &&
      (widget.properties.label ?? '').contains(text.replaceAll('\n', ' ')),
);

void main() {
  late LinkClientHarness harness;
  late StreamController<LinkPairedSongs> songs;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    songs = StreamController<LinkPairedSongs>.broadcast();
    harness = LinkClientHarness();
  });
  tearDown(() => songs.close());

  Future<void> open(
    WidgetTester tester, {
    LinkPairingPlace? place,
    CodeScanner? scanner,
    Size size = const Size(412, 915),
    double textScale = 1,
    bool still = false,
    MaterialMotionTier tier = MaterialMotionTier.flagship,
    Locale locale = const Locale('en'),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...harness.overrides,
          linkPairedSongsProvider.overrideWith((ref, id) => songs.stream),
          if (scanner != null) codeScannerProvider.overrideWithValue(scanner),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          locale: locale,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: still,
              textScaler: TextScaler.linear(textScale),
            ),
            child: MaterialMotionScope(tier: tier, child: child!),
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showLinkPairing(context, place: place),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await pumpFrames(tester, 16);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  /// Puts a computer on the network. One that compares shows a code.
  Future<void> showComputer(
    WidgetTester tester, {
    bool compares = true,
    bool canPair = true,
  }) async {
    harness.pairing.targets['10.0.0.3'] = linkTestTarget(
      'b',
      host: '10.0.0.3',
      features: [if (compares) LinkHostFeatures.pairCompare],
      canPair: canPair,
    );
    harness.browser.resolve('b', '10.0.0.3');
    await pumpFrames(tester, 70);
  }

  Future<void> tap(WidgetTester tester, Key key, [int frames = 40]) async {
    await tester.tap(find.byKey(key));
    await pumpFrames(tester, frames);
  }

  testWidgets('a found device pairs once both people agree', (tester) async {
    final hold = harness.pairing.requestHold = Completer<void>();
    await open(tester);
    expect(_says(_l10n.linkPairFindTitle), findsOneWidget);
    expect(_says(_l10n.linkPairFindMessage), findsOneWidget);
    await showComputer(tester);
    expect(_says(_l10n.linkPairTapDevice), findsOneWidget);
    expect(
      find.bySemanticsLabel('Desktop b, ${_l10n.linkDeviceKindComputer}'),
      findsOneWidget,
    );

    await tap(tester, _device);
    expect(
      harness.pairing.probes.single.expectedFingerprint,
      linkTestFingerprint('b'),
    );
    expect(_says(_l10n.linkPairCompareTitle), findsOneWidget);
    expect(find.bySemanticsLabel(_code), findsOneWidget);

    // The other person was faster: this phone still asks here.
    hold.complete();
    await pumpFrames(tester, 10);
    expect(harness.sessions, isEmpty);
    expect(find.byKey(_agree), findsOneWidget);

    await tap(tester, _agree);
    expect(_says(_l10n.linkPairConnectedTitle), findsOneWidget);
    expect(_says(_l10n.linkPaired('Desktop b')), findsOneWidget);
    expect(harness.sessions.single.server.serverId, 'b');
    expect(harness.sessions.single.server.typedAddress, isFalse);
    expect(harness.pairing.pins, isEmpty);

    // The count runs up as songs come.
    songs.add(const LinkPairedSongs(count: 1248));
    await pumpFrames(tester, 60);
    expect(_says(_l10n.linkPairSongs(1248)), findsOneWidget);

    await tap(tester, _done, 20);
    expect(find.byType(LinkPairingFlow), findsNothing);
  });

  testWidgets('it waits for the computer once the codes match here', (
    tester,
  ) async {
    final hold = harness.pairing.requestHold = Completer<void>();
    await open(tester);
    await showComputer(tester);
    await tap(tester, _device);
    await tap(tester, _agree);
    expect(_says(_l10n.linkPairCompareWaiting('Desktop b')), findsOneWidget);
    expect(find.byKey(_agree), findsNothing);
    expect(harness.sessions, isEmpty);

    hold.complete();
    await pumpFrames(tester, 40);
    expect(_says(_l10n.linkPairConnectedTitle), findsOneWidget);
    expect(harness.sessions.single.server.serverId, 'b');
  });

  testWidgets('keys and buttons leave with motion, not in one frame', (
    tester,
  ) async {
    final hold = harness.pairing.requestHold = Completer<void>();
    await open(tester);
    await showComputer(tester);
    await tap(tester, _device);
    await tap(tester, _agree, 1);
    expect(find.byKey(_agree), findsOneWidget);
    expect(find.byKey(_agree).hitTestable(), findsNothing);
    await pumpFrames(tester, 10);
    expect(find.byKey(_agree), findsNothing);

    await tester.tap(find.text(_l10n.linkPairUsePin));
    await pumpFrames(tester, 30);
    hold.complete();
    harness.pairing.pairFailure = StateError('storage is locked');
    for (final digit in '123456'.split('')) {
      await tap(tester, ValueKey('link-pin-key-$digit'), 1);
    }
    const key = ValueKey('link-pin-key-1');
    var seen = 0;
    while (find.byKey(key).evaluate().isNotEmpty && seen < 60) {
      await pumpFrames(tester, 1);
      if (_says(_l10n.linkPairFailedTitle).evaluate().isNotEmpty) seen++;
    }
    expect(seen, inInclusiveRange(3, 40));
    expect(find.byKey(const ValueKey('link-pair-retry')), findsOneWidget);
  });

  testWidgets('another code ends it and pairs nothing', (tester) async {
    final hold = harness.pairing.requestHold = Completer<void>();
    await open(tester);
    await showComputer(tester);
    await tap(tester, _device);
    await tap(tester, const ValueKey('link-pair-differs'));
    expect(_says(_l10n.linkPairDiffersTitle), findsOneWidget);
    expect(harness.pairing.requestCancellations.single.isCancelled, isTrue);
    hold.complete();
    await pumpFrames(tester, 10);
    expect(harness.sessions, isEmpty);
  });

  testWidgets('a computer that let this phone in unasked needs a yes here', (
    tester,
  ) async {
    harness.pairing.requestCompared = false;
    await open(tester);
    await showComputer(tester);
    await tap(tester, _device);
    expect(_says(_l10n.linkPairUncompared('Desktop b')), findsOneWidget);
    expect(harness.sessions, isEmpty);
    await tester.tap(find.text(_l10n.dialogCancel));
    await pumpFrames(tester, 40);
    expect(harness.sessions, isEmpty);
    expect(_says(_l10n.linkPairFindTitle), findsOneWidget);

    await tap(tester, _device);
    await tap(tester, _agree);
    expect(_says(_l10n.linkPairConnectedTitle), findsOneWidget);
    expect(harness.sessions.single.server.serverId, 'b');
  });

  testWidgets('a declined request can be sent again', (tester) async {
    harness.pairing.requestError = LinkPairingError.requestDenied;
    await open(tester);
    await showComputer(tester);
    await tap(tester, _device);
    expect(_says(_l10n.linkPairDeniedTitle), findsOneWidget);
    expect(_says(_l10n.linkPairRequestDenied), findsOneWidget);
    expect(find.bySemanticsLabel(_code), findsNothing);

    harness.pairing.requestError = null;
    await tap(tester, const ValueKey('link-pair-retry'));
    expect(harness.pairing.requestCancellations, hasLength(2));
    await tap(tester, _agree);
    expect(harness.sessions.single.server.serverId, 'b');
  });

  testWidgets('the PIN takes over from the code, by touch or by keyboard', (
    tester,
  ) async {
    final hold = harness.pairing.requestHold = Completer<void>();
    await open(tester);
    await showComputer(tester);
    await tap(tester, _device);
    await tester.tap(find.text(_l10n.linkPairUsePin));
    await pumpFrames(tester, 30);
    hold.complete();
    expect(harness.pairing.requestCancellations.single.isCancelled, isTrue);
    expect(_says(_l10n.linkPairPinTitle), findsOneWidget);
    // The code beside the PIN there proves which device it is.
    expect(
      _says(_l10n.linkPinCode(linkTestTarget('b').shortFingerprint)),
      findsOneWidget,
    );

    harness.pairing.error = LinkPairingError.badPin;
    for (final digit in '123455'.split('')) {
      await tap(tester, ValueKey('link-pin-key-$digit'), 3);
    }
    await pumpFrames(tester, 40);
    expect(harness.pairing.pins, ['123455']);
    expect(_says(_l10n.linkPairPinWrongTitle), findsOneWidget);
    expect(harness.sessions, isEmpty);

    harness.pairing.error = null;
    await tap(tester, const ValueKey('link-pin-key-9'), 3);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    for (final key in [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }
    // The page keeps its words while it leaves.
    for (var frame = 0; frame < 50; frame++) {
      await pumpFrames(tester, 1);
      expect(_worded(_l10n.linkPairCompareTitle), findsNothing);
    }
    expect(harness.pairing.pins, ['123455', '123456']);
    expect(_says(_l10n.linkPairConnectedTitle), findsOneWidget);
    expect(harness.sessions.single.server.serverId, 'b');
  });

  testWidgets('a pairing that cannot be saved says so and can go on', (
    tester,
  ) async {
    harness.pairing.pairFailure = StateError('storage is locked');
    await open(tester);
    await showComputer(tester, compares: false);
    await tap(tester, _device);
    for (final digit in '123456'.split('')) {
      await tap(tester, ValueKey('link-pin-key-$digit'), 3);
    }
    await pumpFrames(tester, 30);
    expect(tester.takeException(), isNull);
    expect(_says(_l10n.linkErrorFailed), findsOneWidget);

    harness.pairing.pairFailure = null;
    await tap(tester, const ValueKey('link-pair-retry'));
    expect(_says(_l10n.linkPairPinTitle), findsOneWidget);
  });

  testWidgets('Back stops the request, then closes the page', (tester) async {
    final hold = harness.pairing.requestHold = Completer<void>();
    await open(tester);
    await showComputer(tester);
    await tap(tester, _device);
    await tap(tester, _agree);
    final cancellation = harness.pairing.requestCancellations.single;
    expect(cancellation.isCancelled, isFalse);

    await tester.binding.handlePopRoute();
    await pumpFrames(tester, 40);
    expect(cancellation.isCancelled, isTrue);
    expect(_says(_l10n.linkPairFindTitle), findsOneWidget);
    // An approval after that pairs nothing.
    hold.complete();
    await pumpFrames(tester, 10);
    expect(harness.sessions, isEmpty);

    await tester.binding.handlePopRoute();
    await pumpFrames(tester, 20);
    expect(find.byType(LinkPairingFlow), findsNothing);
  });

  testWidgets('a device that cannot pair is said on the first page', (
    tester,
  ) async {
    await open(tester);
    await showComputer(tester, canPair: false);
    await tap(tester, _device, 20);
    expect(_says(_l10n.linkPairFailedTitle), findsOneWidget);
    expect(_says(_l10n.linkErrorHostOutdated), findsOneWidget);
    expect(harness.pairing.devices, isEmpty);

    // A certificate that does not match is said in full.
    harness.pairing.probeError = LinkPairingError.certificateMismatch;
    await tap(tester, _device, 20);
    expect(_says(_l10n.linkErrorCertificateTitle), findsOneWidget);
    expect(_says(_l10n.linkErrorCertificate), findsOneWidget);
  });

  testWidgets('a scanned code goes straight to the last page', (tester) async {
    final scanner = _Scanner();
    await open(tester, scanner: scanner);
    harness.pairing.targets['192.168.18.5'] = linkTestTarget(
      'a',
      host: '192.168.18.5',
    );
    const scan = ValueKey('link-scan-code');
    for (final (answer, message) in [
      (null, _l10n.linkPairFindMessage),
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
      await tap(tester, scan, 10);
      expect(_says(message), findsOneWidget);
    }
    expect(harness.pairing.probes, isEmpty);

    scanner.answers.add(
      LinkPairingCode(
        fingerprint: linkTestFingerprint('a'),
        secret: '0f' * 16,
        serverId: 'a',
        port: 47710,
        hosts: const ['192.168.18.5'],
      ).encode(),
    );
    await tap(tester, scan);
    expect(harness.pairing.methods, [LinkPairingMethod.qr]);
    expect(_says(_l10n.linkPairConnectedTitle), findsOneWidget);
    expect(harness.sessions.single.server.serverId, 'a');
  });

  testWidgets('without a camera only the address is offered', (tester) async {
    await open(tester);
    expect(find.byKey(const ValueKey('link-scan-code')), findsNothing);
    expect(find.byKey(const ValueKey('link-add-manually')), findsOneWidget);
  });

  testWidgets('a typed address moves a paired computer without a PIN', (
    tester,
  ) async {
    await open(tester);
    final controller = ProviderScope.containerOf(
      tester.element(find.byType(LinkPairingFlow)),
    ).read(linkClientControllerProvider.notifier);
    final record = await controller.pair(linkTestTarget('a'), '123456');
    harness.pairing.targets['192.168.18.5'] = linkTestTarget(
      'a',
      host: '192.168.18.5',
      pairing: false,
    );
    await tap(tester, const ValueKey('link-add-manually'), 20);
    await tester.enterText(
      find.byKey(LinkManualAddDialog.hostKey),
      '192.168.18.5',
    );
    // A tap beside the dialog keeps what was typed.
    await tester.tapAt(const Offset(4, 4));
    await pumpFrames(tester, 10);
    await tester.tap(find.text(_l10n.linkContinue));
    await pumpFrames(tester, 50);
    expect(harness.pairing.pins, ['123456']);
    final server = harness.sessions.single.server;
    expect(server.address, 'https://192.168.18.5:47710');
    expect(server.connectionId, record.connectionId);
    expect(server.typedAddress, isTrue);
    expect(_says(_l10n.linkPairConnectedTitle), findsOneWidget);
  });

  testWidgets('it asks for the local network', (tester) async {
    harness.localNetworkAllowed = false;
    await open(tester);
    expect(_says(_l10n.linkLocalNetworkTitle), findsOneWidget);
    const allow = ValueKey('link-pair-allow-network');
    await tap(tester, allow, 10);
    expect(_says(_l10n.networkErrorLocalPermission), findsOneWidget);

    harness.localNetworkAllowed = true;
    await tap(tester, allow, 10);
    expect(harness.browser.started, 1);
    expect(find.byKey(allow), findsNothing);
  });

  testWidgets('it says when nothing is there or Wi-Fi is off', (tester) async {
    await open(tester);
    await pumpFrames(tester, 180);
    expect(_says(_l10n.linkNoneFoundTitle), findsOneWidget);
    await showComputer(tester);
    expect(_says(_l10n.linkPairTapDevice), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    harness = LinkClientHarness()..onWifi = false;
    await open(tester);
    expect(_says(_l10n.linkWifiOffTitle), findsOneWidget);
  });

  testWidgets('a device chosen elsewhere is asked at once', (tester) async {
    harness.pairing.targets['10.0.0.3'] = linkTestTarget(
      'b',
      host: '10.0.0.3',
      features: const [LinkHostFeatures.pairCompare],
    );
    await open(
      tester,
      place: const LinkPairingPlace(
        host: '10.0.0.3',
        port: 47710,
        serverId: 'b',
        name: 'Desktop b',
      ),
    );
    await pumpFrames(tester, 50);
    expect(_says(_l10n.linkPairCompareTitle), findsOneWidget);
    await tap(tester, _agree);
    expect(harness.sessions.single.server.serverId, 'b');
  });

  testWidgets('hidden songs are not counted', (tester) async {
    SharedPreferences.setMockInitialValues({
      LinkPhoneOptionsNotifier.showComputerSongsKey: false,
    });
    await open(tester);
    await showComputer(tester);
    await tap(tester, _device);
    await tap(tester, _agree);
    expect(_says(_l10n.linkPairedWithoutLibrary('Desktop b')), findsOneWidget);
  });

  testWidgets('a still search can time out, sleep and find a new device', (
    tester,
  ) async {
    await open(tester, still: true);
    await pumpFrames(tester, 190);
    expect(_says(_l10n.linkNoneFoundTitle), findsOneWidget);
    final flow = tester.state(find.byType(LinkPairingFlow)) as LinkPairingHost;
    var updates = 0;
    flow.stage.addListener(() => updates++);
    await pumpFrames(tester);
    expect(updates, 0);
    await showComputer(tester);
    expect(find.byKey(_device).hitTestable(), findsOneWidget);
    await tap(tester, _device, 4);
    expect(_says(_l10n.linkPairCompareTitle), findsOneWidget);
    await pumpFrames(tester, 60);
    updates = 0;
    await pumpFrames(tester);
    expect(updates, 0);
    await tap(tester, _agree, 4);
    expect(_says(_l10n.linkPairConnectedTitle), findsOneWidget);
  });

  for (final still in [true, false]) {
    testWidgets(
      'Back from the code restores discovery and idle pacing (still $still)',
      (tester) async {
        final hold = harness.pairing.requestHold = Completer<void>();
        addTearDown(hold.complete);
        await open(tester, tier: MaterialMotionTier.low, still: still);
        await showComputer(tester);
        await tap(tester, _device);
        expect(find.byKey(_agree), findsOneWidget);
        await tester.binding.handlePopRoute();
        await pumpFrames(tester, 80);
        final flow =
            tester.state(find.byType(LinkPairingFlow)) as LinkPairingHost;
        var updates = 0;
        flow.stage.addListener(() => updates++);
        for (var i = 0; i < 120; i++) {
          await tester.pump(const Duration(microseconds: 8333));
        }
        expect(updates, still ? 0 : inInclusiveRange(28, 30));
        harness.pairing.targets['10.0.0.4'] = linkTestTarget(
          'c',
          host: '10.0.0.4',
          features: const [LinkHostFeatures.pairCompare],
        );
        harness.browser.resolve('c', '10.0.0.4');
        await pumpFrames(tester, 70);
        const other = ValueKey('link-pair-device-c');
        expect(find.byKey(other).hitTestable(), findsOneWidget);
        await tap(tester, other);
        expect(find.byKey(_agree), findsOneWidget);
      },
    );
  }

  testWidgets('the idle search runs slower than a page in motion', (
    tester,
  ) async {
    await open(tester, tier: MaterialMotionTier.low);
    await showComputer(tester);
    final flow = tester.state(find.byType(LinkPairingFlow)) as LinkPairingHost;
    var updates = 0;
    flow.stage.addListener(() => updates++);
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(microseconds: 8333));
    }
    expect(updates, inInclusiveRange(28, 30));
    await tester.tap(find.byKey(_device));
    await pumpFrames(tester, 2);
    updates = 0;
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(microseconds: 8333));
    }
    expect(updates, 12);
    await pumpFrames(tester, 32);
    expect(_says(_l10n.linkPairCompareTitle), findsOneWidget);
  });

  testWidgets('with reduced motion the pages change at once', (tester) async {
    await open(tester, still: true);
    harness.pairing.targets['10.0.0.3'] = linkTestTarget(
      'b',
      host: '10.0.0.3',
      features: const [LinkHostFeatures.pairCompare],
    );
    harness.browser.resolve('b', '10.0.0.3');
    await pumpFrames(tester, 4);
    await tap(tester, _device, 6);
    expect(_says(_l10n.linkPairCompareTitle), findsOneWidget);
    await tap(tester, _agree, 6);
    expect(_says(_l10n.linkPairConnectedTitle), findsOneWidget);
  });

  // The code has to be seen beside the button that agrees to it.
  for (final (size, textScale) in [
    (const Size(320, 568), 1.0),
    (const Size(360, 640), 1.3),
    (const Size(740, 360), 1.3),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets('the code and its button share a $size screen', (tester) async {
      await open(tester, size: size, textScale: textScale);
      await showComputer(tester);
      await tap(tester, _device);
      final screen = Offset.zero & size;
      final code = tester.getRect(find.bySemanticsLabel(_code));
      final agree = tester.getRect(find.byKey(_agree));
      expect(screen.contains(code.topLeft), isTrue);
      expect(screen.contains(code.bottomRight), isTrue);
      expect(screen.contains(agree.bottomRight), isTrue);
      expect(code.overlaps(agree), isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('the pages fit a small phone in $locale', (tester) async {
      await open(
        tester,
        size: const Size(360, 640),
        textScale: 1.3,
        locale: locale,
      );
      await showComputer(tester);
      await tap(tester, _device);
      expect(tester.takeException(), isNull);
      await tap(tester, _agree);
      songs.add(const LinkPairedSongs(count: 3));
      await pumpFrames(tester, 20);
      expect(
        _says(lookupAppLocalizations(locale).linkPairSongs(3)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
