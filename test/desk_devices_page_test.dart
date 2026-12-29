import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/settings/desk/desk_devices_options.dart';
import 'package:mornye/screens/settings/link_desktop_settings_page.dart';
import 'package:mornye/screens/settings/link_device_permissions_page.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/link/desk/desk_devices_picture.dart';

import 'support/desk_devices_shell.dart';

void main() {
  setUp(() => debugDesktopPlatformOverride = true);
  tearDown(() => debugDesktopPlatformOverride = null);

  final mia = deskPhone(1, 'Kitchen phone');
  final leo = deskPhone(2, 'Hall phone', connected: false);
  Finder key(String name) => find.byKey(ValueKey(name));
  Finder inPicture(String device, String text) =>
      find.descendant(of: key(device), matching: find.text(text));

  testWidgets('Material on a computer has the picture and its options', (
    tester,
  ) async {
    final shell = DeskDevicesShell(tester);
    await shell.open(devices: [mia, leo]);
    expect(find.byType(DeskDevicesOptions), findsOneWidget);
    expect(find.byType(DeskDevicesPicture), findsOneWidget);
    expect(key('link-device-phone-1'), findsOneWidget);
    expect(key('link-device-phone-2'), findsOneWidget);
    // The hint about the firewall has done its work once a phone is paired.
    expect(key('link-firewall-hint'), findsNothing);
    await shell.leave();
  });

  testWidgets('the Mornye style keeps its own page', (tester) async {
    final shell = DeskDevicesShell(tester);
    await shell.open(
      mornye: true,
      asPlace: false,
      page: const LinkDesktopSettingsPage(),
    );
    expect(find.byType(LinkDesktopSettingsPage), findsOneWidget);
    expect(find.byType(DeskDevicesOptions), findsNothing);
    expect(key('link-enable'), findsOneWidget);
    await shell.leave();
  });

  testWidgets('without a phone the free place pairs one', (tester) async {
    final shell = DeskDevicesShell(tester);
    await shell.open();
    expect(key('link-firewall-hint'), findsOneWidget);
    expect(find.text('No phones paired yet'), findsWidgets);
    await tester.tap(key('desk-phone'));
    await shell.settle();
    expect(shell.backend.calls, contains('beginPairing'));
    expect(key('link-pairing-pin'), findsOneWidget);
    await shell.leave();
  });

  testWidgets('sharing that is off can be turned on in the picture', (
    tester,
  ) async {
    final shell = DeskDevicesShell(tester);
    await shell.open(enabled: false, devices: [leo]);
    await tester.tap(key('link-pair'));
    await shell.settle();
    expect(shell.backend.calls, isNot(contains('beginPairing')));
    await tester.tap(key('desk-turn-on'));
    await shell.settle();
    expect(shell.state.enabled, isTrue);
    expect(shell.backend.running, isTrue);
    expect(key('desk-turn-on'), findsNothing);
    await shell.leave();
  });

  testWidgets('a server that fails says why and tries again', (tester) async {
    final shell = DeskDevicesShell(tester)
      ..backend.startError = 'Address in use';
    await shell.open();
    expect(key('link-error'), findsOneWidget);
    expect(find.text('Could not start'), findsWidgets);
    shell.backend.startError = null;
    await tester.tap(key('link-retry'));
    await shell.settle();
    expect(key('link-error'), findsNothing);
    expect(shell.backend.running, isTrue);
    await shell.leave();
  });

  testWidgets('a click on the phone and back moves the music for real', (
    tester,
  ) async {
    final shell = DeskDevicesShell(tester);
    await shell.open(devices: [mia]);
    int sent() =>
        shell.backend.sent.where((e) => e.deviceId == 'phone-1').length;
    final before = sent();
    await tester.tap(key('desk-phone'));
    await shell.settle(10);
    expect(sent(), greaterThan(before));
    expect(inPicture('desk-phone', 'Playing'), findsOneWidget);

    await shell.playOn('phone-1');
    final there = sent();
    await tester.tap(key('desk-computer'));
    await shell.settle(10);
    expect(sent(), greaterThan(there));
    await shell.leave();
  });

  testWidgets('a phone that plays is where the picture shows it', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final shell = DeskDevicesShell(tester);
    await shell.open(devices: [mia]);
    await shell.playOn('phone-1');
    expect(
      tester.getSemantics(inPicture('desk-phone', 'Kitchen phone')),
      isSemantics(label: 'Kitchen phone\nPlaying', isSelected: true),
    );
    expect(inPicture('desk-computer', 'Click to play here'), findsOneWidget);
    await shell.leave();
    handle.dispose();
  });

  testWidgets('playing together ends from the picture', (tester) async {
    final shell = DeskDevicesShell(tester);
    await shell.open(devices: [mia]);
    expect(key('desk-together-hint'), findsOneWidget);
    await shell.playTogether('phone-1');
    await shell.settle();
    expect(key('desk-together'), findsOneWidget);
    expect(key('desk-together-hint'), findsNothing);
    await shell.playTogether(null);
    await shell.settle();
    expect(key('desk-together'), findsNothing);
    await shell.leave();
  });

  testWidgets('arrows go between the two devices', (tester) async {
    final shell = DeskDevicesShell(tester);
    await shell.open(devices: [mia]);
    bool focused(String name) {
      final focus = FocusManager.instance.primaryFocus?.context;
      return focus != null &&
          find
              .ancestor(
                of: find.byElementPredicate((e) => e == focus),
                matching: key(name),
              )
              .evaluate()
              .isNotEmpty;
    }

    for (var i = 0; i < 40 && !focused('desk-computer'); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(focused('desk-computer'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(focused('desk-phone'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(focused('desk-computer'), isTrue);
    await shell.leave();
  });

  group('the name of this computer', () {
    Future<DeskDevicesShell> edit(WidgetTester tester) async {
      final shell = DeskDevicesShell(tester);
      await shell.open(devices: [mia]);
      await tester.tap(key('link-name'));
      await shell.settle(5);
      await tester.enterText(key('desk-name-field'), 'Desk');
      return shell;
    }

    testWidgets('Enter keeps it', (tester) async {
      final shell = await edit(tester);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await shell.settle();
      expect(shell.state.name, 'Desk');
      expect(key('desk-name-field'), findsNothing);
      await shell.leave();
    });

    testWidgets('Escape gives the old one back and stays on the page', (
      tester,
    ) async {
      final shell = await edit(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await shell.settle();
      expect(shell.state.name, 'Studio PC');
      expect(key('desk-name-field'), findsNothing);
      expect(find.byType(DeskDevicesOptions), findsOneWidget);
      await shell.leave();
    });

    testWidgets('nothing is no name', (tester) async {
      final shell = await edit(tester);
      await tester.enterText(key('desk-name-field'), '  ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await shell.settle();
      expect(shell.state.name, 'Studio PC');
      await shell.leave();
    });
  });

  testWidgets('a click copies the address and the security code', (
    tester,
  ) async {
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
    final shell = DeskDevicesShell(tester);
    await shell.open(size: const Size(1280, 1200), devices: [mia]);
    await tester.tap(key('link-address'));
    await shell.settle(4);
    await tester.tap(key('link-security-code'));
    await shell.settle(4);
    expect(copied, ['https://192.168.1.5:47710', 'ab12 cd34']);
    await shell.leave();
  });

  testWidgets(
    'what a phone may do opens beside the picture, Escape goes back',
    (tester) async {
      final shell = DeskDevicesShell(tester);
      await shell.open(devices: [mia]);
      await tester.tap(key('link-device-phone-1'));
      await shell.settle();
      expect(key('desk-permissions-phone-1'), findsOneWidget);
      expect(find.byType(DeskDevicesPicture), findsOneWidget);
      await tester.tap(
        find.byKey(LinkDevicePermissionsPage.switchKey(LinkPermission.player)),
      );
      await shell.settle();
      expect(
        shell.backend.calls.where(
          (c) => c.startsWith('setPermissions:phone-1'),
        ),
        hasLength(1),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await shell.settle();
      expect(key('desk-permissions-phone-1'), findsNothing);
      expect(key('link-device-phone-1'), findsOneWidget);
      await shell.leave();
    },
  );

  testWidgets('the menu of a phone removes it after asking', (tester) async {
    final shell = DeskDevicesShell(tester);
    await shell.open(devices: [mia]);
    await tester.tap(
      key('link-device-phone-1'),
      buttons: kSecondaryMouseButton,
    );
    await shell.settle(20);
    expect(find.text('What it may do'), findsOneWidget);
    await tester.tap(find.text('Remove'));
    await shell.settle(20);
    expect(shell.backend.calls, isNot(contains('revoke:phone-1')));
    await tester.tap(find.text('Remove').last);
    await shell.settle();
    expect(shell.backend.calls, contains('revoke:phone-1'));
    expect(key('link-device-phone-1'), findsNothing);
    await shell.leave();
  });

  testWidgets('a name that a phone sends stays in its row', (tester) async {
    final shell = DeskDevicesShell(tester);
    await shell.open(
      devices: [deskPhone(1, 'Line one\nline two \u202E ${'long ' * 60}')],
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(key('link-device-phone-1')).height, lessThan(110));
    expect(find.textContaining('\u202E'), findsNothing);
    await shell.leave();
  });

  testWidgets('fits every window, language and size of text', (tester) async {
    for (final (size, locale, text, rtl) in [
      (const Size(1280, 800), null, 1.0, false),
      (const Size(1600, 1000), const Locale('de'), 1.0, false),
      (const Size(900, 640), const Locale('de'), 1.0, true),
      (const Size(420, 720), const Locale('de'), 1.0, false),
      (const Size(420, 720), null, 1.0, true),
      (const Size(1000, 420), const Locale('ru'), 1.0, false),
      (const Size(1280, 800), const Locale('ja'), 1.0, true),
      (const Size(1280, 800), const Locale('de'), 1.5, false),
      (const Size(900, 640), null, 1.5, true),
      (const Size(420, 720), const Locale('de'), 1.5, false),
      (const Size(1000, 420), null, 1.5, false),
    ]) {
      final shell = DeskDevicesShell(tester);
      await shell.open(
        size: size,
        locale: locale,
        textScale: text,
        rtl: rtl,
        island: text == 1,
        devices: [mia, leo],
      );
      expect(tester.takeException(), isNull, reason: '$size $locale');
      expect(find.byType(DeskDevicesPicture), findsOneWidget);
      await shell.leave();
    }
  });

  testWidgets('a window that changes size on the way throws nothing', (
    tester,
  ) async {
    final shell = DeskDevicesShell(tester);
    await shell.open(devices: [mia, leo]);
    await shell.playTogether('phone-1');
    for (final size in const [
      Size(900, 640),
      Size(420, 720),
      Size(1000, 420),
      Size(1600, 1000),
      Size(420, 720),
      Size(1280, 800),
    ]) {
      tester.view.physicalSize = size;
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull, reason: '$size');
    }
    await shell.settle();
    expect(find.byType(DeskDevicesPicture), findsOneWidget);
    await shell.leave();
  });

  testWidgets('reduced motion shows the new state at once', (tester) async {
    final shell = DeskDevicesShell(tester);
    await shell.open(devices: [mia], still: true);
    await shell.playTogether('phone-1');
    await tester.pump();
    expect(key('desk-together'), findsOneWidget);
    expect(key('desk-together-hint'), findsNothing);
    await shell.leave();
  });

  testWidgets('nothing ticks once the picture rests', (tester) async {
    final shell = DeskDevicesShell(tester);
    await shell.open(devices: [mia], playing: false);
    await shell.settle(300);
    // The player and the shell are at rest too.
    expect(tester.binding.transientCallbackCount, 0);
    await shell.leave();
  });

  test('new texts keep their place holders', () {
    for (final locale in AppLocalizations.supportedLocales) {
      expect(
        lookupAppLocalizations(
          locale,
        ).linkDesktopPairCompareShapes('192.0.2.7'),
        contains('192.0.2.7'),
        reason: '$locale',
      );
    }
  });
}
