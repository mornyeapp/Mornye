import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/link_pairing/desk/desk_pairing_page.dart';
import 'package:mornye/screens/link_pairing/desk/desk_pairing_scene.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/features/link_paired_songs.dart';
import 'package:mornye/services/link/link_pairing_code.dart';
import 'package:mornye/utils/desktop_platform.dart';

import 'support/desk_devices_shell.dart';
import 'support/link_desktop_fakes.dart';

void main() {
  setUp(() => debugDesktopPlatformOverride = true);
  tearDown(() => debugDesktopPlatformOverride = null);

  Finder key(String name) => find.byKey(ValueKey(name));
  int count(DeskDevicesShell shell, String call) =>
      shell.backend.calls.where((made) => made == call).length;

  Future<DeskDevicesShell> pair(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    Locale? locale,
    bool rtl = false,
    bool still = false,
    double textScale = 1,
    double interfaceSize = 1,
  }) async {
    final shell = DeskDevicesShell(tester);
    await shell.open(
      size: size,
      locale: locale,
      rtl: rtl,
      still: still,
      textScale: textScale,
      interfaceSize: interfaceSize,
      island: textScale < 1.3,
    );
    // Clear of the player and the bar of a small window.
    for (var i = 0; i < 5 && key('link-pair').evaluate().isEmpty; i++) {
      await tester.dragFrom(
        Offset(size.width * .6, size.height * .6),
        const Offset(0, -150),
      );
      await shell.settle(5);
    }
    await Scrollable.ensureVisible(
      tester.element(key('link-pair')),
      alignment: .4,
    );
    await shell.settle(20);
    await tester.tap(key('link-pair'));
    await shell.settle(80);
    return shell;
  }

  Future<void> paired(DeskDevicesShell shell) async {
    shell.backend.deviceList = [deskPhone(9, 'Kitchen phone')];
    shell.backend.pairingEvent(
      const LinkPairedEvent(
        deviceId: 'phone-9',
        name: 'Kitchen phone',
        platform: 'android',
      ),
    );
    await shell.tester.pump();
    shell.songs.add(
      const LinkPairedSongs(count: 1243, reading: false, covers: []),
    );
    await shell.settle(100);
  }

  testWidgets('shows the code, the security code and the time left', (
    tester,
  ) async {
    final shell = await pair(tester);
    expect(find.byType(DeskPairingPage), findsOneWidget);
    expect(key('link-pairing-pin'), findsOneWidget);
    expect(key('link-pairing-qr'), findsOneWidget);
    expect(find.textContaining('ab12\u00A0cd34', findRichText: true), findsOne);
    expect(find.textContaining('4:5', findRichText: true), findsOneWidget);
    await shell.leave();
  });

  testWidgets('Escape, Back and leaving the page end pairing', (tester) async {
    var shell = await pair(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await shell.settle();
    expect(find.byType(DeskPairingPage), findsNothing);
    expect(count(shell, 'endPairing'), 1);
    await shell.leave();

    shell = await pair(tester);
    await tester.tap(key('desk-pairing-back'));
    await shell.settle();
    expect(find.byType(DeskPairingPage), findsNothing);
    expect(count(shell, 'endPairing'), 1);
    await shell.leave();

    shell = await pair(tester);
    await shell.leave();
    expect(count(shell, 'endPairing'), 1);
  });

  for (final (reason, text) in [
    (
      LinkPairingEndReason.expired,
      'The code expired. Pair again to get a new one.',
    ),
    (
      LinkPairingEndReason.attempts,
      'Too many wrong codes. Pair again to get a new one.',
    ),
  ]) {
    testWidgets('$reason is said on the page, Pair again asks for a new code', (
      tester,
    ) async {
      final shell = await pair(tester);
      shell.backend.pairingEvent(LinkPairingEndedEvent(reason));
      await shell.settle();
      expect(find.text(text), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(DeskPairingPage), findsOneWidget);
      await tester.tap(key('link-pair-again'));
      await shell.settle();
      expect(count(shell, 'beginPairing'), 2);
      expect(find.text(text), findsNothing);
      expect(key('link-pair-again'), findsNothing);
      await shell.leave();
    });
  }

  testWidgets('a code whose time is over says so without the server', (
    tester,
  ) async {
    final shell = DeskDevicesShell(tester);
    shell.backend.pairingWindow = LinkPairingWindow(
      pin: '123456',
      expiresMs: DateTime.now().millisecondsSinceEpoch - 1000,
      fingerprint: fakeFingerprint,
      secret: '0f' * 16,
      serverId: 'server-1',
      addresses: const ['https://192.0.2.5:47710'],
    );
    await shell.open();
    await tester.tap(key('link-pair'));
    await shell.settle(80);
    expect(
      find.text('The code expired. Pair again to get a new one.'),
      findsOneWidget,
    );
    await shell.leave();
  });

  testWidgets('a new address changes what is scanned, not the code', (
    tester,
  ) async {
    final shell = await pair(tester);
    LinkPairingCode read() => LinkPairingCode.parse(
      tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<DeskPairingCodePainter>()
          .single
          .scene
          .qr!
          .text,
    )!;
    final original = read();
    shell.backend.addresses = const ['https://192.0.2.27:47710'];
    await tester.pump(const Duration(seconds: 5));
    await shell.settle(20);
    final moved = read();
    expect(moved.hosts, ['192.0.2.27']);
    expect(moved.secret, original.secret);
    expect(moved.fingerprint, original.fingerprint);
    expect(count(shell, 'beginPairing'), 1);
    await shell.leave();
  });

  testWidgets('a paired phone brings its songs and Done', (tester) async {
    final shell = await pair(tester);
    await paired(shell);
    expect(find.text('You’re connected'), findsOneWidget);
    expect(find.textContaining('1,243', findRichText: true), findsOneWidget);
    await tester.tap(key('link-pairing-done'));
    await shell.settle();
    expect(find.byType(DeskPairingPage), findsNothing);
    expect(key('link-device-phone-9'), findsOneWidget);
    await shell.leave();
  });

  testWidgets('the connected page closes by itself', (tester) async {
    final shell = await pair(tester);
    await paired(shell);
    expect(find.byType(DeskPairingPage), findsOneWidget);
    await shell.settle(160);
    expect(find.byType(DeskPairingPage), findsNothing);
    await shell.leave();
  });

  testWidgets('fits every window, language and size of text', (tester) async {
    for (final (size, locale, rtl, text, zoom) in [
      (const Size(1600, 1000), null, false, 1.0, 1.0),
      (const Size(1280, 800), const Locale('de'), true, 1.0, 1.0),
      (const Size(1280, 800), const Locale('ru'), false, 1.0, 1.5),
      (const Size(900, 640), const Locale('de'), false, 1.15, 1.0),
      (const Size(420, 720), const Locale('fr'), false, 1.0, 1.0),
      (const Size(1000, 420), const Locale('de'), true, 1.0, 1.0),
      (const Size(1280, 800), const Locale('de'), false, 1.5, 1.0),
      (const Size(420, 720), null, true, 1.5, 1.0),
      (const Size(1000, 420), const Locale('de'), false, 1.5, 1.0),
    ]) {
      final shell = await pair(
        tester,
        size: size,
        locale: locale,
        rtl: rtl,
        textScale: text,
        interfaceSize: zoom,
      );
      expect(tester.takeException(), isNull, reason: '$size $locale');
      expect(find.byType(DeskPairingPage), findsOneWidget, reason: '$size');
      await paired(shell);
      expect(tester.takeException(), isNull, reason: '$size $locale paired');
      await shell.leave();
    }
  });

  testWidgets('a window that changes size on the way throws nothing', (
    tester,
  ) async {
    final shell = await pair(tester);
    shell.backend.deviceList = [deskPhone(9, 'Kitchen phone')];
    shell.backend.pairingEvent(
      const LinkPairedEvent(
        deviceId: 'phone-9',
        name: 'Kitchen phone',
        platform: 'android',
      ),
    );
    for (final size in const [
      Size(900, 640),
      Size(420, 720),
      Size(1000, 420),
      Size(300, 300),
      Size(1600, 1000),
    ]) {
      tester.view.physicalSize = size;
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.takeException(), isNull, reason: '$size');
    }
    await shell.settle(300);
    expect(find.byType(DeskPairingPage), findsNothing);
    expect(tester.takeException(), isNull);
    await shell.leave();
  });

  testWidgets('reduced motion shows code and phone at once', (tester) async {
    final shell = DeskDevicesShell(tester);
    await shell.open(still: true);
    await tester.tap(key('link-pair'));
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
    expect(key('link-pairing-pin'), findsOneWidget);
    shell.backend.pairingEvent(
      const LinkPairedEvent(
        deviceId: 'phone-9',
        name: 'Kitchen phone',
        platform: 'android',
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
    expect(find.text('You’re connected'), findsOneWidget);
    await shell.leave();
  });

  testWidgets('nothing ticks while the code waits', (tester) async {
    final shell = DeskDevicesShell(tester);
    await shell.open(playing: false);
    await tester.tap(key('link-pair'));
    await shell.settle(300);
    expect(tester.binding.transientCallbackCount, 0);
    await shell.leave();
  });
}
